extends RefCounted
## Lists what the player can do now: every legal command (actions), the same grouped into
## short families (action_families), the pack-up summary and the cell helpers they share.
## Read-only: each candidate is checked against Economy.command in dry-run mode.

const Data = preload("res://definitions/economy.gd")
const Board = preload("res://sim/board.gd")
const RunState = preload("res://sim/state/run_state.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const Economy = preload("res://sim/economy.gd")


static func actions(s: RunState) -> Array:
	var candidates: Array = []
	for consumable: String in Data.CONSUMABLES:
		candidates.append({"op": "use", "kind": consumable})
	if s.phase == "CONCLAVE":
		candidates.append({"op": "reroll"})
		if s.ruleset.storage_upgrades:
			candidates.append({"op": "expand_storage"})
		for index in range(s.shop.size()):
			candidates.append({"op": "buy", "index": index})
			candidates.append({"op": "reserve", "index": index})
		for index in range(s.reserved.size()):
			candidates.append({"op": "claim", "index": index})
		for floor_index in range(s.floors.size()):
			var floor := s.floors[floor_index]
			var slots: Array[int] = []
			for slot in range(floor.slots):
				slots.append(-1 - slot)
			if s.consumables.get(Data.PLATFORM, 0) > 0:
				for gap in Board.interior_gaps(floor):
					candidates.append(
						{"op": "use", "kind": Data.PLATFORM, "floor": floor_index, "cell": gap}
					)
			for kind: String in s.inventory:
				if s.inventory[kind] > 0:
					var cells: Array[int] = (
						slots if Data.is_station(kind) else Board.cells_for(floor, kind)
					)
					for cell in cells:
						candidates.append(
							{"op": "place", "floor": floor_index, "kind": kind, "cell": cell}
						)
			for element in floor.elements:
				for op: String in ["demolish", "upgrade", "pack_up"]:
					candidates.append({"op": op, "floor": floor_index, "id": element.id})
				if Data.element(element.kind).get("gate", false):
					candidates.append({"op": "toggle", "floor": floor_index, "id": element.id})
				if Data.is_manned(element.kind):
					for kitten in range(-1, s.kittens.size()):
						candidates.append(
							{
								"op": "assign",
								"floor": floor_index,
								"id": element.id,
								"kitten": kitten
							}
						)
				if s.consumables.relocate > 0:
					var cells: Array[int] = (
						slots
						if Data.is_station(element.kind)
						else Board.cells_for(floor, element.kind)
					)
					for cell in cells:
						candidates.append(
							{"op": "relocate", "floor": floor_index, "id": element.id, "cell": cell}
						)
	return candidates.filter(
		func(c: Dictionary) -> bool: return Economy.command(s, c, true).is_empty()
	)


## The legal actions of actions(), grouped by kind of command for a short reply. One-off
## commands (use, buy, reserve, claim, reroll, expand_storage, upgrade) stay concrete.
## Each family that varies a cell, a kitten or an element id is folded into one entry:
##   place     {floor, kind, cells, count}: one per floor and stored kind.
##   relocate  {floor, id_choices, cells, count}: elements that can move to the same cells.
##   assign    {floor, id_choices, kittens}: elements that take the same crew choices.
##   demolish  {floor, ids}: every element of a floor; the command takes the whole list.
##   pack_up   {floor, ids, together}: the weapons and traps of a dormant floor that can be
##             packed up now one by one; the command takes ids as a list too, and together
##             (only when below the count of ids) is how many leading ids fit in one command.
## id_choices, cells and kittens list choices, not a batch: each command takes one of them as
## id, cell or kitten (relocating or crewing several elements is one command each). Only ids
## is a list the command takes whole.
## cells are inclusive [first, last] ranges (see cell_ranges). Floors come newest first.
## Expanding every entry gives exactly the commands actions() lists.
## The HUD can request a single floor. Pack up always spans the dormant floors.
static func action_families(s: RunState, focus := -1) -> Dictionary:
	var use_actions: Array = []
	var place_actions: Array = []
	var upgrade_actions: Array = []
	var assign_actions: Array = []
	var relocate_actions: Array = []
	var demolish_actions: Array = []
	var pack_actions: Array = []
	var toggle_actions: Array = []
	var families := {
		"use": use_actions,
		"shop": [],
		"place": place_actions,
		"upgrade": upgrade_actions,
		"assign": assign_actions,
		"relocate": relocate_actions,
		"demolish": demolish_actions,
		"pack_up": pack_actions,
		"toggle": toggle_actions
	}
	for consumable: String in Data.CONSUMABLES:
		var use := {"op": "use", "kind": consumable}
		if Economy.command(s, use, true).is_empty():
			use_actions.append(use)
	if s.phase != "CONCLAVE":
		return families
	var shop: Array = []
	for index in range(s.shop.size()):
		shop.append({"op": "buy", "index": index})
	for index in range(s.reserved.size()):
		shop.append({"op": "claim", "index": index})
	for index in range(s.shop.size()):
		shop.append({"op": "reserve", "index": index})
	shop.append({"op": "reroll"})
	if s.ruleset.storage_upgrades:
		shop.append({"op": "expand_storage"})
	families.shop = shop.filter(
		func(c: Dictionary) -> bool: return Economy.command(s, c, true).is_empty()
	)
	# All crewed posts offer the same healthy roster, except a manual post
	# cannot be reassigned to its current kitten (or cleared twice).
	var rosters: Dictionary[int, Array] = {}
	for floor_index in range(s.floors.size() - 1, -1, -1):
		var floor := s.floors[floor_index]
		var packable: Array = []
		if s.ruleset.pack_up and floor_index < s.floors.size() - 1:
			for element in floor.elements:
				var command := {"op": "pack_up", "floor": floor_index, "id": element.id}
				if Economy.command(s, command, true).is_empty():
					packable.append(element.id)
		if not packable.is_empty():
			var pack := {"op": "pack_up", "floor": floor_index, "ids": packable}
			var together := _packable_together(s, floor, packable)
			if together < packable.size():
				pack.together = together
			pack_actions.append(pack)
		if focus >= 0 and focus != floor_index:
			continue
		var shared := {}
		if s.consumables.get(Data.PLATFORM, 0) > 0:
			var gaps := Board.interior_gaps(floor)
			var build := {"op": "use", "kind": Data.PLATFORM, "floor": floor_index}
			if (
				not gaps.is_empty()
				and Economy.command(s, _with_cell(build, gaps[0]), true).is_empty()
			):
				build.cells = cell_ranges(gaps)
				build.count = gaps.size()
				use_actions.append(build)
		for kind: String in s.inventory:
			if s.inventory[kind] <= 0:
				continue
			var cells := placement_cells(s, kind, floor_index, shared)
			if not cells.is_empty():
				var place := {"op": "place", "floor": floor_index, "kind": kind}
				place.cells = cell_ranges(cells)
				place.count = cells.size()
				place_actions.append(place)
		var moves := {}
		var crews := {}
		var ids: Array = []
		for element in floor.elements:
			ids.append(element.id)
			if Data.element(element.kind).get("gate", false):
				var toggle := {"op": "toggle", "floor": floor_index, "id": element.id}
				if Economy.command(s, toggle, true).is_empty():
					toggle_actions.append(toggle)
			var upgrade := {"op": "upgrade", "floor": floor_index, "id": element.id}
			if Economy.command(s, upgrade, true).is_empty():
				upgrade_actions.append(upgrade)
			if Data.is_manned(element.kind):
				var excluded := element.kitten if element.manual else -2
				if not rosters.has(excluded):
					var roster: Array = []
					var assign := {"op": "assign", "floor": floor_index, "id": element.id}
					for kitten in range(-1, s.kittens.size()):
						assign.kitten = kitten
						if Economy.command(s, assign, true).is_empty():
							roster.append(kitten)
					rosters[excluded] = roster
				var kittens := rosters[excluded]
				if not kittens.is_empty():
					_group(
						crews,
						str(excluded),
						{"op": "assign", "floor": floor_index, "kittens": kittens},
						element.id
					)
			if s.consumables.relocate > 0:
				var cells := _legal_cells(floor, element.kind, element.id, shared, s.ruleset)
				var move := {"op": "relocate", "floor": floor_index, "id": element.id}
				if (
					not cells.is_empty()
					and Economy.command(s, _with_cell(move, cells[0]), true).is_empty()
				):
					_group(
						moves,
						JSON.stringify(cells),
						{
							"op": "relocate",
							"floor": floor_index,
							"cells": cell_ranges(cells),
							"count": cells.size()
						},
						element.id
					)
		assign_actions.append_array(crews.values())
		relocate_actions.append_array(moves.values())
		if (
			not ids.is_empty()
			and (
				Economy
				. command(s, {"op": "demolish", "floor": floor_index, "id": ids[0]}, true)
				. is_empty()
			)
		):
			demolish_actions.append({"op": "demolish", "floor": floor_index, "ids": ids})
	return families


## What pack_up could move now, or {} where the ruleset lacks it or no dormant floor holds a
## weapon or trap: items (their count), scrap_min and scrap_max (the cheapest and dearest
## pack-up), scrap (in stock) and free_storage (slots left).
static func pack_up_facts(s: RunState) -> Dictionary:
	if not s.ruleset.pack_up:
		return {}
	var items := 0
	var cheapest := 0
	var dearest := 0
	for index in range(s.floors.size() - 1):
		for element in s.floors[index].elements:
			if Data.is_station(element.kind) or Data.blocks_path(element.kind):
				continue
			var price := Data.pack_up_price(element.level)
			cheapest = price if items == 0 else mini(cheapest, price)
			dearest = maxi(dearest, price)
			items += 1
	if items == 0:
		return {}
	return {
		"items": items,
		"scrap_min": cheapest,
		"scrap_max": dearest,
		"scrap": s.stock.scrap,
		"free_storage": maxi(0, s.capacity - Economy.storage_used(s))
	}


## Collects element ids under one family entry per key, keeping first-seen order.
static func _group(groups: Dictionary, key: String, entry: Dictionary, id: int) -> void:
	if not groups.has(key):
		entry.id_choices = []
		groups[key] = entry
	var group_ids: Array = groups[key].id_choices
	group_ids.append(id)


## How many of the leading ids (each packable alone) one pack_up command can take: the scrap
## and the free storage slots run out together.
static func _packable_together(s: RunState, floor: FloorState, ids: Array) -> int:
	var scrap := s.stock.scrap
	var room := s.capacity - Economy.storage_used(s)
	var count := 0
	for id: int in ids:
		var element := Economy._find(floor.elements, "id", id)
		var price := Data.pack_up_price(element.level)
		if price > scrap or room <= 0:
			break
		scrap -= price
		room -= 1
		count += 1
	return count


static func _with_cell(c: Dictionary, cell: int) -> Dictionary:
	var concrete := c.duplicate()
	concrete.cell = cell
	return concrete


## The board preview and compact action list use the same validated placements.
static func placement_cells(
	s: RunState, kind: String, floor_index: int, shared := {}
) -> Array[int]:
	var cells := _legal_cells(s.floors[floor_index], kind, -1, shared, s.ruleset)
	if not cells.is_empty():
		var place := {"op": "place", "kind": kind, "floor": floor_index, "cell": cells[0]}
		if not Economy.command(s, place, true).is_empty():
			return []
	return cells


## How many cells accept a new item of this kind on a floor right now.
static func placement_room(s: RunState, kind: String, floor_index: int) -> int:
	return _legal_cells(s.floors[floor_index], kind, -1, {}, s.ruleset).size()


## The cells where kind may stand on a floor (moving element id, or -1 for a new one),
## exactly the cells _location accepts. shared caches answers that do not depend on the
## element. A blocking kind closes a route only on a cell whose removal cuts an entrance
## off the Nap Spot, so one search (_cut_cells) answers every cell at once.
static func _legal_cells(
	floor: FloorState, kind: String, id: int, shared: Dictionary, rules: Ruleset
) -> Array[int]:
	var weapons_block := rules.weapons_block_path
	var station := Data.is_station(kind)
	var blocking := not station and Board.blocks(kind, weapons_block)
	var key := (
		"station"
		if station
		else ("blocking:%d" % id if blocking else "ground:%d" % Board.cell_class(kind))
	)
	if shared.has(key):
		return shared[key]
	var occupied := {}
	for element in floor.elements:
		occupied[element.cell] = true
	var candidates: Array[int] = []
	if station:
		for slot in range(floor.slots):
			candidates.append(-1 - slot)
	else:
		for cell in Board.cells_for(floor, kind):
			if not Board.guarded(floor, cell, rules.entrance_guard):
				candidates.append(cell)
	var cut := _cut_cells(floor, id, weapons_block) if blocking else PackedByteArray()
	var cells: Array[int] = []
	for cell in candidates:
		if not occupied.has(cell) and (not blocking or cut[cell] == 0):
			cells.append(cell)
	shared[key] = cells
	return cells


## Marks each tile that a new wall would close a route with: a tile whose removal leaves
## an entrance without a path to the Nap Spot, when every blocking element but the one
## with id stands. Routes (Board.routes) are empty exactly when no such path exists. One
## depth-first search from the Nap Spot finds them all (articulation points, Tarjan),
## where trying each tile would need a route search per tile.
static func _cut_cells(floor: FloorState, id: int, weapons_block: bool) -> PackedByteArray:
	var width := floor.width
	var size := width * floor.height
	var blocked := PackedByteArray()
	blocked.resize(size)
	if floor.has_lanes():
		blocked.fill(1)
		for lane: int in floor.lanes:
			blocked[lane] = 0
	for element in floor.elements:
		if (
			element.id != id
			and element.cell >= 0
			and Board.blocks(element.kind, weapons_block, element.open)
		):
			blocked[element.cell] = 1
	var cut := PackedByteArray()
	cut.resize(size)
	var entries := PackedInt32Array()
	entries.resize(size)
	for entry: int in floor.entries:
		entries[entry] += 1
		cut[entry] = 1
	var order := PackedInt32Array()
	order.resize(size)
	order.fill(-1)
	var low := PackedInt32Array()
	low.resize(size)
	var parent := PackedInt32Array()
	parent.resize(size)
	var goal := floor.goal
	if blocked[goal]:
		cut.fill(1)
		return cut
	order[goal] = 0
	parent[goal] = -1
	var time := 1
	var stack := PackedInt32Array([goal])
	var tried := PackedInt32Array([0])
	while not stack.is_empty():
		var top := stack.size() - 1
		var cell := stack[top]
		var direction := tried[top]
		if direction < 4:
			tried[top] = direction + 1
			var step: Vector2i = Board.DIRECTIONS[direction]
			var x := cell % width + step.x
			@warning_ignore("integer_division")
			var y := cell / width + step.y
			if x < 0 or x >= width or y < 0 or y >= floor.height:
				continue
			var next := y * width + x
			if blocked[next]:
				continue
			if order[next] < 0:
				order[next] = time
				low[next] = time
				time += 1
				parent[next] = cell
				stack.append(next)
				tried.append(0)
			elif next != parent[cell]:
				low[cell] = mini(low[cell], order[next])
			continue
		stack.resize(top)
		tried.resize(top)
		var above := parent[cell]
		if above >= 0:
			low[above] = mini(low[above], low[cell])
			entries[above] += entries[cell]
			if low[cell] >= order[above] and entries[cell] > 0:
				cut[above] = 1
	for entry: int in floor.entries:
		if order[entry] < 0:
			cut.fill(1)
	return cut


## Sorted cells as inclusive [first, last] ranges: [3, 4, 5, 9] gives [[3, 5], [9, 9]].
static func cell_ranges(cells: Array) -> Array:
	var sorted := cells.duplicate()
	sorted.sort()
	var ranges: Array = []
	for cell: int in sorted:
		if not ranges.is_empty() and ranges.back()[1] + 1 == cell:
			ranges.back()[1] = cell
		else:
			ranges.append([cell, cell])
	return ranges
