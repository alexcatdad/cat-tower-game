extends RefCounted
## The numbers consumable and station copy names, read from the definitions.

const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const TowerData = preload("res://definitions/tower.gd")
const Translations = preload("res://tools/translations.gd")


static func numbers() -> Dictionary:
	@warning_ignore("integer_division")
	var unagi_stride: int = CombatData.UNAGI_CLIMB_WALL_PERCENT / 100
	@warning_ignore("integer_division")
	var gecko_stride: int = CombatData.CLIMB_WALL_PERCENT / 100
	var fields := {
		"power": CombatData.POWER_EXTRA_DAMAGE,
		"slow": CombatData.SLOW_SPEED_PERCENT,
		"maki": CombatData.MAKI_TILE_SPEED_PERCENT,
		"tamago": CombatData.TAMAGO_DRAIN_PERCENT,
		"ebi": CombatData.EBI_MOTE_PERCENT,
		"unagi_stride": unagi_stride,
		"gecko_stride": gecko_stride,
		"catnip": CombatData.CATNIP_ROUTE_PERCENT,
		"laser_ticks": CombatData.LASER_CHASE_TICKS,
		"laser_stamina": CombatData.LASER_CHASE_STAMINA,
		"max": TowerData.MAX_COMFORT,
		"sushi_every": EconomyData.KITCHEN_SUSHI_EVERY,
		"catnip_every": EconomyData.RANGER_CATNIP_EVERY,
		"laser_every": EconomyData.TOY_LASER_EVERY,
		"relocate_every": EconomyData.CARDBOARD_RELOCATE_EVERY,
		"platform_every": EconomyData.CARDBOARD_PLATFORM_EVERY,
		"slow_every": 2,
		"milestone": EconomyData.COMFORT_MILESTONE
	}
	for bonus: Dictionary in EconomyData.station("toy").get("bonus", []):
		if bonus.get("output", "") == "slow":
			fields.slow_every = Translations.whole(bonus.every)
	return fields


## Says the stock cap in an item_info entry (a ruleset with consumable_cap): what a full stock
## does to a unit made or bought.
static func note_cap(
	entry: Dictionary, snapshot: Dictionary, language: String, tr: Callable
) -> void:
	var cap: Dictionary = snapshot.get("consumable_cap", {})
	if cap.is_empty():
		return
	entry.stock_cap = cap.cap
	entry.description = "%s %s" % [entry.description, tr.call("consumable_cap.note", language, cap)]
