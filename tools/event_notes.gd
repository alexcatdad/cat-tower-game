extends RefCounted
## Round 14 sentences that follow an event's or an alert's own text. Kept apart from
## Presentation, which hands over its text lookup (key, language, fields) as a Callable.

const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")


## What follows a buy or demolish event and an enemy's debut: the price paid and where the item
## went, the refund and that the item is gone, the comfort and fish an arrival of that kind costs.
static func event_detail(
	code: String, fields: Dictionary, language: String, tr: Callable
) -> String:
	match code:
		"specialist_trained":
			var taught: Dictionary = EconomyData.SPECIALISTS.get(str(fields.get("kind", "")), {})
			if not taught.has("trick"):
				return ""
			var trick := str(tr.call("r12_trick." + str(taught.trick), language, taught))
			return " " + str(tr.call("r12_event.specialist_trick", language, {"trick": trick}))
		"buy", "demolish":
			return " " + str(tr.call("r14_event." + code, language, fields))
		"enemy_debut":
			var traits := CombatData.enemy(str(fields.get("kind", "")))
			if not traits.has("leak"):
				return ""
			var leak: int = traits.leak
			var fish: int = traits.get("steals_fish", 0)
			var costs := {"leak": leak, "fish": fish}
			var key := "debut_steals" if traits.has("steals_fish") else "debut_costs"
			return " " + str(tr.call("r14_event." + key, language, costs))
	return ""


## Why weapons have no healthy crew: the tick each injured kitten recovers, and that the rest have
## no kitten.
static func crew_reasons(alert: Dictionary, language: String, tr: Callable) -> String:
	var weapons: Array = alert.ids
	var recovering: Dictionary = alert.injured_until
	var rows: Array = []
	for id: int in weapons:
		if recovering.has(str(id)):
			var fields := {"id": id, "until": recovering[str(id)]}
			rows.append(str(tr.call("r14_alert.injured", language, fields)))
	if rows.size() < weapons.size():
		rows.append(str(tr.call("r14_alert.no_kitten_rest", language, {})))
	return " " + str(tr.call("r14_alert.reasons", language, {"reasons": ", ".join(rows)}))


## Names each kitten's breed in an inspect reply: breed_name and a descriptive breed_line.
static func add_breeds(snapshot: Dictionary, language: String, tr: Callable) -> void:
	var views: Array = snapshot.get("kittens", [])
	var breeds_in_play := views.any(func(v: Dictionary) -> bool: return v.has("breed"))
	for view: Dictionary in views:
		var breed := str(view.get("breed", ""))
		if breed.is_empty():
			if breeds_in_play and view.get("role", "") == "specialist":
				# A specialist keeps its own identity and never rolls a breed.
				view.breed_name = tr.call("r23_kitten.no_breed_name", language, {})
				view.breed_line = tr.call("r23_kitten.no_breed", language, {})
			continue
		var fields := {"breed": breed, "trait": tr.call("breed.%s.trait" % breed, language, {})}
		view.breed_name = tr.call("breed.%s.name" % breed, language, {})
		view.breed_line = tr.call("r16_kitten.breed", language, fields)


## The stations that fill a floor's station slots, by cell; "" when none are listed.
static func slot_holders(holders: Variant, language: String, tr: Callable) -> String:
	var held: Array = holders
	if held.is_empty():
		return ""
	var rows: Array = []
	for holder: Dictionary in held:
		rows.append(str(tr.call("r14_storage.slot_holder", language, holder)))
	return " " + str(tr.call("r14_storage.slot_holders", language, {"holders": ", ".join(rows)}))


## The sentence on what a station trains its recruits to be, or "" for one that trains none.
static func training_item(station: Dictionary, language: String, tr: Callable) -> String:
	var training: Dictionary = station.get("training", {})
	if training.is_empty():
		return ""
	return " " + str(tr.call("r16_academy.item", language, training))


## Words for the next trained recruit of every training station in an inspect reply's floors.
static func training_rows(floors: Array, language: String, tr: Callable) -> void:
	for floor_view: Dictionary in floors:
		var rows: Array = floor_view.get("elements", [])
		for row: Dictionary in rows:
			if not row.has("training"):
				continue
			var training: Dictionary = row.training
			var fields := {
				"level": training.level,
				"every": training.every,
				"left": training.productions_left,
				"kind": training.teaches
			}
			var key := "r16_academy.next"
			if training.active != true:
				key = "r16_academy.waiting"
			elif str(training.teaches).is_empty():
				key = "r16_academy.no_specialist"
			training.description = str(tr.call(key, language, fields))


## Fills the price of a buy event and the refund of a demolish event when an older event lacks them.
static func add_money(code: String, fields: Dictionary) -> void:
	var base: int = EconomyData.PRICES.get(str(fields.get("kind", "")), 0)
	if code == "buy" and not fields.has("price"):
		fields.price = base
	elif code == "demolish" and not fields.has("refund"):
		fields.refund = maxi(1, base >> 1)


## An optional challenge's reward and risks as sentences.
static func stakes_text(stakes: Dictionary, language: String, tr: Callable) -> String:
	var parts: Array = [str(tr.call("clarity_challenge.reward", language, stakes))]
	var leak: int = stakes.get("leak_comfort", 0)
	if stakes.has("steals_fish"):
		parts.append(str(tr.call("clarity_challenge.steals", language, stakes)))
	elif leak > 0:
		parts.append(str(tr.call("clarity_challenge.leak", language, stakes)))
	if stakes.has("split_count"):
		parts.append(str(tr.call("clarity_challenge.split", language, stakes)))
	if stakes.has("escort_count"):
		var steals: int = stakes.get("escort_steals_fish", 0)
		var escort_key := "clarity_challenge.escort"
		parts.append(str(tr.call(escort_key + ("" if steals > 0 else "_plain"), language, stakes)))
	for field: String in ["hatch_every", "ram_every"]:
		if stakes.has(field):
			var stake_key := "clarity_challenge." + field.trim_suffix("_every")
			parts.append(str(tr.call(stake_key, language, stakes)))
	return " ".join(parts)
