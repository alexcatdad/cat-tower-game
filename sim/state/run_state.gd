extends RefCounted
## The whole authoritative state of one tower run.
##
## to_dict() is the canonical form: the state hash, snapshot saves and the inspect
## view all derive from it, and from_dict() reads it back. Keys that older rules
## never wrote stay out of the dictionary, so digests of older runs are unchanged.

const RunState = preload("res://sim/state/run_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const CombatState = preload("res://sim/state/combat_state.gd")
const WaveRecord = preload("res://sim/state/wave_record.gd")
const AchievementsState = preload("res://sim/state/achievements_state.gd")
const DustballState = preload("res://sim/state/dustball_state.gd")
const ModifierState = preload("res://sim/state/modifier_state.gd")
const ActorData = preload("res://definitions/actors.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const Event = preload("res://sim/event.gd")
const TowerData = preload("res://definitions/tower.gd")

var seed: int
var wave := 1
var tick := 0
var phase := "INITIALIZE"
var comfort := TowerData.MAX_COMFORT
var floors: Array[FloorState] = []
## The floors offered after a boss-free fifth wave.
var choices: Array[FloorState] = []
## Events raised since the run last flushed them. Always empty when the run is
## hashed or saved, so the state dictionary always holds an empty list.
var events: Array[Event] = []
## The current or last wave's combat, or null between waves.
var combat: CombatState = null
var history: Array[WaveRecord] = []

## The rules this run plays by. Not part of the state dictionary: the run's rules id names it.
var ruleset: Ruleset
# Ruleset tags the state dictionary has always carried, so older digests stay unchanged.
# The simulation reads the ruleset, not these.
## The ruleset's mode tag ("v1" for the V1 campaign, otherwise empty).
var mode := ""
## The last wave when the ruleset records it, otherwise 0 and the ruleset's final wave applies.
## Tools may raise it to stretch a campaign.
var final_wave := 0
## Prestige rulesets only: how many times the run has prestiged.
var prestige_generation := 0
## True when the ruleset keeps post-v0.1 economy state (storage upgrades, reservation waves).
var current_rules := false

# Economy.
var fish := 0
var inventory: Dictionary[String, int] = {}
var stock: Dictionary[String, int] = {"scrap": 0}
var capacity := 0
var shop: Array[String] = []
var reserved: Array[String] = []
var shop_wave := 0
var rerolls := 0
var settled_wave := 0
## Station output waiting for wave settlement, in the order it was produced.
var pending: Dictionary[String, int] = {}
var production_due := -1
## Training stations (the Academy): how many specialists they have trained so far, which picks
## the next kind in won order, and the kind each trained recruit awaiting settlement becomes,
## by its position among the pending recruits. Saved as "training" only while either is set,
## so runs without training keep their digests.
var trained := 0
var training: Dictionary[int, String] = {}
var recovery_due := -1
var infirmaries := 0
var consumables: Dictionary[String, int] = {"power": 0, "slow": 0, "comfort": 0, "relocate": 0}
## Global timed modifiers (consumables in use), in a stable order (see Modifiers.grant).
## The state dictionary keeps a consumable's as buffs: its kind to the tick it ends on.
var modifiers: Array[ModifierState] = []
var achievements := AchievementsState.new()
var lookout := 0
var kittens: Array[KittenState] = []
var next_element_id := 0
## Current rules only.
var storage_upgrades := 0
## Levels of the stored items that were packed up (rulesets with pack_up): per kind, highest
## first, at most as many entries as `inventory` holds of that kind. A placement takes the
## first one; stored items without an entry are level 1.
var stored_levels: Dictionary[String, Array] = {}
## Automatically recovered copies do not occupy shop storage. Place these first.
var recovered: Dictionary[String, int] = {}
## Current rules only: the wave each reserved offer was held on, parallel to reserved.
var reserved_waves: Array[int] = []
## Structures a boss destroyed for good, by element id: {kind, floor, wave, cause} (cause is the
## boss's kind). Kept for error messages only: it is not part of the state dictionary, so it
## never changes a digest. A snapshot carries it beside the state (see Run.record).
var lost_elements: Dictionary = {}
## V1: the optional boss challenges accepted so far, by actor id. The state dictionary keeps
## one under its actor's save_key (the Great Dustball's "dustball"), the others under challenges.
var challenges: Dictionary[String, DustballState] = {}


func _init(p_seed: int = 0, p_wave: int = 1, p_ruleset: Ruleset = null) -> void:
	seed = p_seed
	wave = p_wave
	use_ruleset(Ruleset.standard() if p_ruleset == null else p_ruleset)


## Plays by another ruleset, and records the tags its state dictionary carries.
func use_ruleset(rules: Ruleset) -> void:
	ruleset = rules
	mode = rules.mode
	final_wave = rules.final_wave if rules.records_final_wave else 0


func last_wave() -> int:
	return final_wave if final_wave > 0 else ruleset.final_wave


func is_finale() -> bool:
	return wave == last_wave()


## This wave's encounter: {regular, actors}, each actor its definition (see Ruleset.encounter),
## with the optional boss when a challenge for this wave was accepted.
func encounter() -> Dictionary:
	var planned := ruleset.encounter(wave, last_wave(), prestige_generation)
	if challenges.is_empty():
		return planned
	var actors: Array[Dictionary] = []
	for actor_id: String in challenges:
		if challenges[actor_id].wave == wave:
			if actors.is_empty():
				var planned_actors: Array = planned.actors
				actors.assign(planned_actors)
			actors.append(ruleset.challenge_actor(actor_id))
	if actors.is_empty():
		return planned
	return {"regular": planned.regular, "actors": actors}


## The state of the challenge of this actor id once accepted, otherwise null.
func challenge(actor_id: String) -> DustballState:
	return challenges.get(actor_id)


## True when an actor with this id is in this wave's encounter.
func has_actor(actor_id: String) -> bool:
	for actor: Dictionary in encounter().actors:
		if actor.id == actor_id:
			return true
	return false


## Shorthands for tests and tools: whether Chonkinator or the Vacuum is in this wave.
func is_chonkinator() -> bool:
	return has_actor("chonkinator")


func is_vacuum() -> bool:
	return has_actor("vacuum")


## The consumable that cannot be used now because an actor in this wave is immune to it.
func immune_to(kind: String) -> bool:
	for actor: Dictionary in encounter().actors:
		var immune: Array = actor.get("immune_consumables", [])
		if immune.has(kind):
			return true
	return false


## The tick a timed consumable's effects hold until, or 0 when it was never used.
func buff_until(kind: String) -> int:
	for modifier in modifiers:
		if modifier.source == kind:
			return modifier.until_tick
	return 0


## The state dictionary's buffs: every timed consumable, in definition order, to the tick its
## effects end on (0 when never used). Other global modifiers are listed apart. A consumable
## behind a ruleset flag (requires) is listed only while the stock tracks it: rules without it,
## and saves made before it existed, keep the buffs they always had, so their digests hold.
func _buffs_dict() -> Dictionary:
	var result := {}
	for kind: String in EconomyData.CONSUMABLES:
		var item: Dictionary = EconomyData.CONSUMABLES[kind]
		if item.has("effects") and (not item.has("requires") or consumables.has(kind)):
			result[kind] = buff_until(kind)
	return result


## The stack count of each running stackable buff above 1 (kind to count), for saves.
func _buff_stacks() -> Dictionary:
	var result := {}
	for kind: String in EconomyData.CONSUMABLES:
		var item: Dictionary = EconomyData.CONSUMABLES[kind]
		var effects: Array = item.get("effects", [])
		var stackable: int = item.get("max_stacks", 1)
		if stackable <= 1 or effects.is_empty():
			continue
		var one: int = effects[0].value
		for modifier in modifiers:
			@warning_ignore("integer_division")
			if modifier.source == kind and modifier.value / one > 1:
				result[kind] = modifier.value / one
	return result


## A deep copy.
func copy() -> RunState:
	var duplicate := from_dict(to_dict(), ruleset)
	duplicate.lost_elements = lost_elements.duplicate(true)
	return duplicate


static func _dicts(items: Array) -> Array:
	var result: Array = []
	for item: RefCounted in items:
		result.append(item.call("to_dict"))
	return result


func to_dict() -> Dictionary:
	var d := {
		"seed": seed,
		"wave": wave,
		"tick": tick,
		"phase": phase,
		"comfort": comfort,
		"floors": _dicts(floors),
		"choices": _dicts(choices),
		"events": _dicts(events),
		"combat": combat.to_dict() if combat != null else {},
		"history": _dicts(history),
	}
	if not mode.is_empty():
		d["mode"] = mode
	if final_wave > 0:
		d["final_wave"] = final_wave
	if ruleset.prestige:
		d["prestige_generation"] = prestige_generation
	(
		d
		. merge(
			{
				"fish": fish,
				"inventory": inventory.duplicate(),
				"stock": stock.duplicate(),
				"capacity": capacity,
				"shop": shop.duplicate(),
				"reserved": reserved.duplicate(),
				"shop_wave": shop_wave,
				"rerolls": rerolls,
				"settled_wave": settled_wave,
				"pending": pending.duplicate(),
				"production_due": production_due,
				"recovery_due": recovery_due,
				"infirmaries": infirmaries,
				"consumables": consumables.duplicate(),
				"buffs": _buffs_dict(),
				"achievements": achievements.to_dict(),
				"lookout": lookout,
				"kittens": _dicts(kittens),
				"next_element_id": next_element_id,
			}
		)
	)
	if current_rules:
		d["storage_upgrades"] = storage_upgrades
		d["reserved_waves"] = reserved_waves.duplicate()
	if trained > 0 or not training.is_empty():
		var queued := {}
		for position: int in training:
			queued[str(position)] = training[position]
		d["training"] = {"trained": trained, "queued": queued}
	var stacks := _buff_stacks()
	if ruleset.buff_stacking and not stacks.is_empty():
		d["buff_stacks"] = stacks
	if ruleset.pack_up and not stored_levels.is_empty():
		d["stored_levels"] = stored_levels.duplicate(true)
	if not recovered.is_empty():
		d["recovered"] = recovered.duplicate()
	for actor_id: String in challenges:
		var definition: Dictionary = ActorData.ACTORS.get(actor_id, {})
		var key: String = definition.get("save_key", "")
		if key.is_empty():
			if not d.has("challenges"):
				d["challenges"] = {}
			var saved: Dictionary = d.challenges
			saved[actor_id] = challenges[actor_id].to_dict()
		else:
			d[key] = challenges[actor_id].to_dict()
	var others: Array = []
	for modifier in modifiers:
		if not EconomyData.CONSUMABLES.has(modifier.source):
			others.append(modifier.to_dict())
	if not others.is_empty():
		d["modifiers"] = others
	return d


## Reads a state dictionary back. Without a ruleset, the one whose tags the dictionary carries.
static func from_dict(d: Dictionary, rules: Ruleset = null) -> RunState:
	var seed_value: int = d.seed
	var start_wave: int = d.wave
	var s := RunState.new(seed_value, start_wave, Ruleset.infer(d) if rules == null else rules)
	s.tick = d.tick
	s.phase = d.phase
	s.comfort = d.comfort
	for floor: Dictionary in d.floors:
		s.floors.append(FloorState.from_dict(floor))
	for floor: Dictionary in d.choices:
		s.choices.append(FloorState.from_dict(floor))
	for event: Dictionary in d.events:
		s.events.append(Event.from_dict(event))
	var combat_dict: Dictionary = d.combat
	if not combat_dict.is_empty():
		s.combat = CombatState.from_dict(combat_dict)
	for record: Dictionary in d.history:
		s.history.append(WaveRecord.from_dict(record))
	s.mode = d.get("mode", "")
	s.final_wave = d.get("final_wave", 0)
	s.prestige_generation = d.get("prestige_generation", 0)
	s.fish = d.fish
	var inventory: Dictionary = d.inventory
	s.inventory.assign(inventory)
	var recovered_counts: Dictionary = d.get("recovered", {})
	s.recovered.assign(recovered_counts)
	var stock: Dictionary = d.stock
	s.stock.assign(stock)
	s.capacity = d.capacity
	var shop: Array = d.shop
	s.shop.assign(shop)
	var reserved: Array = d.reserved
	s.reserved.assign(reserved)
	s.shop_wave = d.shop_wave
	s.rerolls = d.rerolls
	s.settled_wave = d.settled_wave
	var pending: Dictionary = d.pending
	s.pending.assign(pending)
	s.production_due = d.production_due
	s.recovery_due = d.recovery_due
	s.infirmaries = d.infirmaries
	var consumables: Dictionary = d.consumables
	s.consumables.assign(consumables)
	var buffs: Dictionary = d.buffs
	for kind: String in buffs:
		var until: int = buffs[kind]
		if until != 0 and EconomyData.CONSUMABLES.has(kind):
			var item: Dictionary = EconomyData.CONSUMABLES[kind]
			var saved_stacks: Dictionary = d.get("buff_stacks", {})
			var stacks: int = saved_stacks.get(kind, 1)
			for effect: Dictionary in item.get("effects", []):
				var restored := ModifierState.from_effect(effect, kind, until)
				restored.value *= stacks
				s.modifiers.append(restored)
	for modifier: Dictionary in d.get("modifiers", []):
		s.modifiers.append(ModifierState.from_dict(modifier))
	var achievements: Dictionary = d.achievements
	s.achievements = AchievementsState.from_dict(achievements)
	s.lookout = d.lookout
	for kitten: Dictionary in d.kittens:
		s.kittens.append(KittenState.from_dict(kitten))
	s.next_element_id = d.next_element_id
	s.current_rules = d.has("storage_upgrades")
	if s.current_rules:
		s.storage_upgrades = d.storage_upgrades
		var reserved_waves: Array = d.reserved_waves
		s.reserved_waves.assign(reserved_waves)
	var saved_training: Dictionary = d.get("training", {})
	s.trained = saved_training.get("trained", 0)
	var queued: Dictionary = saved_training.get("queued", {})
	for position: String in queued:
		s.training[int(position)] = queued[position]
	var levels: Dictionary = d.get("stored_levels", {})
	for kind: String in levels:
		var list: Array = levels[kind]
		var restored: Array = []
		for entry: int in list:
			restored.append(entry)
		s.stored_levels[kind] = restored
	for actor_id: String in ActorData.ACTORS:
		var definition: Dictionary = ActorData.ACTORS.get(actor_id, {})
		var key: String = definition.get("save_key", "")
		if not key.is_empty() and d.has(key):
			var saved: Dictionary = d[key]
			s.challenges[actor_id] = DustballState.from_dict(saved)
	var challenge_dicts: Dictionary = d.get("challenges", {})
	for actor_id: String in challenge_dicts:
		var saved: Dictionary = challenge_dicts[actor_id]
		s.challenges[actor_id] = DustballState.from_dict(saved)
	return s
