extends RefCounted
## A small scenario builder for rule tests.
##
## Rule tests reach the state they need without a scripted player, so a balance change
## never decides whether a rule is tested. Build a run, edit its typed state (run.s) by
## hand, then reseat() it: the edited state loads the way a save does, so routes and the
## wave preview are derived again by the public sim, and every later step goes through
## Run.apply(). No private sim function is called.

const Run = preload("res://sim/run.gd")
const Board = preload("res://sim/board.gd")
const Combat = preload("res://sim/combat.gd")
const Economy = preload("res://sim/economy.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const RunState = preload("res://sim/state/run_state.gd")


## A Conclave on the given wave, on as many floors as the campaign has reached by then
## (or floor_count), the later floors generated from the run's seed.
static func at_wave(
	wave: int, rules: String = Run.RULES, seed_value: int = 42, floor_count: int = 0
) -> Run:
	var game := Run.new(seed_value, rules)
	@warning_ignore("integer_division")
	var floors := floor_count if floor_count > 0 else (wave - 1) / 5 + 1
	for level in range(2, floors + 1):
		game.s.floors.append(Board.floor_for(game.ruleset.layout_floors, seed_value, level))
	game.s.wave = wave
	return reseat(game)


## Turns a floor into a plain open grid: no layout, lanes, pads or lots. Tests that hand-build a
## floor's width, buildable mask and entrances call it first, so routing and placement see only
## what the test wrote.
static func open_grid(floor: FloorState) -> void:
	floor.layout_id = ""
	floor.lanes = []
	floor.pads = []
	floor.lots = []


## Reloads a hand-edited run through a snapshot. A Conclave first opens the wave's shop
## and crews its posts, as entering one does. Later references must come from the
## returned run's state, since loading replaces it.
static func reseat(game: Run) -> Run:
	var s: RunState = game.s
	if s.phase == "CONCLAVE":
		Economy.prepare(s)
	var state := s.to_dict()
	var current_floor: FloorState = s.floors.back()
	var snapshot := {
		"state": state,
		"preview": Combat.preview(s) if s.phase == "CONCLAVE" else game.preview,
		"routes": Board.routes(current_floor, 100, game.ruleset.weapons_block_path),
		"hash": JSON.stringify(state, "", true).sha256_text(),
	}
	if not game.restore_snapshot(snapshot, s.seed):
		push_error("Scenario: the edited state did not load")
	return game


## Advances a weapon's shot count to the first shot whose hit roll equals roll, so its
## next attack rolls exactly that. Rolls are per weapon, so nothing else is disturbed.
static func aim(s: RunState, weapon_id: int, roll: int) -> void:
	var shot: int = s.combat.shots.get(str(weapon_id), 0)
	while Combat.shot_roll(s, weapon_id, shot) != roll:
		shot += 1
	s.combat.shots[str(weapon_id)] = shot


## A crewed cannon on the boss's tile of the last floor whose next shot hits.
static func cannon_on_boss(game: Run, id: int = 99) -> void:
	aim(game.s, id, 0)
	game.s.floors[-1].elements.append(ElementState.new(id, "cannon", game.s.combat.boss.cell, 0))


## Drives a V1 finale from its Conclave to the exposed cord: a cannon finishes the
## Vacuum during its first suction, which then runs to completion. Returns false if
## the Vacuum never exposed its cord.
static func vacuum_to_cord(game: Run) -> bool:
	if game.apply({"op": "start_wave"}) != "":
		return false
	while game.s.phase == "COMBAT" and game.s.combat.boss.stage != "suction":
		game.apply({"op": "step_ticks", "count": 1})
	if game.s.phase != "COMBAT":
		return false
	game.s.combat.boss.hp = 1
	cannon_on_boss(game)
	for _tick in range(10_000):
		if game.s.phase != "COMBAT" or game.s.combat.boss.stage == "cord_exposed":
			break
		game.apply({"op": "step_ticks", "count": 1})
	return game.s.phase == "COMBAT" and game.s.combat.boss.stage == "cord_exposed"
