extends RefCounted
## A V1 optional boss challenge (such as the Great Dustball's), once the player accepts it.

const DustballState = preload("res://sim/state/dustball_state.gd")

## The wave the challenge was accepted for.
var wave: int
## "scheduled", then "won" or "lost".
var status := "scheduled"


func _init(p_wave: int = 0) -> void:
	wave = p_wave


func to_dict() -> Dictionary:
	return {"wave": wave, "status": status}


static func from_dict(d: Dictionary) -> DustballState:
	var wave: int = d.wave
	var dustball := DustballState.new(wave)
	dustball.status = d.status
	return dustball
