extends ColorRect
## Browsing crew is read-only. Only a final choice moves a kitten or empties a post.
signal chosen(command: Dictionary)

const Art = preload("res://game/view/art.gd")
const Plush = preload("res://game/view/plush.gd")
const Economy = preload("res://definitions/economy.gd")
const RunState = preload("res://sim/state/run_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const PAGE := 5

var _state: RunState
var _post: ElementState
var _available: Array[int] = []
var _duty: Dictionary[int, String] = {}
var _query := ""
var _stack := VBoxContainer.new()
var _title := Label.new()
var _current := Label.new()
var _search := LineEdit.new()
var _list := VBoxContainer.new()
var _pager := HBoxContainer.new()
var _clear := Button.new()


func _init() -> void:
	hide()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color(0.1, 0.06, 0.12, 0.67)
	theme = Plush.button_theme()
	resized.connect(_refresh_tips)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 390
	panel.add_theme_stylebox_override("panel", Plush.plate(1.0, 18))
	center.add_child(_stack)
	_stack.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_override("font", Plush.display())
	_title.add_theme_font_size_override("font_size", 25)
	_title.add_theme_color_override("font_color", Plush.HONEY)
	column.add_child(_title)
	_current.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_current.add_theme_font_size_override("font_size", 17)
	column.add_child(_current)
	_search.placeholder_text = "Find kitten by number"
	_search.clear_button_enabled = true
	_search.max_length = 9
	var field := Plush.key(Color("332238"), "normal", 10)
	field.set_border_width_all(1)
	field.border_color = Color("ac7c7a")
	_search.add_theme_stylebox_override("normal", field)
	_search.add_theme_color_override("font_placeholder_color", Color("e4cbbf"))
	_search.text_submitted.connect(func(_text: String) -> void: _search.release_focus())
	_search.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_search.custom_minimum_size.y = 48
	_search.text_changed.connect(_filter)
	column.add_child(_search)
	_list.add_theme_constant_override("separation", 6)
	column.add_child(_pager)
	column.add_child(_list)
	var footer := HBoxContainer.new()
	column.add_child(footer)
	_key(footer, _clear, "Leave empty", _choose.bind(-1), "Leave this post without a kitten.")
	_key(footer, Button.new(), "Cancel", hide, "Keep the crew as it is.")


func _refresh_tips() -> void:
	for button: Button in find_children("*", "Button", true, false):
		button.tooltip_text = "" if size.y > size.x else button.accessibility_description


func present(state: RunState, post: ElementState, choices: Array, item: String) -> void:
	_state = state
	_post = post
	_title.text = "%s crew" % item
	_current.text = "No kitten on duty"
	if post.kitten >= 0:
		_current.text = "On duty  " + Art.crew_detail(state.kittens[post.kitten])
	_duty.clear()
	for i in state.floors.size():
		for other in state.floors[i].elements:
			if other.kitten >= 0:
				var entry: Dictionary = Economy.ELEMENTS[other.kind]
				var label: String = entry.get("label", other.kind)
				_duty[other.kitten] = "%s · F%d" % [label.capitalize(), i + 1]
	_available.clear()
	for id: int in choices:
		if id >= 0 and id != post.kitten:
			_available.append(id)
	_available.sort_custom(_free_first)
	_clear.visible = choices.has(-1)
	_search.text = ""
	_search.visible = _available.size() > PAGE
	# Keep search and paging still while the panel shrinks around a short result.
	_stack.custom_minimum_size.y = 728.0 if _search.visible else 0.0
	_filter("")
	show()


func _free_first(a: int, b: int) -> bool:
	if _duty.has(a) != _duty.has(b):
		return not _duty.has(a)
	var delta := _state.kittens[a].xp - _state.kittens[b].xp
	return delta > 0 if delta != 0 else a < b


func _filter(text: String) -> void:
	_query = text.strip_edges().trim_prefix("#")
	_show_page(0)


func _show_page(page: int) -> void:
	for box: BoxContainer in [_list, _pager]:
		for child in box.get_children():
			box.remove_child(child)
			child.queue_free()
	var ids := _available
	if not _query.is_empty():
		ids = []
		if _query.is_valid_int() and _available.has(_query.to_int()):
			ids.append(_query.to_int())
	if ids.is_empty():
		var empty := Label.new()
		empty.text = "No other eligible kitten" if _query.is_empty() else "Kitten unavailable"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list.add_child(empty)
	var first := page * PAGE
	for i in range(first, mini(first + PAGE, ids.size())):
		var id := ids[i]
		var kitten := _state.kittens[id]
		var button := Button.new()
		var text := "%s\n%s" % [Art.crew_detail(kitten), Art.crew_name(kitten)]
		text += "\nMove from " + _duty[id] if _duty.has(id) else " · Free"
		_key(_list, button, text, _choose.bind(id), text)
		button.icon = Art.crew_face(kitten)
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 58)
		button.custom_minimum_size.y = 82 if _duty.has(id) else 68
		button.add_theme_font_size_override("font_size", 15)
		button.set_meta("kitten", id)
		if i == 0 and not _duty.has(id):
			Plush.primary(button)
	_pager.visible = ids.size() > PAGE
	if _pager.visible:
		@warning_ignore("integer_division")
		var last := (ids.size() - 1) / PAGE
		_key(_pager, Button.new(), "Previous", _show_page.bind(page - 1), "Previous kittens").disabled = (
			page == 0
		)
		var number := Label.new()
		number.text = "  %d / %d  " % [page + 1, last + 1]
		_pager.add_child(number)
		_key(_pager, Button.new(), "Next", _show_page.bind(page + 1), "Next kittens").disabled = (
			page == last
		)
	_refresh_tips()


func _choose(id: int) -> void:
	if not visible:
		return
	hide()
	chosen.emit({"op": "assign", "id": _post.id, "kitten": id})


static func _key(
	parent: Control, button: Button, text: String, action: Callable, tip: String
) -> Button:
	button.text = text
	button.accessibility_description = tip
	button.tooltip_text = tip
	button.custom_minimum_size.y = 48
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	parent.add_child(button)
	return button
