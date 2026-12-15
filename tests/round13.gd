extends RefCounted
## Round 13 clarity: actions lists every use that works in the phase, help's floor values
## follow the floors that exist, a use result carries one stock key, a relocate result says
## the crew stays with the item, and the preview states the wave reward.

const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Presentation = preload("res://tools/presentation.gd")
const Results = preload("res://tools/results.gd")
const Scenario = preload("res://tests/scenario.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round13: " + message)


static func run() -> Array:
	failures = []
	actions_list_every_use()
	help_floor_values()
	result_keys()
	return failures


static func _stocked(phase: String) -> Session:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	for kind: String in game.s.consumables:
		game.s.consumables[kind] = 2
	game.s.comfort = 50
	var session := Session.new(Scenario.reseat(game))
	if phase == "COMBAT":
		session.submit({"op": "start_wave"})
	return session


## Every consumable that a use accepts in a phase is among that phase's actions, in both lists.
static func actions_list_every_use() -> void:
	for phase: String in ["CONCLAVE", "COMBAT"]:
		for kind: String in EconomyData.CONSUMABLES:
			var command := {"op": "use", "kind": kind}
			var outcome: Dictionary = _stocked(phase).submit(command)
			var accepted: bool = outcome.error == ""
			var session := _stocked(phase)
			for compact: bool in [false, true]:
				var listed := session.actions(compact).has(command)
				var label := "%s %s compact %s: works %s, listed %s"
				check(listed == accepted, label % [phase, kind, compact, accepted, listed])


## help lists every floor index of the run, whatever the phase.
static func help_floor_values() -> void:
	var session := Session.new(Scenario.at_wave(11, Run.V1_RULES))
	var floors: Array = session.inspect().floors
	var floor_count := floors.size()
	check(floor_count == 3, "three floors at wave 11")
	var commands: Array = session.help().commands
	for command: Dictionary in commands:
		var args: Array = command.args
		for arg: Dictionary in args:
			if arg.name == "floor":
				var label := "%s floor values %s" % [command.op, arg.values]
				check(arg.values == range(floor_count), label)
	for language: String in LANGUAGES:
		var whole: Dictionary = Presentation.help_reply(session.help(), language, "", true).result
		check(str(whole.get("args_note", "")).contains("floor"), "%s help names floors" % language)
		var short: Dictionary = Presentation.help_reply(session.help(), language, "", false).result
		check(short.has("args_note"), "%s short help has args_note" % language)


static func result_keys() -> void:
	for language: String in LANGUAGES:
		var used: Dictionary = Results.command_result("use", {"kind": "power", "left": 4}, language)
		check(used.get("left_in_stock") == 4 and not used.has("left"), "use has one stock key")
		var moved: Dictionary = Results.command_result("relocate", {"id": 1, "kitten": 2}, language)
		check(moved.has("kitten_note"), "relocate says the crew stays")
	var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
	var view := Presentation.inspection(session.inspect(), "en")
	var preview: Dictionary = view.get("preview", {})
	check(
		str(preview.get("reward_note", "")).contains("group of 3"), "V1 preview explains the reward"
	)
