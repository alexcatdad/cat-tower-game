extends RefCounted
## Invariant fuzzing: random legal commands from actions(), plus malformed and
## out-of-phase ones, over several seeds in every mode. It asserts what must hold for any
## play, not for good play:
##   - a rejected command leaves the state hash and the journal unchanged;
##   - observing (actions, inspect) never changes the state, and the short action list
##     stands for exactly the full one;
##   - a save written and loaded mid-run equals the live run, and play continues from it;
##   - replaying every accepted command from the seed reproduces the live state;
##   - Conclave commands conserve fish and items: each op moves exactly its price;
##   - no script error or engine error is logged.
## The draws are seeded, so a failure reproduces; the message names the mode, seed and step.

const Run = preload("res://sim/run.gd")
const Records = preload("res://game/records.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyData = preload("res://definitions/economy.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const RunState = preload("res://sim/state/run_state.gd")
const ReplyTests = preload("res://tests/replies.gd")
const Slice = preload("res://tests/slice.gd")

const MODES := [Run.RULES, Run.ENDURANCE_RULES, Run.V1_RULES, Run.LEGACY_RULES]
const SEEDS := [3, 17, 4242]
const COMMANDS := 90
const SAVE_EVERY := 12
const MAX_STEP := 400
# Commands no state accepts, and out-of-range or ill-typed versions of real ones.
const MALFORMED := [
	{},
	{"op": 7},
	{"op": "teleport"},
	{"op": "pause"},
	{"op": "step_ticks", "count": 0},
	{"op": "step_ticks", "count": 1.5},
	{"op": "step_ticks", "count": Run.STEP_LIMIT + 1},
	{"op": "choose_floor", "index": 99},
	{"op": "buy", "index": -1},
	{"op": "buy", "index": 2.5},
	{"op": "reserve", "index": 40},
	{"op": "claim", "index": 9},
	{"op": "use", "kind": "catnip"},
	{"op": "place", "kind": "cannon", "cell": -999},
	{"op": "place", "kind": "dragon", "cell": 0},
	{"op": "place", "kind": "cannon", "cell": 0, "floor": 50},
	{"op": "upgrade", "id": 100000},
	{"op": "demolish", "id": -5},
	{"op": "assign", "id": 0, "kitten": 999},
	{"op": "relocate", "id": 0, "cell": -999},
]
# Conclave ops whose fish and item effects are fully defined by their command.
const LEDGER_OPS := [
	"buy",
	"claim",
	"reserve",
	"reroll",
	"demolish",
	"upgrade",
	"place",
	"assign",
	"relocate",
	"expand_storage",
	"use"
]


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


static var failures: Array = []
## What the last run() exercised: commands applied and rejected, saves, ledger checks,
## and the phases and furthest wave reached.
static var stats := {}
static var _label := ""


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("Fuzz %s: %s" % [_label, message])


static func run() -> Array:
	failures = []
	stats = {
		"applied": 0, "rejected": 0, "saves": 0, "ledgers": 0, "phases": {}, "furthest_wave": 0
	}
	var log := ErrorLog.new()
	OS.add_logger(log)
	for rules: String in MODES:
		for seed_value: int in Slice.first(SEEDS, 1):
			_label = "%s seed %d" % [rules, seed_value]
			fuzz(rules, seed_value)
	OS.remove_logger(log)
	_label = ""
	for error: String in log.errors.slice(0, 5):
		check(false, "logged error: " + error)
	return failures


static func fuzz(rules: String, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([rules, seed_value])
	var game := Run.new(seed_value, rules)
	var played: Array = []
	for step in range(COMMANDS):
		if (
			game.s.phase in ["VICTORY", "FAILURE"]
			and not game.actions().has({"op": "human_prestige"})
		):
			break
		var before := game.state_hash()
		var actions := game.actions()
		game.inspect()
		if step % 6 == 0:
			var mismatch := ReplyTests.short_list_mismatch(game)
			check(mismatch.is_empty(), "step %d: %s" % [step, mismatch])
		check(game.state_hash() == before, "step %d: observing changed the state" % step)
		var rejected: Dictionary = MALFORMED[rng.randi_range(0, MALFORMED.size() - 1)]
		if rng.randi_range(0, 2) == 0 and not actions.is_empty():
			var action: Dictionary = actions[rng.randi_range(0, actions.size() - 1)]
			rejected = _twisted(action, game, rng)
		var journal := game.journal.size()
		var error := game.apply(rejected)
		if error.is_empty():
			played.append(rejected)
		else:
			stats.rejected += 1
			check(
				game.state_hash() == before and game.journal.size() == journal,
				"step %d: rejected %s (%s) changed the state" % [step, rejected, error]
			)
		if actions.is_empty():
			check(false, "step %d: no legal action in %s" % [step, game.s.phase])
			return
		var command := _choose(actions, game, rng)
		var ledger := _ledger(game.s, command)
		error = game.apply(command)
		check(error.is_empty(), "step %d: advertised %s was rejected: %s" % [step, command, error])
		if not error.is_empty():
			return
		played.append(command)
		stats.applied += 1
		stats.phases[game.s.phase] = true
		var furthest_wave: int = stats.furthest_wave
		stats.furthest_wave = maxi(furthest_wave, game.s.wave)
		if not ledger.is_empty():
			stats.ledgers += 1
			_conserved(ledger, game.s, command, step)
		if step % SAVE_EVERY == SAVE_EVERY - 1:
			stats.saves += 1
			game = _round_trip(game, step)
			if game == null:
				return
	var replayed := Run.new(seed_value, rules)
	for index in range(played.size()):
		var played_command: Dictionary = played[index]
		var error := replayed.apply(played_command)
		if not error.is_empty():
			check(false, "replay rejected command %d %s: %s" % [index, played_command, error])
			return
	check(
		replayed.state_hash() == game.state_hash(), "replaying every command from the seed diverged"
	)
	var reconstructed := Records.reconstruct(JSON.parse_string(JSON.stringify(game.record())))
	check(
		reconstructed != null and reconstructed.state_hash() == game.state_hash(),
		"the final record did not replay"
	)


# A legal action, mostly. Combat steps a random stretch; Conclaves start the wave now and then.
static func _choose(actions: Array, game: Run, rng: RandomNumberGenerator) -> Dictionary:
	var picked: Dictionary = actions[rng.randi_range(0, actions.size() - 1)]
	var command: Dictionary = picked.duplicate()
	if game.s.phase == "CONCLAVE" and rng.randi_range(0, 3) == 0:
		command = {"op": "start_wave"}
	if (
		game.s.phase == "COMBAT"
		and actions.has({"op": "step_ticks", "count": 1})
		and rng.randi_range(0, 4) > 0
	):
		command = {"op": "step_ticks", "count": rng.randi_range(1, MAX_STEP)}
	return command


# A real action with one argument pushed out of range, or offered in the wrong phase.
static func _twisted(action: Dictionary, game: Run, rng: RandomNumberGenerator) -> Dictionary:
	var twisted := action.duplicate()
	for key: String in ["index", "cell", "id", "kitten", "floor"]:
		if twisted.has(key):
			var original: int = twisted[key]
			twisted[key] = (
				original + rng.randi_range(1000, 5000) * (1 if rng.randi() % 2 == 0 else -1)
			)
			return twisted
	if game.s.phase == "COMBAT":
		return {"op": "start_wave"}
	return {"op": "step_ticks", "count": 1}


static func _items(s: RunState) -> int:
	var items := 0
	for kind: String in s.inventory:
		items += s.inventory[kind]
	for floor in s.floors:
		items += floor.elements.size()
	return items


static func _element(s: RunState, command: Dictionary) -> ElementState:
	var floor_index: int = command.get("floor", s.floors.size() - 1)
	for element in s.floors[floor_index].elements:
		if element.id == command.get("id"):
			return element
	return null


# What a Conclave command must cost and deliver, read before it applies.
static func _ledger(s: RunState, command: Dictionary) -> Dictionary:
	if s.phase != "CONCLAVE" or not command.op in LEDGER_OPS:
		return {}
	var fish := 0
	var items := 0
	var scrap := 0
	match command.op:
		"buy", "claim":
			var kind: String = (s.reserved if command.op == "claim" else s.shop)[command.index]
			var price: int = s.ruleset.price(kind)
			fish = -price
			items = 1
		"reroll":
			fish = -EconomyData.REROLL_PRICE
		"demolish":
			var demolished := _element(s, command)
			var refund := Economy.demolish_refund(
				s.ruleset.demolish_refunds_upgrades, demolished.kind, demolished.level
			)
			fish = refund.fish
			scrap = refund.scrap
			items = -1
		"upgrade":
			var element := _element(s, command)
			var upgraded_price: int = EconomyData.PRICES[element.kind]
			fish = -(upgraded_price + element.level)
			scrap = -(element.level - 1)
		"expand_storage":
			var storage_cost: int = EconomyData.STORAGE_UPGRADE_COSTS[s.storage_upgrades]
			scrap = -storage_cost
	return {"fish": s.fish + fish, "items": _items(s) + items, "scrap": s.stock.scrap + scrap}


static func _conserved(expected: Dictionary, s: RunState, command: Dictionary, step: int) -> void:
	var actual := {"fish": s.fish, "items": _items(s), "scrap": s.stock.scrap}
	check(
		actual == expected,
		"step %d: %s should leave %s, left %s" % [step, command, expected, actual]
	)


# Saves and loads through JSON, as the CLI does; play continues on the loaded copy.
static func _round_trip(live: Run, step: int) -> Run:
	var loaded := Records.decode(JSON.parse_string(JSON.stringify(live.record(), "", false)))
	var restored: Run = loaded.game
	if restored == null:
		check(false, "step %d: a mid-run save did not load: %s" % [step, loaded.error])
		return null
	check(
		(
			restored.state_hash() == live.state_hash()
			and restored.inspect() == live.inspect()
			and restored.actions() == live.actions()
			and restored.record() == live.record()
		),
		"step %d: a mid-run save loaded different from the live run in %s" % [step, live.s.phase]
	)
	return restored
