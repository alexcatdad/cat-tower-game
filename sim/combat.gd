extends RefCounted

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
const WavePlan = preload("res://sim/wave_plan.gd")
const Abilities = preload("res://sim/abilities.gd")
const MOVEMENT_UNIT := 100


## A weapon's hit roll (0-99) for its shot_number-th shot of the current wave. It
## depends on nothing but the seed, the wave, the weapon and the count, so other
## weapons being added, demolished or reordered never change it.
static func shot_roll(s: RunState, weapon_id: int, shot_number: int) -> int:
	return Random.roll(s.seed, Random.SHOT, [s.wave, weapon_id, shot_number], 100)


## A mob's injury roll (0-99) against the crew of one weapon. Each pair rolls once.
static func injury_roll(s: RunState, enemy_id: int, weapon_id: int) -> int:
	return Random.roll(s.seed, Random.INJURY, [s.wave, enemy_id, weapon_id], 100)


## A seeded route up the tower, one section per floor, from an entrance to the Nap Spot
## and with an attachment slot to pass. Bosses that climb or approach walk it.
static func climb(s: RunState) -> Array[ClimbSection]:
	var route: Array[ClimbSection] = []
	for floor_index in range(s.floors.size()):
		var floor := s.floors[floor_index]
		var entry := floor.entries[Random.roll(
			s.seed, Random.CLIMB, [s.wave, floor_index, 0], floor.entries.size()
		)]
		var section := ClimbSection.new()
		section.slot = (
			Random.roll(s.seed, Random.CLIMB, [s.wave, floor_index, 1], floor.slots)
			if floor.slots > 0
			else -1
		)
		# Large bosses follow the visible lanes, climbing over obstacles but too big
		# for cardboard tunnels. Open-grid saves retain the original orthogonal path.
		if floor.has_lanes():
			var paths := Board.routes(floor, 100, s.ruleset.weapons_block_path, false)
			section.path = paths["climb:%d" % entry]
			route.append(section)
			continue
		var width := floor.width
		var cell := entry
		while cell % width < floor.goal % width:
			section.path.append(cell)
			cell += 1
		while cell != floor.goal:
			section.path.append(cell)
			cell += width if cell < floor.goal else -width
		section.path.append(cell)
		route.append(section)
	return route


static func preview(s: RunState) -> Dictionary:
	var grouped_raids := s.ruleset.grouped_raids
	var lookout := s.lookout
	var info := {}
	if not s.encounter().regular:
		Encounter.preview_into(info, s)
		Encounter.capabilities_into(info, s)
		return info
	var schedule: Array[SpawnState] = []
	if lookout > 0:
		schedule = WavePlan._schedule(s, grouped_raids)
	info["budget"] = WavePlan._budget(s)
	info.difficulty_step = WavePlan._difficulty_wave(s)
	info.difficulty_slowdown_from = s.ruleset.difficulty_slowdown_from
	Encounter.preview_into(info, s)
	var top_floor: FloorState = s.floors.back()
	var entrance_count: int = top_floor.entries.size()
	if grouped_raids and lookout > 0 and Data.RAID_GROUPS.has(entrance_count):
		info.pattern = "column_then_flank" if entrance_count == 2 else "alternating_flanks"
	if lookout == 1:
		var lower: int = schedule.size() - schedule.size() % 5
		var types: Array = []
		for spawn in schedule:
			if not types.has(spawn.kind):
				types.append(spawn.kind)
		info.count_range = [lower, lower + 4]
		info.types = types
		info.capabilities = _capabilities(s, schedule, info)
	elif lookout >= 2:
		info.count = schedule.size()
		info.schedule = schedule.map(func(spawn: SpawnState) -> Dictionary: return spawn.to_dict())
		info.capabilities = _capabilities(s, schedule, info)
	Encounter.capabilities_into(info, s)
	return info


## True while a burrowing enemy is underground: untargetable, and it triggers no traps or crews.
static func _burrowed(
	s: RunState, enemy: EnemyState, burrow: Dictionary = Abilities.ability(s, enemy.kind, "burrow")
) -> bool:
	if burrow.is_empty() or enemy.index == 0:
		return false
	var every: int = burrow.every
	var tiles: int = burrow.tiles
	return enemy.index % (every + tiles) >= every


## The cover of a tick where nothing hides or shields. Shared, so never changed.
static var _no_cover: Dictionary = {"hidden": {}, "walls": {}}
## Each mob kind's burrow and shield wall traits, or null for a kind with neither.
static var _cover_traits: Dictionary = {}


## Per-tick ability effects on targeting: ids of burrowed enemies (none while a buff lifts
## burrow_cover), and the shield walls
## indexed by cell so _protection can look up the walls near a chosen target. Callers only
## read it: without either effect it is a shared empty one.
static func _cover(s: RunState, enemies: Array[EnemyState]) -> Dictionary:
	if not s.ruleset.mob_abilities or enemies.is_empty():
		return _no_cover
	var hidden: Dictionary = _no_cover.hidden
	var walls: Dictionary = _no_cover.walls
	# A buff that lifts burrow_cover (salmon nigiri) lets weapons target burrowed enemies.
	var covered := Modifiers.resolve_held("burrow_cover", 1, s.modifiers, s.tick) > 0
	for enemy in enemies:
		var traits: Variant = _cover_traits.get(enemy.kind, false)
		if traits is bool:
			var burrow_trait := Abilities.ability(s, enemy.kind, "burrow")
			var shield_trait := Abilities.ability(s, enemy.kind, "shield_wall")
			if burrow_trait.is_empty() and shield_trait.is_empty():
				traits = null
			else:
				traits = [burrow_trait, shield_trait]
			_cover_traits[enemy.kind] = traits
		if traits == null:
			continue
		var cover_pair: Array = traits
		var burrow: Dictionary = cover_pair[0]
		var shield: Dictionary = cover_pair[1]
		var burrow_every: int = burrow.get("every", 0)
		var burrow_tiles: int = burrow.get("tiles", 0)
		if (
			not burrow.is_empty()
			and enemy.index > 0
			and enemy.index % (burrow_every + burrow_tiles) >= burrow_every
		):
			if covered:
				if hidden.is_empty():
					hidden = {}
				hidden[enemy.id] = true
		elif enemy.hp > 0 and not shield.is_empty():
			if walls.is_empty():
				walls = {}
			if walls.has(enemy.cell):
				var bucket: Array = walls[enemy.cell]
				bucket.append(enemy)
			else:
				walls[enemy.cell] = [enemy]
	if hidden.is_empty() and walls.is_empty():
		return _no_cover
	return {"hidden": hidden, "walls": walls}


## Damage reduction (percent) a target gets from shield walls ahead of it on its path
## within their reach. Only computed for the target a weapon actually hits.
static func _protection(
	s: RunState, floor: FloorState, walls: Dictionary, target: EnemyState
) -> int:
	if walls.is_empty():
		return 0
	# A buff that lifts shield_wall (ebi nigiri) leaves the walls without any reduction.
	if Modifiers.resolve_held("shield_wall", 1, s.modifiers, s.tick) <= 0:
		return 0
	var width := floor.width
	var x := target.cell % width
	@warning_ignore("integer_division")
	var y := target.cell / width
	var reduction := 0
	var reach := 0
	for kind: String in Abilities.by_name.get("shield_wall", {}):
		var shield: Dictionary = Abilities.ability(s, kind, "shield_wall")
		var behind: int = shield.behind_tiles
		reach = maxi(reach, behind)
	for dy in range(-reach, reach + 1):
		var row := y + dy
		if row < 0 or row >= floor.height:
			continue
		var span := reach - absi(dy)
		for column in range(maxi(0, x - span), mini(width - 1, x + span) + 1):
			var cell_walls: Variant = walls.get(row * width + column)
			if cell_walls == null:
				continue
			var bucket: Array = cell_walls
			for wall: EnemyState in bucket:
				var wall_trait := Abilities.ability(s, wall.kind, "shield_wall")
				var behind_tiles: int = wall_trait.behind_tiles
				if (
					wall != target
					and target.distance > wall.distance
					and Board.distance(wall.cell, target.cell, width) <= behind_tiles
				):
					var reduction_percent: int = wall_trait.reduction_percent
					reduction = maxi(reduction, reduction_percent)
	return reduction


## What the scout reports about each enemy kind the wave can field: its scheduled kinds, what
## they split into and what a challenge boss hatches. Each kind maps to its capability codes
## (Data.capabilities), which the presentation turns into copy.
static func _capabilities(s: RunState, schedule: Array[SpawnState], info: Dictionary) -> Dictionary:
	var kinds: Array[String] = []
	for spawn in schedule:
		if not kinds.has(spawn.kind):
			kinds.append(spawn.kind)
	var optional_boss: Dictionary = info.get("optional_boss", {})
	var hatch: Variant = optional_boss.get("hatch_kind")
	if hatch is String and not kinds.has(hatch):
		var hatch_kind: String = hatch
		kinds.append(hatch_kind)
	var index := 0
	while index < kinds.size():
		var enemy: Dictionary = Data.enemy(kinds[index])
		var on_death: Dictionary = enemy.get("on_death", {})
		var ability: Dictionary = enemy.get("ability", {})
		for split: Dictionary in [on_death.get("split", {}), ability.get("split", {})]:
			if split.has("kind") and not kinds.has(split.kind):
				kinds.append(split.kind)
		index += 1
	var result := {}
	for kind in kinds:
		result[kind] = Data.capabilities(kind, s.ruleset.mob_abilities)
	return result


static func prepare(s: RunState, _routes: Dictionary) -> void:
	s.combat = CombatState.new()
	s.combat.schedule = WavePlan._schedule(s, s.ruleset.grouped_raids)
	Encounter.prepare(s)


## Crew traits as modifiers, built once from EconomyData.CREW_TRAITS.
static var _crew_traits: Dictionary = {}
static var _no_modifiers: Array[ModifierState] = []
static var _traits_by_xp: Dictionary = {}
static var _breed_modifiers: Dictionary = {}
## A small number for each breed, for the remembered shot stats' keys.
static var _breed_slots: Dictionary = {}
## Remembered shot stats, by weapon kind and then experience, armor penalty and level.
static var _fixed_shots: Dictionary = {}


## The modifiers on one weapon's shot at a target: global ones (consumables), its crew's
## traits (element scope), and the target's armor against rookies and the shield walls
## covering it (enemy scope). reduction is the shield walls' damage reduction in percent,
## aura the accuracy points nearby commanders (breed aura) add, and floor_trait the trait of the
## floor the weapon stands on (floor scope).
static func weapon_modifiers(
	s: RunState,
	kitten: KittenState,
	target: EnemyState,
	reduction: int = 0,
	aura: int = 0,
	floor_trait: String = ""
) -> Array[ModifierState]:
	var traits := _traits_of(kitten)
	var armor: Dictionary = (
		Data.NO_TRAITS
		if kitten.xp >= EconomyData.VETERAN_XP
		else Data.enemy(target.kind).get("armor", Data.NO_TRAITS)
	)
	# The common shots need no list of their own: a shared one is never changed by resolve().
	if (
		s.modifiers.is_empty()
		and reduction <= 0
		and armor.is_empty()
		and aura == 0
		and kitten.breed.is_empty()
		and floor_trait.is_empty()
	):
		if traits.is_empty():
			return _no_modifiers
		if traits.size() == 1:
			return _crew_trait(traits[0])
	var effects: Array[ModifierState] = []
	effects.append_array(s.modifiers)
	effects.append_array(FloorTrait.effects(floor_trait, kitten.xp < EconomyData.VETERAN_XP))
	for name in traits:
		effects.append_array(_crew_trait(name))
	if not kitten.breed.is_empty():
		effects.append_array(_breed_effects(kitten.breed))
	if aura != 0:
		effects.append(Modifiers.derived("accuracy", "add", aura, "element", "aura"))
	if not armor.is_empty():
		var rookie_penalty: int = armor.rookie_penalty
		effects.append(Modifiers.derived("damage", "add", -rookie_penalty, "enemy", "rookie"))
	if reduction > 0:
		effects.append(
			Modifiers.derived("damage", "mul_percent", 100 - reduction, "enemy", "shield_wall")
		)
	return effects


## The crew traits a kitten holds, in definition order. They depend on experience alone, so
## each experience level's list is built once.
static func _traits_of(kitten: KittenState) -> Array[String]:
	var held: Variant = _traits_by_xp.get(kitten.xp)
	if held == null:
		var names: Array[String] = []
		for name: String in EconomyData.CREW_TRAITS:
			var crew_trait: Dictionary = EconomyData.CREW_TRAITS[name]
			var xp_at_least: int = crew_trait.get("xp_at_least", EconomyData.VETERAN_XP)
			if kitten.xp >= xp_at_least:
				names.append(name)
		_traits_by_xp[kitten.xp] = names
		held = names
	return held


## A breed's stat modifiers (BREEDS effects), built once. They hold at every experience level.
static func _breed_effects(breed: String) -> Array[ModifierState]:
	if not _breed_modifiers.has(breed):
		var effects: Array[ModifierState] = []
		var traits := EconomyData.breed(breed)
		var listed: Array = traits.get("effects", [])
		for effect: Dictionary in listed:
			var stat: String = effect.stat
			var op: String = effect.op
			var value: int = effect.value
			effects.append(Modifiers.derived(stat, op, value, "element", "breed_" + breed))
		_breed_modifiers[breed] = effects
	return _breed_modifiers[breed]


static func _crew_trait(name: String) -> Array[ModifierState]:
	if not _crew_traits.has(name):
		var effects: Array[ModifierState] = []
		for effect: Dictionary in EconomyData.CREW_TRAITS[name].effects:
			var stat: String = effect.stat
			var op: String = effect.op
			var value: int = effect.value
			effects.append(Modifiers.derived(stat, op, value, "element", name))
		_crew_traits[name] = effects
	return _crew_traits[name]


## Fires one shot. Returns the damage it dealt, 0 on a miss.
static func _attack(
	s: RunState,
	weapon: ElementState,
	kitten: KittenState,
	target: EnemyState,
	reduction: int = 0,
	aura: int = 0,
	floor_trait: String = ""
) -> int:
	var stats := _shot_stats(s, weapon, kitten, target, reduction, aura, floor_trait)
	var tick_number := s.tick
	var key := str(weapon.id)
	s.combat.ready[key] = tick_number + stats[0]
	var shot_number: int = s.combat.shots.get(key, 0)
	s.combat.shots[key] = shot_number + 1
	if shot_roll(s, weapon.id, shot_number) >= stats[1]:
		s.events.append(
			Event.new(
				"shot",
				{
					"weapon_id": weapon.id,
					"target_id": target.id,
					"hit": false,
					"damage": 0,
					"hp": target.hp
				}
			)
		)
		return 0
	var damage := stats[2]
	_hurt(s, target, damage)
	s.events.append(
		Event.new(
			"shot",
			{
				"weapon_id": weapon.id,
				"target_id": target.id,
				"hit": true,
				"damage": damage,
				"hp": target.hp
			}
		)
	)
	# Exhausting a scripted boss is no kill a crew learns from.
	if (
		target.hp <= 0
		and not target is BossState
		and not Data.enemy(target.kind).get("no_reward", false)
	):
		var before := kitten.xp
		var kill_xp: int = EconomyData.breed(kitten.breed).get("xp_per_kill", 1)
		kitten.xp += kill_xp
		if before < EconomyData.VETERAN_XP and kitten.xp >= EconomyData.VETERAN_XP:
			s.events.append(Event.new("kitten_promoted", {"kitten": kitten.id, "xp": kitten.xp}))
	return damage


## A shot's interval, accuracy and damage after its modifiers (weapon_modifiers). Without
## global modifiers or shield walls those modifiers are fixed by the crew's experience and the
## target's armor and never expire, so the results are remembered for each such shot.
static func _shot_stats(
	s: RunState,
	weapon: ElementState,
	kitten: KittenState,
	target: EnemyState,
	reduction: int,
	aura: int,
	floor_trait: String
) -> Array[int]:
	var by_shot: Dictionary = {}
	var shot_key := 0
	var fixed := reduction <= 0 and not _shots_buffed(s)
	if fixed:
		var penalty := 0
		if kitten.xp < EconomyData.VETERAN_XP:
			var target_armor: Dictionary = Data.enemy(target.kind).get("armor", Data.NO_TRAITS)
			penalty = target_armor.get("rookie_penalty", 0)
		shot_key = ((FloorTrait.key(floor_trait) * 1_000 + kitten.xp) * 1_000 + penalty) * 1_000
		shot_key += weapon.level
		if not kitten.breed.is_empty() or aura != 0:
			if not _breed_slots.has(kitten.breed):
				_breed_slots[kitten.breed] = _breed_slots.size() + 1
			var slot: int = _breed_slots[kitten.breed]
			shot_key = (shot_key * 64 + slot) * 1_024 + aura
		by_shot = _fixed_shots.get(weapon.kind, {})
		if by_shot.is_empty():
			_fixed_shots[weapon.kind] = by_shot
		var known: Variant = by_shot.get(shot_key)
		if known != null:
			return known
	var profile: Dictionary = Data.WEAPONS[weapon.kind]
	var effects := weapon_modifiers(s, kitten, target, reduction, aura, floor_trait)
	var interval_ticks: int = profile.interval_ticks
	var accuracy_percent: int = profile.accuracy_percent
	var base_damage: int = profile.damage
	var stats: Array[int] = [
		Modifiers.resolve("interval", interval_ticks, effects, s.tick),
		Modifiers.resolve("accuracy", accuracy_percent, effects, s.tick),
		Modifiers.resolve(
			"damage", base_damage + Data.DAMAGE_PER_LEVEL * (weapon.level - 1), effects, s.tick
		),
	]
	if fixed:
		by_shot[shot_key] = stats
	return stats


## True while a global modifier changes a shot's interval, accuracy or damage. Others (spent
## buffs, or buffs on other stats such as the sushi's) leave every shot as it would be without.
static func _shots_buffed(s: RunState) -> bool:
	var held := Modifiers.held(s.modifiers, s.tick)
	return (
		not held.is_empty() and (held.has("damage") or held.has("accuracy") or held.has("interval"))
	)


## Damage to an enemy, or through its actor to a boss's body.
static func _hurt(s: RunState, target: EnemyState, amount: int) -> void:
	var body := target as BossState
	if body != null:
		Encounter.take_damage(s, body, amount)
	else:
		target.hp -= amount


static func weapon_catalog(excluded: Array = []) -> Dictionary:
	var base := Data.WEAPONS.duplicate(true)
	for kind: String in excluded:
		base.erase(kind)
	return {
		"base": base,
		"requires_crew": true,
		"range_metric": "manhattan",
		"damage_per_level_above_one": Data.DAMAGE_PER_LEVEL,
		"rookie_shield_damage_penalty": Data.ROOKIE_SHIELD_PENALTY,
		"veteran":
		{
			"min_xp": EconomyData.VETERAN_XP,
			"extra_interval_ticks": Data.VETERAN_EXTRA_INTERVAL,
			"extra_accuracy_percentage_points": Data.VETERAN_EXTRA_ACCURACY,
			"extra_damage": Data.VETERAN_EXTRA_DAMAGE,
			"prioritizes_shielded_targets": true,
		},
		"power_buff_extra_damage": Data.POWER_EXTRA_DAMAGE,
	}


static func _nearby(
	floor: FloorState, cell: int, radius: int, buckets: Dictionary
) -> Array[EnemyState]:
	var targets: Array[EnemyState] = []
	var width := floor.width
	var x := cell % width
	@warning_ignore("integer_division")
	var y := cell / width
	for row in range(maxi(0, y - radius), mini(floor.height - 1, y + radius) + 1):
		var span := radius - absi(row - y)
		for column in range(maxi(0, x - span), mini(width - 1, x + span) + 1):
			var nearby: Variant = buckets.get(row * width + column)
			if nearby != null:
				var found: Array = nearby
				targets.append_array(found)
	return targets


static func _fire(
	s: RunState, floor: FloorState, targets: Array[EnemyState], cover: Dictionary = {}
) -> void:
	var hidden: Dictionary = cover.get("hidden", _no_cover.hidden)
	var walls: Dictionary = cover.get("walls", _no_cover.walls)
	var buckets := {}
	# Small waves cost less to scan directly than to index by cell.
	if targets.size() >= 64:
		for target in targets:
			if not buckets.has(target.cell):
				buckets[target.cell] = []
			var bucket: Array = buckets[target.cell]
			bucket.append(target)
	# hits_flying is a flag stat: resolved once for weapons without it and once for those with it
	# (a buff such as salmon nigiri can set it for every weapon).
	var flying_without := Modifiers.resolve_held("hits_flying", 0, s.modifiers, s.tick)
	var flying_with := Modifiers.resolve_held("hits_flying", 1, s.modifiers, s.tick)
	for weapon in floor.elements:
		if not Data.WEAPONS.has(weapon.kind) or weapon.kitten < 0:
			continue
		if s.combat.ready.get(str(weapon.id), 0) > s.tick:
			continue
		var kitten := s.kittens[weapon.kitten]
		if kitten.injured_until > s.tick:
			continue
		var candidates := (
			targets
			if buckets.is_empty()
			else _nearby(floor, weapon.cell, Board.weapon_range(weapon.kind, weapon.level), buckets)
		)
		var best := _pick(
			s,
			floor,
			weapon,
			kitten,
			candidates,
			buckets.is_empty(),
			hidden,
			flying_with,
			flying_without
		)
		if best != null:
			var aura := _aura(s, floor, weapon) if s.ruleset.breeds else 0
			var dealt := _attack(
				s, weapon, kitten, best, _protection(s, floor, walls, best), aura, floor.trait_id
			)
			if dealt > 0 and not kitten.specialty.is_empty():
				_trick(s, floor, weapon, kitten, best, dealt, targets)
			if dealt > 0 and EconomyData.breed(kitten.breed).has("pierce"):
				_pierce(s, weapon, kitten, best, dealt, targets)


## The enemy a crewed weapon fires at among candidates (every enemy when scan, so their
## range is checked here; else those _nearby found in range), or null when none is eligible.
## Eligibility depends on cells, path positions, hit points and modifiers, never on movement
## progress, which only breaks ties between eligible targets.
static func _pick(
	s: RunState,
	floor: FloorState,
	weapon: ElementState,
	kitten: KittenState,
	candidates: Array[EnemyState],
	scan: bool,
	hidden: Dictionary,
	flying_with: int,
	flying_without: int
) -> EnemyState:
	var veteran := kitten.xp >= EconomyData.VETERAN_XP
	var best: EnemyState = null
	var best_score := -1_000_000
	var radius := Board.weapon_range(weapon.kind, weapon.level)
	var profile: Dictionary = Data.WEAPONS[weapon.kind]
	var weapon_flies: bool = profile.get("hits_flying", false)
	var hits_flying: bool = (flying_with if weapon_flies else flying_without) > 0
	var width := floor.width
	var x := weapon.cell % width
	@warning_ignore("integer_division")
	var y := weapon.cell / width
	for target in candidates:
		# Board.distance, inlined: this runs for every weapon and enemy each tick.
		@warning_ignore("integer_division")
		if (
			target.hp <= 0
			or (scan and absi(x - target.cell % width) + absi(y - target.cell / width) > radius)
		):
			continue
		var burrowed := hidden.has(target.id)
		if (
			(burrowed or (not hits_flying and Data.flies(target.kind)))
			and not _can_target(s, weapon, kitten, target, burrowed)
		):
			continue
		var score := target.progress - target.distance * 10_000
		if veteran and Data.enemy(target.kind).get("veteran_priority", false):
			score += 1_000_000
		if best == null or score > best_score or (score == best_score and target.id < best.id):
			best = target
			best_score = score
	return best


## The accuracy points other kittens' breed auras (BREEDS aura) add to a weapon: each crewed
## element within the aura's radius of it, other than the weapon itself, counts once.
static func _aura(s: RunState, floor: FloorState, weapon: ElementState) -> int:
	var bonus := 0
	for other in floor.elements:
		if other.kitten < 0 or other == weapon or other.cell < 0:
			continue
		var aura: Dictionary = EconomyData.breed(s.kittens[other.kitten].breed).get(
			"aura", EconomyData.NO_TRAITS
		)
		if aura.is_empty():
			continue
		var radius: int = aura.radius
		var accuracy: int = aura.accuracy
		if Board.distance(weapon.cell, other.cell, floor.width) <= radius:
			bonus += mini(100, accuracy)
	return mini(1_000, bonus)


## A pierce breed's hit (BREEDS pierce) also hurts the next ground enemies behind its target on
## the same path, each for the damage dealt. Bosses and flyers are never pierced.
static func _pierce(
	s: RunState,
	weapon: ElementState,
	kitten: KittenState,
	target: EnemyState,
	dealt: int,
	targets: Array[EnemyState]
) -> void:
	if target is BossState or Data.flies(target.kind) or target.path.is_empty():
		return
	var depth: int = EconomyData.breed(kitten.breed).pierce
	var target_place := target.index * 1_000_000 + target.progress
	var behind: Array[EnemyState] = []
	for other in targets:
		if (
			other.hp > 0
			and not other is BossState
			and not Data.flies(other.kind)
			and other.path == target.path
			and other.index * 1_000_000 + other.progress < target_place
		):
			behind.append(other)
	# Nearest first: the furthest along the path, then the lowest id.
	var nearer := func(a: EnemyState, b: EnemyState) -> bool:
		var a_place := a.index * 1_000_000 + a.progress
		var b_place := b.index * 1_000_000 + b.progress
		return a_place > b_place or (a_place == b_place and a.id < b.id)
	behind.sort_custom(nearer)
	for other: EnemyState in behind.slice(0, depth):
		_hurt(s, other, dealt)
		s.events.append(
			Event.new(
				"pierce_damage", {"weapon_id": weapon.id, "target_id": other.id, "damage": dealt}
			)
		)


## The boss specialist trick (EconomyData.SPECIALISTS) a kitten brings to its weapon, or none
## where the ruleset has no boss specialists.
static func _specialty(s: RunState, kitten: KittenState) -> Dictionary:
	if kitten.specialty.is_empty() or not s.ruleset.boss_specialists:
		return EconomyData.NO_TRAITS
	return EconomyData.SPECIALISTS.get(kitten.specialty, EconomyData.NO_TRAITS)


## True when a weapon may target an enemy the base rules keep it from: a burrowed one, or a
## flyer its profile cannot hit. A reach specialist's crew (Cord Cutter) reaches both.
static func _can_target(
	s: RunState, _weapon: ElementState, kitten: KittenState, target: EnemyState, burrowed: bool
) -> bool:
	var specialty := _specialty(s, kitten)
	if specialty.get("trick") != "reach":
		return false
	if burrowed:
		return specialty.burrowed
	return specialty.flying and Data.flies(target.kind)


## A specialist's trick after its weapon's hit on target dealt damage. targets are the enemies
## on the weapon's floor.
static func _trick(
	s: RunState,
	floor: FloorState,
	weapon: ElementState,
	kitten: KittenState,
	target: EnemyState,
	dealt: int,
	targets: Array[EnemyState]
) -> void:
	var specialty := _specialty(s, kitten)
	match specialty.get("trick"):
		"knockback":
			# Boss bodies keep to their scripted route; a repelled target is leaving anyway.
			if target is BossState or target.hp <= 0 or target.index == 0:
				return
			var tiles: int = specialty.tiles
			target.progress = 0
			_relocate(s, target, maxi(0, target.index - tiles))
		"splash":
			@warning_ignore("integer_division")
			var min_damage: int = specialty.min
			var percent: int = specialty.percent
			var radius: int = specialty.radius
			var damage := maxi(min_damage, dealt * percent / 100)
			var hit: Array[int] = []
			for other in targets:
				if (
					other != target
					and other.hp > 0
					and not Data.flies(other.kind)
					and Board.distance(target.cell, other.cell, floor.width) <= radius
				):
					_hurt(s, other, damage)
					hit.append(other.id)
			if not hit.is_empty():
				s.events.append(
					Event.new(
						"splash_damage",
						{
							"weapon_id": weapon.id,
							"cell": target.cell,
							"damage": damage,
							"target_ids": hit
						}
					)
				)


## Puts an enemy on another tile of its own path (knockback, a spring paw's fling, a scared
## mob's retreat) and reports the move.
static func _relocate(s: RunState, enemy: EnemyState, index: int) -> void:
	enemy.index = index
	enemy.distance = enemy.path.size() - 1 - index
	enemy.cell = enemy.path[index]
	# Pushed off a bouncer's tile, it is no longer held there.
	enemy.held_by = -1
	s.events.append(
		Event.new(
			"enemy_moved",
			{
				"id": enemy.id,
				"cell": enemy.cell,
				"index": index,
				"floor": s.floors.size() - 1,
				"burrowed": _burrowed(s, enemy)
			}
		)
	)


static func _damage_area(
	s: RunState,
	floor: FloorState,
	element: ElementState,
	effect: Dictionary,
	enemies: Array[EnemyState]
) -> void:
	var radius: int = effect.radius
	var damage: int = effect.base + effect.per_level * element.level
	var hit: Array[int] = []
	for other in enemies:
		if (
			other.hp > 0
			and not Data.flies(other.kind)
			and Board.distance(element.cell, other.cell, floor.width) <= radius
		):
			_hurt(s, other, damage)
			hit.append(other.id)
	var fields := {"element_id": element.id, "kind": element.kind, "cell": element.cell}
	fields.merge({"damage": damage, "target_ids": hit})
	s.events.append(Event.new("area_damage", fields))


## A gravity shelf drops: every ground mob within its radius stops for the effect's ticks. It
## spends its one drop of the wave (the recharge outlasts the wave).
static func _stun_area(
	s: RunState, floor: FloorState, tile: ElementState, effect: Dictionary
) -> void:
	var radius: int = effect.radius
	var ticks: int = effect.ticks
	var recharge: int = effect.recharge
	var hit: Array[int] = []
	for other in s.combat.enemies:
		if (
			other.hp > 0
			and not other is BossState
			and not Data.flies(other.kind)
			and Board.distance(tile.cell, other.cell, floor.width) <= radius
		):
			Modifiers.grant(other.modifiers, EnemyState.stun(s.tick + 1 + ticks), "replace")
			hit.append(other.id)
	s.combat.ready[str(tile.id)] = s.tick + recharge
	s.events.append(
		Event.new(
			"shelf_dropped",
			{"element_id": tile.id, "cell": tile.cell, "duration": ticks, "target_ids": hit}
		)
	)


## Applies a tile's on_enter effects to an enemy that just stepped onto it.
static func _enter(s: RunState, floor: FloorState, tile: ElementState, enemy: EnemyState) -> void:
	var key := str(tile.id)
	if s.combat.disarmed.has(key) or _is_stomped(s, tile):
		return
	var disarm := Abilities.ability(s, enemy.kind, "disarm")
	var disarm_kinds: Array = disarm.get("kinds", [])
	# A buff that lifts the disarm flag (tuna maki) keeps traps armed; the raccoon keeps its
	# attempt for a later trap.
	if (
		not disarm.is_empty()
		and not enemy.disarm_spent
		and disarm_kinds.has(tile.kind)
		and Modifiers.resolve_held("disarm", 1, s.modifiers, s.tick) > 0
	):
		enemy.disarm_spent = true
		s.combat.disarmed[key] = true
		s.events.append(
			Event.new(
				"trap_disarmed",
				{
					"kind": tile.kind,
					"cell": tile.cell,
					"enemy_kind": enemy.kind,
					"enemy_id": enemy.id,
					"element_id": tile.id
				}
			)
		)
		return
	if _stomp(s, tile, enemy):
		return
	for effect: Dictionary in EconomyData.element(tile.kind).get("on_enter", []):
		if s.combat.ready.get(key, 0) > s.tick:
			continue
		match effect.effect:
			"distract":
				var duration: int = effect.per_level * tile.level
				Modifiers.grant(
					enemy.modifiers, EnemyState.distraction(s.tick + 1 + duration), "replace"
				)
				var recharge: int = effect.recharge
				s.combat.ready[key] = s.tick + recharge
				s.events.append(
					Event.new(
						"lure_triggered",
						{
							"element_id": tile.id,
							"cell": tile.cell,
							"kind": enemy.kind,
							"enemy_id": enemy.id,
							"duration": duration
						}
					)
				)
			"fling":
				# A slow visitor can take longer to walk back than the paw takes to rearm.
				if enemy.entered.has(key):
					continue
				enemy.entered[key] = true
				var fling_tiles: int = effect.tiles
				var fling_step: int = effect.recharge_step
				var fling_recharge: int = effect.recharge - fling_step * (tile.level - 1)
				var flung := mini(fling_tiles, enemy.index)
				s.combat.ready[key] = s.tick + fling_recharge
				enemy.progress = 0
				_relocate(s, enemy, enemy.index - flung)
				s.events.append(
					Event.new(
						"enemy_flung",
						{
							"element_id": tile.id,
							"cell": tile.cell,
							"kind": enemy.kind,
							"enemy_id": enemy.id,
							"tiles": flung
						}
					)
				)
			"chew":
				var chew_ticks: int = effect.ticks
				var done: int = s.combat.chewing.get(key, s.tick + chew_ticks)
				if not s.combat.chewing.has(key):
					s.combat.chewing[key] = done
					s.events.append(
						Event.new(
							"pillow_chewing",
							{
								"element_id": tile.id,
								"cell": tile.cell,
								"kind": enemy.kind,
								"enemy_id": enemy.id,
								"ticks": chew_ticks
							}
						)
					)
				Modifiers.grant(enemy.modifiers, EnemyState.distraction(done), "replace")
			"nudge":
				if enemy.entered.has(key) or enemy is BossState:
					continue
				enemy.entered[key] = true
				var next_cell := Board.facing_cell(floor, tile.cell, tile.facing)
				var target := enemy.path.find(next_cell) if next_cell >= 0 else -1
				if target < 0 or target == enemy.index:
					continue
				enemy.progress = 0
				_relocate(s, enemy, target)
				s.events.append(
					Event.new(
						"rug_nudged",
						{
							"element_id": tile.id,
							"cell": tile.cell,
							"kind": enemy.kind,
							"enemy_id": enemy.id,
							"to_cell": next_cell
						}
					)
				)
			"scare":
				if enemy.entered.has(key):
					continue
				enemy.entered[key] = true
				var scare_ticks: int = effect.ticks
				enemy.scared_until = s.tick + 1 + scare_ticks
				s.events.append(
					Event.new(
						"enemy_scared",
						{
							"element_id": tile.id,
							"cell": tile.cell,
							"kind": enemy.kind,
							"enemy_id": enemy.id,
							"ticks": scare_ticks
						}
					)
				)
			"scratch":
				if enemy.entered.has(key):
					continue
				enemy.entered[key] = true
				var scratch_ticks: int = effect.ticks
				var scratch_damage: int = effect.damage
				Modifiers.grant(
					enemy.modifiers, EnemyState.distraction(s.tick + 1 + scratch_ticks), "replace"
				)
				_hurt(s, enemy, scratch_damage)
				s.events.append(
					Event.new(
						"enemy_scratched",
						{
							"element_id": tile.id,
							"cell": tile.cell,
							"kind": enemy.kind,
							"enemy_id": enemy.id,
							"ticks": scratch_ticks,
							"damage": scratch_damage
						}
					)
				)
			"stun_area":
				if not enemy is BossState:
					_stun_area(s, floor, tile, effect)
			"damage_area":
				var area_recharge: int = effect.recharge
				s.combat.ready[key] = s.tick + area_recharge
				_damage_area(s, floor, tile, effect, s.combat.enemies)


## True while a slipper's stomp holds the trap flat: it neither triggers nor slows anyone.
static func _is_stomped(s: RunState, tile: ElementState) -> bool:
	var stomped := s.combat.stomped
	return not stomped.is_empty() and stomped.get(str(tile.id), 0) > s.tick


## A stomping enemy's first trap (a tile that slows or triggers) is stomped flat for the
## ability's ticks. The enemy keeps its attempt while a buff lifts the disarm flag (tuna maki).
## Returns true when it stomped the trap, which then has no effect on it.
static func _stomp(s: RunState, tile: ElementState, enemy: EnemyState) -> bool:
	var stomp := Abilities.ability(s, enemy.kind, "stomp")
	if stomp.is_empty() or enemy.disarm_spent:
		return false
	var traits := EconomyData.element(tile.kind)
	if not (traits.has("on_enter") or traits.has("tile_speed")):
		return false
	if Modifiers.resolve_held("disarm", 1, s.modifiers, s.tick) <= 0:
		return false
	var stomp_ticks: int = stomp.ticks
	enemy.disarm_spent = true
	s.combat.stomped[str(tile.id)] = s.tick + stomp_ticks
	s.events.append(
		Event.new(
			"trap_stomped",
			{
				"kind": tile.kind,
				"cell": tile.cell,
				"enemy_kind": enemy.kind,
				"enemy_id": enemy.id,
				"element_id": tile.id,
				"until": s.tick + stomp_ticks
			}
		)
	)
	return true


## Traps whose stomp has run out work again, announced once each. Runs at the start of a tick
## only while some trap is stomped; fast_forward() stops short of each recovery tick.
static func _recover_stomped(s: RunState) -> void:
	var recovered: Array[String] = []
	for key: String in s.combat.stomped:
		if s.combat.stomped[key] <= s.tick:
			recovered.append(key)
	for key in recovered:
		s.combat.stomped.erase(key)
		for floor in s.floors:
			for element in floor.elements:
				if str(element.id) == key:
					s.events.append(
						Event.new(
							"trap_recovered",
							{"kind": element.kind, "cell": element.cell, "element_id": element.id}
						)
					)


## Pillow walls whose chewing is done are gone, announced once each. Runs at the start of a tick
## only while some wall is being chewed; fast_forward() stops short of each finishing tick.
static func _finish_chewing(s: RunState) -> void:
	var finished: Array[String] = []
	for key: String in s.combat.chewing:
		if s.combat.chewing[key] <= s.tick:
			finished.append(key)
	for key in finished:
		s.combat.chewing.erase(key)
		for floor in s.floors:
			for element: ElementState in floor.elements.duplicate():
				if str(element.id) == key:
					s.events.append(
						Event.new("pillow_chewed", {"element_id": element.id, "cell": element.cell})
					)
					Economy.destroy(s, floor, element, false, "chewed")


## The crewed, fit holding element (cushion bouncer) with this id, or null.
static func _holder(s: RunState, tiles: Dictionary, cell: int, id: int = -1) -> ElementState:
	var tile: ElementState = tiles.get(cell)
	if tile == null or (id >= 0 and tile.id != id) or tile.kitten < 0:
		return null
	if (
		not EconomyData.element(tile.kind).has("holds")
		or s.kittens[tile.kitten].injured_until > s.tick
	):
		return null
	return tile


## A mob stepping onto a crewed bouncer with room stops there until repelled.
static func _try_hold(s: RunState, tiles: Dictionary, enemy: EnemyState) -> void:
	var route: String = Data.ENEMIES[enemy.kind].route
	if route == "flying" or route == "climb" or enemy.hp <= 0:
		return
	var holder := _holder(s, tiles, enemy.cell)
	if holder == null:
		return
	var held := 0
	for other in s.combat.enemies:
		if other.held_by == holder.id and other.hp > 0:
			held += 1
	var holds: Dictionary = EconomyData.element(holder.kind).holds
	var capacity: int = holds.capacity
	var extra: int = EconomyData.breed(s.kittens[holder.kitten].breed).get("hold_bonus", 0)
	capacity += extra
	if held >= capacity:
		return
	enemy.held_by = holder.id
	s.events.append(
		Event.new(
			"enemy_held",
			{"element_id": holder.id, "cell": holder.cell, "kind": enemy.kind, "id": enemy.id}
		)
	)


## Each crewed bouncer's kitten swipes every mob it holds, on its own timer.
static func _swipe(s: RunState, floor: FloorState, enemies: Array[EnemyState]) -> void:
	# Only an element holding a mob can swipe, and on most ticks none holds one.
	var holding := false
	for enemy in enemies:
		if enemy.held_by >= 0:
			holding = true
			break
	if not holding:
		return
	for element in floor.elements:
		var holds: Dictionary = EconomyData.element(element.kind).get(
			"holds", EconomyData.NO_TRAITS
		)
		if (
			holds.is_empty()
			or element.kitten < 0
			or s.kittens[element.kitten].injured_until > s.tick
		):
			continue
		var key := str(element.id)
		if s.combat.ready.get(key, 0) > s.tick:
			continue
		var swipe_damage: int = holds.damage
		var swipe_interval: int = holds.interval
		var hit: Array[int] = []
		for enemy in enemies:
			if enemy.held_by == element.id and enemy.hp > 0:
				enemy.hp -= swipe_damage
				hit.append(enemy.id)
		if not hit.is_empty():
			s.combat.ready[key] = s.tick + swipe_interval
			s.events.append(
				Event.new(
					"bouncer_swipe",
					{"element_id": element.id, "damage": swipe_damage, "target_ids": hit}
				)
			)


## A mob kind's movement traits, built once from the constant ENEMIES table: its abilities,
## whether it flies, its stride in movement units and whether it climbs walls.
static var _mobs: Dictionary = {}
## The speed modifier of a tile kind and level, or null, built once since derived ones never change.
static var _tile_modifiers: Dictionary = {}


static func _mob(kind: String) -> Array:
	var traits: Variant = _mobs.get(kind)
	if traits == null:
		var mob: Dictionary = Data.ENEMIES[kind]
		var stride: int = mob.stride
		traits = [
			mob.get("ability", Data.NO_TRAITS),
			Data.flies(kind),
			stride * MOVEMENT_UNIT,
			mob.route == "climb"
		]
		_mobs[kind] = traits
	return traits


static func _tile_modifier(s: RunState, tile: ElementState) -> ModifierState:
	var tile_speed: Dictionary = EconomyData.element(tile.kind).get(
		"tile_speed", EconomyData.NO_TRAITS
	)
	var min_speed: int = tile_speed.get("min", 0)
	if not tile_speed.is_empty():
		# Global tile_speed modifiers (tuna maki) scale the tile's percent before its min applies.
		var base: int = tile_speed.base + tile_speed.per_level * (tile.level - 1)
		var percent: int = Modifiers.resolve_held("tile_speed", base, s.modifiers, s.tick)
		# The battlefield's trait (cluttered) scales it too.
		var top_floor: FloorState = s.floors.back()
		percent = FloorTrait.resolve(top_floor.trait_id, "tile_speed", percent)
		if percent != base:
			return Modifiers.derived(
				"speed", "set", maxi(min_speed, percent), "enemy", "tile_speed"
			)
	var by_level: Dictionary = _tile_modifiers.get(tile.kind, {})
	if by_level.is_empty():
		_tile_modifiers[tile.kind] = by_level
	if by_level.has(tile.level):
		return by_level[tile.level]
	var modifier: ModifierState = null
	if not tile_speed.is_empty():
		var level_speed: int = tile_speed.base + tile_speed.per_level * (tile.level - 1)
		modifier = Modifiers.derived(
			"speed", "set", maxi(min_speed, level_speed), "enemy", "tile_speed"
		)
	by_level[tile.level] = modifier
	return modifier


## The stride (movement units per tile) of the enemy _speed() last measured.
static var _stride := 0


## How far an enemy moves this tick, in movement units, or 0 or less when it does not move
## (stopped by its own modifiers, at its path's end or defeated). Sets _stride to the units
## its current tile takes. It reads no state a quiet tick changes (see fast_forward()), so a
## speed holds until the enemy steps, a modifier starts or ends, or the tile changes.
## The caller handles a bouncer's hold first.
static func _speed(s: RunState, enemy: EnemyState, tiles: Dictionary) -> int:
	if (
		not enemy.modifiers.is_empty()
		and Modifiers.resolve("speed", MOVEMENT_UNIT, enemy.modifiers, s.tick) <= 0
	):
		return 0
	if enemy.index >= enemy.path.size() - 1 or enemy.hp <= 0:
		return 0
	var mob := _mob(enemy.kind)
	var abilities: Dictionary = mob[0] if s.ruleset.mob_abilities else Data.NO_TRAITS
	var burrow: Dictionary = abilities.get("burrow", Data.NO_TRAITS)
	var tile: ElementState = null if mob[1] else tiles.get(enemy.cell)
	# Speed modifiers: the tile it stands on, global ones (the slow consumable), its own
	# (a lure's hold) and its sprint.
	var tile_modifier: ModifierState = null
	if (
		tile != null
		and not s.combat.disarmed.has(str(tile.id))
		and not _is_stomped(s, tile)
		and not _burrowed(s, enemy, burrow)
	):
		tile_modifier = _tile_modifier(s, tile)
	var sprint_modifier: ModifierState = null
	var sprint: Dictionary = abilities.get("sprint", Data.NO_TRAITS)
	var sprint_every: int = sprint.get("every", 0)
	# A buff that lifts the sprint flag (unagi roll) keeps mice from sprinting.
	if (
		not sprint.is_empty()
		and (enemy.index + 1) % (sprint_every + 1) == 0
		and Modifiers.resolve_held("sprint", 1, s.modifiers, s.tick) > 0
	):
		var sprint_percent: int = sprint.speed_percent
		sprint_modifier = Modifiers.derived(
			"speed", "mul_percent", sprint_percent, "enemy", "sprint"
		)
	# A sock whose partner was repelled runs faster (the pair ability's speed_percent).
	var pair: Dictionary = abilities.get("pair", Data.NO_TRAITS)
	var haste_modifier: ModifierState = null
	if enemy.hasted and not pair.is_empty():
		var pair_percent: int = pair.speed_percent
		haste_modifier = Modifiers.derived("speed", "mul_percent", pair_percent, "enemy", "pair")
	var global: bool = Modifiers.held(s.modifiers, s.tick).has("speed")
	var battlefield: FloorState = s.floors.back()
	var floor_modifiers := FloorTrait.effects(battlefield.trait_id)
	var speed := MOVEMENT_UNIT
	# Most enemies on most ticks hold at most the tile's set and the sprint's mul_percent, which
	# the pipeline's order applies in that order, so a list is built only when there is more.
	if not global and enemy.modifiers.is_empty() and floor_modifiers.is_empty():
		if tile_modifier != null:
			speed = Modifiers.apply("speed", speed, tile_modifier)
		if sprint_modifier != null:
			speed = Modifiers.apply("speed", speed, sprint_modifier)
		if haste_modifier != null:
			speed = Modifiers.apply("speed", speed, haste_modifier)
	else:
		var effects: Array[ModifierState] = []
		if tile_modifier != null:
			effects.append(tile_modifier)
		if sprint_modifier != null:
			effects.append(sprint_modifier)
		if haste_modifier != null:
			effects.append(haste_modifier)
		if global:
			effects.append_array(s.modifiers)
		effects.append_array(floor_modifiers)
		effects.append_array(enemy.modifiers)
		speed = Modifiers.resolve("speed", MOVEMENT_UNIT, effects, s.tick)
	var stride: int = mob[2]
	var tile_kind := "" if tile == null else tile.kind
	var wall := tile != null and Board.blocks(tile.kind, s.ruleset.weapons_block_path, tile.open)
	if mob[3] and (wall or EconomyData.element(tile_kind).has("holds")):
		# A buff on climb_wall_percent (unagi roll) makes the walls slower to cross.
		var wall_percent := Modifiers.resolve_held(
			"climb_wall_percent", Data.CLIMB_WALL_PERCENT, s.modifiers, s.tick
		)
		@warning_ignore("integer_division")
		stride = stride * wall_percent / 100
	_stride = stride
	return speed


static func _move(s: RunState, floor: FloorState, enemy: EnemyState, tiles: Dictionary) -> void:
	# An enemy its own modifiers stop (a lure's hold) stays put before a bouncer's hold is checked.
	if (
		not enemy.modifiers.is_empty()
		and Modifiers.resolve("speed", MOVEMENT_UNIT, enemy.modifiers, s.tick) <= 0
	):
		return
	if enemy.held_by >= 0:
		if _holder(s, tiles, enemy.cell, enemy.held_by) != null:
			return
		enemy.held_by = -1
	var speed := _speed(s, enemy, tiles)
	# An enemy slowed to a stop does not move.
	if speed <= 0:
		return
	if enemy.scared_until > s.tick:
		# A scared enemy (suspicious cucumber) walks back at its usual pace and enters no tile.
		if enemy.index == 0:
			return
		enemy.progress += speed
		if enemy.progress >= _stride:
			enemy.progress -= _stride
			_relocate(s, enemy, enemy.index - 1)
		return
	enemy.progress += speed
	if enemy.progress < _stride:
		return
	var path := enemy.path
	enemy.index += 1
	enemy.progress -= _stride
	enemy.distance = path.size() - 1 - enemy.index
	enemy.cell = path[enemy.index]
	var mob := _mob(enemy.kind)
	var abilities: Dictionary = mob[0] if s.ruleset.mob_abilities else Data.NO_TRAITS
	var burrow: Dictionary = abilities.get("burrow", Data.NO_TRAITS)
	var underground := _burrowed(s, enemy, burrow)
	s.events.append(
		Event.new(
			"enemy_moved",
			{
				"id": enemy.id,
				"cell": enemy.cell,
				"index": enemy.index,
				"floor": s.floors.size() - 1,
				"burrowed": underground
			}
		)
	)
	if mob[1] or underground:
		return
	_try_hold(s, tiles, enemy)
	var tile: ElementState = tiles.get(enemy.cell)
	if tile != null:
		_enter(s, floor, tile, enemy)
	_threaten_crews(s, floor, enemy)


# Combat injury: each mob rolls once per crewed weapon it steps next to.
static func _threaten_crews(s: RunState, floor: FloorState, enemy: EnemyState) -> void:
	var enemy_def: Dictionary = Data.ENEMIES[enemy.kind]
	var chance: int = enemy_def.get("injury_percent", 0)
	if chance <= 0 or enemy.hp <= 0 or not s.ruleset.combat_injuries:
		return
	chance = FloorTrait.resolve(floor.trait_id, "injury_chance", chance)
	for weapon in floor.elements:
		if weapon.kitten < 0 or weapon.cell < 0 or not Data.WEAPONS.has(weapon.kind):
			continue
		if Board.distance(weapon.cell, enemy.cell, floor.width) > 1:
			continue
		var key := str(weapon.id)
		if enemy.threatened.has(key):
			continue
		enemy.threatened[key] = true
		if _warded(floor, weapon.cell):
			continue
		if injury_roll(s, enemy.id, weapon.id) < chance:
			Economy.injure(s, weapon.kitten, weapon.id)


## True when a bunker (injury_ward) stands within its radius of the cell.
static func _warded(floor: FloorState, cell: int) -> bool:
	for element in floor.elements:
		var ward: Dictionary = EconomyData.element(element.kind).get(
			"injury_ward", EconomyData.NO_TRAITS
		)
		if ward.is_empty() or element.cell < 0:
			continue
		var radius: int = ward.radius
		if Board.distance(element.cell, cell, floor.width) <= radius:
			return true
	return false


static func tiles(floor: FloorState) -> Dictionary:
	var result := {}
	for element in floor.elements:
		result[element.cell] = element
	return result


static func _split(
	s: RunState, parent: EnemyState, split: Dictionary, survivors: Array[EnemyState]
) -> void:
	var count: int = split.count
	var kind: String = split.kind
	var split_def: Dictionary = Data.ENEMIES[kind]
	var hp: int = split_def.hp
	if split.get("scale_hp", true):
		hp += WavePlan._difficulty_wave(s) - 1
	else:
		# A buff on split_stamina (ebi nigiri) halves the listed stamina of leftovers, never
		# below 1.
		var percent := Modifiers.resolve_held("split_stamina", 100, s.modifiers, s.tick)
		@warning_ignore("integer_division")
		hp = maxi(1, hp * percent / 100)
	for _offset in range(count):
		var fragment := parent.copy()
		fragment.kind = kind
		fragment.id = s.combat.schedule.size() + s.combat.bosses.size() + s.combat.spawned_extra
		s.combat.spawned_extra += 1
		fragment.hp = hp
		# Only the Dustball's own fragments count for its challenge, not motes they split into.
		fragment.dustball_fragment = s.ruleset.is_dustball(parent.kind)
		fragment.disarm_spent = false
		fragment.entered.clear()
		fragment.scared_until = 0
		fragment.partner = -1
		fragment.hasted = false
		fragment.threatened.clear()
		survivors.append(fragment)
		s.events.append(
			Event.new(
				"enemy_spawned",
				{
					"id": fragment.id,
					"kind": kind,
					"cell": fragment.cell,
					"floor": s.floors.size() - 1,
					"hp": fragment.hp
				}
			)
		)
	var split_event: String = split.event
	s.events.append(Event.new(split_event, {"count": count, "id": parent.id}))


## Spawns the next scheduled enemy once its tick comes (one per tick).
static func _spawn(s: RunState, routes: Dictionary) -> void:
	var combat := s.combat
	var floor: FloorState = s.floors.back()
	if combat.next < combat.schedule.size():
		var spawn := combat.schedule[combat.next]
		if spawn.at <= combat.elapsed:
			var spawn_def: Dictionary = Data.ENEMIES[spawn.kind]
			var mode: String = spawn_def.route
			var enemy := EnemyState.new(
				spawn.id, spawn.kind, spawn.entry, WavePlan.spawn_hp(s, spawn.kind)
			)
			var path_routes := routes
			if mode == "smart":
				# A buff on route_cost_percent (catnip scent) makes a smart mob that spawns
				# under it weigh wrappers and lures heavier; the cached routes stay as they are.
				var cost_percent := Modifiers.resolve_held(
					"route_cost_percent", 100, s.modifiers, s.tick
				)
				if cost_percent != 100:
					path_routes = Board.routes(floor, cost_percent, s.ruleset.weapons_block_path)
			enemy.path = (
				Board.flight(floor, spawn.entry)
				if mode == "flying"
				else path_routes["%s:%d" % [mode, spawn.entry]]
			)
			enemy.distance = enemy.path.size() - 1
			enemy.partner = spawn.partner
			enemy.hasted = spawn.hasted
			combat.enemies.append(enemy)
			combat.next += 1
			s.events.append(
				Event.new(
					"enemy_spawned",
					{
						"id": enemy.id,
						"kind": enemy.kind,
						"cell": enemy.cell,
						"floor": s.floors.size() - 1,
						"hp": enemy.hp
					}
				)
			)


## Every crewed weapon fires at what is on its floor: the regular enemies on the top floor
## and the bodies of the actors that can be targeted, wherever they are.
static func _fire_all(s: RunState, acting: Array[ActorContext]) -> void:
	var combat := s.combat
	var top := s.floors.size() - 1
	if acting.is_empty():
		# With nothing to shoot at, no weapon fires.
		if not combat.enemies.is_empty():
			_fire(s, s.floors[top], combat.enemies, _cover(s, combat.enemies))
		return
	var bodies := {}
	for context in acting:
		if context.body != null and context.module.targetable(context):
			if not bodies.has(context.body.floor):
				bodies[context.body.floor] = []
			var floor_bodies: Array = bodies[context.body.floor]
			floor_bodies.append(context.body)
	var floors := bodies.keys()
	if not floors.has(top):
		floors.append(top)
	floors.sort()
	for floor_index: int in floors:
		var targets: Array[EnemyState] = []
		var cover := {}
		if floor_index == top:
			targets = combat.enemies
			cover = _cover(s, combat.enemies)
			if bodies.has(top):
				targets = combat.enemies.duplicate()
				var top_bodies: Array = bodies[top]
				targets.append_array(top_bodies)
		else:
			var floor_targets: Array = bodies[floor_index]
			targets.assign(floor_targets)
		if not targets.is_empty():
			_fire(s, s.floors[floor_index], targets, cover)


## Removes defeated and leaked enemies: kills, splits, leaks and settling.
static func _resolve_enemies(s: RunState, all: Array[ActorContext]) -> void:
	var combat := s.combat
	var survivors: Array[EnemyState] = []
	for enemy in combat.enemies:
		if enemy.hp <= 0:
			if not Data.enemy(enemy.kind).get("no_reward", false):
				combat.kills += 1
			var pair := Abilities.ability(s, enemy.kind, "pair")
			if not pair.is_empty():
				_haste_partner(s, enemy)
			var dead_def: Dictionary = Data.ENEMIES[enemy.kind]
			var on_death: Dictionary = dead_def.get("on_death", Data.NO_TRAITS)
			var split := Abilities.ability(s, enemy.kind, "split")
			s.events.append(
				Event.new(
					"enemy_removed",
					{
						"id": enemy.id,
						"reason":
						(
							Event.SPLIT
							if on_death.has("split") or not split.is_empty()
							else Event.KILLED
						)
					}
				)
			)
			if on_death.has("split"):
				var on_death_split: Dictionary = on_death.split
				_split(s, enemy, on_death_split, survivors)
			if not split.is_empty():
				_split(s, enemy, split, survivors)
		elif enemy.distance <= 0 and _settle(s, enemy):
			survivors.append(enemy)
		elif enemy.distance <= 0:
			combat.leaks += 1
			var leaked_def: Dictionary = Data.ENEMIES[enemy.kind]
			var steals: int = leaked_def.get("steals_fish", 0)
			if steals > 0:
				# A buff on steals_fish (tamago) can leave the thief empty-handed; it still escapes.
				var taken := mini(
					Modifiers.resolve_held("steals_fish", steals, s.modifiers, s.tick), s.fish
				)
				s.fish -= taken
				s.events.append(
					Event.new(
						"fish_stolen",
						{"kind": enemy.kind, "fish": taken, "left": s.fish, "id": enemy.id}
					)
				)
			var comfort_before := s.comfort
			var leak_damage: int = leaked_def.leak
			s.comfort = maxi(0, s.comfort - leak_damage)
			if steals <= 0:
				s.events.append(
					Event.new(
						"enemy_arrived",
						{
							"kind": enemy.kind,
							"comfort": s.comfort,
							"id": enemy.id,
							"lost": comfort_before - s.comfort
						}
					)
				)
			s.events.append(Event.new("enemy_removed", {"id": enemy.id, "reason": Event.LEAKED}))
			Encounter.enemy_leaked(all, enemy)
		else:
			survivors.append(enemy)
	combat.enemies = survivors


## A repelled sock's partner, on the board or still to spawn, moves faster for the rest of the
## wave. A partner already defeated or leaked is not affected.
static func _haste_partner(s: RunState, fallen: EnemyState) -> void:
	var combat := s.combat
	var partner_id := fallen.partner
	var found := false
	for other in combat.enemies:
		if other.id == partner_id and other.hp > 0:
			other.hasted = true
			found = true
	if not found and partner_id >= combat.next and partner_id < combat.schedule.size():
		combat.schedule[partner_id].hasted = true
		found = true
	if found:
		var pair := Abilities.ability(s, fallen.kind, "pair")
		var speed_percent: int = pair.speed_percent
		s.events.append(
			Event.new(
				"sock_partner_hastened",
				{"id": fallen.id, "partner": partner_id, "speed_percent": speed_percent}
			)
		)


## A settle-in enemy on the Nap Spot stays and drains comfort until repelled. Returns true
## while it stays; false for enemies without the ability, which leak as usual.
static func _settle(s: RunState, enemy: EnemyState) -> bool:
	var settle := Abilities.ability(s, enemy.kind, "settle_in")
	if settle.is_empty():
		return false
	# A buff on settle_drain (tamago) softens each drain, never below 1.
	var settle_drain: int = settle.drain
	var settle_interval: int = settle.interval
	var drain := Modifiers.resolve_held("settle_drain", settle_drain, s.modifiers, s.tick)
	if enemy.settled_drain_at == 0:
		enemy.settled_drain_at = s.tick + settle_interval
		s.combat.leaks += 1
		s.events.append(
			Event.new(
				"enemy_settled",
				{"kind": enemy.kind, "drain": drain, "interval": settle_interval, "id": enemy.id}
			)
		)
	elif s.tick >= enemy.settled_drain_at:
		enemy.settled_drain_at += settle_interval
		s.comfort = maxi(0, s.comfort - drain)
	return true


## One combat tick: spawn, move, actors, fire, resolve. Returns "" while the wave goes on,
## otherwise "failure", "cleared" or "victory".
static func tick(s: RunState, routes: Dictionary, tile_cache: Variant = null) -> String:
	var combat := s.combat
	var comfort_before := s.comfort
	combat.elapsed += 1
	# A buff holds while its expiry tick is ahead, so it ends on that tick.
	if not s.modifiers.is_empty():
		for kind in Modifiers.ending(s.modifiers, s.tick):
			s.events.append(Event.new("buff_ended", {"kind": kind}))
	if not combat.stomped.is_empty():
		_recover_stomped(s)
	if not combat.chewing.is_empty():
		_finish_chewing(s)
	var all := Encounter.contexts(s)
	var acting := Encounter.acting(all)
	var floor: FloorState = s.floors.back()
	var floor_tiles: Dictionary = tiles(floor) if tile_cache == null else tile_cache
	_spawn(s, routes)
	for enemy in combat.enemies:
		_move(s, floor, enemy, floor_tiles)
	for context in acting:
		var outcome: String = context.module.tick(context)
		if not outcome.is_empty():
			return outcome
	# An actor may have removed a structure: its cell stops being a tile.
	if tile_cache != null and floor_tiles.size() != floor.elements.size():
		floor_tiles.clear()
		for element in floor.elements:
			floor_tiles[element.cell] = element
	_fire_all(s, acting)
	_swipe(s, floor, combat.enemies)
	_resolve_enemies(s, all)
	for context in acting:
		var outcome: String = context.module.resolve(context)
		if not outcome.is_empty():
			return outcome
	if s.comfort == 0:
		return "failure"
	_warn_low_comfort(s, comfort_before)
	if (
		combat.next == combat.schedule.size()
		and combat.enemies.is_empty()
		and Encounter.all_done(all)
	):
		return "victory" if s.is_finale() else "cleared"
	return ""


## Announces comfort falling to or below a warning threshold on this tick (comfort_low), once
## per crossing, naming the comfort consumable and the player's stock of it. It reads only this
## tick's comfort change, and quiet ticks (fast_forward()) never change comfort, so skipping
## them cannot move or drop the warning.
static func _warn_low_comfort(s: RunState, before: int) -> void:
	if s.comfort >= before:
		return
	var crossed := -1
	for percent: int in TowerData.COMFORT_WARNING_PERCENTS:
		@warning_ignore("integer_division")
		var threshold := TowerData.MAX_COMFORT * percent / 100
		if s.comfort <= threshold and before > threshold and (crossed < 0 or threshold < crossed):
			crossed = threshold
	if crossed < 0:
		return
	var item := Economy.comfort_consumable(s)
	var stock: int = s.consumables.get(item, 0) if not item.is_empty() else 0
	s.events.append(
		Event.new(
			"comfort_low",
			{"comfort": s.comfort, "threshold": crossed, "item": item, "stock": stock}
		)
	)


## Off only to compare against plain stepping (tests/fast_forward.gd).
static var fast_forward_enabled := true


## Plays the run's next quiet ticks at once and returns how many, up to limit, or 0 when
## the next tick may not be quiet. A quiet tick changes nothing but the tick counters and
## the movement progress of enemies that do not reach their next tile: nothing spawns,
## steps, fires, swipes, settles, leaks, produces or recovers, no modifier starts or ends
## and no actor acts. On such ticks each enemy's speed and each weapon's targets stay as
## they are, so k quiet ticks equal k calls of tick() and Economy.produce(), event for event.
## Anything this does not prove quiet (an acting actor, a held mob) is stepped as usual.
static func fast_forward(s: RunState, tiles: Dictionary, limit: int) -> int:
	var combat := s.combat
	if (
		not fast_forward_enabled
		or limit <= 0
		or combat == null
		or s.phase != "COMBAT"
		or s.comfort == 0
	):
		return 0
	var now := s.tick
	# The ticks this may cover are now + 1 to now + quiet.
	var quiet := limit
	if combat.next < combat.schedule.size():
		quiet = mini(quiet, combat.schedule[combat.next].at - combat.elapsed - 1)
	elif combat.enemies.is_empty():
		return 0
	quiet = _before(quiet, now, s.recovery_due)
	quiet = _before(quiet, now, s.production_due)
	for modifier in s.modifiers:
		quiet = _before(quiet, now, modifier.until_tick)
	# A stomped trap works again, and tile speeds change, on the tick its stomp ends.
	for stomped_until: int in combat.stomped.values():
		quiet = _before(quiet, now, stomped_until)
	for chewed_until: int in combat.chewing.values():
		quiet = _before(quiet, now, chewed_until)
	if quiet <= 0 or not Encounter.acting(Encounter.contexts(s)).is_empty():
		return 0
	var speeds := PackedInt64Array()
	speeds.resize(combat.enemies.size())
	for index in range(combat.enemies.size()):
		var enemy := combat.enemies[index]
		# A scared mob walks backward each tick (see _move), so its quiet span is not bounded.
		if enemy.held_by >= 0 or enemy.hp <= 0 or enemy.scared_until > now:
			return 0
		for modifier in enemy.modifiers:
			quiet = _before(quiet, now, modifier.until_tick)
		if quiet <= 0:
			return 0
		if enemy.distance <= 0:
			# Only a settled mob stays on the Nap Spot without acting until its next drain.
			if (
				enemy.settled_drain_at == 0
				or Abilities.ability(s, enemy.kind, "settle_in").is_empty()
			):
				return 0
			quiet = _before(quiet, now, enemy.settled_drain_at)
		# With no modifier boundary ahead, the speed measured now holds for every covered tick.
		var speed := _speed(s, enemy, tiles)
		if speed > 0:
			# It steps on the first tick its progress reaches the stride: ceil((stride - progress) / speed).
			@warning_ignore("integer_division")
			quiet = mini(quiet, (_stride - enemy.progress + speed - 1) / speed - 1)
			speeds[index] = speed
		if quiet <= 0:
			return 0
	quiet = _until_shot(s, tiles, quiet)
	if quiet <= 0:
		return 0
	for index in range(combat.enemies.size()):
		combat.enemies[index].progress += speeds[index] * quiet
	combat.elapsed += quiet
	s.tick += quiet
	return quiet


## quiet, cut so the covered ticks (now + 1 onward) end before tick at, the first tick that
## acts on at (a due time, a drain, a modifier's end). at below now + 1 is behind and ignored.
static func _before(quiet: int, now: int, at: int) -> int:
	if at > now:
		return mini(quiet, at - now - 1)
	return quiet


## quiet, cut so the covered ticks end before any crewed weapon on the top floor fires.
static func _until_shot(s: RunState, _tiles: Dictionary, quiet: int) -> int:
	var floor: FloorState = s.floors.back()
	var enemies := s.combat.enemies
	if enemies.is_empty():
		return quiet
	var cover := _cover(s, enemies)
	var hidden: Dictionary = cover.get("hidden", _no_cover.hidden)
	var flying_without := Modifiers.resolve_held("hits_flying", 0, s.modifiers, s.tick)
	var flying_with := Modifiers.resolve_held("hits_flying", 1, s.modifiers, s.tick)
	var now := s.tick
	for weapon in floor.elements:
		if not Data.WEAPONS.has(weapon.kind) or weapon.kitten < 0:
			continue
		var kitten := s.kittens[weapon.kitten]
		# It fires on the first tick it is ready and its crew fit, if it has a target then.
		var ready_tick: int = s.combat.ready.get(str(weapon.id), 0)
		var due := maxi(ready_tick, kitten.injured_until)
		if due - now - 1 >= quiet:
			continue
		if (
			_pick(s, floor, weapon, kitten, enemies, true, hidden, flying_with, flying_without)
			!= null
		):
			quiet = maxi(0, due - now - 1)
			if quiet == 0:
				return 0
	return quiet
