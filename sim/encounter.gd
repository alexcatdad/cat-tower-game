extends RefCounted
## A wave's encounter: its regular schedule plus the encounter actors the ruleset places on
## it (see definitions/actors.gd and Ruleset.encounter). This is how the sim reaches actors:
## it builds a context for each and calls its module (sim/actors/<module>.gd).

const RunState = preload("res://sim/state/run_state.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const SpawnState = preload("res://sim/state/spawn_state.gd")
const DustballState = preload("res://sim/state/dustball_state.gd")
const ActorContext = preload("res://sim/actors/actor_context.gd")
const Registry = preload("res://sim/actors/registry.gd")
const Event = preload("res://sim/event.gd")
const ActorData = preload("res://definitions/actors.gd")
const CombatData = preload("res://definitions/combat.gd")

## Waves divisible by this end on a floor choice, so a challenge cannot be taken on them.
const MILESTONE_EVERY := 5

## The contexts of a wave with no actors, shared since nothing changes them.
static var _none: Array[ActorContext] = []


## One context per actor of the current wave, in encounter order. Actors with a body get
## theirs from CombatState.bosses once the wave has started.
static func contexts(s: RunState) -> Array[ActorContext]:
	var actors: Array = s.encounter().actors
	if actors.is_empty():
		return _none
	var result: Array[ActorContext] = []
	var body_index := 0
	for index in range(actors.size()):
		var actor: Dictionary = actors[index]
		var module_name: String = actor.module
		var context := ActorContext.new(s, actor, index, Registry.module(module_name))
		if actor.has("body"):
			if s.combat != null and body_index < s.combat.bosses.size():
				context.body = s.combat.bosses[body_index]
			body_index += 1
		result.append(context)
	return result


## The actors that still act this tick.
static func acting(all: Array[ActorContext]) -> Array[ActorContext]:
	if all.is_empty():
		return all
	var result: Array[ActorContext] = []
	for context in all:
		if not context.module.done(context):
			result.append(context)
	return result


## True when no actor holds the wave open.
static func all_done(all: Array[ActorContext]) -> bool:
	for context in all:
		if not context.module.done(context):
			return false
	return true


## The spawns actors add after the regular schedule, whose ids start at first_id.
static func spawns(s: RunState, first_id: int) -> Array[SpawnState]:
	var result: Array[SpawnState] = []
	for context in contexts(s):
		result.append_array(context.module.spawns(context, first_id + result.size()))
	return result


## Creates the bodies (ids after the schedule's) and lets each actor set up.
static func prepare(s: RunState) -> void:
	for actor: Dictionary in s.encounter().actors:
		if actor.has("body"):
			var body_kind: String = actor.body
			var stamina: int = actor.stamina
			s.combat.bosses.append(
				BossState.new(
					s.combat.schedule.size() + s.combat.bosses.size(), body_kind, -1, stamina
				)
			)
	for context in contexts(s):
		context.module.prepare(context)


## One boss_takes_part event for each actor with a body (a boss with stamina) on this wave.
static func start_events(s: RunState) -> Array[Event]:
	var events: Array[Event] = []
	for actor: Dictionary in s.encounter().actors:
		if actor.has("body"):
			var actor_id: String = actor.id
			var stamina: int = actor.stamina
			events.append(
				Event.new(
					"boss_takes_part",
					{
						"kind": actor_id,
						"stamina": stamina,
						"capabilities": ActorData.capabilities(actor_id)
					}
				)
			)
	return events


## Adds the actors' preview fields to info. One actor's go in at the top level, as the
## preview always had them; with several, each actor's preview is listed under actors.
static func preview_into(info: Dictionary, s: RunState) -> void:
	var all := contexts(s)
	var previews: Array = []
	for context in all:
		var fields: Dictionary = context.module.preview(context)
		if not fields.is_empty():
			previews.append(fields)
	if previews.size() >= 1:
		var first: Dictionary = previews[0]
		info.merge(first)
		if previews.size() > 1:
			info.actors = previews


## Adds to info.capabilities, at every lookout, the capability codes of this wave's staged
## actors (ActorData.capabilities), so a boss's mechanics are listed beforehand like an
## enemy's. The codes are read from the actor's definition.
static func capabilities_into(info: Dictionary, s: RunState) -> void:
	var listed: Dictionary = info.get("capabilities", {})
	for actor: Dictionary in s.encounter().actors:
		var actor_id: String = actor.id
		var codes := ActorData.capabilities(actor_id)
		if not codes.is_empty():
			listed[actor_id] = codes
	if not listed.is_empty():
		info.capabilities = listed


## The id of the climbing boss whose previewed route passes station slot cell on floor_index in
## this wave's encounter, or "". Only what the preview shows (a lookout above 0) is reported.
static func boss_slot_collision(s: RunState, floor_index: int, cell: int) -> String:
	for context in contexts(s):
		var fields: Dictionary = context.module.preview(context)
		var rows: Array = fields.get("route", [])
		for row: Dictionary in rows:
			if row.floor == floor_index and row.slot_cell == cell:
				var actor_id: String = context.actor.id
				return actor_id
	return ""


## Damage from a weapon or trap to an actor's body.
static func take_damage(s: RunState, body: BossState, amount: int) -> void:
	for context in contexts(s):
		if context.body == body:
			context.module.take_damage(context, amount)
			return
	body.hp -= amount


static func enemy_leaked(all: Array[ActorContext], enemy: EnemyState) -> void:
	for context in all:
		context.module.enemy_leaked(context, enemy)


## The wave ended with outcome. Returns the boss specialists (reward_specialist) the actors
## beaten in it grant, in encounter order, where the ruleset has boss_specialists.
static func finish(s: RunState, outcome: String) -> Array[String]:
	var granted: Array[String] = []
	for context in contexts(s):
		context.module.finish(context, outcome)
		if (
			s.ruleset.boss_specialists
			and context.actor.has("reward_specialist")
			and context.module.beaten(context, outcome)
		):
			granted.append(context.actor.reward_specialist)
	return granted


## Events of the actors in a wave that leads to a floor choice.
static func milestone_events(s: RunState) -> Array[Event]:
	var result: Array[Event] = []
	for actor: Dictionary in s.encounter().actors:
		if actor.has("milestone_event"):
			var milestone_event: String = actor.milestone_event
			result.append(Event.new(milestone_event))
	return result


## Player commands the wave's actors accept now.
static func available_commands(s: RunState) -> Array:
	var result: Array = []
	if s.phase != "COMBAT":
		return result
	for context in acting(contexts(s)):
		result.append_array(context.module.commands(context))
	return result


## The actor a distracting consumable of this kind (a distract_boss effect) would draw away
## now: the first acting one that lists it under distracted_by and whose body is on the board.
## Null when there is none, such as outside a boss wave or before the boss enters.
static func distraction_target(s: RunState, kind: String) -> ActorContext:
	if s.phase != "COMBAT" or s.combat == null:
		return null
	for context in acting(contexts(s)):
		var distracted_by: Array = context.actor.get("distracted_by", [])
		if distracted_by.has(kind) and context.module.can_distract(context):
			return context
	return null


## Routes a player command (such as unplug) to the actor that takes it. Returns an error,
## or "" with result.outcome set to the wave's outcome ("" when the wave goes on).
static func command(s: RunState, op: String, result: Dictionary) -> String:
	if s.phase != "COMBAT":
		return "wrong_phase"
	# No actor on the board takes it (no Vacuum to unplug): in COMBAT that is no phase problem.
	var error := "nothing_to_unplug"
	for context in acting(contexts(s)):
		var takes := false
		for stage: Dictionary in context.actor.get("stages", []):
			var stage_commands: Dictionary = stage.get("commands", {})
			takes = takes or stage_commands.has(op)
		if not takes:
			continue
		error = context.module.command(context, op, result)
		if error.is_empty():
			return ""
	return error


## True when op asks for an optional boss challenge: the generic challenge command, or a
## champion actor's own challenge_op (such as challenge_dustball).
static func is_challenge(op: String) -> bool:
	if op == "challenge":
		return true
	for actor: Dictionary in ActorData.ACTORS.values():
		if actor.get("challenge_op") == op:
			return true
	return false


## The actor id a challenge command names, or "" when it names no challenge actor.
static func challenge_target(c: Dictionary) -> String:
	if c.get("op") == "challenge":
		var boss: Variant = c.get("boss")
		if boss is String:
			var boss_definition: Dictionary = ActorData.ACTORS.get(boss, {})
			if boss_definition.has("challenge_errors"):
				return boss
		return ""
	for actor_id: String in ActorData.ACTORS:
		var definition: Dictionary = ActorData.ACTORS[actor_id]
		if definition.get("challenge_op") == c.get("op"):
			return actor_id
	return ""


## The command that accepts the challenge of this actor.
static func challenge_command(actor_id: String) -> Dictionary:
	var definition: Dictionary = ActorData.ACTORS[actor_id]
	var op: Variant = definition.get("challenge_op")
	return {"op": op} if op is String else {"op": "challenge", "boss": actor_id}


## True when the ruleset's challenge of this actor can be accepted now: the tower has reached
## its floor tier, enough treats were made, it was not accepted before, no other challenge
## joins this wave, and the wave does not end a floor.
static func challenge_available(s: RunState, actor_id: String) -> bool:
	var actor := s.ruleset.challenge_actor(actor_id)
	if (
		actor.is_empty()
		or s.phase != "CONCLAVE"
		or s.challenges.has(actor_id)
		or s.wave % MILESTONE_EVERY == 0
	):
		return false
	var tier: int = actor.tier
	var treats_required: int = actor.treats_required
	if s.floors.size() < tier or s.achievements.treats < treats_required:
		return false
	for other: String in s.challenges:
		if s.challenges[other].wave == s.wave:
			return false
	return true


## Why a challenge cannot be accepted now ("" when it can): phase, done, floor_wave, floors,
## treats or taken (another challenge already joins this wave).
static func challenge_blocker(s: RunState, actor_id: String) -> String:
	var actor := s.ruleset.challenge_actor(actor_id)
	var tier: int = actor.get("tier", 0)
	var treats_required: int = actor.get("treats_required", 0)
	var blocker := ""
	if actor.is_empty() or s.challenges.has(actor_id):
		blocker = "done"
	elif s.phase != "CONCLAVE":
		blocker = "phase"
	elif s.wave % MILESTONE_EVERY == 0:
		blocker = "floor_wave"
	elif s.floors.size() < tier:
		blocker = "floors"
	elif s.achievements.treats < treats_required:
		blocker = "treats"
	else:
		for other: String in s.challenges:
			if s.challenges[other].wave == s.wave:
				blocker = "taken"
	return blocker


## The actor ids of the challenges that can be accepted now, in tier order.
static func available_challenges(s: RunState) -> Array[String]:
	var result: Array[String] = []
	for actor_id: String in s.ruleset.challenge_actors():
		if challenge_available(s, actor_id):
			result.append(actor_id)
	return result


## Accepts an optional challenge: its actor joins this wave. Returns an error code or "".
static func challenge(s: RunState, actor_id: String) -> String:
	if actor_id.is_empty():
		return "unknown_challenge"
	if s.phase != "CONCLAVE":
		return "wrong_phase"
	var errors: Dictionary = ActorData.ACTORS[actor_id].challenge_errors
	if s.challenges.has(actor_id):
		return errors.taken
	if not challenge_available(s, actor_id):
		return errors.unavailable
	s.challenges[actor_id] = DustballState.new(s.wave)
	return ""


## What an optional challenge pays and risks, from its actor and champion definitions.
static func stakes(actor: Dictionary) -> Dictionary:
	var enemy_kind: String = actor.get("enemy", "")
	var reward_fish: int = actor.get("reward_fish", 0)
	var enemy: Dictionary = CombatData.enemy(enemy_kind)
	var leak: int = enemy.get("leak", 0)
	var result := {"kind": enemy_kind, "reward_fish": reward_fish, "leak_comfort": leak}
	if enemy.has("steals_fish"):
		var steals: int = enemy.steals_fish
		result.steals_fish = steals
	if enemy.has("on_death"):
		var on_death: Dictionary = enemy.on_death
		var split: Dictionary = on_death.split
		var split_count: int = split.count
		result.split_kind = split.kind
		result.split_count = split_count
	if actor.has("escort"):
		var escort: Dictionary = actor.escort
		var escort_kind: String = escort.kind
		var escort_count: int = escort.count
		var escort_enemy: Dictionary = CombatData.enemy(escort_kind)
		var escort_steals: int = escort_enemy.get("steals_fish", 0)
		result.escort_kind = escort_kind
		result.escort_count = escort_count
		result.escort_steals_fish = escort_steals
	if actor.has("hatch"):
		var hatch: Dictionary = actor.hatch
		var hatch_every: int = hatch.every
		result.hatch_kind = hatch.kind
		result.hatch_every = hatch_every
	if actor.has("ram"):
		var ram: Dictionary = actor.ram
		var ram_every: int = ram.every
		result.ram_every = ram_every
	return result
