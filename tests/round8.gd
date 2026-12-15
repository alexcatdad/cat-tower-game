extends RefCounted
## Round 8 clarity: the facts a blind player filtered out of events now sit in the result of
## the command that causes them (start_wave, use, choose_floor), an inspect lists the facts that
## hold now (alerts), a preview says which wave it describes, the shop announces its new offers,
## and the notes the Romanian and English players asked for.

const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const Presentation = preload("res://tools/presentation.gd")
const Scenario = preload("res://tests/scenario.gd")
const Event = preload("res://sim/event.gd")
const Events = preload("res://tests/events.gd")
const Board = preload("res://sim/board.gd")
const Economy = preload("res://sim/economy.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round8: " + message)


static func run() -> Array:
	failures = []
	start_wave_result()
	use_result()
	floor_choice_facts()
	preview_wave_and_alerts()
	shop_announces_offers()
	similar_kinds()
	storage_cost_names()
	wave_ended_output()
	help_notes()
	return failures


## The reply to start_wave carries the wave, its bosses and the numbers, even when events are
## filtered out.
static func start_wave_result() -> void:
	for wave: int in [3, 10]:
		var session := Session.new(Scenario.at_wave(wave, Run.V1_RULES, 618915089))
		var outcome := session.submit({"op": "start_wave"})
		check(outcome.error == "", "wave %d starts" % wave)
		var result: Dictionary = outcome.result
		check(result.wave == wave, "the result names the wave: %s" % [result])
		if wave == 10:
			var boss: Dictionary = result.boss
			check(
				boss.kind == "chonkinator" and boss.stamina > 0,
				"the boss wave result names the boss and its stamina: %s" % [result]
			)
			check(result.budget == 0, "a boss-only wave has no regular budget")
		else:
			check(result.boss == null and result.budget > 0, "a regular wave: %s" % [result])
			check(result.enemy_count > 0, "the result counts the enemies: %s" % [result])
			check(result.has("debut_kinds"), "the result lists the debut kinds")


## use reports the kind, the tick it lasts until, what is left and the comfort afterwards.
static func use_result() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	game.s.consumables.power = 2
	var session := Session.new(Scenario.reseat(game))
	check(session.submit({"op": "start_wave"}).error == "", "the wave starts")
	var outcome := session.submit({"op": "use", "kind": "power"})
	check(outcome.error == "", "power is used")
	var result: Dictionary = outcome.result if outcome.result != null else {}
	check(
		result.get("kind") == "power" and result.get("until", 0) > 0 and result.get("left") == 1,
		"use has a result: %s" % [result]
	)


## A floor choice lists each entrance with its route length, and so do the event and the result
## of choosing it.
static func floor_choice_facts() -> void:
	var game := Scenario.at_wave(6, Run.V1_RULES)
	game.s.phase = "FLOOR_CHOICE"
	game.s.wave = 6
	game.s.choices.append(Board.generate(7, 2))
	game.s.choices.append(Board.generate(8, 2))
	var session := Session.new(Scenario.reseat(game))
	var view := session.inspect()
	var guide: Dictionary = view.floor_choice_guide
	var options: Array = guide.options
	var first: Dictionary = options[0]
	var routes: Array = first.entrance_routes
	check(
		not routes.is_empty() and routes[0].kind == "main" and routes[0].steps > 0,
		"a choice lists its entrance routes: %s" % [first]
	)
	for language: String in LANGUAGES:
		var described := Presentation.inspection(session.inspect(), language)
		var choices: Array = described.choices
		var choice: Dictionary = choices[0]
		check(choice.has("entrance_routes"), "%s the choice carries its routes" % language)
		var note: String = described.choices_note
		check(note.contains("entrance_routes"), "%s the choices note defines flanks" % language)
	var outcome := session.submit({"op": "choose_floor", "index": 0})
	check(outcome.error == "", "the floor is chosen")
	var result: Dictionary = outcome.result
	var chosen: Array = result.entrance_routes
	check(
		result.floor == session.run.s.floors.size() - 1 and chosen.size() == routes.size(),
		"the result names the floor and its entrances: %s" % [result]
	)
	var moved := Events.of(session.run.events, "battle_moved")
	if moved.is_empty():
		moved = Events.of(session.take_events(), "battle_moved")
	for event: Event in moved:
		var event_routes: Array = event.fields.routes
		check(event_routes == chosen, "the battle_moved event carries the routes")
		for language: String in LANGUAGES:
			check(
				Presentation.event_message(event, language).contains(str(chosen[0].steps)),
				"%s the event message states the route length" % language
			)


## The preview names its wave; the alerts say a boss is in the coming wave or in the next one,
## at every lookout level.
static func preview_wave_and_alerts() -> void:
	for lookout: int in [0, 1, 2]:
		var before := Scenario.at_wave(9, Run.V1_RULES, 618915089)
		before.s.lookout = lookout
		var view := Session.new(Scenario.reseat(before)).inspect()
		var preview: Dictionary = view.preview
		check(preview.wave == 9, "lookout %d: the preview names wave 9" % lookout)
		check(not preview.has("boss"), "wave 9 is a regular wave")
		var codes := _codes(view.alerts)
		check(codes.has("boss_next_wave"), "lookout %d: wave 10's boss is an alert" % lookout)
		var boss_wave := Scenario.at_wave(10, Run.V1_RULES, 618915089)
		boss_wave.s.lookout = lookout
		var boss_view := Session.new(Scenario.reseat(boss_wave)).inspect()
		var boss_preview: Dictionary = boss_view.preview
		check(
			str(boss_preview.boss).to_lower() == "chonkinator" and boss_preview.wave == 10,
			"lookout %d: the wave 10 preview shows the boss: %s" % [lookout, boss_preview]
		)
		check(_codes(boss_view.alerts).has("boss_coming_wave"), "the coming boss is an alert")
	var game := Scenario.at_wave(10, Run.V1_RULES, 618915089)
	game.s.comfort = 30
	game.s.consumables.comfort = 1
	var session := Session.new(Scenario.reseat(game))
	check(session.submit({"op": "start_wave"}).error == "", "the boss wave starts")
	session.submit({"op": "step_ticks", "count": 5})
	var combat_view := session.inspect()
	var combat_codes := _codes(combat_view.alerts)
	for code: String in ["comfort_low", "boss_on_board", "consumables_in_stock"]:
		check(combat_codes.has(code), "combat alerts include %s: %s" % [code, combat_codes])
	for language: String in LANGUAGES:
		var described := Presentation.inspection(combat_view, language)
		var rows: Array = described.alerts
		for row: Dictionary in rows:
			var message: String = row.message
			check(
				not message.contains("{") and message.length() > 10,
				"%s the alert %s reads as a sentence: %s" % [language, row.code, message]
			)


static func _codes(alerts: Variant) -> Array:
	var rows: Array = alerts
	return rows.map(func(alert: Dictionary) -> String: return alert.code)


## A new wave's shop announces its offers.
static func shop_announces_offers() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	game.s.events.clear()
	game.s.wave = 4
	Economy.prepare(game.s)
	game.events.append_array(game.s.events)
	var stocked := Events.of(game.events, "shop_stocked")
	check(stocked.size() == 1, "the next wave's Conclave announces its shop: %s" % [stocked])
	if stocked.is_empty():
		return
	var event: Event = stocked[0]
	check(event.fields.wave == game.s.wave, "the event names the wave")
	var offers: Array = event.fields.offers
	check(not offers.is_empty(), "the event lists the offers")
	var first_offer: String = offers[0]
	for language: String in LANGUAGES:
		var message := Presentation.event_message(event, language)
		check(
			(
				not message.contains("{")
				and message.contains(Presentation.text_item(first_offer, language))
			),
			"%s the message lists the offers: %s" % [language, message]
		)
	check(Events.schema_errors(game.events).is_empty(), "the events keep their schema")


## A display name that is not a kind id points at the kinds with a similar name.
static func similar_kinds() -> void:
	var details := {"kind": "cushion bouncer", "known": false, "inventory": {}, "placed": []}
	for language: String in LANGUAGES:
		var message := Presentation.error("no_element", language, details)
		check(message.contains("bouncer"), "%s names the kind id: %s" % [language, message])
	var plain := {"kind": "zzzzz", "known": false, "inventory": {}, "placed": []}
	check(
		not Presentation.error("no_element", "en", plain).contains("similar"),
		"an unrelated name lists nothing"
	)


## expand_storage names what it costs and what is owned apart.
static func storage_cost_names() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	var session := Session.new(game)
	var actions := Presentation.action_prices(session.actions(), session.inspect())
	for action: Dictionary in actions:
		if action.op == "expand_storage":
			var cost: Dictionary = action.cost
			check(
				cost.has("scrap_owned") and not cost.has("available"),
				"the storage price separates cost and owned scrap: %s" % [cost]
			)


## wave_ended names what the stations produced during the wave.
static func wave_ended_output() -> void:
	var event := Event.new(
		"wave_ended",
		{"wave": 3, "kills": 5, "leaks": 0, "boss": "", "produced": {"power": 2, "scrap": 1}}
	)
	for language: String in LANGUAGES:
		var message := Presentation.event_message(event, language)
		check(message.contains("2") and not message.contains("{"), "%s: %s" % [language, message])


## The help notes added this round.
static func help_notes() -> void:
	var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
	for language: String in LANGUAGES:
		var concepts: Dictionary = Presentation.help(session.help(), language).concepts
		for concept: String in ["units", "glossary", "shop", "boss", "floor_choice", "floors"]:
			var text: String = concepts[concept]
			check(
				not text.contains("r8_") and not text.contains("{"),
				"%s help %s carries its round 8 note" % [language, concept]
			)
		check(str(concepts.shop).contains("4"), "%s the shop note states its slots" % language)
		check(str(concepts.boss).contains("Vacuum") or language == "ro", "the boss glossary")
		var phases: Array = Presentation.help(session.help(), language).phases
		check(phases.size() >= 9, "%s help lists every phase" % language)
	var started := Event.new("phase", {"phase": "RESOLUTION"})
	for language: String in LANGUAGES:
		check(
			Presentation.event_message(started, language).length() > 40,
			"%s the resolution phase event describes itself" % language
		)
