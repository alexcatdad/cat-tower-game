extends "res://sim/state/enemy_state.gd"
## The body of an encounter actor that weapons can hit (see definitions/actors.gd): a boss.
## Chonkinator (kind "boss") climbs every floor in turn, while the Vacuum (kind "vacuum")
## cycles through stages on the top floor. Its actor's module (sim/actors/) saves and loads it.

const BossState = preload("res://sim/state/boss_state.gd")
const ClimbSection = preload("res://sim/state/climb_section.gd")
const Registry = preload("res://sim/actors/registry.gd")

## The floor index the boss is on, or -1 before a climbing boss enters.
var floor := -1
## A climbing boss's route, one section per floor. A staged boss's approach lives in path.
var route: Array[ClimbSection] = []
## A climbing boss: true once it occupies the Nap Spot.
var occupying := false
## A climbing boss: element ids (as strings) it has already collided with.
var contact: Dictionary[String, bool] = {}
## A climbing boss: ticks left of the distraction it chases (a laser pointer's red dot), during
## which its climb clock stands still, and the ticks it has stood still so far this wave.
var chase_left := 0
var chase_held := 0
## A staged boss: its current stage (the Vacuum: approach, charging, suction, recovering,
## cord_exposed or unplugged) and the ticks spent in it.
var stage := ""
var stage_tick := 0
## True once the boss is beaten while the rest of its wave goes on. Its actor saves it only
## then, since beating a boss with nothing else left ends the wave at once.
var defeated := false
## Stamina when the current tick began, for decisions after weapons fire. Not saved: saves
## are only taken between ticks.
var hp_at_tick_start := 0


func is_vacuum() -> bool:
	return kind == "vacuum"


func to_dict() -> Dictionary:
	return Registry.body_module(kind).body_to_dict(self)


static func from_dict(d: Dictionary) -> BossState:
	var kind: String = d.kind
	return Registry.body_module(kind).body_from_dict(d)
