extends RefCounted
## Damaged and hand-edited saves. A record is mutated (a key deleted, a value of the wrong type,
## a negative or absurd number) and its digests recomputed, so the damage reaches the loader
## and is not caught by the hash alone. Loading must either fail with `invalid_checkpoint` or
## give a run that plays on: actions, inspect, a save of it and a few commands neither raise a
## script error nor hang. Records.decode never logs an error: a bad save is a reply, not a
## crash. The quick tier samples mutations; tools/fuzz_soak.gd tries every one.

const Run = preload("res://sim/run.gd")
const Records = preload("res://game/records.gd")
const Layout = preload("res://sim/layout.gd")
const Scenario = preload("res://tests/scenario.gd")
const FuzzLanes = preload("res://tests/fuzz_lanes.gd")

const SAMPLES := 25
const RECORD_KEYS := [
	"schema_version",
	"rules",
	"seed",
	"content_hash",
	"replay_verified",
	"snapshot",
	"commands",
	"hash"
]
const SNAPSHOT_KEYS := ["state", "preview", "routes", "hash", "lost"]
const POISON: Array = [
	"__delete__",
	null,
	"x",
	[],
	{},
	true,
	-1,
	0,
	1e30,
	2.5,
	-9223372036854775807,
	9223372036854775807,
]

static var failures: Array = []
static var stats := {}
static var _label := ""
static var _paths: Array = []


class Sink:
	extends Logger
	var errors: Array[String] = []

	func _log_error(
		function: String,
		file: String,
		line: int,
		_code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		_script_backtraces: Array[ScriptBacktrace]
	) -> void:
		if error_type != ERROR_TYPE_WARNING:
			errors.append("%s:%d %s %s" % [file, line, function, rationale])

	func _log_message(_message: String, _error: bool) -> void:
		pass


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("FuzzSaves %s: %s" % [_label, message])


static func run(full: bool = false) -> Array:
	failures = []
	stats = {"tried": 0, "loaded": 0, "refused": 0, "paths": 0, "silent": 0}
	for base: Dictionary in _bases(full):
		_label = base.name
		var record: Dictionary = base.record
		var sink := Sink.new()
		OS.add_logger(sink)
		record_damage(record, full)
		state_damage(record, full)
		derived_damage(record, full)
		if base.name == "combat":
			named_refusals(record)
		OS.remove_logger(sink)
		stats.errors = stats.get("errors", 0) + sink.errors.size()
		var seen := {}
		for error: String in sink.errors:
			var short := error.substr(0, 110)
			if not seen.has(short) and seen.size() < 3:
				seen[short] = true
				check(false, "logged: " + short)
	return failures


# Records from a V1 lane run in a Conclave, in combat and at a floor choice, and one
# standard-rules run: the shapes of state a save holds.
static func _bases(full: bool) -> Array:
	var bases: Array = []
	var conclave := Run.new(5, Run.V1_RULES)
	conclave.s.fish = 300
	conclave.s.inventory["cannon"] = 2
	conclave.s.inventory["mine"] = 1
	Scenario.reseat(conclave)
	var floor: Variant = conclave.s.floors[0]
	var pad: int = floor.pads[0]
	conclave.apply({"op": "place", "kind": "cannon", "cell": pad})
	conclave.apply({"op": "place", "kind": "mine", "cell": floor.lanes[2]})
	bases.append({"name": "conclave", "record": _json(conclave.record())})
	conclave.apply({"op": "start_wave"})
	conclave.apply({"op": "step_ticks", "count": 60})
	# Reseating makes the snapshot hold the fight in progress, as a hand-built scenario does.
	Scenario.reseat(conclave)
	bases.append({"name": "combat", "record": _json(conclave.record())})
	var choosing := Scenario.at_wave(5, Run.V1_RULES)
	choosing.s.phase = "FLOOR_CHOICE"
	choosing.s.choices.append(Layout.floor_from("t2_pincer"))
	Scenario.reseat(choosing)
	bases.append({"name": "floor choice", "record": _json(choosing.record())})
	if not full:
		return bases
	var standard := Run.new(9, Run.RULES)
	standard.apply({"op": "start_wave"})
	standard.apply({"op": "step_ticks", "count": 60})
	bases.append({"name": "standard combat", "record": _json(standard.record())})
	return bases


static func _json(data: Variant) -> Dictionary:
	var parsed: Variant = JSON.parse_string(JSON.stringify(data))
	return parsed


# What a load must satisfy, whatever was damaged.
static func attempt(record: Dictionary, what: String) -> void:
	stats.tried += 1
	if not OS.get_environment("FUZZ_TRACE").is_empty():
		printerr("TRY ", what)
	var decoded := Records.decode(record)
	var game: Run = decoded.game
	if game == null:
		stats.refused += 1
		var refusal: String = decoded.error
		check(refusal == Records.INVALID, "%s: refused with %s" % [what, refusal])
		return
	stats.loaded += 1
	var problem: String = decoded.error
	check(problem.is_empty(), "%s: loaded with an error" % what)
	# The loaded run answers questions and plays on.
	var actions := game.actions()
	game.inspect()
	game.inspect(true)
	var before := game.state_hash()
	game.state_hash()
	check(game.state_hash() == before, "%s: hashing changed the state" % what)
	for action: Dictionary in actions.slice(0, 6):
		game.apply(action)
	if game.s.phase == "COMBAT":
		game.apply({"op": "step_ticks", "count": 200})
	if game.s.phase == "CONCLAVE":
		game.apply({"op": "start_wave"})
		game.apply({"op": "step_ticks", "count": 30})
	game.record()


# Edits no play can reach, each refused by name: the absurd values a hand edit would write.
static func named_refusals(record: Dictionary) -> void:
	var refused := {
		"wave 0": [["wave"], 0],
		"a wave past the last": [["wave"], 26],
		"an absurd wave": [["wave"], 100000],
		"negative fish": [["fish"], -5],
		"negative tick": [["tick"], -1],
		"an unknown phase": [["phase"], "LUNCH"],
		"no floors": [["floors"], []],
		"a floor with no entrance": [["floors", 0, "entries"], []],
		"a floor 1000 wide": [["floors", 0, "width"], 1000],
		"an entrance off the board": [["floors", 0, "entries", 0], 5000],
		"an entrance off the lanes": [["floors", 0, "entries", 0], 0],
		"a pad off the board": [["floors", 0, "pads", 0], -3],
		"an element off the board": [["floors", 0, "elements", 0, "cell"], 5000],
		"an element of an unknown kind": [["floors", 0, "elements", 0, "kind"], "dragon"],
		"a duplicate element id": [["floors", 0, "elements", 1, "id"], 0],
		"an element crewed by nobody": [["floors", 0, "elements", 0, "kitten"], 999],
		"a negative stock": [["inventory", "cannon"], -1],
		"an unknown stored kind": [["inventory", "dragon"], 1],
		"a missing scrap stock": [["stock"], {}],
		"negative storage upgrades": [["storage_upgrades"], -1],
		"an enemy off the board": [["combat", "enemies", 0, "cell"], -4],
		"a spawn at no entrance": [["combat", "schedule", 0, "entry"], 0],
		"a spawn cursor past the schedule": [["combat", "next"], 5000],
		"an unknown shop kind": [["shop", 0], "dragon"],
	}
	for name: String in refused:
		var pick: Array = refused[name]
		var where: Array = pick[0]
		var damaged := record.duplicate(true)
		var snapshot: Dictionary = damaged.snapshot
		var holder: Variant = _holder(snapshot.state, where)
		if holder == null:
			stats.skipped = stats.get("skipped", 0) + 1
			continue
		var last: Variant = where.back()
		var last_index: int = last if last is int else 0
		if holder is Dictionary:
			var holder_dict: Dictionary = holder
			holder_dict[last] = pick[1]
		else:
			var holder_array: Array = holder
			holder_array[last_index] = pick[1]
		_reseal(damaged)
		var started := Time.get_ticks_msec()
		var decoded := Records.decode(damaged)
		check(decoded.game == null, "%s loaded" % name)
		check(Time.get_ticks_msec() - started < 1000, "%s took a second to refuse" % name)


# Damage to the record around the snapshot: missing or retyped top-level fields.
static func record_damage(record: Dictionary, full: bool) -> void:
	for key: String in RECORD_KEYS:
		for poison: Variant in POISON:
			var damaged := record.duplicate(true)
			_put(damaged, key, poison)
			attempt(damaged, "%s=%s" % [key, var_to_str(poison)])
	for key: String in SNAPSHOT_KEYS:
		for poison: Variant in POISON:
			var damaged := record.duplicate(true)
			var snapshot: Dictionary = damaged.snapshot
			_put(snapshot, key, poison)
			attempt(damaged, "snapshot.%s=%s" % [key, var_to_str(poison)])
	# Whole-record shapes.
	for shape: Variant in [[], "x", 1, null, {"rules": "cat-tower-v1-godot4.7.2"}]:
		stats.tried += 1
		var decoded := Records.decode(shape)
		check(decoded.game == null, "a %s record loaded" % var_to_str(shape))
	var versions := [-1, 0, 1, 2, Run.SCHEMA_VERSION + 1, 1e9, "1", 1.5]
	for version: Variant in versions:
		var damaged := record.duplicate(true)
		damaged.schema_version = version
		attempt(damaged, "schema_version=%s" % var_to_str(version))
	for rules: Variant in ["", "x", "cat-tower-godot4.7.2", 5, ["a"]]:
		var damaged := record.duplicate(true)
		damaged.rules = rules
		attempt(damaged, "rules=%s" % var_to_str(rules))
	for count: int in [1, 50]:
		var damaged := record.duplicate(true)
		var commands: Array = damaged.commands
		for index in range(count):
			commands.append({"at": 0, "command": {"op": "step_ticks", "count": 1}})
		attempt(damaged, "%d extra commands" % count)
	if full:
		var damaged := record.duplicate(true)
		var commands: Array = damaged.commands
		for index in range(5000):
			commands.append({"at": index, "command": {"op": "x"}})
		attempt(damaged, "5000 junk commands")


static func _put(container: Dictionary, key: String, poison: Variant) -> void:
	if is_same(poison, "__delete__"):
		container.erase(key)
	else:
		container[key] = poison


# Damage inside the wave preview and the route cache, which the state digest does not cover.
static func derived_damage(record: Dictionary, full: bool) -> void:
	var snapshot: Dictionary = record.snapshot
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(record.seed) + "derived")
	for part: String in ["preview", "routes"]:
		_paths = []
		_walk(snapshot[part], [])
		var picks: Array = []
		for path: Array in _paths:
			for poison: Variant in POISON:
				picks.append([path, poison])
		if not full:
			picks.shuffle()
			picks = picks.slice(0, 20)
		for pick: Array in picks:
			var path: Array = pick[0]
			var damaged := record.duplicate(true)
			var damaged_snapshot: Dictionary = damaged.snapshot
			var holder: Variant = _holder(damaged_snapshot[part], path)
			if holder == null:
				continue
			var last: Variant = path.back()
			var last_index: int = last if last is int else 0
			if holder is Dictionary:
				var holder_dict: Dictionary = holder
				if is_same(pick[1], "__delete__"):
					holder_dict.erase(last)
				else:
					holder_dict[last] = pick[1]
			else:
				var holder_array: Array = holder
				if is_same(pick[1], "__delete__"):
					holder_array.remove_at(last_index)
				else:
					holder_array[last_index] = pick[1]
			attempt(damaged, "%s%s=%s" % [part, str(path), var_to_str(pick[1])])


# Damage inside the state, with the digests recomputed so it reaches the loader.
static func state_damage(record: Dictionary, full: bool) -> void:
	var snapshot: Dictionary = record.snapshot
	var state: Dictionary = snapshot.state
	_paths = []
	_walk(state, [])
	stats.paths = _paths.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(record.seed) + str(record.rules) + str(_paths.size()))
	var choices: Array = []
	if full:
		for path: Array in _paths:
			for poison: Variant in POISON:
				choices.append([path, poison])
	else:
		for index in range(SAMPLES):
			choices.append(
				[
					_paths[rng.randi_range(0, _paths.size() - 1)],
					POISON[rng.randi_range(0, POISON.size() - 1)]
				]
			)
		# The scalar fields everyone edits first, always.
		for key: String in [
			"fish", "comfort", "wave", "tick", "phase", "capacity", "next_element_id"
		]:
			for poison: Variant in [-1, 1e30, "x", null, 9223372036854775807]:
				choices.append([[key], poison])
	for pick: Array in choices:
		var path: Array = pick[0]
		var damaged := record.duplicate(true)
		var damaged_snapshot: Dictionary = damaged.snapshot
		var damaged_state: Dictionary = damaged_snapshot.state
		var holder: Variant = _holder(damaged_state, path)
		if holder == null:
			continue
		var last: Variant = path.back()
		var last_index: int = last if last is int else 0
		if is_same(pick[1], "__delete__"):
			if holder is Dictionary:
				var holder_dict: Dictionary = holder
				holder_dict.erase(last)
			else:
				var holder_array: Array = holder
				holder_array.remove_at(last_index)
		elif holder is Dictionary:
			var holder_dict: Dictionary = holder
			holder_dict[last] = pick[1]
		else:
			var holder_array: Array = holder
			holder_array[last] = pick[1]
		_reseal(damaged)
		attempt(damaged, "state%s=%s" % [str(path), var_to_str(pick[1])])


# The digests a loader checks, recomputed from the damaged state.
static func _reseal(record: Dictionary) -> void:
	var snapshot: Dictionary = record.snapshot
	var valid := [true]
	var state: Variant = Run._integers(snapshot.state, valid)
	var digest := JSON.stringify(state, "", true).sha256_text()
	snapshot.hash = digest
	record.hash = digest
	record.commands = []


static func _holder(root: Variant, path: Array) -> Variant:
	var node: Variant = root
	for index in range(path.size() - 1):
		var key: Variant = path[index]
		if node is Dictionary:
			var node_dict: Dictionary = node
			if not node_dict.has(key):
				return null
			node = node_dict[key]
		elif node is Array:
			var node_array: Array = node
			if key >= node_array.size():
				return null
			node = node_array[key]
		else:
			return null
	return node if node is Dictionary or node is Array else null


static func _walk(node: Variant, path: Array) -> void:
	if node is Dictionary:
		var dict: Dictionary = node
		for key: Variant in dict:
			var next := path.duplicate()
			next.append(key)
			_paths.append(next)
			_walk(dict[key], next)
	elif node is Array:
		var list: Array = node
		for index in range(mini(list.size(), 4)):
			var next := path.duplicate()
			next.append(index)
			_paths.append(next)
			_walk(list[index], next)
