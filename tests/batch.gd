extends RefCounted
## Batched ids (demolish and pack_up take a list as one command) and what the replies state
## about pack_up, power stacking and the shop's restock, in English and Romanian.

const Run = preload("res://sim/run.gd")
const Board = preload("res://sim/board.gd")
const Records = preload("res://game/records.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyActions = preload("res://sim/economy_actions.gd")
const EconomyData = preload("res://definitions/economy.gd")
const TowerData = preload("res://definitions/tower.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Event = preload("res://sim/event.gd")
const Events = preload("res://tests/events.gd")
const Presentation = preload("res://tools/presentation.gd")
const Results = preload("res://tools/results.gd")
const Compact = preload("res://tools/compact.gd")
const Scenario = preload("res://tests/scenario.gd")
const Session = preload("res://game/session.gd")

const LANGUAGES: Array[String] = ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Batch: " + message)


static func run() -> Array:
	failures = []
	pack_up_batch()
	all_or_nothing()
	bad_lists()
	demolish_batch()
	demolish_refunds()
	replay_is_deterministic()
	listed_form_is_accepted()
	focused_actions()
	pack_up_facts()
	floor_change_facts()
	stacking_facts()
	return failures


## A V1 Conclave on wave 6 whose first floor holds three cannons of the given levels.
static func _setup(levels: Array[int], scrap: int) -> Run:
	var game := Scenario.at_wave(6, Run.V1_RULES)
	var s := game.s
	for level in levels:
		var cannon := ElementState.new(s.next_element_id, "cannon", s.floors[0].buildable[0], -1)
		cannon.level = level
		cannon.cell = s.floors[0].buildable[s.next_element_id % 7]
		s.next_element_id += 1
		s.floors[0].elements.append(cannon)
	s.stock.scrap = scrap
	s.capacity = 20
	return Scenario.reseat(game)


static func _cannons(game: Run) -> Array[int]:
	var ids: Array[int] = []
	for element in game.s.floors[0].elements:
		if element.kind == "cannon" and element.level >= 1 and element.cell >= 0:
			ids.append(element.id)
	return ids


static func pack_up_batch() -> void:
	var game := _setup([1, 2, 3], 10)
	var ids := _cannons(game)
	var stored: int = game.s.inventory.get("cannon", 0)
	var feedback := {}
	var error := game.apply({"op": "pack_up", "floor": 0, "ids": ids}, false, feedback)
	check(error.is_empty(), "a list packs up: %s" % error)
	var result: Dictionary = feedback.get("result", {})
	var results: Array = result.get("results", [])
	check(results.size() == ids.size(), "one result per id: %s" % [result])
	check(
		result.get("scrap_spent") == 6 and game.s.stock.scrap == 4, "1 + 2 + 3 scrap: %s" % result
	)
	check(game.s.inventory.get("cannon", 0) == stored + ids.size(), "every item is stored")
	check(_cannons(game).is_empty(), "every item left its floor")
	var first: Dictionary = results[0]
	check(first.get("id") == ids[0] and first.get("level") == 1, "results keep the order")
	check(Events.of(game.events, "packed_up").size() == 3, "one packed_up event each")
	# A single id keeps the reply it always had.
	var solo := _setup([2], 10)
	var solo_feedback := {}
	solo.apply({"op": "pack_up", "floor": 0, "id": _cannons(solo)[0]}, false, solo_feedback)
	var solo_result: Dictionary = solo_feedback.get("result", {})
	check(
		solo_result.has("scrap_spent") and not solo_result.has("results"),
		"a single id answers as before: %s" % [solo_result]
	)


static func all_or_nothing() -> void:
	var game := _setup([1, 1, 1], 10)
	var ids := _cannons(game)
	var before := game.state_hash()
	var feedback := {}
	var bad: Array = [ids[0], 9999, ids[1]]
	var error := game.apply({"op": "pack_up", "floor": 0, "ids": bad}, false, feedback)
	check(error == "invalid_element", "an unknown id fails the batch: %s" % error)
	var details: Dictionary = feedback.get("details", {})
	check(
		details.get("failed_id") == 9999 and details.get("failed_index") == 1,
		"the reply names the failed id: %s" % [details]
	)
	check(game.state_hash() == before, "nothing changed")
	check(game.events.is_empty() or Events.of(game.events, "packed_up").is_empty(), "no event")
	# The scrap runs out on the third item, though each is affordable alone.
	var poor := _setup([1, 1, 1], 2)
	var poor_before := poor.state_hash()
	var poor_feedback := {}
	var poor_error := poor.apply(
		{"op": "pack_up", "floor": 0, "ids": _cannons(poor)}, false, poor_feedback
	)
	var poor_details: Dictionary = poor_feedback.get("details", {})
	check(poor_error == "insufficient_resources", "scrap runs out: %s" % poor_error)
	check(poor_details.get("failed_index") == 2, "the third id fails: %s" % [poor_details])
	check(poor.state_hash() == poor_before, "a short batch changes nothing")
	check(
		poor.apply({"op": "pack_up", "floor": 0, "ids": _cannons(poor).slice(0, 2)}).is_empty(),
		"the leading ids that fit are accepted"
	)
	# Storage fills up the same way.
	var tight := _setup([1, 1, 1], 10)
	tight.s.capacity = Economy.inventory_used(tight.s.inventory) + 2
	tight = Scenario.reseat(tight)
	var tight_before := tight.state_hash()
	check(
		tight.apply({"op": "pack_up", "floor": 0, "ids": _cannons(tight)}) == "storage_full",
		"storage runs out"
	)
	check(tight.state_hash() == tight_before, "a full storage changes nothing")
	# The newest floor is refused whole, and a preview of a bad batch changes nothing either.
	var newest := game.s.floors.size() - 1
	var on_newest := ElementState.new(game.s.next_element_id, "cannon", 6, -1)
	game.s.floors[newest].elements.append(on_newest)
	game.s.next_element_id += 1
	game = Scenario.reseat(game)
	check(
		game.apply({"op": "pack_up", "floor": newest, "ids": [on_newest.id]}) == "active_floor",
		"the newest floor is refused"
	)
	check(
		Economy.command(game.s, {"op": "pack_up", "floor": 0, "ids": bad}, true) != "",
		"a preview checks every id"
	)


static func bad_lists() -> void:
	var game := _setup([1, 1], 10)
	var ids := _cannons(game)
	var before := game.state_hash()
	var cases: Array[Dictionary] = [
		{"op": "pack_up", "floor": 0, "ids": []},
		{"op": "pack_up", "floor": 0, "ids": [ids[0], ids[0]]},
		{"op": "pack_up", "floor": 0, "ids": ids, "id": ids[0]},
		{"op": "pack_up", "floor": 0, "ids": "nope"},
		{"op": "demolish", "floor": 0, "ids": [1.5]},
	]
	for command in cases:
		check(game.apply(command) == "invalid_ids", "invalid_ids for %s" % [command])
	check(game.state_hash() == before, "malformed lists change nothing")


static func demolish_batch() -> void:
	var game := _setup([1, 2], 0)
	var ids := _cannons(game)
	var fish: int = game.s.fish
	var feedback := {}
	check(
		game.apply({"op": "demolish", "floor": 0, "ids": ids}, false, feedback).is_empty(),
		"a list demolishes"
	)
	var result: Dictionary = feedback.get("result", {})
	var results: Array = result.get("results", [])
	check(results.size() == 2 and _cannons(game).is_empty(), "each id is gone: %s" % [result])
	check(result.get("fish") == game.s.fish and game.s.fish > fish, "the refund adds up")
	var again := game.apply({"op": "demolish", "floor": 0, "ids": ids})
	check(again == "invalid_element", "a gone id fails: %s" % again)


## Demolishing refunds half the fish an item cost, upgrades included, and all its upgrade scrap.
## A level 3 cannon cost 7 + 8 + 9 fish and 1 scrap, so it returns 12 fish and 1 scrap.
static func demolish_refunds() -> void:
	var price: int = EconomyData.PRICES.cannon
	var expected := {
		1: [price >> 1, 0],
		2: [(price + price + 1) >> 1, 0],
		3: [(price + price + 1 + price + 2) >> 1, 1],
	}
	check(price == 7 and expected[3] == [12, 1], "a level 3 cannon returns 12 fish and 1 scrap")
	for level: int in expected:
		var game := _setup([level], 0)
		var id := _cannons(game)[0]
		var fish: int = game.s.fish
		var feedback := {}
		var error := game.apply({"op": "demolish", "floor": 0, "id": id}, false, feedback)
		var result: Dictionary = feedback.get("result", {})
		var want: Array = expected[level]
		var want_fish: int = want[0]
		check(error.is_empty(), "level %d demolishes: %s" % [level, error])
		check(
			result.get("refund_fish") == want[0] and result.get("refund_scrap") == want[1],
			"level %d refunds %s: %s" % [level, want, result]
		)
		check(
			game.s.fish == fish + want_fish and game.s.stock.scrap == want[1],
			"level %d adds the refund to the stock" % level
		)
		check(
			result.get("fish") == game.s.fish and result.get("scrap") == game.s.stock.scrap,
			"level %d names the stock now" % level
		)
	# A packed-up item keeps its level, so its refund counts the upgrades it received.
	var packed := _setup([3], 10)
	packed.s.floors.append(Board.generate(42, 2))
	check(
		packed.apply({"op": "pack_up", "floor": 0, "id": _cannons(packed)[0]}).is_empty(), "packs"
	)
	var floor_index := packed.s.floors.size() - 1
	var cell: int = packed.s.floors[floor_index].buildable[-1]
	var placed := {"op": "place", "floor": floor_index, "kind": "cannon", "cell": cell}
	check(packed.apply(placed).is_empty(), "places the packed cannon")
	var back: ElementState = packed.s.floors[floor_index].elements.back()
	check(back.level == 3, "the packed-up cannon kept its level")
	var scrap_before: int = packed.s.stock.scrap
	var packed_feedback := {}
	packed.apply({"op": "demolish", "floor": floor_index, "id": back.id}, false, packed_feedback)
	var packed_result: Dictionary = packed_feedback.get("result", {})
	check(
		packed_result.get("refund_fish") == 12 and packed_result.get("refund_scrap") == 1,
		"a packed-up level 3 cannon refunds 12 fish and 1 scrap: %s" % [packed_result]
	)
	check(packed.s.stock.scrap == scrap_before + 1, "the scrap is back in the stock")
	# Batched ids total every id's refund.
	var batch := _setup([1, 2, 3], 0)
	var batch_feedback := {}
	var ids := _cannons(batch)
	check(
		batch.apply({"op": "demolish", "floor": 0, "ids": ids}, false, batch_feedback) == "",
		"batch"
	)
	var totals: Dictionary = batch_feedback.get("result", {})
	check(
		totals.get("refund_fish") == 3 + 7 + 12 and totals.get("refund_scrap") == 1,
		"batched totals add each refund (22 fish, 1 scrap): %s" % [totals]
	)
	check(
		totals.get("scrap") == batch.s.stock.scrap and totals.get("scrap_left") == 1,
		"batched reply names the scrap now"
	)
	# The actions list states each entry's refunds by id.
	var listed := _setup([1, 3], 0)
	var entries := Presentation.action_prices(listed.actions(), listed.inspect())
	var entry: Dictionary = {}
	for family: Dictionary in entries:
		if family.op == "demolish" and family.floor == 0:
			entry = family
	var fish_by_id: Dictionary = entry.get("refund_fish", {})
	var scrap_by_id: Dictionary = entry.get("refund_scrap", {})
	var listed_ids := _cannons(listed)
	check(
		fish_by_id.get(str(listed_ids[1])) == 12 and scrap_by_id.get(str(listed_ids[1])) == 1,
		"the actions list states refund_fish and refund_scrap: %s" % [entry]
	)
	# The v0.1 rules keep refunding half the base price in fish, whatever the upgrades.
	var legacy := Scenario.at_wave(6, Run.LEGACY_RULES)
	var old_cannon := ElementState.new(legacy.s.next_element_id, "cannon", -1, -1)
	old_cannon.level = 3
	old_cannon.cell = legacy.s.floors[0].buildable[3]
	legacy.s.next_element_id += 1
	legacy.s.floors[0].elements.append(old_cannon)
	legacy = Scenario.reseat(legacy)
	var legacy_feedback := {}
	var legacy_scrap: int = legacy.s.stock.scrap
	legacy.apply({"op": "demolish", "floor": 0, "id": _cannons(legacy)[0]}, false, legacy_feedback)
	var legacy_result: Dictionary = legacy_feedback.get("result", {})
	check(
		legacy_result.get("refund_fish") == 3 and legacy_result.get("refund_scrap") == 0,
		"legacy refunds half the base price only: %s" % [legacy_result]
	)
	check(legacy.s.stock.scrap == legacy_scrap, "legacy returns no scrap")


static func replay_is_deterministic() -> void:
	var game := _setup([1, 2, 3], 10)
	var ids := _cannons(game)
	# JSON turns the ids into floats, the way a client's command arrives.
	var wire: Dictionary = JSON.parse_string(
		JSON.stringify({"op": "pack_up", "floor": 0, "ids": ids})
	)
	check(game.apply(wire).is_empty(), "a parsed command applies")
	check(game.journal.size() >= 1, "the command is journaled once")
	var decoded := Records.decode(JSON.parse_string(JSON.stringify(game.record(), "", false)))
	check(decoded.has("game"), "the record decodes: %s" % [decoded.keys()])
	var loaded: Run = decoded.game
	check(loaded.state_hash() == game.state_hash(), "a replay reaches the same state")
	check(loaded.s.stored_levels == game.s.stored_levels, "the levels come back the same")


## Each ids entry of the short list is a command as shown.
static func listed_form_is_accepted() -> void:
	var game := _setup([1, 2, 3], 10)
	var entry := {}
	for family: Dictionary in game.actions(true):
		if family.op == "pack_up":
			entry = family
	check(not entry.is_empty() and entry.has("ids"), "the list offers pack_up with ids")
	if entry.is_empty():
		return
	check(not entry.has("together"), "everything fits together here")
	var ids: Array = entry.ids
	check(ids.size() == 3, "all three are listed: %s" % [entry])
	var command := entry.duplicate()
	check(game.apply(command).is_empty(), "the entry works as listed: %s" % [command])
	var poor := _setup([1, 1, 1], 2)
	var poor_entry := {}
	for family: Dictionary in poor.actions(true):
		if family.op == "pack_up":
			poor_entry = family
	check(poor_entry.get("together") == 2, "together counts what fits: %s" % [poor_entry])
	var demolish := _setup([1, 1], 0)
	for family: Dictionary in demolish.actions(true):
		if family.op == "demolish":
			check(demolish.apply(family.duplicate()).is_empty(), "demolish works as listed")
	check(Compact.action_quotes([], []).is_empty(), "an empty list stays empty")
	for family: Dictionary in game.actions(true):
		for key: String in ["assign", "relocate"]:
			if family.op == key:
				check(not family.has("ids"), "%s lists choices, not ids" % key)


## A focused HUD must offer exactly the full list's choices on this floor plus all pack-ups.
static func focused_actions() -> void:
	var game := _setup([1, 1, 1], 10)
	var s := game.s
	var ids := _cannons(game)
	for index in range(2):
		var command := {"op": "assign", "floor": 0, "id": ids[index], "kitten": index - 1}
		check(game.apply(command).is_empty(), "set the dormant floor's manual posts")
	s.kittens[1].injured_until = s.tick + 10
	s.inventory.cannon = 1
	s.consumables.platform = 1
	check(
		game.apply({"op": "place", "kind": "cannon", "cell": s.floors[1].pads[0]}).is_empty(),
		"place an automatic post on the newest floor"
	)
	var full := game.actions(true)
	var concrete := game.actions()
	for index in range(s.floors.size()):
		var expected := []
		for family: Dictionary in full:
			if family.op == "pack_up" or family.get("floor", index) == index:
				expected.append(family)
		check(game.actions(true, index) == expected, "focused actions match floor %d" % index)
		for post in s.floors[index].elements:
			var roster: Array = []
			for family: Dictionary in expected:
				if family.op == "assign" and post.id in family.id_choices:
					roster = family.kittens
			var allowed := []
			for option: Dictionary in concrete:
				if option.op == "assign" and option.id == post.id:
					allowed.append(option.kitten)
			check(roster == allowed, "crew choices match individual commands on post %d" % post.id)


static func pack_up_facts() -> void:
	var game := _setup([1, 3], 12)
	var facts := EconomyActions.pack_up_facts(game.s)
	check(facts.get("scrap_min") == 1 and facts.get("scrap_max") == 3, "range: %s" % [facts])
	check(facts.get("scrap") == 12, "scrap in stock")
	check(
		facts.get("free_storage") == game.s.capacity - Economy.inventory_used(game.s.inventory),
		"free storage"
	)
	check(facts.get("items", 0) >= 2, "the items count")
	var inspected := game.inspect()
	var pack: Dictionary = inspected.get("pack_up", {})
	check(pack.has("available"), "inspect carries the facts: %s" % [pack])
	var nothing := Scenario.at_wave(1, Run.V1_RULES)
	check(EconomyActions.pack_up_facts(nothing.s).is_empty(), "no dormant floor, no facts")
	for language in LANGUAGES:
		var shown := Presentation.inspection(game.inspect(), language)
		var shown_pack: Dictionary = shown.pack_up
		var note: String = shown_pack.get("available_note", "")
		check(
			note.contains("pack_up") and note.contains("12") and not note.contains("{"),
			"%s inspect states the facts: %s" % [language, note]
		)
		check(not note.contains("should"), "%s the note stays descriptive" % language)


static func floor_change_facts() -> void:
	var game := _setup([1, 3], 12)
	game.s.wave = TowerData.WAVES_PER_FLOOR + 1
	game.s.phase = "FLOOR_CHOICE"
	game.s.comfort = TowerData.MAX_COMFORT
	game.s.choices.append(Board.generate(7, 3))
	game = Scenario.reseat(game)
	game.events.clear()
	var feedback := {}
	check(game.apply({"op": "choose_floor", "index": 0}, false, feedback).is_empty(), "choose")
	var moved: Array = Events.of(game.events, "battle_moved")
	var event: Event = moved[0]
	var packable: Dictionary = event.fields.pack_up
	check(packable.get("items", 0) >= 2 and packable.get("scrap") == 12, "event: %s" % [packable])
	check(Events.schema_errors(game.events).is_empty(), "events match their schema")
	var result: Dictionary = feedback.get("result", {})
	check(result.get("shop_restocked") == true and result.has("shop"), "result: %s" % [result])
	check(result.has("pack_up"), "the result carries the pack_up facts")
	var stocked := Events.of(game.events, "shop_stocked")
	check(stocked.size() == 1, "the shop restocks at the floor change")
	for language in LANGUAGES:
		var message := Presentation.event_message(event, language)
		check(
			message.contains("pack_up") and not message.contains("{"),
			"%s: %s" % [language, message]
		)
		var shown: Dictionary = Results.command_result("choose_floor", result, language)
		var shop_note: String = shown.get("shop_note", "")
		check(
			shop_note.contains("0") and not shop_note.contains("{"),
			"%s: %s" % [language, shop_note]
		)
		check(shown.has("pack_up_note"), "%s the reply states the pack_up facts" % language)
		var stocked_event: Event = stocked[0]
		var restock := Presentation.event_message(stocked_event, language)
		var slot_word := "slot 0" if language == "en" else "locul 0"
		check(restock.contains(slot_word), "%s shop_stocked names slots: %s" % [language, restock])


static func stacking_facts() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	game.s.consumables.power = 35
	game = Scenario.reseat(game)
	# The stock alert states the rule where the stock is listed.
	for language in LANGUAGES:
		var shown := Presentation.inspection(Session.new(game).inspect(), language)
		var alerts: Array = shown.alerts
		var stock_message := ""
		for alert: Dictionary in alerts:
			if alert.code == "consumables_in_stock":
				stock_message = alert.message
		check(
			stock_message.contains("+5") and stock_message.contains("+15"),
			"%s the stock alert states the rule: %s" % [language, stock_message]
		)
		check(not stock_message.contains("{"), "%s the alert is filled in" % language)
	game.apply({"op": "start_wave"})
	var first := {}
	game.apply({"op": "use", "kind": "power"}, false, first)
	var one: Dictionary = first.result
	check(one.get("damage") == 5 and one.get("next_use_adds_stack") == true, "use: %s" % [one])
	for language in LANGUAGES:
		var shown: Dictionary = Results.command_result("use", one, language)
		var note: String = shown.get("stack_note", "")
		check(
			note.contains("1") and note.contains("3") and note.contains("5"),
			"%s: %s" % [language, note]
		)
	game.apply({"op": "use", "kind": "power"})
	game.apply({"op": "use", "kind": "power"})
	var last := {}
	game.apply({"op": "use", "kind": "power"}, false, last)
	var capped: Dictionary = last.result
	check(
		capped.get("stacks") == 3 and capped.get("next_use_adds_stack") == false,
		"at the maximum: %s" % [capped]
	)
	var status: Dictionary = Session.new(game).inspect().get("buff_status", {})
	var power: Dictionary = status.get("power", {})
	check(
		power.get("stacks") == 3 and power.get("max_stacks") == 3 and power.get("damage") == 15,
		"combat inspect reports the stacks: %s" % [status]
	)
	for language in LANGUAGES:
		var shown := Presentation.inspection(Session.new(game).inspect(), language)
		var shown_status: Dictionary = shown.buff_status
		var shown_power: Dictionary = shown_status.power
		var message: String = shown_power.message
		check(message.contains("3") and not message.contains("{"), "%s: %s" % [language, message])
