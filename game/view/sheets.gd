extends RefCounted
## The sliced sprite sheets from art/export (indexed by art/export/manifest.json).
##
## A sheet is a grid of untrimmed cells: one column per frame and one row per drawn
## direction, with the foot point at the manifest's anchor in every cell. Mirrored sheets draw
## only SE and NE (or E, SE, NE for bosses); the other facings flip a drawn row. Sheets are
## loaded the first time something needs them.
const ResPath = preload("res://game/view/res_path.gd")

const MANIFEST := "res://art/export/manifest.json"
const SCALE := 2
## The facing a missing facing is drawn as, flipped: SW is SE flipped, NW is NE flipped.
const FLIPPED := {"SW": "SE", "NW": "NE", "W": "E"}

## Microseconds spent compressing sheets (a review aid for load hitches).
static var compress_usec := 0
static var _entries: Dictionary[String, Dictionary] = {}
static var _loaded := false
static var _sheets: Dictionary[String, Sheet] = {}
## Three eight-frame loops fit at once. Do not retain every direction of every boss.
const FRAME_LIMIT := 24
static var _frames: Dictionary[String, Texture2D] = {}
const MOTION: Dictionary[String, String] = {
	"chonkinator": "climb",
	"vacuum": "approach",
	"bunny": "hop",
	"crawler": "crawl",
	"dust_mote": "drift",
	"moth": "flight",
	"moth_hatchling": "flight",
	"moth_queen": "flight",
	"great_dustball": "roll",
	"roomba": "cruise",
}


## Packs an image as GPU-compressed data, about a quarter the memory: S3TC on desktop, ETC2 on
## phones. Sheets with no supported format stay as they are. The S3TC encoder is only in editor
## builds (an export template has none and logs an engine error per call), so exported desktop
## builds keep the sheets uncompressed.
static func _compress(image: Image) -> void:
	if image.has_mipmaps() or image.is_compressed():
		return
	if OS.has_feature("s3tc"):
		if OS.has_feature("editor"):
			image.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_GENERIC)
	elif OS.has_feature("etc2"):
		image.compress(Image.COMPRESS_ETC2, Image.COMPRESS_SOURCE_GENERIC)


## One sheet.
class Sheet:
	var texture: Texture2D
	var split_path := ""
	var figure := Vector2.ZERO
	var dirs: PackedStringArray
	var frames := 1
	var fps := 12.0
	var loops := true
	var cell := Vector2.ONE
	var anchor := Vector2.ZERO


## The sheet of an element in a state, or null while it has none.
static func find(element: String, state: String) -> Sheet:
	_ensure()
	var key := "%s/%s" % [element, state]
	if _sheets.has(key):
		return _sheets[key]
	var entry: Dictionary = _entries.get(key, {})
	if entry.is_empty():
		return null
	var template: String = entry.path
	var path := ResPath.of(template.replace("{scale}", str(SCALE)))
	var split := not ResPath.has_image(path)
	var file := ResPath.frame_path(path, 0) if split else path
	var image := ResPath.load_image(file)
	if image == null:
		return null
	var dirs: Array = entry.dirs
	var cell: Array = entry.cell
	var anchor: Array = entry.anchor
	var cell_x: float = cell[0]
	var cell_y: float = cell[1]
	var anchor_x: float = anchor[0]
	var anchor_y: float = anchor[1]
	var mode: String = entry.mode
	var sheet := Sheet.new()
	sheet.dirs = PackedStringArray(dirs)
	sheet.frames = entry.frames
	sheet.fps = entry.fps
	sheet.loops = mode == "loop"
	sheet.cell = Vector2(cell_x, cell_y)
	sheet.anchor = Vector2(anchor_x, anchor_y)
	if entry.section in ["mobs", "bosses"] or (element == "nap_spot" and state == "cosy"):
		var first := (
			image
			if split
			else image.get_region(Rect2i(Vector2i.ZERO, Vector2i(sheet.cell) * SCALE))
		)
		sheet.figure = _measure(first, sheet)
		# The combat card can use this first frame without decoding the entire sheet again.
		var icon_key := "%s@96" % element
		if (state == MOTION.get(element, "walk") or state == "cosy") and not _stills.has(icon_key):
			_stills[icon_key] = fitted(first, 96)
	if split:
		sheet.split_path = path
		_store_frame(file, image)
	else:
		var started := Time.get_ticks_usec()
		_compress(image)
		compress_usec += Time.get_ticks_usec() - started
		sheet.texture = ImageTexture.create_from_image(image)
	_sheets[key] = sheet
	return sheet


static func _store_frame(path: String, image: Image) -> void:
	if _frames.size() >= FRAME_LIMIT:
		_frames.erase(_frames.keys()[0])
	_frames[path] = ImageTexture.create_from_image(image)


## The first of these states the element has a sheet for, or null.
static func first_of(element: String, states: PackedStringArray) -> Sheet:
	for state in states:
		var sheet := find(element, state)
		if sheet != null:
			return sheet
	return null


const STILL_STATES: Array[String] = [
	"resting",
	"cosy",
	"idle",
	"idle_l1",
	"idle_paired",
	"crewed_waiting",
	"empty_idle",
	"ready_l1",
	"stock_icon",
	"stock",
	"armed_l1",
	"aiming",
	"closing",
	"walk"
]
static var _stills: Dictionary[String, Texture2D] = {}


## A small still picture of an element for a button: the first frame of its resting (or first)
## state, cropped to what is drawn and fitted into a square. Null when it has no sheet.
static func still(element: String, side: int) -> Texture2D:
	var key := "%s@%d" % [element, side]
	if _stills.has(key):
		return _stills[key]
	if element == "rug":
		var rug := ResPath.load_image("art/pilot/final/arrow_rug.png")
		_stills[key] = fitted(rug, side) if rug != null else null
		return _stills[key]
	_ensure()
	if side == 96 and MOTION.has(element):
		find(element, MOTION[element])
		if _stills.has(key):
			return _stills[key]
	var picked := ""
	for state in STILL_STATES:
		if _entries.has("%s/%s" % [element, state]):
			picked = "%s/%s" % [element, state]
			break
	if picked.is_empty() and MOTION.has(element):
		picked = "%s/%s" % [element, MOTION[element]]
	if picked.is_empty() or not _entries.has(picked):
		picked = ""
		for entry_key in _entries:
			if entry_key.begins_with(element + "/"):
				picked = entry_key
				break
	var texture: Texture2D = _first_frame(picked, side) if not picked.is_empty() else null
	_stills[key] = texture
	return texture


## The first frame of a sheet (its front or SE row), cropped and fitted into a square.
static func _first_frame(entry_key: String, side: int) -> Texture2D:
	var entry := _entries[entry_key]
	var template: String = entry.path
	var path := template.replace("{scale}", str(SCALE))
	var cell: Array = entry.cell
	var dirs: Array = entry.dirs
	var row := maxi(dirs.find("FRONT"), maxi(dirs.find("SE"), 0))
	if not ResPath.has_image(path):
		var frames: int = entry.frames
		var first := ResPath.load_image(ResPath.frame_path(path, row * frames))
		return fitted(first, side) if first != null else null
	var sheet := ResPath.load_image(path)
	if sheet == null:
		return null
	var cell_w: int = cell[0]
	var cell_h: int = cell[1]
	var cell_x := cell_w * SCALE
	var cell_y := cell_h * SCALE
	return fitted(sheet.get_region(Rect2i(0, row * cell_y, cell_x, cell_y)), side)


## An image cropped to its drawn pixels and fitted, centred, into a transparent square.
static func fitted(image: Image, side: int) -> Texture2D:
	var used := image.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return null
	var cropped := image.get_region(used)
	var factor := float(side) / float(maxi(used.size.x, used.size.y))
	cropped.resize(
		maxi(int(used.size.x * factor), 1),
		maxi(int(used.size.y * factor), 1),
		Image.INTERPOLATE_LANCZOS
	)
	var square := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	square.blend_rect(
		cropped,
		Rect2i(Vector2i.ZERO, cropped.get_size()),
		(Vector2i(side, side) - cropped.get_size()) / 2
	)
	return ImageTexture.create_from_image(square)


## Whether any sheet exists for an element.
static func has_element(element: String) -> bool:
	_ensure()
	for key in _entries:
		if key.begins_with(element + "/"):
			return true
	return false


## Visible height and distance to the foot anchor. Sample the decoded cell before uploading
## it so sizing never copies a whole texture back from the GPU. Ignore soft shadows and glows.
static func _measure(image: Image, sheet: Sheet) -> Vector2:
	var first := -1
	var last := -1
	@warning_ignore("integer_division")
	var step := maxi(1, image.get_height() / 128)
	for y in range(0, image.get_height(), step):
		for x in range(0, image.get_width(), step):
			if image.get_pixel(x, y).a > 0.5:
				if first < 0:
					first = y
				last = y
				break
	if first < 0:
		return Vector2(sheet.cell.y, sheet.anchor.y)
	return Vector2(float(last - first + step) / SCALE, sheet.anchor.y - float(first) / SCALE)


## Draws one frame with the foot at a point. `time` is seconds since the state began.
static func draw(
	canvas: CanvasItem,
	sheet: Sheet,
	facing: String,
	time: float,
	foot: Vector2,
	tint := Color.WHITE,
	magnify := 1.0
) -> void:
	var frame := int(time * sheet.fps)
	frame = posmod(frame, sheet.frames) if sheet.loops else mini(frame, sheet.frames - 1)
	var row := sheet.dirs.find(facing)
	var flip := false
	if row < 0 and FLIPPED.has(facing):
		var mirror_of: String = FLIPPED[facing]
		row = sheet.dirs.find(mirror_of)
		flip = row >= 0
	if row < 0:
		# A direction the art has neither drawn nor mirrored: the closest one it does have.
		var nearest := _nearest(sheet, facing)
		row = nearest.row
		flip = nearest.flip
	var source := Rect2(Vector2(frame, row) * sheet.cell * SCALE, sheet.cell * SCALE)
	var texture := sheet.texture
	if not sheet.split_path.is_empty():
		var file := ResPath.frame_path(sheet.split_path, row * sheet.frames + frame)
		if not _frames.has(file):
			var image := ResPath.load_image(file)
			if image == null:
				return
			_store_frame(file, image)
		texture = _frames[file]
		source.position = Vector2.ZERO
	if flip:
		# Mirror about the foot so it stays put.
		canvas.draw_set_transform(foot, 0.0, Vector2(-magnify, magnify))
		canvas.draw_texture_rect_region(texture, Rect2(-sheet.anchor, sheet.cell), source, tint)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		canvas.draw_texture_rect_region(
			texture, Rect2(foot - sheet.anchor * magnify, sheet.cell * magnify), source, tint
		)


const COMPASS := ["E", "SE", "S", "SW", "W", "NW", "N", "NE"]
const MIRROR := {"E": "W", "W": "E", "SE": "SW", "SW": "SE", "NE": "NW", "NW": "NE"}


## The drawn row (and whether to mirror it) that points closest to a facing of the eight.
static func _nearest(sheet: Sheet, facing: String) -> Dictionary:
	var want := COMPASS.find(facing)
	var best := {"row": 0, "flip": false}
	if want < 0:
		return best
	var best_gap := 99
	for row in range(sheet.dirs.size()):
		var drawn := COMPASS.find(sheet.dirs[row])
		if drawn < 0:
			continue
		var options: Array[Dictionary] = [{"at": drawn, "flip": false}]
		if MIRROR.has(sheet.dirs[row]):
			var mirrored: String = MIRROR[sheet.dirs[row]]
			options.append({"at": COMPASS.find(mirrored), "flip": true})
		for option in options:
			var at: int = option.at
			var gap := absi(at - want)
			gap = mini(gap, 8 - gap)
			if gap < best_gap:
				best_gap = gap
				best = {"row": row, "flip": option.flip}
	return best


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var path := ResPath.of(MANIFEST)
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Array:
		return
	var rows: Array = parsed
	for row: Dictionary in rows:
		_entries["%s/%s" % [row.element, row.state]] = row
