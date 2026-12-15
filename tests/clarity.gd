extends RefCounted
## What players read: the help op, errors that say what to do, unambiguous floor numbers,
## capability copy for every enemy, challenge stakes, floor choice hints, sold shop slots,
## remaining buff ticks, scrap shortfalls and window entries.

const Run = preload("res://sim/run.gd")
const Arguments = preload("res://sim/arguments.gd")
const Economy = preload("res://sim/economy.gd")
const Board = preload("res://sim/board.gd")
const Combat = preload("res://sim/combat.gd")
const Session = preload("res://game/session.gd")
const Guide = preload("res://game/guide.gd")
const Content = preload("res://definitions/content.gd")
const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const ActorData = preload("res://definitions/actors.gd")
const Rulesets = preload("res://definitions/rulesets.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const Presentation = preload("res://tools/presentation.gd")
const Compact = preload("res://tools/compact.gd")
const Scenario = preload("res://tests/scenario.gd")
const Event = preload("res://sim/event.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const LocalizationTests = preload("res://tests/localization.gd")
const Translations = preload("res://tools/translations.gd")
const Strategy = preload("res://tools/strategy.gd")
const EventTests = preload("res://tests/events.gd")
const WavePlan = preload("res://sim/wave_plan.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Clarity: " + message)


static func run() -> Array:
	failures = []
	english_errors()
	descriptive_copy()
	unquoted_commas()
	help_by_phase()
	item_descriptions()
	first_appearance()
	boss_numbers()
	explained_errors()
	floor_numbers()
	capabilities()
	shop_prices_match_charges()
	invalid_arguments()
	unknown_arguments()
	inspection_notes()
	round4()
	round5()
	round6()
	playtest_findings()
	playtest_findings_refusals()
	playtest_findings_crew()
	boss_nap_countdown()
	return failures


## Copy that still holds a placeholder, a raw key or a missing row.
static func _unfilled(copy: Variant) -> bool:
	var message: String = copy
	return (
		RegEx.create_from_string("\\{[a-z_0-9]+(:[^{}]+)?\\}").search(message) != null
		or message.contains("clarity_")
		or message.contains("capability.")
	)


## No error reads as its own code ("Wrong Phase."): every one is a sentence written for players.
static func english_errors() -> void:
	for code: String in LocalizationTests.error_codes():
		var message := Presentation.error(code, "en")
		check(
			message != code.replace("_", " ").capitalize() + ".",
			"error %s must have real English copy" % code
		)


## The ops of a help reply that work in the phase it describes.
static func _now(help: Dictionary) -> Array:
	var commands: Array = help.commands
	var working: Array = []
	for command: Dictionary in commands:
		if command.now:
			working.append(command.op)
	return working


## The op of every command a help reply lists.
static func _ops(help: Dictionary) -> Array:
	var commands: Array = help.commands
	return commands.map(func(command: Dictionary) -> String: return command.op)


## The command of a help reply with this op.
static func _help_command(commands: Array, op: String) -> Dictionary:
	for command: Dictionary in commands:
		if command.op == op:
			return command
	return {}


## Phrases that tell players what to do. Game text states what things are, what they do and what
## happened; it never recommends, coaches or orders the next step.
const PRESCRIPTIVE := {
	"en":
	[
		"Did you mean",
		"Buy one",
		"Pick a",
		"Plan to",
		"should",
		"Wait for",
		"Use it",
		"Build and",
		"Stop the enemies",
		"Demolish a station",
		"before you",
		"Restore it now",
		"Choose another",
		'Send {"op":"help"} to',
		"Use challenge",
		"Remember",
		"Make sure",
		"Don't forget",
		"you must",
		"Try "
	],
	"ro":
	[
		"Te gândeai",
		"Cumpără",
		"Alege o",
		"Pregătește-te",
		"Așteaptă",
		"Verifică",
		"Oprește inamicii",
		"Demolează o",
		"Folosește comanda",
		"Folosește-o",
		"Construiește",
		"Reface-l acum",
		"Alege altă",
		'Trimite {"op":"help"}',
		"Ridică mai întâi",
		"Scoate-l din priză",
		"Redu rezistența"
	],
}


static func descriptive_copy() -> void:
	for path: String in Presentation.LAYERS:
		var parsed := Translations.read_csv(path)
		var parse_error: String = parsed.error
		check(parse_error.is_empty(), "locale file must parse: %s" % parse_error)
		var all_messages: Dictionary = parsed.messages
		for locale: String in PRESCRIPTIVE:
			var locale_messages: Dictionary = all_messages.get(locale, {})
			for key: String in locale_messages:
				# A command's own description names what the command does, in the imperative.
				if key.begins_with("clarity_help.command."):
					continue
				var message: String = parsed.messages[locale][key]
				for phrase: String in PRESCRIPTIVE[locale]:
					check(
						not message.contains(phrase),
						(
							"%s %s tells the player what to do (%s): %s"
							% [locale, key, phrase, message]
						)
					)


## A comma inside an unquoted CSV message splits it across columns: the loader refuses such a
## row instead of showing a message cut short (a help description once ended at "the price and").
static func unquoted_commas() -> void:
	var path := "user://locale_quoting_test.csv"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("keys,en,ro\nx.y,Shows the price and, when short, more.,Arată prețul\n")
	file.close()
	var parsed := Translations.read_csv(path)
	var refusal: String = parsed.error
	check(
		refusal.contains("x.y") and refusal.contains("quote"),
		"an unquoted comma must be refused: %s" % [parsed]
	)
	DirAccess.remove_absolute(path)


static func help_by_phase() -> void:
	var session := Session.new(Run.new(42, Run.V1_RULES))
	for language: String in LANGUAGES:
		var help := Presentation.help(session.help(), language)
		var now := _now(help)
		var ops := _ops(help)
		var help_commands: Array = help.commands
		var concepts: Dictionary = help.concepts
		check(
			(
				now.has("place")
				and now.has("buy")
				and now.has("start_wave")
				and not now.has("step_ticks")
			),
			"Conclave help must mark the Conclave commands as working now: %s" % [now]
		)
		check(
			ops.has("step_ticks") and ops.has("choose_floor") and ops.has("resume"),
			"help lists every command, also those of other phases: %s" % [ops]
		)
		for command: Dictionary in help_commands:
			var command_op: String = command.op
			var description: String = command.description
			var command_phases: Array = command.phases
			var phase_names: Array = command.phase_names
			check(not _unfilled(description), "%s help for %s lacks copy" % [language, command_op])
			check(
				(
					not command_phases.is_empty()
					and command.has("now")
					and phase_names.size() == command_phases.size()
				),
				"%s help for %s must name its phases" % [language, command_op]
			)
			# A description is a whole sentence, never cut at a comma or placeholder.
			var expected := Presentation.text(
				"clarity_help.command." + command_op,
				language,
				{
					"reroll": EconomyData.REROLL_PRICE,
					"lapse": EconomyData.RESERVE_LAPSE_WAVES,
					"max_level": EconomyData.MAX_EQUIPMENT_LEVEL,
					"base": EconomyData.PACK_UP_BASE_SCRAP,
					"per_level": EconomyData.PACK_UP_SCRAP_PER_LEVEL
				}
			)
			check(
				description.ends_with(".") and expected == description,
				"%s help for %s is cut short: %s" % [language, command_op, description]
			)
		var storage := _help_command(help_commands, "expand_storage")
		var storage_description: String = storage.description
		check(
			(
				storage_description.contains("where scrap comes from")
				or storage_description.contains("de unde vin")
			),
			(
				"%s expand_storage help must keep its whole description: %s"
				% [language, storage_description]
			)
		)
		for concept: String in Guide.CONCEPTS:
			check(
				concepts.has(concept) and not _unfilled(concepts[concept]),
				"%s help lacks the %s note" % [language, concept]
			)
	var conclave_commands: Array = Guide.help(session.run, "CONCLAVE", false).commands
	var use := _help_command(conclave_commands, "use")
	var use_args: Array = use.args
	var use_arg: Dictionary = use_args[0]
	var use_values: Array = use_arg.values
	var use_values_now: Array = use_arg.values_now
	var kind_phases: Dictionary = use.kind_phases
	check(
		use_values_now == ["comfort", "platform"],
		"only the comfort item and the platform are usable in the Conclave: %s" % [use_args]
	)
	check(
		use_values.has("power") and use_values.has("laser_pointer") and use_values.has("comfort"),
		"use lists every consumable kind: %s" % [use_args]
	)
	check(
		(
			kind_phases.power == ["COMBAT"]
			and kind_phases.comfort == ["COMBAT", "CONCLAVE"]
			and kind_phases.laser_pointer == ["COMBAT"]
			and kind_phases.platform == ["CONCLAVE"]
		),
		"use lists the phases of each kind: %s" % [kind_phases]
	)
	session.submit({"op": "start_wave"})
	var combat_help := session.help()
	var combat_now := _now(combat_help)
	check(
		(
			combat_now.has("step_ticks")
			and combat_now.has("pause")
			and combat_now.has("use")
			and not combat_now.has("place")
			and _ops(combat_help).has("place")
		),
		"combat help must mark combat commands now: %s" % [combat_now]
	)
	var combat_commands: Array = combat_help.commands
	var combat_use := _help_command(combat_commands, "use")
	var combat_use_args: Array = combat_use.args
	var combat_use_arg: Dictionary = combat_use_args[0]
	var combat_values_now: Array = combat_use_arg.values_now
	check(
		combat_values_now.has("power") and combat_values_now.has("comfort"),
		"combat use works with power and comfort: %s" % [combat_use_args]
	)
	session.submit({"op": "pause"})
	var paused_now := _now(session.help())
	check(
		paused_now.has("resume") and not paused_now.has("step_ticks"),
		"paused help must mark resume: %s" % [paused_now]
	)
	var floor_now := _now(Guide.help(Run.new(42, Run.V1_RULES), "FLOOR_CHOICE", false))
	check(
		floor_now.has("choose_floor") and not floor_now.has("start_wave"),
		"floor choice help: %s" % [floor_now]
	)


static func _error(session: Session, command: Dictionary, code: String) -> Dictionary:
	var outcome := session.submit(command)
	check(outcome.error == code, "%s must fail with %s, got %s" % [command, code, outcome.error])
	return outcome.details


static func explained_errors() -> void:
	var session := Session.new(Run.new(42, Run.V1_RULES))
	var s := session.run.s
	s.inventory["ranger"] = 1
	var before := session.state_hash()
	var details := _error(session, {"op": "use", "kind": "power"}, "wrong_phase")
	check(
		details.get("phases") == ["COMBAT"] and details.get("phase") == "CONCLAVE",
		"wrong_phase details: %s" % details
	)
	check(
		Presentation.error("wrong_phase", "en", details).contains("Combat"),
		"wrong_phase must name the phases"
	)
	details = _error(session, {"op": "choose_floor", "index": 0}, "wrong_phase")
	check(
		details.get("phases") == ["FLOOR_CHOICE"],
		"choose_floor works in the floor choice: %s" % details
	)
	details = _error(session, {"op": "consume", "kind": "comfort"}, "unknown_command")
	check(details.get("suggestion") == "use", "consume must suggest use: %s" % details)
	check(
		Presentation.error("unknown_command", "en", details).contains("help"),
		"unknown commands must point at help"
	)
	var grid: int = s.floors[0].buildable[0]
	details = _error(session, {"op": "place", "kind": "ranger", "cell": grid}, "invalid_attachment")
	var free := []
	for slot in range(s.floors[0].slots):
		if not s.floors[0].elements.any(
			func(element: Variant) -> bool: return element.cell == -1 - slot
		):
			free.append(-1 - slot)
	check(
		details.get("free_slots") == free and details.get("last_slot") == -s.floors[0].slots,
		"invalid_attachment must list the free slots: %s" % details
	)
	for language: String in LANGUAGES:
		var message := Presentation.error("invalid_attachment", language, details)
		check(
			message.contains("-1") and not message.to_lower().contains("atelier"),
			"%s invalid_attachment must point at the slot cells: %s" % [language, message]
		)
	details = _error(session, {"op": "place", "kind": "cannon", "cell": -1}, "invalid_tile")
	check(details.get("station") == false, "a weapon in a slot is an invalid tile: %s" % details)
	details = _error(session, {"op": "place", "kind": "wall", "cell": grid}, "no_element")
	var inventory: Dictionary = details.get("inventory", {})
	check(
		details.get("kind") == "wall" and inventory.has("cannon"),
		"no_element details: %s" % details
	)
	check(
		Presentation.error("no_element", "en", details).contains("Storage holds no wall"),
		"no_element must say which item is missing"
	)
	var station: int = (
		s.floors[0].elements.filter(func(element: Variant) -> bool: return element.cell < 0)[0].id
	)
	details = _error(session, {"op": "assign", "id": station, "kitten": 0}, "unmanned_type")
	var manned: Array = details.get("manned", [])
	check(manned.has("cannon"), "unmanned_type must list the crewed kinds: %s" % details)
	check(
		Presentation.error("unmanned_type", "en", details).contains("without crew"),
		"unmanned_type copy"
	)
	check(session.state_hash() == before, "refused commands must not change the run")
	s.fish = 100
	check(session.submit({"op": "buy", "index": 0}).error == "", "the first offer must sell")
	details = _error(session, {"op": "buy", "index": 0}, "invalid_offer")
	var available: Array = details.get("available", [0])
	check(
		details.get("reason") == "sold" and not available.has(0), "sold slot details: %s" % details
	)
	check(
		Presentation.error("invalid_offer", "en", details).contains("already bought"),
		"a sold slot must say so"
	)
	details = _error(session, {"op": "buy", "index": 40}, "invalid_offer")
	check(details.get("reason") == "out_of_range", "an out-of-range offer: %s" % details)
	details = _error(session, {"op": "claim", "index": 0}, "invalid_offer")
	check(details.get("list") == "reserved", "claim names the reserved list: %s" % details)


## Every event with a floor_number also carries the 0-based floor, and the copy shows both.
static func floor_numbers() -> void:
	var game := Run.new(42, Run.V1_RULES)
	var cannon := {
		"op": "place", "kind": "cannon", "cell": game.s.floors[0].buildable[0], "floor": 0
	}
	check(game.apply(cannon).is_empty(), "placing a cannon")
	var placed: Array = game.events.filter(
		func(event: Variant) -> bool: return event.code == "placed"
	)
	check(
		placed.size() == 1 and placed[0].fields.floor == 0 and placed[0].fields.floor_number == 1,
		"placed must carry floor 0 and floor_number 1"
	)
	for language: String in LANGUAGES:
		var placed_event: Event = placed[0]
		var message := Presentation.event_message(placed_event, language)
		check(
			message.contains("1") and message.contains("0") and not _unfilled(message),
			"%s placed copy: %s" % [language, message]
		)
	for code: String in ["placed", "upgrade", "assign", "relocate", "demolish", "boss_floor"]:
		var fields: Array = Presentation.Event.fields_of(code)
		check(fields.has("floor"), "%s must carry the floor index" % code)
	var finale := Scenario.at_wave(CombatData.V1_CHONKINATOR_WAVE, Run.V1_RULES)
	finale.s.lookout = 1
	finale = Scenario.reseat(finale)
	var finale_preview: Dictionary = finale.inspect().preview
	var route: Array = finale_preview.get("route", [])
	check(
		(
			route.size() == 1
			and route[0].floor == finale.s.floors.size() - 1
			and route[0].floor_number == route[0].floor + 1
		),
		"the boss route must use 0-based floors: %s" % [route]
	)


## Every enemy of every ruleset has capability copy, the crawler included.
static func capabilities() -> void:
	for rules: String in Rulesets.RULESETS:
		var ruleset := Ruleset.resolve(rules)
		for entry: Dictionary in ruleset.roster:
			for language: String in LANGUAGES:
				var entry_kind: String = entry.kind
				var copy := Presentation.capability_text(
					entry_kind, CombatData.capabilities(entry_kind, ruleset.mob_abilities), language
				)
				check(
					not copy.is_empty() and not _unfilled(copy),
					"%s %s %s capability: %s" % [rules, entry.kind, language, copy]
				)
	for kind: String in CombatData.ENEMIES:
		for language: String in LANGUAGES:
			var copy := Presentation.capability_text(
				kind, CombatData.capabilities(kind, true), language
			)
			check(not _unfilled(copy), "%s %s capability: %s" % [kind, language, copy])
	var debut := Scenario.at_wave(CombatData.V1_CRAWLER_DEBUT, Run.V1_RULES)
	debut.s.lookout = 2
	debut = Scenario.reseat(debut)
	var preview: Dictionary = Presentation.inspection(debut.inspect(), "en").preview
	var schedule: Array = preview.get("schedule", [{}])
	var first_spawn: Dictionary = schedule[0]
	var capabilities: Dictionary = preview.capabilities
	check(
		first_spawn.get("kind") == "crawler" and capabilities.has("crawler"),
		"the crawler's debut must describe it"
	)
	check(
		str(capabilities.get("crawler", "")).contains("comfort"),
		"the crawler's copy must say it drains comfort"
	)
	# Older saves hold one capability code per kind.
	check(
		(
			Presentation.capability_text("moth", "flying", "en")
			== Presentation.text("capability.flying", "en")
		),
		"a single saved code must still read"
	)


static func shop_prices_match_charges() -> void:
	# The shop lists what it charges, including the lane rules' dearer barricades.
	var run := Run.new(42, Run.V1_RULES)
	var session := Session.new(run)
	run.s.shop[0] = "wall"
	run.s.shop[1] = "gate"
	var view: Dictionary = session.inspect()
	var offers: Array = view.get("shop_offers", [])
	var seen := 0
	for offer: Dictionary in offers:
		var kind: String = offer.get("kind", "")
		if kind == "":
			continue
		seen += 1
		var shown: int = offer.get("price", -1)
		check(
			shown == run.ruleset.price(kind),
			"shop offer price for %s must equal the charge: %s" % [kind, offer]
		)
	check(seen >= 2, "the wall and the gate are on offer")
	check(run.ruleset.price("wall") > EconomyData.PRICES["wall"], "lane rules charge more")


static func invalid_arguments() -> void:
	# A missing, null or wrongly typed required argument is invalid_argument, whatever the op.
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	game.s.consumables.platform = 1
	game.s.consumables.relocate = 1
	var cases: Array = [
		[{"op": "place", "cell": 0}, "kind"],
		[{"op": "place", "kind": 5, "cell": 0}, "kind"],
		[{"op": "place", "kind": "", "cell": 0}, "kind"],
		[{"op": "place", "kind": "cannon"}, "cell"],
		[{"op": "place", "kind": "cannon", "cell": null}, "cell"],
		[{"op": "place", "kind": "cannon", "cell": true}, "cell"],
		[{"op": "place", "kind": "cannon", "cell": [1]}, "cell"],
		[{"op": "place", "kind": "cannon", "cell": {"x": 1}}, "cell"],
		[{"op": "place", "kind": "cannon", "cell": "7"}, "cell"],
		[{"op": "place", "kind": "cannon", "cell": 1.5}, "cell"],
		[{"op": "use"}, "kind"],
		[{"op": "use", "kind": null}, "kind"],
		[{"op": "use", "kind": "platform"}, "cell"],
		[{"op": "use", "kind": "platform", "cell": 2.5}, "cell"],
		[{"op": "relocate", "id": 1}, "cell"],
		[{"op": "demolish", "id": 1, "cell": "x"}, "cell"],
	]
	for entry: Array in cases:
		var sent: Dictionary = entry[0]
		var before := game.state_hash()
		var rows := game.journal.size()
		var feedback := {}
		var error := game.apply(sent, false, feedback)
		check(error == "invalid_argument", "%s gave %s" % [sent, error])
		var details: Dictionary = feedback.get("details", {})
		check(details.get("argument") == entry[1], "names the argument: %s" % [details])
		check(game.state_hash() == before and game.journal.size() == rows, "changed: %s" % [sent])
		for language: String in LANGUAGES:
			var message := Presentation.error(error, language, details)
			check(not message.contains("<null>") and not message.contains(".0"), message)
			check(message.contains(str(entry[1])), "says which argument: %s" % message)
	# A whole-valued float is still a cell.
	var whole := Economy.command(game.s, {"op": "place", "kind": "cannon", "cell": 7.0}, true)
	check(whole != "invalid_argument", "7.0 is a cell: %s" % whole)


static func unknown_arguments() -> void:
	# A name the command does not take is listed, in the order sent; the universal ones are not.
	var typed: Array[String] = Arguments.ignored(
		{"op": "place", "kind": "cannon", "cell": 5, "flor": 1}
	)
	check(typed == ["flor"], "a typed floor is listed: %s" % [typed])
	check(
		Arguments.ignored({"op": "place", "kind": "cannon", "cell": 5, "floor": 1}).is_empty(),
		"known"
	)
	check(Arguments.ignored({"op": "reroll", "detail": "full"}).is_empty(), "detail is universal")
	var several: Array[String] = Arguments.ignored({"op": "reroll", "b": 1, "a": 2})
	check(several == ["b", "a"], "in order sent: %s" % [several])
	check(Arguments.ignored({"op": "teleport", "x": 1}).is_empty(), "an unknown op is not listed")
	# The warning text exists in both languages and names the arguments.
	for language: String in LANGUAGES:
		var message := Presentation.text("warning.unknown_arguments", language, {"names": "flor"})
		check(message.contains("flor") and not message.contains("{"), message)
	# A non-finite or out-of-range number is invalid_argument with text that names it.
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	for value: Variant in [
		INF, -INF, NAN, 1e300, 9_007_199_254_740_993, -9_223_372_036_854_775_807
	]:
		var feedback := {}
		var before := game.state_hash()
		var error := game.apply({"op": "reroll", "floor": value}, false, feedback)
		check(error == "invalid_argument", "%s gave %s" % [value, error])
		var details: Dictionary = feedback.get("details", {})
		check(details.get("argument") == "floor", "names floor: %s" % [details])
		check(game.state_hash() == before and game.journal.is_empty(), "%s changed state" % value)
		for language: String in LANGUAGES:
			var message := Presentation.error(error, language, details)
			check(message.contains("floor") and not message.contains("{"), message)


static func inspection_notes() -> void:
	var session := Session.new(Run.new(42, Run.V1_RULES))
	var s := session.run.s
	s.fish = 100
	session.submit({"op": "buy", "index": 1})
	var view := Presentation.inspection(session.inspect(), "en")
	var offers: Array = view.shop_offers
	var sold_offer: Dictionary = offers[1]
	var sold_label: String = sold_offer.label
	check(
		(
			sold_offer.status == "sold"
			and sold_label.contains("sold")
			and view.shop_offers[0].status == "for_sale"
		),
		"a bought slot must read sold: %s" % [view.shop_offers]
	)
	var buff_remaining: Dictionary = view.buff_remaining
	var window_entries: Array = view.window_entries
	check(
		buff_remaining.get("power") == 0 and view.active_floor == 0,
		"buff_remaining and active_floor"
	)
	check(
		view.window_entries == Board.window_cells(s.floors[0]) and not window_entries.is_empty(),
		"window_entries"
	)
	# Flyers enter only by the listed window cells.
	var moths := Scenario.at_wave(CombatData.MOTH_DEBUT, Run.V1_RULES)
	moths.s.lookout = 2
	moths = Scenario.reseat(moths)
	var top_floor: FloorState = moths.s.floors.back()
	var windows := Board.window_cells(top_floor)
	for spawn: Dictionary in moths.inspect().preview.schedule:
		if CombatData.ENEMIES[spawn.kind].entries == "window":
			var entry: int = spawn.entry
			check(windows.has(entry), "moth entry %d must be a window entry" % spawn.entry)
	# Challenge stakes come from the definitions.
	var tower := Scenario.at_wave(12, Run.V1_RULES)
	var tower_session := Session.new(tower)
	var challenges: Dictionary = Presentation.inspection(tower_session.inspect(), "en").challenges
	check(
		(
			challenges.great_dustball.stakes.reward_fish == CombatData.DUSTBALL_REWARD_FISH
			and challenges.squirrel_kingpin.stakes.steals_fish == CombatData.KINGPIN_STEALS_FISH
			and challenges.moth_queen.stakes.hatch_every == CombatData.MOTH_QUEEN_HATCH_TICKS
		),
		"challenge stakes must come from the definitions: %s" % [challenges]
	)
	var kingpin: Dictionary = challenges.squirrel_kingpin
	var stakes_description: String = kingpin.stakes_description
	check(
		(
			stakes_description.contains("%d fish" % CombatData.KINGPIN_REWARD_FISH)
			and stakes_description.contains("steals up to %d" % CombatData.KINGPIN_STEALS_FISH)
		),
		"the Kingpin's stakes must state reward and theft"
	)
	# Scrap holds back an upgrade while fish is plentiful.
	tower.s.fish = 500
	tower.s.stock.scrap = 0
	var placed := {"op": "place", "kind": "cannon", "cell": tower.s.floors.back().pads[0]}
	tower.s.inventory["cannon"] = 1
	tower.apply(placed)
	for element: ElementState in tower.s.floors.back().elements:
		if element.kind == "cannon":
			element.level = 2
	var storage: Dictionary = Presentation.inspection(tower.inspect(), "en").storage
	var storage_upgrade: Dictionary = storage.get("upgrade", {})
	check(
		str(storage_upgrade.get("message", "")).contains("cardboard"),
		"a storage upgrade short of scrap must say where scrap comes from: %s" % [storage]
	)
	var all_quotes: Array = Presentation.inspection(tower.inspect(), "en").upgrade_quotes
	var quotes: Array = all_quotes.filter(
		func(quote: Dictionary) -> bool: return quote.limited_by == "scrap"
	)
	var quote_message := ""
	if not quotes.is_empty():
		quote_message = quotes[0].message
	check(
		(
			not quotes.is_empty()
			and quote_message.contains("Only scrap")
			and quote_message.contains("cardboard")
		),
		"an upgrade held back by scrap alone must say so: %s" % [quotes]
	)
	# Floor choices explain their fields and compare difficulty.
	var choice := Session.new(Scenario.at_wave(5, Run.V1_RULES))
	choice.run.s.phase = "FLOOR_CHOICE"
	for index in range(3):
		choice.run.s.choices.append(Board.generate(index + 7, 2))
	var guide: Dictionary = Presentation.inspection(choice.inspect(), "ro").floor_choice_guide
	var guide_options: Array = guide.options
	var first_option: Dictionary = guide_options[0]
	check(
		(
			guide_options.size() == 3
			and not _unfilled(guide.description)
			and not _unfilled(first_option.description)
		),
		"floor choices must be explained: %s" % [guide]
	)


## Every placeable kind a player can own has a description with the numbers of its definition.
static func item_descriptions() -> void:
	var session := Session.new(Run.new(42, Run.V1_RULES))
	session.run.s.inventory.merge(
		{
			"cannon": 1,
			"sling": 1,
			"ballista": 1,
			"wall": 1,
			"wrapper": 1,
			"mine": 1,
			"bouncer": 1,
			"lure": 1
		},
		true
	)
	for language: String in LANGUAGES:
		var info: Dictionary = Presentation.inspection(session.inspect(), language).item_info
		for kind: String in [
			"cannon",
			"sling",
			"ballista",
			"wall",
			"wrapper",
			"mine",
			"bouncer",
			"lure",
			"kitchen",
			"ranger"
		]:
			var item: Dictionary = info.get(kind, {})
			var item_description: String = item.get("description", "")
			check(
				not item_description.is_empty() and not _unfilled(item_description),
				"%s item_info lacks %s: %s" % [language, kind, item]
			)
	var en: Dictionary = Presentation.inspection(session.inspect(), "en").item_info
	var cannon: Dictionary = CombatData.WEAPONS.cannon
	var cannon_text: String = en.cannon.description
	check(
		(
			cannon_text.contains("%d damage" % cannon.damage)
			and cannon_text.contains("%d tiles" % cannon.range_tiles)
			and cannon_text.contains("%d ticks" % cannon.interval_ticks)
		),
		"the cannon text carries its numbers: %s" % [en.cannon]
	)
	var sling_text: String = en.sling.description
	var ballista_text: String = en.ballista.description
	check(
		(
			sling_text.contains("flyers")
			and ballista_text.contains("flyers")
			and cannon_text.contains("cannot hit flyers")
		),
		"weapons say whether they hit flyers"
	)
	check(
		(
			en.ballista.label == "yarn ballista"
			and en.ballista.kind == "ballista"
			and ballista_text.begins_with("Yarn ballista")
		),
		"the ballista's kind and label are linked: %s" % [en.ballista]
	)
	var wall_text: String = en.wall.description
	var wrapper_text: String = en.wrapper.description
	var mine_text: String = en.mine.description
	var bouncer_text: String = en.bouncer.description
	check(
		(
			wall_text.contains("cannot enter")
			and wrapper_text.contains("does not block")
			and mine_text.contains("%d damage" % 19)
			and bouncer_text.contains("held")
		),
		"trap and wall copy"
	)
	for language: String in LANGUAGES:
		var help := Presentation.help(session.help(), language)
		var help_concepts: Dictionary = help.concepts
		var placement: String = help_concepts.placement
		var glossary: String = help_concepts.glossary
		check(
			placement.length() > 0 and glossary.contains("production_due"),
			"%s help carries the placement and glossary notes" % language
		)
	var english_concepts: Dictionary = Presentation.help(session.help(), "en").concepts
	var english_placement: String = english_concepts.placement
	check(
		english_placement.contains("cannot move between floors"),
		"help says items cannot move between floors"
	)


## The first wave an enemy kind takes part in announces it, once, with its capabilities.
static func first_appearance() -> void:
	var game := Scenario.at_wave(CombatData.MOTH_DEBUT, Run.V1_RULES)
	game.apply({"op": "start_wave"})
	var debuts: Array = game.events.filter(
		func(event: Event) -> bool: return event.code == "enemy_debut"
	)
	var kinds: Array = debuts.map(func(event: Event) -> String: return event.fields.kind)
	var unique := {}
	for kind: String in kinds:
		unique[kind] = true
	check(
		kinds.has("moth") and unique.size() == kinds.size(),
		"the moth's first wave must announce it once: %s" % [kinds]
	)
	for language: String in LANGUAGES:
		for event: Event in debuts:
			var message := Presentation.event_message(event, language)
			check(
				not _unfilled(message) and message.length() > 30,
				"%s debut copy: %s" % [language, message]
			)
	var moth_events: Array = debuts.filter(
		func(event: Event) -> bool: return event.fields.kind == "moth"
	)
	var moth: Event = moth_events[0]
	check(
		Presentation.event_message(moth, "en").contains("window"),
		"the moth's debut names its capability"
	)
	# A later wave of the same run does not repeat a kind it has already fielded.
	var later := Scenario.at_wave(CombatData.MOTH_DEBUT + 1, Run.V1_RULES)
	later.apply({"op": "start_wave"})
	var again: Array = later.events.filter(
		func(event: Event) -> bool:
			return event.code == "enemy_debut" and event.fields.kind == "moth"
	)
	check(
		again.is_empty() == WavePlan._draw_kinds(later.s, CombatData.MOTH_DEBUT).has("moth"),
		"a kind seen before must not debut again"
	)


## The boss previews give the stamina numbers from the definitions.
static func boss_numbers() -> void:
	var finale := Scenario.at_wave(CombatData.V1_CHONKINATOR_WAVE, Run.V1_RULES)
	for language: String in LANGUAGES:
		var preview: Dictionary = Presentation.inspection(finale.inspect(), language).preview
		var mechanics: String = preview.mechanics
		check(
			(
				not _unfilled(mechanics)
				and mechanics.contains(str(CombatData.V1_CHONKINATOR_STAMINA))
				and mechanics.contains(str(CombatData.LASER_CHASE_STAMINA))
			),
			"%s Chonkinator's preview names his stamina and the laser: %s" % [language, mechanics]
		)
	var english_preview: Dictionary = Presentation.inspection(finale.inspect(), "en").preview
	var mechanics_view: Dictionary = english_preview.boss_mechanics
	var drains: Array = mechanics_view.drains
	var amounts := {}
	for drain: Dictionary in drains:
		amounts["%s:%s" % [drain.source, drain.get("kind", "")]] = drain.amount
	check(
		(
			amounts.get("structure_contact:wall") == 10
			and amounts.get("structure_contact:wrapper") == 20
			and amounts.get("structure_contact:mine") == 21
			and amounts.get("weapon_hit:cannon") == 9
			and amounts.get("nap_spot:") == CombatData.NAP_DRAIN
			and amounts.get("laser_pointer:") == CombatData.LASER_CHASE_STAMINA
			and mechanics_view.stamina == CombatData.V1_CHONKINATOR_STAMINA
			and mechanics_view.destroy_threshold == CombatData.BOSS_LOAD
		),
		"the preview lists each drain with its amount: %s" % [mechanics_view]
	)
	for drain: Dictionary in drains:
		var drain_description: String = drain.description
		check(not _unfilled(drain_description), "a boss drain reads whole: %s" % [drain])
	var vacuum := Scenario.at_wave(CombatData.V1_FINAL_WAVE, Run.V1_RULES)
	var vacuum_text: String = Presentation.inspection(vacuum.inspect(), "en").preview.mechanics
	check(
		vacuum_text.contains(str(CombatData.LANES_VACUUM_STAMINA)),
		"the Vacuum's preview names its stamina: %s" % vacuum_text
	)


## Round 4: what a blind player could not find or misread.
static func round4() -> void:
	_choice_fields()
	_flank_edges()
	_dustball_help()
	_boss_at_the_nap_spot()
	_recent_events()
	_consumable_descriptions()


## Each floor choice carries its shortest path, difficulty and the number the floor will have,
## in the short reply too, and "no change" is written out.
static func _choice_fields() -> void:
	for language: String in LANGUAGES:
		var choice := Session.new(Scenario.at_wave(5, Run.V1_RULES))
		choice.run.s.phase = "FLOOR_CHOICE"
		for index in range(3):
			choice.run.s.choices.append(Board.generate(index + 7, 2))
		var full := Presentation.inspection(choice.inspect(), language)
		var short := Compact.inspection(full, language)
		var choices: Array = short.choices
		check(choices.size() == 3, "%s the short reply keeps every choice" % language)
		for entry: Dictionary in choices:
			var layout: String = entry.layout
			check(
				(
					entry.has("shortest_path")
					and entry.has("difficulty")
					and entry.has("difficulty_label")
					and entry.get("floor_number") == 2
				),
				"%s a floor choice lists its path, difficulty and floor: %s" % [language, entry]
			)
			check(not layout.contains("±"), "%s no unexplained sign: %s" % [language, layout])
		check(short.has("floor_choice_guide"), "%s the guide stays in the short reply" % language)
		check(short.get("active_floor_number") == 1, "%s active_floor_number is set" % language)


## Flank entrances are on the west edge (column 0), and the help says so.
static func _flank_edges() -> void:
	for level in range(2, 6):
		for seed_value in range(1, 25):
			var floor := Board.generate(seed_value, level)
			for entry: int in floor.entries:
				check(entry % floor.width == 0, "entrance %d is not on the west edge" % entry)
	for language: String in LANGUAGES:
		var help := Guide.help(Run.new(42, Run.V1_RULES), "CONCLAVE", false)
		var concepts: Dictionary = Presentation.help(help, language).concepts
		for concept: String in ["cells", "floor_choice"]:
			var concept_text: String = concepts[concept]
			check(
				not concept_text.contains("north") and not concept_text.contains("nord"),
				"%s %s must not place flanks on the north or south edge" % [language, concept]
			)
			check(
				concept_text.contains("west") or concept_text.contains("vest"),
				"%s %s names the west edge" % [language, concept]
			)


## The command inspect shows for the Dustball is a command help lists.
static func _dustball_help() -> void:
	var game := Scenario.at_wave(6, Run.V1_RULES)
	var listed := _ops(Presentation.help(Guide.help(game, "CONCLAVE", false), "en"))
	check(listed.has("challenge_dustball"), "help lists challenge_dustball: %s" % [listed])


## A boss on the Nap Spot shows in the boss row and in the wave's history row.
static func _boss_at_the_nap_spot() -> void:
	var game := Scenario.at_wave(CombatData.V1_CHONKINATOR_WAVE, Run.V1_RULES)
	check(game.apply({"op": "start_wave"}) == "", "the boss wave starts")
	var seen_row := false
	for _step in range(400):
		if game.s.phase != "COMBAT":
			break
		var boss := game.s.combat.boss
		if boss != null and boss.occupying and not seen_row:
			seen_row = true
			var view: Dictionary = Presentation.inspection(game.inspect(), "en").combat
			var row: Dictionary = view.boss
			check(
				row.occupying == true and not row.has("progress") and row.has("status_label"),
				"an occupying boss row says so and drops the progress counter: %s" % [row]
			)
		if game.apply({"op": "step_ticks", "count": 50}) != "":
			break
	check(seen_row, "the boss reached the Nap Spot")
	var history: Array = Presentation.inspection(game.inspect(), "en").history
	var last: Dictionary = history.back()
	check(
		last.get("boss") == "reached_nap_spot" and last.has("boss_label"),
		"the wave's history row records the boss at the Nap Spot: %s" % [last]
	)


## inspect carries a bounded list of the latest events.
static func _recent_events() -> void:
	var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
	check(session.recent_events().is_empty(), "a new session has no recent events")
	check(session.submit({"op": "start_wave"}).error == "", "the wave starts")
	for _step in range(40):
		session.submit({"op": "step_ticks", "count": 25})
		session.take_events()
	var recent := session.recent_events()
	check(
		recent.size() <= Session.RECENT_LIMIT and not recent.is_empty(),
		"recent events are bounded: %d" % recent.size()
	)
	var rows := Presentation.recent_events(recent, "en")
	var first: Dictionary = rows[0]
	check(first.has("message") and not str(first.message).is_empty(), "each row has a message")


## Every consumable has an item_info entry with the numbers of its definition.
static func _consumable_descriptions() -> void:
	var session := Session.new(Run.new(42, Run.V1_RULES))
	var stock: Dictionary = session.inspect().consumables
	for language: String in LANGUAGES:
		var info: Dictionary = Presentation.inspection(session.inspect(), language).item_info
		for kind: String in stock:
			var entry: Dictionary = info.get(kind, {})
			var entry_text: String = entry.get("description", "")
			check(
				not entry_text.is_empty() and not _unfilled(entry_text),
				"%s item_info describes %s: %s" % [language, kind, entry]
			)
	var english: Dictionary = Presentation.inspection(session.inspect(), "en").item_info
	var power: Dictionary = english.power
	var power_text: String = power.description
	check(
		power_text.contains("%d extra damage" % CombatData.POWER_EXTRA_DAMAGE),
		"power names its bonus: %s" % power_text
	)


## Round 5: what a second blind pair could not find or misread.
static func round5() -> void:
	_untranslated_keys()
	_phase_list()
	_tick_terms()
	_boss_destruction_events()
	_delivery_and_shop_events()
	_budget_rule()
	_kind_labels()
	_choice_floor_index()
	_storage_and_occupancy()
	_action_prices()
	_refund_and_consumable_phases()


## Every string of a reply, however deep.
static func _strings(value: Variant, found: Array) -> void:
	if value is String:
		found.append(value)
	elif value is Dictionary:
		var dictionary: Dictionary = value
		for item: Variant in dictionary.values():
			_strings(item, found)
	elif value is Array:
		var list: Array = value
		for item: Variant in list:
			_strings(item, found)


## No help or inspect string is a copy key shown raw, such as consumable.relocate.name.
static func _untranslated_keys() -> void:
	var namespaces := RegEx.create_from_string(
		(
			"\\b(?:consumable|element|enemy|output|phase|specialist|boss|event|error|desc_item"
			+ "|state_[a-z_]+|clarity_[a-z_]+|recheck_[a-z_]+|compact_[a-z_]+|r[0-9]+_[a-z_]+)"
			+ "\\.[a-z0-9_.]*[a-z0-9_]\\b"
		)
	)
	var combat := Session.new(Scenario.at_wave(3, Run.V1_RULES))
	combat.submit({"op": "start_wave"})
	combat.submit({"op": "step_ticks", "count": 200})
	var sessions: Array = [
		Session.new(Run.new(42, Run.V1_RULES)),
		Session.new(Scenario.at_wave(10, Run.V1_RULES)),
		Session.new(Scenario.at_wave(11, Run.V1_RULES)),
		combat
	]
	var choosing := Scenario.at_wave(5, Run.V1_RULES)
	choosing.s.phase = "FLOOR_CHOICE"
	for index in range(3):
		choosing.s.choices.append(Board.generate(index + 7, 2))
	sessions.append(Session.new(choosing))
	for language: String in LANGUAGES:
		for session: Session in sessions:
			var found: Array = []
			_strings(Presentation.help(session.help(), language), found)
			_strings(Presentation.inspection(session.inspect(), language), found)
			for message: String in found:
				check(
					namespaces.search(message) == null,
					"%s reply shows a raw copy key: %s" % [language, message]
				)
	var romanian := Presentation.inspection(Run.new(42, Run.V1_RULES).inspect(), "ro")
	var info: Dictionary = romanian.item_info
	var relocate_info: Dictionary = info.relocate
	check(relocate_info.label == "relocare", "relocate has a Romanian label: %s" % [relocate_info])


## help names every phase the game can report, with a line each.
static func _phase_list() -> void:
	for language: String in LANGUAGES:
		var help := Presentation.help(Session.new(Run.new(42, Run.V1_RULES)).help(), language)
		var listed: Array = []
		var rows: Array = help.phases
		for row: Dictionary in rows:
			var description: String = row.description
			check(
				not description.is_empty() and not _unfilled(description),
				"%s phase %s has a description" % [language, row.phase]
			)
			listed.append(row.phase)
		for code: String in LocalizationTests.phases():
			check(listed.has(code), "%s help lists phase %s: %s" % [language, code, listed])
		var concepts: Dictionary = help.concepts
		var phases_note: String = concepts.phases
		var conclave := Presentation.phase_label("CONCLAVE", language)
		var preparation := Presentation.phase_label("PREPARATION", language)
		check(
			phases_note.contains(conclave) and phases_note.contains(preparation),
			"%s the phases note names the Conclave and the Preparation" % language
		)


## One word for ticks, another for path steps, in Romanian too.
static func _tick_terms() -> void:
	check(
		Presentation.text("log.tick", "ro") == "tact",
		"Romanian logs name ticks tact: %s" % Presentation.text("log.tick", "ro")
	)
	var catalog := Presentation.catalog()
	var twenty := catalog.format("{n:plural:count.ticks}", "ro", {"n": 20})
	var steps := catalog.format("{n:plural:count.steps}", "ro", {"n": 20})
	check(twenty.contains("tacți") and steps.contains("pași"), "%s / %s" % [twenty, steps])
	for language: String in LANGUAGES:
		var help := Presentation.help(Session.new(Run.new(42, Run.V1_RULES)).help(), language)
		var concepts: Dictionary = help.concepts
		var units: String = concepts.units
		check(
			units.contains("20") and (units.contains("tick") or units.contains("tact")),
			"%s the units note defines the tick: %s" % [language, units]
		)
	var romanian := Presentation.help(Session.new(Run.new(42, Run.V1_RULES)).help(), "ro")
	var romanian_concepts: Dictionary = romanian.concepts
	var consumables: String = romanian_concepts.consumables
	check(not consumables.contains("pași"), "Romanian consumables copy counts ticks as tacți")


## Every structure a boss destroys emits its own boss_destroyed and element_destroyed.
static func _boss_destruction_events() -> void:
	var game := Scenario.at_wave(CombatData.V1_CHONKINATOR_WAVE, Run.V1_RULES)
	check(game.apply({"op": "start_wave"}) == "", "the boss wave starts")
	var boss := game.s.combat.boss
	# V1 is told top-down: he walks the live (newest) level only.
	var live := game.s.floors.size() - 1
	var floor: FloorState = game.s.floors[live]
	var path: Array = boss.route[live].path
	var ids: Array = []
	for index in range(1, 4):
		var cell: int = path[index]
		var element := ElementState.new(900 + index, "mine", cell, -1)
		floor.elements.append(element)
		ids.append(element.id)
	var destroyed: Array = []
	var removed: Array = []
	for _step in range(60):
		if game.s.phase != "COMBAT":
			break
		game.apply({"op": "step_ticks", "count": 25})
		for event: Event in game.events:
			if event.code == "boss_destroyed":
				destroyed.append(event.fields.id)
			elif event.code == "element_destroyed":
				removed.append(event.fields.id)
	for id: int in ids:
		check(destroyed.has(id), "boss_destroyed names structure %d: %s" % [id, destroyed])
		check(removed.has(id), "element_destroyed names structure %d: %s" % [id, removed])
		for element in floor.elements:
			check(element.id != id, "destroyed structure %d is gone from its floor" % id)


## A delivery names its station, a reroll its cost and a station upgrade its new interval.
static func _delivery_and_shop_events() -> void:
	for language: String in LANGUAGES:
		for kind: String in ["recruit", "intel", "scrap", "power", "mine"]:
			var station := EconomyData.producer(kind)
			check(not station.is_empty(), "%s has a producing station" % kind)
			var event := Event.new("delivered", {"count": 1, "kind": kind, "station": station})
			var message := Presentation.event_message(event, language)
			check(
				(
					message.contains(Presentation.text_item(station, language))
					and message.contains(Presentation.text_item(kind, language))
				),
				"%s a delivery names the station and the item: %s" % [language, message]
			)
		var refresh := Event.new("shop_refreshed", {"price": EconomyData.REROLL_PRICE})
		check(
			Presentation.event_message(refresh, language).contains(str(EconomyData.REROLL_PRICE)),
			"%s a reroll names its cost" % language
		)
		var upgraded := Event.new(
			"production_upgraded", {"kind": "kitchen", "level": 2, "id": 0, "interval": 788}
		)
		check(
			Presentation.event_message(upgraded, language).contains("788"),
			"%s a station upgrade names its new interval" % language
		)
	var session := Session.new(Run.new(42, Run.V1_RULES))
	session.run.s.fish = 20
	check(session.submit({"op": "reroll"}).error == "", "the reroll works")
	var events: Array = session.take_events()
	var rerolls: Array = events.filter(
		func(row: Event) -> bool: return row.code == "shop_refreshed"
	)
	var price: int = rerolls[0].fields.price if rerolls.size() == 1 else -1
	check(price == EconomyData.REROLL_PRICE, "the reroll event carries its price: %s" % [rerolls])


## The preview explains how a budget grows and the fresh-floor share.
static func _budget_rule() -> void:
	for language: String in LANGUAGES:
		var regular := Presentation.inspection(
			Session.new(Scenario.at_wave(9, Run.V1_RULES)).inspect(), language
		)
		var fresh := Presentation.inspection(
			Session.new(Scenario.at_wave(11, Run.V1_RULES)).inspect(), language
		)
		var regular_preview: Dictionary = regular.preview
		var fresh_preview: Dictionary = fresh.preview
		var fresh_note: String = fresh_preview.get("budget_note", "")
		var growth := str(CombatData.WAVE_BUDGET_PER_WAVE)
		var first_share := str(CombatData.V1_FRESH_FLOOR_BUDGET_PERCENT)
		check(
			fresh_note.contains(growth) and fresh_note.contains(first_share),
			(
				"%s the budget note says how it grows and the fresh-floor share: %s"
				% [language, fresh_note]
			)
		)
		check(
			(
				fresh_preview.get("fresh_floor") == true
				and fresh_note.contains(str(fresh_preview.regular_budget))
			),
			(
				"%s the first wave on a new floor says its budget is a share: %s"
				% [language, fresh_note]
			)
		)
		check(
			regular_preview.get("fresh_floor") == false, "%s wave 9 is not a fresh floor" % language
		)
		var help := Presentation.help(Session.new(Run.new(42, Run.V1_RULES)).help(), language)
		var concepts: Dictionary = help.concepts
		var budget_concept: String = concepts.budget
		check(
			(
				budget_concept.contains(str(CombatData.V1_FRESH_FLOOR_BUDGET_PERCENT))
				and budget_concept.contains(str(CombatData.FRESH_FLOOR_RAMP_WAVES))
			),
			"%s help gives the fresh-floor share and its ramp" % language
		)
		var last_fresh := Presentation.inspection(
			(
				Session
				. new(Scenario.at_wave(11 + CombatData.FRESH_FLOOR_RAMP_WAVES, Run.V1_RULES))
				. inspect()
			),
			language
		)
		var last_preview: Dictionary = last_fresh.preview
		check(
			last_preview.get("fresh_floor") == false and last_preview.fresh_floor_percent == 100,
			"%s the wave that ends the rise is back at 100%%" % language
		)


## Enemy kinds carry their localized name next to the id.
static func _kind_labels() -> void:
	var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
	session.submit({"op": "start_wave"})
	var seen := false
	for _step in range(40):
		session.submit({"op": "step_ticks", "count": 20})
		var view: Dictionary = Presentation.inspection(session.inspect(), "ro").combat
		var enemies: Array = view.get("enemies", [])
		for enemy: Dictionary in enemies:
			seen = true
			var label: String = enemy.get("kind_label", "")
			check(
				not label.is_empty() and label != enemy.kind,
				"an enemy row carries its Romanian name: %s" % [enemy]
			)
		if seen:
			check(view.has("enemies_note"), "enemy rows come with a note on their keys")
			break
	check(seen, "an enemy was on the board")
	var scouted := Scenario.at_wave(3, Run.V1_RULES)
	scouted.s.lookout = 1
	scouted = Scenario.reseat(scouted)
	var preview: Dictionary = Presentation.inspection(Session.new(scouted).inspect(), "ro").preview
	var labels: Dictionary = preview.get("enemy_labels", {})
	var types: Array = preview.get("types", [])
	check(not types.is_empty(), "a scouted preview lists types")
	for kind: String in types:
		check(labels.has(kind) and labels[kind] != kind, "type %s has a name: %s" % [kind, labels])


## A floor choice carries the index its floor will have and explains its cell change.
static func _choice_floor_index() -> void:
	for language: String in LANGUAGES:
		var choice := Session.new(Scenario.at_wave(5, Run.V1_RULES))
		choice.run.s.phase = "FLOOR_CHOICE"
		for index in range(3):
			choice.run.s.choices.append(Board.generate(index + 7, 2))
		var full := Presentation.inspection(choice.inspect(), language)
		var short := Compact.inspection(full, language)
		var choices: Array = short.choices
		for entry: Dictionary in choices:
			check(
				entry.get("floor") == 1 and entry.get("floor_number") == 2,
				"%s a choice has its floor index and number: %s" % [language, entry]
			)
	var layout_text := Presentation.text(
		"compact_choice.summary",
		"en",
		{
			"width": 1,
			"height": 1,
			"floor_number": 1,
			"width_change": "+1",
			"height_change": "+1",
			"entries": 1,
			"flanks": 0,
			"buildable": 5,
			"buildable_change": "-6",
			"slots": 4
		}
	)
	check(
		layout_text.contains("-6 against floor 1"),
		"the cell change names its base: %s" % layout_text
	)


## Stored items with no cell, and which cells hold items.
static func _storage_and_occupancy() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	var floor: FloorState = game.s.floors.back()
	var next_id := 500
	for cell: int in floor.buildable:
		floor.elements.append(ElementState.new(next_id, "wrapper", cell, -1))
		next_id += 1
	game.s.inventory.mine = 3
	for language: String in LANGUAGES:
		var view := Presentation.inspection(Session.new(game).inspect(), language)
		var storage: Dictionary = view.storage
		var stuck: Array = storage.get("unplaceable", [])
		var mines: Array = stuck.filter(func(row: Dictionary) -> bool: return row.kind == "mine")
		check(not mines.is_empty(), "%s storage lists items with no cell: %s" % [language, stuck])
		if not mines.is_empty():
			var line: String = mines[0].description
			check(
				not _unfilled(line) and line.contains("3"), "%s describes it: %s" % [language, line]
			)
		var floors: Array = view.floors
		var top: Dictionary = floors.back()
		var occupied: Array = top.occupied_cells
		check(
			occupied.size() >= floor.buildable.size() and top.free_buildable_count == 0,
			"%s the floor lists its occupied cells: %s" % [language, occupied.size()]
		)
		var slot_text: String = top.station_slots_description
		check(slot_text.contains("-1"), "%s slots are tied to cells: %s" % [language, slot_text])
		var info: Dictionary = view.item_info
		var ranger_info: Dictionary = info.ranger
		var ranger_text: String = ranger_info.description
		check(ranger_text.contains("-1"), "%s the ranger names where it goes" % language)


## reroll and expand_storage carry their price in the action list.
static func _action_prices() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	var session := Session.new(game)
	var actions := Presentation.action_prices(game.actions(), session.inspect())
	var seen := {}
	for action: Dictionary in actions:
		seen[action.op] = action
	var reroll: Dictionary = seen.get("reroll", {})
	var cost: Dictionary = reroll.get("cost", {})
	check(cost.get("fish") == EconomyData.REROLL_PRICE, "reroll carries its cost: %s" % [reroll])
	var demolish: Dictionary = seen.get("demolish", {})
	var refunds: Dictionary = demolish.get("refund_fish", {})
	check(not refunds.is_empty(), "demolish entries state their refund: %s" % [demolish])
	if seen.has("expand_storage"):
		var expand: Dictionary = seen.expand_storage
		check(expand.has("cost"), "expand_storage carries its price: %s" % [expand])


## Demolish says what it refunds, and every consumable says where it works.
static func _refund_and_consumable_phases() -> void:
	for language: String in LANGUAGES:
		var session := Session.new(Run.new(42, Run.V1_RULES))
		var help := Presentation.help(session.help(), language)
		var commands: Array = help.commands
		var demolish := _help_command(commands, "demolish")
		var description: String = demolish.description
		check(
			description.contains("refund_scrap") and description.contains("v0.1"),
			"%s demolish says upgrades and scrap are refunded: %s" % [language, description]
		)
		var info: Dictionary = Presentation.inspection(session.inspect(), language).item_info
		var stock: Dictionary = session.inspect().consumables
		for kind: String in stock:
			var entry: Dictionary = info.get(kind, {})
			var works_in: Array = entry.get("works_in", [])
			check(
				not works_in.is_empty(), "%s %s says where it works: %s" % [language, kind, entry]
			)
	var english: Dictionary = (
		Presentation.inspection(Session.new(Run.new(42, Run.V1_RULES)).inspect(), "en").item_info
	)
	var tamago: Dictionary = english.tamago
	check(tamago.works_in == ["Combat"], "tamago works in combat only: %s" % [tamago])


## Round 6: events that state their facts, notes that define what a field counts, and floor
## choices that can be told apart.
static func round6() -> void:
	_storage_capacity()
	_boss_start()
	_used_effect()
	_reroll_repeats()
	_crew_summary()
	_unplaceable_reasons()
	_arrival_events()
	_choice_layouts()
	_lookout_note()
	_notes_defined()


## The quote of a storage upgrade is what it adds, and the production milestone announces its
## own slots, so the capacity a player reads is the sum of both.
static func _storage_capacity() -> void:
	var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
	session.run.s.stock.scrap = 20
	var before: int = session.inspect().capacity
	var quote: Dictionary = session.inspect().storage.upgrade
	check(session.submit({"op": "expand_storage"}).error == "", "the storage upgrade works")
	var after: int = session.inspect().capacity
	check(
		after - before == quote.slots, "an upgrade adds the slots it quoted: %d" % [after - before]
	)
	var milestone := Event.new(
		"storage_expanded", {"slots": EconomyData.STORAGE_MILESTONE_SLOTS, "capacity": after + 3}
	)
	for language: String in LANGUAGES:
		var message := Presentation.event_message(milestone, language)
		check(
			message.contains(str(after + 3)) and message.contains("3"),
			"%s the milestone names its slots and the capacity: %s" % [language, message]
		)


## A boss wave announces the boss and its stamina when it starts, and the boss row starts at that
## stamina; hp read later is lower because the boss has taken hits.
static func _boss_start() -> void:
	var game := Scenario.at_wave(10, Run.V1_RULES)
	var stamina: int = game.preview.stamina
	check(game.apply({"op": "start_wave"}) == "", "the boss wave starts")
	var parts := EventTests.of(game.events, "boss_takes_part")
	check(parts.size() == 1, "the wave start reports the boss: %s" % [parts])
	if parts.size() == 1:
		var part: Event = parts[0]
		check(part.fields.stamina == stamina, "it carries the preview's stamina")
		for language: String in LANGUAGES:
			var message := Presentation.event_message(part, language)
			check(
				message.contains("Chonkinator") and message.contains(str(stamina)),
				"%s it names the boss and its stamina: %s" % [language, message]
			)
	var boss: Dictionary = game.inspect().combat.boss
	check(boss.hp == stamina, "the boss row starts at the preview's stamina: %s" % [boss.hp])
	var violations := EventTests.schema_errors(game.events)
	check(violations.is_empty(), "the start events match the schema: %s" % [violations])
	var plain := Scenario.at_wave(3, Run.V1_RULES)
	plain.apply({"op": "start_wave"})
	check(EventTests.of(plain.events, "boss_takes_part").is_empty(), "a regular wave has none")
	for language: String in LANGUAGES:
		var view := Presentation.inspection(Session.new(game).inspect(), language)
		var row: Dictionary = view.combat.boss
		check(not str(row.get("hp_note", "")).is_empty(), "%s the boss hp is defined" % language)


## Using a consumable states its effect and when it ends.
static func _used_effect() -> void:
	for language: String in LANGUAGES:
		var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
		session.run.s.consumables.power = 1
		session.submit({"op": "start_wave"})
		session.take_events()
		check(session.submit({"op": "use", "kind": "power"}).error == "", "power is used")
		var rows := EventTests.of(session.take_events(), "used")
		check(rows.size() == 1, "one used event")
		if rows.size() != 1:
			return
		var used: Event = rows[0]
		var until: int = used.fields.until
		check(
			until > used.tick, "the event carries the tick the effect ends on: %s" % [used.fields]
		)
		var message := Presentation.event_message(used, language)
		check(
			message.contains(str(CombatData.POWER_EXTRA_DAMAGE)) and message.contains(str(until)),
			"%s the message names the effect and its end: %s" % [language, message]
		)
		check(Presentation.event_args(used) == ["power"], "the positional args keep their shape")


## A reroll says how many offers repeat the kind that was in the same slot.
static func _reroll_repeats() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	game.s.fish = 60
	var most := 0
	for _attempt in range(12):
		var before: Array[String] = game.s.shop.duplicate()
		game.events.clear()
		check(game.apply({"op": "reroll"}) == "", "the reroll works")
		var rows := EventTests.of(game.events, "shop_refreshed")
		var expected := 0
		for index in range(before.size()):
			if before[index] == game.s.shop[index]:
				expected += 1
		var refreshed: Event = rows[0]
		check(
			refreshed.fields.unchanged == expected,
			"the reroll counts the repeats: %s vs %d" % [refreshed.fields, expected]
		)
		most = maxi(most, expected)
	check(most >= 1, "a reroll can repeat a kind in its slot: the first slot draws from two kinds")
	var event := Event.new("shop_refreshed", {"price": 3, "unchanged": 2})
	for language: String in LANGUAGES:
		check(
			Presentation.event_message(event, language).contains("2"),
			"%s the reroll message names the repeats" % language
		)


## The inspection counts the kittens that have a post, have none, or are injured.
static func _crew_summary() -> void:
	var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
	var view := session.inspect()
	var crew: Dictionary = view.crew_summary
	var kittens: Array = view.kittens
	check(
		crew.kittens == kittens.size() and crew.kittens == crew.at_posts + crew.idle + crew.injured,
		"the crew summary adds up: %s" % [crew]
	)


## A stored item with no cell says why: station slots all used, no free cell, or a route.
static func _unplaceable_reasons() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	var floor: FloorState = game.s.floors.back()
	var next_id := 500
	for cell: int in floor.buildable:
		floor.elements.append(ElementState.new(next_id, "wrapper", cell, -1))
		next_id += 1
	for slot in range(floor.slots):
		floor.elements.append(ElementState.new(next_id, "kitchen", -1 - slot, -1))
		next_id += 1
	game.s.inventory.mine = 1
	game.s.inventory.ranger = 1
	for language: String in LANGUAGES:
		var view := Presentation.inspection(Session.new(game).inspect(), language)
		var storage: Dictionary = view.storage
		var stuck: Array = storage.get("unplaceable", [])
		var reasons := {}
		for row: Dictionary in stuck:
			reasons[row.kind] = row
		check(reasons.has("ranger") and reasons.has("mine"), "both kinds are listed: %s" % [stuck])
		if not (reasons.has("ranger") and reasons.has("mine")):
			return
		var ranger: Dictionary = reasons.ranger
		var mine: Dictionary = reasons.mine
		check(ranger.reason == "station_slots_full", "a station reports full slots: %s" % [ranger])
		check(mine.reason == "no_free_cell", "a mine reports no free cell: %s" % [mine])
		var line: String = ranger.description
		check(
			line.contains(str(floor.slots)) and not _unfilled(line),
			"%s the station line names the slots: %s" % [language, line]
		)


## Every enemy that reaches the Nap Spot reports one event with its kind and id, flyers and
## thieves included, so the wave's leak count is the sum of those events.
static func _arrival_events() -> void:
	for wave: int in [5, 6, 9]:
		var game := Scenario.at_wave(wave, Run.V1_RULES)
		game.apply({"op": "start_wave"})
		var reports := 0
		var leaks := -1
		for _step in range(400):
			if game.s.phase != "COMBAT":
				break
			game.apply({"op": "step_ticks", "count": 50})
		for event: Event in game.events:
			if event.code in ["enemy_arrived", "fish_stolen", "enemy_settled"]:
				reports += 1
				check(
					event.fields.has("id") and event.fields.has("kind"),
					"an arrival names its enemy"
				)
			if event.code == "wave_ended":
				leaks = event.fields.leaks
		check(
			leaks == reports, "wave %d: %d arrivals reported for %d leaks" % [wave, reports, leaks]
		)


## Floor choices that look alike in their summary still show how they differ.
static func _choice_layouts() -> void:
	# Generated floors (the lane rules' layouts always differ in their summary).
	var game := Run.new(2073968356, Run.ENDURANCE_RULES)
	for _step in range(2000):
		if game.s.phase == "FLOOR_CHOICE" or game.s.phase in ["VICTORY", "FAILURE"]:
			break
		game.apply(Strategy.next(game.inspect()))
	check(game.s.phase == "FLOOR_CHOICE", "the run reached a floor choice: %s" % game.s.phase)
	if game.s.phase != "FLOOR_CHOICE":
		return
	var snapshot := game.inspect()
	var short := Compact.inspection(Presentation.inspection(snapshot, "en"), "en")
	var rows: Array = short.choices
	var alike: Array = []
	for row: Dictionary in rows:
		if row.get("same_summary", false):
			alike.append(row)
	check(alike.size() >= 2, "choices with the same summary are marked: %s" % [rows])
	if alike.size() >= 2:
		var first: Dictionary = alike[0]
		var second: Dictionary = alike[1]
		check(
			first.buildable_ranges != second.buildable_ranges,
			"alike choices differ in their buildable ranges"
		)
	var cells: Array = []
	var whole := game.inspect()
	var layouts: Array = whole.choices
	for layout: Dictionary in layouts:
		cells.append(layout.buildable)
	for index in range(cells.size()):
		for other in range(index + 1, cells.size()):
			check(cells[index] != cells[other], "no two choices are the same layout")


## The preview says what each lookout level shows and where a kind's debut is announced.
static func _lookout_note() -> void:
	for language: String in LANGUAGES:
		var view := Presentation.inspection(
			Session.new(Scenario.at_wave(3, Run.V1_RULES)).inspect(), language
		)
		var note: String = view.preview.lookout_note
		check(
			note.contains("enemy_debut") and not _unfilled(note),
			"%s the preview says where debuts are announced: %s" % [language, note]
		)


## Notes that define a term in the help and inspect copy.
static func _notes_defined() -> void:
	for language: String in LANGUAGES:
		var help := Presentation.help(Session.new(Run.new(42, Run.V1_RULES)).help(), language)
		var concepts: Dictionary = help.concepts
		var arrivals: String = concepts.arrivals
		for code: String in ["enemy_arrived", "enemy_settled", "fish_stolen"]:
			check(arrivals.contains(code), "%s the arrivals note names %s" % [language, code])
		var stations: String = concepts.stations
		check(
			(
				stations.contains(str(EconomyData.STATION_UPGRADE_EVERY))
				and stations.contains("production_upgraded")
			),
			"%s the stations note says when stations level up: %s" % [language, stations]
		)
		var boss: String = concepts.boss
		check(not boss.contains("base cost"), "the boss note does not call resistance a cost")
		var threshold := Presentation.text("r4_boss.threshold", language, {"load": 9})
		check(
			threshold.contains("9") and not threshold.contains("base cost"),
			"%s the threshold names a resistance: %s" % [language, threshold]
		)
	var english := Presentation.help(Session.new(Run.new(42, Run.V1_RULES)).help(), "en")
	var english_concepts: Dictionary = english.concepts
	var cells: String = english_concepts.cells
	check(cells.contains("top row"), "the cells note says edge rows are walkable")


## Gaps the archived playtests reported and that stayed open: a refused cell says what it is, the
## low-comfort warning names its consumable, and a boss carries its own name.
static func playtest_findings() -> void:
	var session := Session.new(Run.new(42, Run.V1_RULES))
	var floor: FloorState = session.run.s.floors[0]
	var plain := -1
	for cell in range(floor.width * floor.height):
		if (
			not floor.lanes.has(cell)
			and not floor.pads.has(cell)
			and Board.cell_kind(floor, cell) == "plain"
		):
			plain = cell
			break
	var cases := {
		"entrance": [floor.entries[0], "an entrance"],
		"nap_spot": [floor.goal, "the Nap Spot"],
		"lot": [floor.lots[0], "station lot"],
		"plain": [plain, "plain floor"],
		"off_board": [floor.width * floor.height, "off the board"],
	}
	for kind: String in cases:
		var cell: int = cases[kind][0]
		var phrase: String = cases[kind][1]
		var details := _error(
			session, {"op": "place", "kind": "cannon", "cell": cell}, "invalid_tile"
		)
		check(details.get("cell_kind") == kind, "cell %d is %s: %s" % [cell, kind, details])
		check(
			Presentation.error("invalid_tile", "en", details).contains(phrase),
			(
				"invalid_tile on %s names it: %s"
				% [kind, Presentation.error("invalid_tile", "en", details)]
			)
		)
		var ro := Presentation.error("invalid_tile", "ro", details)
		check(
			not ro.contains("{") and not ro.contains("clarity_"),
			"ro invalid_tile %s: %s" % [kind, ro]
		)
	var low := Event.new(
		"comfort_low", {"comfort": 30, "threshold": 40, "item": "comfort", "stock": 0}
	)
	for language: String in LANGUAGES:
		var named := Presentation.text_item("comfort", language)
		check(
			Presentation.event_message(low, language).contains(named),
			(
				"%s low-comfort warning names %s: %s"
				% [language, named, Presentation.event_message(low, language)]
			)
		)
	var none := Event.new("comfort_low", {"comfort": 30, "threshold": 40, "item": "", "stock": 0})
	check(
		(
			Presentation.event_message(none, "en")
			== "Comfort is down to 30. This campaign has no consumable that restores it."
		),
		(
			"a campaign without a comfort consumable says so: %s"
			% Presentation.event_message(none, "en")
		)
	)
	check(
		Presentation.text_body("boss", "en") == "Chonkinator",
		"a boss body kind has its own name, not its kind: %s" % Presentation.text_body("boss", "en")
	)
	check(
		Presentation.text_body("vacuum", "en") == "Vacuum",
		"the Vacuum is named: %s" % Presentation.text_body("vacuum", "en")
	)


## A refused cell that is taken says what holds it, and a clock command between waves says that
## nothing moves there.
static func playtest_findings_refusals() -> void:
	var session := Session.new(Run.new(42, Run.V1_RULES))
	var floor: FloorState = session.run.s.floors[0]
	session.run.s.inventory["cannon"] = 2
	var pad: int = floor.pads[0]
	var placed := session.submit({"op": "place", "kind": "cannon", "cell": pad})
	var placed_error: String = placed.error
	check(placed_error.is_empty(), "a cannon fits a pad: %s" % placed_error)
	var details := _error(session, {"op": "place", "kind": "cannon", "cell": pad}, "occupied")
	check(
		details.get("holder_kind") == "cannon" and details.get("cell") == pad,
		"occupied names its holder: %s" % details
	)
	for language: String in LANGUAGES:
		var message := Presentation.error("occupied", language, details)
		check(
			message.contains(str(details.get("holder_id"))) and not message.contains("{"),
			"%s occupied says what holds the cell: %s" % [language, message]
		)
	details = _error(session, {"op": "pause"}, "wrong_phase")
	for language: String in LANGUAGES:
		var message := Presentation.error("wrong_phase", language, details)
		check(
			message.contains("start_wave"),
			"%s pause between waves says why: %s" % [language, message]
		)
	details = _error(session, {"op": "use", "kind": "power"}, "wrong_phase")
	check(
		not Presentation.error("wrong_phase", "en", details).contains("nothing moves"),
		"the clock note is only for clock commands"
	)


## A weapon with no free kitten says where kittens come from.
static func playtest_findings_crew() -> void:
	var crewless := Event.new(
		"placed_without_crew",
		{"kind": "cannon", "floor_number": 1, "id": 8, "floor": 0, "idle_kittens": 0}
	)
	var unmanned := Event.new(
		"weapons_unmanned",
		{"floor": 0, "floor_number": 1, "ids": [8], "idle_kittens": 0, "dormant_crew": 0}
	)
	for event: Event in [crewless, unmanned]:
		for language: String in LANGUAGES:
			var message := Presentation.event_message(event, language)
			check(
				message.contains("assign") and message.to_lower().contains("academ"),
				"%s %s names the academy and assign: %s" % [event.code, language, message]
			)


## A boss resting on the Nap Spot adds how long comfort lasts at its drain, in seconds, and the
## number follows comfort.
static func boss_nap_countdown() -> void:
	var game := Scenario.at_wave(10, Run.V1_RULES, 618915089)
	var session := Session.new(Scenario.reseat(game))
	session.submit({"op": "start_wave"})
	session.submit({"op": "step_ticks", "count": 5})
	var nap: Dictionary = ActorData.ACTORS.chonkinator.nap
	var body: Variant = game.s.combat.bosses[0]
	check(
		_nap_alert(session).get("comfort_lasts_ticks", -1) == -1, "a climbing boss has no countdown"
	)
	body.occupying = true
	body.hp = 1000
	var previous := 0
	for comfort: int in [100, 60, 30]:
		game.s.comfort = comfort
		var alert := _nap_alert(session)
		var ticks: int = alert.get("comfort_lasts_ticks", -1)
		var drain: int = nap.drain
		var interval: int = nap.interval
		var expected := ceili(float(comfort) / drain) * interval
		check(ticks == expected, "comfort %d lasts %d ticks, got %d" % [comfort, expected, ticks])
		if previous != 0:
			check(
				ticks < previous, "the countdown falls with comfort: %d then %d" % [previous, ticks]
			)
		previous = ticks
		for language: String in LANGUAGES:
			var rows: Array = Presentation.inspection(session.inspect(), language).alerts
			var message := ""
			for row: Dictionary in rows:
				if row.code == "boss_on_board":
					message = row.message
			var seconds := roundi(float(ticks) / Session.TICKS_PER_SECOND)
			check(
				message.contains(str(seconds)) and not message.contains("{"),
				"%s the alert says about %d seconds: %s" % [language, seconds, message]
			)
	body.hp = nap.drain
	check(
		not _nap_alert(session).has("comfort_lasts_ticks"), "no countdown when stamina ends first"
	)


static func _nap_alert(session: Session) -> Dictionary:
	for alert: Dictionary in session.inspect().alerts:
		if alert.code == "boss_on_board":
			return alert
	return {}
