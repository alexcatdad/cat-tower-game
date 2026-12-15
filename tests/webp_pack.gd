extends RefCounted
## The export packs each runtime PNG as lossless WebP (tools/export_sources); a sample of the
## art has to decode to byte-identical RGBA, and ResPath has to fall back to the WebP.

const WebpPack = preload("res://tools/export_sources/webp_pack.gd")
const ResPath = preload("res://game/view/res_path.gd")
const ROOTS: Array[String] = ["res://art/export/", "res://art/pilot/final/"]
## Every STEP-th png of each root, in sorted order, so the sample spreads over all kinds of art.
const SAMPLES_PER_ROOT := 3

static var failures: Array = []


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("WebpPack: " + message)


static func run() -> Array:
	failures = []
	identical_pixels()
	lossy_close_to_source()
	fallback_and_precedence()
	return failures


static func _pngs(dir: String, out: Array[String]) -> void:
	for file in DirAccess.get_files_at(dir):
		if (
			file.get_extension() == "png"
			and (not dir.begins_with(ROOTS[0]) or file.contains("@2x"))
		):
			out.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		_pngs(dir.path_join(sub), out)


static func identical_pixels() -> void:
	for root in ROOTS:
		var files: Array[String] = []
		_pngs(root, files)
		files.sort()
		check(files.size() >= SAMPLES_PER_ROOT, "%s holds too few pngs to sample" % root)
		var step: int = maxi(1, files.size() / SAMPLES_PER_ROOT)
		for i in range(0, files.size(), step):
			var path := files[i]
			var webp := WebpPack.encode(path)
			check(not webp.is_empty(), "%s did not convert to an exact lossless WebP" % path)
			if webp.is_empty():
				continue
			var png := Image.load_from_file(path)
			var back := Image.new()
			check(back.load_webp_from_buffer(webp) == OK, "%s webp does not decode" % path)
			png.convert(Image.FORMAT_RGBA8)
			back.convert(Image.FORMAT_RGBA8)
			check(png.get_size() == back.get_size(), "%s changed size" % path)
			check(png.get_data() == back.get_data(), "%s decoded to different RGBA bytes" % path)


## The web build's lossy pack keeps size and alpha and stays close to the source colours.
static func lossy_close_to_source() -> void:
	var path := "res://art/pilot/final/tower_slice.png"
	var webp := WebpPack.encode_lossy(path, 0.9)
	if webp.is_empty():
		return  # Too small to save 15%; the export keeps it lossless.
	var png := Image.load_from_file(path)
	var back := Image.new()
	check(back.load_webp_from_buffer(webp) == OK, "%s lossy webp does not decode" % path)
	png.convert(Image.FORMAT_RGBA8)
	back.convert(Image.FORMAT_RGBA8)
	check(png.get_size() == back.get_size(), "%s lossy webp changed size" % path)
	var a := png.get_data()
	var b := back.get_data()
	var total := 0
	var count := 0
	for i in range(0, a.size(), 4 * 97):
		check(a[i + 3] == b[i + 3], "%s lossy webp changed alpha" % path)
		if a[i + 3] < 255:
			continue  # the colour under a see-through pixel is not drawn
		total += absi(a[i] - b[i]) + absi(a[i + 1] - b[i + 1]) + absi(a[i + 2] - b[i + 2])
		count += 3
	check(float(total) / maxf(1.0, count) < 4.0, "%s lossy webp drifts from the source" % path)


static func fallback_and_precedence() -> void:
	var dir := "user://webp_pack_test_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var image := Image.create(4, 3, false, Image.FORMAT_RGBA8)
	image.fill(Color(1, 0, 0, 0.5))
	var png_path := dir.path_join("a.png")
	var webp_path := dir.path_join("a.webp")
	check(not ResPath.has_image(png_path), "a missing image reported as present")
	check(ResPath.load_image(png_path) == null, "a missing image loaded")
	var file := FileAccess.open(webp_path, FileAccess.WRITE)
	file.store_buffer(image.save_webp_to_buffer(false))
	file.close()
	check(ResPath.has_image(png_path), "the webp does not stand in for an absent png")
	var loaded := ResPath.load_image(png_path)
	check(loaded != null and loaded.get_size() == Vector2i(4, 3), "the webp fallback did not load")
	if loaded != null:
		loaded.convert(Image.FORMAT_RGBA8)
		check(loaded.get_data() == image.get_data(), "the fallback changed pixels")
	var other := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	other.save_png(png_path)
	var preferred := ResPath.load_image(png_path)
	check(
		preferred != null and preferred.get_size() == Vector2i(2, 2),
		"the png did not win over the webp"
	)
	DirAccess.remove_absolute(png_path)
	DirAccess.remove_absolute(webp_path)
	DirAccess.remove_absolute(dir)
