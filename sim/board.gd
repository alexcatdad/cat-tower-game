extends RefCounted

const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const TowerData = preload("res://definitions/tower.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Layout = preload("res://sim/layout.gd")
const Random = preload("res://sim/random.gd")

const DIRECTIONS: Array[Vector2i] = [
	Vector2i.RIGHT,
	Vector2i.DOWN,
	Vector2i.LEFT,
	Vector2i.UP,
]
const UNREACHED := 1_000_000


## A floor layout for a seed: a run's own seed for its first floor, or a floor choice's
## derived seed. Its draws come from the layout stream for that seed and level.
static func generate(seed_value: int, level: int) -> FloorState:
	var rng := Random.sequence(seed_value, Random.LAYOUT, [level])
	var shape: Dictionary = TowerData.FLOOR
	var width_jitter: int = shape.width_jitter
	var height_jitter: int = shape.height_jitter
	var width: int = shape.width + level + rng.between(0, width_jitter)
	var height: int = shape.height + level + rng.between(0, height_jitter)
	var middle := height >> 1
	var goal := middle * width + width - 2
	var entries: Array[int] = [middle * width]
	if level >= shape.flank_levels[0]:
		entries.append(rng.between(1, middle - 1) * width)
	if level >= shape.flank_levels[1]:
		entries.append(rng.between(middle + 1, height - 2) * width)

	var buildable: Array[int] = []
	for y in range(1, height - 1):
		var left := rng.between(1, 2)
		var right := width - 2 - rng.between(0, 1)
		for x in range(left, right + 1):
			var cell := y * width + x
			if cell != goal:
				buildable.append(cell)
	var floor := FloorState.new()
	floor.width = width
	floor.height = height
	floor.buildable = buildable
	floor.entries = entries
	floor.goal = goal
	floor.slots = level + shape.slots
	return floor


## The floor a run gets at a level: a layout of the library under the lane rules (index picks among
## the layouts of the draw, so the offered floors of one wave differ), a generated board otherwise.
## seed_value is the run seed for a first floor or the wave's floor-choice seed for an offer.
static func floor_for(layouts: bool, seed_value: int, level: int, index: int = 0) -> FloorState:
	if layouts:
		var chosen := Layout.floor_from(Layout.choose(seed_value, level, index))
		if chosen != null:
			return chosen
	return generate(seed_value, level)


## What a cell may hold on a layout floor, by kind: "" when it fits, "not_a_pad" for a weapon off a
## pad, "not_a_lane" for a trap, blocker or holder off a lane, and "invalid_tile" for any other
## cell. Slowdowns fit pads and lanes. A floor without lanes accepts every buildable cell.
static func cell_refusal(floor: FloorState, kind: String, cell: int) -> String:
	if not floor.has_lanes():
		return "" if floor.buildable.has(cell) else "invalid_tile"
	if not floor.buildable.has(cell):
		return "invalid_tile"
	var on_pad := floor.pads.has(cell)
	var placed_class := cell_class(kind)
	if placed_class == PAD_CLASS and not on_pad:
		return "not_a_pad"
	if placed_class == LANE_CLASS and on_pad:
		return "not_a_lane"
	return ""


## What a cell that cannot be built on is, for the invalid_tile reply: a CELL_KINDS entry.
const CELL_KINDS: Array[String] = [
	"station_slot", "off_board", "entrance", "nap_spot", "lot", "plain"
]


static func cell_kind(floor: FloorState, cell: int) -> String:
	var kind := CELL_KINDS[5]
	if cell < 0:
		kind = CELL_KINDS[0]
	elif cell >= floor.width * floor.height:
		kind = CELL_KINDS[1]
	elif floor.entries.has(cell):
		kind = CELL_KINDS[2]
	elif cell == floor.goal:
		kind = CELL_KINDS[3]
	else:
		for corner: int in floor.lots:
			for step: int in [0, 1, floor.width, floor.width + 1]:
				if corner + step == cell:
					kind = CELL_KINDS[4]
	return kind


## Which cells a kind of element goes on under the lane rules: PAD_CLASS (weapons), SLOW_CLASS
## (slowdowns, on pads and lanes) or LANE_CLASS (traps, barricades, holders and tunnel mouths).
const PAD_CLASS := 0
const SLOW_CLASS := 1
const LANE_CLASS := 2


static func cell_class(kind: String) -> int:
	if EconomyData.has_tag(kind, "weapon"):
		return PAD_CLASS
	if EconomyData.element(kind).has("tile_speed"):
		return SLOW_CLASS
	return LANE_CLASS


## Every cell a new element of this kind could stand on by the floor's cell classes alone, in cell
## order (occupancy and the seal rule are checked by placement).
static func cells_for(floor: FloorState, kind: String) -> Array[int]:
	if not floor.has_lanes():
		return floor.buildable
	var cells: Array[int] = []
	for cell: int in floor.buildable:
		if cell_refusal(floor, kind, cell).is_empty():
			cells.append(cell)
	return cells


## Whether cell lies within radius steps (Manhattan) of an entrance, where nothing may stand
## (the ruleset's entrance_guard). A radius of 0 guards no buildable cell.
static func guarded(floor: FloorState, cell: int, radius: int) -> bool:
	for entry: int in floor.entries:
		if distance(cell, entry, floor.width) <= radius:
			return true
	return false


static func distance(cell: int, other: int, width: int) -> int:
	@warning_ignore("integer_division")
	return absi(cell % width - other % width) + absi(cell / width - other / width)


static func weapon_range(kind: String, _level: int) -> int:
	return CombatData.WEAPONS[kind].range_tiles if CombatData.WEAPONS.has(kind) else 0


static func covers_bed(floor: FloorState, cell: int, kind: String, level: int = 1) -> bool:
	var radius := weapon_range(kind, level)
	return cell >= 0 and radius > 0 and distance(cell, floor.goal, floor.width) <= radius


## A window cell on the top or bottom edge, left of the Nap Spot's column, picked by a
## non-negative draw (the sim passes one from the window stream, see sim/random.gd).
static func window(floor: FloorState, random: int) -> int:
	var width := floor.width
	var column := 1 + (random >> 1) % maxi(1, floor.goal % width - 1)
	var row := 0 if random % 2 == 0 else floor.height - 1
	return row * width + column


## Every cell Board.window can pick on a floor, in cell order: the window cells flyers enter by.
static func window_cells(floor: FloorState) -> Array[int]:
	var width := floor.width
	var cells: Array[int] = []
	for row: int in [0, floor.height - 1]:
		for column in range(1, 1 + maxi(1, floor.goal % width - 1)):
			cells.append(row * width + column)
	return cells


## Why a platform cannot be laid on this cell of a floor, or "" when it can: the cell must be an
## unbuildable interior cell. Off the board, the perimeter bypass (the outer ring, which holds the
## entrances and the windows) and the Nap Spot are never buildable.
static func platform_refusal(floor: FloorState, cell: int) -> String:
	var width := floor.width
	var height := floor.height
	if floor.has_lanes():
		return _lane_platform_refusal(floor, cell, window_cells(floor) + lot_cells(floor))
	if cell < 0 or cell >= width * height:
		return "platform_off_board"
	if cell == floor.goal or floor.entries.has(cell) or window_cells(floor).has(cell):
		return "platform_reserved_cell"
	@warning_ignore("integer_division")
	var row := cell / width
	var column := cell % width
	if row == 0 or row == height - 1 or column == 0 or column == width - 1:
		return "platform_perimeter"
	if floor.buildable.has(cell):
		return "already_buildable"
	return ""


## Why a platform cannot be laid on a layout floor's cell, or "": it goes on plain floor beside a
## lane. Lanes, pads, lots, entrances, windows and the Nap Spot are taken.
static func _lane_platform_refusal(floor: FloorState, cell: int, reserved: Array[int]) -> String:
	var size := floor.width * floor.height
	if cell < 0 or cell >= size:
		return "platform_off_board"
	if cell == floor.goal or floor.entries.has(cell) or reserved.has(cell):
		return "platform_reserved_cell"
	if floor.lanes.has(cell) or floor.pads.has(cell):
		return "platform_reserved_cell"
	for direction in DIRECTIONS:
		var x := cell % floor.width + direction.x
		@warning_ignore("integer_division")
		var y := cell / floor.width + direction.y
		if x >= 0 and x < floor.width and y >= 0 and y < floor.height:
			if floor.lanes.has(y * floor.width + x):
				return ""
	return "platform_not_beside_lane"


## Every cell of every lot of a layout floor.
static func lot_cells(floor: FloorState) -> Array[int]:
	var cells: Array[int] = []
	for top_left: int in floor.lots:
		cells.append_array(
			[top_left, top_left + 1, top_left + floor.width, top_left + floor.width + 1]
		)
	return cells


## The interior cells of a floor that are not buildable, in cell order: where a platform can go.
## These are the holes in the build mask; routes already run through them. On a layout floor they
## are the plain floor cells beside a lane.
static func interior_gaps(floor: FloorState) -> Array[int]:
	if floor.has_lanes():
		var beside: Array[int] = []
		var reserved := window_cells(floor) + lot_cells(floor)
		for cell in range(floor.width * floor.height):
			if _lane_platform_refusal(floor, cell, reserved).is_empty():
				beside.append(cell)
		return beside
	var built := {}
	for cell: int in floor.buildable:
		built[cell] = true
	var gaps: Array[int] = []
	for row in range(1, floor.height - 1):
		for column in range(1, floor.width - 1):
			var cell := row * floor.width + column
			if not built.has(cell) and cell != floor.goal and not floor.entries.has(cell):
				gaps.append(cell)
	return gaps


## Makes an unbuildable cell buildable. The buildable list stays in cell order. Routes ignore the
## build mask (enemies walk every cell that is not a wall), so no route changes; callers refresh
## their route caches anyway because a placement on the cell can.
static func add_buildable(floor: FloorState, cell: int) -> void:
	if floor.has_lanes():
		# On a layout floor a platform is a new pad.
		floor.pads.append(cell)
		floor.pads.sort()
		floor.refresh_buildable()
		return
	floor.buildable.append(cell)
	floor.buildable.sort()


## A flyer's straight line from start to the Nap Spot, one orthogonal step per tile and
## ignoring everything on the floor.
static func flight(floor: FloorState, start: int) -> Array[int]:
	var width := floor.width
	@warning_ignore("integer_division")
	var from := Vector2i(start % width, start / width)
	@warning_ignore("integer_division")
	var to := Vector2i(floor.goal % width, floor.goal / width)
	var total := (to - from).abs()
	var step := (to - from).sign()
	var at := from
	var path: Array[int] = [start]
	while at != to:
		var done := (at - from).abs()
		# Step along the axis that is furthest behind its share of the line.
		if (
			done.y == total.y
			or (done.x < total.x and (done.x + 1) * total.y <= (done.y + 1) * total.x)
		):
			at.x += step.x
		else:
			at.y += step.y
		path.append(at.y * width + at.x)
	return path


## Every mode's path from each entrance to the Nap Spot, keyed "mode:entrance". route_percent
## scales what wrappers and lures cost in the weighted (smart) paths and never blocks a tile, so
## a route stays open at any value (the catnip scent passes CATNIP_ROUTE_PERCENT). The caches
## keep the default 100: a smart mob spawning under the buff asks for its own weighting.
## Whether an element of this kind closes its tile to walking enemies: blocks_path, or a weapon
## where the ruleset has weapons_block_path. Placement keeps a route open past every such tile.
static func blocks(kind: String, weapons_block: bool, open := false) -> bool:
	if weapons_block and CombatData.WEAPONS.has(kind):
		return true
	return EconomyData.blocks_path(kind, open)


## weapons_block passes the ruleset's weapons_block_path (see blocks). tunnels false leaves the
## cardboard tunnel pairs out, the lane graph alone, which is what the seal rule judges (see
## entrances_open).
static func routes(
	floor: FloorState, route_percent: int = 100, weapons_block: bool = false, tunnels: bool = true
) -> Dictionary:
	var width: int = floor.width
	var height: int = floor.height
	var size := width * height
	var costs := PackedInt32Array()
	costs.resize(size)
	costs.fill(1)
	# Basic (shortest path) mobs weigh only chewable tiles; smart ones weigh every trap too.
	var basic_costs := PackedInt32Array()
	basic_costs.resize(size)
	basic_costs.fill(1)
	var chewable := false
	var blocked := PackedByteArray()
	blocked.resize(size)
	for element: ElementState in floor.elements:
		var cell := element.cell
		if cell < 0:
			continue
		var traits := EconomyData.element(element.kind)
		if blocks(element.kind, weapons_block, element.open):
			blocked[cell] = 1
		elif traits.get("chewable", false):
			# Planned around like a wall, but crossable when it is the only way.
			costs[cell] += EconomyData.CHEWABLE_ROUTE_COST
			basic_costs[cell] += EconomyData.CHEWABLE_ROUTE_COST
			chewable = true
		elif traits.has("route_cost"):
			var route_cost: Dictionary = traits.route_cost
			var base: int = route_cost.base
			var per_level: int = route_cost.per_level
			var cost := base + per_level * element.level
			if route_percent != 100 and EconomyData.CATNIP_ROUTE_KINDS.has(element.kind):
				@warning_ignore("integer_division")
				cost = cost * route_percent / 100
			costs[cell] += cost
		elif (
			traits.has("route_threat")
			and CombatData.WEAPONS.has(element.kind)
			and element.kitten >= 0
		):
			var radius := weapon_range(element.kind, element.level)
			@warning_ignore("integer_division")
			var row := cell / width
			var column := cell % width
			var route_threat: Dictionary = traits.route_threat
			var threat_base: int = route_threat.base
			var threat_per_level: int = route_threat.per_level
			var penalty := threat_base + threat_per_level * element.level
			for y in range(maxi(0, row - radius), mini(height - 1, row + radius) + 1):
				var span := radius - absi(row - y)
				for x in range(maxi(0, column - span), mini(width - 1, column + span) + 1):
					costs[y * width + x] += penalty

	var links: Dictionary[int, int] = {}
	if tunnels:
		links = tunnel_links(floor)
	# Climbers cross walls slowly instead of going around them.
	var climb_blocked := PackedByteArray()
	climb_blocked.resize(size)
	# On a layout floor ground enemies, climbers included, walk lane cells only.
	if floor.has_lanes():
		for index in range(size):
			blocked[index] = 1
			climb_blocked[index] = 1
		for lane: int in floor.lanes:
			blocked[lane] = 0
			climb_blocked[lane] = 0
		for element: ElementState in floor.elements:
			if element.cell >= 0 and blocks(element.kind, weapons_block, element.open):
				blocked[element.cell] = 1
	var climb_costs := PackedInt32Array()
	climb_costs.resize(size)
	climb_costs.fill(1)
	for element: ElementState in floor.elements:
		var climb_traits := EconomyData.element(element.kind)
		if (
			element.cell >= 0
			and (blocks(element.kind, weapons_block, element.open) or climb_traits.has("holds"))
		):
			@warning_ignore("integer_division")
			climb_costs[element.cell] = maxi(1, CombatData.CLIMB_WALL_PERCENT / 100)
	var result := {}
	for mode: String in ["basic", "smart", "climb"]:
		var next := _next_cells(
			width,
			height,
			floor.goal,
			climb_blocked if mode == "climb" else blocked,
			climb_costs if mode == "climb" else (basic_costs if mode == "basic" else costs),
			mode != "basic" or chewable,
			links
		)
		for entry: int in floor.entries:
			var path: Array[int] = []
			if next[entry] >= 0:
				var cell := entry
				while cell != floor.goal:
					path.append(cell)
					cell = next[cell]
				path.append(cell)
			result["%s:%d" % [mode, entry]] = path
	return result


## Cell to partner cell for every pair of cardboard tunnel mouths on the floor. Mouths pair in
## id order: the first with the second, the third with the fourth. An odd last mouth is unpaired
## and acts as an empty tile. Enemies step from one mouth to its partner as to a neighbour.
static func tunnel_links(floor: FloorState) -> Dictionary[int, int]:
	var links: Dictionary[int, int] = {}
	var mouths: Array[ElementState] = []
	for element: ElementState in floor.elements:
		if element.cell >= 0 and EconomyData.element(element.kind).get("tunnel", false):
			mouths.append(element)
	mouths.sort_custom(func(a: ElementState, b: ElementState) -> bool: return a.id < b.id)
	for index in range(0, mouths.size() - 1, 2):
		links[mouths[index].cell] = mouths[index + 1].cell
		links[mouths[index + 1].cell] = mouths[index].cell
	return links


## Whether every entrance of a floor still has a walking route to the Nap Spot over the lanes
## themselves (the seal rule). Cardboard tunnels never count: a tunnel only shortens a route, so a
## barricade cannot lean on one, and taking a mouth away (demolish, pack up, relocate, or a mouth
## pairing with another after an id leaves) can never close a lane.
static func entrances_open(floor: FloorState, weapons_block: bool = false) -> bool:
	var open := routes(floor, 100, weapons_block, false)
	for entry: int in floor.entries:
		var basic: Array = open.get("basic:%d" % entry, [])
		var smart: Array = open.get("smart:%d" % entry, [])
		if basic.is_empty() or smart.is_empty():
			return false
	return true


## Each entrance of a floor with the length of its shortest enemy path to the Nap Spot in steps
## (-1 when walls shut it off). The first entrance is the main one, the others are flanks.
static func entrance_routes(floor: FloorState, weapons_block: bool = false) -> Array[Dictionary]:
	var routes_by_key := routes(floor, 100, weapons_block)
	var rows: Array[Dictionary] = []
	for index in range(floor.entries.size()):
		var entry: int = floor.entries[index]
		var path: Array = routes_by_key.get("basic:%d" % entry, [])
		rows.append(
			{
				"entry": entry,
				"kind": "main" if index == 0 else "flank",
				"steps": path.size() - 1 if not path.is_empty() else -1
			}
		)
	return rows


static func _next_cells(
	width: int,
	height: int,
	goal: int,
	blocked: PackedByteArray,
	costs: PackedInt32Array,
	weighted: bool,
	links: Dictionary = {},
) -> PackedInt32Array:
	var size := width * height
	var next := PackedInt32Array()
	next.resize(size)
	next.fill(-1)
	if blocked[goal]:
		return next

	# Search backward from the goal so every entrance shares the same route tree.
	var distances := PackedInt32Array()
	distances.resize(size)
	distances.fill(UNREACHED)
	distances[goal] = 0
	next[goal] = goal
	# Encode distance first and cell index second to preserve route ties.
	var queue := PackedInt64Array([goal])
	while not queue.is_empty():
		var key := _pop_route(queue)
		var cell := key % size
		var best := distances[cell]
		if key != best * size + cell:
			continue
		var cost := best + (costs[cell] if weighted else 1)
		@warning_ignore("integer_division")
		var position := Vector2i(cell % width, cell / width)
		for direction in DIRECTIONS:
			var neighbor := position + direction
			if neighbor.x < 0 or neighbor.x >= width or neighbor.y < 0 or neighbor.y >= height:
				continue
			var index := neighbor.y * width + neighbor.x
			if not blocked[index] and cost < distances[index]:
				distances[index] = cost
				next[index] = cell
				_push_route(queue, cost * size + index)
		# A cardboard tunnel mouth connects to its partner as if they were neighbours.
		if links.has(cell):
			var partner: int = links[cell]
			if not blocked[partner] and cost < distances[partner]:
				distances[partner] = cost
				next[partner] = cell
				_push_route(queue, cost * size + partner)
	return next


static func _push_route(queue: PackedInt64Array, key: int) -> void:
	var index := queue.size()
	queue.append(key)
	while index > 0:
		var parent := (index - 1) >> 1
		if queue[parent] <= key:
			break
		queue[index] = queue[parent]
		index = parent
	queue[index] = key


static func _pop_route(queue: PackedInt64Array) -> int:
	var result := queue[0]
	var size := queue.size() - 1
	var last := queue[size]
	queue.resize(size)
	if size == 0:
		return result
	var index := 0
	var child := 1
	while child < size:
		if child + 1 < size and queue[child + 1] < queue[child]:
			child += 1
		if last <= queue[child]:
			break
		queue[index] = queue[child]
		index = child
		child = index * 2 + 1
	queue[index] = last
	return result


## Whether a cell lies on any enemy path of its floor (every walking mode, every entrance), with
## the floor's items as they stand.
static func on_enemy_route(floor: FloorState, cell: int, weapons_block: bool = false) -> bool:
	var paths := routes(floor, 100, weapons_block)
	for key: String in paths:
		var path: Array = paths[key]
		if cell in path:
			return true
	return false


## The arrow directions a rug can face.
const FACINGS: Array[String] = ["up", "down", "left", "right"]


## The tile next to a cell in an arrow's direction, or -1 when that is off the floor.
static func facing_cell(floor: FloorState, cell: int, facing: String) -> int:
	var width := floor.width
	var column := cell % width
	match facing:
		"up":
			return cell - width if cell >= width else -1
		"down":
			return cell + width if cell + width < width * floor.height else -1
		"left":
			return cell - 1 if column > 0 else -1
		"right":
			return cell + 1 if column < width - 1 else -1
	return -1
