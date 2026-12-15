extends RefCounted
## What an actor module works with: one actor of the current wave's encounter.

const RunState = preload("res://sim/state/run_state.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const Actor = preload("res://sim/actors/actor.gd")

var s: RunState
## The actor's definition (definitions/actors.gd) with the ruleset's overrides; id is its key.
var actor: Dictionary
## Its position in the wave's encounter.
var index: int
## Its body (in CombatState.bosses), or null for an actor without one or before the wave starts.
var body: BossState = null
## The module that runs it (sim/actors/<module>.gd).
var module: Actor


func _init(p_s: RunState, p_actor: Dictionary, p_index: int, p_module: Actor) -> void:
	s = p_s
	actor = p_actor
	index = p_index
	module = p_module
