extends RefCounted
## Round 15 clarity: a challenge that cannot be accepted says why, so its progress line never
## reads as unlocked while available is false.

const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const Presentation = preload("res://tools/presentation.gd")
const Scenario = preload("res://tests/scenario.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round15: " + message)


static func run() -> Array:
	failures = []
	blocked_challenges_say_why()
	return failures


static func _views(wave: int, treats: int, language: String) -> Dictionary:
	var game := Scenario.at_wave(wave, Run.V1_RULES)
	game.s.achievements.treats = treats
	var session := Session.new(Scenario.reseat(game))
	return Presentation.inspection(session.inspect(), language).challenges


## With treats enough, a challenge held back by the floor wave or by the floor count names
## that, and an available one names no blocker.
static func blocked_challenges_say_why() -> void:
	for language: String in LANGUAGES:
		var on_floor_wave: Dictionary = _views(5, 999, language)
		var dustball: Dictionary = on_floor_wave.great_dustball
		check(not dustball.available, "%s dustball closed on wave 5" % language)
		check(dustball.get("blocker") == "floor_wave", "%s floor_wave: %s" % [language, dustball])
		var open: Dictionary = _views(3, 999, language)
		var open_dustball: Dictionary = open.great_dustball
		check(open_dustball.available, "%s dustball open on wave 3" % language)
		check(not open_dustball.has("blocker"), "%s open has no blocker" % language)
		var kingpin: Dictionary = open.squirrel_kingpin
		check(
			kingpin.get("blocker") == "floors", "%s kingpin needs floors: %s" % [language, kingpin]
		)
		for view: Dictionary in open.values():
			var line := str(view.get("progress_description", ""))
			check(
				not line.is_empty() and not line.contains("{"),
				"%s progress line %s" % [language, line]
			)
