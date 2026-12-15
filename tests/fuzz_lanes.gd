extends RefCounted
## Adversarial commands against the lane rules (`layout_floors`, V1): every command and
## argument key with hostile values (null, strings, containers, floats, negatives, huge
## integers) in every phase, every item on every cell of every layout, station slots out of
## range, repeated and duplicate commands. The invariants of tests/fuzz.gd hold: a rejected
## command changes neither the state hash nor the journal, and an accepted one leaves a state
## that saves, loads and replays to the same hash. No script or engine error may be logged.
## The sweep over every cell is capped so the suite stays quick; SOAK=1 (tools/fuzz_soak.gd)
## runs it in full.

const Run = preload("res://sim/run.gd")
const Layout = preload("res://sim/layout.gd")
const LayoutData = preload("res://definitions/layouts.gd")
const Records = preload("res://game/records.gd")
const EconomyData = preload("res://definitions/economy.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Scenario = preload("res://tests/scenario.gd")

const KEYS := ["index", "cell", "id", "ids", "kitten", "floor", "kind", "count", "facing"]
const HUGE := 9_223_372_036_854_775_807
const VALUES: Array = [
	null,
	"",
	"x",
	"cannon",
	"-1",
	[],
	[1, 2],
	{},
	{"a": 1},
	true,
	false,
	0,
	-1,
	-2,
	1,
	2.5,
	-0.5,
	1.0,
	1e30,
	-1e30,
	INF,
	-INF,
	NAN,
	2147483648,
	-2147483649,
	HUGE,
	-HUGE - 1,
	119,
	120,
	-121,
]
# The values and ops of the quick gate: one of each kind of hostility.
const QUICK_VALUES: Array = [null, "x", {}, -1, 2.5, NAN, HUGE, 120]
const QUICK_PHASES := ["CONCLAVE", "COMBAT", "FLOOR_CHOICE"]
const QUICK_KINDS := ["cannon", "mine", "wall", "wrapper", "bouncer", "infirmary", "rug", "tunnel"]
const QUICK_LAYOUTS := ["t1_diamond", "t3_crossroads", "t5_maze"]
const QUICK_OPS := [
	"buy",
	"place",
	"upgrade",
	"assign",
	"relocate",
	"demolish",
	"use",
	"step_ticks",
	"choose_floor",
	"pause",
]
const OPS := [
	"buy",
	"reserve",
	"claim",
	"reroll",
	"expand_storage",
	"place",
	"upgrade",
	"assign",
	"relocate",
	"demolish",
	"pack_up",
	"use",
	"toggle",
	"challenge",
	"challenge_dustball",
	"start_wave",
	"step_ticks",
	"play_ticks",
	"choose_floor",
	"human_prestige",
	"unplug_vacuum",
	"pause",
	"resume",
	"save",
	"load",
	"new_run",
	"state_hash",
	"inspect",
	"actions",
]
const PHASES := ["CONCLAVE", "COMBAT", "FLOOR_CHOICE", "VICTORY", "FAILURE"]

static var failures: Array = []
static var stats := {}
static var _label := ""
static var _full := false


class ErrorLog:
	extends Logger
	var errors: Array[String] = []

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
		if error_type != ERROR_TYPE_WARNING:
			errors.append("%s:%d %s %s %s" % [file, line, function, code, rationale])

	func _log_message(_message: String, _error: bool) -> void:
		pass


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("FuzzLanes %s: %s" % [_label, message])


static var _log: ErrorLog = null


## Starts a run of sections: clears the failures and listens for logged errors.
static func begin(full: bool) -> void:
	failures = []
	_full = full
	stats = {"commands": 0, "rejected": 0, "placed": 0, "cells": 0}
	_log = ErrorLog.new()
	OS.add_logger(_log)


static func finish() -> Array:
	OS.remove_logger(_log)
	_label = ""
	for error: String in _log.errors.slice(0, 5):
		check(false, "logged error: " + error)
	return failures


## full = every cell with every item on every layout (the soak); otherwise a sample.
static func run(full: bool = false) -> Array:
	begin(full)
	var started := Time.get_ticks_msec()
	hostile_arguments()
	stats.hostile_ms = Time.get_ticks_msec() - started
	overflowing_numbers()
	stats.overflow_ms = Time.get_ticks_msec() - started
	station_slots()
	stats.slots_ms = Time.get_ticks_msec() - started
	placement_matrix(full)
	stats.matrix_ms = Time.get_ticks_msec() - started
	repeats_and_duplicates()
	return finish()


# A V1 run on a layout, rich enough to try anything: one of every kind in storage.
static func _game(layout_id: String, stocked: bool = true) -> Run:
	var game := Run.new(7, Run.V1_RULES)
	game.s.floors[0] = Layout.floor_from(layout_id)
	game.s.fish = 5000
	game.s.stock.scrap = 50
	if stocked:
		for kind: String in EconomyData.PRICES:
			game.s.inventory[kind] = 3
		for kind: String in game.s.consumables:
			game.s.consumables[kind] = 3
	return Scenario.reseat(game)


static func _in_phase(layout_id: String, phase: String) -> Run:
	var game := _game(layout_id)
	match phase:
		"COMBAT":
			check(game.apply({"op": "start_wave"}).is_empty(), "the wave starts")
		"FLOOR_CHOICE", "VICTORY", "FAILURE":
			game.s.phase = phase
			if phase == "FLOOR_CHOICE":
				game.s.choices.append(Layout.floor_from("t2_crossbar"))
				game.s.choices.append(Layout.floor_from("t1_diamond"))
			game = Scenario.reseat(game)
	return game


## Applies one command and checks what any command owes: a refusal changes nothing, and
## an accepted command leaves a run that still round-trips through a save.
static func probe(game: Run, command: Dictionary, deep: bool = true) -> String:
	var before := game.state_hash()
	var journal := game.journal.size()
	var error := game.apply(command)
	stats.commands += 1
	if error.is_empty():
		_sound(game, command, deep)
	else:
		stats.rejected += 1
		check(
			game.state_hash() == before and game.journal.size() == journal,
			"rejected %s (%s) changed the state" % [_text(command), error]
		)
	return error


static func _text(command: Dictionary) -> String:
	return var_to_str(command).replace("\n", " ")


# The state an accepted command leaves is valid: no negative stock, every element on a legal
# cell of its floor, and a save of it loads to the same hash.
static func _sound(game: Run, command: Dictionary, deep: bool) -> void:
	var s := game.s
	check(
		s.fish >= 0 and s.comfort >= 0,
		"%s left fish %d comfort %d" % [_text(command), s.fish, s.comfort]
	)
	for kind: String in s.inventory:
		check(
			s.inventory[kind] >= 0,
			"%s left %d %s in storage" % [_text(command), s.inventory[kind], kind]
		)
	for kind: String in s.consumables:
		check(
			s.consumables[kind] >= 0, "%s left %d %s" % [_text(command), s.consumables[kind], kind]
		)
	for floor in s.floors:
		var seen := {}
		for element in floor.elements:
			check(
				not seen.has(element.id),
				"%s duplicated element id %d" % [_text(command), element.id]
			)
			seen[element.id] = true
			if element.cell >= 0:
				check(
					element.cell < floor.width * floor.height,
					"%s put %s off the board" % [_text(command), element.kind]
				)
				check(
					(
						floor.lanes.has(element.cell)
						or floor.pads.has(element.cell)
						or not floor.has_lanes()
					),
					"%s put %s on plain floor" % [_text(command), element.kind]
				)
			else:
				check(
					-1 - element.cell < floor.slots,
					"%s used station slot %d of %d" % [_text(command), element.cell, floor.slots]
				)
	if deep:
		var loaded := Records.decode(JSON.parse_string(JSON.stringify(game.record())))
		var restored: Run = loaded.game
		check(
			restored != null and restored.state_hash() == game.state_hash(),
			"%s left a state that does not save and load" % _text(command)
		)


# Every op, every argument key, every hostile value, in every phase.
static func hostile_arguments() -> void:
	_label = "hostile"
	for phase: String in PHASES if _full else QUICK_PHASES:
		var game := _in_phase("t3_crossroads", phase)
		var accepted := 0
		for op: String in OPS if _full else QUICK_OPS:
			if op in ["new_run", "load", "save"]:
				# Session commands: the sim must refuse them untouched.
				pass
			for key: String in KEYS:
				for value: Variant in VALUES if _full else QUICK_VALUES:
					var command := {"op": op, key: value}
					if op == "place" and key != "kind":
						command["kind"] = "cannon"
					if probe(game, command, false).is_empty():
						accepted += 1
						# Keep the run diverse but bounded: reload a fresh one after an accepted
						# state-changing command, so hostile values do not chew one state away.
						game = _in_phase("t3_crossroads", phase)
		# Whatever was accepted, a save of the final state still loads.
		_sound(game, {"op": "end"}, true)
		stats["accepted_" + phase] = accepted
	# Whole-command shapes.
	var shapes: Array = [
		{"op": ["place"]},
		{"op": {"place": 1}},
		{"op": null},
		{"op": 1.5},
		{"OP": "place"},
		{"op": "place", "op2": "x", "extra": [1, 2, 3], "nested": {"a": {"b": {}}}},
		{"op": "place", "kind": "cannon", "cell": 1, "cell ": 2},
		{"op": "place", "kind": "cannon", "cell": 0, "floor": 0, "facing": "sideways"},
		{"op": "place", "kind": "rug", "cell": 0, "facing": ["up"]},
		{"op": "demolish", "id": 0, "ids": [0]},
		{"op": "demolish", "ids": [0, 0]},
		{"op": "demolish", "ids": [-1, 1e30, null, "a"]},
		{"op": "pack_up", "ids": []},
		{"op": "step_ticks", "count": "10"},
		{"op": "use", "kind": "platform", "cell": "a"},
		{"op": "use", "kind": ["platform"], "cell": 3},
		{"op": "use", "kind": "platform", "cell": HUGE, "floor": -HUGE - 1},
	]
	var game := _in_phase("t2_crossbar", "CONCLAVE")
	for shape: Dictionary in shapes:
		probe(game, shape)


# A number that is not finite or not exactly storable is refused before the journal, so a save
# never holds it and a reload never logs "Exponent too high". A typed argument name still works.
static func overflowing_numbers() -> void:
	_label = "overflow"
	var game := _in_phase("t3_crossroads", "CONCLAVE")
	# JSON 1e400 reads as INF; the engine's own parser warns about it, so build the value here.
	var commands: Array = [
		{"op": "reroll", "floor": INF},
		{"op": "reroll", "floor": -INF},
		{"op": "reroll", "floor": 1e300},
		{"op": "reroll", "anything": [1, {"deep": INF}]},
		{"op": "buy", "index": 9_007_199_254_740_993},
		{"op": "buy", "index": -HUGE - 1},
		{"op": "place", "kind": "cannon", "cell": 1e26},
		{"op": "demolish", "ids": [1, INF]},
		{"op": "expand_storage", "floor": INF},
	]
	for command: Dictionary in commands:
		var text := _text(command)
		var feedback := {}
		var before := game.state_hash()
		var rows := game.journal.size()
		var error := game.apply(command, false, feedback)
		stats.commands += 1
		check(error == "invalid_argument", "%s gave %s" % [text, error])
		var details: Dictionary = feedback.get("details", {})
		check(details.has("argument"), "names the argument for %s" % text)
		check(game.state_hash() == before and game.journal.size() == rows, "changed: " + text)
	for value: float in [INF, -INF, NAN]:
		var command := {"op": "reroll", "floor": value}
		check(game.apply(command) == "invalid_argument", "%s is refused" % value)
	check(game.journal.size() == 0, "nothing reached the journal")
	# A typed argument name is ignored: the command runs and the save round-trips.
	var typed := {"op": "reroll", "flor": 1}
	var error := game.apply(typed)
	check(error.is_empty() or error == "insufficient_resources", "typed argument: " + error)
	if error.is_empty():
		var rewritten := Records.decode(JSON.parse_string(JSON.stringify(game.record())))
		var restored: Run = rewritten.game
		check(restored != null and restored.state_hash() == game.state_hash(), "typed round trip")


static func station_slots() -> void:
	_label = "slots"
	for id: String in LayoutData.LAYOUTS if _full else QUICK_LAYOUTS:
		var game := _game(id)
		var floor: FloorState = game.s.floors[0]
		for slot: int in range(-floor.slots - 3, 6):
			for kind: String in ["infirmary", "kitchen", "cannon", "mine", "wall"]:
				probe(game, {"op": "place", "kind": kind, "cell": slot}, false)
		# Slots fill in order and a lot takes one station.
		check(
			floor.elements.size() <= floor.slots + floor.pads.size() + floor.lanes.size(),
			"%s: more elements than cells" % id
		)
		_sound(game, {"op": "stations"}, true)
		# The same station slot twice.
		var twice := _game(id)
		check(
			probe(twice, {"op": "place", "kind": "infirmary", "cell": -1}).is_empty(),
			"%s: slot 1 takes a station" % id
		)
		check(
			probe(twice, {"op": "place", "kind": "kitchen", "cell": -1}) != "",
			"%s: slot 1 holds one station" % id
		)


# Every cell of every layout with every item. A cell the rules accept is built, upgraded
# and demolished again; one they refuse must leave the state untouched.
static func placement_matrix(full: bool) -> void:
	for id: String in LayoutData.LAYOUTS if full else QUICK_LAYOUTS:
		_label = "place " + id
		var game := _game(id)
		var floor: FloorState = game.s.floors[0]
		var cells := floor.width * floor.height
		var kinds: Array = EconomyData.PRICES.keys() if full else QUICK_KINDS
		for cell in range(-2, cells + 2):
			stats.cells += 1
			for kind: String in kinds:
				var before_elements := floor.elements.size()
				var command := {"op": "place", "kind": kind, "cell": cell}
				var error := probe(game, command, false)
				if error.is_empty():
					stats.placed += 1
					check(
						floor.elements.size() == before_elements + 1,
						"%s on %d added one element" % [kind, cell]
					)
					var element: ElementState = floor.elements.back()
					# Weapons stand on pads, traps and barricades on lanes: LANES.md.
					if cell >= 0 and floor.pads.has(cell):
						check(not _on_lane_only(kind), "%s was placed on pad %d" % [kind, cell])
					# Routes: every entrance still reaches the Nap Spot.
					for entry: int in floor.entries:
						var path: Array = game.routes.get("basic:%d" % entry, [])
						check(
							not path.is_empty(),
							"%s on %d closed the route from entrance %d" % [kind, cell, entry]
						)
					# Taking it down again leaves a legal state.
					check(
						probe(game, {"op": "demolish", "id": element.id}, false).is_empty(),
						"%s on %d could not be demolished" % [kind, cell]
					)
		_sound(game, {"op": "matrix"}, true)


static func _on_lane_only(kind: String) -> bool:
	var traits: Dictionary = EconomyData.element(kind)
	return (
		traits.get("blocks_path", false)
		or traits.has("on_enter")
		or traits.has("holds")
		or traits.get("tunnel", false)
		or traits.get("chewable", false)
	)


static func repeats_and_duplicates() -> void:
	_label = "repeats"
	var game := _game("t2_crossbar")
	var floor: FloorState = game.s.floors[0]
	var pad := floor.pads[0]
	var lane := floor.lanes[3]
	for round in range(3):
		check(
			probe(game, {"op": "place", "kind": "cannon", "cell": pad}).is_empty() == (round == 0),
			"a pad is filled once"
		)
		check(
			probe(game, {"op": "place", "kind": "mine", "cell": lane}).is_empty() == (round == 0),
			"a lane is filled once"
		)
	# The same command many times in a row: buy, reroll, start_wave, step.
	for round in range(6):
		probe(game, {"op": "reroll"})
		probe(game, {"op": "buy", "index": 0})
		probe(game, {"op": "reserve", "index": 1})
		probe(game, {"op": "expand_storage"})
	for round in range(3):
		probe(game, {"op": "start_wave"})
	for round in range(4):
		probe(game, {"op": "step_ticks", "count": 400})
	# Relocate, assign and upgrade the same element repeatedly.
	var fresh := _game("t2_crossbar")
	var placed := floor_first_pad(fresh)
	check(
		probe(fresh, {"op": "place", "kind": "cannon", "cell": placed}).is_empty(), "cannon placed"
	)
	var element: ElementState = (fresh.s.floors[0] as FloorState).elements.back()
	for round in range(5):
		probe(fresh, {"op": "upgrade", "id": element.id})
		probe(fresh, {"op": "assign", "id": element.id, "kitten": -1})
		probe(fresh, {"op": "relocate", "id": element.id, "cell": placed})
	probe(fresh, {"op": "demolish", "id": element.id})
	probe(fresh, {"op": "demolish", "id": element.id})
	probe(fresh, {"op": "upgrade", "id": element.id})


static func floor_first_pad(game: Run) -> int:
	var floor: FloorState = game.s.floors[0]
	return floor.pads[0]
