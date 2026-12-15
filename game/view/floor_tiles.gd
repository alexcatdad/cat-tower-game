extends Node2D
## The floor's tiles, drawn once and redrawn only when the floor changes,
## behind the board's moving things. Keeps the per-frame draw list to sprites.

const FloorState = preload("res://sim/state/floor_state.gd")
const Iso = preload("res://game/view/iso.gd")
const ResPath = preload("res://game/view/res_path.gd")
const Art = preload("res://game/view/art.gd")
const VillageScene = preload("res://game/view/village_scene.gd")
const FloorPlate = preload("res://game/view/floor_plate.gd")

## Keep the playable diamond bright. Feather and cool the painted surroundings
## into the room at dusk. The two axes follow the plate corners in FloorPlate.
const PLATE_SHADER := """
shader_type canvas_item;
uniform float dusk = 0.0;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec2 edge = min(UV, 1.0 - UV);
	vec2 p = UV * vec2(1792.0, 1152.0) - vec2(800.0, 150.0);
	vec2 axes = abs(vec2((p.x + 2.0 * p.y) / 1536.0, (2.0 * p.y - p.x) / 1280.0) - 0.5);
	float outside = smoothstep(0.47, 0.64, max(axes.x, axes.y));
	float shade = dusk * (0.11 + 0.89 * outside);
	c.rgb = mix(c.rgb, c.rgb * vec3(0.59, 0.61, 0.87) + vec3(0.015, 0.008, 0.070), shade);
	c.a *= 1.0 - 0.94 * (1.0 - smoothstep(0.26, 0.48, UV.y)) * outside;
	c.a *= smoothstep(0.0, 0.14, edge.x) * smoothstep(0.0, 0.14, edge.y);
	COLOR = c;
}
"""
## The fallback deck's palette, for lanes, pads and lots drawn over a plate painted for another map.
const FELT := Color(0.91, 0.64, 0.74)
const FELT_ALT := Color(0.89, 0.61, 0.71)
const LANE := Color(0.97, 0.89, 0.77)
const LOT := Color(0.95, 0.86, 0.74)
## The wash over a lane on a painted plate.
const LANE_WASH := Color(1.0, 0.72, 0.3, 0.3)
const PAD_MAT := Color(0.38, 0.55, 0.28)
const PAD_CUSHION := Color(0.62, 0.76, 0.36)
const ENTRY := Color(0.93, 0.6, 0.3)
const GOAL := Color(0.97, 0.78, 0.33)

var _shown: FloorState = null
var _shown_key: Array = []
var _plate: Sprite2D = null
# Kept so the mesh outlives the draw call that uses it.
var _mesh: ArrayMesh = null
const DECK_THICKNESS := 10.0
const PLATE_MARGIN := 70.0
const PLATE_ROUND := 60.0
const PLATE_THICKNESS := 38.0
const POST_HEIGHT := 120.0
## Tiles let a little of the rug's fuzz through and carry a stitched seam, so they read as patches
## sewn into the rug rather than a board laid on it.
const PATCH_ALPHA := 0.9
const PAD_LIGHT := Color(1, 0.97, 0.92, 0.35)
const PAD_SHADE := Color(0.3, 0.18, 0.4, 0.3)
## The felt grain: a small tiling noise multiplied over the tile colours, so the floor has the
## rug's fuzzy texture instead of flat fills.
const GRAIN_SIZE := 96
const GRAIN_SCALE := 1.0 / 96.0
static var _grain: Texture2D = null
const STITCH := Color(1, 0.96, 0.9, 0.14)

## The painted rug and boards under the tiles (art/export/layers.json, kind "floor"): 2 image
## pixels per logical point, with the centre of cell (0, 0) at board_origin_px.
const FLOOR_LAYER := "floorbg_floor"
const LAYERS := "res://art/export/layers.json"
var _floor_sprite: Sprite2D = null


func _init() -> void:
	show_behind_parent = true
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED


## Shows a layout; does nothing when it is already the one drawn, null hides the tiles.
func show_floor(layout: FloorState, depth := 0) -> void:
	# A platform turns a floor cell into a pad, so the pads count too.
	var key: Array = [layout, layout.pads.size() if layout != null else 0, depth]
	if key == _shown_key:
		return
	_shown_key = key
	_shown = layout
	_ensure_floor_art()
	queue_redraw()


## Loads the painted floor once and pins it under the grid by its origin point.
func _ensure_floor_art() -> void:
	if _floor_sprite != null:
		return
	var path := ResPath.of(LAYERS)
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Array:
		return
	var rows: Array = parsed
	for row: Dictionary in rows:
		var file: String = row.file
		if file != FLOOR_LAYER:
			continue
		var template: String = row.path
		var image := ResPath.load_image(template)
		if image == null:
			return
		if OS.has_feature("s3tc") and OS.has_feature("editor"):
			image.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_GENERIC)
		var origin: Array = row.board_origin_px
		var per_point: float = row.px_per_logical_point
		var origin_x: float = origin[0]
		var origin_y: float = origin[1]
		_floor_sprite = Sprite2D.new()
		_floor_sprite.texture = ImageTexture.create_from_image(image)
		_floor_sprite.centered = false
		_floor_sprite.scale = Vector2.ONE / per_point
		_floor_sprite.position = -Vector2(origin_x, origin_y) / per_point
		_floor_sprite.show_behind_parent = true
		_floor_sprite.visible = VillageScene.texture("room_backdrop") == null
		add_child(_floor_sprite)
		move_child(_floor_sprite, 0)
		return


func _draw() -> void:
	var id := FloorPlate.plate_id(_shown)
	_show_plate(id)
	if _shown == null:
		return
	if id.is_empty():
		_draw_deck()
	elif FloorPlate.painted(_shown):
		if _shown.has_lanes():
			_draw_lane_wash()
		return
	# Every tile goes into one coloured mesh, so the floor is solid felt.
	var width := _shown.width
	var buildable := {}
	for cell in _shown.buildable:
		buildable[cell] = true
	var vertices := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var uvs := PackedVector2Array()
	for cell in range(width * _shown.height):
		var color := cell_color(_shown, cell, buildable)
		color.a = 1.0 if not id.is_empty() else PATCH_ALPHA
		_quad(vertices, colors, indices, Iso.diamond(Iso.cell_to_screen(cell, width), 1.0), color)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	for vertex in vertices:
		uvs.append(vertex * GRAIN_SCALE)
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	draw_mesh(_mesh, _grain_texture())
	for cell in range(width * _shown.height):
		var edge := Iso.diamond(Iso.cell_to_screen(cell, width), 1.5)
		# Padded edge: lit along the top-left sides, shaded along the bottom-right ones.
		draw_polyline(PackedVector2Array([edge[3], edge[0], edge[1]]), PAD_LIGHT, 3.0)
		draw_polyline(PackedVector2Array([edge[1], edge[2], edge[3]]), PAD_SHADE, 3.0)
		var seam := Iso.diamond(Iso.cell_to_screen(cell, width), 6.0)
		for corner in range(4):
			draw_dashed_line(seam[corner], seam[(corner + 1) % 4], STITCH, 1.5, 5.0)
	if _shown.has_lanes():
		_draw_lots_and_pads()


## A cell's felt colour: the lane-rules palette (lanes, pads, lots, entrances, the Nap Spot) on a
## floor with lanes, else the checkered tiles of the open grid.
static func cell_color(floor: FloorState, cell: int, buildable: Dictionary) -> Color:
	if floor.entries.has(cell):
		return ENTRY if floor.has_lanes() else Art.ENTRANCE
	if cell == floor.goal:
		return GOAL if floor.has_lanes() else Art.NAP_SPOT
	if not floor.has_lanes():
		return Art.tile_color(cell, floor.width, buildable.has(cell))
	if floor.lanes.has(cell):
		return LANE
	if floor.pads.has(cell):
		return PAD_MAT
	if FloorPlate.lot_of(floor, cell) >= 0:
		return LOT
	@warning_ignore("integer_division")
	return FELT if (cell % floor.width + cell / floor.width) % 2 == 0 else FELT_ALT


## A soft honey wash over every lane cell of a painted plate, so the path reads apart from the
## equally pale station lots. A wash rather than an outline, since the paint drifts a little from
## the grid and a hard line would show it.
func _draw_lane_wash() -> void:
	var width := _shown.width
	for cell in _shown.lanes:
		draw_colored_polygon(Iso.diamond(Iso.cell_to_screen(cell, width), 1.0), LANE_WASH)


## A round green cushion on every pad and a stitched outline round every 2x2 lot.
func _draw_lots_and_pads() -> void:
	var width := _shown.width
	for top_left in _shown.lots:
		var corners := PackedVector2Array(
			[
				Iso.cell_to_screen(top_left, width) + Vector2(0, -Iso.TILE_H * 0.5),
				Iso.cell_to_screen(top_left + 1, width) + Vector2(Iso.TILE_W * 0.5, 0),
				Iso.cell_to_screen(top_left + width + 1, width) + Vector2(0, Iso.TILE_H * 0.5),
				Iso.cell_to_screen(top_left + width, width) + Vector2(-Iso.TILE_W * 0.5, 0),
			]
		)
		var centre := FloorPlate.lot_centre(top_left, width)
		for corner in range(4):
			var from := corners[corner].lerp(centre, 0.12)
			var to := corners[(corner + 1) % 4].lerp(centre, 0.12)
			draw_dashed_line(from, to, Color(0.62, 0.42, 0.38, 0.7), 2.5, 8.0)
	for cell in _shown.pads:
		var centre := Iso.cell_to_screen(cell, width)
		draw_set_transform(centre, 0.0, Vector2(1.0, 0.5))
		draw_circle(Vector2(0, 6), 40.0, PAD_MAT.darkened(0.25))
		draw_circle(Vector2.ZERO, 40.0, PAD_CUSHION)
		draw_circle(Vector2(-8, -8), 22.0, PAD_CUSHION.lightened(0.18))
		draw_arc(Vector2.ZERO, 30.0, 0.0, TAU, 32, PAD_MAT.darkened(0.1), 2.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Shows the plate pinned to the grid, or hides both for "".
func _show_plate(id: String) -> void:
	if _floor_sprite != null:
		_floor_sprite.visible = id.is_empty() and VillageScene.texture("room_backdrop") == null
	if id.is_empty():
		if _plate != null:
			_plate.visible = false
		return
	if _plate == null:
		_plate = _plate_sprite()
	var depth: int = _shown_key[2]
	(_plate.material as ShaderMaterial).set_shader_parameter("dusk", smoothstep(0, 4, depth))
	var texture := FloorPlate.texture(id)
	var fit := FloorPlate.fit(id, _shown.width, _shown.height)
	_plate.texture = texture
	_plate.transform = fit
	_plate.visible = true


func _plate_sprite() -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.centered = false
	sprite.show_behind_parent = true
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = PLATE_SHADER
	sprite.material = material
	add_child(sprite)
	move_child(sprite, 0)
	return sprite


## A solid felt slab under the tiles with a visible edge and a soft shadow on the ground, so the
## floor reads as one object standing in the room instead of tiles floating on the rug.
func _draw_deck() -> void:
	if VillageScene.texture("room_backdrop") != null:
		_draw_felt_plate()
		return
	var width := _shown.width
	var last := width * _shown.height - 1
	var half := Vector2(Iso.TILE_W * 0.5, Iso.TILE_H * 0.5)
	var top := Iso.cell_to_screen(0, width) + Vector2(0, -half.y)
	var right := Iso.cell_to_screen(width - 1, width) + Vector2(half.x, 0)
	var bottom := Iso.cell_to_screen(last, width) + Vector2(0, half.y)
	var left := Iso.cell_to_screen(last - width + 1, width) + Vector2(-half.x, 0)
	var thickness := Vector2(0, DECK_THICKNESS)
	# Shadow: a few widening, fainter copies of the outline, pushed down and away.
	for step in range(4):
		var grow := 10.0 + step * 14.0
		var shade := PackedVector2Array(
			[
				top + Vector2(0, -grow * 0.3) + thickness,
				right + Vector2(grow, 0) + thickness,
				bottom + Vector2(0, grow * 0.6) + thickness,
				left + Vector2(-grow, 0) + thickness,
			]
		)
		draw_colored_polygon(shade, Color(0.18, 0.1, 0.2, 0.06))
	draw_colored_polygon(
		PackedVector2Array([left, bottom, bottom + thickness, left + thickness]),
		Color(0.5, 0.38, 0.58)
	)
	draw_colored_polygon(
		PackedVector2Array([bottom, right, right + thickness, bottom + thickness]),
		Color(0.4, 0.3, 0.48)
	)


## Pilot look: the battle floor is the same thick lilac felt plate as the village floor, a rounded
## slab a little larger than the tile grid, with a stitched border and a soft plum shadow.
func _draw_felt_plate() -> void:
	var width := _shown.width
	var half := Vector2(Iso.TILE_W * 0.5, Iso.TILE_H * 0.5)
	var last := width * _shown.height - 1
	var corners := PackedVector2Array(
		[
			Iso.cell_to_screen(0, width) + Vector2(0, -half.y),
			Iso.cell_to_screen(width - 1, width) + Vector2(half.x, 0),
			Iso.cell_to_screen(last, width) + Vector2(0, half.y),
			Iso.cell_to_screen(last - width + 1, width) + Vector2(-half.x, 0),
		]
	)
	var outward := [Vector2(0, -0.5), Vector2(1, 0), Vector2(0, 0.5), Vector2(-1, 0)]
	var grown := PackedVector2Array()
	for index in range(4):
		var push: Vector2 = outward[index]
		grown.append(corners[index] + push * PLATE_MARGIN)
	var slab := _rounded(grown, PLATE_ROUND)
	var down := Vector2(0, PLATE_THICKNESS)
	var centre := (corners[0] + corners[2]) * 0.5
	var feet: Array[Vector2] = [
		grown[3].lerp(grown[2], 0.3),
		grown[2].lerp(centre, 0.06),
		grown[2].lerp(grown[1], 0.7),
	]
	for foot in feet:
		_draw_post(foot + Vector2(0, PLATE_THICKNESS * 0.8))
	for step in range(5):
		var shade := PackedVector2Array()
		for point in slab:
			shade.append(point + down + Vector2(8.0 + step * 10.0, 14.0 + step * 8.0) * 0.6)
		draw_colored_polygon(shade, Color(0.18, 0.1, 0.2, 0.07))
	var side := Color(0.6, 0.42, 0.62)
	for layer in range(int(PLATE_THICKNESS)):
		var lowered := PackedVector2Array()
		for point in slab:
			lowered.append(point + Vector2(0, layer))
		draw_colored_polygon(lowered, side.darkened(0.25 * (1.0 - layer / PLATE_THICKNESS)))
	draw_colored_polygon(slab, Color(0.74, 0.58, 0.78))
	var lip := slab.duplicate()
	lip.append(lip[0])
	draw_polyline(lip, Color(0.86, 0.72, 0.88, 0.9), 12.0)
	draw_polyline(lip, Color(1.0, 0.95, 0.9, 0.35), 4.0)
	var inner := _rounded(grown, PLATE_ROUND)
	inner.append(inner[0])
	draw_polyline(inner, Color(1, 0.93, 0.85, 0.5), 2.0)
	var stitched := PackedVector2Array()
	for index in range(4):
		var push: Vector2 = outward[index]
		stitched.append(corners[index] + push * (PLATE_MARGIN * 0.55))
	var stitch_line := _rounded(stitched, PLATE_ROUND * 0.6)
	for point in range(stitch_line.size()):
		draw_dashed_line(
			stitch_line[point],
			stitch_line[(point + 1) % stitch_line.size()],
			STITCH * 3.0,
			2.0,
			6.0
		)


## A round sisal-wrapped scratching post under the plate: a shaded cylinder with rope bands
## curving round it and a felt foot ring.
func _draw_post(top: Vector2) -> void:
	var height := POST_HEIGHT
	var radius := 30.0
	var rope := Color(0.84, 0.68, 0.42)
	var sides := PackedVector2Array()
	for step in range(13):
		var angle := PI * step / 12.0
		sides.append(top + Vector2(-cos(angle) * radius, sin(angle) * radius * 0.5 + height))
	var body := PackedVector2Array([top + Vector2(-radius, 0), top + Vector2(radius, 0)])
	sides.reverse()
	body.append_array(sides)
	draw_colored_polygon(body, rope)
	# Curved rope bands, darker on the side away from the light.
	for band in range(int(height / 10.0)):
		var y := band * 10.0 + 4.0
		var curve := PackedVector2Array()
		for step in range(13):
			var angle := PI * step / 12.0
			curve.append(top + Vector2(-cos(angle) * radius, sin(angle) * radius * 0.5 + y))
		draw_polyline(curve, rope.darkened(0.28), 2.5)
	draw_rect(
		Rect2(top + Vector2(radius * 0.35, 0), Vector2(radius * 0.65, height)),
		Color(0.2, 0.1, 0.25, 0.2)
	)
	draw_rect(
		Rect2(top + Vector2(-radius * 0.8, 0), Vector2(radius * 0.25, height)),
		Color(1, 1, 0.9, 0.16)
	)
	# A soft felt foot ring.
	var foot := PackedVector2Array()
	for step in range(24):
		var angle := TAU * step / 24.0
		foot.append(top + Vector2(cos(angle) * radius * 1.45, height + sin(angle) * radius * 0.72))
	draw_colored_polygon(foot, Color(0.72, 0.56, 0.76))
	var inner := PackedVector2Array()
	for step in range(24):
		var angle := TAU * step / 24.0
		inner.append(
			top + Vector2(cos(angle) * radius * 1.1, height - 4.0 + sin(angle) * radius * 0.55)
		)
	draw_colored_polygon(inner, Color(0.6, 0.45, 0.66))


## A polygon with its corners rounded by quadratic curves of the given radius.
static func _rounded(corners: PackedVector2Array, radius: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var count := corners.size()
	for index in range(count):
		var corner := corners[index]
		var before := corner + (corners[(index + count - 1) % count] - corner).normalized() * radius
		var after := corner + (corners[(index + 1) % count] - corner).normalized() * radius
		for step in range(7):
			var t := step / 6.0
			out.append(before.lerp(corner, t).lerp(corner.lerp(after, t), t))
	return out


## A seamless felt grain: random fibres blurred a little, wrapping at the edges.
static func _grain_texture() -> Texture2D:
	if _grain != null:
		return _grain
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var raw := PackedFloat32Array()
	for index in range(GRAIN_SIZE * GRAIN_SIZE):
		raw.append(rng.randf())
	var image := Image.create(GRAIN_SIZE, GRAIN_SIZE, false, Image.FORMAT_RGB8)
	for y in range(GRAIN_SIZE):
		for x in range(GRAIN_SIZE):
			var sum := 0.0
			for step in range(4):
				var column := posmod(x + step % 2, GRAIN_SIZE)
				var row := posmod(y + step / 2, GRAIN_SIZE)
				sum += raw[row * GRAIN_SIZE + column] * 0.25
			var shade := 0.9 + 0.1 * sum
			image.set_pixel(x, y, Color(shade, shade, shade))
	_grain = ImageTexture.create_from_image(image)
	return _grain


static func _quad(
	vertices: PackedVector2Array,
	colors: PackedColorArray,
	indices: PackedInt32Array,
	corners: PackedVector2Array,
	color: Color
) -> void:
	var first := vertices.size()
	for corner in corners:
		vertices.append(corner)
		colors.append(color)
	indices.append_array(
		PackedInt32Array([first, first + 1, first + 2, first, first + 2, first + 3])
	)
