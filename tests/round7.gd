extends RefCounted
## Round 7 clarity: facts the blind players asked for. The wave in a combat inspect, the crew
## counted by floor, upgrade quotes that name the level they lead to, prices on placed items,
## dormant floors in actions, a buy that reports what it bought, deliveries that name their
## floors and new kittens, the facts a boss preview states and the help notes added.

const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const Presentation = preload("res://tools/presentation.gd")
const Compact = preload("res://tools/compact.gd")
const Scenario = preload("res://tests/scenario.gd")
const Event = preload("res://sim/event.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Economy = preload("res://sim/economy.gd")
const Events = preload("res://tests/events.gd")
const Board = preload("res://sim/board.gd")
const EconomyData = preload("res://definitions/economy.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round7: " + message)


static func run() -> Array:
	failures = []
	combat_wave()
	crew_split()
	upgrade_quotes()
	dormant_actions()
	choice_index()
	buy_result()
	delivery_facts()
	event_copy()
	boss_facts()
	help_notes()
	crew_release()
	return failures


## An inspect during combat carries the wave number, in the view and in the combat block.
static func combat_wave() -> void:
	var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
	check(session.submit({"op": "start_wave"}).error == "", "the wave starts")
	var view := session.inspect()
	var combat: Dictionary = view.combat
	check(view.wave == 3 and combat.get("wave") == 3, "combat carries the wave: %s" % [combat])


## at_posts splits into the newest floor and the floors below it, and the split adds up.
static func crew_split() -> void:
	var session := Session.new(Scenario.at_wave(6, Run.V1_RULES))
	var crew: Dictionary = session.inspect().crew_summary
	check(
		crew.at_posts == crew.at_posts_active_floor + crew.at_posts_dormant_floors,
		"the posts split by floor: %s" % [crew]
	)
	for language: String in LANGUAGES:
		var described: Dictionary = Presentation.inspection(session.inspect(), language)
		var summary: Dictionary = described.crew_summary
		check(
			str(summary.get("description", "")).contains(str(crew.kittens)),
			"%s the crew summary reads as a sentence: %s" % [language, summary]
		)


## A quote says which level it comes from and which it leads to; the short form keeps to_level.
static func upgrade_quotes() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	var top: FloorState = game.s.floors.back()
	top.elements.append(ElementState.new(game.s.next_element_id, "cannon", top.buildable[0], -1))
	game.s.next_element_id += 1
	var session := Session.new(Scenario.reseat(game))
	var quotes: Array = session.inspect().upgrade_quotes
	check(not quotes.is_empty(), "the Conclave quotes upgrades")
	if quotes.is_empty():
		return
	var quote: Dictionary = quotes[0]
	check(
		quote.from_level == quote.level and quote.to_level == quote.level + 1,
		"a quote names both levels: %s" % [quote]
	)
	var short := Compact.quote(quote)
	check(short.to_level == quote.to_level and not short.has("level"), "short quote: %s" % [short])
	var floors: Array = session.inspect().floors
	var floor_view: Dictionary = floors[0]
	var elements: Array = floor_view.elements
	var priced := 0
	for element: Dictionary in elements:
		if element.get("upgrade_fish") != null:
			priced += 1
			var price: int = EconomyData.PRICES.get(element.kind, 0)
			var level: int = element.level
			check(
				element.upgrade_fish == price + level,
				"a placed item lists its upgrade fish: %s" % [element]
			)
	check(priced > 0, "placed items list upgrade prices")


## Actions on a floor below the newest are marked dormant, and the newest floor's are not.
static func dormant_actions() -> void:
	var session := Session.new(Scenario.at_wave(6, Run.V1_RULES))
	var view := session.inspect()
	var listed := Presentation.action_prices(session.actions(true), view)
	var dormant := 0
	for action: Dictionary in listed:
		if not action.has("floor"):
			continue
		if action.floor == 0:
			check(action.get("dormant") == true, "floor 0 is dormant: %s" % [action])
			dormant += 1
		else:
			check(not action.has("dormant"), "the newest floor is not dormant: %s" % [action])
	check(dormant > 0, "the actions list a dormant floor")


## Each floor choice carries its position.
static func choice_index() -> void:
	var game := Scenario.at_wave(5, Run.V1_RULES)
	game.s.phase = "FLOOR_CHOICE"
	for level in range(3):
		game.s.choices.append(Board.generate(7 + level, 2))
	game = Scenario.reseat(game)
	var choices: Array = Session.new(game).inspect().choices
	for position in range(choices.size()):
		var layout: Dictionary = choices[position]
		check(layout.get("index") == position, "choice %d carries its index" % position)


## A buy reports what it bought, from which slot, at what price, and the fish left.
static func buy_result() -> void:
	var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
	session.run.s.fish = 50
	var kind: String = session.run.s.shop[0]
	var outcome := session.submit({"op": "buy", "index": 0})
	var result: Dictionary = outcome.result if outcome.result is Dictionary else {}
	check(
		outcome.error == "" and result.get("kind") == kind and result.get("index") == 0,
		"a buy names its offer: %s" % [outcome]
	)
	check(
		result.get("price") == EconomyData.PRICES[kind] and result.get("fish") == 50 - result.price,
		"a buy names the price and the fish left: %s" % [result]
	)


## Deliveries name the floors holding the station and the kittens they added.
static func delivery_facts() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	var kittens_before: int = game.s.kittens.size()
	game.s.events.clear()
	check(game.apply({"op": "start_wave"}) == "", "the wave starts")
	game.s.pending = {"recruit": 2}
	Economy.settle(game.s)
	var seen: Array[Event] = game.s.events
	var found := false
	for event: Event in seen:
		if event.code == "delivered" and event.fields.kind == "recruit":
			found = true
			var ids: Array = event.fields.kittens
			check(
				ids.size() == event.fields.count and ids[0] == kittens_before,
				"recruits name their kittens: %s" % [event.fields]
			)
		elif event.code == "delivered":
			var none: Array = event.fields.kittens
			check(none.is_empty(), "other deliveries add no kittens")
	check(found, "the recruits were delivered")
	var delivered := Event.new(
		"delivered",
		{"count": 2, "kind": "recruit", "station": "academy", "floors": [0, 1], "kittens": [7, 8]}
	)
	for language: String in LANGUAGES:
		var message := Presentation.event_message(delivered, language)
		check(
			(
				message.contains("1 (")
				and message.contains("0)")
				and message.contains("2 (")
				and message.contains("1)")
				and (message.contains("index 1") or message.contains("indicele 1"))
			),
			"%s the delivery names its floors: %s" % [language, message]
		)
		check(
			message.contains("7") and message.contains("8"),
			"%s the delivery names the new kittens: %s" % [language, message]
		)


## Events state facts: the crew a floor change leaves posted, the comfort a boss on the Nap Spot
## takes, why a delivery was sold and how many reroll offers repeat.
static func event_copy() -> void:
	var cases: Array[Event] = [
		Event.new(
			"battle_moved",
			{
				"floor": 1,
				"floor_number": 2,
				"dormant_floors": 1,
				"comfort": 100,
				"dormant_crew": 3,
				"released": 2
			}
		),
		Event.new("boss_occupies"),
		Event.new("surplus_sold", {"kind": "mine", "fish": 1}),
		Event.new("shop_refreshed", {"price": 3, "unchanged": 1, "slots": 4}),
	]
	var needles := ["3", "3", "quarter", "1 of 4"]
	for language: String in LANGUAGES:
		for index in range(cases.size()):
			var message := Presentation.event_message(cases[index], language)
			check(
				not message.contains("{") and message.length() > 40,
				"%s event %s has full copy: %s" % [language, cases[index].code, message]
			)
			if language == "en":
				check(
					message.contains(str(needles[index])),
					"the %s message states its fact: %s" % [cases[index].code, message]
				)


## A boss preview explains amount, base and extra, lists the destroyed kinds, states the comfort
## drain at the Nap Spot and says the wave has no regular enemies.
static func boss_facts() -> void:
	var session := Session.new(Scenario.at_wave(10, Run.V1_RULES))
	for language: String in LANGUAGES:
		var preview: Dictionary = Presentation.inspection(session.inspect(), language).preview
		var mechanics: Dictionary = preview.boss_mechanics
		var destroyed: Array = mechanics.destroyed_at_level_1
		check(
			str(mechanics.structure_note).length() > 100 and destroyed.size() > 5,
			"%s the structure note lists kinds: %s" % [language, mechanics.get("structure_note")]
		)
		check(
			mechanics.nap_comfort_drain == {"amount": 3, "every_ticks": 20},
			"%s the nap drain is stated: %s" % [language, mechanics.get("nap_comfort_drain")]
		)
		check(
			str(preview.mechanics).contains("3") and preview.has("regular_enemies_note"),
			"%s the preview states the comfort drain and the boss-only wave" % language
		)
		var drains: Array = mechanics.drains
		for row: Dictionary in drains:
			if row.source == "structure_contact":
				check(row.has("survives_from_level"), "%s each row has a level" % language)


## The help concepts carry the range format, the live-line note and the surplus rule.
static func help_notes() -> void:
	var session := Session.new(Scenario.at_wave(3, Run.V1_RULES))
	for language: String in LANGUAGES:
		var concepts: Dictionary = Presentation.help(session.help(), language).concepts
		for concept: String in ["cells", "units", "stations", "placement", "glossary"]:
			var text: String = concepts[concept]
			check(
				not text.contains("r7_") and text.length() > 200,
				"%s help %s carries its round 7 note" % [language, concept]
			)
		check(
			str(concepts.cells).contains("[first, last]") or language == "ro",
			"the cell ranges are described"
		)
		var short := Compact.inspection(
			Presentation.inspection(session.inspect(), language), language
		)
		check(
			str(short.floors_note).contains("[") and not str(short.floors_note).contains("{"),
			"short floors note"
		)


## Moving the battle releases automatic crews of older floors and keeps those set by command.
static func crew_release() -> void:
	var game := Scenario.at_wave(5, Run.V1_RULES)
	var old: FloorState = game.s.floors[0]
	var first_id: int = game.s.next_element_id
	old.elements.append(ElementState.new(first_id, "cannon", old.buildable[0], -1))
	old.elements.append(ElementState.new(first_id + 1, "sling", old.buildable[1], -1))
	game.s.next_element_id += 2
	game = Scenario.reseat(game)
	var posted: Array = game.s.floors[0].elements.filter(
		func(element: ElementState) -> bool: return element.id >= first_id
	)
	check(posted.size() == 2 and posted[0].kitten >= 0, "the old floor's weapons are crewed")
	check(game.apply({"op": "assign", "floor": 0, "id": first_id + 1, "kitten": 1}) == "", "assign")
	game.s.phase = "FLOOR_CHOICE"
	game.s.choices.append(Board.generate(7, 2))
	game = Scenario.reseat(game)
	game.events.clear()
	check(game.apply({"op": "choose_floor", "index": 0}) == "", "the floor is chosen")
	var released: Array = []
	var moved: Array = []
	for event: Event in game.events:
		if event.code == "crew_released":
			released.append(event)
		elif event.code == "battle_moved":
			moved.append(event)
	var cannon: ElementState = game.s.floors[0].elements[-2]
	var sling: ElementState = game.s.floors[0].elements[-1]
	check(sling.kitten == 1 and sling.manual, "a kitten assigned by command stays posted")
	var released_ids: Array = released.map(func(event: Event) -> Variant: return event.fields.id)
	check(released_ids.has(first_id), "the automatic crew is announced: %s" % [released_ids])
	check(not released_ids.has(first_id + 1), "the manual crew is not released")
	check(cannon.kitten == -1, "the automatic crew's post is empty on the dormant floor")
	check(Events.schema_errors(game.events).is_empty(), "the new events match the schema")
	var fields: Dictionary = moved[0].fields
	check(fields.released == released.size() and fields.dormant_crew >= 1, "battle_moved counts")
	for language: String in LANGUAGES:
		for event: Event in released:
			var message := Presentation.event_message(event, language)
			check(not message.contains("{"), "%s crew_released copy: %s" % [language, message])
