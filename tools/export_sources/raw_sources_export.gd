@tool
class_name RawSourcesExport
extends EditorExportPlugin
## Pack runtime-loaded art, sound and catalogs. Desktop WebP must round-trip exactly.
## Web can use lossy colour, with alpha preserved. Large bosses load one frame at a time.

const Sheets := preload("res://game/view/sheets.gd")
const ResPath := preload("res://game/view/res_path.gd")
const WebpPack := preload("res://tools/export_sources/webp_pack.gd")

const PREFIXES: Array[String] = [
	"res://art/export/",
	"res://art/plates/",
	"res://art/pilot/final/",
	"res://audio/sfx/",
]
const EXTENSIONS: Array[String] = ["png", "webp", "wav"]
## The catalogs are read as text by tools/translations.gd, and the engine still needs their
## imported translations, so these are added beside the import and not instead of it.
const LOCALE_DIR := "res://locale/"
## The hero stills game/view/art.gd draws for kinds without a sheet. The folder has a .gdignore,
## so the export never visits it; _export_begin adds each `<dir>/<dir>_hero.png` itself.
const MASTERS := "res://art/masters"
## Web builds pack the big sheets as lossy WebP (see WebpPack.encode_lossy) because testers
## download the whole pack over a phone connection; desktop builds stay lossless.
const WEB_LOSSY_QUALITY := 0.9
## Per-folder overrides of the default. The backdrop is blurred in game but its fine grain still
## shows, so it gets a higher quality. Boss sheets and the tower board need the default: at 0.8
## their felt grain and knit ridges visibly soften. UI, HUD and icons stay lossless.
const WEB_QUALITY_BY_PREFIX: Dictionary[String, float] = {
	"res://art/export/backdrop/": 0.92,
}
## Folders that always stay lossless (crisp edges and small text matter more than bytes).
const WEB_LOSSLESS_PREFIXES: Array[String] = [
	"res://art/export/app/",
	"res://art/export/hud/",
	"res://art/export/consumables/",
	"res://art/export/rewards/",
	"res://art/export/alerts/",
]

var _web := false
var _split: Dictionary[String, Vector2i] = {}


func _get_name() -> String:
	return "CatTowerRawSources"


func _export_begin(features: PackedStringArray, _is_debug: bool, path: String, _flags: int) -> void:
	_web = features.has("web")
	# The browser needs the loader before the pack has downloaded.
	if _web and path.get_extension() == "html":
		for file: String in ["splash.css", "splash-portrait.webp"]:
			var source := ProjectSettings.globalize_path("res://art/brand/web/" + file)
			if DirAccess.copy_absolute(source, path.get_base_dir().path_join(file)) != OK:
				push_error("Could not export " + file)
	_split.clear()
	var entries: Array = JSON.parse_string(FileAccess.get_file_as_string(Sheets.MANIFEST))
	for entry: Dictionary in entries:
		if entry.section != "bosses":
			continue
		var cell: Array = entry.cell
		var width: int = cell[0]
		var height: int = cell[1]
		var size := Vector2i(width, height) * Sheets.SCALE
		if size.x >= 512:
			var template: String = entry.path
			_split[ResPath.of(template.replace("{scale}", str(Sheets.SCALE)))] = size
	_add_heroes(MASTERS)


func _add_heroes(dir: String) -> void:
	for sub in DirAccess.get_directories_at(dir):
		var folder := dir.path_join(sub)
		var hero := folder.path_join("%s_hero.png" % sub)
		if FileAccess.file_exists(hero):
			_add_png(hero)
		_add_heroes(folder)


## A full boss atlas can be over 90 MiB decoded. Keep the same pixels per frame and
## only decode the frames and directions that are drawn in the current fight.
func _add_frames(path: String, size: Vector2i) -> bool:
	var image := ResPath.load_image(path)
	if image == null or image.get_width() % size.x != 0 or image.get_height() % size.y != 0:
		return false
	var index := 0
	for y in range(0, image.get_height(), size.y):
		for x in range(0, image.get_width(), size.x):
			var cell := image.get_region(Rect2i(Vector2i(x, y), size))
			var file := ResPath.frame_path(path, index)
			var bytes := cell.save_webp_to_buffer(_web, _web_quality(path))
			if bytes.is_empty() or (not _web and not WebpPack.same_pixels(cell, bytes)):
				add_file(file, cell.save_png_to_buffer(), false)
			else:
				add_file(file.get_basename() + ".webp", bytes, false)
			index += 1
	return true


func _add_png(path: String) -> void:
	if _split.has(path) and _add_frames(path, _split[path]):
		return
	var webp := PackedByteArray()
	if _web and not _lossless_only(path):
		webp = WebpPack.encode_lossy(path, _web_quality(path))
	if webp.is_empty():
		webp = WebpPack.encode(path)
	if webp.is_empty():
		push_warning("WebP pack: %s did not round-trip exactly, packed as PNG" % path)
		add_file(path, FileAccess.get_file_as_bytes(path), false)
	else:
		add_file(path.get_basename() + ".webp", webp, false)


func _lossless_only(path: String) -> bool:
	for prefix in WEB_LOSSLESS_PREFIXES:
		if path.begins_with(prefix):
			return true
	return false


func _web_quality(path: String) -> float:
	for prefix: String in WEB_QUALITY_BY_PREFIX:
		if path.begins_with(prefix):
			return WEB_QUALITY_BY_PREFIX[prefix]
	return WEB_LOSSY_QUALITY


func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
	if path.begins_with(LOCALE_DIR) and path.get_extension() == "csv":
		add_file(path, FileAccess.get_file_as_bytes(path), false)
		return
	if not EXTENSIONS.has(path.get_extension()):
		return
	var wanted := false
	for prefix in PREFIXES:
		if path.begins_with(prefix):
			wanted = true
			break
	if not wanted:
		return
	# Only the @2x sheets are read at runtime; the other scales stay out of the build.
	if path.begins_with("res://art/export/") and not path.contains("@2x"):
		skip()
		return
	if path.get_extension() == "png":
		_add_png(path)
	else:
		add_file(path, FileAccess.get_file_as_bytes(path), false)
	skip()
