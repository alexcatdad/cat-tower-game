class_name ResPath
extends RefCounted
## Turns a project path into one that reads the same in the editor and in an exported build.
## Art, sound and manifest files live inside the packed project when exported, where
## ProjectSettings.globalize_path would point at a folder that does not exist.


static func of(path: String) -> String:
	return (
		path
		if path.begins_with("res://") or path.begins_with("user://")
		else "res://".path_join(path)
	)


## Large animated sheets can be packed as separate frames, in row-major order.
static func frame_path(path: String, index: int) -> String:
	return "%s.frame%d.png" % [path.get_basename(), index]


## True when the image exists as the named file or, in an exported build, as a packed WebP.
static func has_image(path: String) -> bool:
	var full := of(path)
	return FileAccess.file_exists(full) or FileAccess.file_exists(_webp(full))


## Image.load_from_file for a project path. In an export read the `.webp` when the `.png` is absent.
## Null when neither exists or it fails to decode.
static func load_image(path: String) -> Image:
	var full := of(path)
	if not FileAccess.file_exists(full):
		full = _webp(full)
		if not FileAccess.file_exists(full):
			return null
	return _decode(full)


## Decodes from the file's bytes: Image.load_from_file warns "will not work on export" for every
## res:// image that has a recognised extension, though it loads fine from a packed project.
static func _decode(path: String) -> Image:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return null
	var image := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	match path.get_extension():
		"webp":
			err = image.load_webp_from_buffer(bytes)
		"png":
			err = image.load_png_from_buffer(bytes)
	if err != OK:
		return Image.load_from_file(path) if err == ERR_FILE_UNRECOGNIZED else null
	return image


static func _webp(path: String) -> String:
	return path.get_basename() + ".webp" if path.get_extension() == "png" else path
