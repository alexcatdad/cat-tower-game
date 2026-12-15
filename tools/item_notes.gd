extends RefCounted
## What each placeable item that is not a station does, read from its definition, for item_info.
## Text lookup (key, language, fields), the item label lookup and the boss contact cost come in as
## Callables, as in StationNotes.

const ActorData = preload("res://definitions/actors.gd")
const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Translations = preload("res://tools/translations.gd")


## The description of a placeable item that is not a station, from its definitions, or "".
static func description(
	kind: String,
	language: String,
	tr: Callable,
	item_label: Callable,
	contact_cost: Callable,
	prices: Dictionary = {}
) -> String:
	var traits := EconomyData.element(kind)
	var base_price: int = EconomyData.PRICES.get(kind, 0)
	var shop_price: int = prices[kind] if prices.has(kind) else base_price
	var item_name: String = item_label.call(kind, language)
	var fields := {
		"name": item_name.substr(0, 1).to_upper() + item_name.substr(1),
		"price": Translations.whole(shop_price)
	}
	var contact: Dictionary = ActorData.ACTORS.chonkinator.contact
	fields.boss = contact_cost.call(kind, contact)
	if CombatData.WEAPONS.has(kind):
		var weapon: Dictionary = CombatData.WEAPONS[kind]
		fields.range = Translations.whole(weapon.range_tiles)
		fields.interval = Translations.whole(weapon.interval_ticks)
		fields.damage = Translations.whole(weapon.damage)
		fields.accuracy = Translations.whole(weapon.accuracy_percent)
		fields.per_level = CombatData.DAMAGE_PER_LEVEL
		var air: bool = weapon.get("hits_flying", false)
		return tr.call("desc_item.weapon_" + ("air" if air else "ground"), language, fields)
	if traits.has("holds"):
		var holds: Dictionary = traits.holds
		fields.capacity = Translations.whole(holds.capacity)
		fields.damage = Translations.whole(holds.damage)
		fields.interval = Translations.whole(holds.interval)
		return tr.call("desc_item.bouncer", language, fields)
	if traits.has("injury_ward"):
		fields.radius = Translations.whole(traits.injury_ward.radius)
		return tr.call("desc_item.bunker", language, fields)
	if traits.get("blocks_path", false):
		return tr.call("desc_item.wall", language, fields)
	if traits.get("gate", false):
		return tr.call("desc_item.gate", language, fields)
	if traits.get("facing", false):
		return tr.call("desc_item.rug", language, fields)
	if traits.get("tunnel", false):
		return tr.call("desc_item.tunnel", language, fields)
	if traits.has("tile_speed"):
		var tile_speed: Dictionary = traits.tile_speed
		fields.speed = Translations.whole(tile_speed.base)
		fields.step = -Translations.whole(tile_speed.per_level)
		fields.min = Translations.whole(tile_speed.min)
		return tr.call("desc_item.wrapper", language, fields)
	for effect: Dictionary in traits.get("on_enter", []):
		if effect.effect == "stun_area":
			fields.merge(effect)
			return tr.call("desc_item.shelf", language, fields)
		fields.merge(effect)
		if effect.effect == "damage_area":
			fields.damage = Translations.whole(effect.base) + Translations.whole(effect.per_level)
			return tr.call("desc_item.mine", language, fields)
		return tr.call("desc_item." + str(effect.effect), language, fields)
	return ""
