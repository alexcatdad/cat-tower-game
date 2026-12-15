extends SceneTree

const Board = preload("res://sim/board.gd")
const CombatData = preload("res://definitions/combat.gd")
const Run = preload("res://sim/run.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Event = preload("res://sim/event.gd")

const SEED := 42
const FLOORS := 100
const WAVES := FLOORS * 5
const PREFIX_TICKS := 120
const FULL_REGULAR_WAVE := WAVES - 1
const FIXTURE_COMFORT := 100_000
const ENCOUNTER_TICK_BUDGET := 120_000

var game: Run
var generated_choices := 0
var assignments := 0
var placement_usec := PackedInt64Array()
var choice_usec := PackedInt64Array()
var wave_setup_usec := PackedInt64Array()
var sampled_ticks := 0
var regular_ticks := 0
var regular_usec := 0
var scheduled_enemies := 0
var full_wave_enemies := 0
var regular_weapon_fired := false


func _initialize() -> void:
	var started := Time.get_ticks_usec()
	game = Run.new(SEED, Run.ENDURANCE_RULES)
	# The fixture measures structure and scale, so every encounter must end on its own.
	# Since mobs gained signature abilities (#17), settle-in crawlers stay on the Nap Spot
	# until repelled, which the fixture's lone defender cannot do: wave 499 drained even the
	# fixture's 100,000 comfort. Abilities are off here; rule tests cover them.
	game.ruleset = game.ruleset.with({"mob_abilities": false, "final_wave": WAVES})
	game.s.use_ruleset(game.ruleset)
	for floor_number in range(1, FLOORS + 1):
		if not _place_defenses():
			_fail("Placement failed on floor %d" % floor_number)
			return
		for wave_number in range((floor_number - 1) * 5 + 1, floor_number * 5 + 1):
			if game.s.wave != wave_number or not _begin_wave():
				_fail("Could not start wave %d" % wave_number)
				return
			if wave_number < FULL_REGULAR_WAVE:
				if not _sample_wave():
					_fail("Could not sample wave %d" % wave_number)
					return
			elif wave_number == FULL_REGULAR_WAVE:
				full_wave_enemies = game.s.combat.schedule.size()
				var before_tick: int = game.s.tick
				var before_usec := Time.get_ticks_usec()
				if not _finish_encounter("CONCLAVE"):
					_fail("Could not finish the regular encounter on floor 100")
					return
				regular_usec = Time.get_ticks_usec() - before_usec
				regular_ticks = game.s.tick - before_tick
			else:
				_finish_tower(started)
				return
		if not _choose_floor(floor_number):
			_fail("Could not choose the next floor after floor %d" % floor_number)
			return


func _apply(command: Dictionary) -> bool:
	var error := game.apply(command)
	if error.is_empty():
		return true
	printerr(JSON.stringify({"error": error, "command": command, "wave": game.s.wave}))
	return false


func _place_defenses() -> bool:
	var floor: FloorState = game.s.floors.back()
	var main_path: Array = game.routes["basic:%d" % floor.entries[0]]
	var wall_cell := -1
	for index in range(main_path.size() - 2, 0, -1):
		var cell: int = main_path[index]
		if floor.buildable.has(cell):
			wall_cell = cell
			break
	if wall_cell < 0:
		return false
	# Supply stock explicitly so the fixture measures placement rather than shop luck.
	game.s.inventory.wall = 1
	game.s.inventory.cannon = 1
	var before := Time.get_ticks_usec()
	if not _apply({"op": "place", "kind": "wall", "cell": wall_cell}):
		return false
	placement_usec.append(Time.get_ticks_usec() - before)
	var cannon_cell := -1
	for index in range(main_path.size() - 3, 0, -1):
		var cell: int = main_path[index]
		if cell != wall_cell and floor.buildable.has(cell):
			cannon_cell = cell
			break
	if cannon_cell < 0:
		return false
	before = Time.get_ticks_usec()
	if not _apply({"op": "place", "kind": "cannon", "cell": cannon_cell}):
		return false
	placement_usec.append(Time.get_ticks_usec() - before)
	if game.s.floors.size() == FLOORS:
		var cannon: ElementState = floor.elements.back()
		if not _apply({"op": "assign", "id": cannon.id, "kitten": 0}):
			return false
		assignments += 1
	return true


func _begin_wave() -> bool:
	var before := Time.get_ticks_usec()
	if not _apply({"op": "start_wave"}):
		return false
	wave_setup_usec.append(Time.get_ticks_usec() - before)
	scheduled_enemies += game.s.combat.schedule.size()
	return true


func _sample_wave() -> bool:
	if not _apply({"op": "step_ticks", "count": PREFIX_TICKS}) or game.s.phase != "COMBAT":
		return false
	sampled_ticks += PREFIX_TICKS
	# Release sampled waves early. The fixture runs the last regular wave and boss in full.
	game.s.combat.schedule.clear()
	game.s.combat.enemies.clear()
	game.s.combat.next = 0
	return _apply({"op": "step_ticks", "count": 1})


func _choose_floor(floor_number: int) -> bool:
	if game.s.phase != "FLOOR_CHOICE" or game.s.choices.size() != 3:
		return false
	generated_choices += game.s.choices.size()
	var before := Time.get_ticks_usec()
	var chosen := _apply(
		{"op": "choose_floor", "index": (SEED + floor_number) % game.s.choices.size()}
	)
	choice_usec.append(Time.get_ticks_usec() - before)
	game.events.clear()
	return chosen


func _finish_encounter(expected_phase: String) -> bool:
	# Permit actual leaks and boss drain without the organic campaign's survival constraint.
	game.s.comfort = FIXTURE_COMFORT
	var deadline := game.s.tick + ENCOUNTER_TICK_BUDGET
	while game.s.phase == "COMBAT" and game.s.tick < deadline:
		var count := mini(1000, deadline - game.s.tick)
		if not _apply({"op": "step_ticks", "count": count}):
			return false
		if (
			expected_phase == "CONCLAVE"
			and game.s.phase == "COMBAT"
			and not game.s.combat.ready.is_empty()
		):
			regular_weapon_fired = true
	return game.s.phase == expected_phase


func _finish_tower(started: int) -> void:
	var before_tick: int = game.s.tick
	var before_usec := Time.get_ticks_usec()
	var route := game.s.combat.boss.route
	game.events.clear()
	if not _finish_encounter("VICTORY"):
		_fail("The final encounter did not finish")
		return
	var boss_usec := Time.get_ticks_usec() - before_usec
	var floors_visited: Array = []
	for event: Event in game.events:
		if event.code == "boss_floor":
			floors_visited.append(event.fields.floor_number)
	if (
		floors_visited != range(1, FLOORS + 1)
		or route.size() != FLOORS
		or game.s.history.size() != WAVES
	):
		_fail("Boss traversal or wave history stopped early")
		return
	var floor: FloorState = game.s.floors.back()
	var regular := game.s.history[FULL_REGULAR_WAVE - 1]
	if regular.leaks + regular.kills != full_wave_enemies:
		_fail("The regular encounter did not account for every scheduled enemy")
		return
	if not regular_weapon_fired:
		_fail("The floor 100 defender never fired")
		return
	var path_lengths := {}
	for key: String in game.routes:
		var key_route: Array = game.routes[key]
		path_lengths[key] = key_route.size()
	var elapsed := Time.get_ticks_usec() - started
	print(
		(
			JSON
			. stringify(
				{
					"ok": true,
					"fixture": "sampled_extreme_tower",
					"seed": SEED,
					"floors": FLOORS,
					"waves_prepared": wave_setup_usec.size(),
					"sampled_waves": WAVES - 2,
					"sample_ticks_per_wave": PREFIX_TICKS,
					"sampled_combat_ticks": sampled_ticks,
					"fixture_resolution_ticks": WAVES - 2,
					"generated_floor_choices": generated_choices,
					"selected_floor_choices": choice_usec.size(),
					"placement_commands": placement_usec.size(),
					"assignment_commands": assignments,
					"scheduled_regular_enemies": scheduled_enemies,
					"floor_100":
					{
						"width": floor.width,
						"height": floor.height,
						"tiles": floor.width * floor.height,
						"buildable": floor.buildable.size(),
						"slots": floor.slots,
						"route_cell_counts": path_lengths
					},
					"full_regular_encounter":
					{
						"wave": FULL_REGULAR_WAVE,
						"ticks": regular_ticks,
						"wall_usec": regular_usec,
						"enemies": full_wave_enemies,
						"kills": regular.kills,
						"leaks": regular.leaks,
						"defender_fired": regular_weapon_fired
					},
					"full_boss_encounter":
					{
						"wave": WAVES,
						"ticks": game.s.tick - before_tick,
						"wall_usec": boss_usec,
						"route_sections": route.size(),
						"floors_visited": floors_visited.size(),
						"stage_ticks": CombatData.BOSS_STAGE_TICKS
					},
					"logical_ticks": game.s.tick,
					"wall_usec": elapsed,
					"placement_usec": _timings(placement_usec),
					"floor_choice_usec": _timings(choice_usec),
					"wave_setup_usec": _timings(wave_setup_usec),
					"hash": game.state_hash(),
				}
			)
		)
	)
	quit()


func _timings(samples: PackedInt64Array) -> Dictionary:
	samples.sort()
	@warning_ignore("integer_division")
	return {
		"p50": samples[(samples.size() * 50 + 99) / 100 - 1],
		"p95": samples[(samples.size() * 95 + 99) / 100 - 1],
		"max": samples[-1]
	}


func _fail(message: String) -> void:
	printerr(JSON.stringify({"ok": false, "error": message}))
	quit(1)
