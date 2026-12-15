extends RefCounted
## The painted floor plates of the lane rules: one image of a carpeted deck per layout, pinned to
## the game grid by an affine fit of three grid corners, so the art never moves a rule. A layout
## without its own plate shows the fallback deck, with its lanes, pads and lots drawn in code over
## the deck's grid (FloorTiles), since the fallback's paint follows another map.

const Iso = preload("res://game/view/iso.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ResPath = preload("res://game/view/res_path.gd")
const VillageScene = preload("res://game/view/village_scene.gd")

const DIR := "res://art/plates/"
const FALLBACK := "deck_3"
## Per plate, in plate pixels: the grid's top corner (cell 0), its right corner (the far end of
## row 0) and its left corner (the far end of column 0). Each layout's plate was painted from a
## guide drawn on the deck_3 grid, so it shares those corners.
const GRIDS: Dictionary[String, Array] = {
	"deck_3": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_diamond": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_serpent": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_trident": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_crossbar": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_pincer": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_funnel": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_trunk": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_crossroads": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_lattice": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_twin_arch": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_hourglass": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_double_arch": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_ring": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_lattice_ii": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_maze": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_gen_a": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_gen_b": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_gen_c": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_gen_d": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_gen_e": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_gen_f": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_gen_g": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_gen_h": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t1_gen_i": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_gen_a": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_gen_b": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_gen_c": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_gen_d": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_gen_e": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_gen_f": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_gen_g": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_gen_h": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t2_gen_i": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_gen_a": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_gen_b": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_gen_c": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_gen_d": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_gen_e": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_gen_f": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_gen_g": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_gen_h": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t3_gen_i": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_gen_a": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_gen_b": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_gen_c": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_gen_d": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_gen_e": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_gen_f": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_gen_g": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_gen_h": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t4_gen_i": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_gen_a": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_gen_b": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_gen_c": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_gen_d": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_gen_e": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_gen_f": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_gen_g": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_gen_h": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
	"t5_gen_i": [Vector2(800, 150), Vector2(1568, 534), Vector2(160, 470)],
}
## The share of a plate the floor view frames: the painted room fades out at the edges.
const FRAMED := 0.86

static var _plates: Dictionary[String, Texture2D] = {}
static var _buildings: Dictionary[String, Texture2D] = {}


## The plate image of an id, with mipmaps for the blurred backdrop, or null when it is missing.
static func texture(id: String) -> Texture2D:
	if _plates.has(id):
		return _plates[id]
	var found: Texture2D = null
	var path := ResPath.of(DIR + id + ".webp")
	if GRIDS.has(id) and FileAccess.file_exists(path):
		var image := ResPath.load_image(path)
		if image != null:
			image.generate_mipmaps()
			found = ImageTexture.create_from_image(image)
	_plates[id] = found
	return found


## The plate a floor shows: its layout's own, else the fallback; "" for a floor without lanes
## or when no plate image is there.
static func plate_id(floor: FloorState) -> String:
	if floor == null or not floor.has_lanes():
		return ""
	if texture(floor.layout_id) != null:
		return floor.layout_id
	return FALLBACK if texture(FALLBACK) != null else ""


## Whether the floor's plate was painted for its layout, so its lanes, pads and lots need no
## drawing over it.
static func painted(floor: FloorState) -> bool:
	return not plate_id(floor).is_empty() and plate_id(floor) == floor.layout_id


## Maps plate pixels to board space: the plate's three grid corners onto the board's.
static func fit(id: String, width: int, height: int) -> Transform2D:
	var grid: Array = GRIDS[id]
	var origin: Vector2 = grid[0]
	var x_end: Vector2 = grid[1]
	var y_end: Vector2 = grid[2]
	var top := Iso.cell_to_screen(0, width) + Vector2(0, -Iso.TILE_H * 0.5)
	var right := Iso.cell_to_screen(width - 1, width) + Vector2(Iso.TILE_W * 0.5, 0)
	var left := Iso.cell_to_screen((height - 1) * width, width) + Vector2(-Iso.TILE_W * 0.5, 0)
	var plate := Transform2D(x_end - origin, y_end - origin, origin)
	var board := Transform2D(right - top, left - top, top)
	return board * plate.affine_inverse()


## The part of the plate the floor view frames, in board space.
static func bounds(floor: FloorState) -> Rect2:
	var id := plate_id(floor)
	if id.is_empty():
		return Rect2()
	var size := texture(id).get_size()
	var whole := fit(id, floor.width, floor.height) * Rect2(Vector2.ZERO, size)
	return whole.grow_individual(
		-whole.size.x * (1.0 - FRAMED) * 0.5,
		-whole.size.y * (1.0 - FRAMED) * 0.5,
		-whole.size.x * (1.0 - FRAMED) * 0.5,
		-whole.size.y * (1.0 - FRAMED) * 0.5
	)


## The framed part of a floor's plate: dest in board space (as bounds) and src in plate pixels.
## Empty rects for a floor without a plate.
static func framed(floor: FloorState) -> Dictionary:
	var id := plate_id(floor)
	if id.is_empty():
		return {"dest": Rect2(), "src": Rect2()}
	var dest := bounds(floor)
	var inverse := fit(id, floor.width, floor.height).affine_inverse()
	return {"dest": dest, "src": inverse * dest}


## The centre of a station lot (by its top-left cell) in board space: where its 2x2 square's
## diagonals meet.
static func lot_centre(top_left: int, width: int) -> Vector2:
	return Iso.cell_to_screen(top_left, width) + Vector2(0, Iso.TILE_H * 0.5)


## The lot index a cell belongs to, or -1.
static func lot_of(floor: FloorState, cell: int) -> int:
	for index in range(floor.lots.size()):
		var top_left: int = floor.lots[index]
		if cell in [top_left, top_left + 1, top_left + floor.width, top_left + floor.width + 1]:
			return index
	return -1


## The pilot building of a station kind, trimmed to its drawn pixels, or null. Shut picks its
## boarded-up twin, painted on the same canvas and trimmed with the open building's rect so the
## two swap in place; null when a kind has no shut art.
static func building(kind: String, shut := false) -> Texture2D:
	var key := kind + ("_shut" if shut else "")
	if _buildings.has(key):
		return _buildings[key]
	var found: Texture2D = null
	var art := VillageScene.texture("bld_" + kind)
	var source := VillageScene.texture("bld_" + key) if shut else art
	if art != null and source != null:
		var used := art.get_image().get_used_rect()
		found = ImageTexture.create_from_image(source.get_image().get_region(used))
	_buildings[key] = found
	return found
