extends RefCounted
## Round 16 clarity: an unknown consumable is named before the phase is checked, rejected numeric
## fields echo what was sent, reserve reports the claim price, and save and load describe the
## checkpoint.

const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const Presentation = preload("res://tools/presentation.gd")
const Results = preload("res://tools/results.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Scenario = preload("res://tests/scenario.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round16: " + message)


static func run() -> Array:
	failures = []
	unknown_consumables()
	numeric_fields_echo_as_sent()
	reserve_reports_claim_price()
	checkpoint_notes()
	unknown_ops_in_every_phase()
	refill_after_kitten_taken()
	return failures


static func _session() -> Session:
	return Session.new(Scenario.reseat(Scenario.at_wave(3, Run.V1_RULES)))


static func _message(outcome: Dictionary, language: String) -> String:
	var error: String = outcome.error
	var details: Dictionary = outcome.details
	return Presentation.error(error, language, details)


static func unknown_consumables() -> void:
	for language: String in LANGUAGES:
		var session := _session()
		var before := session.run.s.to_dict()
		var unknown := session.submit({"op": "use", "kind": "Comfort"})
		check(unknown.error == "unknown_consumable", "Comfort in the Conclave: %s" % [unknown])
		var details: Dictionary = unknown.details
		var kinds: Array = details.get("kinds", [])
		check(kinds.has("comfort") and kinds.has("power"), "kinds listed: %s" % [details])
		check(_message(unknown, language).contains("comfort"), "message lists kinds")
		var relocate := session.submit({"op": "use", "kind": "relocate"})
		check(relocate.error == "unknown_consumable", "use relocate: %s" % [relocate])
		var note := _message(relocate, language)
		check(note != _message(unknown, language), "%s relocate has its own message" % language)
		check(note.contains("relocate"), "relocate message names the command")
		check(session.run.s.to_dict() == before, "rejected commands change nothing")
	var known := _session().submit({"op": "use", "kind": "power"})
	check(known.error == "wrong_phase", "a known kind keeps wrong_phase: %s" % [known])


static func numeric_fields_echo_as_sent() -> void:
	var cases := [
		[{"op": "place", "kind": "cannon", "cell": 2147483648}, "2147483648", ""],
		[{"op": "place", "kind": "cannon", "cell": 1.5}, "1.5", "not a whole"],
		[{"op": "place", "kind": "cannon", "cell": "17"}, '"17"', "not a whole"],
		[{"op": "place", "kind": "cannon"}, "", "missing"],
		[{"op": "buy", "index": 1e20}, "100000000000000000000", ""],
		[{"op": "buy", "index": "1"}, '"1"', "not a whole"],
		[{"op": "buy"}, "", "missing"],
	]
	for entry: Array in cases:
		var session := _session()
		var sent: Dictionary = entry[0]
		var outcome := session.submit(sent)
		var message := _message(outcome, "en")
		var wanted: String = entry[1]
		var phrase: String = entry[2]
		check(not message.contains("-2147483648"), "no sentinel in %s: %s" % [entry[0], message])
		check(not message.contains("-9223372036854775808"), "no sentinel: %s" % message)
		check(wanted.is_empty() or message.contains(wanted), "%s echoed in: %s" % [wanted, message])
		check(phrase.is_empty() or message.contains(phrase), "%s in: %s" % [phrase, message])
		check(_message(outcome, "ro") != message, "Romanian differs for %s" % [entry[0]])


static func reserve_reports_claim_price() -> void:
	for language: String in LANGUAGES:
		var session := _session()
		var outcome := session.submit({"op": "reserve", "index": 0})
		check(outcome.error == "", "reserve: %s" % [outcome])
		var result: Dictionary = outcome.result
		check(result.price == 0, "reserve still charges nothing")
		check(result.get("claim_price", 0) > 0, "claim_price present: %s" % [result])
		var shown: Dictionary = Results.command_result("reserve", result, language)
		check(shown.has("price_note"), "%s reserve has a price note" % language)
		var claimed := session.submit({"op": "claim", "index": 0})
		var paid: Dictionary = claimed.result
		check(paid.price == result.claim_price, "claim charges the claim_price")


static func checkpoint_notes() -> void:
	var position := {"tick": 0, "phase": "CONCLAVE", "wave": 3, "seed": 42}
	for language: String in LANGUAGES:
		for op: String in ["save", "load"]:
			var shown: Dictionary = Results.command_result(op, position, language)
			check(shown.has("checkpoint_note"), "%s %s has a checkpoint note" % [language, op])
	var en: Dictionary = Results.command_result("load", position, "en")
	var ro: Dictionary = Results.command_result("load", position, "ro")
	check(en.checkpoint_note != ro.checkpoint_note, "checkpoint note is localized")


static func unknown_ops_in_every_phase() -> void:
	var session := _session()
	check(session.submit({"op": "nope"}).error == "unknown_command", "unknown op in the Conclave")
	check(session.submit({"op": "start_wave"}).error == "", "the wave starts")
	var combat := session.submit({"op": "nope"})
	check(combat.error == "unknown_command", "unknown op in combat: %s" % [combat])
	var known := session.submit({"op": "buy", "index": 0})
	check(known.error == "wrong_phase", "a known op keeps wrong_phase: %s" % [known])


static func refill_after_kitten_taken() -> void:
	var game := Scenario.at_wave(6, Run.V1_RULES)
	Run.Economy._recruit(game.s)
	Run.Economy._recruit(game.s)
	var s := game.s
	s.floors[0].elements.assign([ElementState.new(1, "cannon", 0)])
	s.floors[1].elements.assign(
		[ElementState.new(2, "cannon", 0), ElementState.new(3, "cannon", 1)]
	)
	game = Scenario.reseat(game)
	var active: Array[ElementState] = game.s.floors[1].elements
	check(active[0].kitten == 0 and active[1].kitten == 1, "the active floor is crewed")
	# Taking kitten 0 for the dormant cannon: an idle kitten steps into the cannon it left.
	check(game.apply({"op": "assign", "id": 1, "kitten": 0, "floor": 0}) == "", "assign works")
	check(active[0].kitten == 2, "the abandoned cannon is refilled: %d" % active[0].kitten)
	# A weapon deliberately unmanned stays so when another kitten is moved.
	check(game.apply({"op": "assign", "id": 2, "kitten": -1, "floor": 1}) == "", "unman works")
	check(game.apply({"op": "assign", "id": 1, "kitten": 3, "floor": 0}) == "", "move works")
	check(active[0].kitten == -1, "a deliberate -1 stays unmanned")
