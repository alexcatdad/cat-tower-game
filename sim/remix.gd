extends RefCounted
## Human prestige: what a generation 1 or later tower changes. Everything is a pure function of the
## tower's seed and its generation, so nothing here is saved: a restored run recomputes it.
## Generation 0 never reaches this module's effects. No power carries over: kittens, fish, items
## and stations start fresh. Only the starting kit, the shop, the enemy mix and the difficulty
## change.

const Data = preload("res://definitions/economy.gd")
const CombatData = preload("res://definitions/combat.gd")
const Random = preload("res://sim/random.gd")
const Ruleset = preload("res://sim/ruleset.gd")


## The starting stations of this generation: as many as the ruleset's kit, distinct station kinds.
static func stations(seed_value: int, generation: int, ruleset: Ruleset) -> Array[String]:
	var kit: Dictionary = ruleset.starting_kit
	var kit_stations: Array = kit.stations
	var key := Random.derive(seed_value, Random.REMIX_KIT, [generation, 0])
	var drawn: Array[String] = []
	drawn.assign(Random.ranked(key, Data.station_kinds()).slice(0, kit_stations.size()))
	return drawn


## The starting inventory of this generation: each weapon the ruleset's kit holds is replaced by a
## distinct weapon kind drawn for the generation, keeping its count. Other items stay.
static func inventory(seed_value: int, generation: int, ruleset: Ruleset) -> Dictionary:
	var kit: Dictionary = ruleset.starting_kit
	var kit_inventory: Dictionary = kit.inventory
	var weapons: Array[String] = []
	for kind: String in Data.ELEMENTS:
		if Data.has_tag(kind, "weapon"):
			weapons.append(kind)
	var key := Random.derive(seed_value, Random.REMIX_KIT, [generation, 1])
	var drawn := Random.ranked(key, weapons)
	var result := {}
	var next := 0
	for kind: String in kit_inventory:
		if Data.has_tag(kind, "weapon") and next < drawn.size():
			result[drawn[next]] = kit_inventory[kind]
			next += 1
		else:
			result[kind] = kit_inventory[kind]
	return result


## The kinds this generation's shop stops selling. Never a first_offer weapon or a weapon that hits
## flyers, so a starter weapon and an anti-air weapon are always on sale.
static func excluded(seed_value: int, generation: int, ruleset: Ruleset) -> Array[String]:
	var eligible: Array[String] = []
	for kind: String in ruleset.price_catalog():
		var profile: Dictionary = CombatData.WEAPONS.get(kind, {})
		if not Data.has_tag(kind, "first_offer") and not profile.get("hits_flying", false):
			eligible.append(kind)
	var key := Random.derive(seed_value, Random.REMIX_CATALOG, [generation])
	var result: Array[String] = []
	result.assign(Random.ranked(key, eligible).slice(0, Data.PRESTIGE_CATALOG_EXCLUDES))
	return result


## The regular enemy kind this generation sends more often and earlier, drawn from the roster kinds
## that debut by CombatData.PRESTIGE_FEATURED_ROSTER_BY_WAVE.
static func featured(seed_value: int, generation: int, ruleset: Ruleset) -> String:
	var kinds: Array[String] = []
	for entry: Dictionary in ruleset.roster:
		var first_wave: int = entry.from
		if first_wave <= CombatData.PRESTIGE_FEATURED_ROSTER_BY_WAVE:
			kinds.append(entry.kind)
	return Random.pick(Random.derive(seed_value, Random.REMIX_FEATURED, [generation]), kinds)


## Every remix fact of one generation, for events and inspection.
static func facts(seed_value: int, generation: int, ruleset: Ruleset) -> Dictionary:
	return {
		"generation": generation,
		"featured": featured(seed_value, generation, ruleset),
		"excluded": excluded(seed_value, generation, ruleset),
		"stations": stations(seed_value, generation, ruleset),
		"weapons": inventory(seed_value, generation, ruleset),
		"difficulty_percent": CombatData.prestige_budget_percent(generation),
		"boss_percent": CombatData.prestige_boss_percent(generation),
	}


## A regular wave budget with the generation's extra percent (none at generation 0).
static func budget(generation: int, regular: int) -> int:
	if generation == 0:
		return regular
	@warning_ignore("integer_division")
	return regular * (100 + CombatData.prestige_budget_percent(generation)) / 100
