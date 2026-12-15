extends RefCounted
## Reads a floor from a layout of definitions/layouts.gd: lanes, pads, lots, entrances and the Nap
## Spot, all from the text map. The simulation never sees pixels, so a painted plate of a layout
## changes nothing in a replay.

const Layout = preload("res://sim/layout.gd")
const LayoutData = preload("res://definitions/layouts.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const Random = preload("res://sim/random.gd")

const LANE_CHARS := "=EN"


## The floor a layout id draws, with no elements. Unknown ids return null.
static func floor_from(id: String) -> FloorState:
	if not LayoutData.LAYOUTS.has(id):
		return null
	var layout: Dictionary = LayoutData.LAYOUTS[id]
	var rows: Array = layout.rows
	return parse(id, rows)


## The floor a map of rows describes. Lots are the 2x2 squares of L cells, claimed in reading order.
static func parse(id: String, rows: Array) -> FloorState:
	var height := rows.size()
	var row_zero: String = rows[0]
	var width := row_zero.length()
	var floor := FloorState.new()
	floor.width = width
	floor.height = height
	floor.layout_id = id
	var claimed := {}
	for y in range(height):
		var row: String = rows[y]
		for x in range(width):
			var cell := y * width + x
			match row[x]:
				"=":
					floor.lanes.append(cell)
				"E":
					floor.lanes.append(cell)
					floor.entries.append(cell)
				"N":
					floor.lanes.append(cell)
					floor.goal = cell
				"P":
					floor.pads.append(cell)
				"L":
					if not claimed.has(cell) and _is_lot(rows, x, y, claimed):
						floor.lots.append(cell)
						for offset: Vector2i in [
							Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)
						]:
							claimed[(y + offset.y) * width + x + offset.x] = true
	floor.slots = floor.lots.size()
	floor.refresh_buildable()
	return floor


static func _is_lot(rows: Array, x: int, y: int, claimed: Dictionary) -> bool:
	if y + 1 >= rows.size():
		return false
	var row: String = rows[y]
	var below: String = rows[y + 1]
	if x + 1 >= row.length():
		return false
	var width := row.length()
	return (
		row[x + 1] == "L"
		and below[x] == "L"
		and below[x + 1] == "L"
		and not claimed.has(y * width + x + 1)
		and not claimed.has((y + 1) * width + x)
		and not claimed.has((y + 1) * width + x + 1)
	)


## The layout ids a floor of this level may be, drawn by the seed: the tier's layouts ranked by
## rendezvous hashing, so adding a layout only changes a draw when the new one ranks first.
## index is the offered floor's place among the choices (0 for a run's first floor); the choices of
## one wave are different layouts whenever the tier has enough of them.
static func choose(seed_value: int, level: int, index: int = 0) -> String:
	var tier := clampi(level, 1, LayoutData.LAST_TIER)
	var ids := LayoutData.ids_for_tier(tier)
	if ids.is_empty():
		return ""
	var ranked := Random.ranked(Random.derive(seed_value, Random.LAYOUT, [level]), ids)
	return ranked[index % ranked.size()]


## Every problem a layout map has, as short sentences, or an empty list when it is sound: a map
## that is not rectangular, a lane-less or entrance-less map, an entrance that cannot reach the
## Nap Spot, a pad that touches no lane, a stray L cell that is not part of a 2x2 lot, an
## entrance or the Nap Spot on the map's wrong side of nothing. Used by the layouts test.
static func problems(id: String, rows: Array) -> Array[String]:
	var found: Array[String] = []
	var height := rows.size()
	var first := ""
	if not rows.is_empty():
		first = rows[0]
	var width := first.length()
	for row: String in rows:
		if row.length() != width:
			found.append("%s: rows differ in width" % id)
			return found
	for row: String in rows:
		for character in row:
			if not ".=ENPL".contains(character):
				found.append("%s: unknown map character '%s'" % [id, character])
				return found
	var floor := parse(id, rows)
	if floor.entries.is_empty():
		found.append("%s: no entrance" % id)
	if floor.lanes.is_empty() or not floor.lanes.has(floor.goal):
		found.append("%s: no Nap Spot" % id)
		return found
	var goal_count := 0
	for row: String in rows:
		goal_count += row.count("N")
	if goal_count != 1:
		found.append("%s: expected one Nap Spot, found %d" % [id, goal_count])
	var lane_set := {}
	for cell: int in floor.lanes:
		lane_set[cell] = true
	# Every entrance reaches the Nap Spot over lane cells.
	var reached := {floor.goal: true}
	var frontier: Array[int] = [floor.goal]
	while not frontier.is_empty():
		var cell: int = frontier.pop_back()
		for step: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
			var x := cell % width + step.x
			@warning_ignore("integer_division")
			var y := cell / width + step.y
			if x < 0 or x >= width or y < 0 or y >= height:
				continue
			var next := y * width + x
			if lane_set.has(next) and not reached.has(next):
				reached[next] = true
				frontier.append(next)
	for entry: int in floor.entries:
		if not reached.has(entry):
			found.append("%s: entrance %d cannot reach the Nap Spot" % [id, entry])
	if reached.size() != lane_set.size():
		found.append(
			(
				"%s: %d lane cells are cut off from the Nap Spot"
				% [id, lane_set.size() - reached.size()]
			)
		)
	for cell: int in floor.pads:
		var touches := false
		for step: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
			var x := cell % width + step.x
			@warning_ignore("integer_division")
			var y := cell / width + step.y
			if x >= 0 and x < width and y >= 0 and y < height and lane_set.has(y * width + x):
				touches = true
		if not touches:
			found.append("%s: pad %d touches no lane" % [id, cell])
	# Enemies walk in from outside, so every entrance sits on the outer edge.
	for entry: int in floor.entries:
		@warning_ignore("integer_division")
		var row := entry / width
		var column := entry % width
		if row != 0 and row != height - 1 and column != 0 and column != width - 1:
			found.append("%s: entrance %d is not on the outer edge" % [id, entry])
	var lot_cells := 0
	for row: String in rows:
		lot_cells += row.count("L")
	if lot_cells != floor.lots.size() * 4:
		found.append("%s: L cells that do not form 2x2 lots" % id)
	if floor.lots.size() < 3:
		found.append("%s: fewer than 3 lots" % id)
	if floor.pads.size() < 4:
		found.append("%s: fewer than 4 pads" % id)
	return found
