extends Control
## A short hint on hold, or an explicit action card that blocks the board until dismissed.

const Plush = preload("res://game/view/plush.gd")
const Sheets = preload("res://game/view/sheets.gd")
const ItemCard = preload("res://game/view/item_card.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Session = preload("res://game/session.gd")

var _card := Label.new()
var inspection: ColorRect
var _hold := 0
var _held := false
var session: Session


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_theme_font_size_override("font_size", 18)
	_card.custom_minimum_size = Vector2(300, 0)
	_card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card.add_theme_stylebox_override("normal", Plush.plate(0.96, 12.0))
	_card.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_card.visible = false
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_card)
	_card.z_index = 10


func fit(at: Vector2) -> void:
	_card.position = at


func clear() -> void:
	_hold += 1
	_held = false
	_card.hide()
	close()


func item(title: String, kind: String, verb: String, action: Callable) -> void:
	var detail := ItemCard.describe(kind)
	var body := detail.trim_prefix(detail.get_slice("\n", 0) + "\n")
	if EconomyData.is_station(kind):
		body += "\nBuild on a free lot in Floor view."
	if not action.is_valid():
		if verb == "Use":
			body += (
				"\nNo uses left."
				if session.view().consumables.get(kind, 0) == 0
				else "\nUnavailable right now."
			)
		else:
			body += "\nYou have %d fish." % session.view().fish
	present(title, body, Sheets.still(kind, 128), verb, action)


func close() -> void:
	if is_instance_valid(inspection):
		inspection.hide()
		inspection.queue_free()
		inspection = null


func present(
	title: String, body: String, picture: Texture2D, verb: String, action: Callable
) -> void:
	close()
	move_to_front()
	inspection = ColorRect.new()
	inspection.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inspection.color = Color(0.1, 0.06, 0.12, 0.7)
	inspection.theme = Plush.button_theme()
	inspection.z_index = 20
	add_child(inspection)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inspection.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Plush.plate(1.0, 20))
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	column.custom_minimum_size.x = 332
	panel.add_child(column)
	var icon := TextureRect.new()
	icon.texture = picture
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size.y = 96
	column.add_child(icon)
	for heading: bool in [true, false]:
		var line := Label.new()
		line.text = title if heading else body
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.add_theme_font_override("font", Plush.display() if heading else Plush.bold())
		line.add_theme_font_size_override("font_size", 26 if heading else 19)
		line.add_theme_color_override("font_color", Plush.HONEY if heading else Color.WHITE)
		column.add_child(line)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	column.add_child(buttons)
	for confirm: bool in [false, true]:
		var button := Button.new()
		button.text = verb if confirm else "Close"
		button.custom_minimum_size = Vector2(148, 56)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(close)
		button.accessibility_description = verb if confirm else "Back to the game"
		button.tooltip_text = button.accessibility_description if size.x >= size.y else ""
		if confirm:
			Plush.primary(button)
			button.disabled = not action.is_valid()
			if not button.disabled:
				button.pressed.connect(action)
		buttons.add_child(button)


func unless_held(action: Callable) -> void:
	if _held:
		_held = false
		return
	action.call()


func hold_input(event: InputEvent, description: String) -> void:
	var mouse := event as InputEventMouseButton
	if mouse != null:
		if mouse.button_index != MOUSE_BUTTON_LEFT:
			return
	elif not event is InputEventScreenTouch:
		return
	_hold += 1
	if not event.is_pressed():
		return
	_held = false
	if description.is_empty():
		return
	var mine := _hold
	await get_tree().create_timer(0.45).timeout
	if mine == _hold:
		_held = true
		_card.text = description
		_card.visible = true
		# It clears itself, so a hint never sits over the counters.
		var shown_at := mine
		await get_tree().create_timer(3.5).timeout
		if shown_at == _hold or _card.text == description:
			_card.visible = false
