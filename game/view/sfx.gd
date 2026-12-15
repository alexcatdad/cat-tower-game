extends Node
## Plays the synthesized sounds from audio/sfx/manifest.json: by sim event code (with an
## optional detail such as a weapon kind) or by UI action. A small player pool and a per-sound
## cooldown keep a busy wave from stacking hundreds of voices.

signal mute_changed(value: bool)

const Event = preload("res://sim/event.gd")
const ResPath = preload("res://game/view/res_path.gd")
const Session = preload("res://game/session.gd")

const DIR := "res://audio/sfx"
const VOICES := 12
const COOLDOWN_MSEC := 45
const SETTINGS := "user://sound.cfg"

## Window Seat, an original 6/8 lullaby. Each bar starts with bass, fifth and two
## inner voices, followed by six eighth notes of melody. MIDI pitch, zero rests.
const SCORE := [
	[48, 55, 64, 59, 72, 0, 76, 79, 0, 76],
	[47, 55, 62, 59, 74, 0, 0, 0, 71, 74],
	[45, 52, 60, 55, 76, 0, 72, 69, 0, 0],
	[41, 48, 57, 64, 0, 0, 67, 69, 0, 72],
	[50, 57, 65, 60, 74, 0, 77, 81, 0, 77],
	[43, 50, 59, 65, 79, 0, 0, 74, 0, 71],
	[48, 55, 64, 57, 72, 0, 0, 0, 0, 0],
	[43, 50, 60, 59, 0, 0, 0, 0, 67, 71],
	[48, 55, 64, 59, 72, 0, 76, 79, 0, 83],
	[40, 47, 55, 62, 81, 0, 79, 76, 0, 0],
	[41, 48, 57, 64, 0, 0, 72, 77, 0, 76],
	[48, 55, 64, 59, 74, 0, 72, 0, 0, 67],
	[45, 52, 60, 55, 69, 0, 72, 76, 0, 0],
	[50, 57, 65, 60, 77, 0, 0, 74, 0, 69],
	[43, 50, 60, 59, 67, 0, 0, 0, 0, 71],
	[48, 55, 64, 57, 72, 0, 0, 0, 0, 0],
]

var muted := false
var _music: Array[AudioStreamPlayer] = []
var _voice := 0
var _step := 0
var _reprise := false
var _until_note := 0.0
var _started := false

var _by_code: Dictionary[String, Array] = {}
var _by_action: Dictionary[String, Array] = {}
var _streams: Dictionary[String, AudioStream] = {}
var _last: Dictionary[String, int] = {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _session: Session
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS) == OK:
		muted = config.get_value("audio", "muted", false) == true
	if AudioServer.get_driver_name() == "Dummy":
		set_process(false)
		return
	for _i in range(VOICES):
		var player := AudioStreamPlayer.new()
		add_child(player)
		_players.append(player)
	_load_manifest()


func bind(session: Session) -> void:
	_session = session


func toggle_sound() -> void:
	muted = not muted
	if muted:
		for voice in _players:
			voice.stop()
		for voice in _music:
			voice.stop()
	var config := ConfigFile.new()
	config.set_value("audio", "muted", muted)
	config.save(SETTINGS)
	mute_changed.emit(muted)


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.keycode == KEY_M:
		toggle_sound()
		get_viewport().set_input_as_handled()
	if event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch:
		_started = true


## One soft, slightly detuned felt key shared by every pitch. Its bright partials
## die away before the fundamental. No synthesis work in the audio callback.
static func _felt_key() -> AudioStreamWAV:
	var key := AudioStreamWAV.new()
	key.mix_rate = 22050
	key.format = AudioStreamWAV.FORMAT_16_BITS
	var data := PackedByteArray()
	data.resize(key.mix_rate * 2)
	for frame in key.mix_rate:
		var t := float(frame) / key.mix_rate
		var angle := TAU * 261.6256 * t
		var body := sin(angle) + 0.35 * sin(1.002 * angle)
		var bell := 0.25 * sin(2.003 * angle) + 0.1 * sin(3.99 * angle)
		var envelope := minf(1.0, 160.0 * t) * (1.0 - t) * exp(-4.0 * t)
		data.encode_s16(frame * 2, roundi(18000.0 * envelope * (body + bell * exp(-9.0 * t))))
	key.data = data
	return key


func _note(pitch: int, db: float) -> void:
	var player := _music[_voice]
	_voice = (_voice + 1) % _music.size()
	player.pitch_scale = pow(2.0, (pitch - 60) / 12.0)
	player.volume_db = db
	player.play()


func _process(delta: float) -> void:
	if muted or not _started or _session == null or not get_window().has_focus():
		return
	var phase := _session.phase()
	if phase in ["PAUSED", "FAILURE", "VICTORY"]:
		return
	_until_note -= delta
	if _until_note > 0.0:
		return
	if _music.is_empty():
		var key := _felt_key()
		for i in VOICES:
			var voice := AudioStreamPlayer.new()
			voice.stream = key
			add_child(voice)
			_music.append(voice)
	# Follow wall time, never game speed. Drop missed beats after a stall.
	var busy := phase == "COMBAT"
	_until_note = maxf(_until_note, -0.05) + (0.207 if busy else 0.27)
	var beat := _step % 6
	@warning_ignore("integer_division")
	var bar: Array = SCORE[_step / 6]
	var melody: int = bar[4 + beat]
	var chord: int = bar[beat if beat < 4 else 1]
	if beat == 0:
		_note(chord, -20.0)
	elif beat == 2 or beat == 3:
		_note(chord, -24.0)
	elif busy:
		_note(chord, -25.0 if beat != 4 else -22.0)
	if melody > 0 and (not _reprise or beat == 0 or beat == 3):
		_note(melody - (12 if busy != _reprise else 0), -22.0 if busy else -19.0)
	_step = (_step + 1) % (6 * SCORE.size())
	if _step == 0:
		_reprise = not _reprise
		if not busy:
			_until_note += 0.27 * 6 * (2 if _reprise else 8)


## The sounds an event would play, by name, before variant picking. For tests and tooling.
func sounds_for(code: String, detail: String = "") -> Array[String]:
	var found: Array[String] = []
	var rows: Array = _by_code.get(code, [])
	for row: Dictionary in rows:
		var wanted: String = row.detail
		if wanted.is_empty() or wanted == detail:
			var sound_name: String = row.name
			found.append(sound_name)
	return found


func _load_manifest() -> void:
	var path := ResPath.of(DIR.path_join("manifest.json"))
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return
	var manifest: Dictionary = parsed
	var sounds: Array = manifest.get("sounds", [])
	for entry: Dictionary in sounds:
		var sound_name: String = entry.name
		for row: Dictionary in entry.get("events", []):
			var code: String = row.code
			var list: Array = _by_code.get(code, [])
			list.append({"name": sound_name, "detail": row.get("detail", "")})
			_by_code[code] = list
		var action: Variant = entry.get("ui_action")
		if action is String:
			var actions: Array = _by_action.get(action, [])
			actions.append(sound_name)
			_by_action[action] = actions


## Plays what an event sounds like. Render events such as shots and kills are included.
func on_events(events: Array[Event]) -> void:
	for event in events:
		var rows: Array = _by_code.get(event.code, [])
		if rows.is_empty():
			continue
		var detail := _detail(event)
		var variants: Array[String] = []
		for row: Dictionary in rows:
			var wanted: String = row.detail
			if wanted.is_empty() or wanted == detail:
				variants.append(row.name)
		# Sounds that differ only by a _a/_b/_c suffix are variants of one: pick one.
		var groups: Dictionary[String, Array] = {}
		for sound_name in variants:
			var stem := sound_name.trim_suffix("_a").trim_suffix("_b").trim_suffix("_c")
			var members: Array = groups.get(stem, [])
			members.append(sound_name)
			groups[stem] = members
		for stem: String in groups:
			var members: Array = groups[stem]
			var pick: String = members[_rng.randi() % members.size()]
			play(pick)


## Plays a UI sound by its action: click, hover, confirm, back or error.
func play_action(action: String) -> void:
	var names: Array = _by_action.get(action, [])
	if not names.is_empty():
		var first: String = names[0]
		play(first)


## Three cushion knocks in one voice, pitched down to span the opening shake.
func play_rumble() -> void:
	if muted or _players.is_empty() or not is_inside_tree():
		return
	if not _streams.has("rumble"):
		var cue := AudioStreamWAV.new()
		cue.format = AudioStreamWAV.FORMAT_16_BITS
		cue.mix_rate = 37800
		var pcm := PackedByteArray()
		for knock: String in ["hit_a", "hit_c", "hit_b"]:
			var source := _stream(knock) as AudioStreamWAV
			if source == null:
				return
			pcm.append_array(source.data)
		for offset in range(0, pcm.size(), 2):
			var fade := 0.8 - 0.4 * offset / pcm.size()
			pcm.encode_s16(offset, roundi(pcm.decode_s16(offset) * fade))
		cue.data = pcm
		_streams["rumble"] = cue
	play("rumble")


func play(sound_name: String) -> void:
	# A scene being reloaded or freed has no tree to play in.
	if muted or _players.is_empty() or not is_inside_tree():
		return
	var now := Time.get_ticks_msec()
	if now - _last.get(sound_name, -COOLDOWN_MSEC) < COOLDOWN_MSEC:
		return
	var stream := _stream(sound_name)
	if stream == null:
		return
	_last[sound_name] = now
	var player := _players[_next]
	_next = (_next + 1) % _players.size()
	player.stream = stream
	player.play()


func _stream(sound_name: String) -> AudioStream:
	if _streams.has(sound_name):
		return _streams[sound_name]
	var path := ResPath.of(DIR.path_join("%s.wav" % sound_name))
	var stream: AudioStream = (
		AudioStreamWAV.load_from_file(path) if FileAccess.file_exists(path) else null
	)
	_streams[sound_name] = stream
	return stream


## The manifest's detail for an event: the weapon kind of a shot, the mob of a spawn, the
## trap of an area hit, the phase of a phase change.
func _detail(event: Event) -> String:
	match event.code:
		"shot":
			var weapon: int = event.fields.get("weapon_id", -1)
			if _session != null:
				for floor_state in _session.view().floors:
					for element in floor_state.elements:
						if element.id == weapon:
							return element.kind
		"enemy_spawned", "area_damage":
			var kind: String = event.fields.get("kind", "")
			return kind
		"phase":
			var phase: String = event.fields.get("phase", "")
			return phase
	return ""
