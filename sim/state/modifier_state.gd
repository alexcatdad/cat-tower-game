extends RefCounted
## One stat modifier: while it holds, it changes one stat by op and value (see sim/modifiers.gd
## for the stats and the order modifiers apply in).
##
## Timed modifiers (consumables, a lure's hold) are state and are saved with their owner: the
## run for global ones, the enemy for enemy-scoped ones. Modifiers derived from traits
## (veteran crews, armor, shield walls, tiles, sprints) are built when a stat is resolved and
## never stored.

const ModifierState = preload("res://sim/state/modifier_state.gd")

const OPS: Array[String] = ["set", "add", "mul_percent"]
const SCOPES: Array[String] = ["global", "floor", "element", "enemy"]
## until_tick of a modifier that never runs out.
const FOREVER := -1

var stat: String
## Index into OPS.
var op: int
var value: int
## It holds while the tick is below this, so it ends on this tick. FOREVER: no end.
var until_tick := FOREVER
## Index into SCOPES.
var scope: int
## What granted it: a consumable kind, a trait or an effect name. Events report it as kind.
var source: String
## The floor index, element id or enemy id it applies to, or -1 for a global one.
var target := -1
## op and scope as one number, the first two keys of the application order.
var order: int


func _init(
	p_stat: String = "",
	p_op: String = "add",
	p_value: int = 0,
	p_scope: String = "global",
	p_source: String = "",
	p_until_tick: int = FOREVER,
	p_target: int = -1
) -> void:
	stat = p_stat
	op = OPS.find(p_op)
	value = p_value
	scope = SCOPES.find(p_scope)
	source = p_source
	until_tick = p_until_tick
	target = p_target
	# Adds run from the nearest holder out (enemy first), the other ops from the run in.
	order = op * SCOPES.size() + (SCOPES.size() - 1 - scope if p_op == "add" else scope)


## A modifier from a definitions effect ({stat, op, value, scope?}).
static func from_effect(
	effect: Dictionary,
	source_name: String,
	until: int = FOREVER,
	on: int = -1,
	default_scope: String = "global"
) -> ModifierState:
	var stat: String = effect.stat
	var op: String = effect.op
	var value: int = effect.value
	var scope: String = effect.get("scope", default_scope)
	return ModifierState.new(stat, op, value, scope, source_name, until, on)


func holds(tick: int) -> bool:
	return until_tick == FOREVER or until_tick > tick


## True when this modifier applies before other in the application order.
func precedes(other: ModifierState) -> bool:
	return order < other.order or (order == other.order and source < other.source)


func copy() -> ModifierState:
	return ModifierState.new(stat, OPS[op], value, SCOPES[scope], source, until_tick, target)


func to_dict() -> Dictionary:
	return {
		"stat": stat,
		"op": OPS[op],
		"value": value,
		"scope": SCOPES[scope],
		"source": source,
		"until_tick": until_tick,
		"target": target
	}


static func from_dict(d: Dictionary) -> ModifierState:
	var stat: String = d.stat
	var op: String = d.op
	var value: int = d.value
	var scope: String = d.scope
	var source: String = d.source
	var until_tick: int = d.until_tick
	var target: int = d.target
	return ModifierState.new(stat, op, value, scope, source, until_tick, target)
