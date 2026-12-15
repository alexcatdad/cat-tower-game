extends CanvasLayer

const Plush = preload("res://game/view/plush.gd")

signal chosen(action: String)

var _cancel: Button


func _ready() -> void:
	layer = 99
	hide()
	var shade := ColorRect.new()
	shade.color = Color(0.13, 0.06, 0.12, 0.62)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var plate := PanelContainer.new()
	plate.theme = Plush.button_theme()
	plate.add_theme_stylebox_override("panel", Plush.plate(0.99, 22.0))
	center.add_child(plate)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	plate.add_child(column)
	var title := Label.new()
	title.text = "Restart this run?"
	title.add_theme_font_override("font", Plush.display())
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Plush.HONEY)
	column.add_child(title)
	var description := Label.new()
	description.text = "Current progress will be lost."
	column.add_child(description)
	for action: String in ["retry", "fresh", "cancel"]:
		var button := Button.new()
		var labels := {"retry": "Retry this tower", "fresh": "New tower", "cancel": "Cancel"}
		button.text = labels[action]
		button.custom_minimum_size.y = 52.0
		button.pressed.connect(_choose.bind(action))
		column.add_child(button)
		if action == "cancel":
			_cancel = button
	for index in column.get_child_count() - 3:
		var button := column.get_child(index + 2) as Button
		var previous := column.get_child(2 + posmod(index - 1, 3)) as Button
		var next := column.get_child(2 + posmod(index + 1, 3)) as Button
		button.focus_previous = button.get_path_to(previous)
		button.focus_neighbor_top = button.focus_previous
		button.focus_neighbor_left = button.focus_previous
		button.focus_next = button.get_path_to(next)
		button.focus_neighbor_bottom = button.focus_next
		button.focus_neighbor_right = button.focus_next


func present() -> void:
	show()
	_cancel.grab_focus()


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_choose("cancel")


func _choose(action: String) -> void:
	hide()
	chosen.emit(action)
