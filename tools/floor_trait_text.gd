extends RefCounted
## Player copy for floor traits (definitions/tower.gd FLOOR_TRAITS): a name and a sentence that
## says what the trait does, for the floor being defended and for each floor choice. Copy keys
## start with floor_trait. in locale/game.csv. The numbers come from the definitions.

const TowerData = preload("res://definitions/tower.gd")
const Translations = preload("res://tools/translations.gd")


## Adds the trait name and description beside every trait id in an inspection snapshot: the
## floor being defended (floor_trait), the floor choice guide's options and the offered layouts.
static func annotate(snapshot: Dictionary, language: String, catalog: Translations) -> void:
	if snapshot.has("floor_trait"):
		var active: String = snapshot.floor_trait
		snapshot.floor_trait_name = name_of(active, language, catalog)
		snapshot.floor_trait_description = describe(active, language, catalog)
	var guide: Dictionary = snapshot.get("floor_choice_guide", {})
	var rows: Array = guide.get("options", [])
	for option: Dictionary in rows:
		_annotate_row(option, language, catalog)
		var summary: String = option.get("description", "")
		var line := catalog.text(
			"floor_trait.line", language, _line_fields(option, language, catalog)
		)
		option.description = (summary + " " + line).strip_edges()
	var layouts: Array = snapshot.get("choices", [])
	for layout: Dictionary in layouts:
		_annotate_row(layout, language, catalog)


static func _annotate_row(row: Dictionary, language: String, catalog: Translations) -> void:
	if not row.has("trait"):
		return
	var id: String = row["trait"]
	row["trait_name"] = name_of(id, language, catalog)
	row["trait_description"] = describe(id, language, catalog)


static func _line_fields(row: Dictionary, language: String, catalog: Translations) -> Dictionary:
	var id: String = row.get("trait", "none")
	return {"name": name_of(id, language, catalog), "description": describe(id, language, catalog)}


static func name_of(id: String, language: String, catalog: Translations) -> String:
	return catalog.text("floor_trait.%s.name" % id, language)


## What a trait does, in words, with the numbers from its definition.
static func describe(id: String, language: String, catalog: Translations) -> String:
	return catalog.text("floor_trait.%s.description" % id, language, numbers(id))


## The numbers a trait's copy names: accuracy, speed, slow, damage and injury in percent or
## points, fish and wall in fish. Empty for no trait.
static func numbers(id: String) -> Dictionary:
	var fields := {}
	if not TowerData.FLOOR_TRAITS.has(id):
		return fields
	var definition: Dictionary = TowerData.FLOOR_TRAITS[id]
	var effects: Array = definition.effects
	for effect: Dictionary in effects:
		var value: int = effect.value
		match effect.stat:
			"accuracy":
				fields.accuracy = value
			"speed":
				fields.speed = value - 100
			"tile_speed":
				fields.slow = 100 - value
			"damage":
				fields.damage = value
			"injury_chance":
				fields.injury = 100 - value
	fields.fish = definition.get("kill_fish", 0)
	fields.wall = definition.get("wall_fish", 0)
	return fields
