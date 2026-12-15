extends RefCounted
## The lane rules (cat-tree redesign): the layout library, floors read from layouts, where each
## kind of item may stand, lane routing with the seal rule, platforms as new pads, and the
## floors offered after a fifth wave.

const Board = preload("res://sim/board.gd")
const Layout = preload("res://sim/layout.gd")
const LayoutData = preload("res://definitions/layouts.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Run = preload("res://sim/run.gd")
const StateShape = preload("res://sim/state/state_shape.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Scenario = preload("res://tests/scenario.gd")

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Lanes: " + message)


static func run() -> Array:
	failures = []
	library_is_sound()
	parsing()
	placement_classes()
	seal_rule()
	tunnels_never_seal()
	demolish_rebuilds_routes()
	relocation_cannot_seal()
	routes_stay_on_lanes()
	platforms_make_pads()
	elements_by_cell()
	floor_state_round_trips()
	offers_differ()
	a_wave_is_fought_on_the_lanes()
	blockers_cost_more()
	buildable_cells_take_something()
	older_rules_keep_generated_floors()
	return failures


## inspect's buildable list is what place accepts: a lane cell that a barricade would seal still
## takes a trap, so it stays listed, and every listed cell takes some item.
static func buildable_cells_take_something() -> void:
	var rules := Ruleset.new()
	var kinds: Array[String] = []
	for kind: String in EconomyData.ELEMENTS:
		if not EconomyData.is_station(kind):
			kinds.append(kind)
	var sealed := 0
	for id: String in LayoutData.LAYOUTS:
		var floor := Layout.floor_from(id)
		for cell in floor.buildable:
			var accepted := false
			var barricade_accepted := false
			for kind in kinds:
				if Economy._location(floor, kind, cell, rules).is_empty():
					accepted = true
					if Board.blocks(kind, false):
						barricade_accepted = true
			check(accepted, "%s cell %d is buildable but takes nothing" % [id, cell])
			if accepted and not barricade_accepted and floor.lanes.has(cell):
				sealed += 1
	check(sealed > 0, "some lane cell is sealed for barricades yet still takes a trap")


static func _game_on(layout_id: String) -> Run:
	for seed_value in range(1, 400):
		if Layout.choose(seed_value, 1, 0) == layout_id:
			return Run.new(seed_value, Run.V1_RULES)
	check(false, "no seed in range draws %s for floor 1" % layout_id)
	return Run.new(1, Run.V1_RULES)


static func _cell(floor: FloorState, row: int, column: int) -> int:
	return row * floor.width + column


static func library_is_sound() -> void:
	var by_tier := {}
	for id: String in LayoutData.LAYOUTS:
		var layout: Dictionary = LayoutData.LAYOUTS[id]
		var rows: Array = layout.rows
		for problem in Layout.problems(id, rows):
			check(false, problem)
		check(rows.size() == LayoutData.HEIGHT, "%s is %d rows tall" % [id, rows.size()])
		var tier: int = layout.tier
		by_tier[tier] = by_tier.get(tier, 0) + 1
	var seen := {}
	for id: String in LayoutData.LAYOUTS:
		var key := str(LayoutData.LAYOUTS[id].rows)
		check(not seen.has(key), "%s repeats another layout's map" % id)
		seen[key] = id
	for tier in range(1, LayoutData.LAST_TIER + 1):
		check(
			by_tier.get(tier, 0) == 12,
			"tier %d has 12 layouts (3 drawn, 9 generated), has %d" % [tier, by_tier.get(tier, 0)]
		)
	# Harder tiers add entrances and take pads away.
	var last_pads := 99
	for tier in range(1, LayoutData.LAST_TIER + 1):
		for id in LayoutData.ids_for_tier(tier):
			var floor := Layout.floor_from(id)
			check(floor.pads.size() <= last_pads, "%s has no more pads than the tier before" % id)
			check(
				floor.entries.size() >= mini(tier, 3) - 1 and floor.entries.size() <= 3,
				"%s has a fitting number of entrances" % id
			)
		last_pads = Layout.floor_from(LayoutData.ids_for_tier(tier)[0]).pads.size()


static func parsing() -> void:
	var floor := Layout.floor_from("t1_diamond")
	check(floor.width == 12 and floor.height == 10, "a layout is 12 by 10")
	check(floor.has_lanes() and floor.layout_id == "t1_diamond", "it keeps its id and lanes")
	check(floor.entries == [_cell(floor, 4, 0)], "the entrance is the west cell of row 4")
	check(floor.goal == _cell(floor, 4, 11), "the Nap Spot is the east cell of row 4")
	check(floor.lots.size() == 4 and floor.slots == 4, "four lots make four station slots")
	check(floor.lots[0] == 0, "lots count in reading order of their top-left cell")
	check(not floor.buildable.has(floor.goal), "the Nap Spot is not buildable")
	check(not floor.buildable.has(floor.entries[0]), "an entrance is not buildable")
	check(
		floor.buildable.size() == floor.pads.size() + floor.trap_cells().size(),
		"buildable is pads plus open lane cells"
	)
	check(Layout.floor_from("no_such_layout") == null, "an unknown id gives no floor")
	var broken := Layout.problems("broken", ["E=P.", "..L."])
	check(not broken.is_empty(), "a map without a Nap Spot is flagged")


## upgrade, assign, toggle, demolish and pack_up name an element by its cell as well as its id.
static func elements_by_cell() -> void:
	var game := _game_on("t1_diamond")
	var floor: FloorState = game.s.floors[0]
	var pad := floor.pads[0]
	game.s.inventory["cannon"] = 2
	game.s.fish = 500
	check(
		game.apply({"op": "place", "kind": "cannon", "cell": pad}).is_empty(), "a cannon is placed"
	)
	var element: ElementState = null
	for candidate in floor.elements:
		if candidate.cell == pad:
			element = candidate
	check(element != null, "the cannon stands on its pad")
	if element == null:
		return
	var level := element.level
	check(game.apply({"op": "upgrade", "cell": pad}).is_empty(), "upgrade accepts the cell")
	check(element.level == level + 1, "the cell addressed the cannon that stands on it")
	check(
		game.apply({"op": "upgrade", "cell": _cell(floor, 0, 5)}) != "",
		"a cell with nothing on it is refused"
	)
	check(game.apply({"op": "demolish", "cell": pad}).is_empty(), "demolish accepts the cell")


static func placement_classes() -> void:
	var game := _game_on("t1_diamond")
	var floor: FloorState = game.s.floors[0]
	var lane := _cell(floor, 2, 5)
	var pad := floor.pads[0]
	var plain := _cell(floor, 7, 0)
	game.s.inventory["cannon"] = 3
	game.s.inventory["wall"] = 3
	game.s.inventory["wrapper"] = 3
	game.s.inventory["mine"] = 3
	check(
		game.apply({"op": "place", "kind": "cannon", "cell": lane}) == "not_a_pad",
		"a weapon on a lane is refused with not_a_pad"
	)
	check(
		game.apply({"op": "place", "kind": "cannon", "cell": plain}) == "invalid_tile",
		"a weapon on plain floor is refused with invalid_tile"
	)
	check(
		game.apply({"op": "place", "kind": "wall", "cell": pad}) == "not_a_lane",
		"a barricade on a pad is refused with not_a_lane"
	)
	check(
		game.apply({"op": "place", "kind": "mine", "cell": pad}) == "not_a_lane",
		"a trap on a pad is refused with not_a_lane"
	)
	check(
		game.apply({"op": "place", "kind": "mine", "cell": floor.entries[0]}) == "invalid_tile",
		"nothing goes on the entrance cell"
	)
	check(
		game.apply({"op": "place", "kind": "mine", "cell": floor.goal}) == "invalid_tile",
		"nothing goes on the Nap Spot"
	)
	check(
		game.apply({"op": "place", "kind": "cannon", "cell": pad}).is_empty(), "a weapon fits a pad"
	)
	check(
		game.apply({"op": "place", "kind": "mine", "cell": lane}).is_empty(), "a trap fits a lane"
	)
	check(
		game.apply({"op": "place", "kind": "wrapper", "cell": floor.pads[1]}).is_empty(),
		"a slowdown fits a pad"
	)
	check(
		game.apply({"op": "place", "kind": "wrapper", "cell": _cell(floor, 2, 6)}).is_empty(),
		"a slowdown fits a lane"
	)
	check(
		game.apply({"op": "place", "kind": "cannon", "cell": pad}) == "occupied",
		"a pad holds one weapon"
	)
	var legal := game.actions()
	var cannon_cells: Array[int] = []
	for action: Dictionary in legal:
		if action.get("op") == "place" and action.get("kind") == "cannon":
			cannon_cells.append(action.cell)
	check(not cannon_cells.is_empty(), "the legal actions offer cannon cells")
	for cell in cannon_cells:
		check(floor.pads.has(cell), "legal cannon cell %d is a pad" % cell)
	# Stations stand on lots, never on a cell.
	game.s.inventory["infirmary"] = 1
	check(
		game.apply({"op": "place", "kind": "infirmary", "cell": pad}) == "invalid_attachment",
		"a station is refused on a cell"
	)


static func seal_rule() -> void:
	var game := _game_on("t1_diamond")
	var floor: FloorState = game.s.floors[0]
	game.s.inventory["wall"] = 5
	var upper := _cell(floor, 2, 5)
	var lower := _cell(floor, 6, 5)
	var trunk := _cell(floor, 4, 1)
	check(
		game.apply({"op": "place", "kind": "wall", "cell": upper}).is_empty(),
		"a barricade across one branch is allowed"
	)
	check(
		game.apply({"op": "place", "kind": "wall", "cell": lower}) == "route_blocked",
		"closing the second branch too is refused"
	)
	check(
		game.apply({"op": "place", "kind": "wall", "cell": trunk}) == "route_blocked",
		"a barricade on the only trunk is refused"
	)
	var cells: Array[int] = []
	for action: Dictionary in game.actions():
		if action.get("op") == "place" and action.get("kind") == "wall":
			cells.append(action.cell)
	check(not cells.has(lower), "the legal actions leave out the sealing cell")
	check(cells.has(_cell(floor, 2, 7)), "the legal actions keep the free upper-branch cells")


## Adversarial lane hunt: a pair of tunnel mouths is a shortcut, never a way round a barricade. The
## seal rule reads the lanes alone, so leaning a second barricade on a tunnel is refused, and no
## demolish, relocation or re-pairing of mouths can leave an entrance without a lane route.
static func tunnels_never_seal() -> void:
	var game := _game_on("t1_diamond")
	var floor: FloorState = game.s.floors[0]
	game.s.capacity = 40
	game.s.inventory["wall"] = 5
	game.s.inventory["tunnel"] = 5
	game.s.inventory["gate"] = 2
	var trunk := _cell(floor, 4, 2)
	var rejoin := _cell(floor, 4, 9)
	var upper := _cell(floor, 2, 5)
	var lower := _cell(floor, 6, 5)
	check(
		game.apply({"op": "place", "kind": "tunnel", "cell": trunk}).is_empty(),
		"a first mouth fits"
	)
	check(
		game.apply({"op": "place", "kind": "tunnel", "cell": rejoin}).is_empty(),
		"a second mouth beyond the fork fits"
	)
	check(
		game.apply({"op": "place", "kind": "wall", "cell": upper}).is_empty(),
		"a barricade across one branch is allowed beside a tunnel"
	)
	check(
		game.apply({"op": "place", "kind": "wall", "cell": lower}) == "route_blocked",
		"the tunnel does not make the second branch's barricade legal"
	)
	check(
		game.apply({"op": "place", "kind": "gate", "cell": lower}) == "route_blocked",
		"a closed gate on the second branch is refused beside a tunnel"
	)
	var offered: Array[int] = []
	for action: Dictionary in game.actions():
		if action.get("op") == "place" and action.get("kind") == "wall":
			offered.append(action.cell)
	check(not offered.has(lower), "the legal actions leave out the sealing cell beside a tunnel")
	# Taking a mouth away leaves every entrance its lane route.
	var mouths: Array[ElementState] = []
	for element in floor.elements:
		if element.kind == "tunnel":
			mouths.append(element)
	check(mouths.size() == 2, "both mouths stand")
	check(
		game.apply({"op": "demolish", "id": mouths[0].id}).is_empty(), "a mouth can be demolished"
	)
	check(Board.entrances_open(floor), "the entrance keeps its lane route after a mouth leaves")
	var cached: Array = game.routes.get("basic:%d" % floor.entries[0], [])
	check(not cached.is_empty(), "the cached route is open")
	# Three mouths pair in id order; removing the first re-pairs the other two.
	game.s.inventory["tunnel"] = 5
	game.apply({"op": "place", "kind": "tunnel", "cell": _cell(floor, 2, 6)})
	game.apply({"op": "place", "kind": "tunnel", "cell": _cell(floor, 6, 6)})
	var standing: Array[ElementState] = floor.elements.duplicate()
	for element: ElementState in standing:
		if element.kind == "tunnel":
			game.apply({"op": "demolish", "id": element.id})
			check(Board.entrances_open(floor), "every re-pairing keeps a lane route")
	check(
		game.apply({"op": "place", "kind": "wall", "cell": lower}) == "route_blocked",
		"with the tunnels gone the second branch still cannot be closed"
	)


## Demolishing a barricade rebuilds the cached routes: the walkers' route goes round the wall
## while it stands and is the unblocked route again once it is gone, and the freed branch can
## take the barricade that the seal rule refused before.
static func demolish_rebuilds_routes() -> void:
	var game := _game_on("t1_diamond")
	var floor: FloorState = game.s.floors[0]
	game.s.inventory["wall"] = 3
	var open_routes: Dictionary = game.routes.duplicate(true)
	var upper := _cell(floor, 2, 5)
	var lower := _cell(floor, 6, 5)
	check(game.apply({"op": "place", "kind": "wall", "cell": upper}).is_empty(), "wall placed")
	var walled_key := "basic:%d" % floor.entries[0]
	var walled: Array = game.routes.get(walled_key, [])
	check(
		not walled.is_empty() and not walled.has(upper) and walled.has(lower),
		"with the upper branch walled the cached route runs along the lower branch"
	)
	check(game.apply({"op": "place", "kind": "wall", "cell": lower}) == "route_blocked", "sealed")
	var wall_id := -1
	for element in floor.elements:
		if element.cell == upper:
			wall_id = element.id
	check(game.apply({"op": "demolish", "id": wall_id}).is_empty(), "the wall is demolished")
	check(
		game.routes == Board.routes(floor, 100, game.ruleset.weapons_block_path),
		"after demolishing, the cached routes equal a fresh search"
	)
	check(game.routes == open_routes, "the routes are the unblocked ones again")
	check(
		game.apply({"op": "place", "kind": "wall", "cell": lower}).is_empty(),
		"the branch the wall had blocked can be walled once it is gone"
	)
	var closed: Array = game.routes.get(walled_key, [])
	check(closed.has(upper) and not closed.has(lower), "the route now runs along the upper branch")


## A relocation is judged as a placement is: moving a barricade to a cell that would seal the
## last route is refused atomically (no token spent, nothing moved, state hash unchanged), moving
## it to a cell that leaves a route is accepted, and the barricade's own old cell does not count
## against it.
static func relocation_cannot_seal() -> void:
	var game := _game_on("t1_diamond")
	var floor: FloorState = game.s.floors[0]
	game.s.inventory["wall"] = 3
	game.s.consumables["relocate"] = 3
	var upper := _cell(floor, 2, 5)
	var spare := _cell(floor, 2, 7)
	var lower := _cell(floor, 6, 5)
	var trunk := _cell(floor, 4, 1)
	game.apply({"op": "place", "kind": "wall", "cell": upper})
	game.apply({"op": "place", "kind": "wall", "cell": spare})
	var moving := -1
	for element in floor.elements:
		if element.cell == spare:
			moving = element.id
	var before := game.state_hash()
	for target: int in [lower, trunk]:
		var move := {"op": "relocate", "id": moving, "cell": target}
		check(game.apply(move) == "route_blocked", "relocating to cell %d would seal" % target)
		check(
			game.state_hash() == before, "a refused relocation changes nothing (cell %d)" % target
		)
	check(game.s.consumables.relocate == 3, "a refused relocation spends no token")
	var offered := false
	for action: Dictionary in game.actions():
		if action.get("op") == "relocate":
			var cells: Array = action.get("cells", [])
			offered = offered or cells.has(lower) or cells.has(trunk)
	check(not offered, "the legal actions offer no sealing relocation")
	var free := _cell(floor, 2, 6)
	check(game.apply({"op": "relocate", "id": moving, "cell": free}).is_empty(), "a safe move")
	check(game.s.consumables.relocate == 2, "an accepted relocation spends one token")
	# A lone barricade may move onto the other branch: its old cell stops blocking.
	var lone := _game_on("t1_diamond")
	var lone_floor: FloorState = lone.s.floors[0]
	lone.s.inventory["wall"] = 1
	lone.s.consumables["relocate"] = 1
	lone.apply({"op": "place", "kind": "wall", "cell": upper})
	var lone_id := -1
	for element in lone_floor.elements:
		if element.cell == upper:
			lone_id = element.id
	var lone_error := lone.apply({"op": "relocate", "id": lone_id, "cell": lower})
	check(lone_error.is_empty(), "a lone barricade can move to the other branch: " + lone_error)


static func routes_stay_on_lanes() -> void:
	var game := Run.new(42, Run.V1_RULES)
	for id: String in LayoutData.LAYOUTS:
		var floor := Layout.floor_from(id)
		game.s.floors[0] = floor
		var approach := Run.Combat.climb(game.s)[0].path
		check(
			not approach.is_empty() and approach.back() == floor.goal, "%s: boss reaches nap" % id
		)
		for cell in approach:
			check(floor.lanes.has(cell), "%s: boss leaves the lane at %d" % [id, cell])
		var routes := Board.routes(floor)
		for mode: String in ["basic", "smart", "climb"]:
			for entry: int in floor.entries:
				var path: Array = routes.get("%s:%d" % [mode, entry], [])
				check(
					not path.is_empty(), "%s: %s route from entrance %d exists" % [id, mode, entry]
				)
				for cell: int in path:
					check(
						floor.lanes.has(cell),
						"%s: %s route leaves the lanes at %d" % [id, mode, cell]
					)
				if not path.is_empty():
					check(path.back() == floor.goal, "%s: the route ends at the Nap Spot" % id)
	# Branching floors have more than one route: closing any single lane cell of the trident leaves
	# a way through.
	var trident := Layout.floor_from("t1_trident")
	var branch := _cell(trident, 1, 7)
	var walled: Array[ElementState] = [ElementState.new(1, "wall", branch)]
	var routes := Board.routes(trident.with_elements(walled))
	var path: Array = routes["basic:%d" % trident.entries[0]]
	check(not path.is_empty(), "a wall on one branch leaves a route")
	check(not path.has(branch), "the route goes around the wall")


static func platforms_make_pads() -> void:
	var game := _game_on("t1_diamond")
	var floor: FloorState = game.s.floors[0]
	var gaps := Board.interior_gaps(floor)
	for cell in range(floor.width * floor.height):
		check(
			gaps.has(cell) == Board.platform_refusal(floor, cell).is_empty(),
			"platform hints agree with validation on cell %d" % cell
		)
	var beside := _cell(floor, 5, 2)
	check(gaps.has(beside), "plain floor beside a lane takes a platform")
	check(not gaps.has(floor.lanes[0]), "a lane takes none")
	check(
		(
			Board.platform_refusal(floor, _cell(floor, 7, 0)) == "platform_not_beside_lane"
			or Board.platform_refusal(floor, _cell(floor, 7, 0)).is_empty()
		),
		"a far cell is judged by its lane neighbours"
	)
	check(
		Board.platform_refusal(floor, _cell(floor, 0, 0)) == "platform_reserved_cell",
		"a lot cell is reserved"
	)
	check(
		Board.platform_refusal(floor, _cell(floor, 2, 4)) == "platform_reserved_cell",
		"a lane cell is reserved"
	)
	check(Board.platform_refusal(floor, 999) == "platform_off_board", "off the board is refused")
	for window_cell in Board.window_cells(floor):
		check(
			Board.platform_refusal(floor, window_cell) == "platform_reserved_cell",
			"window cell %d is reserved" % window_cell
		)
	var before := floor.pads.size()
	var pads_before := floor.pads.duplicate()
	Board.add_buildable(floor, beside)
	check(floor.pads.size() == before + 1 and floor.pads.has(beside), "a platform adds a pad")
	check(floor.buildable.has(beside), "the pad is buildable")
	game.s.inventory["cannon"] = 1
	check(
		game.apply({"op": "place", "kind": "cannon", "cell": beside}).is_empty(),
		"a weapon stands on the platform's pad"
	)
	check(pads_before.size() == before, "the first pad list was a copy")


static func floor_state_round_trips() -> void:
	var floor := Layout.floor_from("t3_trunk")
	var again := FloorState.from_dict(floor.to_dict())
	check(again.layout_id == "t3_trunk", "the layout id survives a save")
	check(again.lanes == floor.lanes and again.pads == floor.pads, "lanes and pads survive")
	check(again.lots == floor.lots and again.slots == floor.slots, "lots survive")
	var plain := Board.generate(7, 1)
	var plain_dict := plain.to_dict()
	check(
		not plain_dict.has("layout_id") and not plain_dict.has("lanes"),
		"generated floors add no keys"
	)
	var game := _game_on("t1_serpent")
	var record := game.record()
	var saved: Dictionary = record.snapshot
	saved.preview = {"budget": -1}
	var other := Run.new(1, Run.V1_RULES)
	check(other.restore_snapshot(saved, game.s.seed), "a lane run's snapshot loads")
	check(
		other.preview == Run.Combat.preview(other.s), "restore refreshes a stale Conclave preview"
	)
	var restored: FloorState = other.s.floors[0]
	check(
		restored.layout_id == "t1_serpent" and restored.has_lanes(), "the floor loads as a layout"
	)
	check(other.state_hash() == game.state_hash(), "the loaded state hashes the same")
	_loads_refuse_wrong_layouts(game)


static func _loads_refuse_wrong_layouts(game: Run) -> void:
	var state := _state_with_floor(game, {})
	check(StateShape.matches(state), "the unedited state fits")
	check(
		not StateShape.matches(_state_with_floor(game, {"layout_id": "t9_nowhere"})), "unknown id"
	)
	var stale := Run.new(1, Run.V1_RULES)
	var before := stale.state_hash()
	var saved: Dictionary = game.record().snapshot
	var snapshot: Dictionary = saved.duplicate(true)
	var edited: Dictionary = snapshot.state
	var edited_floors: Array = edited.floors
	var edited_first: Dictionary = edited_floors[0]
	edited_first.layout_id = "t9_nowhere"
	check(not stale.restore_snapshot(snapshot, game.s.seed), "a load with an unknown id fails")
	check(stale.state_hash() == before, "a refused load leaves the live state alone")


static func _state_with_floor(game: Run, changes: Dictionary) -> Dictionary:
	var saved: Dictionary = game.record().snapshot
	var snapshot: Dictionary = saved.duplicate(true)
	var state: Dictionary = snapshot.state
	var floors: Array = state.floors
	var first: Dictionary = floors[0]
	first.merge(changes, true)
	return state


static func offers_differ() -> void:
	for seed_value: int in [1, 2, 3, 99]:
		for level in range(1, 8):
			var ids := {}
			for index in range(3):
				ids[Layout.choose(seed_value, level, index)] = true
			check(
				ids.size() == 3, "seed %d level %d offers 3 different layouts" % [seed_value, level]
			)
			var tier := clampi(level, 1, LayoutData.LAST_TIER)
			for id: String in ids:
				var layout: Dictionary = LayoutData.LAYOUTS[id]
				check(layout.tier == tier, "level %d draws from its tier" % level)
	var first_draw := Layout.choose(5, 2, 0)
	var second_draw := Layout.choose(5, 2, 0)
	check(first_draw == second_draw, "the same seed and level draw the same id")
	var game := Scenario.at_wave(6, Run.V1_RULES, 42)
	var top: FloorState = game.s.floors.back()
	check(
		game.s.floors.size() == 2 and top.has_lanes(), "a wave 6 scenario has a second lane floor"
	)


static func older_rules_keep_generated_floors() -> void:
	var game := Run.new(42, Run.ENDURANCE_RULES)
	var floor: FloorState = game.s.floors[0]
	check(not floor.has_lanes() and floor.layout_id.is_empty(), "endurance floors are generated")
	check(floor.buildable.size() > 20, "endurance keeps its open grid")


static func a_wave_is_fought_on_the_lanes() -> void:
	var game := _game_on("t1_diamond")
	var floor: FloorState = game.s.floors[0]
	game.s.inventory["cannon"] = 2
	var placed := 0
	for pad: int in floor.pads:
		if placed < 2 and game.apply({"op": "place", "kind": "cannon", "cell": pad}).is_empty():
			placed += 1
	check(placed == 2, "two cannons stand on pads")
	check(game.apply({"op": "start_wave"}).is_empty(), "the wave starts")
	var seen := 0
	var guard := 0
	while game.s.phase == "COMBAT" and guard < 4000:
		game.apply({"op": "step_ticks", "count": 10})
		guard += 10
		if game.s.combat == null:
			break
		for enemy in game.s.combat.enemies:
			if enemy.kind != "moth":
				seen += 1
				check(
					floor.lanes.has(enemy.cell),
					"%s walks a lane, not cell %d" % [enemy.kind, enemy.cell]
				)
	check(seen > 0, "ground enemies were on the board")
	check(game.s.phase != "COMBAT", "the wave ends")


static func blockers_cost_more() -> void:
	var lanes := Ruleset.resolve(Run.V1_RULES)
	var v1 := Ruleset.standard()
	check(lanes.price("wall") == v1.price("wall") * 3, "a lane wall costs 3 times the V1 wall")
	check(lanes.price("bunker") == v1.price("bunker") * 3, "a lane bunker costs 3 times")
	check(lanes.price("gate") == v1.price("gate") * 3, "a lane gate costs 3 times")
	check(
		lanes.price("pillow_wall") == v1.price("pillow_wall"),
		"the pillow wall never seals and stays cheap"
	)
	check(lanes.price("cannon") == v1.price("cannon"), "weapons cost the same")
	check(lanes.price_catalog()["wall"] == lanes.price("wall"), "the catalogue shows the price")
