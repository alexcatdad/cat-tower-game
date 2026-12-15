extends RefCounted
## The consumable stock cap: overflow becomes fish where the ruleset has consumable_cap, and
## the v0.1 rules keep every unit.

const Run = preload("res://sim/run.gd")
const Combat = preload("res://sim/combat.gd")
const Economy = preload("res://sim/economy.gd")
const ConsumableCap = preload("res://sim/consumable_cap.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Presentation = preload("res://tools/presentation.gd")
const Scenario = preload("res://tests/scenario.gd")
const Events = preload("res://tests/events.gd")
const Event = preload("res://sim/event.gd")

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("ConsumableCap: " + message)


static func run() -> Array:
	failures = []
	constants()
	overflow_becomes_fish()
	kinds_are_capped_separately()
	legacy_keeps_every_unit()
	shop_refuses_at_the_cap()
	inspect_and_text()
	return failures


## A game on wave 3 holding `held` of a consumable, with `count` more waiting in the next delivery.
static func _delivering(rules: String, kind: String, held: int, count: int) -> Run:
	var game := Scenario.at_wave(3, rules)
	game.s.consumables[kind] = held
	Combat.prepare(game.s, {})
	game.s.pending.clear()
	game.s.pending[kind] = count
	game.s.settled_wave = 0
	game.s.events.clear()
	return game


static func _earned(game: Run) -> int:
	var total := 0
	for event: Event in Events.of(game.s.events, "wave_earned"):
		var fish: int = event.fields.fish
		total += fish
	return total


static func constants() -> void:
	check(EconomyData.CONSUMABLE_CAP == 10, "the cap is 10")
	check(EconomyData.CONSUMABLE_OVERFLOW_FISH == 1, "a spare unit is worth 1 fish")
	check(Run.V1_RULES != Run.LEGACY_RULES, "two rulesets compared")
	check(Run.new(1, Run.V1_RULES).ruleset.consumable_cap, "V1 caps stocks")
	check(not Run.new(1, Run.LEGACY_RULES).ruleset.consumable_cap, "LEGACY does not cap stocks")


static func overflow_becomes_fish() -> void:
	var cap := EconomyData.CONSUMABLE_CAP
	var game := _delivering(Run.V1_RULES, "power", cap - 1, 3)
	var fish_before: int = game.s.fish
	Economy.settle(game.s)
	var earned := _earned(game)
	var overflow: Array = Events.of(game.s.events, "stock_overflow")
	check(
		game.s.consumables.power == cap, "the stock stops at the cap: %d" % game.s.consumables.power
	)
	check(overflow.size() == 1, "one stock_overflow event")
	if overflow.size() == 1:
		var fields: Dictionary = overflow[0].fields
		check(fields.kind == "power" and fields.units == 2, "two units did not fit: %s" % [fields])
		check(
			fields.fish == 2 * EconomyData.CONSUMABLE_OVERFLOW_FISH,
			"1 fish per unit: %s" % [fields]
		)
	check(game.s.fish == fish_before + earned + 2, "the two units paid 2 fish")
	check(Events.schema_errors(game.s.events).is_empty(), "events match their schema")
	# A stock already at the cap turns the whole delivery into fish.
	var full := _delivering(Run.V1_RULES, "slow", cap, 4)
	var full_before: int = full.s.fish
	Economy.settle(full.s)
	var full_earned := _earned(full)
	check(full.s.consumables.slow == cap, "a full stock stays at the cap")
	check(full.s.fish == full_before + full_earned + 4, "four units paid 4 fish")
	# Under the cap nothing converts.
	var room := _delivering(Run.V1_RULES, "power", 2, 3)
	Economy.settle(room.s)
	check(room.s.consumables.power == 5, "room under the cap keeps every unit")
	check(Events.of(room.s.events, "stock_overflow").is_empty(), "no overflow event under the cap")


static func kinds_are_capped_separately() -> void:
	var game := _delivering(Run.V1_RULES, "power", 10, 1)
	game.s.consumables.slow = 3
	game.s.pending["slow"] = 2
	Economy.settle(game.s)
	check(game.s.consumables.slow == 5, "slow is not held back by a full power stock")
	check(game.s.consumables.power == 10, "power stays at the cap")
	var sushi := _delivering(Run.V1_RULES, "salmon_nigiri", 9, 5)
	Economy.settle(sushi.s)
	check(sushi.s.consumables.salmon_nigiri == 10, "sushi is capped too")
	var overflow: Array = Events.of(sushi.s.events, "stock_overflow")
	check(overflow.size() == 1 and overflow[0].fields.units == 4, "four sushi did not fit")


static func legacy_keeps_every_unit() -> void:
	var game := _delivering(Run.LEGACY_RULES, "power", 9, 5)
	var fish_before: int = game.s.fish
	Economy.settle(game.s)
	var earned := _earned(game)
	check(game.s.consumables.power == 14, "v0.1 keeps every unit: %d" % game.s.consumables.power)
	check(game.s.fish == fish_before + earned, "v0.1 converts nothing to fish")
	check(Events.of(game.s.events, "stock_overflow").is_empty(), "v0.1 emits no stock_overflow")


static func shop_refuses_at_the_cap() -> void:
	var cap := EconomyData.CONSUMABLE_CAP
	var game := Scenario.at_wave(3, Run.V1_RULES)
	game.s.consumables.power = cap
	game.s.shop = ["power"]
	game.s.fish = 100
	var feedback := {}
	var error := game.apply({"op": "buy", "index": 0}, false, feedback)
	check(error == "consumable_cap", "buying at the cap is refused: %s" % error)
	check(game.s.fish == 100 and game.s.shop == ["power"], "a refusal changes nothing")
	var details: Dictionary = feedback.get("details", {})
	check(
		details.get("kind") == "power" and details.get("held") == cap and details.get("cap") == cap,
		"the refusal names the kind, the stock and the cap: %s" % [details]
	)
	for language: String in ["en", "ro"]:
		var message := Presentation.error(error, language, details)
		check(
			not message.is_empty() and message.contains(str(cap)) and not message.contains("{"),
			"%s refusal reads as a sentence: %s" % [language, message]
		)
	# Claiming a reserved offer is a purchase too.
	game.s.shop = []
	game.s.reserved = ["power"]
	game.s.reserved_waves = [game.s.wave]
	check(
		game.apply({"op": "claim", "index": 0}) == "consumable_cap",
		"claiming at the cap is refused"
	)
	# Below the cap, and without the flag, the stock is not full.
	game.s.consumables.power = cap - 1
	check(not ConsumableCap.at_cap(game.s, "power"), "below the cap is not refused")
	var legacy := Scenario.at_wave(3, Run.LEGACY_RULES)
	legacy.s.consumables.power = cap
	check(not ConsumableCap.at_cap(legacy.s, "power"), "v0.1 has no cap")


static func inspect_and_text() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	var view := game.inspect()
	var cap: Dictionary = view.get("consumable_cap", {})
	check(
		cap.get("cap") == 10 and cap.get("overflow_fish") == 1, "inspect states the cap: %s" % [cap]
	)
	check(
		not Scenario.at_wave(3, Run.LEGACY_RULES).inspect().has("consumable_cap"),
		"v0.1 inspect has none"
	)
	var event := Event.new("stock_overflow", {"kind": "power", "units": 2, "fish": 2})
	for language: String in ["en", "ro"]:
		var line := Presentation.event_message(event, language)
		check(line.contains("2") and not line.contains("{"), "%s event line: %s" % [language, line])
		var snapshot := Presentation.inspection(game.inspect(), language)
		var info: Dictionary = snapshot.get("item_info", {})
		var power: Dictionary = info.get("power", {})
		var text: String = power.get("description", "")
		check(
			text.contains("10") and not text.contains("{"),
			"%s item text names the cap: %s" % [language, text]
		)
