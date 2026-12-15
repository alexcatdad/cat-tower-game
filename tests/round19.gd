extends RefCounted
## Round 19: a weapon whose kitten was taken for another weapon is crewed again (only a deliberate
## -1 leaves one empty), the Vacuum outcome when unplugged, tidy numbers in error replies, a short
## storage error, the reservation lapse event, per-kind phases in the short help and a platform
## without a cell.

const Run = preload("res://sim/run.gd")
const Economy = preload("res://sim/economy.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Presentation = preload("res://tools/presentation.gd")
const ErrorNotes = preload("res://tools/error_notes.gd")
const Guide = preload("res://game/guide.gd")
const Scenario = preload("res://tests/scenario.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round19: " + message)


static func run() -> Array:
	failures = []
	taken_kitten_is_refilled()
	unplugged_outcome_text()
	unmanned_assign_events()
	unplugged_bonus_text()
	reply_numbers()
	storage_error_details()
	reservation_lapse_event()
	help_phases()
	platform_without_cell()
	challenge_blocker_reason()
	pack_up_wording()
	return failures


static func taken_kitten_is_refilled() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	Run.Economy._recruit(game.s)
	Run.Economy._recruit(game.s)
	var kittens := game.s.kittens.size()
	var cannons: Array[ElementState] = []
	for index in range(3):
		cannons.append(ElementState.new(10 + index, "cannon", 13 + index))
	var floor_elements: Array = game.s.floors[0].elements
	floor_elements.append_array(cannons)
	game = Scenario.reseat(game)
	check(kittens >= 4, "the scenario has a spare kitten: %d" % kittens)
	check(game.apply({"op": "assign", "id": 11, "kitten": 0}) == "", "cannon 11 is assigned")
	var placed: Array = game.s.floors[0].elements
	var middle: ElementState = placed[-2]
	check(middle.manual, "a command assignment is manual")
	check(game.apply({"op": "assign", "id": 12, "kitten": 0}) == "", "the kitten is taken")
	check(not middle.manual, "the weapon that lost its kitten is automatic again")
	Economy.crew_idle(game.s)
	check(middle.kitten >= 0, "the auto pass crews it again: %d" % middle.kitten)
	# A deliberate -1 still leaves a weapon empty.
	check(game.apply({"op": "assign", "id": 10, "kitten": -1}) == "", "-1 is accepted")
	Economy.crew_idle(game.s)
	var empty: ElementState = placed[-3]
	check(empty.kitten == -1 and empty.manual, "a deliberately empty weapon stays empty")


static func unplugged_outcome_text() -> void:
	for language: String in LANGUAGES:
		for key: String in ["state_wave_ended.unplugged", "r4_history.boss.unplugged"]:
			var text := Presentation.text(key, language, {"wave": 25, "kills": 1, "leaks": 0})
			check(text != key and "repelled" not in text.get_slice(".", 1), "%s: %s" % [key, text])
	var game := Scenario.at_wave(25, Run.V1_RULES, 7)
	check(game.apply({"op": "start_wave"}) == "", "the finale starts")
	check(Presentation.BOSS_OUTCOMES.has("unplugged"), "unplugged is a listed outcome")


static func unmanned_assign_events() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	var spare := ElementState.new(30, "cannon", 15)
	game.s.floors[0].elements.append(spare)
	game = Scenario.reseat(game)
	var placed: Array = game.s.floors[0].elements
	var target: ElementState = placed[-1]
	target.kitten = -1
	target.manual = false
	var first := game.s.events.size()
	check(game.apply({"op": "assign", "id": 30, "kitten": -1}) == "", "-1 on an empty weapon")
	for index in range(first, game.s.events.size()):
		var event := game.s.events[index]
		check(event.code != "crew_removed", "nothing was removed from an empty weapon")
	check(target.manual, "the weapon is left unmanned by choice")
	var again := game.apply({"op": "assign", "id": 30, "kitten": -1})
	check(again == "already_assigned", "the repeat is refused: %s" % again)


static func unplugged_bonus_text() -> void:
	for language: String in LANGUAGES:
		var fields := {"no_arrival_bonus": 2}
		var bonus := Presentation.text("r12_event.arrival_bonus", language, fields)
		check("no enemy reached" not in bonus and "niciun inamic nu" not in bonus, bonus)
		var ended := Presentation.text(
			"state_wave_ended.unplugged", language, {"wave": 25, "kills": 1, "leaks": 0}
		)
		check("1 repelled" not in ended and "1 respin" not in ended, ended)


static func reply_numbers() -> void:
	var details := {"index": -1.0, "given": 120.0, "big": 1e20, "cell": -2147483648, "n": [2.0]}
	var clean := ErrorNotes.reply_details(details)
	check(typeof(clean.index) == TYPE_INT and clean.index == -1, "-1.0 echoes as -1")
	check(typeof(clean.given) == TYPE_INT and clean.given == 120, "120.0 echoes as 120")
	check(clean.big == "100000000000000000000", "1e20 echoes in full digits")
	check(not clean.has("cell"), "the unset cell sentinel is dropped")
	var list: Array = clean.n
	check(typeof(list[0]) == TYPE_INT, "nested whole floats become ints")
	var fraction := ErrorNotes.reply_details({"given": 1.5})
	check(fraction.given == 1.5, "a fraction stays as sent")


static func storage_error_details() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	game.s.stock.scrap = 0
	var feedback := {}
	var error := Economy.command(game.s, {"op": "expand_storage"}, false, false, feedback)
	if error == "insufficient_resources":
		var details: Dictionary = feedback.details
		check(not details.has("fish") and details.has("scrap"), "only the short scrap is listed")
		for language: String in LANGUAGES:
			check(not Presentation.error(error, language, details).is_empty(), "message")


static func reservation_lapse_event() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	var s := game.s
	s.reserved.assign(["cannon"])
	s.reserved_waves.assign([1])
	s.shop_wave = 0
	s.events.clear()
	Economy.prepare(s)
	var lapsed := 0
	for event in s.events:
		if event.code == "reservation_lapsed" and event.fields.kind == "cannon":
			lapsed += 1
	check(lapsed == 1 and s.reserved.is_empty(), "a lapsed reservation is announced")
	for language: String in LANGUAGES:
		var text := Presentation.text("event.reservation_lapsed", language, {"kind": "cannon"})
		check(text != "event.reservation_lapsed", "the lapse has text in %s" % language)


static func help_phases() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	for language: String in LANGUAGES:
		var short := Presentation.help_reply(
			Guide.help(game, game.s.phase, false), language, "commands", false
		)
		var commands: Array = short.result.commands
		var use: Dictionary = {}
		for command: Dictionary in commands:
			if command.op == "use":
				use = command
		check(use.has("kind_phases"), "the commands help lists use phases per kind")
		var kinds: Dictionary = use.get("kind_phases", {})
		var platform: Array = kinds.get("platform", [])
		var power: Array = kinds.get("power", [])
		check(platform.size() == 1, "platform works in one phase only")
		check(power.size() == 1, "power works in one phase only")


static func platform_without_cell() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	game.s.consumables.platform = 1
	for command: Dictionary in [
		{"op": "use", "kind": "platform"}, {"op": "use", "kind": "platform", "cell": null}
	]:
		var feedback := {}
		var error := Economy.command(game.s, command, false, false, feedback)
		check(error == "invalid_argument", "no cell is refused: %s" % error)
		var details: Dictionary = feedback.get("details", {})
		for language: String in LANGUAGES:
			var message := Presentation.error(error, language, details)
			check("outside" not in message and "afara" not in message, "says missing: %s" % message)


static func challenge_blocker_reason() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7, 2)
	var feedback := {}
	var error := game.apply({"op": "challenge", "boss": "moth_queen"}, false, feedback)
	if error == "moth_queen_unavailable":
		var details: Dictionary = feedback.get("details", {})
		check(details.get("blocker", "") in ["floors", "treats", "floor_wave"], "blocker named")
		for language: String in LANGUAGES:
			var message := Presentation.error(error, language, details)
			var blocker: String = details.blocker
			var key := "state_challenge." + ("progress" if blocker == "treats" else blocker)
			var reason := Presentation.text(key, language, details)
			check(message.ends_with(reason), "the message gives inspect's reason: %s" % message)


static func pack_up_wording() -> void:
	for language: String in LANGUAGES:
		var details := {"used": 8, "capacity": 8, "inventory": {}, "op": "pack_up"}
		var message := Presentation.error("storage_full", language, details)
		check("Buying" not in message and "Cumpărarea" not in message, "own wording: %s" % message)
