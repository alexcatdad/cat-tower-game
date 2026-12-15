extends RefCounted
## Round 9 clarity: the boss climb's unmanned weapons, a boss wave's start_wave note, results of
## expand_storage and use, shop offers that name the free station slots, floor choice labels with
## the numbers behind them, and the help and enemy rows the Romanian and English players asked
## for.

const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const Presentation = preload("res://tools/presentation.gd")
const Results = preload("res://tools/results.gd")
const Scenario = preload("res://tests/scenario.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const Board = preload("res://sim/board.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round9: " + message)


static func run() -> Array:
	failures = []
	boss_route_alert()
	start_wave_note()
	expand_storage_result()
	use_result_without_until()
	shop_slot_facts()
	choice_labels()
	help_and_rows()
	return failures


static func _bare_cannon(game: Run) -> void:
	var floor_state: FloorState = game.s.floors[0]
	var bare := ElementState.new(900, "cannon", floor_state.buildable[0], -1)
	bare.manual = true
	floor_state.elements.append(bare)


## While a boss is coming, the weapons without a kitten on the older floors it crosses are an
## alert; a weapon with a kitten is not.
static func boss_route_alert() -> void:
	# The standard campaign still climbs every floor from the first; V1 (top-down) crosses none.
	var game := Scenario.at_wave(15, Run.RULES, 618915089)
	var floor := game.s.floors[0]
	var bare := ElementState.new(900, "cannon", floor.buildable[0], -1)
	bare.manual = true
	var crewed := ElementState.new(901, "cannon", floor.buildable[1], 0)
	crewed.manual = true
	floor.elements.append(bare)
	floor.elements.append(crewed)
	game = Scenario.reseat(game)
	var view := Session.new(game).inspect()
	var found: Array = []
	for alert: Dictionary in view.alerts:
		if alert.code == "boss_route_unmanned":
			found.append(alert)
	check(found.size() == 1, "one older floor has unmanned weapons: %s" % [view.alerts])
	if found.is_empty():
		return
	var alert: Dictionary = found[0]
	var alert_ids: Array = alert.ids
	check(
		alert.floor == 0 and alert_ids.has(900),
		"the alert names the floor and weapon: %s" % [alert]
	)
	for language: String in LANGUAGES:
		var described := Presentation.inspection(Session.new(game).inspect(), language)
		for row: Dictionary in described.alerts:
			if row.code == "boss_route_unmanned":
				var message: String = row.message
				check(
					message.contains("900") and not message.contains("{"),
					"%s the alert reads as a sentence: %s" % [language, message]
				)
	var top_down := Scenario.at_wave(10, Run.V1_RULES, 618915089)
	_bare_cannon(top_down)
	for alert_row: Dictionary in Session.new(Scenario.reseat(top_down)).inspect().alerts:
		check(alert_row.code != "boss_route_unmanned", "a top-down boss crosses no older floor")
	var regular := Scenario.at_wave(3, Run.V1_RULES, 618915089)
	for alert_row: Dictionary in Session.new(regular).inspect().alerts:
		check(alert_row.code != "boss_route_unmanned", "no boss, no route alert")


## A boss wave's start_wave result says what its zeros mean.
static func start_wave_note() -> void:
	var game := Scenario.at_wave(10, Run.V1_RULES, 618915089)
	var session := Session.new(game)
	var outcome := session.submit({"op": "start_wave"})
	for language: String in LANGUAGES:
		var noted: Dictionary = Results.command_result("start_wave", outcome.result, language)
		var note: String = noted.get("note", "")
		check(note.contains("boss") and not note.contains("{"), "%s note: %s" % [language, note])
	var regular := Session.new(Scenario.at_wave(3, Run.V1_RULES)).submit({"op": "start_wave"})
	var plain: Dictionary = Results.command_result("start_wave", regular.result, "en")
	check(not plain.has("note"), "a regular wave needs no note")


## expand_storage reports the slots added, the capacity and the scrap left.
static func expand_storage_result() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	game.s.stock.scrap = 10
	var session := Session.new(Scenario.reseat(game))
	var before := session.run.s.capacity
	var outcome := session.submit({"op": "expand_storage"})
	check(outcome.error == "", "storage expands")
	var result: Dictionary = outcome.result if outcome.result != null else {}
	check(
		result.get("capacity") == session.run.s.capacity and result.get("slots_added", 0) > 0,
		"expand_storage has a result: %s" % [result]
	)
	check(
		result.get("capacity", 0) == before + result.get("slots_added", 0),
		"the capacity grew by the slots added"
	)
	check(result.get("scrap_left") == session.run.s.stock.scrap, "the scrap left is named")


## An instant item has no end tick; a timed one does.
static func use_result_without_until() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	game.s.comfort = 40
	game.s.consumables.comfort = 1
	game.s.consumables.power = 1
	var session := Session.new(Scenario.reseat(game))
	var instant := session.submit({"op": "use", "kind": "comfort"})
	var instant_result: Dictionary = instant.result
	check(
		not instant_result.has("until") and instant_result.left == 0,
		"comfort has no until: %s" % [instant_result]
	)
	check(session.submit({"op": "start_wave"}).error == "", "the wave starts")
	var timed := session.submit({"op": "use", "kind": "power"})
	var timed_result: Dictionary = timed.result
	check(timed_result.get("until", 0) > 0, "power has an until: %s" % [timed_result])


## A station offer names the free station slots of the newest floor.
static func shop_slot_facts() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	game.s.shop[1] = "ranger"
	var floor: FloorState = game.s.floors.back()
	for slot in range(floor.slots):
		floor.elements.append(ElementState.new(800 + slot, "kitchen", -1 - slot, -1))
	game = Scenario.reseat(game)
	for language: String in LANGUAGES:
		var described := Presentation.inspection(Session.new(game).inspect(), language)
		var offers: Array = described.shop_offers
		var ranger: Dictionary = offers[1]
		check(
			ranger.get("slots_free") == 0 and str(ranger.get("slots_note", "")).length() > 10,
			"%s a station offer names the free slots: %s" % [language, ranger]
		)
		var weapon: Dictionary = offers[0]
		check(not weapon.has("slots_free"), "a weapon offer has no slot count")


## The choice labels give the numbers and say the comparison is by shortest path only.
static func choice_labels() -> void:
	var game := Scenario.at_wave(6, Run.V1_RULES)
	game.s.phase = "FLOOR_CHOICE"
	game.s.wave = 6
	game.s.choices.append(Board.generate(7, 2))
	game.s.choices.append(Board.generate(8, 2))
	var session := Session.new(Scenario.reseat(game))
	for language: String in LANGUAGES:
		var described := Presentation.inspection(session.inspect(), language)
		var options: Array = described.floor_choice_guide.options
		for option: Dictionary in options:
			var label: String = option.difficulty_label
			check(
				label.contains(str(option.shortest_path)) and not label.contains("{"),
				"%s the label names the path length: %s" % [language, label]
			)


## Boss rows and schedule rows carry kind_label; the glossary defines the capability terms; the
## boss mechanics link their numbers.
static func help_and_rows() -> void:
	for language: String in LANGUAGES:
		var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
		var concepts: Dictionary = Presentation.help(session.help(), language).concepts
		for concept: String in ["glossary", "boss", "crew", "cells"]:
			check(not str(concepts[concept]).contains("{"), "%s concept %s" % [language, concept])
		check(
			str(concepts.glossary).contains("armor") and str(concepts.glossary).contains("disarm"),
			"%s the glossary names the capability terms" % language
		)
		check(str(concepts.boss).contains("assign"), "%s the boss note names assign" % language)
		var boss_game := Scenario.at_wave(10, Run.V1_RULES, 618915089)
		var described := Presentation.inspection(Session.new(boss_game).inspect(), language)
		var mechanics: Dictionary = described.preview.boss_mechanics
		check(mechanics.has("fields_note"), "%s the boss mechanics link their fields" % language)
		var lookout_game := Scenario.at_wave(4, Run.V1_RULES, 618915089)
		lookout_game.s.lookout = 2
		lookout_game = Scenario.reseat(lookout_game)
		var scheduled := Presentation.inspection(Session.new(lookout_game).inspect(), language)
		var preview: Dictionary = scheduled.preview
		var schedule: Array = preview.get("schedule", [])
		check(not schedule.is_empty(), "%s a lookout 2 preview has a schedule" % language)
		for spawn: Dictionary in schedule:
			check(
				spawn.has("kind_label"), "%s a schedule row names its kind: %s" % [language, spawn]
			)
			break
