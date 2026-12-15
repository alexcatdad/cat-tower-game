extends RefCounted
## Shared portraits, master textures and fallback colors.
const EconomyData = preload("res://definitions/economy.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const Presentation = preload("res://tools/presentation.gd")
const ResPath = preload("res://game/view/res_path.gd")

const GRASS := Color("d9c3a0")
const CARPET_A := Color("f0d3a8")
const CARPET_B := Color("c7a7d9")
const PATCH_PEACH := Color("f2d9bf")
const PATCH_LILAC := Color("c9b0dc")
const PATCH_ROSE := Color("e3aeb9")
const ENTRANCE := Color("8fb3d9")
const NAP_SPOT := Color("e58fa8")
const KITTEN := Color("f4a259")
const PALETTE: Array[Color] = [
	Color("e07a5f"),
	Color("3d85c6"),
	Color("81b29a"),
	Color("f2cc8f"),
	Color("9b72aa"),
	Color("6a994e"),
	Color("bc6c25"),
	Color("457b9d"),
]

## Kinds whose master lives under another name.
const ALIASES := {"boss": "chonkinator"}
const MASTERS := "res://art/masters"

static var _index: Dictionary[String, String] = {}
static var _cache: Dictionary[String, Texture2D] = {}


static func crew_name(kitten: KittenState) -> String:
	if not kitten.specialty.is_empty():
		return Presentation.text("specialist.%s.name" % kitten.specialty, "en")
	if not kitten.breed.is_empty():
		return Presentation.text("breed.%s.name" % kitten.breed, "en").capitalize()
	return "Specialist" if kitten.role == "specialist" else "Kitten"


static func crew_detail(kitten: KittenState) -> String:
	var rank := "Veteran" if kitten.xp >= EconomyData.VETERAN_XP else "Rookie"
	return "#%d · %s · %d XP" % [kitten.id, rank, kitten.xp]


static func crew_face(kitten: KittenState) -> Texture2D:
	if not kitten.specialty.is_empty():
		return texture("kitten_acc_" + kitten.specialty)
	if not kitten.breed.is_empty():
		return texture("kitten_breed_" + kitten.breed)
	if kitten.role == "specialist":
		return texture("kitten_specialist")
	return texture("kitten_veteran" if kitten.xp >= EconomyData.VETERAN_XP else "kitten_rookie")


## The hero master of a kind as a texture, or null while it has no art yet. The hero is a
## single still; the sliced sprite sheets replace it per state as they land.
static func texture(kind: String) -> Texture2D:
	var id: String = ALIASES.get(kind, kind)
	if _cache.has(id):
		return _cache[id]
	if _index.is_empty():
		_scan(MASTERS)
	var found: Texture2D = null
	if _index.has(id):
		var image := ResPath.load_image(_index[id])
		if image != null:
			found = ImageTexture.create_from_image(image)
	_cache[id] = found
	return found


static func _scan(dir: String) -> void:
	for sub in DirAccess.get_directories_at(dir):
		var path := dir.path_join(sub)
		var hero := path.path_join("%s_hero.png" % sub)
		if ResPath.has_image(hero):
			_index[sub] = hero
		_scan(path)


static func tile_color(cell: int, width: int, buildable: bool) -> Color:
	# Soft patchwork: a peach, lilac or rose felt patch per cell, each nudged a little, so the
	# floor reads as sewn textile and not as a chessboard.
	var pick := absi(hash(Vector2i(cell % width, floori(float(cell) / width)))) % 7
	var base := PATCH_PEACH
	if pick in [2, 3]:
		base = PATCH_LILAC
	elif pick == 4:
		base = PATCH_ROSE
	elif pick == 5:
		base = PATCH_LILAC.lerp(PATCH_PEACH, 0.5)
	elif pick == 6:
		base = PATCH_PEACH.lerp(PATCH_ROSE, 0.5)
	base = base.lightened(float(pick) * 0.012 - 0.03)
	return base if buildable else base.darkened(0.06)


static func kind_color(kind: String) -> Color:
	return PALETTE[absi(kind.hash()) % PALETTE.size()]


static func enemy_color(kind: String) -> Color:
	return Color("4a4e69").lerp(kind_color(kind), 0.5)


static func glyph(kind: String) -> String:
	return kind.substr(0, 1).to_upper()
