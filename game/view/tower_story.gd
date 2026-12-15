extends Control
## Opening and end screens live outside the run. Only the player's final choice issues a command.
signal chosen(action: String)
signal startled

const Scout = preload("res://game/view/scout_report.gd")
const Art = preload("res://game/view/art.gd")
const Village = preload("res://game/view/village_scene.gd")
const Plush = preload("res://game/view/plush.gd")
const Session = preload("res://game/session.gd")
const TowerData = preload("res://definitions/tower.gd")
const CREAM := Color("fff3dc")
const PLUM := Color("412b49")

var _logo := TextureRect.new()
var _heading := Label.new()
var _line := Label.new()
var _primary := Button.new()
var _secondary := Button.new()
var _clock := 0.0
var _descending := false
var _outcome := ""
var _floors := ""
var _evening := false
var _action := ""
var _replay := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	clip_contents = true
	_logo.texture = Village.texture("title_patch")
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_logo)
	for label: Label in [_heading, _line]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", Plush.bold())
		label.add_theme_color_override("font_color", CREAM)
		label.add_theme_color_override("font_outline_color", PLUM)
		label.add_theme_constant_override("outline_size", 5)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(label)
	_heading.add_theme_font_override("font", Plush.display())
	_heading.add_theme_color_override("font_color", Plush.HONEY)
	_heading.add_theme_constant_override("outline_size", 12)
	_line.add_theme_stylebox_override("normal", Plush.plate(0.94, 15.0))
	_line.add_theme_constant_override("outline_size", 0)
	_line.add_theme_constant_override("line_spacing", -2)
	for button: Button in [_primary, _secondary]:
		button.add_theme_font_override("font", Plush.display())
		button.add_theme_font_size_override("font_size", 23)
		add_child(button)
	Plush.primary(_primary)
	for state: String in ["normal", "hover", "pressed"]:
		_secondary.add_theme_stylebox_override(state, Plush.key(Plush.FELT, state))
	_secondary.add_theme_color_override("font_color", CREAM)
	_primary.pressed.connect(_proceed)
	_secondary.pressed.connect(func() -> void: chosen.emit(_replay))
	resized.connect(_layout)
	_layout()
	hide()


func dismiss() -> void:
	_primary.disabled = true
	var lift := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	lift.tween_property(self, "position:y", -size.y, 0.56)
	lift.tween_callback(hide)


func present(session: Session) -> void:
	position = Vector2.ZERO
	_primary.disabled = false
	var s := session.view()
	_outcome = session.phase()
	var count := ceili(float(s.last_wave()) / TowerData.WAVES_PER_FLOOR)
	_floors = "five" if count == 5 else str(count)
	_evening = _outcome == "VICTORY" or s.floors.size() >= 3
	_clock = 0.0
	_descending = false
	_secondary.visible = _outcome in ["VICTORY", "FAILURE"]
	_replay = "fresh"
	_secondary.text = "New tower"
	match _outcome:
		"VICTORY":
			_heading.text = "The perfect nap"
			_line.text = (
				"The whole tower is yours again.\n"
				+ "Let the Human rearrange the tower for a harder run?"
			)
			_action = "human_prestige"
			_primary.text = "Rearrange the tower"
		"FAILURE":
			_heading.text = "Nap interrupted"
			_line.text = "Floor %d  ·  Wave %d\n%s" % [s.floors.size(), s.wave, _tip(session)]
			_action = "retry" if s.prestige_generation == 0 else "fresh"
			_primary.text = "Try this tower again" if _action == "retry" else "New tower"
			_secondary.visible = _action == "retry"
		_:
			_heading.text = "Cat Tower"
			_line.text = "The softest bed. The highest perch.\nJust as you drift off…"
			if s.prestige_generation > 0:
				_line.text = "The Human moved the furniture again.\nNew rooms, new crew, tougher visitors."
			_action = "descend"
			_primary.text = "What’s that rumble?"
	show()
	if _outcome in ["VICTORY", "FAILURE"]:
		position.y = -size.y
		var land := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		land.tween_property(self, "position:y", 0.0, 0.49)
	_layout()
	_layout.call_deferred()


func _tip(session: Session) -> String:
	if session.run.preview.has("boss"):
		var guards := Scout.bed_guards(session.view().floors[-1])
		if guards == 0:
			var idle := Scout.idle_guard(session.view().floors[-1])
			if not idle.is_empty():
				return idle + ". Select the defender marked ! and tap Crew."
			return "Place a defender on a gold ring by the bed and assign a kitten."
		if guards == 1:
			return "Try two defenders by the bed. Refresh Power before its timer runs out."
	match session.run.preview.get("boss", ""):
		"Chonkinator":
			return "Save a laser pointer for Chonkinator. He’ll chase the dot instead."
		"Vacuum":
			return "Watch the Vacuum’s cord. Unplug it as soon as it shows."
	return "Cover the paths from every entrance. A green number shows how many steps are in reach."


func _proceed() -> void:
	if _action == "descend":
		_descending = true
		startled.emit()
		_clock = 0.0
		_heading.text = "Paws downstairs!"
		_line.text = (
			"Wind-up mice are climbing the tower! "
			+ "Defend your bed and take back all %s floors." % _floors
		)
		_primary.text = "Defend the nap"
		_action = "play"
		_layout()
		return
	chosen.emit(_action)


func _layout() -> void:
	var tall := size.y > size.x
	var width := minf(530.0, size.x - 42.0 if tall else size.x * 0.39)
	var x := size.x * (0.50 if tall else 0.765)
	var left := x - width * 0.5
	var opening := _action == "descend" and _logo.texture != null
	_logo.visible = opening
	_heading.visible = not opening
	_heading.add_theme_font_size_override("font_size", 38 if tall else 49)
	_line.add_theme_font_size_override("font_size", 19 if tall else 22)
	var y := (size.y - 100 if tall else size.y * 0.745) - (75 if _secondary.visible else 0)
	_line.position = Vector2(left, y - 162.0)
	_line.size = Vector2(width, 124.0)
	var top := 70.0 if tall else maxf(76, _line.position.y - width * 0.67 - 28.0)
	_logo.position = Vector2(left, top)
	_logo.size = Vector2(width, size.y * 0.225 if tall else _line.position.y - top - 16.0)
	_heading.position = Vector2(left, top if tall else _line.position.y - 176)
	_heading.size = Vector2(width, 108.0 if tall else 165.0)
	for button: Button in [_primary, _secondary]:
		button.size = Vector2(minf(width, 342.0), 62.0)
		button.position = Vector2(x - button.size.x * 0.5, y)
		y += 76.0


func _process(delta: float) -> void:
	if visible:
		_clock += delta
		queue_redraw()


func _picture(texture: Texture2D, center: Vector2, width: float) -> void:
	if texture == null:
		return
	var extent := texture.get_size() * width / texture.get_width()
	draw_texture_rect(texture, Rect2(center - extent * 0.5, extent), false)


func _draw() -> void:
	var room := Village.texture("room_evening" if _evening else "room_backdrop")
	var travel := smoothstep(0.32, 1.48, _clock) if _descending else 0.0
	var shake := sin(_clock * 55.0) * maxf(0.0, 1.0 - _clock * 1.65) if _descending else 0.0
	var tall := size.y > size.x
	if room != null:
		var cover := maxf(size.x, size.y * room.get_width() / room.get_height())
		_picture(room, size * 0.5 - Vector2(0, travel * 30.0), cover * 1.12)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.11, 0.05, 0.14, 0.24 + 0.13 * travel))
	for i in 34:
		var dust := Vector2(
			fposmod(i * 137.0 + _clock * 8.0, size.x), fposmod(i * 87.0 - _clock * 12.0, size.y)
		)
		draw_circle(dust, 1.5 + i % 3, Color(1.0, 0.87, 0.6, 0.36))
	if _outcome == "VICTORY":
		_home(tall)
		return
	# The camera backs away and drops to the next storey as the kitten wakes up.
	var width := minf(size.x * 0.66, size.y * 1.15)
	var top := size.y * 0.11
	if tall:
		width = minf(size.x * 1.18, size.y * 0.63)
		top = size.y * (0.305 if _logo.visible or _descending else 0.22)
	var target := size.y - 273.0 if tall else size.y * 0.845
	width = lerpf(width, minf(width, size.y * (0.50 if tall else 0.824)), travel)
	top = lerpf(top, target - width * 1.025, travel)
	var centre := Vector2(size.x * (0.50 if tall else 0.306) + shake * 9.0, top + shake * 3.0)
	var storey := Village.texture("tower_slice")
	for i in range(2, -1, -1):
		_picture(storey, centre + Vector2(0, width * (0.825 + i * 0.385)), width * 0.82)
	var awake := _outcome == "FAILURE" or (_descending and _clock > 0.15)
	var perch := Village.texture("perch_awake" if awake else "perch_asleep")
	_picture(perch, centre + Vector2(0, width / 3), width)
	if awake:
		if _descending:
			_invaders(centre, width)
	else:
		_dream(centre, width)


## At the end the camera reveals every nap spot, all the way down to the rug.
func _home(tall: bool) -> void:
	var home := Village.texture("tower_reclaimed")
	if home == null:
		return
	var before := _heading.get_rect().end.y if tall else 20.0
	var after := _line.position.y - 12.0 if tall else size.y - 20.0
	var width := minf(
		size.x * (0.95 if tall else 0.53), (after - before) * home.get_width() / home.get_height()
	)
	var centre := Vector2(size.x * (0.5 if tall else 0.29), (before + after) * 0.5)
	var pull_back := 1.0 - smoothstep(0.0, 1.35, _clock)
	_picture(home, centre + Vector2(0, width * 0.08 * pull_back), width * (1.0 + 0.22 * pull_back))
	_dream(centre - Vector2(0, width * 0.4), width * 0.78)


func _dream(centre: Vector2, width: float) -> void:
	for i in 3:
		var t := fposmod(_clock / 3.6 + i / 3.0, 1.0)
		var drift := Vector2(0.245 + 0.095 * t + sin(t * TAU) * 0.015, 0.16 - 0.2 * t)
		var where := centre + width * drift
		var points := int(width * (0.026 + t * 0.025))
		var fade := sin(t * PI)
		draw_string_outline(Plush.display(), where, "z", 0, -1, points, 6, Color(PLUM, fade))
		draw_string(Plush.display(), where, "z", 0, -1, points, Color(CREAM, fade))


func _invaders(centre: Vector2, width: float) -> void:
	var mouse := Art.texture("mouse")
	for i in 3:
		var t := _clock - 0.62 - i * 0.23
		var x := (i - 1) * 0.17 - 0.4 * (1.0 - smoothstep(0, 0.75, t))
		var bounce := 0.01 * absf(sin(t * 7.0))
		var at := centre + width * Vector2(x, 0.94 - bounce)
		_picture(mouse, at, width * 0.176 * smoothstep(0, 0.36, t))
