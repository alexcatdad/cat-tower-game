extends RefCounted
## Isometric projection shared by every view: a board cell is a 128x64 diamond.

const TILE_W := 128.0
const TILE_H := 64.0


## The still a trap that spans its lane is drawn with: SE where the lane runs along x through the
## cell (the trap faces down the lane and spans across it), NE where it runs along y. A cell whose
## lane neighbours lie on both axes (a corner or a junction) takes the axis with more of them,
## SE on a tie. `lanes` is a FloorState's lane cells.
static func lane_facing(lanes: Array[int], cell: int, width: int) -> String:
	var along_x := 0
	var along_y := 0
	var x := cell % width
	for step: int in [-1, 1]:
		if x + step >= 0 and x + step < width and lanes.has(cell + step):
			along_x += 1
		if lanes.has(cell + step * width):
			along_y += 1
	return "NE" if along_y > along_x else "SE"


## The screen position of a cell's centre, relative to the board origin (cell 0).
static func cell_to_screen(cell: int, width: int) -> Vector2:
	var x := cell % width
	@warning_ignore("integer_division")
	var y := cell / width
	return Vector2((x - y) * TILE_W * 0.5, (x + y) * TILE_H * 0.5)


## The four corners of a cell's diamond around its centre, top first, clockwise.
static func diamond(center: Vector2, inset: float = 0.0) -> PackedVector2Array:
	var half_w := TILE_W * 0.5 - inset
	var half_h := TILE_H * 0.5 - inset * 0.5
	return PackedVector2Array(
		[
			center + Vector2(0, -half_h),
			center + Vector2(half_w, 0),
			center + Vector2(0, half_h),
			center + Vector2(-half_w, 0),
		]
	)


## The bounding rectangle of a whole floor, with a margin for tall props.
static func floor_bounds(width: int, height: int) -> Rect2:
	var left := cell_to_screen((height - 1) * width, width).x - TILE_W * 0.5
	var right := cell_to_screen(width - 1, width).x + TILE_W * 0.5
	var bottom := cell_to_screen(width * height - 1, width).y + TILE_H * 2.4
	var top := -TILE_H * 0.5 - 96.0
	return Rect2(left, top, right - left, bottom - top)


## Where an exterior station slot (cell -1, -2, ...) sits: a row under the board's front corner.
static func slot_position(cell: int, width: int, height: int) -> Vector2:
	var front := cell_to_screen(width * height - 1, width)
	return Vector2(front.x + (-1 - cell) * TILE_W - TILE_W * 1.5, front.y + TILE_H * 1.4)


## The cell under a point of board space, or -1 beyond the floor.
static func screen_to_cell(point: Vector2, width: int, height: int) -> int:
	var fx := (point.x / (TILE_W * 0.5) + point.y / (TILE_H * 0.5)) * 0.5
	var fy := (point.y / (TILE_H * 0.5) - point.x / (TILE_W * 0.5)) * 0.5
	var x := roundi(fx)
	var y := roundi(fy)
	if x < 0 or y < 0 or x >= width or y >= height:
		return -1
	return y * width + x
