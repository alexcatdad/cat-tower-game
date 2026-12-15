extends CanvasLayer
## A text log over the game in debug builds. By default it reads as a player log (player_log.gd:
## the latest happenings in item names, no ids, cells, ticks or JSON). F3 cycles to the raw log
## (every event with its tick, each command with its error, engine errors and warnings), then
## hides it, then back to the player log. It never takes input.

const Event = preload("res://sim/event.gd")
const PlayerLog = preload("res://game/view/player_log.gd")
const Plush = preload("res://game/view/plush.gd")
const Presentation = preload("res://tools/presentation.gd")

const LINES := 8
const TOGGLE_KEY := KEY_F3


## Collects engine errors and warnings. The engine may call it from any thread.
class Catcher:
	extends Logger
	var lines: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace]
	) -> void:
		var kind := "WARNING" if error_type == ERROR_TYPE_WARNING else "ERROR"
		var text := rationale if not rationale.is_empty() else code
		_add("%s: %s (%s:%d %s)" % [kind, text, file.get_file(), line, function])

	func _log_message(_message: String, _error: bool) -> void:
		pass

	func _add(text: String) -> void:
		mutex.lock()
		lines.append(text)
		mutex.unlock()

	func take() -> Array[String]:
		mutex.lock()
		var taken := lines
		lines = []
		mutex.unlock()
		return taken


var _catcher := Catcher.new()
var _lines: Array[String] = []
var _player_lines: Array[String] = []
var _raw := false
var _label := Label.new()
## Hidden until the first line, so an empty log leaves no dark bar on screen.
var _plate := PanelContainer.new()


func _init() -> void:
	layer = 100
	visible = OS.is_debug_build()
	var plate := _plate
	plate.visible = false
	plate.add_theme_stylebox_override("panel", Plush.plate(0.7, 8.0))
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Bottom left, growing upward, clear of the legend at the top.
	plate.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	plate.offset_left = 12
	plate.offset_bottom = -12
	plate.custom_minimum_size = Vector2(440, 0)
	_label.custom_minimum_size = Vector2(428, 0)
	_label.add_theme_font_size_override("font_size", 12)
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(_label)
	add_child(plate)
	OS.add_logger(_catcher)


## Keeps the log above a panel that covers the bottom of the window (the phone layout).
func lift(bottom: float) -> void:
	_plate.offset_bottom = -12.0 - bottom


func _exit_tree() -> void:
	OS.remove_logger(_catcher)


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == TOGGLE_KEY:
		if not visible:
			visible = true
			_raw = false
		elif not _raw:
			_raw = true
		else:
			visible = false
		_show()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	var caught := _catcher.take()
	if not caught.is_empty():
		_push(caught, [])


## Adds the events that are not per-tick detail.
func on_events(events: Array[Event]) -> void:
	var shown: Array[String] = []
	var told: Array[String] = []
	for event in events:
		if not event.is_detail():
			var text := Presentation.event_message(event, Presentation.DEFAULT_LOCALE)
			shown.append("[%d] %s" % [event.tick, text if not text.is_empty() else event.code])
		var line := PlayerLog.event_line(event, Presentation.DEFAULT_LOCALE)
		if not line.is_empty():
			told.append(line)
	_push(shown, told)


## Adds a command and its error, if it had one.
func on_reply(command: Dictionary, error: String) -> void:
	var line := "> %s" % JSON.stringify(command)
	var added: Array[String] = [line if error.is_empty() else "%s  ERROR %s" % [line, error]]
	_push(added, [])


## Adds raw lines, and the player's lines of the same happenings.
func _push(added: Array[String], told: Array[String]) -> void:
	_lines.append_array(added)
	_player_lines.append_array(told)
	if _lines.size() > LINES:
		_lines = _lines.slice(_lines.size() - LINES)
	if _player_lines.size() > LINES:
		_player_lines = _player_lines.slice(_player_lines.size() - LINES)
	_show()


func _show() -> void:
	var shown := _lines if _raw else _player_lines
	_label.text = "\n".join(shown)
	_plate.visible = not shown.is_empty()
