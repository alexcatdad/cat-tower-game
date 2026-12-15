extends RefCounted
## One campaign's rules, resolved once from a rules id (see definitions/rulesets.gd).
##
## The simulation reads these fields instead of comparing rules ids or mode tags.

const Ruleset = preload("res://sim/ruleset.gd")
const Rulesets = preload("res://definitions/rulesets.gd")
const Content = preload("res://definitions/content.gd")
const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const ActorData = preload("res://definitions/actors.gd")

static var _cache: Dictionary[String, Ruleset] = {}
static var _validated := false
const PLAIN_ENCOUNTER := {"regular": true, "actors": []}

var id: String
var mode: String
var label: String
var final_wave: int
var records_final_wave: bool
var difficulty_slowdown_from: int
## Every regular wave's enemy budget, in percent of the base formula.
var budget_percent: int
## A regular wave's enemy budget, in percent, on the first wave of each floor after the first.
var fresh_floor_budget_percent: int
## Enemies a regular wave draws from, as {kind, from, debut?}. Draws go by kind, not position.
var roster: Array
## Waves that are not plain regular waves: wave number (or "final") to {regular, actors}.
## Read it through encounter().
var encounters: Dictionary
var catalog_excludes: Array
var grouped_raids: bool
var combat_injuries: bool
var mob_abilities: bool
var storage_upgrades: bool
var reservations_lapse: bool
var comfort_milestones: bool
## Beating a boss recruits the specialist its actor names (reward_specialist).
var boss_specialists: bool
## The Kitchen serves sushi food buffs. Definitions name it under requires.
var food_buffs: bool
## The Toy Workshop serves the laser pointer, which distracts Chonkinator. Definitions name it
## under requires.
var laser_pointer: bool
## The Conclave command pack_up stores a dormant floor's weapon or trap, keeping its level.
var pack_up: bool
## A consumable with max_stacks stacks its effect when used while it runs.
var buff_stacking: bool
## No consumable stock holds more than EconomyData.CONSUMABLE_CAP; the excess becomes fish.
var consumable_cap: bool
## Demolishing refunds a share of the fish an item cost, upgrades included, and its upgrade scrap.
var demolish_refunds_upgrades: bool
## The Toy Workshop delivers finished weapons (definitions/economy.gd TOY_WEAPONS). Definitions
## name it under requires.
var toy_weapons: bool
## The Cardboard Workshop serves the platform, which makes an unbuildable interior cell
## buildable. Definitions name it under requires.
var platforms: bool
## Regular recruits roll a kitten breed (definitions/economy.gd BREEDS).
var breeds: bool
## Floors offered after the first roll a trait (definitions/tower.gd FLOOR_TRAITS).
var floor_traits: bool
## Weapons block their tile like walls (Board.blocks); traps stay walk-over.
var weapons_block_path: bool
var entrance_guard: int
## Floors are layouts of the library, not generated (definitions/rulesets.gd layout_floors).
var layout_floors: bool
## The tower is told top-down: the live level is the lowest one, and a climbing boss starts
## there and climbs through the conquered levels above it (definitions/rulesets.gd descending).
var descending: bool
## The shop's price for path blockers (wall, bunker), in percent of their listed price: blocking a
## whole lane branch is meant to be expensive. The toy gate counts too; the pillow wall never
## seals and stays cheap.
var blocker_price_percent: int
var replay_ignores_boss_immunity: bool
## The optional boss challenges by floor tier, each {actor, treats_required}, or empty.
var challenges: Dictionary
var prestige: bool
var starting_kit: Dictionary
var _encounter_cache: Dictionary = {}
var _last_key := -1
var _last_encounter: Dictionary = {}
var _challenge_actors: Dictionary = {}


## The ruleset for a rules id. Unknown ids get the standard campaign's rules, as they always did.
static func resolve(rules_id: String) -> Ruleset:
	if not _validated:
		_validated = true
		for problem in Content.validation_errors():
			push_error("Invalid definitions: " + problem)
	if _cache.has(rules_id):
		return _cache[rules_id]
	var ruleset := Ruleset.new()
	var fields: Dictionary = Rulesets.RULESETS.get(rules_id, Rulesets.RULESETS[Rulesets.STANDARD])
	ruleset.id = rules_id
	for key: String in fields:
		ruleset.set(key, fields[key])
	_cache[rules_id] = ruleset
	return ruleset


static func standard() -> Ruleset:
	return resolve(Rulesets.STANDARD)


static func is_known(rules_id: Variant) -> bool:
	return rules_id is String and Rulesets.RULESETS.has(rules_id)


## The ruleset whose persisted tags match a saved state dictionary, for callers without a rules id.
static func infer(state: Dictionary) -> Ruleset:
	for rules_id: String in Rulesets.RULESETS:
		var fields: Dictionary = Rulesets.RULESETS[rules_id]
		if (
			fields.mode == state.get("mode", "")
			and fields.records_final_wave == state.has("final_wave")
			and (
				(fields.storage_upgrades or fields.reservations_lapse or fields.comfort_milestones)
				== state.has("storage_upgrades")
			)
		):
			return resolve(rules_id)
	return standard()


## A copy of this ruleset with some fields replaced, for tools and fixtures that probe variants.
func with(overrides: Dictionary) -> Ruleset:
	var variant := Ruleset.new()
	for property: Dictionary in get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var property_name: StringName = property.name
			variant.set(property_name, get(property_name))
	for key: String in overrides:
		variant.set(key, overrides[key])
	variant._encounter_cache = {}
	variant._last_key = -1
	variant._challenge_actors = {}
	return variant


## True when this ruleset adds the state that post-v0.1 economy rules keep.
func keeps_current_rules_state() -> bool:
	return storage_upgrades or reservations_lapse or comfort_milestones


## The encounter of a wave: {regular: bool, actors: Array[Dictionary]}, where each actor is
## its definition from definitions/actors.gd with this ruleset's overrides and its "id".
## last_wave is the run's final wave, which "final" encounters follow.
func encounter(wave: int, last_wave: int, generation: int = 0) -> Dictionary:
	var cache_key := wave * 1_000_000 + last_wave + generation * 1_000_000_000
	# Every tick asks for the same wave's encounter.
	if cache_key == _last_key:
		return _last_encounter
	var cached: Variant = _encounter_cache.get(cache_key)
	if cached != null:
		_last_key = cache_key
		_last_encounter = cached
		return cached
	var key: Variant = (
		wave
		if encounters.has(wave)
		else "final" if wave == last_wave and encounters.has("final") else null
	)
	if key == null:
		_encounter_cache[cache_key] = PLAIN_ENCOUNTER
		return PLAIN_ENCOUNTER
	var spec: Dictionary = encounters[key]
	var actors: Array[Dictionary] = []
	for entry: Variant in spec.actors:
		var definition := actor(entry)
		if generation > 0 and definition.has("body") and definition.has("stamina"):
			# Human prestige: sturdier bosses (sim/remix.gd).
			var stamina: int = definition.stamina
			@warning_ignore("integer_division")
			definition["stamina"] = (
				stamina * (100 + CombatData.prestige_boss_percent(generation)) / 100
			)
		actors.append(definition)
	var result := {"regular": spec.regular, "actors": actors}
	_encounter_cache[cache_key] = result
	return result


## An actor's definition from an encounter entry: an actor id, or {"actor": id, overrides}.
static func actor(entry: Variant) -> Dictionary:
	var actor_id: String = entry.actor if entry is Dictionary else entry
	var base: Dictionary = ActorData.ACTORS[actor_id]
	var definition: Dictionary = base.duplicate()
	definition["id"] = actor_id
	if entry is Dictionary:
		for field: String in entry:
			if field != "actor":
				definition[field] = entry[field]
	return definition


## The champion actors of this ruleset's challenges, by actor id, in tier order. Each has
## its challenge's tier and treats_required next to its definition.
func challenge_actors() -> Dictionary:
	if _challenge_actors.is_empty() and not challenges.is_empty():
		var tiers := challenges.keys()
		tiers.sort()
		for tier: int in tiers:
			var definition := actor(challenges[tier].actor)
			definition["tier"] = tier
			definition["treats_required"] = challenges[tier].treats_required
			_challenge_actors[definition.id] = definition
	return _challenge_actors


## The actor a challenge with this actor id adds to its wave, or an empty one.
func challenge_actor(actor_id: String) -> Dictionary:
	return challenge_actors().get(actor_id, {})


## True when kind is the champion of one of this ruleset's challenges (the Great Dustball's
## fragments count for its challenge).
func is_dustball(kind: String) -> bool:
	for definition: Dictionary in challenge_actors().values():
		if definition.enemy == kind:
			return true
	return false


## True when an actor any encounter of this ruleset can field accepts this player command.
func accepts_actor_command(op: String) -> bool:
	for spec: Dictionary in encounters.values():
		for entry: Variant in spec.actors:
			var errors: Dictionary = actor(entry).get("command_errors", {})
			if errors.has(op):
				return true
	return false


## True when definitions content (a consumable or a station bonus) is part of this ruleset:
## it names no requires flag, or this ruleset turns that flag on.
func enables(content: Dictionary) -> bool:
	var flag: Variant = content.get("requires")
	if flag == null:
		return true
	var flag_name: StringName = flag
	var enabled: bool = get(flag_name)
	return enabled


## What the shop charges for a kind: its base price, with path blockers (blocks_path) charged
## blocker_price_percent of it.
func price(kind: String) -> int:
	var base: int = EconomyData.PRICES[kind]
	if blocker_price_percent == 100 or not EconomyData.blocks_path(kind):
		return base
	@warning_ignore("integer_division")
	return maxi(1, base * blocker_price_percent / 100)


func price_catalog() -> Dictionary:
	var prices := EconomyData.price_catalog(catalog_excludes)
	if blocker_price_percent != 100:
		for kind: String in prices:
			prices[kind] = price(kind)
	return prices


func sells(kind: String) -> bool:
	return EconomyData.PRICES.has(kind) and not catalog_excludes.has(kind)
