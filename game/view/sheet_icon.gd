extends Control
## A small animated icon drawn from a sprite sheet (art/export), for HUD counters.
## It plays a resting loop and a one-shot state on request, then returns to resting.

const Sheets = preload("res://game/view/sheets.gd")

var element := ""
var section_state := "resting"
var _once: Sheets.Sheet = null
var _once_at := 0.0
var _clock := 0.0


func _init(p_element: String = "", side: float = 40.0) -> void:
	element = p_element
	custom_minimum_size = Vector2(side, side)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Plays a one-shot state (gained, spent, stolen, ...) once, then rests again.
func flash(state: String) -> void:
	var sheet := Sheets.find(element, state)
	if sheet != null:
		_once = sheet
		_once_at = _clock


func _process(delta: float) -> void:
	_clock += delta
	queue_redraw()


func _draw() -> void:
	var sheet := _once
	var time := _clock - _once_at
	if sheet == null or time * sheet.fps >= sheet.frames:
		_once = null
		sheet = Sheets.find(element, section_state)
		time = _clock
	if sheet == null:
		return
	# The cell is scaled to this control and centred in it, wherever the sheet's anchor sits
	# (some alert icons anchor at their foot, which would push them up out of the bar).
	var factor := minf(size.x / sheet.cell.x, size.y / sheet.cell.y)
	draw_set_transform(size * 0.5, 0.0, Vector2.ONE * factor)
	Sheets.draw(self, sheet, "FRONT", time, sheet.anchor - sheet.cell * 0.5)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
