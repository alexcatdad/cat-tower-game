extends RefCounted
## Plans a wave: difficulty steps, the enemy budget, the spawn schedule and its raid groups.
## Split out of sim/combat.gd, which keeps the tick loop, weapons and tile effects.

const Board = preload("res://sim/board.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyData = preload("res://definitions/economy.gd")
const TowerData = preload("res://definitions/tower.gd")
const Data = preload("res://definitions/combat.gd")
const RunState = preload("res://sim/state/run_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const CombatState = preload("res://sim/state/combat_state.gd")
const SpawnState = preload("res://sim/state/spawn_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const ClimbSection = preload("res://sim/state/climb_section.gd")
const ModifierState = preload("res://sim/state/modifier_state.gd")
const Event = preload("res://sim/event.gd")
const Random = preload("res://sim/random.gd")
const Remix = preload("res://sim/remix.gd")
const Encounter = preload("res://sim/encounter.gd")
const ActorContext = preload("res://sim/actors/actor_context.gd")
const Modifiers = preload("res://sim/modifiers.gd")
const FloorTrait = preload("res://sim/floor_trait.gd")
const Abilities = preload("res://sim/abilities.gd")
const MOVEMENT_UNIT := 100

## A weapon's hit roll (0-99) for its shot_number-th shot of the current wave. It
## depends on nothing but the seed, the wave, the weapon and the count, so other


static func _difficulty_wave(s: RunState) -> int:
	return _difficulty_at(s, s.wave)


static func spawn_hp(s: RunState, kind: String) -> int:
	var listed: int = Data.ENEMIES[kind].hp
	return listed + _difficulty_wave(s) - 1


static func _difficulty_at(s: RunState, wave: int) -> int:
	# Long campaigns increase enemy budget and stamina only every other wave from the slowdown on.
	var slowdown := s.ruleset.difficulty_slowdown_from
	if slowdown > 0 and wave >= slowdown:
		@warning_ignore("integer_division")
		return slowdown - 1 + (wave - slowdown + 1) / 2
	return wave


static func _budget(s: RunState) -> int:
	return _budget_at(s, s.wave)


## The budget of a wave before the fresh-floor reduction.
static func regular_budget(s: RunState) -> int:
	return _scaled(
		s,
		Remix.budget(
			s.prestige_generation,
			Data.WAVE_BUDGET_BASE + Data.WAVE_BUDGET_PER_WAVE * _difficulty_at(s, s.wave)
		)
	)


## A budget scaled by the ruleset's budget_percent.
static func _scaled(s: RunState, budget: int) -> int:
	@warning_ignore("integer_division")
	return budget * s.ruleset.budget_percent / 100


## True while a wave draws less than its regular budget because its floor is new.
static func is_fresh_floor_wave(s: RunState, wave: int) -> bool:
	return fresh_floor_percent(s, wave) < 100


static func _budget_at(s: RunState, wave: int) -> int:
	var budget := _scaled(
		s,
		Remix.budget(
			s.prestige_generation,
			Data.WAVE_BUDGET_BASE + Data.WAVE_BUDGET_PER_WAVE * _difficulty_at(s, wave)
		)
	)
	# A fresh floor's first waves are lighter while the player rebuilds there.
	@warning_ignore("integer_division")
	return budget * fresh_floor_percent(s, wave) / 100


## The percent of its regular budget a wave draws: the ruleset's fresh-floor share on the first
## wave of every floor after the first, rising evenly back to 100 over FRESH_FLOOR_RAMP_WAVES.
static func fresh_floor_percent(s: RunState, wave: int) -> int:
	var first := s.ruleset.fresh_floor_budget_percent
	if first >= 100 or wave <= TowerData.WAVES_PER_FLOOR:
		return 100
	var into_floor := (wave - 1) % TowerData.WAVES_PER_FLOOR
	if into_floor >= Data.FRESH_FLOOR_RAMP_WAVES:
		return 100
	@warning_ignore("integer_division")
	return first + (100 - first) * into_floor / Data.FRESH_FLOOR_RAMP_WAVES


## The enemy kind that fills a budget too small for the drawn kind.
static func _filler() -> String:
	for kind: String in Data.ENEMIES:
		var enemy: Dictionary = Data.ENEMIES[kind]
		if enemy.get("budget_filler", false):
			return kind
	return ""


## The wave's schedule: the regular spawns (unless the encounter leaves them out), then
## those its actors add.
static func _schedule(s: RunState, grouped_raids: bool) -> Array[SpawnState]:
	var schedule: Array[SpawnState] = []
	if s.encounter().regular:
		schedule = _regular_schedule(s, grouped_raids)
	schedule.append_array(Encounter.spawns(s, schedule.size()))
	return schedule


## The enemy kinds a wave's regular schedule draws, in spawn order. Each draw depends only on the
## seed, the wave and the ruleset, never on the floors, so any wave's kinds can be recomputed.
static func _draw_kinds(s: RunState, wave: int) -> Array[String]:
	var available: Array[String] = []
	var debut := ""
	# Human prestige: the featured kind debuts early and is drawn more often.
	var featured := ""
	if s.prestige_generation > 0:
		featured = Remix.featured(s.seed, s.prestige_generation, s.ruleset)
	for entry: Dictionary in s.ruleset.roster:
		var first_wave: int = entry.from
		var copies := 1
		if entry.kind == featured:
			first_wave = mini(first_wave, Data.PRESTIGE_FEATURED_DEBUT_WAVE)
			copies = Data.PRESTIGE_FEATURED_WEIGHT
		if wave >= first_wave:
			available.append(entry.kind)
			# Draws go by id (rendezvous hashing), so a repeated id would add no odds: the extra
			# copies are distinct ids, "kind#2", that name the same kind.
			for copy in range(2, copies + 1):
				available.append("%s#%d" % [entry.kind, copy])
		if wave == first_wave and entry.get("debut", false):
			debut = entry.kind
	var filler := _filler()
	var budget := _budget_at(s, wave)
	var kinds: Array[String] = []
	# Each spawn draws its kind by id, so roster order never matters.
	while budget > 0:
		var index := kinds.size()
		var kind: String = (
			debut
			if index == 0 and not debut.is_empty()
			else Random.pick(Random.derive(s.seed, Random.WAVE_ROSTER, [wave, index]), available)
		)
		kind = kind.get_slice("#", 0)
		var drawn: Dictionary = Data.ENEMIES[kind]
		var drawn_cost: int = drawn.cost
		if drawn_cost > budget:
			kind = filler
			drawn = Data.ENEMIES[kind]
			drawn_cost = drawn.cost
		budget -= drawn_cost
		kinds.append(kind)
	return kinds


## Events for the enemy kinds this wave's regular schedule fields for the first time in the run.
static func debut_events(s: RunState) -> Array[Event]:
	var events: Array[Event] = []
	if not s.encounter().regular:
		return events
	var last := s.last_wave()
	# Preserve first-spawn order while checking each earlier wave at most once.
	var newcomers: Dictionary[String, bool] = {}
	for kind in _draw_kinds(s, s.wave):
		newcomers[kind] = true
	for wave in range(s.wave - 1, 0, -1):
		if not s.ruleset.encounter(wave, last).regular:
			continue
		for kind in _draw_kinds(s, wave):
			newcomers.erase(kind)
			if newcomers.is_empty():
				return events
	for kind in newcomers:
		# A regular kind that a boss also leaves behind is not described as that boss's fragment.
		var codes := Data.capabilities(kind, s.ruleset.mob_abilities)
		codes.erase("fragment")
		events.append(Event.new("enemy_debut", {"kind": kind, "capabilities": codes}))
	return events


static func _regular_schedule(s: RunState, grouped_raids: bool) -> Array[SpawnState]:
	var floor: FloorState = s.floors.back()
	var wave := s.wave
	var schedule: Array[SpawnState] = []
	# Each spawn draws its entrance from its own key, so changing one draw never shifts the next.
	for kind: String in _draw_kinds(s, wave):
		var drawn: Dictionary = Data.ENEMIES[kind]
		# A pair kind (the odd sock) is drawn once and spawns twice, each the other's partner.
		var pair := Abilities.ability(s, kind, "pair")
		var first := schedule.size()
		for member in range(1 if pair.is_empty() else 2):
			var index := schedule.size()
			var entry: int = floor.entries[0]
			match drawn.entries:
				"any":
					entry = floor.entries[Random.roll(
						s.seed, Random.SPAWN_ENTRY, [wave, index], floor.entries.size()
					)]
				"window":
					entry = Board.window(floor, Random.derive(s.seed, Random.WINDOW, [wave, index]))
			var spawn := SpawnState.new(kind, entry, index)
			if not pair.is_empty():
				spawn.partner = first + 1 - member
			schedule.append(spawn)
	var groups: Array = Data.RAID_GROUPS.get(floor.entries.size(), [])
	if floor.has_lanes() and floor.entries.size() == 1:
		groups = Data.OPENING_RAIDS.get(wave, [])
	if grouped_raids and not groups.is_empty():
		_assign_raid_groups(
			schedule, floor.entries, Random.roll(s.seed, Random.RAID, [wave], 2), groups
		)
	else:
		for spawn in schedule:
			@warning_ignore("integer_division")
			spawn.at = 1 + spawn.id * Data.SPAWN_WINDOW / maxi(1, schedule.size() - 1)
	# Only one visitor enters per tick. Reserve room from the end of the window
	# so a pair keeps its gap even when several arrivals would share a tick.
	var latest := Data.SPAWN_WINDOW + 1
	for i in range(schedule.size() - 1, -1, -1):
		var spawn := schedule[i]
		if spawn.partner >= 0 and spawn.partner < spawn.id:
			var first := schedule[spawn.partner]
			var gap: int = Abilities.ability(s, first.kind, "pair").gap
			spawn.entry = first.entry
			spawn.at = mini(first.at + gap, latest)
			latest = spawn.at - gap
		else:
			spawn.at = mini(spawn.at, latest)
			latest = spawn.at - 1
	# A dense opening can push arrivals before tick one. Move only that queue forward.
	if latest < 0:
		var earliest := 1
		for spawn in schedule:
			if spawn.partner >= 0 and spawn.partner < spawn.id:
				var first := schedule[spawn.partner]
				var gap: int = Abilities.ability(s, first.kind, "pair").gap
				spawn.at = first.at + gap
			spawn.at = maxi(spawn.at, earliest)
			earliest = spawn.at + 1
	return schedule


@warning_ignore_start("integer_division")


## flank (0 or 1) picks which side flank a three-entrance raid opens on.
static func _assign_raid_groups(
	schedule: Array[SpawnState], entries: Array[int], flank: int, groups: Array
) -> void:
	var entry_order := [entries[0], entries.back(), entries[0]]
	if entries.size() == 3:
		entry_order[1] = entries[1 + flank]
		entry_order.append(entries[2 - flank])
	var first := 0
	for group_index in range(groups.size()):
		var group: Array = groups[group_index]
		var end_percent: int = group[0]
		var start_percent: int = group[1]
		var finish_percent: int = group[2]
		var end: int = schedule.size() * end_percent / 100
		var start_tick: int = Data.SPAWN_WINDOW * start_percent / 100
		var duration: int = Data.SPAWN_WINDOW * finish_percent / 100 - start_tick
		for index in range(first, end):
			var spawn := schedule[index]
			var spawn_enemy: Dictionary = Data.ENEMIES[spawn.kind]
			if spawn_enemy.entries != "window":
				spawn.entry = entry_order[group_index]
			spawn.at = 1 + start_tick + (index - first) * duration / maxi(1, end - first - 1)
		first = end


@warning_ignore_restore("integer_division")
