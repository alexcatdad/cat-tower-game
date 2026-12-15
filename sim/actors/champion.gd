extends "res://sim/actors/actor.gd"
## An actor that fields one regular enemy, its champion, and stakes a reward on it: the
## optional boss challenges (the Great Dustball, the Squirrel Kingpin, the Moth Queen). The
## champion walks or flies, splits and suffers traps like any regular enemy; this module adds
## it and its escort to the schedule, hatches what it hatches, and keeps the challenge's score
## in the run's challenge state. See the champion fields in definitions/actors.gd.

const Board = preload("res://sim/board.gd")
const CombatData = preload("res://definitions/combat.gd")
const Combat = preload("res://sim/combat.gd")
const DustballState = preload("res://sim/state/dustball_state.gd")
const Economy = preload("res://sim/economy.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const EconomyData = preload("res://definitions/economy.gd")
const WavePlan = preload("res://sim/wave_plan.gd")


func spawns(ctx: ActorContext, first_id: int) -> Array[SpawnState]:
	var result: Array[SpawnState] = []
	if _scheduled(ctx):
		var entry: int = ctx.s.floors.back().entries[0]
		var kinds: Array = [ctx.actor.enemy]
		var escort: Dictionary = ctx.actor.get("escort", {})
		var escort_count: int = escort.get("count", 0)
		for _index in range(escort_count):
			kinds.append(escort.kind)
		for kind: String in kinds:
			var spawn := SpawnState.new(kind, entry, first_id + result.size())
			spawn.at = ctx.actor.spawn_tick
			result.append(spawn)
	return result


func preview(ctx: ActorContext) -> Dictionary:
	if not _scheduled(ctx):
		return {}
	var champion_kind: String = ctx.actor.enemy
	var enemy: Dictionary = CombatData.ENEMIES[champion_kind]
	var preview_info: Dictionary = ctx.actor.get("preview", {})
	var info: Dictionary = preview_info.duplicate(true)
	info.merge(
		{
			"kind": ctx.actor.enemy,
			"reward_fish": ctx.actor.reward_fish,
			"at_tick": ctx.actor.spawn_tick,
			"stamina": WavePlan.spawn_hp(ctx.s, champion_kind)
		}
	)
	# The champion's own route from the main entrance, as routes lists it (a flyer has none).
	var route_type: String = enemy.route
	var top_floor: FloorState = ctx.s.floors.back()
	var champion_routes := Board.routes(top_floor, 100, ctx.s.ruleset.weapons_block_path)
	var path: Array = champion_routes.get("%s:%d" % [route_type, top_floor.entries[0]], [])
	info.route_type = route_type
	if not path.is_empty():
		info.route = path
	if enemy.has("on_death"):
		info.split_count = enemy.on_death.split.count
	if enemy.has("steals_fish"):
		info.steals_fish = enemy.steals_fish
	if ctx.actor.has("escort"):
		info.escort_kind = ctx.actor.escort.kind
		info.escort_count = ctx.actor.escort.count
	if ctx.actor.has("hatch"):
		info.hatch_kind = ctx.actor.hatch.kind
		info.hatch_every = ctx.actor.hatch.every
	if ctx.actor.has("ram"):
		info.ram_every = ctx.actor.ram.every
	return {"optional_boss": info}


## A champion that hatches acts while it is on the board; otherwise it never holds the wave
## open itself, since its enemies do.
func done(ctx: ActorContext) -> bool:
	if not (ctx.actor.has("hatch") or ctx.actor.has("ram")):
		return true
	# The acting actors are settled before this tick's spawns, so a rammer due to spawn now
	# acts already: it rams on the tick it arrives.
	var spawn_tick: int = ctx.actor.get("spawn_tick", -1)
	if ctx.actor.has("ram") and ctx.s.combat.elapsed == spawn_tick:
		return false
	return _champion(ctx) == null


## While the champion is on the board it hatches and rams on schedule.
func tick(ctx: ActorContext) -> String:
	if ctx.actor.has("hatch"):
		_hatch(ctx)
	if ctx.actor.has("ram"):
		_ram(ctx)
	return ""


## On the tick the champion spawns and every ram.every ticks after, rams the production station
## on the lowest floor that has one (destroyed for good, as Chonkinator's contact does).
func _ram(ctx: ActorContext) -> void:
	var s := ctx.s
	var ram: Dictionary = ctx.actor.ram
	var ram_every: int = ram.every
	var spawn_tick: int = ctx.actor.spawn_tick
	var since: int = s.combat.elapsed - spawn_tick
	if since < 0 or since % ram_every != 0:
		return
	var rammer := _champion(ctx)
	if rammer == null:
		return
	for floor_state: FloorState in s.floors:
		for element: ElementState in floor_state.elements:
			# Only production stations, not the infirmary's ward.
			var station := EconomyData.station(element.kind)
			if station.is_empty() or station.get("ward", false):
				continue
			var ram_event: String = ctx.actor.ram_event
			var floor_index := s.floors.find(floor_state)
			s.events.append(
				Event.new(
					ram_event,
					{
						"id": rammer.id,
						"kind": element.kind,
						"floor": floor_index,
						"floor_number": floor_index + 1,
						"cell": element.cell
					}
				)
			)
			Economy.destroy(s, floor_state, element, true, rammer.kind)
			return


## Hatches one enemy every hatch.every ticks after spawn_tick, where the champion is.
func _hatch(ctx: ActorContext) -> void:
	var s := ctx.s
	var hatch: Dictionary = ctx.actor.hatch
	var spawn_tick: int = ctx.actor.spawn_tick
	var hatch_every: int = hatch.every
	var since: int = s.combat.elapsed - spawn_tick
	if since <= 0 or since % hatch_every != 0:
		return
	var parent := _champion(ctx)
	if parent == null:
		return
	var young := parent.copy()
	young.kind = hatch.kind
	young.id = s.combat.schedule.size() + s.combat.bosses.size() + s.combat.spawned_extra
	s.combat.spawned_extra += 1
	var young_kind: Dictionary = CombatData.ENEMIES[hatch.kind]
	var young_hp: int = young_kind.hp
	young.hp = young_hp + WavePlan._difficulty_wave(s) - 1
	young.modifiers.clear()
	young.threatened.clear()
	young.held_by = -1
	young.disarm_spent = false
	young.partner = -1
	young.hasted = false
	young.settled_drain_at = 0
	s.combat.enemies.append(young)
	s.events.append(
		Event.new(
			"enemy_spawned",
			{
				"id": young.id,
				"kind": young.kind,
				"cell": young.cell,
				"floor": s.floors.size() - 1,
				"hp": young.hp
			}
		)
	)
	var hatch_event: String = ctx.actor.hatch_event
	s.events.append(Event.new(hatch_event, {"count": 1, "id": parent.id}))


func enemy_leaked(ctx: ActorContext, enemy: EnemyState) -> void:
	if (enemy.kind == ctx.actor.enemy or enemy.dustball_fragment) and _scheduled(ctx):
		_state(ctx).status = "lost"
		var lost_event: String = ctx.actor.lost_event
		ctx.s.events.append(Event.new(lost_event, {"id": enemy.id}))


func finish(ctx: ActorContext, outcome: String) -> void:
	var s := ctx.s
	if not _scheduled(ctx):
		return
	if outcome == "failure":
		_state(ctx).status = "lost"
		return
	_state(ctx).status = "won"
	var reward: int = ctx.actor.reward_fish
	var reward_event: String = ctx.actor.reward_event
	s.fish += reward
	s.events.append(Event.new(reward_event, {"fish": reward}))


## Its challenge was won this wave.
func beaten(ctx: ActorContext, _outcome: String) -> bool:
	var challenge := _state(ctx)
	return challenge != null and challenge.wave == ctx.s.wave and challenge.status == "won"


func state(ctx: ActorContext) -> RefCounted:
	return _state(ctx)


## The champion on the board, alive, or null.
static func _champion(ctx: ActorContext) -> EnemyState:
	if ctx.s.combat == null or not _scheduled(ctx):
		return null
	for enemy in ctx.s.combat.enemies:
		if enemy.kind == ctx.actor.enemy and enemy.hp > 0:
			return enemy
	return null


static func _state(ctx: ActorContext) -> DustballState:
	var actor_id: String = ctx.actor.id
	return ctx.s.challenge(actor_id)


static func _scheduled(ctx: ActorContext) -> bool:
	var actor_id: String = ctx.actor.id
	var challenge := ctx.s.challenge(actor_id)
	return challenge != null and challenge.wave == ctx.s.wave and challenge.status == "scheduled"
