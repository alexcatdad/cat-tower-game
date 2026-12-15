extends RefCounted
## A local, structured log of one play session for playtests: one JSON object per line in
## user://telemetry/session-*.jsonl. It records commands with their errors, the coarse events,
## a snapshot at each wave's end, UI navigation, frame-rate samples and engine errors. A release
## build records only after the tester says yes on the first-launch card. It sits outside the
## simulation, so
## it cannot change an outcome, and it never writes a name, account or path.
##
## Every line has t (milliseconds since the session started) and kind. docs/TELEMETRY.md lists
## the kinds and their fields.

const Event = preload("res://sim/event.gd")
const GameSession = preload("res://game/session.gd")

const DIRECTORY := "user://telemetry"
const KEEP_FILES := 20
const EXPORT_KEY := KEY_F4
const PERF_INTERVAL_MSEC := 5000
const SCHEMA_VERSION := 1
const CONSENT_PATH := "user://consent.cfg"
const CONSENT_KEY := KEY_F5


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
		var kind := "warning" if error_type == ERROR_TYPE_WARNING else "error"
		var text := rationale if not rationale.is_empty() else code
		mutex.lock()
		lines.append("%s|%s (%s:%d %s)" % [kind, text, file.get_file(), line, function])
		mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass

	func take() -> Array[String]:
		mutex.lock()
		var taken := lines
		lines = []
		mutex.unlock()
		return taken


var path := ""
var _file: FileAccess = null
var _started_msec := 0
var _catcher: Catcher = null
var _perf_msec := 0
var _perf_frames := 0
var _perf_worst := 0.0


## Telemetry is limited to local debug runs.
static func enabled() -> bool:
	return OS.is_debug_build() and OS.get_environment("CAT_TOWER_TELEMETRY") != "0"


## The tester's answer to the first-launch question: "yes", "no" or "" (not asked yet).
static func consent(path: String = CONSENT_PATH) -> String:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return ""
	return str(config.get_value("telemetry", "share", ""))


static func set_consent(yes: bool, path: String = CONSENT_PATH) -> void:
	var config := ConfigFile.new()
	config.set_value("telemetry", "share", "yes" if yes else "no")
	config.save(path)


## Starts a log in directory (the default is the on-device user data folder) and writes its
## header. Returns null when the file cannot be created; play goes on without it.
func open(meta: Dictionary, directory: String = DIRECTORY) -> RefCounted:
	DirAccess.make_dir_recursive_absolute(GameSession.absolute(directory))
	prune(directory)
	var stamp := Time.get_datetime_string_from_system(true).replace(":", "-")
	path = "%s/session-%s-%d.jsonl" % [directory, stamp, Time.get_ticks_msec() % 100000]
	_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		return null
	_started_msec = Time.get_ticks_msec()
	var header := {
		"schema": SCHEMA_VERSION,
		"started_utc": Time.get_datetime_string_from_system(true),
		"engine": Engine.get_version_info().string,
		"os": OS.get_name(),
		"build": "debug" if OS.is_debug_build() else "release",
		"screen": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
	}
	header.merge(meta)
	record("session_start", header)
	return self


## Hooks engine errors into the log. Call close() to unhook.
func catch_errors() -> void:
	_catcher = Catcher.new()
	OS.add_logger(_catcher)


## Writes one line. Does nothing once closed.
func record(kind: String, data: Dictionary = {}) -> void:
	if _file == null:
		return
	var line := {"t": Time.get_ticks_msec() - _started_msec, "kind": kind}
	line.merge(data)
	_file.store_line(JSON.stringify(line))
	_file.flush()


## A command and how the game answered it ("" for accepted).
func command(command_sent: Dictionary, error: String, tick: int, phase: String) -> void:
	var data := {"tick": tick, "phase": phase, "command": command_sent}
	if not error.is_empty():
		data["error"] = error
	record("command", data)


## The coarse events (per-tick render detail is left out). A wave's end or the run's loss
## also records a snapshot of the state, so a tester's run reads as a series of waves.
func events(list: Array[Event], state: Dictionary) -> void:
	for event in list:
		if event.is_detail():
			continue
		record("event", {"tick": event.tick, "code": event.code, "fields": event.fields})
		if event.code == "wave_ended" or event.code == "run_lost" or event.code == "battle_moved":
			record("snapshot", {"after": event.code, "state": state})


## A step in the interface: a view change, an item picked, a button pressed.
func ui(action: String, detail: String = "") -> void:
	record("ui", {"action": action, "detail": detail})


## Call every frame: it samples the frame rate and drains engine errors.
func frame(delta: float) -> void:
	_perf_frames += 1
	_perf_worst = maxf(_perf_worst, delta)
	var now := Time.get_ticks_msec()
	if now - _perf_msec >= PERF_INTERVAL_MSEC:
		if _perf_frames > 0 and _perf_msec > 0:
			var span := float(now - _perf_msec) / 1000.0
			record(
				"perf",
				{
					"fps": snappedf(float(_perf_frames) / span, 0.1),
					"worst_frame_ms": snappedf(_perf_worst * 1000.0, 0.1),
				}
			)
		_perf_msec = now
		_perf_frames = 0
		_perf_worst = 0.0
	if _catcher != null:
		for entry in _catcher.take():
			var parts := entry.split("|", true, 1)
			record("engine_" + parts[0], {"text": parts[1]})


func close(reason: String = "quit") -> void:
	if _catcher != null:
		for entry in _catcher.take():
			var parts := entry.split("|", true, 1)
			record("engine_" + parts[0], {"text": parts[1]})
		OS.remove_logger(_catcher)
		_catcher = null
	record("session_end", {"reason": reason})
	_file = null


## Deletes the oldest logs so that at most KEEP_FILES - 1 remain before a new one starts.
static func prune(directory: String = DIRECTORY) -> void:
	var names := logs(directory)
	while names.size() >= KEEP_FILES:
		DirAccess.remove_absolute("%s/%s" % [GameSession.absolute(directory), names.pop_front()])


static func logs(directory: String) -> Array[String]:
	var names: Array[String] = []
	for file_name in DirAccess.get_files_at(GameSession.absolute(directory)):
		if file_name.begins_with("session-") and file_name.ends_with(".jsonl"):
			names.append(file_name)
	names.sort()
	return names


## Packs every log into one zip beside them and returns its absolute path, or "" on failure.
static func export(directory: String = DIRECTORY) -> String:
	var folder := GameSession.absolute(directory)
	var names := logs(directory)
	if names.is_empty():
		return ""
	var target := folder.path_join("cat-tower-telemetry.zip")
	var zip := ZIPPacker.new()
	if zip.open(target) != OK:
		return ""
	for file_name in names:
		zip.start_file(file_name)
		zip.write_file(FileAccess.get_file_as_bytes(folder.path_join(file_name)))
		zip.close_file()
	zip.close()
	return target
