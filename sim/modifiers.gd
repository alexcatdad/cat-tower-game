extends RefCounted
## The modifier pipeline: every effect that changes a stat goes through resolve().
##
## Stats:
##   damage: a weapon hit's damage. Never below 1.
##   accuracy: a weapon's hit chance in percent (a roll below it hits).
##   interval: ticks a weapon waits after firing.
##   speed: an enemy's movement per tick, in hundredths of a stride step (100 is normal).
##   tile_speed: a slowing tile's speed percent (its tile_speed trait), clamped to the trait's
##     min after the modifiers. It then becomes that tile's speed set modifier.
##   settle_drain: comfort a settled enemy drains each interval (settle_in). Never below 1.
##   steals_fish: fish a pickpocket takes on reaching the Nap Spot (steals_fish).
##   split_stamina: percent of listed stamina a split leftover (a dust mote) spawns with (base
##     100); the stamina rounds down and is never below 1.
##   climb_wall_percent: a climber's time across a wall tile as a percent of its stride (base
##     CLIMB_WALL_PERCENT). Only movement reads it; the cached route weights do not.
##   route_cost_percent: percent a wrapper or lure costs when a smart-route mob picks a route
##     (base 100). Read when a smart mob spawns, so the buff steers the mobs that spawn under it.
##   injury_chance: percent chance a mob's injury roll against a crew succeeds (floor traits).
## Flag stats are 1 (on) or 0 (off), changed with set, and gate an ability rather than scale it:
##   burrow_cover: 1 while burrowed enemies cannot be targeted (base 1).
##   hits_flying: 1 when a weapon can target flyers (base: its profile's hits_flying).
##   disarm: 1 while a disarm ability can switch traps off (base 1).
##   shield_wall: 1 while shield walls reduce damage (base 1).
##   sprint: 1 while a sprint ability can speed an enemy up (base 1).
##
## Ops: set replaces the value, add adds to it, mul_percent multiplies it by value percent
## (value * percent / 100, rounded toward zero).
##
## Scopes say what a modifier is attached to: global (the whole run, e.g. consumables), floor,
## element (a weapon, e.g. its crew's traits) or enemy (one enemy, e.g. a lure's hold).
##
## Application order, stable and independent of the order modifiers are gathered in:
##   1. by op: every set, then every add, then every mul_percent;
##   2. within an op, by scope. Adds run from the nearest holder outward (enemy, element, floor,
##      global), so an armor's penalty is clamped before a run-wide bonus lands. Sets and
##      multipliers run from the whole run inward (global, floor, element, enemy), so the slow
##      consumable halves a speed before an enemy's own sprint scales it;
##   3. within a scope, by source name; equal sources keep the order they were gathered in.
## The value is clamped to the stat's MINIMUM after every step. A modifier holds while the
## tick is below its until_tick (see ModifierState).

const ModifierState = preload("res://sim/state/modifier_state.gd")
const EconomyData = preload("res://definitions/economy.gd")

const MINIMUM := {"damage": 1, "settle_drain": 1}

## Derived modifiers are immutable, so each distinct one is built once.
static var _derived: Dictionary = {}
## Counts grant() calls, so held() knows when a list it remembers may have changed.
static var generation := 0
const NONE_HELD := {}
static var _held: Dictionary = {}
static var _held_tick := -1
static var _held_generation := -1
static var _held_list: Array[ModifierState] = []


## The value of stat, starting from base, after every modifier in effects that targets it
## and holds at tick.
static func resolve(stat: String, base: int, effects: Array[ModifierState], tick: int) -> int:
	# Most stats meet no modifier or one, which need no ordered list.
	var first: ModifierState = null
	var count := 0
	for modifier in effects:
		# Inlined holds(): this loop runs for every shot and every step.
		if (
			modifier.stat == stat
			and (modifier.until_tick == ModifierState.FOREVER or modifier.until_tick > tick)
		):
			if first == null:
				first = modifier
			count += 1
	if count == 0:
		return base
	if count == 1:
		return apply(stat, base, first)
	var ordered: Array[ModifierState] = []
	for modifier in effects:
		if modifier.stat != stat or not modifier.holds(tick):
			continue
		# Insertion keeps equal modifiers in gathering order; lists are a handful long.
		var at := ordered.size()
		while at > 0 and modifier.precedes(ordered[at - 1]):
			at -= 1
		ordered.insert(at, modifier)
	var value := base
	for modifier in ordered:
		value = apply(stat, value, modifier)
	return value


## One step of resolve(): value after modifier's op, clamped to the stat's MINIMUM. Callers that
## already hold a stat's modifiers in application order may apply them one by one.
static func apply(stat: String, value: int, modifier: ModifierState) -> int:
	match modifier.op:
		0:
			value = modifier.value
		1:
			value += modifier.value
		2:
			@warning_ignore("integer_division")
			value = value * modifier.value / 100
	var minimum: Variant = MINIMUM.get(stat)
	if minimum == null:
		return value
	var floor_value: int = minimum
	return maxi(floor_value, value)


## The stats some modifier in list changes at tick, as a set (stat to true). Combat asks this
## many times a tick of the run's global list, so the last answer is kept until the tick, the
## list or any grant() changes it. Callers must not change the result.
static func held(list: Array[ModifierState], tick: int) -> Dictionary:
	if list.is_empty():
		return NONE_HELD
	if tick == _held_tick and _held_generation == generation and is_same(list, _held_list):
		return _held
	var stats := {}
	for modifier in list:
		if modifier.until_tick == ModifierState.FOREVER or modifier.until_tick > tick:
			stats[modifier.stat] = true
	_held = stats
	_held_tick = tick
	_held_generation = generation
	_held_list = list
	return stats


## The value of stat from base after the modifiers in list that hold at tick: resolve(), but
## at once when none of them changes stat (see held()).
static func resolve_held(stat: String, base: int, list: Array[ModifierState], tick: int) -> int:
	if not held(list, tick).has(stat):
		return base
	return resolve(stat, base, list, tick)


## True when a modifier in list changes stat at tick.
static func any_holds(list: Array[ModifierState], stat: String, tick: int) -> bool:
	for modifier in list:
		if modifier.stat == stat and modifier.holds(tick):
			return true
	return false


## A modifier derived from a trait, shared by every holder of that trait. It is immutable, so
## each distinct one is built once, cached by source, stat, op and value.
static func derived(
	stat: String, op: String, value: int, scope: String, source: String
) -> ModifierState:
	var by_stat: Dictionary = _derived.get(source, {})
	if by_stat.is_empty():
		_derived[source] = by_stat
	var key := stat + " " + op
	var by_value: Dictionary = by_stat.get(key, {})
	if by_value.is_empty():
		by_stat[key] = by_value
	var modifier: ModifierState = by_value.get(value)
	if modifier == null:
		modifier = ModifierState.new(stat, op, value, scope, source)
		by_value[value] = modifier
	return modifier


## Adds a timed modifier to list, keeping the list in its stable order: consumables in
## definition order, then the rest by source, each source's modifiers in the order granted.
## stacking "extend": a modifier from the same source on the same stat runs on for another
## duration past max(its end, tick). "replace": it is replaced. Returns the modifier that holds.
static func grant(
	list: Array[ModifierState],
	modifier: ModifierState,
	stacking: String,
	duration: int = 0,
	tick: int = 0
) -> ModifierState:
	generation += 1
	for existing in list:
		if (
			existing.source == modifier.source
			and existing.stat == modifier.stat
			and existing.target == modifier.target
		):
			if stacking == "extend":
				existing.until_tick = maxi(existing.until_tick, tick) + duration
			else:
				existing.op = modifier.op
				existing.value = modifier.value
				existing.order = modifier.order
				existing.until_tick = modifier.until_tick
			return existing
	var at := list.size()
	while at > 0 and _rank(modifier) < _rank(list[at - 1]):
		at -= 1
	list.insert(at, modifier)
	return modifier


## Uses a consumable's timed effects: each runs on for its EconomyData.BUFF_DURATION.
## Returns the tick they now hold until.
## With stacks above 1 (the item's max_stacks, where the ruleset stacks buffs), using it while it
## holds adds one more copy of each effect up to that many and restarts the full duration.
static func use_consumable(
	list: Array[ModifierState], kind: String, tick: int, max_stacks: int = 1
) -> int:
	var until := tick
	var item: Dictionary = EconomyData.CONSUMABLES[kind]
	for effect: Dictionary in item.get("effects", []):
		var duration: int = EconomyData.BUFF_DURATION[kind]
		if max_stacks > 1:
			until = _stack(list, effect, kind, tick, duration, max_stacks)
			continue
		var modifier := ModifierState.from_effect(effect, kind, tick + duration)
		until = grant(list, modifier, "extend", duration, tick).until_tick
	return until


static func _stack(
	list: Array[ModifierState],
	effect: Dictionary,
	kind: String,
	tick: int,
	duration: int,
	max_stacks: int
) -> int:
	var fresh := ModifierState.from_effect(effect, kind, tick + duration)
	for existing in list:
		if (
			existing.source == kind
			and existing.stat == fresh.stat
			and existing.target == fresh.target
		):
			generation += 1
			var stacks := 1
			if existing.holds(tick):
				@warning_ignore("integer_division")
				stacks = mini(max_stacks, existing.value / fresh.value + 1)
			existing.value = fresh.value * stacks
			existing.until_tick = tick + duration
			return existing.until_tick
	return grant(list, fresh, "extend", duration, tick).until_tick


## How many copies of an item's effect run at tick (0 when it is not running), from the value of
## its first effect over the value one copy has.
static func stacks_of(list: Array[ModifierState], kind: String, tick: int) -> int:
	var item: Dictionary = EconomyData.CONSUMABLES.get(kind, {})
	var effects: Array = item.get("effects", [])
	if effects.is_empty():
		return 0
	var one: int = effects[0].value
	for modifier in list:
		if modifier.source == kind and modifier.holds(tick):
			@warning_ignore("integer_division")
			return modifier.value / one
	return 0


## The tick a consumable's effects hold until, or 0 when it was never used.
static func until_of(list: Array[ModifierState], source: String) -> int:
	for modifier in list:
		if modifier.source == source:
			return modifier.until_tick
	return 0


## Each consumable whose effects end on tick, once, in the list's stable order.
static func ending(list: Array[ModifierState], tick: int) -> Array[String]:
	var ended: Array[String] = []
	if list.is_empty():
		return ended
	for modifier in list:
		if (
			modifier.until_tick == tick
			and EconomyData.CONSUMABLES.has(modifier.source)
			and not ended.has(modifier.source)
		):
			ended.append(modifier.source)
	return ended


static func _rank(modifier: ModifierState) -> int:
	var index := EconomyData.CONSUMABLES.keys().find(modifier.source)
	return index if index >= 0 else EconomyData.CONSUMABLES.size()
