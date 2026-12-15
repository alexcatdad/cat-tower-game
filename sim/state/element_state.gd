extends RefCounted
## A placed piece of equipment or an attached station on one floor.

const ElementState = preload("res://sim/state/element_state.gd")

var id: int
var kind: String
## A tile index on the floor, or -1 - slot for a station attachment.
var cell: int
var level: int = 1
## The crewing kitten's id, or -1 when unmanned.
var kitten: int = -1
## True once a player assigned the crew, so automatic assignment leaves it alone.
var manual := false
## The tick of the next station output, or -1 for anything that does not produce.
var due := -1
var produced := 0
## A toy gate stands open (enemies walk through) or closed (it blocks like a wall).
var open := false
## An arrow rug's direction: "up", "down", "left" or "right"; "" for anything without an arrow.
var facing := ""


func _init(p_id: int = 0, p_kind: String = "", p_cell: int = 0, p_kitten: int = -1) -> void:
	id = p_id
	kind = p_kind
	cell = p_cell
	kitten = p_kitten


func to_dict() -> Dictionary:
	var d := {
		"id": id,
		"kind": kind,
		"cell": cell,
		"level": level,
		"kitten": kitten,
		"manual": manual,
		"due": due,
		"produced": produced,
	}
	# Saved only when set, so a layout without an open gate keeps the bytes it always had.
	if open:
		d["open"] = true
	if not facing.is_empty():
		d["facing"] = facing
	return d


static func from_dict(d: Dictionary) -> ElementState:
	var id: int = d.id
	var kind: String = d.kind
	var cell: int = d.cell
	var kitten: int = d.kitten
	var element := ElementState.new(id, kind, cell, kitten)
	element.level = d.level
	element.manual = d.manual
	element.due = d.due
	element.produced = d.produced
	element.open = d.get("open", false)
	element.facing = d.get("facing", "")
	return element
