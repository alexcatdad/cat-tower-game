extends Control
## A visitor portrait and the outcome of the last wave. Only arrivals that the
## player has observed contribute to the species list. The save supplies totals.

const Event = preload("res://sim/event.gd")
const Combat = preload("res://definitions/combat.gd")
const Session = preload("res://game/session.gd")
const Presentation = preload("res://tools/presentation.gd")
const Sheets = preload("res://game/view/sheets.gd")
const Plush = preload("res://game/view/plush.gd")
const Art = preload("res://game/view/art.gd")

var _arrivals: Dictionary[String, int] = {}
var _visitor := ""
var _lost_to := ""
var _last_wave := 0
var _face := ""
var _title := ""
var _line := ""
var _life := -1.0
var _plate := Plush.plate(0.94, 6)
var details := ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()


func on_events(events: Array[Event]) -> void:
	for event in events:
		match event.code:
			"enemy_spawned":
				_visitor = event.fields.kind
			"enemy_arrived", "fish_stolen", "enemy_settled":
				var kind: String = event.fields.kind
				_arrivals[kind] = _arrivals.get(kind, 0) + 1
			"wave_ended":
				_last_wave = event.fields.wave
				var names := PackedStringArray()
				_lost_to = ""
				for kind: String in _arrivals:
					names.append("%d × %s" % [_arrivals[kind], Presentation.text_enemy(kind, "en")])
					if _lost_to.is_empty() or Combat.flies(kind):
						_lost_to = kind
				details = "   ·   ".join(names)
				_arrivals.clear()
				_visitor = ""


func refresh(session: Session, area: Rect2) -> void:
	var s := session.view()
	if not area.has_area():
		hide()
		return
	var combat := s.combat
	var title := ""
	var line := ""
	var face := ""
	var life := -1.0
	if combat != null:
		var boss := combat.boss
		if boss != null and not boss.defeated:
			var starting_hp: int = session.run.preview.get("stamina", boss.hp)
			life = clampf(float(boss.hp) / maxi(1, starting_hp), 0.0, 1.0)
			face = Art.ALIASES.get(boss.kind, boss.kind)
			title = Presentation.text_body(boss.kind, "en")
			line = "Unplug now!" if boss.stage == "cord_exposed" else "%d stamina" % boss.hp
		else:
			if not combat.enemies.is_empty():
				_visitor = combat.enemies[-1].kind
			face = _visitor
			title = "Wave %d" % s.wave if face.is_empty() else Presentation.text_enemy(face, "en")
			line = "%d repelled · %d through" % [combat.kills, combat.leaks]
	elif not s.history.is_empty():
		var last := s.history[-1]
		title = "Wave %d · %d repelled" % [last.wave, last.kills]
		line = "Nobody got through!" if last.leaks == 0 else "%d reached the bed" % last.leaks
		if area.size.x > 320 and last.leaks > 0:
			title += " · %d through" % last.leaks
			var label := (
				"Comfort before refill" if session.phase() == "FLOOR_CHOICE" else "Comfort left"
			)
			line = "%s  ·  %d" % [label, last.comfort]
		face = "nap_spot"
		if last.wave == _last_wave and not _lost_to.is_empty():
			face = _lost_to
			if Combat.flies(face):
				line = (
					"Use a Sling by the bed to catch flyers."
					if area.size.x > 430
					else "Try a Sling by the bed."
				)
			elif not details.contains("·") and area.size.x > 320:
				line = details
	visible = not title.is_empty()
	if not visible:
		return
	position = area.position
	size = area.size
	if title == _title and line == _line and face == _face and life == _life:
		return
	_title = title
	_line = line
	_face = face
	_life = life
	queue_redraw()


## One dot per wave of the campaign: those played filled, the current one ringed.
static func draw_track(track: Control, session: Session, portrait: bool) -> void:
	if session == null:
		return
	var s := session.view()
	var total := s.last_wave()
	var step := 10.0 if portrait else 11.0
	var first := 0
	if total > (25 if portrait else 35):
		first = s.wave - 1 - (s.wave - 1) % 25
		total = mini(total - first, 25)
	track.custom_minimum_size = Vector2((total + floorf((total - 1) / 5.0)) * step, 14.0)
	for index in range(total):
		var centre := Vector2((index + floorf(index / 5.0) + 0.5) * step, 7.0)
		var played := index + first + 1 < s.wave
		var now := index + first + 1 == s.wave
		# Played waves are filled honey beads, waves to come are cream beads, and the
		# current one is a white bead in a warm glow; a soft plum halo keeps all of them countable
		# over a bright patch of the room.
		track.draw_circle(centre, 4.8, Color(0.4, 0.22, 0.32, 0.5))
		if now:
			track.draw_circle(centre, 6.0, Color(1.0, 0.8, 0.45, 0.4))
			track.draw_arc(centre, 4.6, 0.0, TAU, 20, Color(0.98, 0.72, 0.36), 1.8, true)
			track.draw_circle(centre, 3.2, Color(1.0, 0.98, 0.92))
		elif played:
			track.draw_circle(centre, 3.4, Color(0.98, 0.74, 0.38))
		else:
			track.draw_circle(centre, 3.0, Color(1.0, 0.95, 0.86, 0.85))


func _draw() -> void:
	draw_style_box(_plate, Rect2(Vector2.ZERO, size))
	var centre := Vector2(size.y * 0.50, size.y * 0.50)
	var radius := size.y * 0.41
	draw_circle(centre, radius, Plush.HONEY, true, -1.0, true)
	draw_circle(centre, radius - 3, Plush.CREAM, true, -1.0, true)
	var icon := Sheets.still(_face if not _face.is_empty() else "nap_spot", 96)
	if icon != null:
		draw_texture_rect(
			icon, Rect2(centre - Vector2.ONE * radius, Vector2.ONE * radius * 2), false
		)
	var width := size.x - size.y - 14.0
	var left := size.y + 2.0
	var top := size.y * 0.5 - (12.0 if _life >= 0.0 else 4.0)
	var font := Plush.display()
	var title_size := Plush.fit_text(font, _title, width, 19)
	draw_string(
		font, Vector2(left, top), _title, HORIZONTAL_ALIGNMENT_LEFT, width, title_size, Plush.HONEY
	)
	var small := Plush.fit_text(Plush.bold(), _line, width, 15)
	draw_string(
		Plush.bold(),
		Vector2(left, top + 21),
		_line,
		HORIZONTAL_ALIGNMENT_LEFT,
		width,
		small,
		Plush.CREAM
	)
	if _life >= 0.0:
		var start := Vector2(left, size.y - 13)
		draw_line(start, start + Vector2(width, 0), Plush.INK, 7.0)
		draw_line(start, start + Vector2(width * _life, 0), Color("ff947c"), 6.0)
