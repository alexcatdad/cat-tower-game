extends SceneTree
## Adversarial lane hunt: random and deliberately hostile commands against the lane rules, with
## the rules' own invariants checked after every command. It plays V1 floors of tiers 1 to 4 (waves
## 1, 6, 11 and 16) with plenty of stored items, fish and relocation tokens, and mixes legal moves
## with refused ones, malformed arguments, tunnel and barricade pile-ups, platforms, demolishing,
## relocating, packing up, floor changes and waves. After every command it checks:
##   - a refused command changes nothing;
##   - every entrance of every floor still has a basic and a smart route over the lanes (the seal
##     rule), whatever was demolished, moved or packed up;
##   - weapons stand on pads, traps, barricades and holders on lanes, slowdowns on lanes or pads,
##     stations in slots, nothing on an entrance or the Nap Spot, one item per cell, unique ids;
##   - fish, comfort, scrap, storage and consumables never go negative;
##   - ground enemies stay on lanes, and no wave without a boss runs past MAX_WAVE_TICKS;
##   - the short action list stands for the full one, and a save loaded mid-run equals the live run
##     (with `save`, checked every few commands).
## Usage: `just lane-hunt [seeds] [commands] [save]`. Prints each distinct problem and exits 1 when
## there is any. Comfort and fish are topped up between commands (unless `save`) so a defeat does
## not end a run early; that shortcut is why the check for runaway waves skips boss waves.

const Run = preload("res://sim/run.gd")
const Board = preload("res://sim/board.gd")
const Scenario = preload("res://tests/scenario.gd")
const ReplyTests = preload("res://tests/replies.gd")
const Records = preload("res://game/records.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const EconomyData = preload("res://definitions/economy.gd")
const CombatData = preload("res://definitions/combat.gd")

const WAVES: Array[int] = [1, 6, 11, 16]
const MAX_WAVE_TICKS := 12000
const MAX_PROBLEMS := 400
const PILE_UP_KINDS: Array[String] = ["tunnel", "wall", "bunker", "gate", "tunnel"]
const ODD_VALUES: Array = [
	3.0,
	3.5,
	"5",
	"",
	null,
	true,
	false,
	1 << 40,
	-(1 << 40),
	[1],
	{"a": 1},
	-1,
	0,
	1,
	2,
	7,
	49,
	2147483647,
	-2147483648,
	4294967296,
	"cannon",
	[],
	"wall",
]
const ODD_OPS: Array[String] = [
	"place",
	"demolish",
	"relocate",
	"use",
	"toggle",
	"pack_up",
	"upgrade",
	"assign",
	"buy",
	"reserve",
	"claim",
	"choose_floor",
	"reroll",
	"expand_storage",
	"start_wave",
	"step_ticks"
]

var problems: Array[String] = []
var stats := {}
var rng := RandomNumberGenerator.new()
var wave_start := 0
var save_mode := false


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds := int(args[0]) if args.size() > 0 else 10
	var steps := int(args[1]) if args.size() > 1 else 300
	save_mode = args.size() > 2 and args[2] == "save"
	for seed_value in range(1, seeds + 1):
		for wave in WAVES:
			hunt(seed_value, wave, steps)
	for line in problems:
		print(line)
	print("Lane hunt: %d problems over %d commands." % [problems.size(), _total()])
	quit(1 if not problems.is_empty() else 0)


func _total() -> int:
	var total := 0
	for key: String in stats:
		var count: int = stats[key]
		total += count
	return total


func report(label: String, text: String) -> void:
	var line := "%s: %s" % [label, text]
	if problems.size() < MAX_PROBLEMS and not problems.has(line):
		problems.append(line)


func hunt(seed_value: int, wave: int, steps: int) -> void:
	rng.seed = seed_value * 1000 + wave
	var game := Scenario.at_wave(wave, Run.V1_RULES, seed_value)
	var label := "seed %d wave %d" % [seed_value, wave]
	var kinds: Array[String] = []
	for kind: String in EconomyData.PRICES:
		if game.ruleset.sells(kind):
			kinds.append(kind)
			game.s.inventory[kind] = 6
	game.s.capacity = 200
	game.s.fish = 2000
	game.s.stock.scrap = 200
	game.s.consumables["relocate"] = 20
	game.s.consumables["platform"] = 20
	game = Scenario.reseat(game)
	for step in range(steps):
		if not save_mode:
			game.s.comfort = maxi(game.s.comfort, 60)
			game.s.fish = maxi(game.s.fish, 500)
		elif step % 9 == 8:
			game = _round_trip(game, label, step)
			if game == null:
				return
		var command := _command(game, kinds)
		var before := game.state_hash()
		var error := game.apply(command)
		var key := "%s:%s" % [command.get("op"), "ok" if error.is_empty() else error]
		stats[key] = stats.get(key, 0) + 1
		if not error.is_empty() and game.state_hash() != before:
			report(label, "refused %s (%s) changed the state" % [command, error])
		if command.get("op") == "start_wave" and error.is_empty():
			wave_start = game.s.tick
		_check(game, label, command)
		if step % 4 == 0:
			var mismatch := ReplyTests.short_list_mismatch(game)
			if not mismatch.is_empty():
				report(label, "short action list differs after %s: %s" % [command, mismatch])
		if game.s.phase in ["VICTORY", "FAILURE"]:
			break


func _round_trip(game: Run, label: String, step: int) -> Run:
	var decoded := Records.decode(JSON.parse_string(JSON.stringify(game.record(), "", false)))
	var restored: Run = decoded.game
	if restored == null:
		report(label, "a save did not load at command %d: %s" % [step, decoded.error])
		return null
	if (
		restored.state_hash() != game.state_hash()
		or restored.inspect() != game.inspect()
		or restored.actions() != game.actions()
	):
		report(label, "a save loaded different from the live run at command %d" % step)
	return restored


func _command(game: Run, kinds: Array[String]) -> Dictionary:
	var s := game.s
	if rng.randi_range(0, 11) == 0:
		return _odd()
	if s.phase == "FLOOR_CHOICE":
		return {"op": "choose_floor", "index": rng.randi_range(0, 2)}
	if s.phase == "COMBAT":
		var count := (
			rng.randi_range(1, 50) if rng.randi_range(0, 3) == 0 else rng.randi_range(20, 400)
		)
		return {"op": "step_ticks", "count": count}
	if s.phase != "CONCLAVE":
		return {"op": "step_ticks", "count": 1}
	var floor_index := s.floors.size() - 1
	if rng.randi_range(0, 4) == 0:
		floor_index = rng.randi_range(0, s.floors.size() - 1)
	var floor: FloorState = s.floors[floor_index]
	var roll := rng.randi_range(0, 99)
	var cell := _cell(floor)
	var element: ElementState = null
	if not floor.elements.is_empty():
		element = floor.elements[rng.randi_range(0, floor.elements.size() - 1)]
	if roll < 38:
		var kind := kinds[rng.randi_range(0, kinds.size() - 1)]
		if rng.randi_range(0, 2) == 0:
			kind = PILE_UP_KINDS[rng.randi_range(0, PILE_UP_KINDS.size() - 1)]
		if EconomyData.is_station(kind):
			cell = -1 - rng.randi_range(0, floor.slots)
		return {"op": "place", "kind": kind, "cell": cell, "floor": floor_index}
	if roll < 52 and element != null:
		return {"op": "demolish", "id": element.id, "floor": floor_index}
	if roll < 66 and element != null:
		return {"op": "relocate", "id": element.id, "cell": cell, "floor": floor_index}
	if roll < 76:
		return {"op": "use", "kind": "platform", "cell": cell, "floor": floor_index}
	if roll < 82 and element != null:
		return {"op": "toggle", "id": element.id, "floor": floor_index}
	if roll < 88 and element != null:
		return {"op": "pack_up", "id": element.id, "floor": floor_index}
	if roll < 92 and element != null:
		return {"op": "upgrade", "id": element.id, "floor": floor_index}
	if roll < 94:
		return {"op": "start_wave"}
	return {"op": "place", "kind": "wall", "cell": cell}


## A cell of a floor, drawn across every class: off the board, pads, entrances, the Nap Spot, lots,
## lanes and plain floor beside a lane.
func _cell(floor: FloorState) -> int:
	var pool := rng.randi_range(0, 9)
	if pool == 0:
		return rng.randi_range(-3, floor.width * floor.height + 3)
	if pool == 1 and not floor.pads.is_empty():
		return floor.pads[rng.randi_range(0, floor.pads.size() - 1)]
	if pool == 2:
		return floor.entries[rng.randi_range(0, floor.entries.size() - 1)]
	if pool == 3:
		return floor.goal
	if pool == 4 and not floor.lots.is_empty():
		return floor.lots[rng.randi_range(0, floor.lots.size() - 1)]
	if pool <= 7 and not floor.lanes.is_empty():
		return floor.lanes[rng.randi_range(0, floor.lanes.size() - 1)]
	var gaps := Board.interior_gaps(floor)
	if not gaps.is_empty():
		return gaps[rng.randi_range(0, gaps.size() - 1)]
	return rng.randi_range(0, floor.width * floor.height - 1)


## A command with an operation of the Conclave and arguments of the wrong type or range.
func _odd() -> Dictionary:
	var command := {"op": ODD_OPS[rng.randi_range(0, ODD_OPS.size() - 1)]}
	for key: String in ["kind", "cell", "id", "floor", "kitten", "index", "count", "ids", "facing"]:
		if rng.randi_range(0, 2) == 0:
			command[key] = ODD_VALUES[rng.randi_range(0, ODD_VALUES.size() - 1)]
	if rng.randi_range(0, 3) == 0:
		var kinds := ["wall", "tunnel", "platform", "relocate", "cannon", "rug"]
		command["kind"] = kinds[rng.randi_range(0, kinds.size() - 1)]
	return command


func _check(game: Run, label: String, last: Dictionary) -> void:
	var s := game.s
	var seen_ids := {}
	for floor_index in range(s.floors.size()):
		var floor: FloorState = s.floors[floor_index]
		var cells := {}
		for element in floor.elements:
			var tag := (
				"floor %d %s #%d at %d" % [floor_index, element.kind, element.id, element.cell]
			)
			if seen_ids.has(element.id):
				report(label, "duplicate id %d after %s" % [element.id, last])
			seen_ids[element.id] = true
			if cells.has(element.cell):
				report(
					label,
					"two items on cell %d of floor %d after %s" % [element.cell, floor_index, last]
				)
			cells[element.cell] = true
			_check_class(floor, element, tag, label, last)
		if floor.has_lanes():
			var routes := Board.routes(floor, 100, game.ruleset.weapons_block_path)
			for entry in floor.entries:
				for mode: String in ["basic", "smart"]:
					var path: Array = routes.get("%s:%d" % [mode, entry], [])
					if path.is_empty():
						report(
							label,
							(
								"SEALED floor %d entry %d (%s) after %s"
								% [floor_index, entry, mode, last]
							)
						)
	if s.fish < 0 or s.comfort < 0 or s.stock.scrap < 0:
		report(label, "negative fish, comfort or scrap after %s" % [last])
	for kind: String in s.inventory:
		if s.inventory[kind] < 0:
			report(label, "negative inventory of %s after %s" % [kind, last])
	for kind: String in s.consumables:
		if s.consumables[kind] < 0:
			report(label, "negative consumable %s after %s" % [kind, last])
	if s.phase != "COMBAT" or s.combat == null:
		return
	if s.combat.boss == null and s.tick - wave_start > MAX_WAVE_TICKS:
		report(label, "the wave is still running after %d ticks" % (s.tick - wave_start))
	var top: FloorState = s.floors.back()
	for enemy in s.combat.enemies:
		var actor: Dictionary = CombatData.ENEMIES.get(enemy.kind, {})
		if enemy.cell < 0 or enemy.cell >= top.width * top.height:
			report(label, "enemy %s is off the board at %d" % [enemy.kind, enemy.cell])
		elif (
			top.has_lanes() and actor.get("route", "") != "flying" and not top.lanes.has(enemy.cell)
		):
			report(label, "ground enemy %s is off the lanes at %d" % [enemy.kind, enemy.cell])


func _check_class(
	floor: FloorState, element: ElementState, tag: String, label: String, last: Dictionary
) -> void:
	if element.cell < 0:
		if not EconomyData.is_station(element.kind) or -1 - element.cell >= floor.slots:
			report(label, "%s is in a bad slot after %s" % [tag, last])
		return
	if not floor.has_lanes():
		return
	if floor.entries.has(element.cell) or element.cell == floor.goal:
		report(label, "%s stands on an entrance or the Nap Spot after %s" % [tag, last])
	var kind_class := Board.cell_class(element.kind)
	if EconomyData.is_station(element.kind):
		report(label, "%s is a station on a cell after %s" % [tag, last])
	elif kind_class == Board.PAD_CLASS and not floor.pads.has(element.cell):
		report(label, "%s is a weapon off the pads after %s" % [tag, last])
	elif kind_class == Board.LANE_CLASS and not floor.lanes.has(element.cell):
		report(label, "%s is a lane item off the lanes after %s" % [tag, last])
	elif (
		kind_class == Board.SLOW_CLASS
		and not (floor.lanes.has(element.cell) or floor.pads.has(element.cell))
	):
		report(label, "%s is a slowdown off lanes and pads after %s" % [tag, last])
