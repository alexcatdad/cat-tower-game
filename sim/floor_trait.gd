extends RefCounted
## Floor traits: the seeded roll for the floors offered after a cleared floor, and what a trait
## does as modifiers on the floor (definitions/tower.gd FLOOR_TRAITS). A floor's trait is its
## FloorState.trait_id ("" for none); the chosen floor keeps it, and it applies while that floor
## is the battlefield (and to its own defenders when a boss climbs through it).

const FloorTrait = preload("res://sim/floor_trait.gd")
const Random = preload("res://sim/random.gd")
const Modifiers = preload("res://sim/modifiers.gd")
const ModifierState = preload("res://sim/state/modifier_state.gd")
const TowerData = preload("res://definitions/tower.gd")

## Shared empty list for floors without a trait.
static var _none: Array[ModifierState] = []
## A trait's modifiers, by trait id then whether the shooter is a rookie.
static var _built: Dictionary = {}


## The traits of the offers made after wave, one per offer ("" for none). Each offer draws from
## its own seeded stream, apart from the layouts' draws, and no trait repeats among the offers.
static func roll(seed_value: int, wave: int, offers: int) -> Array[String]:
	var rolled: Array[String] = []
	for index in range(offers):
		var total := TowerData.FLOOR_TRAIT_NONE_WEIGHT
		for id: String in TowerData.FLOOR_TRAITS:
			if not rolled.has(id):
				total += _weight(id)
		var draw := Random.roll(seed_value, Random.FLOOR_TRAIT, [wave, index], total)
		var picked := ""
		if draw >= TowerData.FLOOR_TRAIT_NONE_WEIGHT:
			draw -= TowerData.FLOOR_TRAIT_NONE_WEIGHT
			for id: String in TowerData.FLOOR_TRAITS:
				if rolled.has(id):
					continue
				var weight := _weight(id)
				if draw < weight:
					picked = id
					break
				draw -= weight
		rolled.append(picked)
	return rolled


static func _weight(id: String) -> int:
	var definition: Dictionary = TowerData.FLOOR_TRAITS[id]
	var weight: int = definition.weight
	return weight


## The floor-scope modifiers of a trait. rookie says whether the shot's crew is below veteran
## experience, which the effects that name a crew need. Callers must not change the result.
static func effects(trait_id: String, rookie: bool = false) -> Array[ModifierState]:
	if trait_id.is_empty() or not TowerData.FLOOR_TRAITS.has(trait_id):
		return _none
	var key := trait_id + (" rookie" if rookie else "")
	if _built.has(key):
		var known: Array[ModifierState] = _built[key]
		return known
	var list: Array[ModifierState] = []
	var definition: Dictionary = TowerData.FLOOR_TRAITS[trait_id]
	var listed: Array = definition.effects
	for effect: Dictionary in listed:
		var crew: String = effect.get("crew", "")
		if crew == "rookie" and not rookie:
			continue
		var stat: String = effect.stat
		var op: String = effect.op
		var value: int = effect.value
		list.append(Modifiers.derived(stat, op, value, "floor", "floor_trait_" + trait_id))
	_built[key] = list
	return list


## The value of stat after the trait's modifiers.
static func resolve(trait_id: String, stat: String, base: int, rookie: bool = false) -> int:
	var list := effects(trait_id, rookie)
	if list.is_empty():
		return base
	return Modifiers.resolve(stat, base, list, 0)


## A number a trait definition names (kill_fish, wall_fish), 0 for no trait.
static func amount(trait_id: String, field: String) -> int:
	if trait_id.is_empty() or not TowerData.FLOOR_TRAITS.has(trait_id):
		return 0
	var definition: Dictionary = TowerData.FLOOR_TRAITS[trait_id]
	var value: int = definition.get(field, 0)
	return value


## The trait's position in the definitions plus one, 0 for none: a small key for caches.
static func key(trait_id: String) -> int:
	return TowerData.FLOOR_TRAITS.keys().find(trait_id) + 1
