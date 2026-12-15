extends RefCounted
## Art-direction pilot (2026-12-04): the floor view as a tiny village on a felt plate, in the one
## plush golden-hour look. Draws the room, the plate, a building per station lot, a few props and
## kittens strolling between the lots. It only reads state; StationsView owns input and captions.

const ResPath = preload("res://game/view/res_path.gd")
const Sheets = preload("res://game/view/sheets.gd")

const DIR := "res://art/pilot/final/"
## Where each lot's foot sits on the plate image, as a share of its width and height.
const LOTS: Array[Vector2] = [
	Vector2(0.37, 0.36),
	Vector2(0.62, 0.34),
	Vector2(0.17, 0.52),
	Vector2(0.85, 0.54),
	Vector2(0.46, 0.64),
	Vector2(0.73, 0.76),
]
## Width of a building as a share of the plate width.
const BUILDING := 0.26
## Width the HUD side panel takes on the right.
const PANEL := 340.0
const WALKERS := 4
const WALK_SPEED := 0.035


## One thing standing on the plate, sorted by its foot's height.
class Item:
	var y := 0.0
	var tex: Texture2D = null
	var rect := Rect2()
	var sheet: Sheets.Sheet = null
	var at := Vector2.ZERO
	var face := "SE"
	var time := 0.0


static var _cache: Dictionary[String, Texture2D] = {}


static func texture(art_name: String) -> Texture2D:
	if _cache.has(art_name):
		return _cache[art_name]
	var found: Texture2D = null
	var path := ResPath.of(DIR + art_name + ".png")
	if ResPath.has_image(path):
		var image := ResPath.load_image(path)
		if image != null:
			found = ImageTexture.create_from_image(image)
	_cache[art_name] = found
	return found


static func available() -> bool:
	return texture("plate_village") != null


## The plate's rectangle: as large as fits under the header, centred.
static func plate_rect(size: Vector2) -> Rect2:
	var tex := texture("plate_village")
	var ratio := float(tex.get_height()) / tex.get_width()
	var free := size.x - PANEL
	var width := minf(free * 0.96, (size.y * 0.74) / ratio)
	var plate := Vector2(width, width * ratio)
	return Rect2(Vector2(free * 0.5 - plate.x * 0.5, size.y * 0.57 - plate.y * 0.5), plate)


## Where lot `slot` (0-based) stands on screen.
static func lot_point(plate: Rect2, slot: int) -> Vector2:
	var share := LOTS[slot % LOTS.size()]
	return plate.position + plate.size * share


static func building_size(plate: Rect2) -> Vector2:
	return Vector2.ONE * plate.size.x * BUILDING


## Draws the plate, props, buildings (kind per lot) and walking kittens, back to front.
static func draw(
	canvas: CanvasItem, size: Vector2, clock: float, kinds: Dictionary[int, String]
) -> void:
	var plate := plate_rect(size)
	canvas.draw_texture_rect(texture("plate_village"), plate, false)
	var items: Array[Item] = []
	var box := building_size(plate)
	for lot in kinds:
		var art := texture("bld_" + kinds[lot])
		if art == null:
			continue
		var foot := lot_point(plate, lot - 1)
		var item := Item.new()
		item.y = foot.y
		item.tex = art
		item.rect = Rect2(foot - Vector2(box.x * 0.5, box.y * 0.7), box)
		items.append(item)
	var props: Dictionary[String, Vector2] = {
		"prop_lamp": Vector2(0.9, 0.3), "prop_basket": Vector2(0.28, 0.78)
	}
	for prop in props:
		var tex := texture(prop)
		if tex == null:
			continue
		var spot := plate.position + plate.size * props[prop]
		var side := plate.size.x * 0.11
		var item := Item.new()
		item.y = spot.y
		item.tex = tex
		item.rect = Rect2(spot - Vector2(side * 0.5, side * 0.8), Vector2.ONE * side)
		items.append(item)
	var sheet := Sheets.first_of("kitten", PackedStringArray(["walk"]))
	var lots := mini(LOTS.size(), maxi(kinds.size(), 2))
	if sheet != null:
		for walker in range(WALKERS):
			var leg := clock * WALK_SPEED * lots + walker * float(lots) / WALKERS
			var from := lot_point(plate, floori(leg) % lots) + Vector2(0, box.y * 0.1)
			var to := lot_point(plate, (floori(leg) + 1) % lots) + Vector2(0, box.y * 0.1)
			var item := Item.new()
			item.at = from.lerp(to, smoothstep(0.0, 1.0, leg - floorf(leg)))
			item.y = item.at.y + box.y * 0.1
			item.sheet = sheet
			item.face = "SE" if to.x >= from.x else "SW"
			item.time = clock + walker * 0.37
			items.append(item)
	items.sort_custom(func(a: Item, b: Item) -> bool: return a.y < b.y)
	for item in items:
		if item.sheet != null:
			var factor := box.y * 0.3 / item.sheet.cell.y
			canvas.draw_set_transform(item.at, 0.0, Vector2.ONE * factor)
			Sheets.draw(canvas, item.sheet, item.face, item.time, Vector2.ZERO)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			canvas.draw_texture_rect(item.tex, item.rect, false)
