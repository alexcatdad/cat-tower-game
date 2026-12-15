extends RefCounted
## Round 10 clarity: every state-changing command returns its facts, crew changes are events,
## help comes in sections, place lists every placeable kind, boss alerts name the consumables
## that act on the boss and the notes the shop, storage and combat blocks carry.

const Run = preload("res://sim/run.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Session = preload("res://game/session.gd")
const Guide = preload("res://game/guide.gd")
const Event = preload("res://sim/event.gd")
const Presentation = preload("res://tools/presentation.gd")
const Results = preload("res://tools/results.gd")
const Scenario = preload("res://tests/scenario.gd")
const Board = preload("res://sim/board.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const WaveRecord = preload("res://sim/state/wave_record.gd")
const LANGUAGES := ["en", "ro"]
## Commands that only read, or that end the process.
const READ_ONLY := ["help", "inspect", "actions", "quit"]
## Commands that need a boss or an ended campaign; their results are covered with those scenarios.
const NEEDS_BOSS := ["challenge", "challenge_dustball", "unplug", "human_prestige"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round10: " + message)


static func run() -> Array:
	failures = []
	every_command_returns_facts()
	crew_events()
	help_sections()
	place_lists_every_kind()
	boss_alert_consumables()
	notes_and_labels()
	between_waves()
	return failures


## Submits a command that must be accepted and must say what it did.
static func _accept(session: Session, command: Dictionary, seen: Dictionary) -> Dictionary:
	var outcome := session.submit(command)
	check(outcome.error == "", "%s is accepted: %s" % [command, outcome])
	check(outcome.result is Dictionary, "%s returns its facts: %s" % [command, outcome.result])
	seen[command.op] = true
	var result: Variant = outcome.result
	return result if result is Dictionary else {}


## A Conclave with stock, fish, scrap and a relocation, so each Conclave command can run.
static func _stocked() -> Run:
	var game := Scenario.at_wave(3, Run.V1_RULES, 1357133559)
	game.s.fish = 300
	game.s.stock.scrap = 20
	game.s.inventory = {"cannon": 2, "wrapper": 1}
	game.s.consumables.relocate = 1
	game.s.consumables.comfort = 1
	game.s.comfort = 40
	return Scenario.reseat(game)


static func every_command_returns_facts() -> void:
	var path := OS.get_temp_dir().path_join("cat-tower-r10-%d.json" % OS.get_process_id())
	var session := Session.new(_stocked(), path)
	OS.set_environment("CAT_TOWER_REPLAYS", OS.get_temp_dir())
	var seen := {}
	var offers: Array = session.inspect().shop_offers
	var open_slot := -1
	for offer: Dictionary in offers:
		if offer.status == "for_sale":
			open_slot = offer.index
	check(open_slot >= 0, "the shop has an offer")
	var rerolled := _accept(session, {"op": "reroll"}, seen)
	var new_offers: Array = rerolled.get("offers", [])
	check(
		rerolled.get("fish") == session.run.s.fish and not new_offers.is_empty(),
		"reroll names the fish left and the new offers: %s" % [rerolled]
	)
	_accept(session, {"op": "reserve", "index": 0}, seen)
	_accept(session, {"op": "claim", "index": 0}, seen)
	_accept(session, {"op": "buy", "index": 1}, seen)
	var top: FloorState = session.run.s.floors.back()
	var cells: Array = top.pads
	var placed := _accept(session, {"op": "place", "kind": "cannon", "cell": cells[0]}, seen)
	var id: int = placed.id
	var upgraded := _accept(session, {"op": "upgrade", "id": id}, seen)
	check(upgraded.get("fish_spent", -1) >= 0, "upgrade names what it cost: %s" % [upgraded])
	var assigned := _accept(session, {"op": "assign", "id": id, "kitten": 2}, seen)
	check(
		assigned.get("kitten") == 2 and assigned.has("previous_kitten"),
		"assign names the kitten and the one before: %s" % [assigned]
	)
	var moved := _accept(session, {"op": "relocate", "id": id, "cell": cells[1]}, seen)
	check(
		moved.get("from_cell") == cells[0] and moved.get("cell") == cells[1],
		"relocate names both cells: %s" % [moved]
	)
	var fish_before := session.run.s.fish
	var demolished := _accept(session, {"op": "demolish", "id": id}, seen)
	check(
		(
			demolished.get("fish") == session.run.s.fish
			and demolished.get("refund_fish") == session.run.s.fish - fish_before
		),
		"demolish names the refund and the fish now: %s" % [demolished]
	)
	var demolish_events: Array = session.take_events().filter(
		func(event: Event) -> bool: return event.code == "demolish"
	)
	var last_demolish: Event = demolish_events.back() if not demolish_events.is_empty() else null
	check(
		(
			last_demolish != null
			and last_demolish.fields.get("refund") == demolished.get("refund_fish")
		),
		"the demolish event carries the refund the reply names: %s" % [demolish_events]
	)
	var gated := Scenario.at_wave(6, Run.V1_RULES)
	var gate_floor: FloorState = gated.s.floors.back()
	var gate_id := gated.s.next_element_id
	gate_floor.elements.append(ElementState.new(gate_id, "gate", gate_floor.buildable[0], -1))
	gated.s.next_element_id += 1
	var gate_session := Session.new(Scenario.reseat(gated))
	var opened := _accept(gate_session, {"op": "toggle", "id": gate_id}, seen)
	check(
		opened.get("open") == true and opened.get("id") == gate_id,
		"toggle names the gate and that it is open: %s" % [opened]
	)
	var closed := _accept(gate_session, {"op": "toggle", "id": gate_id}, seen)
	check(closed.get("open") == false, "toggle closes an open gate: %s" % [closed])
	var rugged := Scenario.at_wave(6, Run.V1_RULES)
	rugged.s.inventory["rug"] = 2
	rugged.s.inventory["cannon"] = 1
	var rug_floor: FloorState = rugged.s.floors.back()
	var lanes := rug_floor.trap_cells()
	var rug_cell: int = lanes[lanes.size() >> 1]
	var pad_cell: int = rug_floor.pads[0]
	var rug_session := Session.new(Scenario.reseat(rugged))
	var rug_bad := rug_session.submit(
		{"op": "place", "kind": "rug", "cell": rug_cell, "facing": "sideways"}
	)
	check(
		rug_bad.error == "invalid_facing",
		"a rug refuses a facing that is no direction: %s" % [rug_bad]
	)
	var cannon_facing := rug_session.submit(
		{"op": "place", "kind": "cannon", "cell": pad_cell, "facing": "up"}
	)
	check(
		cannon_facing.error == "invalid_facing", "only a rug takes a facing: %s" % [cannon_facing]
	)
	var placed_rug := _accept(
		rug_session, {"op": "place", "kind": "rug", "cell": rug_cell, "facing": "left"}, seen
	)
	check(placed_rug.get("facing") == "left", "place names the rug's facing: %s" % [placed_rug])
	var default_rug := _accept(
		rug_session, {"op": "place", "kind": "rug", "cell": rug_cell + 1}, seen
	)
	check(default_rug.get("facing") == "right", "a rug faces right by default: %s" % [default_rug])
	var rug_back := Session.new(Scenario.reseat(rug_session.run))
	var saved_facing := ""
	var back_floor: FloorState = rug_back.view().floors.back()
	for element: ElementState in back_floor.elements:
		if element.kind == "rug" and element.cell == rug_cell:
			saved_facing = element.facing
	check(saved_facing == "left", "a saved rug keeps its facing: %s" % saved_facing)
	var dormant := Scenario.at_wave(6, Run.V1_RULES)
	dormant.s.stock.scrap = 5
	var dormant_id := dormant.s.next_element_id
	dormant.s.floors[0].elements.append(
		ElementState.new(dormant_id, "cannon", dormant.s.floors[0].buildable[0], -1)
	)
	dormant.s.next_element_id += 1
	var packed := _accept(
		Session.new(Scenario.reseat(dormant)), {"op": "pack_up", "floor": 0, "id": dormant_id}, seen
	)
	check(
		packed.get("scrap_spent") == 1 and packed.get("scrap_left") == 4,
		"pack_up names the scrap spent and left: %s" % [packed]
	)
	_accept(session, {"op": "expand_storage"}, seen)
	_accept(session, {"op": "use", "kind": "comfort"}, seen)
	_accept(session, {"op": "set_speed", "speed": 2}, seen)
	_accept(session, {"op": "save"}, seen)
	_accept(session, {"op": "export_replay", "path": path.get_file() + ".replay"}, seen)
	_accept(session, {"op": "load"}, seen)
	_accept(session, {"op": "start_wave"}, seen)
	var stepped := _accept(session, {"op": "step_ticks", "count": 3}, seen)
	check(
		stepped.get("ticks_run") == 3 and stepped.get("tick") == session.run.s.tick,
		"step_ticks names the ticks run: %s" % [stepped]
	)
	_accept(session, {"op": "play_ticks", "count": 1}, seen)
	_accept(session, {"op": "pause"}, seen)
	_accept(session, {"op": "resume"}, seen)
	_accept(session, {"op": "new_run", "seed": 5}, seen)
	var floor_choice := Scenario.at_wave(6, Run.V1_RULES)
	floor_choice.s.phase = "FLOOR_CHOICE"
	floor_choice.s.choices.append(Board.generate(7, 2))
	floor_choice.s.choices.append(Board.generate(8, 2))
	_accept(Session.new(Scenario.reseat(floor_choice)), {"op": "choose_floor", "index": 0}, seen)
	for spec: Dictionary in Guide.COMMANDS:
		var op: String = spec.op
		check(
			seen.has(op) or READ_ONLY.has(op) or NEEDS_BOSS.has(op),
			"%s is neither tested for a result nor listed as exempt" % op
		)
	OS.set_environment("CAT_TOWER_REPLAYS", "")
	for file: String in [path, path + ".replay"]:
		DirAccess.remove_absolute(file)


## A kitten taken from one weapon leaves it empty (crew_removed); automatic crewing reports
## each post it fills (crew_assigned), with the kitten the post had before.
static func crew_events() -> void:
	var session := Session.new(_stocked())
	var top: FloorState = session.run.s.floors.back()
	var cells: Array = top.pads
	var first := session.submit({"op": "place", "kind": "cannon", "cell": cells[0]})
	var second := session.submit({"op": "place", "kind": "cannon", "cell": cells[1]})
	var first_result: Dictionary = first.result
	var second_result: Dictionary = second.result
	var codes: Array = []
	for event in session.take_events():
		codes.append(event.code)
	check(codes.count("crew_assigned") == 2, "each placed weapon reports its kitten: %s" % [codes])
	var kitten: int = first_result.kitten
	check(kitten != second_result.kitten, "two weapons, two kittens")
	var taken := session.submit({"op": "assign", "id": second_result.id, "kitten": kitten})
	var taken_result: Dictionary = taken.result
	var taken_from: Dictionary = taken_result.taken_from
	check(taken_from.get("id") == first_result.id, "assign names the post it took: %s" % [taken])
	var removed: Array = []
	for event in session.take_events():
		if event.code == "crew_removed":
			removed.append(event.fields.id)
	check(removed == [first_result.id], "the emptied post is reported: %s" % [removed])
	for language: String in LANGUAGES:
		var event := Event.new(
			"crew_assigned",
			{"kind": "cannon", "floor_number": 1, "id": 2, "floor": 0, "kitten": 3, "previous": 1}
		)
		var message := Presentation.event_message(event, language)
		check(
			message.contains("3") and message.contains("1") and not message.contains("{"),
			"%s crew_assigned reads as a sentence: %s" % [language, message]
		)


## help is short by default, returns one section for a topic and everything for full.
static func help_sections() -> void:
	for language: String in LANGUAGES:
		var data := Session.new(_stocked()).help()
		var short: Dictionary = Presentation.help_reply(data, language, "", false).result
		check(
			JSON.stringify(short).length() < 9000,
			"%s the short help stays small: %d" % [language, JSON.stringify(short).length()]
		)
		var topics: Array = short.topics
		var names: Array = topics.map(func(row: Dictionary) -> String: return row.topic)
		for section: String in Presentation.HELP_SECTIONS:
			check(names.has(section), "%s the short help names %s" % [language, section])
		check(names.has("boss") and short.has("commands"), "%s concepts are topics" % language)
		var full: Dictionary = Presentation.help_reply(data, language, "", true).result
		var full_concepts: Dictionary = full.concepts
		check(full_concepts.has("glossary") and full.has("phases"), "%s full help" % language)
		for section: String in Presentation.HELP_SECTIONS:
			var reply := Presentation.help_reply(data, language, section, false)
			var section_result: Dictionary = reply.result
			check(
				(
					section_result.topic == section
					and JSON.stringify(section_result).length() < 20_000
				),
				"%s section %s stays under 20 KB" % [language, section]
			)
		var concept := Presentation.help_reply(data, language, "boss", false)
		var concept_result: Dictionary = concept.result
		check(str(concept_result.text).contains("hp"), "%s a concept topic has its note" % language)
		var unknown := Presentation.help_reply(data, language, "nope", false)
		check(unknown.get("error") == "unknown_topic", "an unknown topic is refused")
		var unknown_details: Dictionary = unknown.details
		var topic_names: Array = unknown_details.topics
		check(topic_names.has("commands"), "the refusal lists the topics")
		check(
			not Presentation.error("unknown_topic", language, unknown_details).contains("Unknown"),
			"%s the refusal has copy" % language
		)


## Every kind the ruleset sells is a value of place's kind; the ones in storage are values_now.
static func place_lists_every_kind() -> void:
	var game := _stocked()
	var help := Session.new(game).help()
	var commands: Array = help.commands
	for command: Dictionary in commands:
		if command.op != "place":
			continue
		var args: Array = command.args
		var kind_arg: Dictionary = args[0]
		var values: Array = kind_arg.values
		var now: Array = kind_arg.values_now
		check(values.has("wrapper") and values.has("mine"), "place lists wrapper: %s" % [values])
		check(now.has("cannon") and now.has("wrapper"), "values_now lists storage: %s" % [now])
		for kind: String in game.ruleset.price_catalog():
			check(values.has(kind), "place lists %s" % kind)


## A boss alert names the consumables in stock that act on the boss and those it ignores.
static func boss_alert_consumables() -> void:
	var game := Scenario.at_wave(9, Run.V1_RULES, 618915089)
	game.s.consumables.laser_pointer = 2
	game.s.consumables.slow = 1
	game = Scenario.reseat(game)
	var view := Session.new(game).inspect()
	var found := false
	for alert: Dictionary in view.alerts:
		if alert.code == "boss_next_wave":
			found = true
			var acts: Dictionary = alert.get("acts_on", {})
			var ignored: Dictionary = alert.get("ignored_by", {})
			check(acts.get("laser_pointer") == 2, "the laser pointer acts on him: %s" % [alert])
			check(ignored.get("slow") == 1, "slow is ignored by him: %s" % [alert])
	check(found, "wave 10's boss is announced during wave 9")
	for language: String in LANGUAGES:
		for alert: Dictionary in Presentation.inspection(view.duplicate(true), language).alerts:
			if alert.code == "boss_next_wave":
				var message: String = alert.message
				check(
					message.contains("laser") or message.contains("Laser"),
					"%s the alert names the pointer: %s" % [language, message]
				)
				check(
					not message.contains("{"), "%s the alert is filled in: %s" % [language, message]
				)


## shop_stocked pairs names with ids, the inspect notes explain slots_free and storage, a new
## run lists its starting stations and the floors of a delivery read as floor N (index I).
static func notes_and_labels() -> void:
	var stocked := Event.new("shop_stocked", {"wave": 3, "offers": ["ballista", "cannon"]})
	for language: String in LANGUAGES:
		var message := Presentation.event_message(stocked, language)
		check(
			(
				message.contains("(ballista)")
				and (language == "ro" or not message.contains("(cannon)"))
			),
			"%s shop_stocked pairs a different name with its id: %s" % [language, message]
		)
		var delivered := Event.new(
			"delivered",
			{"count": 1, "kind": "recruit", "station": "academy", "floors": [1], "kittens": []}
		)
		var delivery := Presentation.event_message(delivered, language)
		check(
			(
				delivery.contains("2")
				and (delivery.contains("index 1") or delivery.contains("indicele 1"))
			),
			"%s the delivery spells out floor and index: %s" % [language, delivery]
		)
		var milestone := Presentation.event_message(Event.new("chonkinator_milestone"), language)
		check(
			not milestone.contains("opens") and not milestone.contains("deschide"),
			"%s the milestone is a plain fact: %s" % [language, milestone]
		)
		var fresh := Session.new(Run.new(1357133559, Run.V1_RULES))
		var described := Presentation.inspection(fresh.inspect(), language)
		check(described.has("shop_offers_note"), "%s the shop offers have a note" % language)
		var storage: Dictionary = described.storage
		check(storage.has("note"), "%s the storage has a note" % language)
		var start_note: String = described.get("starting_stations_note", "")
		check(
			start_note.contains("kitchen") or start_note.contains("bucătărie"),
			"%s the starting stations are named: %s" % [language, start_note]
		)
		var fields := {
			"kind": "power", "left": 0, "comfort": 40, "until": 1000, "duration_ticks": 600
		}
		var used: Dictionary = Results.command_result("use", fields, language)
		check(
			used.get("duration_seconds") == 30.0,
			"%s use names its duration in seconds: %s" % [language, used]
		)


## Between waves the combat block holds the wave that last ended instead of nothing.
static func between_waves() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	game.s.history.append(_record(2, 9, 1))
	game = Scenario.reseat(game)
	var view := Session.new(game).inspect()
	var combat: Dictionary = view.combat
	check(
		combat.get("kills") == 9 and combat.get("leaks") == 1 and combat.get("wave") == 2,
		"the combat block holds the last wave: %s" % [combat]
	)
	check(combat.get("in_progress") == false, "it says no wave is in progress")


static func _record(wave: int, kills: int, leaks: int) -> WaveRecord:
	var record := WaveRecord.new()
	record.wave = wave
	record.kills = kills
	record.leaks = leaks
	record.comfort = 100
	record.duration = 100
	return record
