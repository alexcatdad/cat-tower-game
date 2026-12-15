@tool
extends RefCounted
## Lossless WebP packing of the runtime-loaded PNG sheets. The export plugin packs the WebP bytes
## under the `.webp` path (the PNG master stays in git); game/view/res_path.gd falls back to that
## file when the `.png` is absent.
const ResPath = preload("res://game/view/res_path.gd")


## The lossless WebP bytes of a PNG, or an empty array when the file cannot be read or the WebP
## would not decode to exactly the same RGBA bytes (the caller then packs the raw PNG).
static func encode(path: String) -> PackedByteArray:
	var image := ResPath.load_image(path)
	if image == null or image.is_empty():
		return PackedByteArray()
	var bytes := image.save_webp_to_buffer(false)
	if bytes.is_empty() or not same_pixels(image, bytes):
		return PackedByteArray()
	return bytes


## True when the WebP bytes decode to the same size and RGBA8 bytes as the image.
static func same_pixels(image: Image, webp: PackedByteArray) -> bool:
	var back := Image.new()
	if back.load_webp_from_buffer(webp) != OK:
		return false
	var want := image.duplicate() as Image
	want.convert(Image.FORMAT_RGBA8)
	back.convert(Image.FORMAT_RGBA8)
	return want.get_size() == back.get_size() and want.get_data() == back.get_data()


## Web builds only: the lossy WebP bytes of a PNG at `quality` (0 to 1), or an empty array when the
## file cannot be read or the lossy file is not at least `LOSSY_MIN_SAVING` smaller than the
## lossless one (small icons and flat art often are not, and stay lossless). Alpha stays lossless
## in a lossy WebP, so cut-out edges keep their shape; only the colour is quantized.
const LOSSY_MIN_SAVING := 0.85


static func encode_lossy(path: String, quality: float) -> PackedByteArray:
	var image := ResPath.load_image(path)
	if image == null or image.is_empty():
		return PackedByteArray()
	var lossy := image.save_webp_to_buffer(true, quality)
	if lossy.is_empty():
		return PackedByteArray()
	var lossless := image.save_webp_to_buffer(false)
	if not lossless.is_empty() and lossy.size() > int(lossless.size() * LOSSY_MIN_SAVING):
		return PackedByteArray()
	return lossy
