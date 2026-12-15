extends RefCounted
## Round 17 clarity: a mine's blast is a visible event, repeated power uses are described, unplug
## with no cord to pull says so, and several small messages name what was wrong.

const Run = preload("res://sim/run.gd")
const Board = preload("res://sim/board.gd")
const Event = preload("res://sim/event.gd")
const Session = preload("res://game/session.gd")
const Presentation = preload("res://tools/presentation.gd")
const Results = preload("res://tools/results.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Scenario = preload("res://tests/scenario.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round17: " + message)


static func run() -> Array:
	failures = []
	mine_blast_is_reported()
	repeated_power_is_described()
	unplug_without_a_cord()
	small_messages()
	traps_show_no_production()
	demolish_frees_a_kitten_for_an_unmanned_weapon()
	return failures


static func _session(wave: int = 3) -> Session:
	return Session.new(Scenario.reseat(Scenario.at_wave(wave, Run.V1_RULES, 7)))


static func _message(outcome: Dictionary, language: String) -> String:
	var error: String = outcome.error
	var details: Dictionary = outcome.details
	return Presentation.error(error, language, details)


static func mine_blast_is_reported() -> void:
	check(not Event.new("area_damage").is_detail(), "a mine blast is not a render-only event")
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	var entrance: int = game.s.floors[0].entries[0]
	var route: Array = Board.routes(game.s.floors[0])["basic:%d" % entrance]
	var cell: int = route[route.size() / 2]
	game.s.floors[0].elements.append(ElementState.new(900, "mine", cell, -1))
	game = Scenario.reseat(game)
	check(game.apply({"op": "start_wave"}) == "", "the wave starts")
	var blasts := 0
	var killed := 0
	for _tick in range(200):
		game.apply({"op": "step_ticks", "count": 1})
		for event in game.events:
			if event.code == "area_damage" and event.fields.cell == cell:
				blasts += 1
				var targets: Array = event.fields.target_ids
				check(not targets.is_empty(), "the first blast hit the mouse on the mine")
			if event.code == "enemy_removed" and event.fields.reason == "killed":
				killed += 1
		game.events.clear()
	check(
		blasts >= 1 and killed >= 1,
		"a mine blast and its kill are reported: %d, %d" % [blasts, killed]
	)


static func repeated_power_is_described() -> void:
	for language: String in LANGUAGES:
		var game := Scenario.at_wave(3, Run.V1_RULES, 7)
		game.s.consumables.power = 4
		game.s.consumables.slow = 2
		game = Scenario.reseat(game)
		game.apply({"op": "start_wave"})
		var first := {}
		var second := {}
		game.apply({"op": "use", "kind": "power"}, false, first)
		game.apply({"op": "use", "kind": "power"}, false, second)
		var one: Dictionary = first.result
		var two: Dictionary = second.result
		check(
			two.stacks == 2 and two.until == one.until, "stacking restarts, not extends: %s" % [two]
		)
		var shown: Dictionary = Results.command_result("use", two, language)
		check(shown.has("repeat_note"), "%s a power use describes repeats" % language)
		var slow_one := {}
		var slow_two := {}
		game.apply({"op": "use", "kind": "slow"}, false, slow_one)
		game.apply({"op": "use", "kind": "slow"}, false, slow_two)
		var slow_a: Dictionary = slow_one.result
		var slow_b: Dictionary = slow_two.result
		check(slow_b.until == slow_a.until + 320, "slow extends by a full duration: %s" % [slow_b])
		var slow_shown: Dictionary = Results.command_result("use", slow_b, language)
		check(slow_shown.repeat_note != shown.repeat_note, "slow describes extending")


static func unplug_without_a_cord() -> void:
	for language: String in LANGUAGES:
		var session := _session()
		session.submit({"op": "start_wave"})
		var outcome := session.submit({"op": "unplug"})
		check(outcome.error == "nothing_to_unplug", "unplug with no boss: %s" % [outcome])
		check(not _message(outcome, language).contains("current phase"), "no phase message")
	var lobby := _session().submit({"op": "unplug"})
	check(lobby.error == "wrong_phase", "unplug outside combat stays wrong_phase: %s" % [lobby])


static func small_messages() -> void:
	var session := _session()
	var weapon := ElementState.new(5, "cannon", 14, -1)
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	game.s.floors[0].elements.append(weapon)
	game = Scenario.reseat(game)
	session = Session.new(game)
	var first := session.submit({"op": "assign", "id": 5, "kitten": -1})
	if first.error == "":
		first = session.submit({"op": "assign", "id": 5, "kitten": -1})
	check(first.error == "already_assigned", "an unmanned weapon: %s" % [first])
	for language: String in LANGUAGES:
		var text := _message(first, language)
		check(not text.contains("kitten already has"), "no kitten is involved: %s" % text)
		check(text != _message({"error": "already_assigned", "details": {}}, language), "own text")
	var cases: Array[Dictionary] = [
		{"op": "place", "kind": "", "cell": 3},
		{"op": "place", "cell": 3},
	]
	for sent: Dictionary in cases:
		var text := _message(_session().submit(sent), "en")
		check(
			text.contains("kind argument is missing") and not text.begins_with(" "),
			"kind: %s" % text
		)
		check(_message(_session().submit(sent), "ro") != text, "Romanian differs")
	var choice := Scenario.at_wave(5, Run.V1_RULES, 7)
	choice.s.phase = "FLOOR_CHOICE"
	choice.s.choices.assign([Board.generate(7, 2), Board.generate(8, 2)])
	var choosing := Session.new(Scenario.reseat(choice))
	var bad := choosing.submit({"op": "choose_floor", "index": "1"})
	check(bad.error == "invalid_choice", "a string index: %s" % [bad])
	check(
		_message(bad, "en").contains("not a whole number"),
		"says not whole: %s" % _message(bad, "en")
	)
	var far := choosing.submit({"op": "choose_floor", "index": 9})
	check(_message(far, "en").contains("no floor choice"), "out of range keeps its text")
	var position := {"tick": 0, "phase": "FAILURE", "wave": 3, "seed": 42}
	for language: String in LANGUAGES:
		var note: String = Results.command_result("load", position, language).checkpoint_note
		check(note.contains("finished") or note.contains("încheiat"), "finished runs: %s" % note)


static func traps_show_no_production() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	game.s.floors[0].elements.append(ElementState.new(900, "mine", 40, -1))
	game = Scenario.reseat(game)
	var view: Dictionary = Session.new(game).inspect()
	var floors: Array = view.floors
	var elements: Array = floors[0].elements
	var seen := {}
	for element: Dictionary in elements:
		seen[element.kind] = element
	var mine: Dictionary = seen.mine
	check(not mine.has("due") and not mine.has("produced"), "a mine has no production: %s" % [mine])
	var kitchen: Dictionary = seen.kitchen
	check(kitchen.has("due") and kitchen.has("produced"), "a station keeps its due tick")


static func demolish_frees_a_kitten_for_an_unmanned_weapon() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	var s := game.s
	var kittens := s.kittens.size()
	var elements: Array[ElementState] = []
	for index in range(kittens):
		elements.append(ElementState.new(10 + index, "cannon", 13 + index))
	var floor_elements: Array = s.floors[0].elements
	floor_elements.append_array(elements)
	floor_elements.append(ElementState.new(50, "sling", 30))
	var manual := ElementState.new(51, "sling", 31)
	manual.manual = true
	floor_elements.append(manual)
	game = Scenario.reseat(game)
	var placed: Array = game.s.floors[0].elements
	var sling: ElementState = placed[-2]
	var empty: ElementState = placed[-1]
	check(sling.kitten == -1 and empty.kitten == -1, "no kitten is left for the slings")
	check(game.apply({"op": "demolish", "id": 10}) == "", "the cannon is demolished")
	check(sling.kitten >= 0, "the freed kitten crews the sling at once: %d" % sling.kitten)
	check(empty.kitten == -1, "a deliberately empty weapon stays empty")
