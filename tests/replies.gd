extends RefCounted
## Reply size: the short actions list (Run.actions(true)) says exactly what the full one
## does, and on a stress-sized board the default actions and inspect replies stay within
## a reading budget.

const Run = preload("res://sim/run.gd")
const Economy = preload("res://sim/economy.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const Scenario = preload("res://tests/scenario.gd")
const Presentation = preload("res://tools/presentation.gd")
const Compact = preload("res://tools/compact.gd")

## Budgets for a two-floor 64×31 V1 Conclave with sixty elements and 24 kittens.
const ACTION_ENTRIES := 200
const ACTION_BYTES := 16_000
# Item descriptions (every placeable kind the player owns or sees) take about 3 000 of these bytes,
# consumable descriptions about 3 000 more. Raised from 29 000 when the Toy Workshop began
# stocking finished weapons (two more stock kinds in the stress inventory), then for the
# fresh-floor ramp and pack-up facts, then for the counter-buff consumables (ebi nigiri, unagi
# roll, catnip scent), the five v1 traps and the Roomba challenge, then for enemy_info and the
# consumables note.
const INSPECT_BYTES := 39_000
const STRESS_WIDTH := 64
const STRESS_HEIGHT := 31

static var failures: Array = []


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("Replies: " + message)


static func run() -> Array:
	failures = []
	families_match_full_list()
	stress_board_budget()
	return failures


## Every concrete command a short entry stands for, as JSON text.
static func _expand(entry: Dictionary) -> Array:
	var base := entry.duplicate()
	for key: String in ["cells", "ids", "id_choices", "kittens", "together"]:
		base.erase(key)
	if entry.has("cells"):
		base.erase("count")
	var commands: Array = [base]
	for id_key: String in ["ids", "id_choices"]:
		if entry.has(id_key):
			var ids: Array = entry[id_key]
			commands = _vary(commands, "id", ids)
	if entry.has("kittens"):
		var kittens: Array = entry.kittens
		commands = _vary(commands, "kitten", kittens)
	if entry.has("cells"):
		var cells: Array = []
		for range_pair: Array in entry.cells:
			for cell in range(range_pair[0], range_pair[1] + 1):
				cells.append(cell)
		if cells.size() != entry.count:
			return ["count %d for %d cells in %s" % [entry.count, cells.size(), entry]]
		commands = _vary(commands, "cell", cells)
	return commands.map(func(c: Dictionary) -> String: return JSON.stringify(c, "", true))


static func _vary(commands: Array, key: String, values: Array) -> Array:
	var result: Array = []
	for command: Dictionary in commands:
		for value: Variant in values:
			var concrete := command.duplicate()
			concrete[key] = value
			result.append(concrete)
	return result


static func _same_commands(game: Run, label: String) -> void:
	var mismatch := short_list_mismatch(game)
	check(mismatch.is_empty(), "%s: %s" % [label, mismatch])


## Why the short list (Run.actions(true)) does not stand for exactly the full one, or "".
## The fuzz suite asks this on random states too.
static func short_list_mismatch(game: Run) -> String:
	var full := {}
	for action: Dictionary in game.actions():
		full[JSON.stringify(action, "", true)] = true
	var short := {}
	for entry: Dictionary in game.actions(true):
		for text: String in _expand(entry):
			if short.has(text):
				return "a short entry repeats %s" % text
			short[text] = true
	var missing := full.keys().filter(func(text: String) -> bool: return not short.has(text))
	var extra := short.keys().filter(func(text: String) -> bool: return not full.has(text))
	if missing.is_empty() and extra.is_empty():
		return ""
	return (
		"the short list must stand for the full one; missing %s, extra %s"
		% [missing.slice(0, 5), extra.slice(0, 5)]
	)


## The short list stands for exactly the full list, including walls whose cells would
## close a route, relocations and crews; a consumable in stock comes first.
static func families_match_full_list() -> void:
	var game := Run.new(42, Run.V1_RULES)
	var s := game.s
	# An 8×5 floor buildable to its edges, so walls can close it: one entrance on the
	# left, the Nap Spot on the right and a wall down column 3 but for the gap at row 1.
	var floor: FloorState = s.floors[0]
	Scenario.open_grid(floor)
	var width := 8
	floor.width = width
	floor.height = 5
	floor.entries = [2 * width]
	floor.goal = 2 * width + 6
	floor.buildable.clear()
	for cell in range(width * floor.height):
		if cell != floor.entries[0] and cell != floor.goal:
			floor.buildable.append(cell)
	floor.elements.clear()
	var id := 100
	for y in range(floor.height):
		if y != 1:
			floor.elements.append(ElementState.new(id, "wall", y * width + 3, -1))
			id += 1
	floor.elements.append(ElementState.new(id, "cannon", 6, -1))
	floor.elements.append(ElementState.new(id + 1, "mine", 33, -1))
	floor.elements.append(ElementState.new(id + 2, "kitchen", -1, -1))
	id += 1
	s.next_element_id = id + 2
	s.inventory.wall = 1
	s.consumables.relocate = 1
	s.consumables.comfort = 1
	s.comfort = 50
	game = Scenario.reseat(game)
	_same_commands(game, "a walled V1 Conclave")
	var short := game.actions(true)
	var first_action: Dictionary = short[0]
	check(
		first_action == {"op": "use", "kind": "comfort"},
		"a consumable in stock must come first: %s" % [short.slice(0, 3)]
	)
	var gap := width + 3
	check(
		(
			Economy.command(game.s, {"op": "place", "kind": "wall", "cell": gap}, true)
			== "route_blocked"
		),
		"the fixture's gap must be the last way through"
	)
	for entry: Dictionary in short:
		if entry.op == "place" and entry.kind == "wall":
			for range_pair: Array in entry.cells:
				var first_cell: int = range_pair[0]
				var last_cell: int = range_pair[1]
				check(
					gap < first_cell or gap > last_cell,
					"a wall must not be offered on the last gap"
				)
	_same_commands(Run.new(7), "a standard opening")


static func _stress_floor(level: int) -> FloorState:
	var floor := FloorState.new()
	var middle := STRESS_HEIGHT >> 1
	floor.width = STRESS_WIDTH
	floor.height = STRESS_HEIGHT
	floor.entries = [middle * STRESS_WIDTH, 3 * STRESS_WIDTH, (STRESS_HEIGHT - 4) * STRESS_WIDTH]
	floor.goal = middle * STRESS_WIDTH + STRESS_WIDTH - 2
	for y in range(1, STRESS_HEIGHT - 1):
		for x in range(1 + (y + level) % 2, STRESS_WIDTH - 1):
			var cell := y * STRESS_WIDTH + x
			if cell != floor.goal:
				floor.buildable.append(cell)
	floor.slots = 12
	return floor


## A Conclave like the blind stress board's wave five (64×31 floors, three entrances, 24
## kittens, plenty of fish, a relocation and a comfort item in stock), then its combat.
static func stress_board_budget() -> void:
	var game := Run.new(1868926436, Run.V1_RULES)
	var s := game.s
	s.floors.clear()
	var kinds: Array[String] = ["cannon", "sling", "mine", "wrapper", "ballista", "lure"]
	var id := 0
	for level in range(1, 3):
		var floor := _stress_floor(level)
		for index in range(28):
			var cell: int = floor.buildable[(index * 53) % floor.buildable.size()]
			floor.elements.append(ElementState.new(id, kinds[index % kinds.size()], cell, -1))
			id += 1
		floor.elements.append(ElementState.new(id, "wall", floor.buildable[7], -1))
		floor.elements.append(ElementState.new(id + 1, "kitchen", -1, -1))
		id += 2
		s.floors.append(floor)
	s.next_element_id = id
	while s.kittens.size() < 24:
		s.kittens.append(KittenState.new(s.kittens.size(), 0, "regular", ""))
	s.fish = 3000
	s.capacity = 40
	s.inventory = {"cannon": 3, "sling": 2, "wall": 2, "mine": 1, "toy": 1}
	s.consumables.relocate = 2
	s.consumables.comfort = 1
	s.comfort = 50
	s.wave = 7
	for level in range(3):
		s.choices.append(_stress_floor(level))
	game = Scenario.reseat(game)
	var actions := Compact.action_quotes(game.actions(true), game.upgrade_quotes())
	var action_bytes := JSON.stringify(actions).length()
	check(
		actions.size() < ACTION_ENTRIES and action_bytes < ACTION_BYTES,
		(
			"a stress Conclave's actions must stay within %d entries and %d bytes: %d, %d"
			% [ACTION_ENTRIES, ACTION_BYTES, actions.size(), action_bytes]
		)
	)
	var first_stress_action: Dictionary = actions[0]
	check(
		first_stress_action == {"op": "use", "kind": "comfort"},
		"the comfort item must lead the stress actions"
	)
	var conclave := _short_inspection(game)
	var conclave_bytes := JSON.stringify(conclave).length()
	check(
		conclave_bytes < INSPECT_BYTES,
		"a stress Conclave inspect must stay under %d bytes: %d" % [INSPECT_BYTES, conclave_bytes]
	)
	var conclave_floors: Array = conclave.floors
	var conclave_floor: Dictionary = conclave_floors[0]
	var conclave_buildable: Array = conclave_floor.buildable
	var gives_ranges: bool = (
		conclave_floor.buildable_count == s.floors[0].buildable.size()
		and conclave_buildable[0] is Array
	)
	check(gives_ranges, "inspect must give buildable cells as ranges with their count")
	var choice: Dictionary = conclave.choices[0]
	var choice_layout: String = choice.layout
	var choice_is_summary: bool = (
		not choice.has("buildable")
		and choice.buildable_count > 0
		and choice.flanks == 2
		and choice_layout.contains("64×31")
	)
	check(choice_is_summary, "a floor choice must be a summary: %s" % choice)
	var full_floors: Array = game.inspect().floors
	var full_floor: Dictionary = full_floors[0]
	var keeps_cells: bool = full_floor.buildable == s.floors[0].buildable
	check(keeps_cells, "the whole view must keep the cell list")
	check(game.apply({"op": "start_wave"}).is_empty(), "the stress wave must start")
	game.apply({"op": "step_ticks", "count": 200})
	var combat := _short_inspection(game)
	var enemies: Array = combat.combat.enemies
	check(
		not enemies.is_empty() and combat.has("storage"),
		"combat inspect must show enemies and storage"
	)
	for enemy: Dictionary in enemies:
		var next_cells: Array = enemy.next
		var row_is_short: bool = (
			not enemy.has("path") and enemy.floor == 1 and next_cells.size() <= Compact.NEXT_CELLS
		)
		check(row_is_short, "an enemy row must name its floor and only the next cells: %s" % enemy)
	var combat_bytes := JSON.stringify(combat).length()
	check(
		combat_bytes < INSPECT_BYTES,
		"a stress combat inspect must stay under %d bytes: %d" % [INSPECT_BYTES, combat_bytes]
	)


static func _short_inspection(game: Run) -> Dictionary:
	var snapshot := game.inspect()
	snapshot.phase = game.s.phase
	return Compact.inspection(Presentation.inspection(snapshot, "en"), "en")
