extends RefCounted
## Mob ability lookups shared by the combat tick and the wave planner.

const RunState = preload("res://sim/state/run_state.gd")
const Data = preload("res://definitions/combat.gd")

## Ability traits indexed by ability name, then mob kind, built once from the constant
## ENEMIES table so the per-enemy, per-tick lookups stay cheap on dense boards.
static var by_name: Dictionary = {}


## An enemy kind's signature ability trait, or an empty one where the ruleset disables abilities.
static func ability(s: RunState, kind: String, name: String) -> Dictionary:
	if not s.ruleset.mob_abilities:
		return Data.NO_TRAITS
	if by_name.is_empty():
		for mob: String in Data.ENEMIES:
			var mob_def: Dictionary = Data.ENEMIES[mob]
			var traits: Dictionary = mob_def.get("ability", Data.NO_TRAITS)
			for ability_name: String in traits:
				if not by_name.has(ability_name):
					by_name[ability_name] = {}
				by_name[ability_name][mob] = traits[ability_name]
	var by_kind: Variant = by_name.get(name)
	if by_kind == null:
		return Data.NO_TRAITS
	var kind_traits: Dictionary = by_kind
	var found: Dictionary = kind_traits.get(kind, Data.NO_TRAITS)
	return found
