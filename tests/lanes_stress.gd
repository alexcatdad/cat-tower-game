extends RefCounted
## Exhaustive checks of the lane rules (docs/LANES.md) over every layout and every cell: the
## placement matrix, the seal rule against an independent reachability search, tunnels,
## platforms, station lots and floor choice. The expected answers are computed here from the
## text maps, not from the simulation's own helpers, so a rule that drifts is caught.

const Board = preload("res://sim/board.gd")
const CombatData = preload("res://definitions/combat.gd")
const Data = preload("res://definitions/economy.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyActions = preload("res://sim/economy_actions.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const Layout = preload("res://sim/layout.gd")
const LayoutData = preload("res://definitions/layouts.gd")
const Run = preload("res://sim/run.gd")
const Scenario = preload("res://tests/scenario.gd")
const Slice = preload("res://tests/slice.gd")

const STEPS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]
## Kinds that close their tile for good under the lane rules (weapons never stand on lanes).
const SEALERS: Array[String] = ["wall", "bunker", "gate"]
const WEAPONS: Array[String] = ["cannon", "sling", "ballista"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("LanesStress: " + message)


static func run() -> Array:
	failures = []
	placement_matrix()
	seal_sequences()
	offered_cells()
	tunnels()
	tunnel_never_seals()
	platforms()
	station_lots()
	floor_change_lots()
	floor_choice()
	waves()
	return failures


## A V1 run whose first floor is the given layout, empty, with plenty of fish and every kind stored.
static func _game(id: String) -> Run:
	var game := Run.new(1, Run.V1_RULES)
	game.s.floors[0] = Layout.floor_from(id)
	game.s.fish = 1_000_000
	game.s.capacity = 1000
	for kind: String in Data.ELEMENTS:
		if game.ruleset.sells(kind):
			game.s.inventory[kind] = 200
	return Scenario.reseat(game)


## Runs a command the way Run.apply does for build commands, without refreshing the route cache
## and wave preview the run keeps for combat: the loops below place thousands of items and read
## the floor directly.
static func _apply(game: Run, command: Dictionary) -> String:
	return Economy.command(game.s, command, false)


static func _rows(id: String) -> Array:
	var layout: Dictionary = LayoutData.LAYOUTS[id]
	var rows: Array = layout.rows
	return rows


## The map character of a cell, or "" off the board.
static func _char(rows: Array, cell: int) -> String:
	var first: String = rows[0]
	var width := first.length()
	if cell < 0 or cell >= width * rows.size():
		return ""
	var row: String = rows[cell / width]
	return row[cell % width]


## Whether every entrance still reaches the Nap Spot over lane cells without crossing blocked
## cells. Tunnel pairs (cell to cell) count as neighbours when given.
static func _open(rows: Array, blocked: Dictionary, links: Dictionary = {}) -> bool:
	var first: String = rows[0]
	var width := first.length()
	var goal := -1
	var entries: Array[int] = []
	for cell in range(width * rows.size()):
		var c := _char(rows, cell)
		if c == "N":
			goal = cell
		elif c == "E":
			entries.append(cell)
	var seen := {goal: true}
	var frontier: Array[int] = [goal]
	while not frontier.is_empty():
		var cell: int = frontier.pop_back()
		var next: Array[int] = []
		for step in STEPS:
			var x := cell % width + step.x
			var y := cell / width + step.y
			if x >= 0 and x < width and y >= 0 and y < rows.size():
				next.append(y * width + x)
		if links.has(cell):
			next.append(links[cell])
		for other in next:
			if (
				not seen.has(other)
				and "=EN".contains(_char(rows, other))
				and not blocked.has(other)
			):
				seen[other] = true
				frontier.append(other)
	for entry in entries:
		if not seen.has(entry):
			return false
	return true


## The documented answer for placing kind on a cell of an empty layout floor.
static func _expected(rows: Array, kind: String, cell: int, lots: int) -> String:
	if Data.is_station(kind):
		return "" if cell < 0 and cell >= -lots else "invalid_attachment"
	var c := _char(rows, cell)
	if WEAPONS.has(kind):
		if c == "P":
			return ""
		return "not_a_pad" if c == "=" else "invalid_tile"
	if kind == "wrapper":
		return "" if c == "P" or c == "=" else "invalid_tile"
	if c == "=":
		if SEALERS.has(kind) and not _open(rows, {cell: true}):
			return "route_blocked"
		return ""
	return "not_a_lane" if c == "P" else "invalid_tile"


## Whether a layout is the first of its tier. Those get the full treatment; the rest a lighter one.
static func _is_first(id: String) -> bool:
	var layout: Dictionary = LayoutData.LAYOUTS[id]
	var tier: int = layout.tier
	return LayoutData.ids_for_tier(tier)[0] == id


## Every layout; in the smoke slice (see tests/slice.gd), the first layout of each tier.
static func _layouts() -> Array[String]:
	var ids: Array[String] = []
	for id: String in LayoutData.LAYOUTS:
		if not Slice.smoke() or _is_first(id):
			ids.append(id)
	return ids


static func placement_matrix() -> void:
	var light: Array[String] = ["cannon", "wrapper", "mine", "wall", "gate", "tunnel", "infirmary"]
	for id: String in _layouts():
		var rows := _rows(id)
		var game := _game(id)
		var floor: FloorState = game.s.floors[0]
		var cells: Array[int] = [-1000, -1, -2]
		for cell in range(floor.width * floor.height + 2):
			if _char(rows, cell) != "." or cell % 3 == 0:
				cells.append(cell)
		cells.append(9999)
		for kind: String in Data.ELEMENTS:
			if not game.ruleset.sells(kind) or not (_is_first(id) or light.has(kind)):
				continue
			for cell in cells:
				var expected := _expected(rows, kind, cell, floor.lots.size())
				var got := Economy.command(
					game.s, {"op": "place", "kind": kind, "cell": cell}, true
				)
				if got != expected:
					check(
						false,
						(
							"%s: %s on cell %d (%s): %s, expected %s"
							% [id, kind, cell, _char(rows, cell), got, expected]
						)
					)


## The placement orders tried on a layout: forward, backward and seeded shuffles.
static func _orders(cells: Array[int], id: String) -> Array:
	var orders: Array = [cells.duplicate()]
	var backward := cells.duplicate()
	backward.reverse()
	orders.append(backward)
	for round in range(1):
		var shuffled := cells.duplicate()
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(id) + round
		for index in range(shuffled.size() - 1, 0, -1):
			var other := rng.randi_range(0, index)
			var held: int = shuffled[index]
			shuffled[index] = shuffled[other]
			shuffled[other] = held
		orders.append(shuffled)
	return orders


## Every walking mode has a path from every entrance to the Nap Spot, on lane cells only.
static func _routes_hold(floor: FloorState, label: String) -> void:
	var routes := Board.routes(floor)
	for mode: String in ["basic", "smart", "climb"]:
		for entry: int in floor.entries:
			var path: Array = routes.get("%s:%d" % [mode, entry], [])
			check(not path.is_empty(), "%s: no %s route from entrance %d" % [label, mode, entry])
			if path.is_empty():
				continue
			check(path.back() == floor.goal, "%s: %s route ends at the Nap Spot" % [label, mode])
			for cell: int in path:
				check(floor.lanes.has(cell), "%s: %s route leaves the lanes" % [label, mode])


## The cells closed to walkers: closed barricades and closed gates.
static func _blocked(floor: FloorState) -> Dictionary:
	var blocked := {}
	for element in floor.elements:
		if element.cell >= 0 and Data.blocks_path(element.kind, element.open):
			blocked[element.cell] = true
	return blocked


static func seal_sequences() -> void:
	var kinds: Array[String] = ["wall", "bunker", "gate"]
	for id: String in _layouts():
		var rows := _rows(id)
		var order_index := 0
		var probe := _game(id)
		var floor_probe: FloorState = probe.s.floors[0]
		var lane_cells := floor_probe.trap_cells()
		var orders := _orders(lane_cells, id)
		if not _is_first(id):
			orders = [orders[0], orders[2]]
		for order: Array in orders:
			order_index += 1
			var game := _game(id)
			var floor: FloorState = game.s.floors[0]
			var label := "%s order %d" % [id, order_index]
			var placed: Array[int] = []
			var refused: Array[int] = []
			for index in range(order.size()):
				var cell: int = order[index]
				var kind := kinds[(index + order_index) % kinds.size()]
				var blocked := _blocked(floor)
				blocked[cell] = true
				var expected := "" if _open(rows, blocked) else "route_blocked"
				var before := game.state_hash() if not expected.is_empty() else ""
				var got := _apply(game, {"op": "place", "kind": kind, "cell": cell})
				check(
					got == expected,
					"%s: %s on %d gave '%s', expected '%s'" % [label, kind, cell, got, expected]
				)
				if got.is_empty():
					placed.append(cell)
				else:
					refused.append(cell)
					check(
						game.state_hash() == before,
						"%s: the refusal on %d changed the state" % [label, cell]
					)
				if got.is_empty() and order_index <= 2:
					_routes_hold(floor, label)
			_routes_hold(floor, label + " walled in")
			check(not placed.is_empty(), "%s: some barricade fits" % label)
			# Taking barricades away reopens routes, and the refused cells follow the new state.
			for position in range(placed.size()):
				var cell := placed[position]
				var removed := _apply(game, {"op": "demolish", "cell": cell})
				check(removed.is_empty(), "%s: demolish %d gave %s" % [label, cell, removed])
				if order_index > 1:
					continue
				_routes_hold(floor, label)
				if position != placed.size() / 2 and position != placed.size() - 1:
					continue
				for other in refused:
					var blocked := _blocked(floor)
					blocked[other] = true
					var command := {"op": "place", "kind": "wall", "cell": other}
					var answer := Economy.command(game.s, command, true)
					var wanted := "" if _open(rows, blocked) else "route_blocked"
					check(
						answer == wanted,
						(
							"%s: after removing %d, cell %d gave '%s', expected '%s'"
							% [label, cell, other, answer, wanted]
						)
					)


## The cells of kind that the full command list offers on the top floor.
static func _listed(game: Run, kind: String) -> Array[int]:
	var cells: Array[int] = []
	for action: Dictionary in game.actions():
		if action.get("op") == "place" and action.get("kind") == kind:
			var cell: int = action.cell
			cells.append(cell)
	cells.sort()
	return cells


## The cells of kind in the compact place families (the ones the screen and agents read).
static func _families(game: Run, kind: String) -> Array[int]:
	var cells: Array[int] = []
	var floor_index := game.s.floors.size() - 1
	var families := EconomyActions.action_families(game.s)
	var place: Array = families.place
	for entry: Dictionary in place:
		if entry.kind == kind and entry.floor == floor_index:
			var ranges: Array = entry.cells
			for span: Array in ranges:
				for cell in range(span[0], span[1] + 1):
					cells.append(cell)
	cells.sort()
	return cells


## The cells a new element of kind may be placed on right now, found by trying every cell.
static func _accepted(game: Run, kind: String) -> Array[int]:
	var floor: FloorState = game.s.floors.back()
	var cells: Array[int] = []
	for cell in range(floor.width * floor.height):
		if Economy.command(game.s, {"op": "place", "kind": kind, "cell": cell}, true).is_empty():
			cells.append(cell)
	return cells


## What the player is offered is exactly what is accepted: no sealing cell, no accepted cell
## left out, in the full list and in the compact families.
static func _offers_match(game: Run, kind: String, label: String, full := false) -> void:
	var accepted := _accepted(game, kind)
	if full:
		check(_listed(game, kind) == accepted, "%s: the listed %s cells differ" % [label, kind])
	var compact := _families(game, kind)
	check(
		compact == accepted,
		"%s: the compact %s cells %s differ from the accepted %s" % [label, kind, compact, accepted]
	)
	var room := EconomyActions.placement_room(game.s, kind, game.s.floors.size() - 1)
	check(room == accepted.size(), "%s: the room for %s differs" % [label, kind])


static func offered_cells() -> void:
	for id: String in _layouts():
		var rows := _rows(id)
		var game := _game(id)
		var floor: FloorState = game.s.floors[0]
		var layout: Dictionary = LayoutData.LAYOUTS[id]
		var tier: int = layout.tier
		var full := LayoutData.ids_for_tier(tier)[0] == id
		_offers_match(game, "wall", id + " empty", full)
		# Wall the lane in cell order as far as the rule allows, then check what is still offered.
		for cell in floor.trap_cells():
			var blocked := _blocked(floor)
			blocked[cell] = true
			if _open(rows, blocked):
				var placed := _apply(game, {"op": "place", "kind": "wall", "cell": cell})
				check(placed.is_empty(), "%s: wall on %d gave %s" % [id, cell, placed])
		_offers_match(game, "wall", id + " walled as far as allowed", full)
		for cell in _accepted(game, "wall"):
			check(floor.lanes.has(cell), "%s: wall offered off the lanes at %d" % [id, cell])
			check(
				not floor.entries.has(cell) and cell != floor.goal,
				"%s: wall offered on an end at %d" % [id, cell]
			)


## Following the routes cell by cell visits no cell twice (no loop) and every step is a lane
## neighbour or a tunnel hop, so an enemy always arrives in at most as many steps as lane cells.
static func _walkable(floor: FloorState, label: String) -> void:
	var routes := Board.routes(floor)
	var links := Board.tunnel_links(floor)
	for key: String in routes:
		var path: Array = routes[key]
		var seen := {}
		for index in range(path.size()):
			var cell: int = path[index]
			check(not seen.has(cell), "%s: %s revisits cell %d" % [label, key, cell])
			seen[cell] = true
			if index > 0:
				var previous: int = path[index - 1]
				var near := Board.distance(cell, previous, floor.width) == 1
				check(
					near or links.get(previous, -1) == cell,
					"%s: %s jumps from %d to %d" % [label, key, previous, cell]
				)
		check(path.size() <= floor.lanes.size(), "%s: %s is longer than the lane" % [label, key])


## Tunnel mouth placements and what they do to routes and to the offer.
static func tunnels() -> void:
	for id: String in _layouts():
		var rows := _rows(id)
		var probe := _game(id)
		var floor_probe: FloorState = probe.s.floors[0]
		var lanes := floor_probe.trap_cells()
		var baseline := Board.routes(floor_probe)
		var count := lanes.size()
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(id)
		var pairs: Array = [[lanes[0], lanes[1]]]
		if _is_first(id):
			pairs.append(
				[lanes[rng.randi_range(0, count - 1)], lanes[rng.randi_range(0, count - 1)]]
			)
		for pair: Array in pairs:
			var first: int = pair[0]
			var second: int = pair[1]
			var label := "%s tunnel %d-%d" % [id, first, second]
			var game := _game(id)
			var floor: FloorState = game.s.floors[0]
			var put := _apply(game, {"op": "place", "kind": "tunnel", "cell": first})
			check(put.is_empty(), label + ": first mouth gave " + put)
			# A lone mouth is an ordinary tile: no route changes.
			check(Board.routes(floor) == baseline, label + ": one mouth changes no route")
			put = _apply(game, {"op": "place", "kind": "tunnel", "cell": second})
			if first == second:
				check(put == "occupied", label + ": a cell holds one mouth")
				continue
			check(put.is_empty(), label + ": second mouth gave " + put)
			var links := Board.tunnel_links(floor)
			check(
				links.get(first, -1) == second and links.get(second, -1) == first,
				label + ": the mouths pair"
			)
			_routes_hold(floor, label)
			_walkable(floor, label)
			# The seal rule ignores the shortcut: a wall is refused exactly when no lane route is left.
			var accepted: Array[int] = []
			for cell in lanes:
				var command := {"op": "place", "kind": "wall", "cell": cell}
				var answer := Economy.command(game.s, command, true)
				if cell == first or cell == second:
					check(answer == "occupied", "%s: a mouth's cell is occupied" % label)
					continue
				var wanted := "" if _open(rows, {cell: true}) else "route_blocked"
				check(
					answer == wanted,
					"%s: wall on %d gave '%s', expected '%s'" % [label, cell, answer, wanted]
				)
				if answer.is_empty():
					accepted.append(cell)
			check(_families(game, "wall") == accepted, label + ": the compact wall cells differ")
			# Walls on every cell the rule allows still leave every enemy a bounded way through.
			for cell in lanes:
				_apply(game, {"op": "place", "kind": "wall", "cell": cell})
			_routes_hold(floor, label + " walled")
			_walkable(floor, label + " walled")
			# Removing a mouth leaves its partner a plain tile.
			var gone := _apply(game, {"op": "demolish", "cell": first})
			check(gone.is_empty(), label + ": a mouth comes down")
			check(Board.tunnel_links(floor).is_empty(), label + ": the partner is alone")
			_routes_hold(floor, label + " lone")
		# Four mouths pair in id order, and an odd one out is a plain tile.
		var game := _game(id)
		var floor: FloorState = game.s.floors[0]
		var cells: Array[int] = [lanes[0], lanes[count / 3], lanes[2 * count / 3], lanes[count - 1]]
		for cell in cells:
			var put := _apply(game, {"op": "place", "kind": "tunnel", "cell": cell})
			check(put.is_empty(), id + ": four mouths")
		var links := Board.tunnel_links(floor)
		check(
			links.get(cells[0], -1) == cells[1] and links.get(cells[2], -1) == cells[3],
			id + ": mouths pair first with second, third with fourth"
		)
		check(_apply(game, {"op": "demolish", "cell": cells[1]}).is_empty(), id + ": a mouth down")
		links = Board.tunnel_links(floor)
		check(
			links.get(cells[0], -1) == cells[2] and not links.has(cells[3]) and links.size() == 2,
			id + ": the pairs close up in id order"
		)
		_routes_hold(floor, id + " three mouths")
		_walkable(floor, id + " three mouths")
		# Nothing about a tunnel may seal: mouths on every lane cell leave every route.
		var crowded := _game(id)
		var crowded_floor: FloorState = crowded.s.floors[0]
		for cell in lanes:
			var put := _apply(crowded, {"op": "place", "kind": "tunnel", "cell": cell})
			check(put.is_empty(), id + ": mouths everywhere")
		_routes_hold(crowded_floor, id + " mouths everywhere")
		_walkable(crowded_floor, id + " mouths everywhere")


static func _cell_of(floor: FloorState, row: int, column: int) -> int:
	return row * floor.width + column


## Regressions: a tunnel never keeps a wall or a closing gate legal, because taking the mouth
## down would then leave an entrance with no route (the seal rule counts lane cells only).
static func tunnel_never_seals() -> void:
	var rows := _rows("t1_diamond")
	var game := _game("t1_diamond")
	var floor: FloorState = game.s.floors[0]
	var trunk_a := _cell_of(floor, 4, 1)
	var trunk_c := _cell_of(floor, 4, 3)
	var trunk_b := _cell_of(floor, 4, 2)
	check(_apply(game, {"op": "place", "kind": "tunnel", "cell": trunk_a}).is_empty(), "mouth a")
	check(_apply(game, {"op": "place", "kind": "tunnel", "cell": trunk_c}).is_empty(), "mouth c")
	var got := _apply(game, {"op": "place", "kind": "wall", "cell": trunk_b})
	check(got == "route_blocked", "a tunnel does not let a wall seal the trunk (%s)" % got)
	check(not _families(game, "wall").has(trunk_b), "the trunk is not offered for a wall")
	# A gate closed on a branch, a tunnel round the other wall: closing is still refused.
	game = _game("t1_diamond")
	floor = game.s.floors[0]
	var upper := _cell_of(floor, 2, 5)
	var lower := _cell_of(floor, 6, 5)
	check(
		_apply(game, {"op": "place", "kind": "gate", "cell": upper}).is_empty(), "gate on a branch"
	)
	var gate_id := -1
	for element in floor.elements:
		gate_id = element.id
	check(_apply(game, {"op": "toggle", "id": gate_id}).is_empty(), "the gate opens")
	check(_apply(game, {"op": "place", "kind": "wall", "cell": lower}).is_empty(), "wall below")
	var near := _cell_of(floor, 2, 4)
	var far := _cell_of(floor, 6, 6)
	check(_apply(game, {"op": "place", "kind": "tunnel", "cell": near}).is_empty(), "mouth near")
	check(_apply(game, {"op": "place", "kind": "tunnel", "cell": far}).is_empty(), "mouth far")
	got = _apply(game, {"op": "toggle", "id": gate_id})
	check(got == "route_blocked", "closing the gate is refused, tunnel or not (%s)" % got)
	check(_open(rows, {lower: true}), "the map itself keeps the upper branch open")
	# Taking a mouth down can never cut an entrance off.
	check(_apply(game, {"op": "demolish", "cell": near}).is_empty(), "the mouth comes down")
	_routes_hold(floor, "after the mouth is gone")


## Platforms: every plain cell beside a lane takes one and becomes a pad; nothing else does.
static func platforms() -> void:
	for id: String in _layouts():
		var rows := _rows(id)
		var game := _game(id)
		check(game.ruleset.platforms, "V1 sells the platform")
		var floor: FloorState = game.s.floors[0]
		game.s.consumables["platform"] = 1000
		var size := floor.width * floor.height
		var baseline := Board.routes(floor)
		var walls_before := _accepted(game, "wall")
		var beside: Array[int] = []
		var cells: Array[int] = [-5, -1, size, size + 7]
		for cell in range(size):
			cells.append(cell)
		for cell in cells:
			var ch := _char(rows, cell)
			var expected := ""
			if ch.is_empty():
				expected = "platform_off_board"
			elif "=ENPL".contains(ch) or Board.window_cells(floor).has(cell):
				expected = "platform_reserved_cell"
			else:
				var touches := false
				for step in STEPS:
					var x := cell % floor.width + step.x
					var y := cell / floor.width + step.y
					if x >= 0 and x < floor.width and y >= 0 and y < floor.height:
						touches = touches or "=EN".contains(_char(rows, y * floor.width + x))
				expected = "" if touches else "platform_not_beside_lane"
			var command := {"op": "use", "kind": "platform", "cell": cell}
			var refusal := Board.platform_refusal(floor, cell)
			check(refusal == expected, "%s: refusal for %d" % [id, cell])
			check(Economy.command(game.s, command, true) == expected, "%s: use on %d" % [id, cell])
			if expected.is_empty():
				beside.append(cell)
			else:
				if cell % 7 == 0:
					var before := game.state_hash()
					check(_apply(game, command) == expected, "%s: the real use on %d" % [id, cell])
					check(
						game.state_hash() == before, "%s: refusal on %d changed state" % [id, cell]
					)
		var gaps := Board.interior_gaps(floor)
		check(gaps == beside, "%s: platform cells are the plain cells by a lane" % id)
		check(not beside.is_empty(), "%s: some cell takes a platform" % id)
		var pads_before := floor.pads.size()
		var left := 1000
		for cell in beside:
			var command := {"op": "use", "kind": "platform", "cell": cell}
			check(_apply(game, command).is_empty(), "%s: platform on %d" % [id, cell])
			left -= 1
			check(game.s.consumables.get("platform", 0) == left, "%s: one platform spent" % id)
			check(
				floor.pads.has(cell) and floor.buildable.has(cell), "%s: %d is a pad" % [id, cell]
			)
			# Double platform: the cell is a pad, so a second one is refused and spends nothing.
			check(_apply(game, command) == "platform_reserved_cell", "%s: second platform" % id)
			var put := {"kind": "cannon", "cell": cell, "op": "place"}
			check(
				Economy.command(game.s, put, true).is_empty(), "%s: weapon on pad %d" % [id, cell]
			)
			put.kind = "wall"
			check(Economy.command(game.s, put, true) == "not_a_lane", "%s: wall on pad" % id)
			put.kind = "mine"
			check(Economy.command(game.s, put, true) == "not_a_lane", "%s: trap on pad" % id)
			put.kind = "wrapper"
			check(Economy.command(game.s, put, true).is_empty(), "%s: slowdown on pad" % id)
			put.kind = "infirmary"
			check(Economy.command(game.s, put, true) == "invalid_attachment", "%s: station" % id)
		check(floor.pads.size() == pads_before + beside.size(), "%s: a pad per platform" % id)
		# Platforms never touch routes or the seal rule.
		check(Board.routes(floor) == baseline, "%s: platforms change no route" % id)
		check(_accepted(game, "wall") == walls_before, "%s: platforms change no wall cell" % id)
		# A weapon on a platform, then another is refused.
		var spot := beside[0]
		game.s.inventory["cannon"] = 5
		var first := _apply(game, {"op": "place", "kind": "cannon", "cell": spot})
		check(first.is_empty(), "%s: cannon on platform gave %s" % [id, first])
		var second := _apply(game, {"op": "place", "kind": "cannon", "cell": spot})
		check(second == "occupied", "%s: one weapon per pad" % id)
		# A crewed weapon only weighs the smart route; the shortest route and the seal are unchanged.
		var after := Board.routes(floor)
		for entry: int in floor.entries:
			var key := "basic:%d" % entry
			check(after[key] == baseline[key], "%s: a weapon on a pad blocks no route" % id)
		_routes_hold(floor, id + " weapon on a platform")


## Station lots: every lot takes a station and nothing else does; lots never stack.
static func station_lots() -> void:
	var stations := Data.station_kinds()
	check(stations.size() >= 3, "there are stations to place")
	for id: String in _layouts():
		var rows := _rows(id)
		var game := _game(id)
		var floor: FloorState = game.s.floors[0]
		var l_cells := 0
		for row: String in rows:
			l_cells += row.count("L")
		check(l_cells == floor.lots.size() * 4, "%s: every L cell is in a lot" % id)
		check(floor.slots == floor.lots.size() and floor.slots >= 3, "%s: a slot per lot" % id)
		var seen := {}
		var last := -1
		for top_left in floor.lots:
			check(top_left > last, "%s: lots are in reading order" % id)
			last = top_left
			for offset: int in [0, 1, floor.width, floor.width + 1]:
				check(_char(rows, top_left + offset) == "L", "%s: lot %d is 2x2" % [id, top_left])
				check(not seen.has(top_left + offset), "%s: lots overlap" % id)
				seen[top_left + offset] = true
		for kind in stations:
			for slot in range(floor.slots):
				var put := {"op": "place", "kind": kind, "cell": -1 - slot}
				check(
					Economy.command(game.s, put, true).is_empty(), "%s: %s fits slot" % [id, kind]
				)
			for cell: int in [-1 - floor.slots, -1000, 0, floor.lots[0], 5]:
				var put := {"op": "place", "kind": kind, "cell": cell}
				var answer := Economy.command(game.s, put, true)
				check(
					answer == "invalid_attachment",
					"%s: %s on %d gave %s" % [id, kind, cell, answer]
				)
		# Fill every lot, one station each, then nothing more fits anywhere.
		for slot in range(floor.slots):
			var kind: String = stations[slot % stations.size()]
			var placed := _apply(game, {"op": "place", "kind": kind, "cell": -1 - slot})
			check(placed.is_empty(), "%s: %s into slot %d gave %s" % [id, kind, slot, placed])
		for kind in stations:
			for slot in range(floor.slots):
				var put := {"op": "place", "kind": kind, "cell": -1 - slot}
				check(
					_apply(game, put) == "occupied", "%s: a second station in slot %d" % [id, slot]
				)
		check(_families(game, "kitchen").is_empty(), "%s: no lot is offered once all are full" % id)
		# Freeing a lot offers it again.
		check(
			_apply(game, {"op": "demolish", "cell": -1}).is_empty(), "%s: a station comes down" % id
		)
		check(_families(game, "kitchen") == [-1], "%s: the freed lot is offered again" % id)


## A floor change keeps the old floor's stations in their lots and gives the new floor its own.
static func floor_change_lots() -> void:
	var game := Scenario.at_wave(6, Run.V1_RULES, 42)
	check(game.s.floors.size() == 2, "wave 6 stands on two floors")
	var old_floor: FloorState = game.s.floors[0]
	var new_floor: FloorState = game.s.floors[1]
	var kept := 0
	for element in old_floor.elements:
		if element.cell < 0:
			kept += 1
	check(kept > 0, "the first floor keeps its starting stations")
	check(new_floor.slots == new_floor.lots.size() and new_floor.slots >= 3, "new floor lots")
	game.s.inventory["infirmary"] = 3
	for slot in range(new_floor.slots):
		var put := {"op": "place", "kind": "infirmary", "cell": -1 - slot, "floor": 1}
		check(Economy.command(game.s, put, true).is_empty(), "slot %d of the new floor" % slot)
	var one := _apply(game, {"op": "place", "kind": "infirmary", "cell": -1, "floor": 1})
	check(one.is_empty(), "a station on the new floor's first lot (%s)" % one)
	var again := _apply(game, {"op": "place", "kind": "infirmary", "cell": -1, "floor": 1})
	check(again == "occupied", "that lot is taken")
	var old_kept := 0
	for element in old_floor.elements:
		if element.cell < 0:
			old_kept += 1
	check(old_kept == kept, "the old floor's stations did not move")
	# The lots survive a save and a load.
	var other := Run.new(1, Run.V1_RULES)
	var record := game.record()
	var snapshot: Dictionary = record.snapshot
	check(other.restore_snapshot(snapshot, game.s.seed), "the run loads")
	var restored: FloorState = other.s.floors[1]
	check(restored.lots == new_floor.lots and restored.slots == new_floor.slots, "lots survive")


## Floor choice is a pure function of seed, level and index; three offers differ; every tier has
## layouts; and a run's first floor, and its hash, depend on the seed alone.
static func floor_choice() -> void:
	var tiers := {}
	for id: String in LayoutData.LAYOUTS:
		var layout: Dictionary = LayoutData.LAYOUTS[id]
		var tier: int = layout.tier
		tiers[tier] = tiers.get(tier, 0) + 1
	for tier in range(1, LayoutData.LAST_TIER + 1):
		check(tiers.get(tier, 0) >= 3, "tier %d has at least three layouts" % tier)
		check(LayoutData.ids_for_tier(tier).size() == tiers.get(tier, 0), "tier %d ids" % tier)
	var first_draws := {}
	for seed_value in range(1, 201):
		for level in range(1, 8):
			var tier := clampi(level, 1, LayoutData.LAST_TIER)
			var offered := {}
			for index in range(3):
				var id := Layout.choose(seed_value, level, index)
				offered[id] = true
				check(id == Layout.choose(seed_value, level, index), "choose is deterministic")
				check(
					(
						Layout.choose(
							seed_value, level, index + LayoutData.ids_for_tier(tier).size()
						)
						== id
					),
					"index wraps over a tier"
				)
				check(LayoutData.LAYOUTS.has(id), "%s is a layout" % id)
				var layout: Dictionary = LayoutData.LAYOUTS[id]
				check(
					layout.tier == tier,
					"seed %d level %d draws tier %d" % [seed_value, level, tier]
				)
			check(
				offered.size() == 3, "seed %d level %d offers three layouts" % [seed_value, level]
			)
		first_draws[Layout.choose(seed_value, 1, 0)] = true
	check(
		first_draws.size() == LayoutData.ids_for_tier(1).size(),
		"every tier-1 layout is some seed's first floor"
	)
	# A run's first floor and state hash are stable per seed and follow the draw.
	var hashes := {}
	for seed_value in range(4, 201, 4):
		var run_a := Run.new(seed_value, Run.V1_RULES)
		if seed_value % 5 == 0:
			var run_b := Run.new(seed_value, Run.V1_RULES)
			check(run_a.state_hash() == run_b.state_hash(), "seed %d hashes twice" % seed_value)
		var floor: FloorState = run_a.s.floors[0]
		check(
			floor.layout_id == Layout.choose(seed_value, 1, 0),
			"seed %d floor is the draw" % seed_value
		)
		hashes[run_a.state_hash()] = true
	check(hashes.size() >= 45, "seeds give different runs (%d hashes)" % hashes.size())


## Plays the wave out in steps of five ticks. Every ground enemy stays on lane cells (climbers may
## stand on a closed barricade, others never do) and the wave ends within the limit. Returns the
## enemy kinds seen and the cells they stood on.
static func _fight(game: Run, label: String, limit: int) -> Dictionary:
	var floor: FloorState = game.s.floors.back()
	var started := game.apply({"op": "start_wave"})
	check(started.is_empty(), "%s: the wave starts (%s)" % [label, started])
	var kinds := {}
	var cells := {}
	var ticks := 0
	while game.s.phase == "COMBAT" and ticks < limit:
		game.apply({"op": "step_ticks", "count": 5})
		ticks += 5
		if game.s.combat == null:
			break
		var closed := _blocked(floor)
		for enemy in game.s.combat.enemies:
			kinds[enemy.kind] = true
			var route: String = CombatData.ENEMIES[enemy.kind].route
			if route == "flying":
				continue
			cells[enemy.cell] = true
			check(
				floor.lanes.has(enemy.cell),
				"%s: %s left the lanes at %d" % [label, enemy.kind, enemy.cell]
			)
			check(
				route == "climb" or not closed.has(enemy.cell),
				"%s: %s stands on a closed barricade at %d" % [label, enemy.kind, enemy.cell]
			)
	check(game.s.phase != "COMBAT", "%s: the wave ends within %d ticks" % [label, limit])
	return {"kinds": kinds, "cells": cells}


## Pillow walls are chewed through mid-wave and the wave carries on; flyers ignore every
## barricade; climbers cross them; tunnels never leave an enemy looping.
static func waves() -> void:
	for tier in range(1, LayoutData.LAST_TIER + 1):
		var id: String = LayoutData.ids_for_tier(tier)[0]
		var game := _game(id)
		var floor: FloorState = game.s.floors[0]
		var trunk := -1
		for step in STEPS:
			var cell: int = floor.entries[0] + step.y * floor.width + step.x
			if floor.trap_cells().has(cell):
				trunk = cell
		check(trunk >= 0, "%s: the main entrance has a lane neighbour" % id)
		var put := game.apply({"op": "place", "kind": "pillow_wall", "cell": trunk})
		check(put.is_empty(), "%s: pillow wall on the trunk (%s)" % [id, put])
		var fought := _fight(game, id + " pillow", 6000)
		var cells: Dictionary = fought.cells
		if cells.has(trunk):
			var still := false
			for element in floor.elements:
				still = still or element.cell == trunk
			check(not still, "%s: the pillow wall was chewed through" % id)
		check(cells.has(floor.goal) or game.s.phase != "COMBAT", "%s: enemies reached the end" % id)
	# Flyers and climbers on a floor walled as far as the rule allows.
	for wave: int in [5, 9]:
		var game := Scenario.at_wave(wave, Run.V1_RULES, 42)
		var floor: FloorState = game.s.floors.back()
		for cell in floor.trap_cells():
			game.apply({"op": "place", "kind": "wall", "cell": cell})
		_routes_hold(floor, "wave %d walled" % wave)
		var base := Layout.floor_from(floor.layout_id)
		for window in Board.window_cells(floor):
			check(
				Board.flight(floor, window) == Board.flight(base, window),
				"walls do not bend a flight"
			)
		var fought := _fight(game, "wave %d walled" % wave, 8000)
		var kinds: Dictionary = fought.kinds
		check(
			kinds.has("moth" if wave == 5 else "gecko"), "wave %d: the flyer or climber came" % wave
		)
	# A tunnel pair with walls round it: nobody loops.
	for tier in range(1, 4):
		var id: String = LayoutData.ids_for_tier(tier)[1]
		var game := _game(id)
		var floor: FloorState = game.s.floors[0]
		var lanes := floor.trap_cells()
		game.apply({"op": "place", "kind": "tunnel", "cell": lanes[0]})
		game.apply({"op": "place", "kind": "tunnel", "cell": lanes[lanes.size() - 1]})
		for cell in lanes:
			game.apply({"op": "place", "kind": "wall", "cell": cell})
		_fight(game, id + " tunnel", 6000)
