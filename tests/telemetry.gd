extends RefCounted
## The playtest telemetry log: what it writes, what it leaves out, pruning and export.

const Telemetry = preload("res://game/telemetry.gd")
const Event = preload("res://sim/event.gd")

const DIRECTORY := "user://telemetry-test"

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Telemetry: " + message)


static func run() -> Array:
	failures = []
	_clean()
	records_and_filters()
	prunes_and_exports()
	remembers_consent()
	_clean()
	return failures


static func _clean() -> void:
	var folder := ProjectSettings.globalize_path(DIRECTORY)
	if not DirAccess.dir_exists_absolute(folder):
		return
	for file_name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file_name))
	DirAccess.remove_absolute(folder)


static func _lines(path: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for line in FileAccess.get_file_as_string(path).split("\n", false):
		var row: Variant = JSON.parse_string(line)
		check(row is Dictionary, "every line is a JSON object")
		if row is Dictionary:
			var typed: Dictionary = row
			rows.append(typed)
	return rows


static func records_and_filters() -> void:
	var log: Telemetry = Telemetry.new().open({"seed": 7, "rules": "v1"}, DIRECTORY)
	check(log != null, "a log opens in a writable folder")
	if log == null:
		return
	log.command({"op": "place", "kind": "cannon"}, "", 5, "CONCLAVE")
	log.command({"op": "place", "kind": "cannon"}, "cell_blocked", 5, "CONCLAVE")
	var detail := Event.new(
		"shot", {"weapon_id": 1, "target_id": 2, "hit": true, "damage": 3, "hp": 1}
	)
	var wave_end := Event.new(
		"wave_ended", {"wave": 1, "kills": 4, "leaks": 0, "boss": false, "produced": {}}
	)
	wave_end.tick = 99
	var list: Array[Event] = [detail, wave_end]
	log.events(list, {"wave": 1, "comfort": 100, "fish": 12})
	log.ui("view", "floor")
	log.close()
	var rows := _lines(log.path)
	var kinds: Array[String] = []
	for row in rows:
		kinds.append(str(row.kind))
	check(
		kinds == ["session_start", "command", "command", "event", "snapshot", "ui", "session_end"],
		(
			"the log holds start, commands, coarse events, a wave snapshot, ui and end (got %s)"
			% [kinds]
		)
	)
	check(
		rows[0].get("seed") == 7.0 and rows[0].has("os"), "the header carries the seed and platform"
	)
	check(rows[2].get("error") == "cell_blocked", "a refused command keeps its error")
	check(not rows[1].has("error"), "an accepted command has no error")
	check(rows[3].get("code") == "wave_ended", "per-tick detail events are left out")
	var state: Dictionary = rows[4].state
	check(state.get("fish") == 12.0, "the snapshot carries the state it was given")
	log.record("late", {})
	check(_lines(log.path).size() == rows.size(), "a closed log takes no more lines")


static func prunes_and_exports() -> void:
	for index in range(Telemetry.KEEP_FILES + 5):
		var file := FileAccess.open("%s/session-%04d.jsonl" % [DIRECTORY, index], FileAccess.WRITE)
		file.store_line("{}")
	Telemetry.prune(DIRECTORY)
	var left := DirAccess.get_files_at(ProjectSettings.globalize_path(DIRECTORY))
	var logs := left.size()
	for name in left:
		if not str(name).ends_with(".jsonl"):
			logs -= 1
	check(logs == Telemetry.KEEP_FILES - 1, "pruning leaves room for one new log (%d left)" % logs)
	check(
		not FileAccess.file_exists(DIRECTORY + "/session-0000.jsonl"), "the oldest log goes first"
	)
	var zip := Telemetry.export(DIRECTORY)
	check(not zip.is_empty() and FileAccess.file_exists(zip), "export writes a zip")
	var reader := ZIPReader.new()
	check(reader.open(zip) == OK and reader.get_files().size() == logs, "the zip holds every log")
	reader.close()


static func remembers_consent() -> void:
	var path := DIRECTORY + "/consent.cfg"
	check(Telemetry.consent(path) == "", "no answer before the question is asked")
	Telemetry.set_consent(true, path)
	check(Telemetry.consent(path) == "yes", "a yes is remembered")
	Telemetry.set_consent(false, path)
	check(Telemetry.consent(path) == "no", "a later no replaces it")
