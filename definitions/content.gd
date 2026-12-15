extends RefCounted

## Fingerprint and validation of the tuning definitions that a saved snapshot depends on.

const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Rulesets = preload("res://definitions/rulesets.gd")
const TowerData = preload("res://definitions/tower.gd")
const ActorData = preload("res://definitions/actors.gd")
const Event = preload("res://sim/event.gd")

const ROUTES := ["basic", "smart", "climb", "flying"]
const ABILITIES := {
	"sprint": ["every", "speed_percent"],
	"split": ["count"],
	"disarm": [],
	"shield_wall": ["behind_tiles", "reduction_percent"],
	"burrow": ["every", "tiles"],
	"settle_in": ["interval", "drain"],
	"pair": ["speed_percent", "gap"],
	"stomp": ["ticks"],
}
const ENTRIES := ["main", "any", "window"]
## The capability codes a wave preview can report (CombatData.capabilities), each with copy
## capability.<code> in every locale. A new route, ability or trait needs its code here and
## its copy, or validation fails: no enemy may reach a preview without a description.
const CAPABILITIES := [
	"shortest_route",
	"smart_route",
	"smart_route_armor",
	"climbs_walls",
	"flying",
	"armor",
	"ability_sprint",
	"ability_split",
	"ability_disarm",
	"ability_shield_wall",
	"ability_burrow",
	"ability_settle_in",
	"ability_pair",
	"ability_stomp",
	"steals_fish",
	"splits_on_defeat",
	"no_reward",
	"fragment",
	"stage_cycle",
	"stage_noise",
	"stage_suck_trap",
	"stage_command",
	"stage_immune",
]
const ON_ENTER := {
	"damage_area": ["base", "per_level", "radius", "recharge"],
	"distract": ["per_level", "recharge"],
	"fling": ["tiles", "recharge", "recharge_step"],
	"chew": ["ticks"],
	"nudge": [],
	"scare": ["ticks"],
	"scratch": ["ticks", "damage"],
	"stun_area": ["radius", "ticks", "recharge"]
}
const OUTPUT_EFFECTS := ["consumable", "stock", "craft", "recruit", "lookout"]
## Instant consumable effects: their integer fields, and (INSTANT_EFFECT_ERRORS) the error codes
## they name.
const INSTANT_EFFECTS := {
	"restore_comfort": ["to"], "distract_boss": ["ticks", "stamina"], "build_tile": []
}
const INSTANT_EFFECT_ERRORS := {"distract_boss": ["no_target", "busy"]}
## Boss specialist tricks (SPECIALISTS in economy.gd): integer fields, then boolean ones.
const TRICKS := {
	"knockback": {"int": ["tiles"], "bool": []},
	"splash": {"int": ["percent", "min", "radius"], "bool": []},
	"reach": {"int": [], "bool": ["burrowed", "flying"]},
}
const MODIFIER_OPS := ["set", "add", "mul_percent"]
const MODIFIER_SCOPES := ["global", "floor", "element", "enemy"]
const RULESET_FIELDS := {
	"mode": TYPE_STRING,
	"label": TYPE_STRING,
	"final_wave": TYPE_INT,
	"records_final_wave": TYPE_BOOL,
	"difficulty_slowdown_from": TYPE_INT,
	"budget_percent": TYPE_INT,
	"fresh_floor_budget_percent": TYPE_INT,
	"roster": TYPE_ARRAY,
	"encounters": TYPE_DICTIONARY,
	"catalog_excludes": TYPE_ARRAY,
	"grouped_raids": TYPE_BOOL,
	"combat_injuries": TYPE_BOOL,
	"mob_abilities": TYPE_BOOL,
	"storage_upgrades": TYPE_BOOL,
	"reservations_lapse": TYPE_BOOL,
	"comfort_milestones": TYPE_BOOL,
	"boss_specialists": TYPE_BOOL,
	"food_buffs": TYPE_BOOL,
	"laser_pointer": TYPE_BOOL,
	"pack_up": TYPE_BOOL,
	"buff_stacking": TYPE_BOOL,
	"consumable_cap": TYPE_BOOL,
	"demolish_refunds_upgrades": TYPE_BOOL,
	"toy_weapons": TYPE_BOOL,
	"platforms": TYPE_BOOL,
	"breeds": TYPE_BOOL,
	"floor_traits": TYPE_BOOL,
	"replay_ignores_boss_immunity": TYPE_BOOL,
	"challenges": TYPE_DICTIONARY,
	"prestige": TYPE_BOOL,
	"starting_kit": TYPE_DICTIONARY,
}
const KIT_FIELDS := {
	"fish": TYPE_INT,
	"kittens": TYPE_INT,
	"inventory": TYPE_DICTIONARY,
	"random_extra": TYPE_ARRAY,
	"stations": TYPE_ARRAY,
}

## Content hashes of earlier definitions whose records replay exactly as under the current
## ones, mapped to the content hash they are equivalent to. A refactor that only reshapes the
## definitions lists the hash it replaced here, so saves made just before it still verify.
## An entry only applies while the current hash is the one it names: once the definitions
## change again, such records load unverified like any other.
const EQUIVALENT_HASHES := {
	# Encounter actors and the modifier pipeline: same numbers in a new layout.
	"c3e19b9a40d2bae6f7676c6e390a9bd200d8cf7c64e63dbf086ef7909482d50d":
	"2c2711617f406852543614847ff667fb656b1de899b361a11d67e80e95e33cb7",
}

static var _hash := ""


## SHA-256 over the canonical sorted-key JSON of every definitions constant.
## Values, not source bytes, so comments and formatting never change it.
static func content_hash() -> String:
	if _hash.is_empty():
		_hash = JSON.stringify(tables(), "", true).sha256_text()
	return _hash


static func tables() -> Dictionary:
	return {
		"combat": _constants(CombatData),
		"economy": _constants(EconomyData),
		"rulesets": _constants(Rulesets),
		"tower": _constants(TowerData),
		"actors": _constants(ActorData)
	}


## True when a record made under definitions with this content hash replays exactly as under
## the current ones: the same hash, or an earlier one listed in EQUIVALENT_HASHES.
static func verifies(digest: Variant) -> bool:
	return (
		digest is String
		and (digest == content_hash() or EQUIVALENT_HASHES.get(digest) == content_hash())
	)


static func _constants(script: Script) -> Dictionary:
	var result := {}
	var constants := script.get_script_constant_map()
	for name: StringName in constants:
		var value: Variant = constants[name]
		# Preloaded scripts are references, not tuning values.
		if not value is Script:
			result[String(name)] = value
	return result


## Every missing field, unknown value or dangling reference in the definitions, or none.
## Pass edited copies of the tables to check a variant; the defaults are the shipping ones.
static func validation_errors(definitions: Dictionary = {}) -> Array[String]:
	var enemies: Dictionary = definitions.get("enemies", CombatData.ENEMIES)
	var weapons: Dictionary = definitions.get("weapons", CombatData.WEAPONS)
	var prices: Dictionary = definitions.get("prices", EconomyData.PRICES)
	var elements: Dictionary = definitions.get("elements", EconomyData.ELEMENTS)
	var outputs: Dictionary = definitions.get("outputs", EconomyData.OUTPUTS)
	var consumables: Dictionary = definitions.get("consumables", EconomyData.CONSUMABLES)
	var actors: Dictionary = definitions.get("actors", ActorData.ACTORS)
	var rulesets: Dictionary = definitions.get("rulesets", Rulesets.RULESETS)
	var errors: Array[String] = []
	for kind: String in enemies:
		var enemy: Dictionary = enemies[kind]
		for field: String in ["name", "hp", "stride", "leak", "route", "entries"]:
			if not enemy.has(field):
				errors.append("enemy %s: missing %s" % [kind, field])
		if not ROUTES.has(enemy.get("route")):
			errors.append("enemy %s: route must be one of %s" % [kind, ROUTES])
		if not ENTRIES.has(enemy.get("entries")):
			errors.append("enemy %s: entries must be one of %s" % [kind, ENTRIES])
		if enemy.has("steals_fish") and not _is_positive_int(enemy.steals_fish):
			errors.append("enemy %s: steals_fish must be a positive integer" % kind)
		if enemy.has("armor"):
			var armor: Dictionary = enemy.armor
			if not armor.get("rookie_penalty") is int:
				errors.append("enemy %s: armor needs an integer rookie_penalty" % kind)
		var abilities: Dictionary = enemy.get("ability", {})
		if abilities.size() > 1:
			errors.append("enemy %s: one signature ability per mob" % kind)
		for ability: String in abilities:
			if not ABILITIES.has(ability):
				errors.append("enemy %s: unknown ability %s" % [kind, ability])
				continue
			var ability_rule: Dictionary = abilities[ability]
			for field: String in ABILITIES[ability]:
				if not _is_positive_int(ability_rule.get(field)):
					errors.append(
						"enemy %s: %s needs a positive integer %s" % [kind, ability, field]
					)
			if ability == "split":
				var split_rule: Dictionary = abilities.split
				if not enemies.has(split_rule.get("kind")) or not split_rule.get("event") is String:
					errors.append("enemy %s: split needs a known kind and an event" % kind)
			if ability == "disarm":
				var disarm_rule: Dictionary = abilities.disarm
				if not disarm_rule.get("kinds") is Array:
					errors.append("enemy %s: disarm needs a kinds list" % kind)
		# Check with abilities on and off: every ruleset shows one or the other.
		for abilities_on: bool in [true, false]:
			var codes := CombatData.capabilities_of(enemy, abilities_on)
			if codes.is_empty():
				errors.append("enemy %s: the wave preview has no capability to describe it" % kind)
			for code: String in codes:
				if not CAPABILITIES.has(code):
					errors.append(
						"enemy %s: capability %s has no copy listed in CAPABILITIES" % [kind, code]
					)
		if enemy.has("on_death"):
			var on_death: Dictionary = enemy.on_death
			var split: Dictionary = on_death.get("split", {})
			if (
				not enemies.has(split.get("kind"))
				or not _is_positive_int(split.get("count", 0))
				or not split.get("event") is String
			):
				errors.append(
					(
						"enemy %s: on_death.split needs a known kind, a positive count and an event"
						% kind
					)
				)
	var fillers := enemies.keys().filter(
		func(kind: String) -> bool:
			var traits: Dictionary = enemies[kind]
			return traits.get("budget_filler", false)
	)
	var filler_costed := false
	if fillers.size() == 1:
		var filler: Dictionary = enemies[fillers[0]]
		filler_costed = filler.has("cost")
	if fillers.size() != 1 or not filler_costed:
		errors.append("exactly one enemy with a cost must be the budget_filler")
	if prices.keys() != elements.keys():
		errors.append("elements must list exactly the priced kinds, in PRICES order")
	for kind: String in weapons:
		var weapon_element: Dictionary = elements.get(kind, {})
		var weapon_tags: Array = weapon_element.get("tags", [])
		if not weapon_tags.has("weapon"):
			errors.append("weapon %s: its element must carry the weapon tag" % kind)
	var first_offers := 0
	for kind: String in elements:
		var element: Dictionary = elements[kind]
		var tags: Array = element.get("tags", [])
		if tags.has("weapon") and not weapons.has(kind):
			errors.append("element %s: tagged weapon but has no weapon profile" % kind)
		if tags.has("first_offer"):
			first_offers += 1
			if not tags.has("weapon"):
				errors.append("element %s: first offers must be weapons" % kind)
		if element.get("manned", false) and not weapons.has(kind) and not element.has("holds"):
			errors.append("element %s: only weapons and holders can be manned" % kind)
		if (
			element.get("vacuum_suckable", false)
			and (element.get("manned", false) or element.has("station") or tags.has("weapon"))
		):
			errors.append("element %s: only unmanned traps and structures are suckable" % kind)
		if element.has("holds"):
			var holds: Dictionary = element.holds
			for field: String in ["capacity", "damage", "interval"]:
				if not _is_positive_int(holds.get(field)):
					errors.append("element %s: holds.%s must be a positive integer" % [kind, field])
			if not element.get("manned", false):
				errors.append("element %s: holders need a crew" % kind)
		for field: String in ["route_cost", "route_threat"]:
			if not element.has(field):
				continue
			var route_rule: Dictionary = element[field]
			if not (route_rule.get("base") is int and route_rule.get("per_level") is int):
				errors.append("element %s: %s needs integer base and per_level" % [kind, field])
		if element.has("tile_speed"):
			var tile_speed: Dictionary = element.tile_speed
			for field: String in ["base", "per_level", "min"]:
				if not tile_speed.get(field) is int:
					errors.append("element %s: tile_speed needs integer %s" % [kind, field])
		var on_enter: Array = element.get("on_enter", [])
		for effect: Dictionary in on_enter:
			if not ON_ENTER.has(effect.get("effect")):
				errors.append(
					"element %s: unknown on_enter effect %s" % [kind, effect.get("effect")]
				)
				continue
			for field: String in ON_ENTER[effect.effect]:
				if not effect.get(field) is int:
					errors.append("element %s: %s needs integer %s" % [kind, effect.effect, field])
		if element.has("injury_ward"):
			var ward: Variant = element.injury_ward
			var radius: Variant = null
			if ward is Dictionary:
				var ward_fields: Dictionary = ward
				radius = ward_fields.get("radius")
			if not radius is int:
				errors.append("element %s: injury_ward needs an integer radius" % kind)
		if element.get("boss_contact_triggers", false) and on_enter.is_empty():
			errors.append("element %s: boss_contact_triggers needs on_enter effects" % kind)
		if element.has("blocks_path") and (element.has("route_cost") or element.has("on_enter")):
			errors.append("element %s: a blocking element cannot be entered" % kind)
		if element.has("station"):
			var station: Dictionary = element.station
			if not station.get("interval") is int:
				errors.append("element %s: station needs an integer interval" % kind)
			if station.get("ward", false):
				if station.get("output") != "":
					errors.append("element %s: a ward station produces nothing" % kind)
			elif not outputs.has(station.get("output")):
				errors.append(
					"element %s: unknown station output %s" % [kind, station.get("output")]
				)
			var training: Dictionary = station.get("training", {})
			if not training.is_empty():
				if (
					not _is_positive_int(training.get("level"))
					or not _is_positive_int(training.get("every"))
				):
					errors.append(
						"element %s: station training needs a positive level and every" % kind
					)
				if training.has("requires") and RULESET_FIELDS.get(training.requires) != TYPE_BOOL:
					errors.append(
						(
							"element %s: station training requires unknown ruleset flag %s"
							% [kind, training.requires]
						)
					)
			for bonus: Dictionary in station.get("bonus", []):
				var served: Array = bonus.get("rotation", [bonus.get("output")])
				var every: int = bonus.get("every", 0)
				if (
					every <= 0
					or bonus.has("output") == bonus.has("rotation")
					or served.is_empty()
					or not served.all(func(output: Variant) -> bool: return outputs.has(output))
				):
					(
						errors
						. append(
							(
								"element %s: station bonus needs a positive every and a known output or rotation"
								% kind
							)
						)
					)
				if bonus.has("requires") and RULESET_FIELDS.get(bonus.requires) != TYPE_BOOL:
					errors.append(
						(
							"element %s: station bonus requires unknown ruleset flag %s"
							% [kind, bonus.requires]
						)
					)
	if first_offers == 0:
		errors.append("at least one element must carry the first_offer tag")
	for output: String in outputs:
		var output_def: Dictionary = outputs[output]
		var effect: Variant = output_def.get("effect")
		if not OUTPUT_EFFECTS.has(effect):
			errors.append("output %s: unknown effect %s" % [output, effect])
		if effect == "craft" and not prices.has(output):
			errors.append("output %s: crafted outputs must be elements" % output)
		if effect == "consumable" and not (consumables.has(output) or output == "relocate"):
			errors.append("output %s: consumable outputs must be a consumable stock" % output)
	for consumable: String in consumables:
		var item: Dictionary = consumables[consumable]
		if item.has("requires") and RULESET_FIELDS.get(item.requires) != TYPE_BOOL:
			errors.append(
				"consumable %s: requires unknown ruleset flag %s" % [consumable, item.requires]
			)
		var item_phases: Array = []
		var has_phases: bool = item.get("phases") is Array
		if has_phases:
			item_phases = item.phases
		if not has_phases or item_phases.is_empty():
			errors.append("consumable %s: needs the phases it can be used in" % consumable)
		var timed: Array = item.get("effects", [])
		var instant: Array = item.get("instant", [])
		if timed.is_empty() == instant.is_empty():
			errors.append(
				"consumable %s: needs either timed effects or an instant effect" % consumable
			)
		for effect: Dictionary in timed:
			_validate_modifier("consumable %s" % consumable, effect, errors)
			if not _is_positive_int(EconomyData.BUFF_DURATION.get(consumable)):
				errors.append(
					"consumable %s: timed effects need a positive BUFF_DURATION" % consumable
				)
		for effect: Dictionary in instant:
			if not INSTANT_EFFECTS.has(effect.get("effect")):
				errors.append(
					"consumable %s: unknown instant effect %s" % [consumable, effect.get("effect")]
				)
				continue
			for field: String in INSTANT_EFFECTS[effect.effect]:
				if not effect.get(field) is int:
					errors.append(
						"consumable %s: %s needs integer %s" % [consumable, effect.effect, field]
					)
			for field: String in INSTANT_EFFECT_ERRORS.get(effect.effect, []):
				if not effect.get(field) is String or str(effect.get(field)).is_empty():
					errors.append(
						(
							"consumable %s: %s needs an error code %s"
							% [consumable, effect.effect, field]
						)
					)
	for trait_name: String in EconomyData.CREW_TRAITS:
		var crew_trait: Dictionary = EconomyData.CREW_TRAITS[trait_name]
		if crew_trait.has("xp_at_least") and not crew_trait.xp_at_least is int:
			errors.append("crew trait %s: xp_at_least must be an integer" % trait_name)
		for effect: Dictionary in crew_trait.get("effects", []):
			_validate_modifier("crew trait %s" % trait_name, effect, errors)
	var specialists: Dictionary = definitions.get("specialists", EconomyData.SPECIALISTS)
	for kind: String in specialists:
		var specialist: Dictionary = specialists[kind]
		var trick: Variant = TRICKS.get(specialist.get("trick"))
		if trick == null:
			errors.append("specialist %s: trick must be one of %s" % [kind, TRICKS.keys()])
			continue
		var trick_fields: Dictionary = trick
		for field: String in trick_fields.int:
			if not _is_positive_int(specialist.get(field)):
				errors.append(
					(
						"specialist %s: %s needs a positive integer %s"
						% [kind, specialist.trick, field]
					)
				)
		for field: String in trick_fields.bool:
			if not specialist.get(field) is bool:
				errors.append(
					"specialist %s: %s needs a boolean %s" % [kind, specialist.trick, field]
				)
	_validate_actors(actors, enemies, consumables, errors, specialists)
	for rules_id: String in rulesets:
		var ruleset: Dictionary = rulesets[rules_id]
		_validate_ruleset(rules_id, ruleset, enemies, prices, elements, actors, errors)
	return errors


## True for an int above zero; anything else (floats, strings, null) is not one.
static func _is_positive_int(value: Variant) -> bool:
	return value is int and value > 0


## The actor an encounter or challenge entry names: the entry itself, or its "actor" field.
static func _actor_ref(entry: Variant) -> Variant:
	if entry is Dictionary:
		var fields: Dictionary = entry
		return fields.get("actor")
	return entry


static func _validate_ruleset(
	rules_id: String,
	ruleset: Dictionary,
	enemies: Dictionary,
	prices: Dictionary,
	elements: Dictionary,
	actors: Dictionary,
	errors: Array[String],
) -> void:
	for field: String in RULESET_FIELDS:
		if typeof(ruleset.get(field)) != RULESET_FIELDS[field]:
			errors.append("ruleset %s: %s is missing or has the wrong type" % [rules_id, field])
	if not errors.is_empty():
		var last_error: String = errors.back()
		if last_error.begins_with("ruleset %s" % rules_id):
			return
	for entry: Dictionary in ruleset.roster:
		var roster_enemy: Dictionary = enemies.get(entry.get("kind"), {})
		if not roster_enemy.has("cost") or not entry.get("from") is int:
			errors.append(
				"ruleset %s: roster entries need an enemy with a cost and a first wave" % rules_id
			)
	var excludes: Array = ruleset.catalog_excludes
	for kind: Variant in excludes:
		if not prices.has(kind):
			errors.append("ruleset %s: excludes unknown element %s" % [rules_id, kind])
	var first_pool := 0
	for kind: String in prices:
		var pool_element: Dictionary = elements.get(kind, {})
		var pool_tags: Array = pool_element.get("tags", [])
		if not excludes.has(kind) and pool_tags.has("first_offer"):
			first_pool += 1
	if first_pool == 0:
		errors.append("ruleset %s: sells no first_offer element" % rules_id)
	var challengers := {}
	for tier: Variant in ruleset.challenges:
		var entry: Variant = ruleset.challenges[tier]
		if not tier is int or tier < 1 or not entry is Dictionary:
			errors.append("ruleset %s: challenges must be keyed by floor tiers from 1" % rules_id)
			continue
		var challenge: Dictionary = entry
		var actor_id: Variant = _actor_ref(challenge.get("actor"))
		var challenger: Dictionary = actors.get(actor_id, {})
		if challenger.get("module") != "champion" or challengers.has(actor_id):
			errors.append(
				(
					"ruleset %s: the tier %d challenge must be a champion actor of its own"
					% [rules_id, tier]
				)
			)
		challengers[actor_id] = true
		if not challenge.get("treats_required") is int:
			errors.append(
				"ruleset %s: the tier %d challenge needs integer treats_required" % [rules_id, tier]
			)
	for wave: Variant in ruleset.encounters:
		var known: bool = wave is String and wave == "final"
		if not known and not (wave is int and wave >= 1 and wave <= ruleset.final_wave):
			(
				errors
				. append(
					(
						"ruleset %s: encounter waves must be wave numbers up to the final wave, or final"
						% rules_id
					)
				)
			)
		var encounter: Variant = ruleset.encounters[wave]
		if not encounter is Dictionary:
			errors.append("ruleset %s: each encounter needs regular and actors" % rules_id)
			continue
		var round_rules: Dictionary = encounter
		if not round_rules.get("regular") is bool or not round_rules.get("actors") is Array:
			errors.append("ruleset %s: each encounter needs regular and actors" % rules_id)
			continue
		var round_actors: Array = round_rules.actors
		for entry: Variant in round_actors:
			var actor_id: Variant = _actor_ref(entry)
			if not actors.has(actor_id):
				errors.append("ruleset %s: encounter names unknown actor %s" % [rules_id, actor_id])
	var kit: Dictionary = ruleset.starting_kit
	for field: String in KIT_FIELDS:
		if typeof(kit.get(field)) != KIT_FIELDS[field]:
			errors.append(
				"ruleset %s: starting_kit.%s is missing or has the wrong type" % [rules_id, field]
			)
			return
	var kit_inventory: Dictionary = kit.inventory
	var kit_random: Array = kit.random_extra
	var extra_inventory: Dictionary = kit.get("extra_inventory", {})
	var stocked: Array = kit_inventory.keys() + kit_random + extra_inventory.keys()
	for kind: Variant in stocked:
		if not prices.has(kind):
			errors.append("ruleset %s: starting kit holds unknown element %s" % [rules_id, kind])
	for kind: Variant in kit.stations:
		var station_element: Dictionary = elements.get(kind, {})
		if not station_element.has("station"):
			errors.append("ruleset %s: starting station %s is not a station" % [rules_id, kind])


static func _validate_modifier(owner: String, effect: Dictionary, errors: Array[String]) -> void:
	if (
		not effect.get("stat") is String
		or not MODIFIER_OPS.has(effect.get("op"))
		or not effect.get("value") is int
	):
		errors.append(
			"%s: a modifier needs a stat, an op in %s and an integer value" % [owner, MODIFIER_OPS]
		)
	if effect.has("scope") and not MODIFIER_SCOPES.has(effect.scope):
		errors.append("%s: modifier scope must be one of %s" % [owner, MODIFIER_SCOPES])


## Every event an actor names (fields ending in _event or _events, and stage events) must be a
## shared code (sim/event.gd) or one it declares itself.
static func _validate_actor_events(
	actor_id: String, actor: Dictionary, declared: Dictionary, errors: Array[String]
) -> void:
	var named: Array = []
	for field: String in actor:
		if field.ends_with("_event"):
			named.append(actor[field])
		elif field.ends_with("_events"):
			var listed: Array = actor[field]
			named.append_array(listed)
	if actor.has("stage_event_prefix"):
		for stage: Dictionary in actor.get("stages", []):
			named.append(str(actor.stage_event_prefix) + str(stage.get("name")))
	for stage: Dictionary in actor.get("stages", []):
		var stage_effects: Array = stage.get("effects", [])
		for effect: Dictionary in stage_effects:
			var event_fields: Array = ActorData.STAGE_EFFECT_EVENTS.get(effect.get("effect"), [])
			for field: String in event_fields:
				named.append(effect.get(field))
	for code: Variant in named:
		if not code is String or not (Event.SCHEMA.has(code) or declared.get(code) == actor_id):
			errors.append(
				"actor %s: event %s is neither shared nor declared in its events" % [actor_id, code]
			)


static func _validate_actors(
	actors: Dictionary,
	enemies: Dictionary,
	consumables: Dictionary,
	errors: Array[String],
	specialists: Dictionary = EconomyData.SPECIALISTS
) -> void:
	var bodies := {}
	# Event codes an actor declares belong to it alone.
	var declared := {}
	for actor_id: String in actors:
		var actor_def: Dictionary = actors[actor_id]
		var actor_events: Dictionary = actor_def.get("events", {})
		for code: Variant in actor_events:
			if (
				not code is String
				or Event.SCHEMA.has(code)
				or declared.has(code)
				or not actor_events[code] is Array
			):
				errors.append(
					"actor %s: event %s must be a new code with a list of fields" % [actor_id, code]
				)
			declared[code] = actor_id
	for actor_id: String in actors:
		var actor: Dictionary = actors[actor_id]
		if not ActorData.MODULES.has(actor.get("module")):
			errors.append("actor %s: module must be one of %s" % [actor_id, ActorData.MODULES])
			continue
		if actor.has("body"):
			if not actor.body is String or bodies.has(actor.body) or enemies.has(actor.body):
				errors.append(
					"actor %s: body must be a kind no other actor or enemy uses" % actor_id
				)
			bodies[actor.body] = true
			if not _is_positive_int(actor.get("stamina")):
				errors.append("actor %s: a body needs a positive stamina" % actor_id)
		_validate_actor_events(actor_id, actor, declared, errors)
		if actor.has("reward_specialist") and not specialists.has(actor.reward_specialist):
			errors.append("actor %s: reward_specialist must name a specialist" % actor_id)
		var immune: Array = actor.get("immune_consumables", [])
		for kind: Variant in immune:
			var immune_item: Dictionary = consumables.get(kind, {})
			if not immune_item.has("effects"):
				errors.append(
					(
						"actor %s: immunity names consumable %s, which grants no effects"
						% [actor_id, kind]
					)
				)
		var distractions: Array = actor.get("distracted_by", [])
		for kind: Variant in distractions:
			var distraction_item: Dictionary = consumables.get(kind, {})
			var distraction_instants: Array = distraction_item.get("instant", [])
			var distracts: bool = distraction_instants.any(
				func(effect: Dictionary) -> bool: return effect.get("effect") == "distract_boss"
			)
			if not distracts or actor.module != "climb" or not actor.has("body"):
				(
					errors
					. append(
						(
							"actor %s: distracted_by names %s, which needs a distract_boss consumable and a climb body"
							% [actor_id, kind]
						)
					)
				)
			elif (
				not actor.get("distraction_started_event") is String
				or not actor.get("distraction_ended_event") is String
			):
				(
					errors
					. append(
						(
							"actor %s: distracted_by needs distraction_started_event and distraction_ended_event"
							% actor_id
						)
					)
				)
		match actor.module:
			"climb":
				for field: String in ["floor_ticks", "slot_contact_divisor"]:
					if not _is_positive_int(actor.get(field)):
						errors.append(
							"actor %s: climb needs a positive integer %s" % [actor_id, field]
						)
				var nap: Dictionary = actor.get("nap", {})
				var contact: Dictionary = actor.get("contact", {})
				if not nap.get("interval") is int or not contact.get("load") is int:
					errors.append("actor %s: climb needs nap and contact rules" % actor_id)
			"stages":
				var names: Array = []
				var stage_list: Array = actor.get("stages", [])
				for stage: Dictionary in stage_list:
					names.append(stage.get("name"))
				if names.is_empty():
					errors.append("actor %s: stages needs at least one stage" % actor_id)
				for stage: Dictionary in stage_list:
					if not stage.get("name") is String or not stage.get("ticks") is int:
						errors.append(
							"actor %s: each stage needs a name and integer ticks" % actor_id
						)
					for link: String in ["next", "when_exhausted"]:
						if stage.has(link) and not names.has(stage[link]):
							errors.append(
								(
									"actor %s: stage %s leads to unknown stage %s"
									% [actor_id, stage.get("name"), stage[link]]
								)
							)
					var stage_commands: Dictionary = stage.get("commands", {})
					var command_errors: Dictionary = actor.get("command_errors", {})
					for command: String in stage_commands:
						if (
							not names.has(stage_commands[command])
							or not command_errors.has(command)
						):
							errors.append(
								(
									"actor %s: command %s needs a known stage and an error code"
									% [actor_id, command]
								)
							)
					var stage_effects: Array = stage.get("effects", [])
					for effect: Dictionary in stage_effects:
						if not ActorData.STAGE_EFFECTS.has(effect.get("effect")):
							errors.append(
								(
									"actor %s: unknown stage effect %s"
									% [actor_id, effect.get("effect")]
								)
							)
							continue
						for field: String in ActorData.STAGE_EFFECTS[effect.effect]:
							if not _is_positive_int(effect.get(field)):
								errors.append(
									(
										"actor %s: %s needs a positive integer %s"
										% [actor_id, effect.effect, field]
									)
								)
						if effect.get("effect") == "noise":
							_validate_modifier("actor %s noise" % actor_id, effect, errors)
							if not _is_positive_int(stage.get("ticks")):
								errors.append("actor %s: noise needs a stage with ticks" % actor_id)
			"champion":
				if not enemies.has(actor.get("enemy")):
					errors.append("actor %s: champion needs a known enemy" % actor_id)
				for field: String in ["spawn_tick", "reward_fish"]:
					if not actor.get(field) is int:
						errors.append("actor %s: champion needs integer %s" % [actor_id, field])
				var refusals: Variant = actor.get("challenge_errors")
				var refusals_ok := false
				if refusals is Dictionary:
					var refusal_codes: Dictionary = refusals
					refusals_ok = (
						refusal_codes.get("unavailable") is String
						and refusal_codes.get("taken") is String
					)
				if not actor.get("challenge_event") is String or not refusals_ok:
					(
						errors
						. append(
							(
								"actor %s: champion needs a challenge_event and unavailable and taken challenge_errors"
								% actor_id
							)
						)
					)
				if actor.has("ram"):
					var ram: Dictionary = actor.ram
					if (
						not _is_positive_int(ram.get("every"))
						or not actor.get("ram_event") is String
					):
						errors.append(
							"actor %s: ram needs a positive every and a ram_event" % actor_id
						)
				for field: String in ["escort", "hatch"]:
					if not actor.has(field):
						continue
					var spawned: Dictionary = {}
					if actor[field] is Dictionary:
						spawned = actor[field]
					var size: Variant = spawned.get("count" if field == "escort" else "every")
					if (
						not actor[field] is Dictionary
						or not enemies.has(spawned.get("kind"))
						or not _is_positive_int(size)
					):
						errors.append(
							(
								"actor %s: %s needs a known kind and a positive %s"
								% [actor_id, field, "count" if field == "escort" else "every"]
							)
						)
				if actor.has("hatch") and not actor.get("hatch_event") is String:
					errors.append("actor %s: hatch needs a hatch_event" % actor_id)
