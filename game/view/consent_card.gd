extends CanvasLayer
## The first-launch question of a release build: may the game keep a log of this play and send
## it to the developer? It covers the screen until the tester answers, and nothing is recorded
## before a yes.

const Plush = preload("res://game/view/plush.gd")

const QUESTION := (
	"Share your moves, wave results, frame rate and errors with the developer? "
	+ "The game sends the log next time you open it. It excludes names, accounts "
	+ "and personal files. Logs are deleted after 90 days."
)
const CHANGE_HINT := "\n\nTo change this later, pause a wave and tap Play data."
## The question's widest line, and its gap to each screen edge with the plate's margins.
const TEXT_WIDTH := 440.0
const EDGE := 36.0

signal answered(yes: bool)

var _text := Label.new()


func _init() -> void:
	layer = 100
	var shade := ColorRect.new()
	shade.color = Color(0.13, 0.06, 0.12, 0.62)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override("panel", Plush.plate(0.99, 22.0))
	plate.theme = Plush.button_theme()
	center.add_child(plate)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	plate.add_child(column)
	var title := Label.new()
	title.text = "Share play data?"
	title.add_theme_font_override("font", Plush.display())
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Plush.HONEY)
	column.add_child(title)
	_text.text = QUESTION + CHANGE_HINT
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_font_size_override("font_size", 18)
	column.add_child(_text)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)
	for choice: bool in [true, false]:
		var button := Button.new()
		button.custom_minimum_size = Vector2(144, 52)
		button.text = "Yes, share" if choice else "No thanks"
		button.pressed.connect(_answer.bind(choice))
		buttons.add_child(button)


func _ready() -> void:
	get_viewport().size_changed.connect(_fit)
	_fit()


## Narrows the question on a screen too small for its full width, such as a phone held upright.
func _fit() -> void:
	var room := get_viewport().get_visible_rect().size.x - 2.0 * EDGE
	_text.custom_minimum_size = Vector2(minf(TEXT_WIDTH, room), 0)


func _answer(yes: bool) -> void:
	answered.emit(yes)
	queue_free()
