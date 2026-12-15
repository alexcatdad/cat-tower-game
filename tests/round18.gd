extends RefCounted
## Round 18: a lost Vacuum finale records where the Vacuum stood, an accepted optional challenge
## is listed in the start_wave result, challenge errors name the real rule and a lost wave
## reports no station output.

const Run = preload("res://sim/run.gd")
const Presentation = preload("res://tools/presentation.gd")
const Scenario = preload("res://tests/scenario.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round18: " + message)


static func run() -> Array:
	failures = []
	vacuum_outcome()
	vacuum_text()
	challenge_listed_in_start_wave()
	challenge_error_wording()
	lost_wave_reports_no_output()
	return failures


static func _vacuum_finale() -> Run:
	return Scenario.at_wave(25, Run.V1_RULES, 7)


static func vacuum_outcome() -> void:
	var game := _vacuum_finale()
	check(game.apply({"op": "start_wave"}) == "", "the finale starts")
	check(game._boss_outcome() == "climbing", "the approaching Vacuum is still climbing")
	while game.s.phase == "COMBAT" and game.s.combat.boss.stage != "suction":
		game.apply({"op": "step_ticks", "count": 1})
	check(game._boss_outcome() == "reached_nap_spot", "the sucking Vacuum is at the Nap Spot")
	game.s.comfort = 1
	for _tick in range(2_000):
		if game.s.phase != "COMBAT":
			break
		game.apply({"op": "step_ticks", "count": 1})
	check(game.s.phase == "FAILURE", "the wave is lost")
	check(
		game.s.history.back().boss == "reached_nap_spot",
		"the lost finale records the Vacuum at the Nap Spot: %s" % [game.s.history.back().boss]
	)
	var cord := _vacuum_finale()
	check(Scenario.vacuum_to_cord(cord), "the cord is exposed")
	check(cord.s.combat.boss.hp == 0, "the exposed Vacuum has no stamina")
	check(cord._boss_outcome() == "reached_nap_spot", "0 stamina does not make the Vacuum leave")
	check(cord.apply({"op": "unplug"}) == "", "the Vacuum is unplugged")
	check(cord.s.phase == "VICTORY", "the finale is won")
	check(cord.s.history.back().boss == "unplugged", "unplugged: %s" % [cord.s.history.back().boss])


static func vacuum_text() -> void:
	for language: String in LANGUAGES:
		var fields := Presentation.boss_numbers(language)
		var text := Presentation.text("boss.vacuum.mechanics", language, fields)
		check(text.contains("boss_exhausted"), "%s Vacuum text covers 0 stamina" % language)


static func challenge_listed_in_start_wave() -> void:
	var game := Scenario.at_wave(6, Run.V1_RULES, 42, 2)
	game.s.achievements.treats = 20
	game = Scenario.reseat(game)
	check(game.apply({"op": "challenge", "boss": "squirrel_kingpin"}) == "", "challenge accepted")
	var started := {}
	check(game.apply({"op": "start_wave"}, false, started) == "", "the wave starts")
	var result: Dictionary = started.result
	var bosses: Array = result.bosses
	check(
		bosses.size() == 1 and bosses[0].kind == "squirrel_kingpin" and bosses[0].optional,
		"the accepted challenge is listed: %s" % [bosses]
	)
	check(result.boss != null, "boss names the challenge")


static func challenge_error_wording() -> void:
	for language: String in LANGUAGES:
		for code: String in [
			"dustball_already_challenged",
			"kingpin_already_challenged",
			"moth_queen_already_challenged"
		]:
			var text := Presentation.error(code, language, {})
			check(
				not text.ends_with("campanie.") and not text.ends_with("per campaign."),
				"%s %s names the generation rule: %s" % [language, code, text]
			)


static func lost_wave_reports_no_output() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	game.apply({"op": "start_wave"})
	game.s.pending["power"] = 6
	game.s.comfort = 1
	game.events.clear()
	for _tick in range(5_000):
		if game.s.phase != "COMBAT":
			break
		game.apply({"op": "step_ticks", "count": 1})
	check(game.s.phase == "FAILURE", "the wave is lost")
	var ended := false
	for event in game.events:
		if event.code == "wave_ended":
			ended = true
			var produced: Dictionary = event.fields.produced
			check(produced.is_empty(), "nothing is delivered: %s" % [event.fields])
	check(ended, "wave_ended was reported")
