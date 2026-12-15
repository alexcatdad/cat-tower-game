extends RefCounted

const Board := preload("res://sim/board.gd")
const CombatData := preload("res://definitions/combat.gd")
const Run := preload("res://sim/run.gd")
const Records := preload("res://game/records.gd")
const FloorState := preload("res://sim/state/floor_state.gd")
const ElementState := preload("res://sim/state/element_state.gd")
const Scenario := preload("res://tests/scenario.gd")


static func _floor(
	width: int, height: int, entries: Array[int], goal: int, buildable: Array[int] = []
) -> FloorState:
	var floor := FloorState.new()
	floor.width = width
	floor.height = height
	floor.entries = entries
	floor.goal = goal
	floor.buildable = buildable
	return floor


static func _element(
	kind: String, cell: int, id: int = 0, level: int = 1, kitten: int = -1
) -> ElementState:
	var element := ElementState.new(id, kind, cell, kitten)
	element.level = level
	return element


static func _has_horizontal_perimeter(path: Array, width: int, height: int) -> bool:
	for cell: int in path:
		if cell < width or cell >= (height - 1) * width:
			return true
	return false


static func _test_player_built_bypass(failures: Array[String]) -> void:
	var game := Run.new(42)
	game.s.floors.append(Board.generate(51, 2))
	game.s.floors.append(Board.generate(52, 3))
	game.s.wave = 11
	Scenario.reseat(game)
	var floor: FloorState = game.s.floors.back()
	var width: int = floor.width
	var height: int = floor.height
	var entry: int = floor.entries[0]
	var basic_route: Array = game.routes["basic:%d" % entry]
	if _has_horizontal_perimeter(basic_route, width, height):
		failures.append("Unobstructed central entry should take the interior")
		return

	var walls: Array[int] = []
	var wall_column := width >> 1
	game.s.inventory.wall = height - 1
	for row in range(1, height - 1):
		var cell := row * width + wall_column
		if not game.apply({"op": "place", "kind": "wall", "cell": cell}).is_empty():
			failures.append("A legal interior wall should retain the perimeter bypass")
			return
		walls.append(cell)
	var before := game.state_hash()
	var command_count := game.journal.size()
	for cell: int in [wall_column, (height - 1) * width + wall_column, entry, floor.goal]:
		if game.apply({"op": "place", "kind": "wall", "cell": cell}) != "invalid_tile":
			failures.append("Perimeter, entrances and Nap Spot must reject wall placement")
	if game.state_hash() != before or game.journal.size() != command_count:
		failures.append("Rejected perimeter placement must leave state and journal unchanged")

	for key: String in game.routes:
		if key.begins_with("climb:"):
			continue
		var path: Array = game.routes[key]
		if not _has_horizontal_perimeter(path, width, height):
			failures.append("All routes must cross the obstruction on the exterior")
			return
		for cell: int in walls:
			if cell in path:
				failures.append("The exterior route cannot pass through an interior wall")
				return

	# Allow every enemy in the undefended fixture to arrive without ending the wave early.
	game.s.comfort = 2_000
	if not game.apply({"op": "start_wave"}).is_empty():
		failures.append("Wave preparation should accept perimeter-bypass paths")
		return
	var schedule := game.s.combat.schedule
	var expected_leaks := schedule.size()
	var expected_comfort := game.s.comfort
	for spawn in schedule:
		var leak: int = CombatData.ENEMIES[spawn.kind].leak
		expected_comfort -= leak
	var crossed := {}
	while game.s.phase == "COMBAT":
		if not game.apply({"op": "step_ticks", "count": 100}).is_empty():
			failures.append("Combat should advance on perimeter-bypass paths")
			return
		if game.s.tick > 10_000:
			failures.append("Exterior routes must complete within a bounded encounter")
			return
		for enemy in game.s.combat.enemies if game.s.combat != null else []:
			var mode: String = CombatData.ENEMIES[enemy.kind].route
			var spawn := schedule[enemy.id]
			if mode == "flying":
				var flight_floor: FloorState = game.s.floors.back()
				if enemy.path != Board.flight(flight_floor, spawn.entry):
					failures.append("Flyers must follow their straight flight line")
					return
				continue
			if enemy.path != game.routes["%s:%d" % [mode, spawn.entry]]:
				failures.append("Spawned enemies must follow their prepared route")
				return
			if _has_horizontal_perimeter([enemy.cell], width, height):
				crossed[mode] = true
	if not crossed.has("basic") or not crossed.has("smart"):
		failures.append("Both intelligence classes must physically traverse the perimeter")
	if (
		game.s.phase != "CONCLAVE"
		or game.s.history[-1].leaks != expected_leaks
		or game.s.comfort != expected_comfort
	):
		failures.append(
			"Undefended exterior routes must reach the Nap Spot and apply real leak penalties"
		)


static func _test_seal_rejection(failures: Array[String]) -> void:
	var game := Run.new(42)
	# A restricted test board exposes the last opening as buildable.
	var floor := _floor(7, 5, [14], 20, [31])
	for cell: int in [3, 10, 17, 24]:
		floor.elements.append(_element("wall", cell, 100 + cell))
	game.s.floors[0] = floor
	game.s.inventory.wall = 1
	Scenario.reseat(game)
	var before := game.state_hash()
	var previous_routes := game.routes.duplicate(true)
	var command := {"op": "place", "kind": "wall", "cell": 31}
	if (
		game.apply(command) != "route_blocked"
		or game.state_hash() != before
		or game.routes != previous_routes
		or not game.journal.is_empty()
	):
		failures.append(
			"Sealing the last opening must be rejected before stock, routes or journal change"
		)


## A run on the seal fixture: a wall column at x = 3 whose only opening is cell 31, which is
## buildable along with cell 16 near the entrance and cell 26 past the wall.
static func _column_fixture(rules: String) -> Run:
	var game := _old_v1(Run.new(42, rules))
	var floor := _floor(7, 5, [14], 20, [16, 26, 31])
	for cell: int in [3, 10, 17, 24]:
		floor.elements.append(_element("wall", cell, 100 + cell))
	game.s.floors[0] = floor
	game.s.inventory.cannon = 1
	game.s.inventory.wrapper = 1
	return Scenario.reseat(game)


## The open-grid V1 rules the cat-tree redesign replaced, as a variant of the current V1 ruleset:
## weapons block their tile, nothing stands within 2 steps of an entrance, floors are generated.
## The path flags stay in the sim for such variants and for tools that probe them.
static func _old_v1(game: Run) -> Run:
	if game.rules == Run.V1_RULES:
		game.ruleset = game.ruleset.with(
			{"weapons_block_path": true, "entrance_guard": 2, "layout_floors": false}
		)
		game.s.use_ruleset(game.ruleset)
	return game


## Where the ruleset has weapons_block_path (V1), a weapon blocks its tile like a wall: it
## reroutes enemies, it may not seal the last route (placed or relocated), and traps stay
## walk-over. Older rulesets keep weapons walk-over.
static func _test_weapons_block_path(failures: Array[String]) -> void:
	var game := _column_fixture(Run.V1_RULES)
	var before := game.state_hash()
	if (
		game.apply({"op": "place", "kind": "cannon", "cell": 31}) != "route_blocked"
		or game.state_hash() != before
		or not game.journal.is_empty()
	):
		failures.append("V1: a cannon sealing the last opening must be refused unchanged")
	var trap_route: Array = game.routes["basic:14"]
	if (
		not game.apply({"op": "place", "kind": "wrapper", "cell": 31}).is_empty()
		or game.routes["basic:14"] != trap_route
	):
		failures.append("V1: a trap on the last opening must be accepted and stay walk-over")

	var legacy := _column_fixture(Run.RULES)
	if not legacy.apply({"op": "place", "kind": "cannon", "cell": 31}).is_empty():
		failures.append("Standard rules: a cannon on the last opening stays walk-over")

	var open_game := _old_v1(Run.new(42, Run.V1_RULES))
	var open_floor := _floor(7, 5, [14], 20, [17])
	open_game.s.floors[0] = open_floor
	open_game.s.inventory.cannon = 1
	open_game = Scenario.reseat(open_game)
	var straight: Array = open_game.routes["basic:14"]
	if 17 not in straight:
		failures.append("V1 fixture: the straight route must cross cell 17 before the cannon")
	var placed := open_game.apply({"op": "place", "kind": "cannon", "cell": 17})
	var around: Array = open_game.routes["basic:14"]
	if not placed.is_empty() or 17 in around or around.is_empty():
		failures.append("V1: a cannon on the route must reroute enemies around its tile")

	var mover := _column_fixture(Run.V1_RULES)
	if not mover.apply({"op": "place", "kind": "cannon", "cell": 26}).is_empty():
		failures.append("V1: a cannon past the wall must be legal while 31 is open")
		return
	mover.s.consumables.relocate = 1
	mover = Scenario.reseat(mover)
	var cannon_id := -1
	for element in mover.s.floors[0].elements:
		if element.kind == "cannon":
			cannon_id = element.id
	var moved_before := mover.state_hash()
	if (
		mover.apply({"op": "relocate", "id": cannon_id, "cell": 31}) != "route_blocked"
		or mover.state_hash() != moved_before
	):
		failures.append("V1: relocating a cannon onto the last opening must be refused unchanged")


## Where the ruleset has an entrance_guard (V1), nothing is placed or moved within that many
## steps of an entrance. Older rulesets allow it.
static func _test_entrance_guard(failures: Array[String]) -> void:
	var guarded := _guard_fixture(Run.V1_RULES)
	var guard := guarded.ruleset.entrance_guard
	if guard < 1:
		failures.append("V1 must guard at least the entrance's first step")
		return
	var outside := 14 + guard + 1
	_expect_refused(
		failures,
		guarded,
		{"op": "place", "kind": "cannon", "cell": 15},
		"entrance_guarded",
		"V1: a cannon on the entrance's first step"
	)
	_expect_refused(
		failures,
		guarded,
		{"op": "place", "kind": "wrapper", "cell": 15},
		"entrance_guarded",
		"V1: a trap on the entrance's first step"
	)
	_expect_refused(
		failures,
		guarded,
		{"op": "place", "kind": "cannon", "cell": outside - 1},
		"entrance_guarded",
		"V1: a cannon on the guard's last step"
	)
	if not guarded.apply({"op": "place", "kind": "cannon", "cell": outside}).is_empty():
		failures.append("V1: a cannon just past the guard must be legal")
		return
	guarded.s.consumables.relocate = 1
	guarded = Scenario.reseat(guarded)
	var cannon_id := -1
	for element in guarded.s.floors[0].elements:
		if element.kind == "cannon":
			cannon_id = element.id
	_expect_refused(
		failures,
		guarded,
		{"op": "relocate", "id": cannon_id, "cell": 15},
		"entrance_guarded",
		"V1: moving a cannon onto the entrance's first step"
	)
	var legacy := _guard_fixture(Run.RULES)
	if not legacy.apply({"op": "place", "kind": "cannon", "cell": 15}).is_empty():
		failures.append("Standard rules: a cannon beside the entrance stays legal")


## An open 7x5 floor with its entrance at cell 14: cells 15 to 18 run away from it in a row.
static func _guard_fixture(rules: String) -> Run:
	var game := _old_v1(Run.new(42, rules))
	game.s.floors[0] = _floor(7, 5, [14], 20, [15, 16, 17, 18])
	game.s.inventory.cannon = 1
	game.s.inventory.wrapper = 1
	return Scenario.reseat(game)


static func _test_one_flank_bypass(failures: Array[String]) -> void:
	var game := Run.new(42)
	game.s.floors.append(Board.generate(51, 2))
	game.s.floors.append(Board.generate(4, 3))
	game.s.wave = 11
	Scenario.reseat(game)
	var floor: FloorState = game.s.floors.back()
	var flank := floor.entries[1]
	var blocked := flank + 1
	var exterior := flank + floor.width
	var before := game.routes.duplicate(true)
	game.s.inventory.wall = 1
	if not game.apply({"op": "place", "kind": "wall", "cell": blocked}).is_empty():
		failures.append("Wall at one flank must be legal when the exterior bypass is open")
		return
	for mode: String in ["basic", "smart"]:
		for entry: int in floor.entries:
			var key := "%s:%d" % [mode, entry]
			var route: Array = game.routes[key]
			if entry == flank:
				if (
					before[key][1] != blocked
					or route.size() < 2
					or route[1] != exterior
					or route.back() != floor.goal
				):
					failures.append(
						"Blocked flank must use the exterior column and still reach the Nap Spot"
					)
					return
			elif route != before[key]:
				failures.append(
					"Blocking one flank must leave the other two entrances' routes unchanged"
				)
				return

	game.s.comfort = 2_000
	if not game.apply({"op": "start_wave"}).is_empty():
		failures.append("The grouped encounter must accept the open flank bypass")
		return
	for spawn in game.s.combat.schedule:
		if spawn.entry != flank:
			continue
		var stride: int = CombatData.ENEMIES[spawn.kind].stride
		var first_step := spawn.at + stride - 1
		if game.apply({"op": "step_ticks", "count": first_step}).is_empty():
			for enemy in game.s.combat.enemies:
				if enemy.id == spawn.id and enemy.cell == exterior:
					return
		failures.append(
			"A flank attacker must physically take its first step onto the exterior bypass"
		)
		return
	failures.append("The prepared wave must include the obstructed flank")


static func _test_sealed_flank_rejection(failures: Array[String]) -> void:
	var game := Run.new(42)
	var floor := Board.generate(4, 3)
	var flank := floor.entries[1]
	var opening := flank + 1
	# Preconfigure a constrained flank with no path along the exterior column.
	for cell: int in [flank - floor.width, flank + floor.width]:
		floor.elements.append(_element("wall", cell, 100 + cell))
	game.s.floors[0] = floor
	game.s.inventory.wall = 1
	Scenario.reseat(game)
	var before := game.state_hash()
	var previous_routes := game.routes.duplicate(true)
	var proposal := FloorState.from_dict(floor.to_dict())
	proposal.elements.append(_element("wall", opening, 200))
	var proposed_routes := Board.routes(proposal)
	for mode: String in ["basic", "smart"]:
		for entry: int in floor.entries:
			var key := "%s:%d" % [mode, entry]
			var previous_route: Array = previous_routes[key]
			var proposed_route: Array = proposed_routes[key]
			var was_open: bool = not previous_route.is_empty()
			var remains_open: bool = not proposed_route.is_empty()
			if not was_open or remains_open != (entry != flank):
				(
					failures
					. append(
						"The constrained test must seal just the flank and leave both other entries viable"
					)
				)
				return
	var command := {"op": "place", "kind": "wall", "cell": opening}
	if (
		game.apply(command) != "route_blocked"
		or game.state_hash() != before
		or game.routes != previous_routes
		or not game.journal.is_empty()
	):
		failures.append("Sealing a single flank must preserve stock, routes and the journal")


## A run on a 7 x 5 board whose build mask has a hole at cell 8 (and the Nap Spot's own cell),
## holding the given number of platforms.
static func _platform_fixture(platforms: int, rules: String = Run.RULES) -> Run:
	var game := Run.new(42, rules)
	var mask: Array[int] = [9, 10, 11, 12, 15, 16, 17, 18, 19, 22, 23, 24, 25, 26]
	game.s.floors[0] = _floor(7, 5, [14], 20, mask)
	if game.s.consumables.has("platform"):
		game.s.consumables["platform"] = platforms
	return Scenario.reseat(game)


static func _platform_use(cell: int) -> Dictionary:
	return {"op": "use", "kind": "platform", "cell": cell}


## A refused command leaves the state, the journal and the cached routes as they were.
static func _expect_refused(
	failures: Array[String], game: Run, command: Dictionary, code: String, label: String
) -> void:
	var before := game.state_hash()
	var journal := game.journal.size()
	var routes_before := game.routes.duplicate(true)
	var error := game.apply(command)
	if (
		error != code
		or game.state_hash() != before
		or game.journal.size() != journal
		or game.routes != routes_before
	):
		failures.append(
			(
				"Platform: %s must be refused with %s and change nothing (got %s)"
				% [label, code, error]
			)
		)


static func _test_platforms(failures: Array[String]) -> void:
	var game := _platform_fixture(2)
	_expect_refused(failures, game, _platform_use(9), "already_buildable", "a buildable cell")
	_expect_refused(
		failures, game, _platform_use(35), "platform_off_board", "a cell past the board"
	)
	_expect_refused(failures, game, _platform_use(-1), "platform_off_board", "a station slot")
	_expect_refused(failures, game, _platform_use(7), "platform_perimeter", "the left bypass")
	_expect_refused(failures, game, _platform_use(13), "platform_perimeter", "the right bypass")
	_expect_refused(failures, game, _platform_use(14), "platform_reserved_cell", "an entrance")
	_expect_refused(failures, game, _platform_use(1), "platform_reserved_cell", "a window")
	_expect_refused(failures, game, _platform_use(20), "platform_reserved_cell", "the Nap Spot")
	var other_floor := _platform_use(8)
	other_floor["floor"] = 3
	_expect_refused(failures, game, other_floor, "invalid_floor", "a floor that does not exist")
	_expect_refused(
		failures, game, {"op": "use", "kind": "platform"}, "invalid_argument", "no cell"
	)
	var empty := _platform_fixture(0)
	_expect_refused(failures, empty, _platform_use(8), "no_consumable", "no platform held")
	var fighting := _platform_fixture(1)
	fighting.s.phase = "COMBAT"
	_expect_refused(failures, fighting, _platform_use(8), "wrong_phase", "combat")
	var legacy := _platform_fixture(1, Run.LEGACY_RULES)
	if legacy.s.consumables.has("platform") or legacy.actions().any(_is_platform_use):
		failures.append("Platform: the legacy rules must not stock or offer a platform")
	_expect_refused(failures, legacy, _platform_use(8), "unknown_consumable", "the legacy rules")

	# The hole is offered, then converted.
	var floor: FloorState = game.s.floors[0]
	var gaps: Array[int] = [8]
	if Board.interior_gaps(floor) != gaps:
		failures.append("Platform: the hole in the build mask must be the only interior gap")
	if not game.actions().any(_is_platform_use):
		failures.append("Platform: a held platform must be offered on the hole")
	var error := game.apply(_platform_use(8))
	floor = game.s.floors[0]
	var built: Array[int] = [8, 9, 10, 11, 12, 15, 16, 17, 18, 19, 22, 23, 24, 25, 26]
	if error != "" or floor.buildable != built or game.s.consumables["platform"] != 1:
		failures.append("Platform: using one must make the hole buildable and spend it: %s" % error)
	var basic_route: Array = game.routes.get("basic:14", [])
	if game.routes != Board.routes(floor) or basic_route.is_empty():
		failures.append("Platform: every route must stay valid and cached after a conversion")
	_expect_refused(failures, game, _platform_use(8), "already_buildable", "a converted cell")

	# The conversion survives a save and a reload, and a replay of the journal.
	var loaded := Records.decode(JSON.parse_string(JSON.stringify(game.record(), "", false)))
	var restored: Run = loaded.game
	if restored == null:
		failures.append("Platform: a run with a converted cell must reload")
	else:
		var restored_floor: FloorState = restored.s.floors[0]
		if (
			restored_floor.buildable != floor.buildable
			or restored.state_hash() != game.state_hash()
			or restored.s.consumables["platform"] != 1
		):
			failures.append("Platform: the converted cell must persist through save and load")

	# The fixture stocks the cannon outside the journal, so the placement comes after the reload.
	game.s.inventory["cannon"] = 1
	if not game.apply({"op": "place", "kind": "cannon", "cell": 8}).is_empty():
		failures.append("Platform: a converted cell must take a placement")


static func _is_platform_use(command: Dictionary) -> bool:
	return command.get("op") == "use" and command.get("kind") == "platform"


## A converted cell is the last opening of a wall line: the wall is refused there.
static func _test_platform_seal(failures: Array[String]) -> void:
	var game := Run.new(42)
	var mask: Array[int] = [9, 11, 12, 15, 16, 18, 19, 22, 23, 25, 26]
	var floor := _floor(7, 5, [14], 20, mask)
	for cell: int in [3, 10, 24, 31]:
		floor.elements.append(_element("wall", cell, 100 + cell))
	game.s.floors[0] = floor
	game.s.inventory["wall"] = 1
	game.s.consumables["platform"] = 1
	Scenario.reseat(game)
	var wall := {"op": "place", "kind": "wall", "cell": 17}
	_expect_refused(failures, game, wall, "invalid_tile", "a wall on an unconverted gap")
	if not game.apply(_platform_use(17)).is_empty():
		failures.append("Platform: the last opening of a wall line must accept a platform")
		return
	var path: Array = game.routes["basic:14"]
	if path.is_empty() or not path.has(17):
		failures.append("Platform: the route must still run through the converted cell")
	_expect_refused(failures, game, wall, "route_blocked", "a wall sealing the converted cell")


static func _test_tunnel(failures: Array[String]) -> void:
	var floor := _floor(9, 1, [0] as Array[int], 8)
	var plain: Array = Board.routes(floor)["basic:0"]
	if plain.size() != 9:
		failures.append("A corridor of 9 tiles must have a 9 tile route")
	floor.elements.assign([_element("tunnel", 2, 1), _element("tunnel", 6, 2)])
	var shortcut: Array = Board.routes(floor)["basic:0"]
	if shortcut != [0, 1, 2, 6, 7, 8]:
		failures.append("A tunnel pair must be a shortcut: %s" % [shortcut])
	var smart: Array = Board.routes(floor)["smart:0"]
	if smart != [0, 1, 2, 6, 7, 8]:
		failures.append("Smart routes must use a tunnel pair: %s" % [smart])
	floor.elements.assign([_element("tunnel", 2, 1)])
	var lone: Array = Board.routes(floor)["basic:0"]
	if lone.size() != 9:
		failures.append("A lone tunnel mouth must be an ordinary tile")
	floor.elements.assign(
		[
			_element("tunnel", 6, 9),
			_element("tunnel", 2, 4),
			_element("tunnel", 3, 7),
			_element("tunnel", 5, 8)
		]
	)
	var links := Board.tunnel_links(floor)
	if links.get(2) != 3 or links.get(3) != 2 or links.get(5) != 6 or links.get(6) != 5:
		failures.append("Tunnel mouths must pair in id order: %s" % [links])


static func _test_gate(failures: Array[String]) -> void:
	var floor := _floor(3, 3, [0] as Array[int], 8)
	var gate := _element("gate", 4, 1)
	floor.elements.assign([gate])
	var closed_route: Array = Board.routes(floor)["basic:0"]
	var closed_len := closed_route.size()
	if closed_route.has(4):
		failures.append("A closed gate must make enemies go around it")
	gate.open = true
	var open_route: Array = Board.routes(floor)["basic:0"]
	if open_route.size() > closed_len:
		failures.append("An open gate must not lengthen the route")
	if not ElementState.from_dict(gate.to_dict()).open:
		failures.append("An open gate must survive a save")
	if _element("gate", 1).to_dict().has("open"):
		failures.append("A closed gate saves no open key")


static func _test_pillow(failures: Array[String]) -> void:
	var floor := _floor(3, 3, [0] as Array[int], 8)
	floor.elements.assign([_element("pillow_wall", 4, 1)])
	for mode: String in ["basic", "smart"]:
		var around: Array = Board.routes(floor)["%s:0" % mode]
		if around.is_empty() or around.has(4):
			failures.append("%s routes must plan around a pillow wall: %s" % [mode, around])
	var corridor := _floor(5, 1, [0] as Array[int], 4)
	corridor.elements.assign([_element("pillow_wall", 2, 1)])
	for mode: String in ["basic", "smart"]:
		var through: Array = Board.routes(corridor)["%s:0" % mode]
		if through != [0, 1, 2, 3, 4]:
			failures.append("%s routes must cross a pillow wall when it is the only way" % mode)


static func run() -> Array[String]:
	var failures: Array[String] = []
	_test_pillow(failures)
	_test_gate(failures)
	_test_tunnel(failures)
	for level in range(1, 4):
		for seed in range(12):
			var floor := Board.generate(seed, level)
			if (
				floor.to_dict() != Board.generate(seed, level).to_dict()
				or floor.entries.size() != level
			):
				failures.append(
					"Floor generation or entrance count differs for %d/%d" % [seed, level]
				)
			var paths := Board.routes(floor)
			for entry: int in floor.entries:
				for mode: String in ["basic", "smart"]:
					var path: Array = paths["%s:%d" % [mode, entry]]
					if path.is_empty() or path.front() != entry or path.back() != floor.goal:
						failures.append(
							"Invalid endpoints for %s route on %d/%d" % [mode, seed, level]
						)
						continue
					for i in range(1, path.size()):
						var from_cell: int = path[i - 1]
						var to_cell: int = path[i]
						if Board.distance(from_cell, to_cell, floor.width) != 1:
							failures.append("Non-adjacent route cells on %d/%d" % [seed, level])
							break

	var floor := _floor(7, 5, [14], 20)
	floor.elements = [_element("wrapper", 17)]
	var paths := Board.routes(floor)
	if paths["basic:14"] != [14, 15, 16, 17, 18, 19, 20] or 17 in paths["smart:14"]:
		failures.append("Wrapper should affect intelligent routing only")

	floor.elements = [_element("cannon", 17, 0, 2, 0)]
	paths = Board.routes(floor)
	if 17 not in paths["basic:14"] or 17 in paths["smart:14"]:
		failures.append("Intelligent route should avoid manned cannon coverage")
	floor.elements[0].kitten = -1
	paths = Board.routes(floor)
	if paths["basic:14"] != paths["smart:14"]:
		failures.append("Unmanned weapons should not affect routing")

	floor.elements = [_element("wall", 10), _element("wall", 17), _element("wall", 24)]
	paths = Board.routes(floor)
	var exterior := [14, 7, 0, 1, 2, 3, 4, 5, 6, 13, 20]
	if paths["basic:14"] != exterior or paths["smart:14"] != exterior:
		failures.append("Equal-cost exterior routes must break ties by ascending cell index")
	floor.elements.append(_element("wall", 3))
	floor.elements.append(_element("wall", 31))
	paths = Board.routes(floor)
	var sealed_basic: Array = paths["basic:14"]
	var sealed_smart: Array = paths["smart:14"]
	if not sealed_basic.is_empty() or not sealed_smart.is_empty():
		failures.append("A sealed route should return no path")
	_test_player_built_bypass(failures)
	_test_seal_rejection(failures)
	_test_weapons_block_path(failures)
	_test_entrance_guard(failures)
	_test_one_flank_bypass(failures)
	_test_sealed_flank_rejection(failures)
	_test_platforms(failures)
	_test_platform_seal(failures)
	return failures
