extends ColorRect
## A short look back at the ledge just cleared, or a dive to the next one.
## All floor changes have already happened in Session before this overlay plays.
const Tower = preload("res://game/view/tower_view.gd")
const Plush = preload("res://game/view/plush.gd")

const Village = preload("res://game/view/village_scene.gd")

var _map := Tower.new()
var _title := Label.new()
var _motion: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	clip_contents = true
	color = Color("372439")
	var room := TextureRect.new()
	room.texture = Village.texture("room_evening")
	room.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	room.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	room.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	room.modulate = Color("745262")
	room.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(room)
	add_child(_map)
	_map.set_process_unhandled_input(false)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_override("font", Plush.display())
	_title.add_theme_font_size_override("font_size", 28)
	_title.add_theme_constant_override("outline_size", 9)
	_title.add_theme_color_override("font_outline_color", Color("412b49"))
	_title.add_theme_color_override("font_color", Plush.HONEY)
	_title.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_title)
	resized.connect(hide)
	hide()


func play(descending: bool) -> void:
	if _motion != null:
		_motion.kill()
	var index := _map.shown_index()
	_title.text = ("Down to floor %d" if descending else "Floor %d reclaimed!") % (index + 1)
	_title.size = Vector2(size.x, 50)
	_map.fit(Rect2(0, 0, size.x, size.y + 48), true, true)
	for child in _map.get_children():
		(child as Control).hide()
	var ledge: float = Tower.LEDGES[index % Tower.LEDGES.size()]
	var center := _map._tree.position + _map._tree.size * Vector2(0.5, ledge)
	var close := size * 0.5 - center * 1.8
	var wide := Vector2(0, (size.y - 90) * 0.5 - _map._tree.get_center().y)
	_map.position = wide if descending else close
	_map.scale = Vector2.ONE if descending else Vector2.ONE * 1.8
	_map.show()
	# Carry the map up past the player as the camera travels down the tower.
	position.y = 0.0
	show()
	_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_title.position.y = size.y
	_motion.tween_property(_title, "position:y", size.y - 78, 0.26).set_ease(Tween.EASE_OUT)
	_motion.parallel().tween_property(_map, "position", close if descending else wide, 0.72)
	_motion.parallel().tween_property(
		_map, "scale", Vector2.ONE * (1.8 if descending else 1.0), 0.72
	)
	_motion.tween_interval(0.13)
	_motion.tween_property(self, "position:y", -size.y, 0.34)
	_motion.tween_callback(hide)


func _gui_input(event: InputEvent) -> void:
	if event.is_pressed() and (event is InputEventMouseButton or event is InputEventScreenTouch):
		accept_event()
		hide()
