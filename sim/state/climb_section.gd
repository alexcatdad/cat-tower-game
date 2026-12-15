extends RefCounted
## Chonkinator's climb through one floor: the entrance-to-Nap-Spot path and the
## attachment slot it brushes past.

const ClimbSection = preload("res://sim/state/climb_section.gd")

## The attachment slot index it passes, or -1 on a floor without slots.
var slot: int
var path: Array[int] = []


func to_dict() -> Dictionary:
	return {"slot": slot, "path": path.duplicate()}


static func from_dict(d: Dictionary) -> ClimbSection:
	var section := ClimbSection.new()
	section.slot = d.slot
	var path: Array = d.path
	section.path.assign(path)
	return section
