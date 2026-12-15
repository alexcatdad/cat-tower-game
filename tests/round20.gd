extends RefCounted
## Round 20 (blind playtest fixes): the stations help follows item_info, the cells help names
## unbuildable interior cells, a boss row names the boss on the board (also an optional
## challenge's champion), an unarmed battle floor is an alert, challenge replies name the wave and
## the stakes, an unlocked challenge's progress reads as met, a full comfort item names its
## reason and a station placed on a boss's route says so.

const Run = preload("res://sim/run.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Event = preload("res://sim/event.gd")
const ActorData = preload("res://definitions/actors.gd")
const CombatData = preload("res://definitions/combat.gd")
const Presentation = preload("res://tools/presentation.gd")
const Results = preload("res://tools/results.gd")
const StationNotes = preload("res://tools/station_notes.gd")
const Session = preload("res://game/session.gd")
const Scenario = preload("res://tests/scenario.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round20: " + message)


static func run() -> Array:
	failures = []
	stations_help_matches_item_info()
	cells_help_names_unbuildable_interior()
	boss_rows_are_named()
	unarmed_floor_alert()
	challenge_reply()
	challenge_progress_met()
	comfort_reasons()
	station_on_boss_route()
	vacuum_mechanics_listed_beforehand()
	return failures


static func stations_help_matches_item_info() -> void:
	var session := Session.new(Scenario.at_wave(12, Run.V1_RULES, 42))
	for language: String in LANGUAGES:
		var concepts: Dictionary = Presentation.help(session.help(), language).concepts
		var stations: String = concepts.stations
		check(not stations.contains("{"), "%s stations help has no raw placeholder" % language)
		for kind: String in ["kitchen", "cardboard", "toy", "academy", "ranger", "infirmary"]:
			var description := StationNotes.description(
				kind, language, Presentation.text, Presentation.catalog().has
			)
			check(
				not description.is_empty() and stations.contains(description),
				"%s stations help carries the %s description" % [language, kind]
			)
		var info: Dictionary = Presentation.inspection(session.inspect(), language).get(
			"item_info", {}
		)
		for kind: String in info:
			var row: Dictionary = info[kind]
			if kind in ["toy", "cardboard", "academy", "ranger"]:
				var line: String = row.description
				check(
					stations.contains(line), "%s item_info for %s is in the help" % [language, kind]
				)


static func cells_help_names_unbuildable_interior() -> void:
	var session := Session.new(Scenario.at_wave(12, Run.V1_RULES, 42))
	for language: String in LANGUAGES:
		var cells: String = Presentation.help(session.help(), language).concepts.cells
		check(
			cells.contains("unbuildable_interior") and cells.contains("platform"),
			"%s cells help covers unbuildable interior cells and platforms" % language
		)
		check(
			not cells.contains("only the top row") and not cells.contains("doar rândul de sus"),
			"%s cells help no longer says interior cells are always buildable" % language
		)


static func _boss_view(game: Run, language: String) -> Dictionary:
	return Presentation.inspection(Session.new(game).inspect(), language).combat


static func boss_rows_are_named() -> void:
	var game := Scenario.at_wave(10, Run.V1_RULES, 618915089)
	game.apply({"op": "start_wave"})
	game.apply({"op": "step_ticks", "count": 30})
	var chonk: Dictionary = _boss_view(game, "en").boss
	check(chonk.get("kind_label") == "Chonkinator", "a boss row names Chonkinator: %s" % [chonk])
	var ro_chonk: Dictionary = _boss_view(game, "ro").boss
	check(ro_chonk.get("kind_label") == "Chonkinator", "the Romanian boss row names him too")
	var kingpin := Scenario.at_wave(6, Run.V1_RULES, 42, 2)
	kingpin.s.achievements.treats = 20
	kingpin = Scenario.reseat(kingpin)
	check(kingpin.apply({"op": "challenge", "boss": "squirrel_kingpin"}) == "", "accepted")
	kingpin.apply({"op": "start_wave"})
	var seen := false
	for _step in range(60):
		kingpin.apply({"op": "step_ticks", "count": 25})
		if kingpin.s.phase != "COMBAT":
			break
		var row: Dictionary = _boss_view(kingpin, "en").boss
		if not row.is_empty():
			seen = true
			check(
				row.kind == "squirrel_kingpin" and row.kind_label == "The Squirrel Kingpin",
				"the challenge boss row is named: %s" % [row]
			)
			check(row.hp > 0 and row.optional == true, "it reports its stamina: %s" % [row])
			break
	check(seen, "the Kingpin's stamina is readable in combat.boss")


static func unarmed_floor_alert() -> void:
	var game := Scenario.at_wave(6, Run.V1_RULES, 42)
	var unarmed: Array = []
	for alert: Dictionary in Session.new(game).inspect().alerts:
		if alert.code == "active_floor_unarmed":
			unarmed.append(alert)
	check(unarmed.size() == 1, "a floor without weapons is an alert: %s" % [unarmed])
	var floor_index: int = game.s.floors.size() - 1
	for language: String in LANGUAGES:
		for alert: Dictionary in (
			Presentation.inspection(Session.new(game).inspect(), language).alerts
		):
			if alert.code == "active_floor_unarmed":
				var message: String = alert.message
				check(
					message.contains(str(floor_index)) and not message.contains("{"),
					"%s the alert reads as a sentence: %s" % [language, message]
				)
	var newest: FloorState = game.s.floors.back()
	newest.elements.append(ElementState.new(900, "cannon", newest.buildable[0], -1))
	game = Scenario.reseat(game)
	for alert: Dictionary in Session.new(game).inspect().alerts:
		check(alert.code != "active_floor_unarmed", "a floor with a weapon is not unarmed")


static func challenge_reply() -> void:
	var game := Scenario.at_wave(6, Run.V1_RULES, 42, 2)
	game.s.achievements.treats = 20
	game = Scenario.reseat(game)
	var reply := {}
	check(
		game.apply({"op": "challenge", "boss": "squirrel_kingpin"}, false, reply) == "",
		"the challenge is accepted"
	)
	var result: Dictionary = reply.result
	var events: Array[Event] = game.events
	var challenged: Event = events.back()
	check(
		challenged.fields.get("wave") == 6, "the event carries the wave: %s" % [challenged.fields]
	)
	for language: String in LANGUAGES:
		var message := Presentation.event_message(challenged, language)
		check(message.contains("6") and not message.contains("{"), "%s: %s" % [language, message])
		var shown: Dictionary = Results.command_result("challenge", result, language)
		var described: String = shown.get("stakes_description", "")
		check(
			result.stakes.reward_fish > 0 and not described.is_empty(),
			"%s the result lists the stakes: %s" % [language, shown]
		)


static func challenge_progress_met() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 42, 1)
	game.s.achievements.treats = 22
	game = Scenario.reseat(game)
	for language: String in LANGUAGES:
		var view: Dictionary = Presentation.inspection(Session.new(game).inspect(), language)
		var dustball: Dictionary = view.challenges.great_dustball
		var progress: String = dustball.get("progress_description", "")
		check(
			(
				progress.contains("22")
				and not progress.contains(" of ")
				and not progress.contains(" din ")
			),
			"%s met progress is not a shortfall: %s" % [language, progress]
		)
	game.s.achievements.treats = 2
	game = Scenario.reseat(game)
	var short_view: Dictionary = Presentation.inspection(Session.new(game).inspect(), "en")
	var short: Dictionary = short_view.challenges
	var short_ball: Dictionary = short.great_dustball
	var short_text: String = short_ball.get("progress_description", "")
	check(
		short_text.contains(" of "), "unmet progress keeps the shortfall wording: %s" % short_text
	)


static func comfort_reasons() -> void:
	var game := Scenario.at_wave(6, Run.V1_RULES, 42)
	game.s.consumables["comfort"] = 1
	game = Scenario.reseat(game)
	var error := game.apply({"op": "use", "kind": "comfort"})
	check(error == "comfort_full", "a full comfort item says so: %s" % error)
	for language: String in LANGUAGES:
		var full := Presentation.error("comfort_full", language, {})
		var lost := Presentation.error("comfort_unavailable", language, {})
		check(
			not full.contains("pierdut") and not full.contains("lost"),
			"%s the full reason does not mention losing: %s" % [language, full]
		)
		check(
			not lost.contains("plin") and not lost.contains("full"),
			"%s the lost reason does not mention fullness: %s" % [language, lost]
		)


static func station_on_boss_route() -> void:
	var game := Scenario.at_wave(10, Run.V1_RULES, 618915089)
	game.s.lookout = 1
	game.s.inventory["kitchen"] = 2
	game = Scenario.reseat(game)
	var route: Array = game.preview.get("route", [])
	check(not route.is_empty(), "the preview shows the boss route")
	if route.is_empty():
		return
	var top: int = game.s.floors.size() - 1
	var row: Dictionary = route[route.size() - 1]
	var slot_cell: int = row.slot_cell
	var reply := {}
	check(
		game.apply({"op": "place", "kind": "kitchen", "cell": slot_cell}, false, reply) == "",
		"the station is still placed"
	)
	var result: Dictionary = reply.result
	var noted: Dictionary = result.get("boss_route", {})
	check(
		noted.get("boss") == "chonkinator", "the place result notes the boss's route: %s" % [result]
	)
	for language: String in LANGUAGES:
		var shown: Dictionary = Results.command_result("place", result, language)
		var note: String = shown.get("boss_route_note", "")
		check(
			note.contains("Chonkinator") and not note.contains("{"),
			"%s the note names the boss: %s" % [language, note]
		)
	var other := -1 if slot_cell != -1 else -2
	var quiet := {}
	if game.s.floors[top].slots >= 2:
		game.apply({"op": "place", "kind": "kitchen", "cell": other}, false, quiet)
		var quiet_result: Dictionary = quiet.result
		check(not quiet_result.has("boss_route"), "a slot off the route has no note")
	var blind := Scenario.at_wave(10, Run.V1_RULES, 618915089)
	blind.s.inventory["kitchen"] = 1
	blind = Scenario.reseat(blind)
	var blind_reply := {}
	blind.apply({"op": "place", "kind": "kitchen", "cell": -1}, false, blind_reply)
	var blind_result: Dictionary = blind_reply.result
	check(not blind_result.has("boss_route"), "without a lookout nothing is known of the route")


## The Vacuum's mechanics are listed before its wave (preview, boss alerts, boss_takes_part)
## from its definition, and an exposed cord is an alert with where it is and what ends it.
static func vacuum_mechanics_listed_beforehand() -> void:
	var codes := ActorData.capabilities("vacuum")
	check(
		codes == ["stage_cycle", "stage_noise", "stage_suck_trap", "stage_command", "stage_immune"],
		"the Vacuum's capability codes come from its stages: %s" % [codes]
	)
	check(ActorData.capabilities("chonkinator").is_empty(), "an unstaged boss has none")
	var wave := CombatData.V1_FINAL_WAVE
	var session := Session.new(Scenario.at_wave(wave - 1, Run.V1_RULES, 42))
	var next_alert := {}
	for alert: Dictionary in session.inspect().alerts:
		if alert.code == "boss_next_wave":
			next_alert = alert
	check(
		next_alert.get("capabilities") == codes,
		"the alert for the wave before lists the Vacuum's capability codes: %s" % [next_alert]
	)
	session = Session.new(Scenario.at_wave(wave, Run.V1_RULES, 42))
	var raw: Dictionary = session.inspect()
	var preview: Dictionary = raw.preview
	var listed: Dictionary = preview.capabilities
	check(listed.get("vacuum") == codes, "the preview lists the Vacuum's codes: %s" % [listed])
	for language: String in LANGUAGES:
		var shown := Presentation.inspection(session.inspect(), language)
		var shown_preview: Dictionary = shown.preview
		var shown_listed: Dictionary = shown_preview.capabilities
		var spelled: String = shown_listed.vacuum
		check(
			not spelled.contains("{") and not spelled.contains("_"), "%s: %s" % [language, spelled]
		)
		for number: int in [
			CombatData.VACUUM_CHARGE_TICKS,
			CombatData.VACUUM_SUCTION_TICKS,
			CombatData.VACUUM_RECOVERY_TICKS,
			CombatData.VACUUM_SUCTION_RANGE,
			CombatData.VACUUM_CORD_DRAIN_INTERVAL,
			CombatData.VACUUM_NOISE_INTERVAL_PERCENT - 100,
		]:
			check(spelled.contains(str(number)), "%s names %d: %s" % [language, number, spelled])
		check(spelled.contains("unplug"), "%s names the unplug command: %s" % [language, spelled])
		var unfilled := RegEx.create_from_string("\\{[a-z_:.]+\\}")
		var rows: Array = [shown_listed.vacuum]
		for alert: Dictionary in shown.alerts:
			rows.append(alert.message)
		for row: String in rows:
			check(unfilled.search(row) == null, "%s has an unfilled field: %s" % [language, row])
	# The wave start names the mechanics too.
	var started := session.run
	started.apply({"op": "start_wave"})
	var takes_part: Array = []
	for event: Event in started.events:
		if event.code == "boss_takes_part":
			takes_part.append(event)
	check(takes_part.size() == 1, "one boss takes part: %d" % takes_part.size())
	var part: Event = takes_part[0]
	check(part.fields.capabilities == codes, "boss_takes_part carries the codes")
	for language: String in LANGUAGES:
		var message := Presentation.event_message(part, language)
		check(message.contains("unplug") and not message.contains("{"), message)
	# The cord: no alert before it shows, one while it is out, none once unplugged.
	var vacuum := started.s.combat.bosses[0]
	var before_view: Dictionary = session.inspect()
	var before: Array = before_view.alerts
	check(
		not before.any(func(a: Dictionary) -> bool: return a.code == "vacuum_cord_exposed"),
		"no cord alert while the cord is hidden"
	)
	vacuum.stage = "cord_exposed"
	vacuum.hp = 0
	var exposed_view: Dictionary = session.inspect()
	var exposed_alerts: Array = exposed_view.alerts
	var cord: Array = exposed_alerts.filter(
		func(a: Dictionary) -> bool: return a.code == "vacuum_cord_exposed"
	)
	check(cord.size() == 1, "an exposed cord is an alert: %s" % [cord])
	var cord_alert: Dictionary = cord[0]
	check(
		(
			cord_alert.cell == vacuum.cell
			and cord_alert.floor == vacuum.floor
			and cord_alert.command == "unplug"
			and cord_alert.every == CombatData.VACUUM_CORD_DRAIN_INTERVAL
		),
		"it says where the cord is and what ends it: %s" % [cord_alert]
	)
	for language: String in LANGUAGES:
		var shown_alerts: Array = Presentation.inspection(session.inspect(), language).alerts
		var message := ""
		for alert: Dictionary in shown_alerts:
			if alert.code == "vacuum_cord_exposed":
				message = alert.message
		check(
			message.contains(str(vacuum.cell)) and message.contains("unplug"),
			"%s cord alert: %s" % [language, message]
		)
		check(not message.contains("{"), "%s cord alert is filled: %s" % [language, message])
		var note: String = Presentation.inspection(session.inspect(), language).alerts_note
		check(note.contains("vacuum_cord_exposed"), "%s alerts_note names it" % language)
	check(started.actions().has({"op": "unplug"}), "unplug is offered with the cord exposed")
	check(started.apply({"op": "unplug"}) == "", "the cord can be unplugged")
	var after_view: Dictionary = session.inspect()
	var after: Array = after_view.alerts
	check(
		not after.any(func(a: Dictionary) -> bool: return a.code == "vacuum_cord_exposed"),
		"no cord alert once the Vacuum is unplugged"
	)
	check(
		started.events.any(func(e: Event) -> bool: return e.code == "vacuum_unplugged"),
		"unplugging announces vacuum_unplugged"
	)
