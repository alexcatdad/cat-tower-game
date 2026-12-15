extends "res://sim/actors/actor.gd"
## A boss that runs through stages on the top floor (the Vacuum). Each stage's length,
## effects and exits are data: see the stages fields in definitions/actors.gd.

const Combat = preload("res://sim/combat.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyData = preload("res://definitions/economy.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const ModifierState = preload("res://sim/state/modifier_state.gd")
const Modifiers = preload("res://sim/modifiers.gd")


func prepare(ctx: ActorContext) -> void:
	var s := ctx.s
	var boss := ctx.body
	var path: Array[int] = Combat.climb(s).back().path
	boss.cell = path.front()
	boss.path = path
	boss.floor = s.floors.size() - 1
	boss.distance = path.size() - 1
	boss.stage = ctx.actor.stages[0].name
	var stage_event_prefix: String = ctx.actor.stage_event_prefix
	s.events.append(Event.new(stage_event_prefix + boss.stage))
	_begin(ctx, _stage(ctx))


func finish(ctx: ActorContext, _outcome: String) -> void:
	_remove_noise(ctx)


## The Vacuum's preview also names its noise and suction, so the player knows both beforehand.
func preview(ctx: ActorContext) -> Dictionary:
	var info := super(ctx)
	for stage: Dictionary in ctx.actor.stages:
		for effect: Dictionary in stage.get("effects", []):
			if effect.effect == "noise":
				info.noise_percent = _noise_percent(effect)
			elif effect.effect == "suck_trap":
				info.suction_range = effect.range
	return info


func tick(ctx: ActorContext) -> String:
	var s := ctx.s
	var boss := ctx.body
	boss.stage_tick += 1
	var stage_tick := boss.stage_tick
	boss.hp_at_tick_start = boss.hp
	if s.combat.elapsed == 1:
		s.events.append(
			Event.new(
				"enemy_spawned",
				{
					"id": boss.id,
					"kind": boss.kind,
					"cell": boss.cell,
					"floor": boss.floor,
					"hp": boss.hp
				}
			)
		)
	var stage := _stage(ctx)
	var stage_ticks: int = stage.get("ticks", 0)
	for effect: Dictionary in stage.get("effects", []):
		match effect.effect:
			"approach":
				var path := boss.path
				@warning_ignore("integer_division")
				var index := (path.size() - 1) * stage_tick / stage_ticks
				if boss.cell != path[index]:
					s.events.append(
						Event.new(
							"enemy_moved",
							{
								"id": boss.id,
								"cell": path[index],
								"index": index,
								"floor": boss.floor,
								"burrowed": false
							}
						)
					)
				boss.cell = path[index]
				boss.distance = path.size() - 1 - index
			"noise", "suck_trap":
				# These act once, as the stage begins (see _begin).
				pass
			"drain_comfort":
				var every: int = effect.every
				var amount: int = effect.amount
				var spent: bool = effect.get("stops_at_zero_stamina", false) and boss.hp == 0
				if stage_tick % every == 0 and not spent:
					s.comfort = maxi(0, s.comfort - amount)
	if (
		not stage.get("after_fire", false)
		and stage_ticks > 0
		and stage_tick == stage_ticks
		and s.comfort > 0
	):
		var next_stage: String = stage.next
		enter(ctx, next_stage)
	return ""


func targetable(ctx: ActorContext) -> bool:
	return not _stage(ctx).get("untargetable", false)


func resolve(ctx: ActorContext) -> String:
	var s := ctx.s
	var boss := ctx.body
	var stage := _stage(ctx)
	if stage.get("untargetable", false):
		return ""
	boss.hp = maxi(0, boss.hp)
	if s.comfort == 0:
		# A finishing hit on the tick comfort runs out still wins.
		if boss.hp_at_tick_start > 0 and boss.hp == 0:
			s.combat.kills += 1
			s.events.append(Event.new("enemy_removed", {"id": boss.id, "reason": Event.KILLED}))
			return finale(ctx)
		return "failure"
	if stage.get("after_fire", false):
		var stage_ticks: int = stage.ticks
		if boss.hp == 0 and stage.has("when_exhausted"):
			var exhausted_stage: String = stage.when_exhausted
			enter(ctx, exhausted_stage)
		elif boss.stage_tick == stage_ticks:
			var next_stage: String = stage.next
			enter(ctx, next_stage)
	elif boss.hp_at_tick_start > 0 and boss.hp == 0:
		var depleted_event: String = ctx.actor.depleted_event
		s.events.append(Event.new(depleted_event))
	return ""


func done(ctx: ActorContext) -> bool:
	return super(ctx) or _stage(ctx).get("defeated", false)


func commands(ctx: ActorContext) -> Array:
	var result: Array = []
	for op: String in _stage(ctx).get("commands", {}):
		result.append({"op": op})
	return result


func command(ctx: ActorContext, op: String, result: Dictionary) -> String:
	var stage_commands: Dictionary = _stage(ctx).get("commands", {})
	var to: Variant = stage_commands.get(op)
	if to == null:
		return super(ctx, op, result)
	var to_stage: String = to
	enter(ctx, to_stage)
	result.outcome = ""
	if _stage(ctx).get("defeated", false):
		ctx.s.combat.kills += 1
		ctx.s.events.append(Event.new("enemy_removed", {"id": ctx.body.id, "reason": Event.KILLED}))
		result.outcome = defeated(ctx)
	return ""


## Moves the boss into a stage and announces it.
func enter(ctx: ActorContext, stage: String) -> void:
	var boss := ctx.body
	_leave(ctx, _stage(ctx))
	boss.stage = stage
	boss.stage_tick = 0
	var stage_event_prefix: String = ctx.actor.stage_event_prefix
	ctx.s.events.append(Event.new(stage_event_prefix + stage))
	ctx.s.events.append(Event.new("boss_stage", {"id": boss.id, "kind": boss.kind, "stage": stage}))
	_begin(ctx, _stage(ctx))


## Starts the effects of a stage that act once as it begins: noise and suck_trap.
func _begin(ctx: ActorContext, stage: Dictionary) -> void:
	for effect: Dictionary in stage.get("effects", []):
		match effect.effect:
			"noise":
				var stage_ticks: int = stage.ticks
				var until := ctx.s.tick + stage_ticks
				var modifier := ModifierState.from_effect(effect, _noise_source(ctx), until)
				Modifiers.grant(ctx.s.modifiers, modifier, "replace")
				var start_event: String = effect.start_event
				ctx.s.events.append(Event.new(start_event, {"percent": _noise_percent(effect)}))
			"suck_trap":
				_suck_trap(ctx, effect)


## Ends the effects of a stage that held until it ends: the noise.
func _leave(ctx: ActorContext, stage: Dictionary) -> void:
	for effect: Dictionary in stage.get("effects", []):
		if effect.effect == "noise":
			_remove_noise(ctx)
			var end_event: String = effect.end_event
			ctx.s.events.append(Event.new(end_event))


func _noise_source(ctx: ActorContext) -> String:
	var actor_id: String = ctx.actor.id
	return actor_id + "_noise"


## How much a noise changes its stat, in percent (150 percent of an interval is 50 more).
func _noise_percent(effect: Dictionary) -> int:
	var value: int = effect.value
	return value - 100


func _remove_noise(ctx: ActorContext) -> void:
	var source := _noise_source(ctx)
	var modifiers := ctx.s.modifiers
	for index in range(modifiers.size() - 1, -1, -1):
		if modifiers[index].source == source:
			modifiers.remove_at(index)
			Modifiers.generation += 1


## Sucks up the nearest suckable element within range of the body: the lowest id on a tie.
func _suck_trap(ctx: ActorContext, effect: Dictionary) -> void:
	var s := ctx.s
	var boss := ctx.body
	var floor := s.floors[boss.floor]
	var reach: int = effect.range
	var width := floor.width
	var body_x := boss.cell % width
	@warning_ignore("integer_division")
	var body_y := boss.cell / width
	var nearest: ElementState = null
	var nearest_distance := 0
	for element: ElementState in floor.elements:
		if not EconomyData.element(element.kind).get("vacuum_suckable", false):
			continue
		@warning_ignore("integer_division")
		var distance := absi(element.cell % width - body_x) + absi(element.cell / width - body_y)
		if distance > reach:
			continue
		if (
			nearest == null
			or distance < nearest_distance
			or (distance == nearest_distance and element.id < nearest.id)
		):
			nearest = element
			nearest_distance = distance
	if nearest == null:
		return
	var sucked_event: String = effect.event
	s.events.append(
		Event.new(
			sucked_event,
			{"id": nearest.id, "kind": nearest.kind, "cell": nearest.cell, "floor": boss.floor}
		)
	)
	Economy.destroy(s, floor, nearest, false, boss.kind)


func _stage(ctx: ActorContext) -> Dictionary:
	for stage: Dictionary in ctx.actor.stages:
		if stage.name == ctx.body.stage:
			return stage
	return {}


func body_to_dict(body: BossState) -> Dictionary:
	var d := {
		"id": body.id,
		"kind": body.kind,
		"hp": body.hp,
		"route": body.path.duplicate(),
		"floor": body.floor,
		"cell": body.cell,
		"distance": body.distance,
		"progress": body.progress,
		"stage": body.stage,
		"stage_tick": body.stage_tick,
	}
	if body.defeated:
		d["defeated"] = true
	return d


func body_from_dict(d: Dictionary) -> BossState:
	var body := super(d)
	var route: Array = d.route
	body.path.assign(route)
	body.stage = d.stage
	body.stage_tick = d.stage_tick
	return body
