extends RefCounted
## Edge and rule cases that the reliability matrix (docs/RELIABILITY_MATRIX.md) listed as open: a
## shielded raccoon against a rookie and a veteran, Chonkinator against an injured crew and a
## producing station, Vacuum unplug around a pause, a freed kitten, wrapper speed under the slow
## buffs, the Lookout cap, a kitten turning veteran mid-wave, a recruit with nothing to crew, and a
## roster of hundreds.

const Run = preload("res://sim/run.gd")
const Board = preload("res://sim/board.gd")
const Combat = preload("res://sim/combat.gd")
const Economy = preload("res://sim/economy.gd")
const Modifiers = preload("res://sim/modifiers.gd")
const Data = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const RunState = preload("res://sim/state/run_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const ClimbSection = preload("res://sim/state/climb_section.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const Session = preload("res://game/session.gd")
const Records = preload("res://game/records.gd")
const Scenario = preload("res://tests/scenario.gd")
const Events = preload("res://tests/events.gd")
const Event = preload("res://sim/event.gd")

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("MatrixGaps: " + message)


static func run() -> Array:
	failures = []
	shielded_raccoon_rookie_and_veteran()
	veteran_on_the_twelfth_xp()
	chonkinator_destroys_a_weapon_of_an_injured_kitten()
	chonkinator_and_a_station_due_on_the_same_tick()
	unplug_around_a_pause()
	demolish_frees_the_kitten()
	wrapper_speed_floor_under_slow()
	ranger_intel_and_the_lookout_cap()
	recruit_with_nothing_to_crew()
	roster_of_hundreds()
	return failures


# --- A small combat fixture -------------------------------------------------------------


static func _state(wave: int = 1) -> RunState:
	var s := RunState.new(415, wave)
	s.floors.append(Board.generate(123, 1))
	s.kittens.append(KittenState.new(0, 0))
	s.kittens.append(KittenState.new(1, EconomyData.VETERAN_XP))
	return s


## An enemy standing on `cell`, one tile from the end of its route.
static func _enemy(kind: String, hp: int, cell: int, id: int) -> EnemyState:
	var enemy := EnemyState.new(id, kind, cell, hp)
	enemy.distance = 1
	return enemy


## Advances a weapon's shot count to the first shot whose hit roll equals roll.
static func _aim(s: RunState, weapon_id: int, roll: int) -> void:
	var shot: int = s.combat.shots.get(str(weapon_id), 0)
	while Combat.shot_roll(s, weapon_id, shot) != roll:
		shot += 1
	s.combat.shots[str(weapon_id)] = shot


## The stamina a cannon crewed by `kitten` (0 a rookie, 1 a veteran) takes off a target of
## `kind`, with the power consumable active when `powered`.
static func _cannon_damage(kitten: int, kind: String, powered: bool) -> int:
	var s := _state()
	Combat.prepare(s, Board.routes(s.floors[0]))
	if powered:
		Modifiers.use_consumable(s.modifiers, "power", 0)
	var floor := s.floors[0]
	var cannon := ElementState.new(5, "cannon", floor.goal - 1, kitten)
	floor.elements.append(cannon)
	var target := _enemy(kind, 500, floor.goal, 0)
	_aim(s, cannon.id, 0)
	Combat._fire(s, floor, [target])
	return 500 - target.hp


# --- Mobs -------------------------------------------------------------------------------


## A shielded raccoon facing a rookie and a veteran in the same volley, with power active: each
## shot takes what it takes alone (the rookie pays the armor, the veteran does not), and the
## veteran's shot is the stronger.
static func shielded_raccoon_rookie_and_veteran() -> void:
	for powered: bool in [false, true]:
		var label := "with power" if powered else "without power"
		var rookie := _cannon_damage(0, "shielded", powered)
		var veteran := _cannon_damage(1, "shielded", powered)
		var rookie_on_mouse := _cannon_damage(0, "mouse", powered)
		check(
			rookie > 0 and veteran > rookie,
			"%s a veteran out-hits a rookie: %d, %d" % [label, veteran, rookie]
		)
		check(
			rookie < rookie_on_mouse,
			"%s the shield armor costs the rookie: %d, %d" % [label, rookie, rookie_on_mouse]
		)
		var s := _state()
		Combat.prepare(s, Board.routes(s.floors[0]))
		if powered:
			Modifiers.use_consumable(s.modifiers, "power", 0)
		var floor := s.floors[0]
		var rookie_cannon := ElementState.new(5, "cannon", floor.goal - 1, 0)
		var veteran_cannon := ElementState.new(6, "cannon", floor.goal - 2, 1)
		floor.elements.append_array([rookie_cannon, veteran_cannon])
		var target := _enemy("shielded", 500, floor.goal, 0)
		_aim(s, rookie_cannon.id, 0)
		_aim(s, veteran_cannon.id, 0)
		Combat._fire(s, floor, [target])
		check(
			500 - target.hp == rookie + veteran,
			(
				"%s both on one tick take %d, not the sum %d + %d: %d"
				% [label, 500 - target.hp, rookie, veteran, rookie + veteran]
			)
		)


# --- Kittens ----------------------------------------------------------------------------


## A kitten on 11 XP earns the 12th with a kill mid-wave: that shot used rookie stats, the next
## one the veteran's (more damage, a longer interval).
static func veteran_on_the_twelfth_xp() -> void:
	var s := _state()
	Combat.prepare(s, Board.routes(s.floors[0]))
	var floor := s.floors[0]
	s.kittens[0].xp = EconomyData.VETERAN_XP - 1
	var cannon := ElementState.new(5, "cannon", floor.goal - 1, 0)
	floor.elements.append(cannon)
	var key := str(cannon.id)
	var finisher := _enemy("mouse", 1, floor.goal, 0)
	_aim(s, cannon.id, 0)
	Combat._fire(s, floor, [finisher])
	check(finisher.hp <= 0, "the 11 XP kitten's shot kills the mouse")
	check(
		s.kittens[0].xp == EconomyData.VETERAN_XP, "the kill is its 12th XP: %d" % s.kittens[0].xp
	)
	var rookie_interval: int = s.combat.ready[key] - s.tick
	var big := _enemy("mouse", 500, floor.goal, 1)
	s.tick = s.combat.ready[key]
	_aim(s, cannon.id, 0)
	Combat._fire(s, floor, [big])
	var veteran_interval: int = s.combat.ready[key] - s.tick
	check(
		veteran_interval == rookie_interval + Data.VETERAN_EXTRA_INTERVAL,
		(
			"the next shot waits the veteran interval: %d after %d"
			% [veteran_interval, rookie_interval]
		)
	)
	check(
		500 - big.hp == _cannon_damage(1, "mouse", false),
		"the next shot hits for the veteran damage: %d" % (500 - big.hp)
	)


# --- Bosses -----------------------------------------------------------------------------


## The live floor's boss route and the cells of its first few path steps, after the wave starts.
static func _boss_wave() -> Run:
	var game := Scenario.at_wave(Data.V1_CHONKINATOR_WAVE, Run.V1_RULES)
	check(game.apply({"op": "start_wave"}) == "", "the boss wave starts")
	return game


## Chonkinator crushing a weapon whose kitten is already injured must not erase the injury: the
## kitten stays hurt until its recovery tick, and the roster keeps it.
static func chonkinator_destroys_a_weapon_of_an_injured_kitten() -> void:
	var game := _boss_wave()
	var boss := game.s.combat.boss
	var live := game.s.floors.size() - 1
	var floor := game.s.floors[live]
	var path: Array = boss.route[live].path
	var cell: int = path[1]
	var weapon := ElementState.new(900, "cannon", cell, 0)
	floor.elements.append(weapon)
	Economy.injure(game.s, 0, weapon.id)
	var until: int = game.s.kittens[0].injured_until
	check(until > game.s.tick, "the kitten is injured before the boss arrives")
	var destroyed := false
	for _step in range(2000):
		if game.s.phase != "COMBAT" or not floor.elements.has(weapon):
			break
		game.apply({"op": "step_ticks", "count": 5})
	destroyed = not floor.elements.has(weapon)
	check(destroyed, "the boss destroys the weapon on its path")
	check(game.s.lost_elements.has(str(weapon.id)), "the loss is recorded")
	check(
		game.s.kittens.size() >= 1 and game.s.kittens[0].id == 0,
		"the kitten is still on the roster"
	)
	check(
		game.s.kittens[0].injured_until == until,
		(
			"destroying its weapon did not erase the injury: %d, was %d"
			% [game.s.kittens[0].injured_until, until]
		)
	)
	check(
		Events.schema_errors(game.events).is_empty(),
		"the events match the schema: %s" % [Events.schema_errors(game.events)]
	)


## Chonkinator reaching an exterior slot on the very tick its station falls due: the contact
## runs first and the station never serves that output.
static func chonkinator_and_a_station_due_on_the_same_tick() -> void:
	var probe := _boss_wave()
	var live := probe.s.floors.size() - 1
	var section: ClimbSection = probe.s.combat.boss.route[live]
	if section.slot < 0:
		check(false, "the live floor's boss route has an exterior slot")
		return
	var slot_cell: int = -1 - section.slot
	var contact_tick := -1
	var kitchen := ElementState.new(901, "kitchen", slot_cell, -1)
	probe.s.floors[live].elements.append(kitchen)
	for _step in range(5000):
		if probe.s.phase != "COMBAT" or not probe.s.floors[live].elements.has(kitchen):
			break
		probe.apply({"op": "step_ticks", "count": 1})
	if probe.s.floors[live].elements.has(kitchen):
		check(false, "the boss never reached the exterior slot")
		return
	contact_tick = probe.s.tick
	var game := _boss_wave()
	var station := ElementState.new(901, "kitchen", slot_cell, -1)
	var floor := game.s.floors[live]
	floor.elements.append(station)
	station.due = contact_tick
	game.s.production_due = contact_tick
	var queued: int = game.s.pending.get("power", 0)
	var announced := 0
	while game.s.tick < contact_tick and game.s.phase == "COMBAT":
		game.apply({"op": "step_ticks", "count": 1})
	for event: Event in game.events:
		if event.code == "production_upgraded" or event.code == "station_produced":
			announced += 1
	check(not floor.elements.has(station), "the station is destroyed on the tick it was due")
	check(game.s.pending.get("power", 0) == queued, "it served no output on that tick")
	check(station.produced == 0, "it counts no production")
	check(announced == 0, "nothing about the station was announced as produced")
	check(
		game.s.production_due == -1 or game.s.production_due > contact_tick,
		"no stale deadline remains"
	)


## Vacuum `unplug` sent while paused is refused without a change, and works right after resuming.
static func unplug_around_a_pause() -> void:
	var game := Scenario.at_wave(Data.V1_FINAL_WAVE, Run.V1_RULES, 42, 1)
	if not Scenario.vacuum_to_cord(game):
		check(false, "the Vacuum exposes its cord")
		return
	var session := Session.new(game)
	check(session.submit({"op": "pause"}).error == "", "the session pauses")
	var frozen := game.state_hash()
	var refused: String = session.submit({"op": "unplug"}).error
	check(refused == "wrong_phase", "unplug while paused is refused: %s" % refused)
	check(
		game.state_hash() == frozen and game.s.combat.boss.stage == "cord_exposed",
		"the refusal changed nothing"
	)
	check(session.submit({"op": "resume"}).error == "", "the session resumes")
	var accepted: String = session.submit({"op": "unplug"}).error
	check(accepted == "", "unplug right after resuming works: %s" % accepted)
	check(game.s.phase != "COMBAT", "the unplugged Vacuum ends the wave: %s" % game.s.phase)


# --- Defenses ---------------------------------------------------------------------------


## Demolishing a manned weapon sends its kitten back to the pool, where the next weapon that has
## no crew takes it at once.
static func demolish_frees_the_kitten() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	var kittens := game.s.kittens.size()
	var floor: FloorState = game.s.floors.back()
	var cells := _cannon_cells(game)
	check(cells.size() > kittens, "enough cannon cells to outnumber the kittens: %d" % cells.size())
	for index in range(kittens + 1):
		floor.elements.append(ElementState.new(100 + index, "cannon", cells[index], -1))
	game = Scenario.reseat(game)
	floor = game.s.floors.back()
	var weapons: Array[ElementState] = []
	for element: ElementState in floor.elements:
		if element.kind == "cannon":
			weapons.append(element)
	var manned := weapons.filter(func(w: ElementState) -> bool: return w.kitten >= 0)
	var waiting := weapons.filter(func(w: ElementState) -> bool: return w.kitten < 0)
	check(
		manned.size() == kittens and waiting.size() == 1,
		"every kitten is crewing and one weapon waits: %d, %d" % [manned.size(), waiting.size()]
	)
	if manned.is_empty() or waiting.is_empty():
		return
	var gone: ElementState = manned[0]
	var freed: int = gone.kitten
	var taker_id: int = waiting[0].id
	check(game.apply({"op": "demolish", "id": gone.id}) == "", "the manned weapon is demolished")
	var taker: ElementState = null
	for element: ElementState in game.s.floors.back().elements:
		if element.id == taker_id:
			taker = element
	check(
		taker != null and taker.kitten == freed,
		"the waiting weapon takes the freed kitten %d" % freed
	)
	check(game.s.kittens.size() == kittens, "no kitten was lost")


## The cells where the current floor accepts a cannon.
static func _cannon_cells(game: Run) -> Array[int]:
	var cells: Array[int] = []
	for action: Dictionary in game.actions():
		if action.get("op") == "place" and action.get("kind") == "cannon":
			var cell: int = action.cell
			cells.append(cell)
	return cells


## A level 1 to 3 wrapper under the slow consumable and tuna maki never stops an enemy: the speed
## floor holds and the product stays above zero.
static func wrapper_speed_floor_under_slow() -> void:
	var tile_speed: Dictionary = EconomyData.element("wrapper").tile_speed
	var speed_min: int = tile_speed.min
	for slow: bool in [false, true]:
		for maki: bool in [false, true]:
			for level: int in [1, 2, 3]:
				var s := _state()
				Combat.prepare(s, Board.routes(s.floors[0]))
				var floor := s.floors[0]
				var route: Array = Board.routes(floor)["basic:%d" % floor.entries[0]]
				var path: Array[int] = []
				path.assign(route)
				var wrapper := ElementState.new(11, "wrapper", path[0], -1)
				wrapper.level = level
				if slow:
					Modifiers.use_consumable(s.modifiers, "slow", 0)
				if maki:
					Modifiers.use_consumable(s.modifiers, "tuna_maki", 0)
				var walker := EnemyState.new(3, "bunny", path[0], 50)
				walker.path.assign(path)
				walker.distance = path.size() - 1
				var speed := Combat._speed(s, walker, {path[0]: wrapper})
				var percent: int = tile_speed.base + tile_speed.per_level * (level - 1)
				if maki:
					percent = maxi(speed_min, percent * Data.MAKI_TILE_SPEED_PERCENT / 100)
				percent = maxi(speed_min, percent)
				var expected := percent
				if slow:
					expected = percent * Data.SLOW_SPEED_PERCENT / 100
				var label := "level %d, slow %s, maki %s" % [level, slow, maki]
				check(speed > 0, "a wrapper never stops an enemy (%s): %d" % [label, speed])
				check(
					speed == expected, "wrapper speed is %d, got %d (%s)" % [expected, speed, label]
				)
				var moved := walker.copy()
				Combat._move(s, floor, moved, {path[0]: wrapper})
				check(moved.progress > 0, "the enemy still advances (%s)" % label)


# --- Stations ---------------------------------------------------------------------------


## The Ranger School's intel raises the Lookout one step per delivery and stops at 2, and the
## wave preview shows more at each step.
static func ranger_intel_and_the_lookout_cap() -> void:
	var cap: int = EconomyData.OUTPUTS.intel.max
	check(cap == 2, "the Lookout cap is 2")
	check(EconomyData.producer("intel") == "ranger", "the Ranger School serves intel")
	var game := Scenario.at_wave(3, Run.V1_RULES)
	Combat.prepare(game.s, {})
	check(game.s.lookout == 0, "no intel before the first delivery")
	var shown: Array = []
	for delivery in range(1, cap + 2):
		game.s.pending.clear()
		game.s.pending["intel"] = 1
		game.s.settled_wave = 0
		Economy.settle(game.s)
		shown.append(game.s.lookout)
		check(
			game.s.lookout == mini(delivery, cap),
			"delivery %d gives lookout %d" % [delivery, game.s.lookout]
		)
	check(shown == [1, 2, 2], "one step per delivery, capped: %s" % [shown])
	game.s.pending.clear()
	game.s.pending["intel"] = 5
	game.s.settled_wave = 0
	Economy.settle(game.s)
	check(game.s.lookout == cap, "five intel at once still cap at %d" % cap)
	var preview := Combat.preview(game.s)
	check(preview.has("schedule"), "the preview shows the schedule at the cap")
	game.s.lookout = 0
	check(not Combat.preview(game.s).has("schedule"), "and hides it without intel")


## An Academy recruit arriving when every weapon already has its crew sits idle: no error, the
## roster grows by one and the newcomer holds no weapon.
static func recruit_with_nothing_to_crew() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	var crew := game.s.kittens.size()
	var floor: FloorState = game.s.floors.back()
	var cells := _cannon_cells(game)
	for index in range(crew):
		floor.elements.append(ElementState.new(100 + index, "cannon", cells[index], -1))
	game = Scenario.reseat(game)
	floor = game.s.floors.back()
	Combat.prepare(game.s, {})
	game.s.pending.clear()
	game.s.pending["recruit"] = 1
	game.s.settled_wave = 0
	game.s.events.clear()
	var before := game.s.kittens.size()
	Economy.settle(game.s)
	check(game.s.kittens.size() == before + 1, "the recruit joins the roster")
	var newcomer: KittenState = game.s.kittens.back()
	var crewing := 0
	for element: ElementState in floor.elements:
		if element.kind == "cannon" and element.kitten < 0:
			crewing += 1
		if element.kitten == newcomer.id:
			crewing += 1
	check(crewing == 0, "with every weapon crewed the recruit holds none")
	check(Events.schema_errors(game.events).is_empty(), "the events match the schema")
	check(game.apply({"op": "start_wave"}) == "", "the next wave starts with an idle recruit")


## A roster of hundreds keeps unique sequential ids, saves and loads unchanged, and does not blow
## up the list of commands.
static func roster_of_hundreds() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	var base_actions := game.actions().size()
	for _recruit in range(300):
		Economy.recruit_specialist(game.s, "heavyweight")
	game.s.pending.clear()
	var ids: Dictionary = {}
	for index in range(game.s.kittens.size()):
		var kitten: KittenState = game.s.kittens[index]
		check(kitten.id == index, "kitten ids stay sequential: %d at %d" % [kitten.id, index])
		ids[kitten.id] = true
	check(ids.size() == game.s.kittens.size() and game.s.kittens.size() >= 300, "no id is reused")
	game = Scenario.reseat(game)
	var actions := game.actions().size()
	check(
		actions < base_actions * 4,
		"the action list stays bounded: %d, was %d" % [actions, base_actions]
	)
	var hash_before := game.state_hash()
	var reload := Records.reconstruct(game.record())
	check(
		reload != null and reload.state_hash() == hash_before,
		"a roster of hundreds saves and loads"
	)
