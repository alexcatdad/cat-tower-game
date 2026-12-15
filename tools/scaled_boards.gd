extends SceneTree

const Board = preload("res://sim/board.gd")
const Run = preload("res://sim/run.gd")
const FloorState = preload("res://sim/state/floor_state.gd")

const SEED := 42
const ENCOUNTER_TICK_LIMIT := 20_000
const SAMPLE_STEP := 32
const DIMENSIONS: Array[Vector2i] = [
	Vector2i(5, 5),
	Vector2i(6, 12),
	Vector2i(12, 6),
	Vector2i(9, 60),
	Vector2i(60, 9),
	Vector2i(100, 100),
	Vector2i(160, 60),
	Vector2i(60, 160),
]


func _initialize() -> void:
	var started := Time.get_ticks_usec()
	var results: Array[Dictionary] = []
	var ok := true
	for dimensions in DIMENSIONS:
		var result := _encounter(dimensions.x, dimensions.y)
		results.append(result)
		ok = ok and not result.has("error")
	print(
		(
			JSON
			. stringify(
				{
					"ok": ok,
					"fixture": "scaled_board_encounters",
					"seed": SEED,
					"cases": results,
					"wall_usec": Time.get_ticks_usec() - started,
				}
			)
		)
	)
	quit(0 if ok else 1)


func _encounter(width: int, height: int) -> Dictionary:
	var started := Time.get_ticks_usec()
	var result := {"width": width, "height": height, "tiles": width * height}
	var game := Run.new(SEED)
	var floor: FloorState = game.s.floors.front()
	# Install the requested geometry before issuing any commands. Keep the starter stations.
	var middle := height >> 1
	floor.width = width
	floor.height = height
	floor.entries = [middle * width, width, (height - 2) * width]
	floor.goal = middle * width + width - 2
	floor.buildable.clear()
	for y in range(1, height - 1):
		for x in range(1, width - 1):
			var cell := y * width + x
			if cell != floor.goal:
				floor.buildable.append(cell)
	game._conclave()
	game.events.clear()
	game.s.inventory.wall = 1
	var wall := middle * width + 1
	var main_entry := floor.entries[0]
	var direct_route: Array = game.routes["basic:%d" % main_entry]
	if not direct_route.has(wall):
		return _error(result, "Wall fixture does not intersect the original route")
	var placements := [
		{"op": "place", "kind": "wall", "cell": wall},
		{"op": "place", "kind": "cannon", "cell": floor.goal - width},
		{"op": "place", "kind": "cannon", "cell": floor.goal + width},
	]
	for placement: Dictionary in placements:
		var error := game.apply(placement)
		if not error.is_empty():
			return _error(result, "Placement rejected with " + error)
	var path_lengths := {}
	for mode: String in ["basic", "smart"]:
		for entry: int in floor.entries:
			var key := "%s:%d" % [mode, entry]
			var path: Array = game.routes[key]
			if (
				path.is_empty()
				or path.front() != entry
				or path.back() != floor.goal
				or path.has(wall)
			):
				return _error(result, "Invalid route after placement: " + key)
			for index in range(1, path.size()):
				var from_cell: int = path[index - 1]
				var to_cell: int = path[index]
				if Board.distance(from_cell, to_cell, width) != 1:
					return _error(result, "Nonadjacent route cells: " + key)
			path_lengths[key] = path.size()
	result.path_cells = path_lengths
	var basic_length: int = path_lengths["basic:%d" % main_entry]
	var wall_detour: int = basic_length - direct_route.size()
	result.wall_detour_cells = wall_detour
	if wall_detour <= 0:
		return _error(result, "Wall did not lengthen the basic route")

	if not game.apply({"op": "start_wave"}).is_empty():
		return _error(result, "Wave failed to start")
	var schedule := game.s.combat.schedule
	var schedule_by_entry := {}
	for spawn in schedule:
		schedule_by_entry[spawn.entry] = schedule_by_entry.get(spawn.entry, 0) + 1
	var weapons_fired := {}
	var max_route_index := 0
	while game.s.phase == "COMBAT" and game.s.tick < ENCOUNTER_TICK_LIMIT:
		var count := mini(SAMPLE_STEP, ENCOUNTER_TICK_LIMIT - game.s.tick)
		var error := game.apply({"op": "step_ticks", "count": count})
		if not error.is_empty():
			return _error(result, "Combat step rejected with " + error)
		if game.s.phase == "COMBAT":
			weapons_fired.merge(game.s.combat.ready)
			for enemy in game.s.combat.enemies:
				max_route_index = maxi(max_route_index, enemy.index)
		game.events.clear()

	if (
		game.s.phase != "CONCLAVE"
		or game.s.wave != 2
		or game.s.settled_wave != 1
		or game.s.history.size() != 1
	):
		return _error(result, "Full encounter did not settle into wave two")
	var summary := game.s.history[0]
	if summary.kills + summary.leaks != schedule.size() or summary.duration != game.s.tick:
		return _error(result, "Settled wave did not account for the schedule and elapsed ticks")
	if weapons_fired.is_empty() or max_route_index < 1:
		return _error(
			result, "Combat samples did not observe a defender firing and an enemy moving"
		)
	(
		result
		. merge(
			{
				"outcome": "CLEARED",
				"phase_after_wave": game.s.phase,
				"placements": placements.size(),
				"buildable": floor.buildable.size(),
				"spawn_count": schedule.size(),
				"spawn_count_by_entry": schedule_by_entry,
				"max_observed_route_index": max_route_index,
				"weapons_observed_firing": weapons_fired.size(),
				"kills": summary.kills,
				"leaks": summary.leaks,
				"comfort": summary.comfort,
				"ticks": summary.duration,
				"wall_usec": Time.get_ticks_usec() - started,
				"hash": game.state_hash(),
			}
		)
	)
	return result


func _error(result: Dictionary, message: String) -> Dictionary:
	result.error = message
	return result
