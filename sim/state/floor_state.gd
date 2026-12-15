extends RefCounted
## One generated floor of the tower: its grid, entrances, Nap Spot and equipment.

const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")

var width: int
var height: int
var buildable: Array[int] = []
var entries: Array[int] = []
## The Nap Spot's tile index.
var goal: int
var elements: Array[ElementState] = []
## The number of station attachment slots.
var slots: int
## The layout id (definitions/layouts.gd) of a floor of the lane rules, "" for a generated floor.
## A layout floor has lanes: ground enemies walk only those cells (entrances and the Nap Spot are
## lane cells), weapons stand on pads, and stations stand on the lots (slots), whose top-left cells
## are in lots. A platform adds a cell to pads.
var layout_id := ""
var lanes: Array[int] = []
var pads: Array[int] = []
var lots: Array[int] = []
## The floor trait id (definitions/tower.gd FLOOR_TRAITS), "" for none. Saved with the floor.
var trait_id := ""


## A shallow copy that shares the elements but owns the element list, for route proposals.
func with_elements(proposed: Array[ElementState]) -> FloorState:
	var copy := FloorState.new()
	copy.width = width
	copy.height = height
	copy.buildable = buildable
	copy.entries = entries
	copy.goal = goal
	copy.elements = proposed
	copy.slots = slots
	copy.trait_id = trait_id
	copy.layout_id = layout_id
	copy.lanes = lanes
	copy.pads = pads
	copy.lots = lots
	return copy


## Whether this floor is read from a layout (the lane rules) rather than generated.
func has_lanes() -> bool:
	return not lanes.is_empty()


## The lane cells where a trap or barricade may stand: lanes without the entrances and the Nap Spot.
func trap_cells() -> Array[int]:
	var cells: Array[int] = []
	for cell: int in lanes:
		if cell != goal and not entries.has(cell):
			cells.append(cell)
	return cells


## Rebuilds the buildable list of a layout floor: its pads and open lane cells, in cell order.
func refresh_buildable() -> void:
	var cells: Array[int] = []
	cells.append_array(pads)
	cells.append_array(trap_cells())
	cells.sort()
	buildable = cells


func to_dict() -> Dictionary:
	var listed: Array = []
	for element in elements:
		listed.append(element.to_dict())
	var d := {
		"width": width,
		"height": height,
		"buildable": buildable.duplicate(),
		"entries": entries.duplicate(),
		"goal": goal,
		"elements": listed,
		"slots": slots,
	}
	# Only floors with a trait carry the key, so older digests are unchanged.
	if not trait_id.is_empty():
		d["trait"] = trait_id
	# Layout floors carry their map, so a saved floor reads back without the library; a platform
	# adds to pads. Generated floors have none of these keys.
	if not layout_id.is_empty():
		d["layout_id"] = layout_id
		d["lanes"] = lanes.duplicate()
		d["pads"] = pads.duplicate()
		d["lots"] = lots.duplicate()
	return d


## Reads a floor from its dictionary form, which is also the shape the inspect view shows.
static func from_dict(d: Dictionary) -> FloorState:
	var floor := FloorState.new()
	floor.width = d.width
	floor.height = d.height
	var buildable: Array = d.buildable
	floor.buildable.assign(buildable)
	var entries: Array = d.entries
	floor.entries.assign(entries)
	floor.goal = d.goal
	for element: Dictionary in d.elements:
		floor.elements.append(ElementState.from_dict(element))
	floor.slots = d.slots
	var saved_trait: String = d.get("trait", "")
	floor.trait_id = saved_trait
	var saved_layout: String = d.get("layout_id", "")
	floor.layout_id = saved_layout
	if not saved_layout.is_empty():
		var saved_lanes: Array = d.lanes
		floor.lanes.assign(saved_lanes)
		var saved_pads: Array = d.pads
		floor.pads.assign(saved_pads)
		var saved_lots: Array = d.lots
		floor.lots.assign(saved_lots)
	return floor
