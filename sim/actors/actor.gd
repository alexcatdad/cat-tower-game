extends RefCounted
## The interface every encounter actor module implements, with defaults for an actor that
## does nothing. A module is stateless and shared: an actor's state is its body (a BossState
## in CombatState.bosses, saved by body_to_dict) or run state, so saves, hashes and copies
## need nothing from the module.
##
## A combat tick runs spawn, move, actors (tick), fire, resolve (regular enemies, then each
## actor's resolve). Actors that are done() when a tick starts sit it out. Outcomes are ""
## (go on), "failure", "cleared" or "victory"; a non-empty one ends the wave at once.
## Events go to ctx.s.events like the rest of the sim (see docs/EVENTS.md).

const ActorContext = preload("res://sim/actors/actor_context.gd")
const RunState = preload("res://sim/state/run_state.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const SpawnState = preload("res://sim/state/spawn_state.gd")
const Event = preload("res://sim/event.gd")
const Registry = preload("res://sim/actors/registry.gd")


## Schedule entries this actor adds to the wave after the regular ones. first_id is the
## enemy id the first of them gets.
func spawns(_ctx: ActorContext, _first_id: int) -> Array[SpawnState]:
	return []


## Sets the actor up as its wave starts. An actor with a body finds it in ctx.body, with its
## id, kind and stamina set.
func prepare(_ctx: ActorContext) -> void:
	pass


## Acts before weapons fire.
func tick(_ctx: ActorContext) -> String:
	return ""


## True while weapons may target its body.
func targetable(ctx: ActorContext) -> bool:
	return ctx.body != null and not ctx.body.defeated


## Takes weapon or trap damage on its body. Stamina may go below zero until it resolves.
func take_damage(ctx: ActorContext, amount: int) -> void:
	ctx.body.hp -= amount


## Settles after weapons fired and regular enemies resolved.
func resolve(_ctx: ActorContext) -> String:
	return ""


## True once the actor no longer holds its wave open.
func done(ctx: ActorContext) -> bool:
	return ctx.body == null or ctx.body.defeated


## A regular enemy reached the Nap Spot and left the board.
func enemy_leaked(_ctx: ActorContext, _enemy: EnemyState) -> void:
	pass


## The wave ended with outcome.
func finish(_ctx: ActorContext, _outcome: String) -> void:
	pass


## True when the players beat it in a wave that ended with outcome (after finish ran): by
## default, when the wave did not fail.
func beaten(_ctx: ActorContext, outcome: String) -> bool:
	return outcome != "failure"


## True when a distracting consumable it lists under distracted_by can draw it away now: its
## body is on the board. Only modules that implement distract() say so.
func can_distract(_ctx: ActorContext) -> bool:
	return false


## True while a distraction still holds it.
func distracted(_ctx: ActorContext) -> bool:
	return false


## Starts a distraction (a distract_boss effect, see definitions/economy.gd) on its body.
func distract(_ctx: ActorContext, _effect: Dictionary) -> void:
	pass


## What the wave preview shows about it.
func preview(ctx: ActorContext) -> Dictionary:
	var preview_info: Dictionary = ctx.actor.get("preview", {})
	var info: Dictionary = preview_info.duplicate(true)
	if ctx.actor.has("body") and ctx.actor.has("stamina"):
		var stamina: int = ctx.actor.stamina
		info.stamina = stamina
	return info


## The player commands it accepts now, as command dictionaries.
func commands(_ctx: ActorContext) -> Array:
	return []


## Runs a player command it may accept. Returns an error code, or "" with result.outcome set
## to the wave's outcome ("" when the wave goes on).
func command(ctx: ActorContext, op: String, _result: Dictionary) -> String:
	var errors: Dictionary = ctx.actor.get("command_errors", {})
	var code: String = errors.get(op, "wrong_phase")
	return code


## Its typed state: the body, or what the module keeps in run state.
func state(ctx: ActorContext) -> RefCounted:
	return ctx.body


func body_to_dict(body: BossState) -> Dictionary:
	var d := {
		"id": body.id,
		"kind": body.kind,
		"hp": body.hp,
		"floor": body.floor,
		"cell": body.cell,
		"distance": body.distance,
		"progress": body.progress
	}
	if body.defeated:
		d["defeated"] = true
	return d


func body_from_dict(d: Dictionary) -> BossState:
	var id: int = d.id
	var kind: String = d.kind
	var cell: int = d.cell
	var hp: int = d.hp
	var body := BossState.new(id, kind, cell, hp)
	body.floor = d.floor
	body.distance = d.distance
	body.progress = d.progress
	body.defeated = d.get("defeated", false)
	return body


## The outcome once this actor is beaten: the wave ends when nothing else holds it open.
## Otherwise its body is marked defeated and sits out the rest of the wave.
func defeated(ctx: ActorContext) -> String:
	var outcome := _rest_of_wave(ctx)
	if outcome.is_empty() and ctx.body != null:
		ctx.body.defeated = true
	return outcome


func _rest_of_wave(ctx: ActorContext) -> String:
	var combat := ctx.s.combat
	if combat.next < combat.schedule.size() or not combat.enemies.is_empty():
		return ""
	var body_index := 0
	for actor: Dictionary in ctx.s.encounter().actors:
		if actor.has("body"):
			if (
				body_index < combat.bosses.size()
				and combat.bosses[body_index] != ctx.body
				and _holds_open(ctx.s, actor, combat.bosses[body_index])
			):
				return ""
			body_index += 1
	return finale(ctx)


## The outcome of a wave that ends in the players' favour.
func finale(ctx: ActorContext) -> String:
	return "victory" if ctx.s.is_finale() else "cleared"


static func _holds_open(s: RunState, actor: Dictionary, body: BossState) -> bool:
	var module_name: String = actor.module
	var other := ActorContext.new(s, actor, -1, Registry.module(module_name))
	other.body = body
	return not other.module.done(other)
