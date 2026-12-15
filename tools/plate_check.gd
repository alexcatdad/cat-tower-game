extends SceneTree
## Checks the painted floor plates of art/plates/ against the layout library and the grid fit that
## game/view/floor_plate.gd pins them with. Plates are art, so a layout that has none yet is a
## report line and not a failure (the floor shows the fallback deck); `-- --strict` fails on it.
## Run with `just plate-check`.

const FloorPlate = preload("res://game/view/floor_plate.gd")
const LayoutData = preload("res://definitions/layouts.gd")
const Board = preload("res://sim/board.gd")
const CombatData = preload("res://definitions/combat.gd")
const ResPath = preload("res://game/view/res_path.gd")

## A plate is a landscape painting; the grid must fit well inside it so the room can frame it.
const MIN_SIDE := 1024
const MAX_SIDE := 4096


func _initialize() -> void:
	var strict := OS.get_cmdline_user_args().has("--strict")
	var reach_strict := OS.get_cmdline_user_args().has("--strict-reach")
	var problems := PackedStringArray()
	var missing := PackedStringArray()
	var dir := ResPath.of(FloorPlate.DIR)
	var files := PackedStringArray()
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() == "webp":
			files.append(file.get_basename())
	files.sort()
	for id in files:
		if not FloorPlate.GRIDS.has(id):
			problems.append("%s.webp has no row in FloorPlate.GRIDS" % id)
		elif id != FloorPlate.FALLBACK and not LayoutData.LAYOUTS.has(id):
			problems.append("%s.webp names no layout" % id)
	for id: String in FloorPlate.GRIDS:
		if not files.has(id):
			problems.append("FloorPlate.GRIDS lists %s but %s.webp is missing" % [id, id])
			continue
		problems.append_array(_check_plate(id, dir + id + ".webp"))
	if not files.has(FloorPlate.FALLBACK):
		problems.append("the fallback plate %s.webp is missing" % FloorPlate.FALLBACK)
	for id: String in LayoutData.LAYOUTS:
		if not files.has(id):
			missing.append(id)
	var unreachable := _reach_violators("cannon")
	for problem in problems:
		printerr("plate-check: " + problem)
	if not unreachable.is_empty():
		print(
			(
				"plate-check: reach: %d of %d layouts have no pad within %d tiles of the Nap Spot: %s"
				% [
					unreachable.size(),
					LayoutData.LAYOUTS.size(),
					Board.weapon_range("cannon", 1),
					", ".join(unreachable)
				]
			)
		)
		if reach_strict:
			printerr("plate-check: --strict-reach needs a pad in cannon reach on every layout")
	if not missing.is_empty():
		print(
			(
				"plate-check: %d of %d layouts show the fallback deck: %s"
				% [missing.size(), LayoutData.LAYOUTS.size(), ", ".join(missing)]
			)
		)
		if strict:
			printerr("plate-check: --strict needs a plate for every layout")
	print("plate-check: %d plates checked, %d problems" % [files.size(), problems.size()])
	quit(
		(
			1
			if (
				not problems.is_empty()
				or (strict and not missing.is_empty())
				or (reach_strict and not unreachable.is_empty())
			)
			else 0
		)
	)


func _check_plate(id: String, path: String) -> PackedStringArray:
	var found := PackedStringArray()
	var image := Image.load_from_file(path)
	if image == null or image.is_empty():
		found.append("%s.webp does not load" % id)
		return found
	var size := Vector2(image.get_size())
	if minf(size.x, size.y) < MIN_SIDE or maxf(size.x, size.y) > MAX_SIDE:
		found.append(
			"%s is %dx%d; sides must be %d to %d" % [id, size.x, size.y, MIN_SIDE, MAX_SIDE]
		)
	if size.x <= size.y:
		found.append("%s is not landscape" % id)
	var grid: Array = FloorPlate.GRIDS[id]
	if grid.size() != 3:
		found.append("%s needs three grid corners" % id)
		return found
	for corner: Vector2 in grid:
		if corner.x < 0 or corner.y < 0 or corner.x > size.x or corner.y > size.y:
			found.append("%s has a grid corner %s outside the image" % [id, corner])
	var top: Vector2 = grid[0]
	var x_edge: Vector2 = grid[1] - top
	var y_edge: Vector2 = grid[2] - top
	if absf(x_edge.cross(y_edge)) < 1.0:
		found.append("%s has collinear grid corners" % id)
		return found
	# The 12x10 grid is drawn as an isometric diamond: row 0 runs down-right, column 0 down-left,
	# and neither edge may cover most of the plate.
	if x_edge.x <= 0 or x_edge.y <= 0 or y_edge.x >= 0 or y_edge.y <= 0:
		found.append("%s has its grid corners in the wrong order (top, right, left)" % id)
	var drawn := Transform2D(x_edge, y_edge, top)
	var bounds := Rect2(drawn * Vector2.ZERO, Vector2.ZERO)
	for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
		bounds = bounds.expand(drawn * corner)
	if bounds.size.x < size.x * 0.5 or bounds.size.y < size.y * 0.3:
		found.append("%s's grid covers too little of the plate" % id)
	return found


## Layout ids (sorted) whose nearest pad is farther from the Nap Spot than the weapon kind's range.
## Distance is the board's, tiles in rows plus columns.
func _reach_violators(kind: String) -> PackedStringArray:
	var reach := Board.weapon_range(kind, 1)
	var found := PackedStringArray()
	for id: String in LayoutData.LAYOUTS:
		var entry: Dictionary = LayoutData.LAYOUTS[id]
		var rows: Array = entry["rows"]
		var first: String = rows[0]
		var width := first.length()
		var goal := -1
		var pads: Array[int] = []
		for y in rows.size():
			for x in width:
				var row: String = rows[y]
				var character := row[x]
				if character == "N":
					goal = y * width + x
				elif character == "P":
					pads.append(y * width + x)
		var near := false
		for pad in pads:
			if Board.distance(pad, goal, width) <= reach:
				near = true
		if not near:
			found.append(id)
	found.sort()
	return found
