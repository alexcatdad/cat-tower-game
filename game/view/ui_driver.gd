extends Node
## Test driver for the graphical client. Off unless CAT_TOWER_UI is set (see main.gd).
## It sends real input events (mouse, touch, wheel, keys) to the running scene and reads the
## screen the way a player does, so a dead button, a crash on selecting an item or a station
## with no way to place it shows up exactly as it would under a finger.
##
## Two modes, picked by CAT_TOWER_UI:
##   scenario:NAME   runs tests/ui_scenarios.gd NAME, writes a JSON report to CAT_TOWER_UI_REPORT
##                   and quits non-zero on any finding.
##   remote:DIR      serves JSON commands dropped in DIR/in/N.json, answers in DIR/out/N.json
##                   (see tools/ui_session.py). Used by the blind testers, who only get pictures.

const Session = preload("res://game/session.gd")
const Hud = preload("res://game/view/hud.gd")
const BoardView = preload("res://game/view/board_view.gd")
const CameraRig = preload("res://game/view/camera_rig.gd")
const StationsView = preload("res://game/view/stations_view.gd")
const TowerView = preload("res://game/view/tower_view.gd")
const Iso = preload("res://game/view/iso.gd")
const Scenarios = preload("res://tests/ui_scenarios.gd")

## Frames to let the scene settle after an input before reading it back.
const SETTLE_FRAMES := 3


## Collects engine errors (script errors, failed loads, bad parses) as they are logged.
class Capture:
	extends Logger
	var lines: Array[String] = []
	var _mutex := Mutex.new()

	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type == Logger.ERROR_TYPE_WARNING:
			return
		_mutex.lock()
		lines.append(
			(
				"%s (%s:%d in %s)"
				% [rationale if not rationale.is_empty() else code, file, line, function]
			)
		)
		_mutex.unlock()

	func take() -> Array[String]:
		_mutex.lock()
		var taken := lines
		lines = []
		_mutex.unlock()
		return taken


var session: Session
var hud: Hud
var board: BoardView
var rig: CameraRig
var stations: StationsView
var tower: TowerView
var capture := Capture.new()
## Everything a scenario found wrong: {"kind", "detail"}.
var findings: Array[Dictionary] = []
## Every input and check, in order, for the audit trail.
var journal: Array[String] = []
## Texts of every button seen on screen, so a scenario can tell which commands have a button.
var seen_buttons: Dictionary[String, bool] = {}
var _mode := ""
var _show_view := Callable()
var _remote_dir := ""
## The next command number and the one being answered survive a scene reload (the "new run"
## button reloads the scene, and the new driver must neither replay the old commands nor leave
## the one that reloaded it unanswered).
static var _remote_next := 1
static var _remote_open := -1
var _gone := false


## What a button says: its text, or the name it keeps when a picture replaces the text.
static func label(button: Button) -> String:
	return button.get_meta("label", button.text)


func setup(
	p_session: Session,
	p_hud: Hud,
	p_board: BoardView,
	p_rig: CameraRig,
	p_stations: StationsView,
	p_tower: TowerView,
	p_show_view: Callable
) -> void:
	session = p_session
	hud = p_hud
	board = p_board
	rig = p_rig
	stations = p_stations
	tower = p_tower
	_show_view = p_show_view


static func _driver_env(variable: String) -> String:
	return OS.get_environment(variable) if OS.is_debug_build() else ""


func _ready() -> void:
	OS.add_logger(capture)
	# A headless window can come up tiny; a scenario wants the size of a MacBook Air window.
	var size := get_window().size
	var wanted := Vector2i(1470, 956)
	var env_size := _driver_env("CAT_TOWER_UI_SIZE").split("x")
	if env_size.size() == 2 and env_size[0].is_valid_int() and env_size[1].is_valid_int():
		wanted = Vector2i(env_size[0].to_int(), env_size[1].to_int())
	if size != wanted:
		get_window().size = wanted
	_mode = _driver_env("CAT_TOWER_UI")
	if _mode.begins_with("scenario:"):
		_run_scenario(_mode.trim_prefix("scenario:"))
	elif _mode.begins_with("remote:"):
		_remote_dir = _mode.trim_prefix("remote:")
		DirAccess.make_dir_recursive_absolute(_remote_dir.path_join("in"))
		DirAccess.make_dir_recursive_absolute(_remote_dir.path_join("out"))
		_serve()


func _exit_tree() -> void:
	_gone = true
	OS.remove_logger(capture)


# --- Findings ---------------------------------------------------------------------------------


func fail(kind: String, detail: String) -> void:
	for earlier in findings:
		if earlier.kind == kind and earlier.detail == detail:
			return
	findings.append({"kind": kind, "detail": detail})
	journal.append("FINDING %s: %s" % [kind, detail])
	printerr("UI FINDING [%s] %s" % [kind, detail])


## Turns anything the engine logged as an error since the last call into findings.
func drain_errors(context: String) -> void:
	for line in capture.take():
		fail("engine_error", "%s: %s" % [context, line])


# --- Reading the screen -----------------------------------------------------------------------


func current_view() -> String:
	return hud.view


func frames(count: int) -> void:
	for _i in range(count):
		if not await _next_frame():
			return


## Waits one frame. False when this driver left the scene tree meanwhile (a scene reload), so
## the caller stops instead of reading a tree that is gone.
func _next_frame() -> bool:
	if _gone or not is_inside_tree():
		return false
	await get_tree().process_frame
	return not _gone and is_inside_tree()


## Waits until the game clock has advanced by this many seconds at the current frame rate.
func seconds(amount: float) -> void:
	var left := amount
	while left > 0.0:
		if not await _next_frame():
			return
		left -= get_process_delta_time()


## Every button on screen that a player could press, in reading order.
func buttons() -> Array[Button]:
	var found: Array[Button] = []
	var active: Node = hud.crew if hud.crew.visible else hud
	_collect(active, found)
	for button in found:
		seen_buttons[label(button)] = true
	return found


func _collect(node: Node, into: Array[Button]) -> void:
	for child in node.get_children():
		if child.is_queued_for_deletion():
			continue
		if child is Button:
			var button: Button = child
			if button.is_visible_in_tree():
				into.append(button)
		_collect(child, into)


## The first visible button whose text contains the given text, or null.
func button(part: String) -> Button:
	for candidate in buttons():
		if label(candidate).to_lower().contains(part.to_lower()):
			return candidate
	return null


func button_texts() -> PackedStringArray:
	var texts := PackedStringArray()
	for candidate in buttons():
		texts.append(label(candidate) + (" [off]" if candidate.disabled else ""))
	return texts


func toast() -> String:
	return hud._toast.text


## Where a cell of the board floor is on screen right now.
func cell_point(cell: int) -> Vector2:
	var floor_state := board.current_floor()
	return board.get_global_transform_with_canvas() * board.position_of(cell, floor_state)


## Everything that could change on screen when something works, folded into one string.
func signature() -> String:
	var parts: Array[String] = [
		session.state_hash(),
		current_view(),
		str(session.speed),
		hud.picked,
		str(hud.selected.id if hud.selected != null else -1),
		toast(),
		board.placing,
		"%.3f|%.1f|%.1f" % [rig.zoom_factor, rig.pan.x, rig.pan.y],
		str(stations.shown_floor()),
		";".join(button_texts()),
	]
	return "|".join(parts)


# --- Input ------------------------------------------------------------------------------------


func _mouse_button(at: Vector2, index: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.global_position = at
	event.button_index = index
	event.pressed = pressed
	event.button_mask = (1 << (index - 1)) as MouseButtonMask if pressed else 0
	# Scenarios use canvas coordinates. Remote clicks come from screenshot pixels.
	get_viewport().push_input(event, _mode.begins_with("scenario:"))


func move_to(at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	get_viewport().push_input(event, _mode.begins_with("scenario:"))
	await frames(1)


## A real left click: the pointer moves there, presses and lets go.
func click(at: Vector2, index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	journal.append("click %d,%d" % [at.x, at.y])
	await move_to(at)
	_mouse_button(at, index, true)
	await frames(1)
	_mouse_button(at, index, false)
	await frames(SETTLE_FRAMES)


## A finger tap: touch down and up, delivered through the engine's touch emulation.
func tap(at: Vector2) -> void:
	journal.append("tap %d,%d" % [at.x, at.y])
	var down := InputEventScreenTouch.new()
	down.position = at
	down.pressed = true
	Input.parse_input_event(down)
	await frames(2)
	var up := InputEventScreenTouch.new()
	up.position = at
	up.pressed = false
	Input.parse_input_event(up)
	await frames(SETTLE_FRAMES)


## A finger swipe: touch down, drag events in steps, touch up, delivered like a phone's. Points are
## window pixels, like tap: what a screenshot shows.
func swipe(from: Vector2, to: Vector2, steps: int = 8) -> void:
	journal.append("swipe %d,%d -> %d,%d" % [from.x, from.y, to.x, to.y])
	var down := InputEventScreenTouch.new()
	down.position = from
	down.pressed = true
	Input.parse_input_event(down)
	await frames(2)
	var last := from
	for step in range(1, steps + 1):
		var at := from.lerp(to, float(step) / steps)
		var motion := InputEventScreenDrag.new()
		motion.position = at
		motion.relative = at - last
		Input.parse_input_event(motion)
		last = at
		await frames(1)
	var up := InputEventScreenTouch.new()
	up.position = to
	up.pressed = false
	Input.parse_input_event(up)
	await frames(SETTLE_FRAMES)


## Press, wait, let go: how the item cards open.
func hold(at: Vector2, held_seconds: float = 0.6) -> void:
	journal.append("hold %d,%d %.1fs" % [at.x, at.y, held_seconds])
	await move_to(at)
	_mouse_button(at, MOUSE_BUTTON_LEFT, true)
	await seconds(held_seconds)
	_mouse_button(at, MOUSE_BUTTON_LEFT, false)
	await frames(SETTLE_FRAMES)


## Drags with a mouse button held, in steps, the way a pan does.
func drag(
	from: Vector2, to: Vector2, index: MouseButton = MOUSE_BUTTON_RIGHT, steps: int = 6
) -> void:
	journal.append("drag %d,%d -> %d,%d" % [from.x, from.y, to.x, to.y])
	await move_to(from)
	_mouse_button(from, index, true)
	var mask := (1 << (index - 1)) as MouseButtonMask
	var last := from
	for step in range(1, steps + 1):
		var at := from.lerp(to, float(step) / steps)
		var motion := InputEventMouseMotion.new()
		motion.position = at
		motion.global_position = at
		motion.relative = at - last
		motion.button_mask = mask
		get_viewport().push_input(motion, _mode.begins_with("scenario:"))
		last = at
		await frames(1)
	_mouse_button(to, index, false)
	await frames(SETTLE_FRAMES)


func wheel(at: Vector2, up: bool, horizontal := false) -> void:
	var direction := "up" if up else "down"
	var index := MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	if horizontal:
		direction = "left" if up else "right"
		index = MOUSE_BUTTON_WHEEL_LEFT if up else MOUSE_BUTTON_WHEEL_RIGHT
	journal.append("wheel %s at %d,%d" % [direction, at.x, at.y])
	await move_to(at)
	_mouse_button(at, index, true)
	await frames(1)
	_mouse_button(at, index, false)
	await frames(SETTLE_FRAMES)


func key(code: Key) -> void:
	journal.append("key %s" % OS.get_keycode_string(code))
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		get_viewport().push_input(event)
		await frames(1)
	await frames(SETTLE_FRAMES)


## Clicks a button found by text. Returns false when there is no such enabled button.
func press(part: String) -> bool:
	var target := button(part)
	if target == null or target.disabled:
		return false
	return await click_button(target)


## Clicks a button the way a player does: when it sits in the scrolling panel below or above what
## is showing, the wheel brings it into view first. A button the wheel cannot bring into view is
## a finding, because a player could not press it either.
func click_button(target: Button) -> bool:
	var list := _scroll_list(target)
	if list != null:
		var view := list.get_global_rect().intersection(get_viewport().get_visible_rect())
		# The inventory scrolls sideways. The shop and Pack up scroll down.
		var horizontal := list.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED
		var axis := Vector2.AXIS_X if horizontal else Vector2.AXIS_Y
		var distance := INF
		while not view.encloses(target.get_global_rect()):
			var offset := target.get_global_rect().get_center()[axis] - view.get_center()[axis]
			if absf(offset) >= distance:
				break
			distance = absf(offset)
			await wheel(view.get_center(), offset < 0, horizontal)
		if not view.encloses(target.get_global_rect()):
			fail(
				"unreachable_button",
				"'%s' stays out of view after scrolling its panel" % label(target)
			)
			return false
	var previous := hud.inspector.inspection
	await click(target.get_global_rect().get_center())
	var inspection := hud.inspector.inspection
	if not is_instance_valid(inspection) or inspection == previous:
		return true
	var actions: Array[Button] = []
	_collect(inspection, actions)
	for action in actions:
		if action.text != "Close" and not action.disabled:
			await click(action.get_global_rect().get_center())
			return true
	for action in actions:
		if action.text == "Close":
			await click(action.get_global_rect().get_center())
			break
	return false


func _scroll_list(node: Control) -> ScrollContainer:
	var up := node.get_parent()
	while up != null:
		if up is ScrollContainer:
			return up
		up = up.get_parent()
	return null


## Clicks something and reports whether anything on screen or in the game changed.
func click_changes(at: Vector2) -> bool:
	var before := signature()
	await click(at)
	return signature() != before


## Lets the game run for real input time, with errors checked once it settles.
func run_until(done: Callable, limit_seconds: float) -> bool:
	var left := limit_seconds
	while left > 0.0:
		if done.call():
			return true
		if not await _next_frame():
			return false
		left -= get_process_delta_time()
	return done.call()


func screenshot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image != null:
		image.save_png(path)


# --- Scenario mode ----------------------------------------------------------------------------


func _run_scenario(name: String) -> void:
	await frames(20)
	drain_errors("start-up")
	await Scenarios.run(self, name)
	drain_errors("scenario " + name)
	var report := {
		"scenario": name,
		"wave": session.view().wave,
		"phase": session.phase(),
		"comfort": session.view().comfort,
		"ok": findings.is_empty(),
		"findings": findings,
		"buttons_seen": seen_buttons.keys(),
		"journal": journal,
	}
	var path := _driver_env("CAT_TOWER_UI_REPORT")
	if not path.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "  "))
	print("UI scenario %s: %d findings" % [name, findings.size()])
	get_tree().quit(0 if findings.is_empty() else 1)


# --- Remote mode ------------------------------------------------------------------------------


func _serve() -> void:
	await frames(30)
	if _gone:
		return
	if _remote_open >= 0:
		# The previous scene was reloaded by its command: answer it from the fresh one.
		var reloading := _remote_open
		await _write_reply(reloading, await _remote_command({"op": "look"}, reloading))
	while not _gone:
		var path := _remote_dir.path_join("in/%d.json" % _remote_next)
		if FileAccess.file_exists(path):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			var command: Dictionary = parsed if parsed is Dictionary else {}
			var index := _remote_next
			_remote_next += 1
			_remote_open = index
			var reply: Dictionary = await _remote_command(command, index)
			if _gone:
				return
			await _write_reply(index, reply)
			if command.get("op", "") == "quit":
				get_tree().quit(0)
				return
		else:
			await _next_frame()


func _write_reply(index: int, reply: Dictionary) -> void:
	drain_errors("remote command %d" % index)
	reply["engine_errors"] = findings.map(func(f: Dictionary) -> String: return f.detail)
	findings.clear()
	var out := FileAccess.open(_remote_dir.path_join("out/%d.json" % index), FileAccess.WRITE)
	out.store_string(JSON.stringify(reply))
	out.close()
	_remote_open = -1


func _point(command: Dictionary, key_x: String = "x", key_y: String = "y") -> Vector2:
	var x: float = command.get(key_x, 0)
	var y: float = command.get(key_y, 0)
	return Vector2(x, y)


func _remote_command(command: Dictionary, index: int) -> Dictionary:
	var op: String = command.get("op", "")
	var shot_path: String = command.get("shot", "")
	match op:
		"click":
			await click(_point(command))
		"right_click":
			await click(_point(command), MOUSE_BUTTON_RIGHT)
		"tap":
			await tap(_point(command))
		"hold":
			var held: float = command.get("seconds", 0.6)
			await hold(_point(command), held)
		"swipe":
			await swipe(_point(command, "x", "y"), _point(command, "x2", "y2"))
		"drag":
			await drag(
				_point(command, "x", "y"),
				_point(command, "x2", "y2"),
				(
					MOUSE_BUTTON_RIGHT
					if command.get("button", "right") == "right"
					else MOUSE_BUTTON_LEFT
				)
			)
		"wheel":
			var up: bool = command.get("direction", "up") == "up"
			await wheel(_point(command), up)
		"key":
			var named: String = command.get("key", "")
			await key(OS.find_keycode_from_string(named))
		"wait":
			var waited: float = command.get("seconds", 1.0)
			await seconds(waited)
		"quit":
			pass
		"look":
			pass
		"film":
			# A frame sequence for reviewing motion: count shots, interval seconds apart.
			var count: int = command.get("count", 8)
			var interval: float = command.get("interval", 0.25)
			var shots: Array[String] = []
			for shot_number in range(count):
				var frame_path := _remote_dir.path_join("film_%d_%02d.png" % [index, shot_number])
				await screenshot(frame_path)
				shots.append(frame_path)
				await seconds(interval)
			return {"ok": true, "op": op, "frames": shots}
	if shot_path.is_empty():
		shot_path = _remote_dir.path_join("shot_%d.png" % index)
	await frames(2)
	await screenshot(shot_path)
	return {"ok": true, "op": op, "screenshot": shot_path}
