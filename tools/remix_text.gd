extends RefCounted
## The text of a prestige generation's remix facts (sim/remix.gd), for events and inspection.


## Replaces the kind ids in the facts' featured, excluded, stations and weapons with display
## names, in place. item_name and enemy_name take (kind, language); none_text stands for no kinds.
static func spell(
	fields: Dictionary,
	language: String,
	item_name: Callable,
	enemy_name: Callable,
	none_text: String
) -> void:
	fields.featured = enemy_name.call(str(fields.get("featured", "")), language)
	for key: String in ["excluded", "stations"]:
		var kinds: Array = fields.get(key, [])
		var names: Array[String] = []
		for kind: String in kinds:
			names.append(str(item_name.call(kind, language)))
		fields[key] = ", ".join(names) if not names.is_empty() else none_text
	if fields.has("weapons"):
		var weapons: Dictionary = fields.weapons
		var rows: Array[String] = []
		for kind: String in weapons:
			var count: int = weapons[kind]
			rows.append("%s × %d" % [item_name.call(kind, language), count])
		fields.weapons = ", ".join(rows)
