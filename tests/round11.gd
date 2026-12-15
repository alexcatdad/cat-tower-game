extends RefCounted
## Round 11 clarity: English text names no Romanian words, ids have display names, a sold shop
## slot names no kind, results name the fish left, a destroyed structure names its floor, the
## wave reward is explained, storage capacity is broken down, the shop's draw rule is numeric
## and the structures on a boss's route are listed.

const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const Event = preload("res://sim/event.gd")
const Presentation = preload("res://tools/presentation.gd")
const Translations = preload("res://tools/translations.gd")
const Scenario = preload("res://tests/scenario.gd")
const Combat = preload("res://sim/combat.gd")
const ClimbSection = preload("res://sim/state/climb_section.gd")
const EconomyData = preload("res://definitions/economy.gd")
const CombatData = preload("res://definitions/combat.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const LANGUAGES := ["en", "ro"]
## Words that belong to the Romanian column only.
const ROMANIAN_ONLY := [
	"tact", "Cercetare", "energie", "locuri exterioare", "traseu adaptiv", "culcuș", "armură"
]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round11: " + message)


static func run() -> Array:
	failures = []
	english_names_no_romanian()
	labels_and_notes()
	sold_slot_has_no_kind()
	event_texts()
	results_and_storage()
	boss_route_structures()
	return failures


## No English row, and none of the help text, contains a Romanian-only word.
static func english_names_no_romanian() -> void:
	for path: String in Presentation.LAYERS:
		var parsed := Translations.read_csv(path)
		var messages: Dictionary = parsed.messages
		var english: Dictionary = messages.get("en", {})
		for key: String in english:
			var message: String = english[key]
			for word: String in ROMANIAN_ONLY:
				check(not _has_word(message, word), "en %s names %s: %s" % [key, word, message])
			check(not message.contains("Romanian"), "en %s mentions Romanian: %s" % [key, message])
	var game := Run.new(1357133559, Run.V1_RULES)
	var session := Session.new(game)
	var full := Presentation.help_reply(session.help(), "en", "", true)
	var text := JSON.stringify(full)
	for word: String in ROMANIAN_ONLY:
		check(not _has_word(text, word), "en help names %s" % word)


## Whether text holds word as a whole word, ignoring case ("contact" does not hold "tact").
static func _has_word(text: String, word: String) -> bool:
	var pattern := RegEx.create_from_string("(?i)\\b" + word + "\\b")
	return pattern.search(text) != null


static func labels_and_notes() -> void:
	for language: String in LANGUAGES:
		var session := Session.new(Run.new(1357133559, Run.V1_RULES))
		var view := Presentation.inspection(session.inspect(), language)
		var labels: Dictionary = view.get("labels", {})
		var enemies: Dictionary = labels.get("enemies", {})
		check(
			enemies.get("dust_mote") == Presentation.text("enemy.dust_mote.name", language),
			"%s labels name the dust mote: %s" % [language, enemies]
		)
		var shop_rule: Dictionary = view.get("shop_rule", {})
		check(
			shop_rule.get("other_slots") == 3 and shop_rule.get("other_pool_size", 0) > 3,
			"%s the shop draw rule is numeric: %s" % [language, shop_rule]
		)


static func sold_slot_has_no_kind() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 1357133559)
	game.s.fish = 100
	game = Scenario.reseat(game)
	var session := Session.new(game)
	var bought := session.submit({"op": "buy", "index": 1})
	check(bought.error == "", "a shop offer is bought: %s" % [bought])
	var offers: Array = session.inspect().shop_offers
	var sold: Dictionary = offers[1]
	check(sold.status == "sold" and not sold.has("kind"), "a sold slot names no kind: %s" % [sold])


static func event_texts() -> void:
	for language: String in LANGUAGES:
		var destroyed := Event.new(
			"boss_destroyed", {"kind": "mine", "cell": 4, "id": 7, "floor": 1, "floor_number": 2}
		)
		var message := Presentation.event_message(destroyed, language)
		check(
			message.contains("2") and message.contains("1)"),
			"%s names the floor: %s" % [language, message]
		)
		var earned := Event.new(
			"wave_earned", {"wave": 10, "fish": 6, "kills": 1, "no_arrival_bonus": 2}
		)
		var reward := Presentation.event_message(earned, language)
		check(
			reward.contains("3") and reward.contains("2"),
			"%s explains the reward: %s" % [language, reward]
		)


static func results_and_storage() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 1357133559)
	game.s.fish = 200
	game.s.stock.scrap = 20
	game.s.inventory = {"cannon": 1}
	game = Scenario.reseat(game)
	var session := Session.new(game)
	var placed := session.submit(
		{"op": "place", "kind": "cannon", "cell": game.s.floors.back().buildable[0]}
	)
	check(placed.error == "", "a cannon is placed: %s" % [placed])
	var ids: Array = []
	for element: ElementState in game.s.floors.back().elements:
		if element.kind == "cannon":
			ids.append(element.id)
	var upgraded := session.submit({"op": "upgrade", "id": ids[0]})
	var result: Dictionary = upgraded.result
	check(
		(
			upgraded.error == ""
			and result.get("fish_left") == game.s.fish
			and result.get("scrap_left") == game.s.stock.scrap
			and result.has("fish_spent")
		),
		"an upgrade names the fish and scrap left: %s" % [upgraded]
	)
	var storage: Dictionary = session.inspect().storage
	check(
		(
			EconomyData.INITIAL_CAPACITY + storage.expansion_slots + storage.milestone_slots
			== storage.capacity
		),
		"capacity is the sum of its sources: %s" % [storage]
	)
	var upgrade: Dictionary = storage.get("upgrade", {})
	check(
		upgrade.get("purchases_left") == upgrade.get("remaining"), "purchases_left: %s" % [upgrade]
	)


static func boss_route_structures() -> void:
	# The standard campaign's boss climbs the first floor too; V1's walks the newest only.
	var game := Scenario.at_wave(CombatData.FINAL_WAVE, Run.RULES)
	game.s.lookout = 1
	game = Scenario.reseat(game)
	var sections: Array = Combat.climb(game.s)
	var section: ClimbSection = sections[0]
	var cell: int = section.path[1]
	game.s.floors[0].elements.append(ElementState.new(901, "mine", cell, -1))
	game = Scenario.reseat(game)
	for language: String in LANGUAGES:
		var view := Presentation.inspection(Session.new(game).inspect(), language)
		var preview: Dictionary = view.preview
		var on_route: Array = preview.get("route_structures", [])
		var found := false
		for row: Dictionary in on_route:
			var structures: Array = row.structures
			for structure: Dictionary in structures:
				if structure.id == 901:
					found = row.floor == 0 and structure.has("resistance")
		check(found, "%s the route lists the mine on its path: %s" % [language, on_route])
		check(preview.has("route_structures_note"), "%s the route list has a note" % language)
