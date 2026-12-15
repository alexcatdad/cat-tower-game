extends RefCounted
## What each station does, read from its definition. item_info and the stations help concept
## both use it, so the two cannot drift apart. Text lookup (key, language, fields) and the
## has-key check come in as Callables, as in EventNotes.

const EconomyData = preload("res://definitions/economy.gd")
const EventNotes = preload("res://tools/event_notes.gd")
const Translations = preload("res://tools/translations.gd")


## What a station does, or "" when the kind is no station or has no copy.
static func description(kind: String, language: String, tr: Callable, has_key: Callable) -> String:
	var station: Dictionary = EconomyData.station(kind)
	if station.is_empty() or not has_key.call("recheck_station." + kind, language):
		return ""
	var fields := {
		"interval": Translations.whole(station.get("interval", 0)),
		"sushi_every": EconomyData.KITCHEN_SUSHI_EVERY,
		"relocate_every": EconomyData.CARDBOARD_RELOCATE_EVERY,
		"platform_every": EconomyData.CARDBOARD_PLATFORM_EVERY,
		"catnip_every": EconomyData.RANGER_CATNIP_EVERY,
		"laser_every": EconomyData.TOY_LASER_EVERY,
		"weapon_every": EconomyData.TOY_WEAPON_EVERY,
		"lookout_max": int(EconomyData.OUTPUTS.intel.max),
		"ward": EconomyData.INFIRMARY_TICKS,
		"normal": EconomyData.RECOVERY_TICKS
	}
	for bonus: Dictionary in station.get("bonus", []):
		match bonus.get("output", ""):
			"slow":
				fields.slow_every = Translations.whole(bonus.every)
	var slot := " " + str(tr.call("r5_station.slot", language, {})) if kind == "ranger" else ""
	return (
		str(tr.call("recheck_station." + kind, language, fields))
		+ slot
		+ EventNotes.training_item(station, language, tr)
	)


## Every station's description, in definition order.
static func list(language: String, tr: Callable, has_key: Callable) -> String:
	var lines: Array[String] = []
	for kind: String in EconomyData.ELEMENTS:
		var line := description(kind, language, tr, has_key)
		if not line.is_empty():
			lines.append(line)
	return " ".join(lines)
