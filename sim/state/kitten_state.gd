extends RefCounted
## One member of the crew roster. Ids are consecutive and recruits never leave.

const KittenState = preload("res://sim/state/kitten_state.gd")

var id: int
var xp: int
## The tick the kitten recovers on, or 0 when healthy.
var injured_until := 0
var role := "regular"
## A boss specialist's kind (SPECIALISTS in definitions/economy.gd), or "" for none. Saved
## only when set, so older saves load and keep their digests.
var specialty := ""
## The kitten's breed (BREEDS in definitions/economy.gd), or "" for none. Saved only when set.
var breed := ""


func _init(
	p_id: int = 0, p_xp: int = 0, p_role: String = "regular", p_specialty: String = ""
) -> void:
	id = p_id
	xp = p_xp
	role = p_role
	specialty = p_specialty


func to_dict() -> Dictionary:
	var d := {"id": id, "xp": xp, "injured_until": injured_until, "role": role}
	if not specialty.is_empty():
		d["specialty"] = specialty
	if not breed.is_empty():
		d["breed"] = breed
	return d


static func from_dict(d: Dictionary) -> KittenState:
	var id: int = d.id
	var xp: int = d.xp
	var role: String = d.role
	var specialty: String = d.get("specialty", "")
	var kitten := KittenState.new(id, xp, role, specialty)
	kitten.injured_until = d.injured_until
	kitten.breed = d.get("breed", "")
	return kitten
