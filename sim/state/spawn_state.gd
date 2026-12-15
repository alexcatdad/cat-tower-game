extends RefCounted
## One scheduled arrival in a wave.

const SpawnState = preload("res://sim/state/spawn_state.gd")

var kind: String
## The entrance tile the enemy appears on.
var entry: int
var id: int
## The combat-elapsed tick it appears on.
var at := 0
## The id of the other spawn of its pair (a sock's), or -1.
var partner := -1
## True when the partner was repelled before this one spawned: it arrives hasted.
var hasted := false


func _init(p_kind: String = "", p_entry: int = 0, p_id: int = 0) -> void:
	kind = p_kind
	entry = p_entry
	id = p_id


func to_dict() -> Dictionary:
	var d := {"kind": kind, "entry": entry, "id": id, "at": at}
	if partner >= 0:
		d["partner"] = partner
	if hasted:
		d["hasted"] = true
	return d


static func from_dict(d: Dictionary) -> SpawnState:
	var kind: String = d.kind
	var entry: int = d.entry
	var id: int = d.id
	var spawn := SpawnState.new(kind, entry, id)
	spawn.at = d.at
	spawn.partner = d.get("partner", -1)
	spawn.hasted = d.get("hasted", false)
	return spawn
