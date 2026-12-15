extends RefCounted
## What each action costs, for Presentation.action_prices.

const EconomyData = preload("res://definitions/economy.gd")
const Economy = preload("res://sim/economy.gd")
const Translations = preload("res://tools/translations.gd")


## What an action costs, from the prices the ruleset has: a reroll in fish, a storage expansion
## in scrap and the slots it adds, the fish and scrap each demolish entry refunds by id and the
## scrap each pack_up entry costs by id. The values are the same in every language.
static func prices(actions: Array, snapshot: Dictionary) -> Array:
	var storage: Dictionary = snapshot.get("storage", {})
	var storage_upgrade: Dictionary = storage.get("upgrade", {})
	var floors: Array = snapshot.get("floors", [])
	var newest: int = floors.size() - 1
	for action: Dictionary in actions:
		# A floor below the newest is dormant: its weapons and traps do not fire.
		if action.has("floor") and Translations.whole(action.floor) < newest:
			action.dormant = true
		match action.op:
			"reroll":
				action.cost = {"fish": EconomyData.REROLL_PRICE}
			"expand_storage":
				if not storage_upgrade.is_empty():
					var scrap: Dictionary = storage_upgrade.scrap
					action.cost = {
						"scrap": scrap.required,
						"scrap_owned": scrap.available,
						"slots": storage_upgrade.slots
					}
			"demolish":
				var floor_index := Translations.whole(action.get("floor", 0))
				if floor_index >= floors.size():
					continue
				var floor_view: Dictionary = floors[floor_index]
				var elements: Array = floor_view.get("elements", [])
				var wanted: Array = action.get("ids", [action.get("id")])
				var upgrades := false
				var rule: Dictionary = snapshot.get("demolish", {})
				if rule.get("refunds_upgrades", false) == true:
					upgrades = true
				var refunds := {}
				var scrap_refunds := {}
				for element: Dictionary in elements:
					if wanted.has(element.id):
						var refund := Economy.demolish_refund(
							upgrades, str(element.kind), Translations.whole(element.get("level", 1))
						)
						refunds[str(element.id)] = refund.fish
						scrap_refunds[str(element.id)] = refund.scrap
				action.refund_fish = refunds
				action.refund_scrap = scrap_refunds
			"pack_up":
				var pack_floor := Translations.whole(action.get("floor", 0))
				if pack_floor >= floors.size():
					continue
				var pack_view: Dictionary = floors[pack_floor]
				var pack_elements: Array = pack_view.get("elements", [])
				var packed: Array = action.get("ids", [action.get("id")])
				var scraps := {}
				for element: Dictionary in pack_elements:
					if packed.has(element.id):
						scraps[str(element.id)] = EconomyData.pack_up_price(
							Translations.whole(element.get("level", 1))
						)
				action.cost = {"scrap": scraps}
	return actions
