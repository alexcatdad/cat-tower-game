extends RefCounted
## The floor handoff and in-wave warnings: battle_moved after a new floor is chosen, the
## active floor in inspect, start_wave crew warnings, an injury that leaves a weapon idle,
## the low-comfort warning, and the lighter first wave of a fresh V1 floor.

const Run = preload("res://sim/run.gd")
const Board = preload("res://sim/board.gd")
const Combat = preload("res://sim/combat.gd")
const Economy = preload("res://sim/economy.gd")
const CombatData = preload("res://definitions/combat.gd")
const TowerData = preload("res://definitions/tower.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Event = preload("res://sim/event.gd")
const Events = preload("res://tests/events.gd")
const Presentation = preload("res://tools/presentation.gd")
const Scenario = preload("res://tests/scenario.gd")
const Session = preload("res://game/session.gd")

static var failures: Array = []


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("Handoff: " + message)


static func run() -> Array:
	failures = []
	battle_moved()
	crew_warnings()
	injury_leaves_weapon_idle()
	low_comfort()
	fresh_floor_budget()
	return failures


static func battle_moved() -> void:
	var game := Run.new(42, Run.V1_RULES)
	game.s.wave = TowerData.WAVES_PER_FLOOR + 1
	game.s.phase = "FLOOR_CHOICE"
	game.s.comfort = TowerData.MAX_COMFORT
	game.s.choices.append(Board.generate(7, 2))
	game = Scenario.reseat(game)
	var choice := Presentation.inspection(game.inspect(), "en")
	var choice_note: String = str(choice.active_floor_note)
	var choice_floor_is_first: bool = choice.active_floor == 0
	check(
		choice_floor_is_first and choice_note.contains("floor 2"),
		"floor choice must say the next wave moves to floor 2: %s" % choice.get("active_floor_note")
	)
	game.events.clear()
	check(game.apply({"op": "choose_floor", "index": 0}) == "", "choosing a floor must be accepted")
	var moved := Events.of(game.events, "battle_moved")
	var moved_event: Event = moved[0] if not moved.is_empty() else null
	var moved_routes: Variant = moved_event.fields.get("routes") if moved_event != null else null
	check(
		(
			moved.size() == 1
			and (
				moved_event.fields
				== {
					"floor": 1,
					"floor_number": 2,
					"dormant_floors": 1,
					"comfort": TowerData.MAX_COMFORT,
					"dormant_crew": 0,
					"released": 0,
					"routes": moved_routes,
					"pack_up": moved_event.fields.get("pack_up")
				}
			)
		),
		"choose_floor must announce the battle moving to floor index 1"
	)
	check(Events.schema_errors(game.events).is_empty(), "battle_moved must match its schema")
	for language: String in ["en", "ro"]:
		var message := (
			Presentation.event_message(moved_event, language) if not moved.is_empty() else ""
		)
		check(
			message.contains("2") and not message.contains("{"),
			"battle_moved needs %s copy: %s" % [language, message]
		)
	var view := Presentation.inspection(game.inspect(), "en")
	var view_note: String = str(view.active_floor_note)
	var view_floor_is_second: bool = view.active_floor == 1
	check(
		view_floor_is_second and view_note.contains("floor index 1"),
		"inspect must name the active floor: %s" % view.get("active_floor_note")
	)


static func crew_warnings() -> void:
	# Floor 2 is fresh: every kitten crews floor 1 or is idle, and nothing is built up here.
	var game := Scenario.at_wave(TowerData.WAVES_PER_FLOOR + 2, Run.V1_RULES)
	game.events.clear()
	check(game.apply({"op": "start_wave"}) == "", "start_wave must be accepted on an empty floor")
	var undefended := Events.of(game.events, "floor_undefended")
	var undefended_event: Event = undefended[0] if not undefended.is_empty() else null
	var warned_floor: bool = (
		undefended.size() == 1
		and undefended_event.fields.floor == 1
		and undefended_event.phase == "PREPARATION"
	)
	check(warned_floor, "start_wave must warn that floor index 1 has no crewed weapon")
	check(
		Events.of(game.events, "weapons_unmanned").is_empty(), "no weapon there means none unmanned"
	)
	# A weapon the player left without crew, with an idle kitten to spare.
	game = Scenario.at_wave(TowerData.WAVES_PER_FLOOR + 2, Run.V1_RULES)
	var floor := game.s.floors[1]
	var cannon := ElementState.new(900, "cannon", floor.buildable[0], -1)
	cannon.manual = true
	floor.elements.append(cannon)
	game = Scenario.reseat(game)
	game.events.clear()
	game.apply({"op": "start_wave"})
	var unmanned := Events.of(game.events, "weapons_unmanned")
	var unmanned_event: Event = unmanned[0] if not unmanned.is_empty() else null
	var listed_weapon: bool = (
		unmanned.size() == 1
		and unmanned_event.fields.ids == [900]
		and unmanned_event.fields.floor == 1
	)
	check(listed_weapon, "start_wave must list the uncrewed weapon on the active floor")
	check(
		not Events.of(game.events, "floor_undefended").is_empty(),
		"an uncrewed weapon cannot defend"
	)
	check(Events.schema_errors(game.events).is_empty(), "crew warnings must match their schema")


static func injury_leaves_weapon_idle() -> void:
	var game := Scenario.at_wave(2, Run.V1_RULES)
	var s := game.s
	var floor := s.floors[0]
	var cannon := ElementState.new(901, "cannon", floor.buildable[0], 0)
	floor.elements.append(cannon)
	for kitten in s.kittens:
		# A sleepy kitten cannot be injured, which is not what this test is about.
		kitten.breed = ""
		if kitten.id != 0:
			kitten.injured_until = s.tick + 1000
	s.events.clear()
	Economy.injure(s, 0, cannon.id)
	var idle := Events.of(s.events, "weapon_unmanned")
	var idle_event: Event = idle[0] if not idle.is_empty() else null
	var named_weapon: bool = (
		cannon.kitten == -1
		and idle.size() == 1
		and idle_event.fields.weapon_id == 901
		and idle_event.fields.kind == "cannon"
	)
	check(named_weapon, "an injury with no spare kitten must say which weapon lost its crew")
	check(
		(
			Presentation.event_message(idle_event, "en").contains("901")
			if not idle.is_empty()
			else false
		),
		"weapon_unmanned copy must name the weapon"
	)
	# A spare kitten steps in: nothing is left idle.
	s.kittens[1].injured_until = 0
	cannon.kitten = 1
	s.kittens[0].injured_until = 0
	s.events.clear()
	Economy.injure(s, 1, cannon.id)
	check(
		cannon.kitten == 0 and Events.of(s.events, "weapon_unmanned").is_empty(),
		"a weapon a spare kitten takes over is not reported idle"
	)


static func low_comfort() -> void:
	# Nobody defends wave 1: comfort falls through every warning level to zero.
	for stock: int in [0, 1]:
		var game := Run.new(42, Run.V1_RULES)
		game.s.consumables["comfort"] = stock
		game = Scenario.reseat(game)
		game.apply({"op": "start_wave"})
		var seen: Array = []
		for _step in range(200):
			if game.s.phase != "COMBAT":
				break
			game.events.clear()
			game.apply({"op": "step_ticks", "count": 50})
			seen.append_array(Events.of(game.events, "comfort_low"))
		check(not seen.is_empty(), "falling comfort must warn the player")
		var thresholds: Array = seen.map(func(event: Event) -> int: return event.fields.threshold)
		var sorted := thresholds.duplicate()
		sorted.sort()
		sorted.reverse()
		check(
			thresholds == sorted and thresholds.size() <= TowerData.COMFORT_WARNING_PERCENTS.size(),
			"each warning level is announced at most once, highest first: %s" % [thresholds]
		)
		for event: Event in seen:
			var names_stock: bool = (
				event.fields.item == "comfort"
				and event.fields.stock == stock
				and event.fields.comfort <= event.fields.threshold
			)
			check(names_stock, "comfort_low must name the comfort consumable and the stock")
			var message := Presentation.event_message(event, "en")
			check(
				message.contains('{"op":"use","kind":"comfort"}') == (stock > 0),
				"the warning shows the use command only when one is in stock: %s" % message
			)
		check(Events.schema_errors(seen).is_empty(), "comfort_low must match its schema")


static func fresh_floor_budget() -> void:
	var first := CombatData.V1_FRESH_FLOOR_BUDGET_PERCENT
	var ramp := CombatData.FRESH_FLOOR_RAMP_WAVES
	var floor_waves := TowerData.WAVES_PER_FLOOR
	var last_percent := 0
	for into_floor in range(ramp + 1):
		var wave := floor_waves + 1 + into_floor
		var preview: Dictionary = (
			Session.new(Scenario.at_wave(wave, Run.V1_RULES)).inspect().preview
		)
		@warning_ignore("integer_division")
		var full := (
			(CombatData.WAVE_BUDGET_BASE + CombatData.WAVE_BUDGET_PER_WAVE * wave)
			* CombatData.V1_BUDGET_PERCENT
			/ 100
		)
		@warning_ignore("integer_division")
		var percent := 100 if into_floor >= ramp else first + (100 - first) * into_floor / ramp
		@warning_ignore("integer_division")
		var expected := full * percent / 100
		var budget: int = preview.get("budget", -1)
		var shown_percent: int = preview.get("fresh_floor_percent", -1)
		var shown_fresh: bool = preview.get("fresh_floor", false)
		check(
			budget == expected,
			"V1 wave %d must spend %d%% = %d of %d: %s" % [wave, percent, expected, full, preview]
		)
		check(shown_percent == percent, "wave %d previews %d%%: %s" % [wave, percent, preview])
		check(shown_fresh == (percent < 100), "wave %d is fresh only while under 100%%" % wave)
		check(percent > last_percent, "the share rises every wave of the ramp")
		last_percent = percent
	check(last_percent == 100, "the ramp ends at the regular budget")
	var later: Dictionary = (
		Session.new(Scenario.at_wave(2 * floor_waves + 1, Run.V1_RULES)).inspect().preview
	)
	var later_percent: int = later.get("fresh_floor_percent", -1)
	check(later_percent == first, "every new floor starts at the first share")
