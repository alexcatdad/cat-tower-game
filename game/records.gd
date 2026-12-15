extends RefCounted
## Save files: one atomic JSON record per run, as Run.record() writes it.

const Run = preload("res://sim/run.gd")
const Content = preload("res://definitions/content.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const INVALID := "invalid_checkpoint"
const CONTENT_MISMATCH := "checkpoint_content_mismatch"
## A record this large is not a save the game wrote; refusing it keeps a hostile file from
## exhausting memory or replaying millions of commands.
const MAX_RECORD_BYTES := 64 * 1024 * 1024


static func write(path: String, data: Dictionary) -> String:
	var absolute := ProjectSettings.globalize_path(path)
	if DirAccess.make_dir_recursive_absolute(absolute.get_base_dir()) != OK:
		return "checkpoint_directory_failed"
	var temp := "%s.%d.tmp" % [absolute, OS.get_process_id()]
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return "checkpoint_open_failed"
	# Keep insertion order: settlement iterates snapshot dictionaries in that order.
	var stored := file.store_string(JSON.stringify(data, "", false))
	file.flush()
	var error := file.get_error()
	file.close()
	if not stored or error != OK or DirAccess.rename_absolute(temp, absolute) != OK:
		DirAccess.remove_absolute(temp)
		return "checkpoint_write_failed"
	return ""


static func restore(path: String) -> Run:
	return open(path).game


## Reads a record from disk. Returns {"game": Run or null, "error": code, "warning": code}.
static func open(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure(INVALID)
	if file.get_length() > MAX_RECORD_BYTES:
		return _failure(INVALID)
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return _failure(INVALID)
	return decode(json.data)


static func reconstruct(data: Variant) -> Run:
	return decode(data).game


## Restores the snapshot, replays the commands since it, then checks the digest.
## A record from other definitions or an older schema (which means an older RNG
## revision) still loads, under the current numbers and draws, but its digest can no
## longer be checked: the tail replays best-effort, stopping at the first command the
## current rules reject, and the run is marked unverified with a warning.
static func decode(data: Variant) -> Dictionary:
	if not data is Dictionary:
		return _failure(INVALID)
	var record: Dictionary = data
	if not Ruleset.is_known(record.get("rules")):
		return _failure(INVALID)
	if (
		not Run.integer(record, "seed", -2147483648, 2147483647)
		or not record.get("commands") is Array
	):
		return _failure(INVALID)
	if not record.has("schema_version"):
		return _replay_from_seed(record)
	if (
		not Run.integer(record, "schema_version", Run.OLDEST_SCHEMA_VERSION, Run.SCHEMA_VERSION)
		or not record.get("content_hash") is String
		or not record.get("snapshot") is Dictionary
		or not record.get("hash") is String
		or not record.get("replay_verified", true) is bool
	):
		return _failure(INVALID)
	var schema: int = record.schema_version
	var seed_value: int = record.seed
	var rules: String = record.rules
	var content_hash: String = record.content_hash
	var snapshot: Dictionary = record.snapshot
	var game := Run.new(seed_value, rules)
	if not game.restore_snapshot(snapshot, seed_value, schema):
		return _failure(INVALID)
	var verifiable: bool = schema == Run.SCHEMA_VERSION and Content.verifies(content_hash)
	var replay_verified: bool = record.get("replay_verified", true)
	game.replay_verified = verifiable and replay_verified
	return _finish(game, record, verifiable)


# Records written before schema 1 hold every command since the initial seed. They all
# predate RNG revision 2, so they replay from the seed under today's draws, unverified.
static func _replay_from_seed(data: Dictionary) -> Dictionary:
	var seed_value: int = data.seed
	var rules: String = data.rules
	var game := Run.new(seed_value, rules)
	game.replay_verified = false
	return _finish(game, data, false)


static func _finish(game: Run, data: Dictionary, verifiable: bool) -> Dictionary:
	var commands: Array = data.commands
	for row: Variant in commands:
		if not row is Dictionary:
			return _failure(INVALID)
		var entry: Dictionary = row
		if entry.get("at") != game.s.tick or not entry.get("command") is Dictionary:
			return _failure(INVALID)
		var command: Dictionary = entry.command
		var error := game.apply(command, true)
		game.events.clear()
		if error.is_empty():
			continue
		if verifiable:
			return _failure(INVALID)
		# Under new numbers a command can become illegal: resume from the last legal state.
		break
	if verifiable and game.state_hash() != data.get("hash"):
		return _failure(INVALID)
	game.events.clear()
	return {"game": game, "error": "", "warning": "" if verifiable else CONTENT_MISMATCH}


static func _failure(code: String) -> Dictionary:
	return {"game": null, "error": code, "warning": ""}
