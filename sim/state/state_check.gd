extends RefCounted
## Sanity bounds for a state read from a save. The loader reproduces the saved dictionary
## exactly, so a self-consistent hand edit passes the digest; this refuses the edits that no play
## can reach and that the simulation would choke on (a wave far past the last, a floor with no
## entrance, a cell off the board, an unknown kind, a negative stock). It reads only the typed
## state, never definitions that a layout or balance edit could change, so old saves keep loading.

const RunState = preload("res://sim/state/run_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const EconomyData = preload("res://definitions/economy.gd")
const CombatData = preload("res://definitions/combat.gd")

const PHASES := [
	"INITIALIZE",
	"PREPARATION",
	"COMBAT",
	"PAUSED",
	"RESOLUTION",
	"EXPANSION",
	"CONCLAVE",
	"FLOOR_CHOICE",
	"VICTORY",
	"FAILURE"
]
## Past this a campaign's waves cost minutes each to plan.
const MAX_WAVE := 1_000
const MAX_FLOORS := 200
const MAX_SIDE := 256
const MAX_STOCK := 1_000_000_000
const MAX_ELEMENT_LEVEL := 100

## Why the last state was refused, for tests and logs.
static var reason := ""


## Whether the state is sane. The reason it is not is left in `reason`.
static func sound(s: RunState) -> bool:
	reason = _problem(s)
	return reason.is_empty()


static func _problem(s: RunState) -> String:
	if not s.phase in PHASES:
		return _bad("phase")
	if s.final_wave < 0 or s.final_wave > MAX_WAVE:
		return _bad("final_wave")
	if s.wave < 1 or s.wave > s.last_wave():
		return _bad("wave")
	if s.tick < 0 or s.comfort < 0 or s.comfort > MAX_STOCK:
		return _bad("tick or comfort")
	if s.fish < 0 or s.fish > MAX_STOCK or s.capacity < 0 or s.capacity > MAX_STOCK:
		return _bad("fish or capacity")
	for table: Dictionary in [s.inventory, s.stock, s.pending, s.consumables]:
		for key: String in table:
			var amount: int = table[key]
			if amount < 0 or amount > MAX_STOCK:
				return _bad("stock")
	if not s.stock.has("scrap") or s.storage_upgrades < 0:
		return _bad("scrap")
	if s.storage_upgrades > EconomyData.STORAGE_UPGRADE_COSTS.size():
		return _bad("storage upgrades")
	for kind: String in ["power", "slow", "comfort", "relocate"]:
		if not s.consumables.has(kind):
			return _bad("consumables")
	for kind: String in s.inventory:
		if not EconomyData.PRICES.has(kind):
			return _bad("inventory kind")
	for kind: String in s.recovered:
		var copies := s.recovered[kind]
		var levels: Array = s.stored_levels.get(kind, [])
		if (
			not s.ruleset.descending
			or copies <= 0
			or copies > levels.size()
			or copies > s.inventory.get(kind, 0)
		):
			return _bad("recovered defenders")
	for kind: String in s.shop + s.reserved:
		# A bought slot stays empty until the shop refreshes.
		if not kind.is_empty() and not EconomyData.PRICES.has(kind):
			return _bad("shop kind")
	if s.floors.is_empty() or s.floors.size() > MAX_FLOORS or s.choices.size() > MAX_FLOORS:
		return _bad("floors")
	var kitten_ids := {}
	for kitten in s.kittens:
		if kitten.id < 0 or kitten_ids.has(kitten.id):
			return _bad("kitten id")
		kitten_ids[kitten.id] = true
	var element_ids := {}
	for floor in s.floors + s.choices:
		var found := _floor_problem(floor, kitten_ids, element_ids)
		if not found.is_empty():
			return found
	if s.phase in ["COMBAT", "PAUSED"] and s.combat == null:
		return _bad("combat")
	if s.combat != null:
		return _combat_problem(s)
	return ""


static func _bad(why: String) -> String:
	return why


static func _on_board(floor: FloorState, cell: int) -> bool:
	return cell >= 0 and cell < floor.width * floor.height


static func _floor_problem(
	floor: FloorState, kitten_ids: Dictionary, element_ids: Dictionary
) -> String:
	if floor.width < 1 or floor.height < 1 or floor.width > MAX_SIDE or floor.height > MAX_SIDE:
		return _bad("floor size")
	if floor.entries.is_empty() or not _on_board(floor, floor.goal):
		return _bad("floor entrances")
	if floor.slots < 0 or floor.slots > MAX_SIDE:
		return _bad("station slots")
	for cell: int in floor.entries + floor.buildable + floor.lanes + floor.pads + floor.lots:
		if not _on_board(floor, cell):
			return _bad("floor cell")
	for cell: int in floor.entries:
		if floor.has_lanes() and not floor.lanes.has(cell):
			return _bad("entrance off the lanes")
	if floor.has_lanes() and not floor.lanes.has(floor.goal):
		return _bad("Nap Spot off the lanes")
	for element in floor.elements:
		if element_ids.has(element.id) or element.id < 0:
			return _bad("element id")
		element_ids[element.id] = true
		if element.cell >= 0 and not _on_board(floor, element.cell):
			return _bad("element cell")
		if element.cell < 0 and -1 - element.cell >= MAX_SIDE:
			return _bad("station slot")
		if not EconomyData.ELEMENTS.has(element.kind):
			return _bad("element kind")
		if element.level < 1 or element.level > MAX_ELEMENT_LEVEL:
			return _bad("element level")
		if element.kitten != -1 and not kitten_ids.has(element.kitten):
			return _bad("element kitten")
	return ""


static func _combat_problem(s: RunState) -> String:
	var floor: FloorState = s.floors.back()
	if s.combat.next < 0 or s.combat.next > s.combat.schedule.size() or s.combat.elapsed < 0:
		return _bad("combat clock")
	var enemy_ids := {}
	for enemy in s.combat.enemies:
		if enemy_ids.has(enemy.id) or not CombatData.ENEMIES.has(enemy.kind):
			return _bad("enemy")
		enemy_ids[enemy.id] = true
		if not _on_board(floor, enemy.cell):
			return _bad("enemy cell")
		if enemy.index < 0 or enemy.index > enemy.path.size() or enemy.hp < 0:
			return _bad("enemy progress")
		for cell: int in enemy.path:
			if not _on_board(floor, cell):
				return _bad("enemy path")
	for spawn in s.combat.schedule:
		if not CombatData.ENEMIES.has(spawn.kind) or not _on_board(floor, spawn.entry):
			return _bad("spawn")
		# A walker needs a route from the entrance it spawns at.
		var spawned: Dictionary = CombatData.ENEMIES[spawn.kind]
		if spawned.route != "flying" and not floor.entries.has(spawn.entry):
			return _bad("spawn entrance")
	return ""
