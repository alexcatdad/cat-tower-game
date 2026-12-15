extends RefCounted
## The short inspect reply that players read by default; {"op":"inspect","detail":"full"}
## keeps the whole view. Nothing is dropped that a player cannot get back: the full view,
## the chosen floor's own entry in floors, and the action list hold every cell.
##
## It reshapes an inspection Presentation already labelled, keeping every key it does
## not know about, so copy added to the same rows elsewhere survives:
##   floors[].buildable      inclusive [first, last] cell ranges, plus buildable_count;
##                           window_entries and unbuildable_interior (the interior cells a
##                           platform can make buildable) are ranges too.
##   choices[]               each layout's shape without its cell list: width, height,
##                           entries, goal, slots, buildable_count, flanks and a one-line
##                           layout comparison with the current top floor. Layouts whose
##                           summaries are alike also keep buildable_ranges, the inclusive
##                           [first, last] cell ranges, and same_summary.
##   upgrade_quotes[]        floor, id, kind, to_level (the level the upgrade leads to), fish,
##                           scrap, affordable and, when short, missing.
##   item_info[]             without kind, which is the key each entry sits under.
##   item_info               only the items held, offered, reserved, placed or in stock; an
##                           item_info_note says how to get the rest.
##   floors_note             also says that buildable holds ranges.
##   dustball                without progress_description, which challenges.great_dustball repeats.
##   combat.enemies[]        floor (an index, like commands use) and the next few cells of
##                           the path instead of all of it; distance is what is left.  Flyers carry flying: true.
## The scripted strategies read Session.inspect(), which is always whole.

const EconomyActions = preload("res://sim/economy_actions.gd")
const Presentation = preload("res://tools/presentation.gd")
const CombatData = preload("res://definitions/combat.gd")

## How many upcoming path cells an enemy row keeps.
const NEXT_CELLS := 5


static func inspection(snapshot: Dictionary, language: String) -> Dictionary:
	var floors: Array = snapshot.get("floors", [])
	if not floors.is_empty():
		var top: Dictionary = floors.back()
		var choices: Array = snapshot.get("choices", [])
		for index in range(choices.size()):
			var layout: Dictionary = choices[index]
			choices[index] = choice(layout, top, floors.size(), language)
		if snapshot.get("phase") == "FLOOR_CHOICE":
			_distinguish(choices)
		else:
			for row: Dictionary in choices:
				row.erase("buildable_ranges")
	for floor: Dictionary in floors:
		_floor(floor)
	if snapshot.has("floors_note"):
		snapshot.floors_note = Presentation.text("r7_floors.note", language)
	var quotes: Array = snapshot.get("upgrade_quotes", [])
	for index in range(quotes.size()):
		var full: Dictionary = quotes[index]
		quotes[index] = quote(full)
	# An item_info entry's kind is the key it sits under.
	var info: Dictionary = snapshot.get("item_info", {})
	_relevant_info(snapshot, info, language)
	for entry: Dictionary in info.values():
		entry.erase("kind")
	# dustball is the legacy view of challenges.great_dustball; its descriptions are the same text.
	var legacy: Variant = snapshot.get("dustball")
	var challenge_views: Dictionary = snapshot.get("challenges", {})
	if legacy is Dictionary and challenge_views.has("great_dustball"):
		var legacy_view: Dictionary = legacy
		legacy_view.erase("progress_description")
	var combat: Variant = snapshot.get("combat")
	if combat is Dictionary:
		var combat_state: Dictionary = combat
		var enemies: Array = combat_state.get("enemies", [])
		for enemy: Dictionary in enemies:
			_enemy(enemy, floors.size() - 1)
	return snapshot


## item_info keeps the entries a player is using now: items held, on offer or reserved, items on
## a floor, and consumables in stock. The rest is a big, static block that detail:full still has.
static func _relevant_info(snapshot: Dictionary, info: Dictionary, language: String) -> void:
	if info.is_empty():
		return
	var keep := {}
	var inventory: Dictionary = snapshot.get("inventory", {})
	for kind: String in inventory:
		var held: int = inventory[kind]
		if held > 0:
			keep[kind] = true
	var consumables: Dictionary = snapshot.get("consumables", {})
	for kind: String in consumables:
		var stocked: int = consumables[kind]
		if stocked > 0:
			keep[kind] = true
	var offers: Array = snapshot.get("shop", [])
	var held_offers: Array = snapshot.get("reserved", [])
	for kind: String in offers + held_offers:
		keep[kind] = true
	for floor: Dictionary in snapshot.get("floors", []):
		for element: Dictionary in floor.get("elements", []):
			keep[element.kind] = true
	var dropped := 0
	for kind: String in info.keys():
		if not keep.has(kind):
			info.erase(kind)
			dropped += 1
	if dropped > 0:
		snapshot.item_info_note = Presentation.text("r12_inspect.item_info_note", language)


## Layouts with the same size, entrances, goal and number of buildable cells can still differ in
## which cells are buildable. Their rows keep the buildable cells as ranges (buildable_ranges);
## the others leave them out to keep the reply short.
static func _distinguish(choices: Array) -> void:
	var seen := {}
	for row: Dictionary in choices:
		var key := JSON.stringify(
			[row.width, row.height, row.entries, row.goal, row.buildable_count]
		)
		seen[key] = seen.get(key, 0) + 1
	for row: Dictionary in choices:
		var key := JSON.stringify(
			[row.width, row.height, row.entries, row.goal, row.buildable_count]
		)
		if seen[key] > 1:
			row.same_summary = true
		else:
			row.erase("buildable_ranges")


static func _floor(floor: Dictionary) -> void:
	var cells: Array = floor.get("buildable", [])
	floor.buildable = EconomyActions.cell_ranges(cells)
	floor.buildable_count = cells.size()
	var window: Array = floor.get("window_entries", [])
	if not window.is_empty():
		floor.window_entries = EconomyActions.cell_ranges(window)
	if floor.has("unbuildable_interior"):
		var gaps: Array = floor.unbuildable_interior
		floor.unbuildable_interior = EconomyActions.cell_ranges(gaps)


## A floor choice without its cells, described against the current top floor.
static func choice(
	layout: Dictionary, top: Dictionary, floor_count: int, language: String
) -> Dictionary:
	var short := layout.duplicate()
	var layout_cells: Array = layout.get("buildable", [])
	var buildable: int = layout_cells.size()
	short.erase("buildable")
	short.buildable_ranges = EconomyActions.cell_ranges(layout_cells)
	var layout_elements: Array = layout.get("elements", [])
	if layout_elements.is_empty():
		short.erase("elements")
	var entries: Array = layout.get("entries", [])
	var top_cells: Array = top.get("buildable", [])
	var width: int = layout.width
	var height: int = layout.height
	var top_width: int = top.width
	var top_height: int = top.height
	short.buildable_count = buildable
	short.flanks = maxi(0, entries.size() - 1)
	var summary := "compact_choice.summary"
	if layout.has("layout_id"):
		# A layout floor: say its map in lanes, pads and lots, and keep the lane list short.
		summary = "compact_choice.summary_lanes"
		var lane_cells: Array = layout.get("lanes", [])
		short.lanes = EconomyActions.cell_ranges(lane_cells)
	var pads: Array = layout.get("pads", [])
	var lots: Array = layout.get("lots", [])
	short.layout = (
		Presentation
		. text(
			summary,
			language,
			{
				"width": layout.width,
				"height": layout.height,
				"floor_number": floor_count,
				"width_change": _change(width - top_width, language),
				"height_change": _change(height - top_height, language),
				"entries": entries.size(),
				"flanks": short.flanks,
				"buildable": buildable,
				"buildable_change": _change(buildable - top_cells.size(), language),
				"slots": layout.slots,
				"layout_id": layout.get("layout_id", ""),
				"pads": pads.size(),
				"lots": lots.size(),
			}
		)
	)
	return short


static func _change(delta: int, language: String) -> String:
	return Presentation.text("compact_choice.same", language) if delta == 0 else "%+d" % delta


## An upgrade quote as costs and shortfalls, without the per-resource balances.
static func quote(full: Dictionary) -> Dictionary:
	var cost: Dictionary = full.cost
	var short := {
		"floor": full.floor,
		"id": full.id,
		"kind": full.kind,
		"to_level": full.level + 1,
		"fish": cost.fish.required,
		"scrap": cost.scrap.required,
		"affordable": full.affordable
	}
	if not full.affordable:
		var missing := {}
		for resource: String in ["fish", "scrap"]:
			if cost[resource].missing > 0:
				missing[resource] = cost[resource].missing
		short.missing = missing
	return short


static func _enemy(enemy: Dictionary, floor_index: int) -> void:
	var path: Array = enemy.get("path", [])
	enemy.erase("path")
	enemy.floor = floor_index
	if CombatData.flies(str(enemy.get("kind", ""))):
		enemy.flying = true
	var at: int = enemy.get("index", 0)
	enemy.next = path.slice(at + 1, at + 1 + NEXT_CELLS)


## Attaches each upgrade action's price, as Presentation.action_quotes does with the
## whole quote: {to_level, fish, scrap}, the level it upgrades to and what it costs. A
## listed upgrade is always affordable, and the action already names the element.
static func action_quotes(actions: Array, quotes: Array) -> Array:
	var by_id := {}
	for full: Dictionary in quotes:
		by_id[full.id] = full
	for action: Dictionary in actions:
		if action.op == "upgrade" and by_id.has(action.id):
			var full: Dictionary = by_id[action.id]
			action.quote = {
				"to_level": full.level + 1,
				"fish": full.cost.fish.required,
				"scrap": full.cost.scrap.required
			}
	return actions
