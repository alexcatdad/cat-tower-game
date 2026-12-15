extends RefCounted
## Round 12 clarity: the reward names its arrival bonus, a start_wave result carries the debut
## text and the spawn timing, a use result labels the stock left, an inspect floor has its
## index, and a specialist's trick is named when it joins.

const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const Event = preload("res://sim/event.gd")
const Presentation = preload("res://tools/presentation.gd")
const Results = preload("res://tools/results.gd")
const Scenario = preload("res://tests/scenario.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round12: " + message)


static func run() -> Array:
	failures = []
	reward_text()
	start_wave_result()
	use_and_floor_keys()
	specialist_trick()
	return failures


static func reward_text() -> void:
	for language: String in LANGUAGES:
		for bonus: int in [2, 0]:
			var fields := {"wave": 3, "fish": 6, "kills": 1, "no_arrival_bonus": bonus}
			var message := Presentation.event_message(Event.new("wave_earned", fields), language)
			check(not message.contains("{") and not message.contains("altfel 0"), message)
			check(
				message.contains("2") == (bonus == 2),
				"%s bonus %d: %s" % [language, bonus, message]
			)


static func start_wave_result() -> void:
	var session := Session.new(Scenario.at_wave(1, Run.V1_RULES))
	var outcome := session.submit({"op": "start_wave"})
	for language: String in LANGUAGES:
		var noted: Dictionary = Results.command_result("start_wave", outcome.result, language)
		var debuts: Dictionary = noted.get("debut_text", {})
		var kinds: Array = noted.debut_kinds
		check(debuts.size() == kinds.size(), "%s one debut text per kind" % language)
		for kind: String in debuts:
			check(not str(debuts[kind]).contains("{"), "%s debut %s" % [language, kind])
		var spawn_note: String = noted.get("spawn_note", "")
		check(spawn_note.contains(str(noted.first_spawn_tick)), "spawn note: " + spawn_note)


static func use_and_floor_keys() -> void:
	for language: String in LANGUAGES:
		var used: Dictionary = Results.command_result("use", {"kind": "power", "left": 4}, language)
		check(used.get("left_in_stock") == 4, "use labels the stock left")
		var bought: Dictionary = Results.command_result("buy", {"list": "stored"}, language)
		check(bought.has("list_note"), "buy explains list")
	var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
	var floors: Array = session.inspect().floors
	for index in range(floors.size()):
		var view: Dictionary = floors[index]
		check(view.get("floor") == index, "inspect floor %d has its index" % index)


static func specialist_trick() -> void:
	for language: String in LANGUAGES:
		for kind: String in ["heavyweight", "dust_buster", "cord_cutter"]:
			var joined := Event.new("specialist_joined", {"kind": kind, "kitten": 3})
			var message := Presentation.event_message(joined, language)
			check(not message.contains("{") and message.length() > 90, message)
