extends RefCounted
## Round 21 (blind playtest fixes): a reserved slot says it is reserved, Household Rebellion mobs
## are described in the preview and in enemy_info, a destroyed item's id says what destroyed it,
## a mine that goes off against a boss reads as the mine being used up, the wave-10 milestone line
## does not claim an outcome, consumables and pack_up entries explain themselves, the floor choice
## help names the real fields, help points item descriptions at item_info, an accepted challenge
## reports the stamina it spawns with and a laser pointer use reports when its chase ends.

const Run = preload("res://sim/run.gd")
const Economy = preload("res://sim/economy.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Event = preload("res://sim/event.gd")
const EconomyData = preload("res://definitions/economy.gd")
const CombatData = preload("res://definitions/combat.gd")
const Presentation = preload("res://tools/presentation.gd")
const Session = preload("res://game/session.gd")
const Scenario = preload("res://tests/scenario.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round21: " + message)


static func run() -> Array:
	failures = []
	reserved_slot_reason()
	household_mobs_are_described()
	destroyed_ids_are_explained()
	mine_contact_text()
	milestone_text()
	consumables_note()
	pack_up_together_note()
	floor_choice_help()
	unknown_topic_text()
	champion_stamina_matches_board()
	laser_until()
	return failures


static func reserved_slot_reason() -> void:
	var game := Scenario.at_wave(12, Run.V1_RULES, 42)
	game.s.fish = 500
	check(game.apply({"op": "reserve", "index": 0}) == "", "the first offer can be reserved")
	var reply := {}
	check(game.apply({"op": "buy", "index": 0}, false, reply) == "invalid_offer", "slot 0 is empty")
	var details: Dictionary = reply.details
	check(
		details.get("reason") == "reserved" and details.get("reserved_index") == 0,
		"a reserved slot is reserved, not sold: %s" % [details]
	)
	for language: String in LANGUAGES:
		var message := Presentation.error("invalid_offer", language, details)
		check(
			message.contains("claim") and not message.contains("{"),
			"%s the message names claim: %s" % [language, message]
		)
	check(
		Presentation.error("invalid_offer", "en", details).contains("reserved"),
		"the English message says reserved"
	)
	check(
		not Presentation.error("invalid_offer", "en", details).contains("already bought"),
		"a reserved offer is not called bought"
	)
	check(game.apply({"op": "buy", "index": 1}) == "", "another offer sells")
	reply = {}
	game.apply({"op": "buy", "index": 1}, false, reply)
	details = reply.details
	check(details.get("reason") == "sold", "a bought slot is still sold: %s" % [details])
	check(
		Presentation.error("invalid_offer", "en", details).contains("already bought"),
		"a sold slot keeps its wording"
	)


static func household_mobs_are_described() -> void:
	var game := Scenario.at_wave(12, Run.V1_RULES, 42)
	game.s.lookout = 1
	game = Scenario.reseat(game)
	var raw := Session.new(game).inspect()
	var preview: Dictionary = raw.preview
	var types: Array = preview.types
	var capabilities: Dictionary = preview.get("capabilities", {})
	check(not types.is_empty(), "a level 1 lookout shows the wave's types")
	for kind: String in types:
		check(capabilities.has(kind), "the level 1 preview describes %s" % kind)
	for language: String in LANGUAGES:
		var shown := Presentation.inspection(raw, language)
		var info: Dictionary = shown.get("enemy_info", {})
		for kind: String in ["sock", "slipper"]:
			var description: String = info.get(kind, "")
			check(
				not description.is_empty() and not description.contains("{"),
				"%s enemy_info describes %s: %s" % [language, kind, description]
			)
		var stomp: String = info.get("slipper", "")
		check(
			(
				stomp.contains("120")
				and (stomp.contains("works again") or stomp.contains("funcționează din nou"))
			),
			"%s the stomp says how long and that the trap works again: %s" % [language, stomp]
		)
		var shown_preview: Dictionary = shown.preview
		var shown_caps: Dictionary = shown_preview.get("capabilities", {})
		for kind: String in shown_caps:
			check(
				not str(shown_caps[kind]).is_empty(),
				"%s the preview text for %s is not empty" % [language, kind]
			)
	# The Roomba's mechanics are in its challenge and in the preview once accepted.
	var roomba := Scenario.at_wave(17, Run.V1_RULES, 42, 4)
	roomba.s.achievements.treats = 20
	roomba = Scenario.reseat(roomba)
	check(roomba.apply({"op": "challenge", "boss": "roomba"}) == "", "the Roomba is accepted")
	for language: String in LANGUAGES:
		var view := Presentation.inspection(Session.new(roomba).inspect(), language)
		var optional: Dictionary = view.preview.optional_boss
		check(
			str(optional.get("mechanics", "")).contains("300"),
			"%s the Roomba preview carries its mechanics" % language
		)
		var challenge: Dictionary = view.challenges.roomba
		check(
			str(challenge.get("stakes_description", "")).contains("300"),
			"%s the Roomba challenge states what it rams" % language
		)


static func destroyed_ids_are_explained() -> void:
	var game := Scenario.at_wave(11, Run.V1_RULES, 42)
	var floor_state: FloorState = game.s.floors[0]
	var element := ElementState.new(901, "cannon", floor_state.buildable[0], -1)
	floor_state.elements.append(element)
	Economy.destroy(game.s, floor_state, element, true, "boss")
	for op: String in ["pack_up", "demolish", "upgrade"]:
		var reply := {}
		var error := game.apply({"op": op, "floor": 0, "id": 901}, false, reply)
		check(error == "invalid_element", "%s on a destroyed id is invalid_element" % op)
		var details: Dictionary = reply.get("details", {})
		var lost: Dictionary = details.get("destroyed", {})
		check(
			lost.get("kind") == "cannon" and lost.get("wave") == 11 and lost.get("cause") == "boss",
			"%s details name what destroyed the item and when: %s" % [op, details]
		)
		for language: String in LANGUAGES:
			var message := Presentation.error(error, language, details)
			check(
				message.contains("901") and message.contains("11") and not message.contains("{"),
				"%s the %s error names the id and the wave: %s" % [language, op, message]
			)
		check(
			Presentation.error(error, "en", details).contains("Chonkinator"),
			"the English message names Chonkinator"
		)
	var unknown := {}
	game.apply({"op": "demolish", "floor": 0, "id": 777}, false, unknown)
	var unknown_details: Dictionary = unknown.get("details", {})
	check(not unknown_details.has("destroyed"), "an id never placed keeps the plain error")
	check(
		Presentation.error("invalid_element", "en", unknown_details).contains("No placed item"),
		"the plain error text is unchanged"
	)
	var copied := game.s.copy()
	check(copied.lost_elements.has("901"), "a copy of the state keeps what was destroyed")
	var state := game.s.to_dict()
	var snapshot := {
		"state": state,
		"preview": game.preview,
		"routes": game.routes,
		"lost": game.s.lost_elements,
		"hash": JSON.stringify(state, "", true).sha256_text()
	}
	var parsed: Variant = JSON.parse_string(JSON.stringify(snapshot))
	var snap: Dictionary = parsed
	var restored := Run.new(42, Run.V1_RULES)
	check(restored.restore_snapshot(snap, 42), "the snapshot loads")
	check(restored.s.lost_elements.has("901"), "a loaded snapshot keeps what was destroyed")
	if restored.s.lost_elements.has("901"):
		var lost_row: Dictionary = restored.s.lost_elements["901"]
		check(lost_row.wave == 11, "its wave is a whole number after loading")


static func _event_text(code: String, fields: Dictionary, language: String) -> String:
	return Presentation.event_message(Event.new(code, fields), language)


static func mine_contact_text() -> void:
	var fields := {"kind": "mine", "cell": 38, "id": 5, "floor": 0, "floor_number": 1}
	var mine := _event_text("boss_destroyed", fields, "en")
	check(
		mine.contains("went off against Chonkinator and is gone") and mine.contains("38"),
		"a mine reads as going off: %s" % mine
	)
	check(not mine.contains("destroyed"), "the mine line does not say destroyed")
	fields.kind = "wall"
	var wall := _event_text("boss_destroyed", fields, "en")
	check(wall.contains("Chonkinator destroyed"), "another structure is still destroyed: %s" % wall)
	for language: String in LANGUAGES:
		fields.kind = "mine"
		var shown := _event_text("boss_destroyed", fields, language)
		check(
			not shown.contains("{") and shown.contains("38"), "%s mine text: %s" % [language, shown]
		)


static func milestone_text() -> void:
	for language: String in LANGUAGES:
		var shown := _event_text("chonkinator_milestone", {}, language)
		check(
			not shown.contains("retreated") and not shown.contains("s-a retras"),
			"%s the milestone line does not claim a retreat: %s" % [language, shown]
		)
		check(shown.contains("wave_ended"), "%s it points to the outcome line" % language)


static func consumables_note() -> void:
	var game := Scenario.at_wave(12, Run.V1_RULES, 42)
	game.s.consumables["relocate"] = 2
	game = Scenario.reseat(game)
	for language: String in LANGUAGES:
		var shown := Presentation.inspection(Session.new(game).inspect(), language)
		var note: String = shown.get("consumables_note", "")
		check(
			note.contains("relocate") and note.contains("use") and not note.contains("{"),
			"%s the consumables note says what spends relocate: %s" % [language, note]
		)
		var info: Dictionary = shown.item_info
		var row: Dictionary = info.get("relocate", {})
		check(row.get("spent_by") == "relocate", "%s relocate is spent by relocate" % language)
	var shown_en := Presentation.inspection(Session.new(game).inspect(), "en")
	var use_info: Dictionary = shown_en.item_info
	var power: Dictionary = use_info.get("power", {})
	check(power.get("spent_by", "use") == "use", "power is spent by use")


static func pack_up_together_note() -> void:
	var game := Scenario.at_wave(12, Run.V1_RULES, 42)
	var floor_state: FloorState = game.s.floors[0]
	var cells: Array = floor_state.buildable.slice(0, 2)
	for index in range(cells.size()):
		var cell: int = cells[index]
		floor_state.elements.append(ElementState.new(910 + index, "cannon", cell, -1))
	game.s.stock.scrap = EconomyData.pack_up_price(1)
	game.s.inventory = {}
	game.s.capacity = 40
	game = Scenario.reseat(game)
	var session := Session.new(game)
	for language: String in LANGUAGES:
		var listed := Presentation.action_prices(session.actions(true), session.inspect(), language)
		var found := false
		for action: Dictionary in listed:
			if action.get("op") == "pack_up" and action.has("together"):
				found = true
				var note: String = action.get("together_note", "")
				check(
					note.contains(str(action.together)) and not note.contains("{"),
					"%s the together note counts: %s" % [language, note]
				)
		check(found, "%s a pack_up entry with together is listed" % language)


static func floor_choice_help() -> void:
	var game := Scenario.at_wave(12, Run.V1_RULES, 42)
	for language: String in LANGUAGES:
		var concepts: Dictionary = Presentation.help(Session.new(game).help(), language).concepts
		var text: String = concepts.floor_choice
		check(
			text.contains("buildable_count") and text.contains("trait"),
			"%s floor_choice help names buildable_count and trait" % language
		)
		check(
			not text.contains("height, buildable,"),
			"%s floor_choice help no longer lists buildable as a choice field" % language
		)
	var english: String = Presentation.help(Session.new(game).help(), "en").concepts.floor_choice
	check(
		english.contains("trait and the number of buildable cells play no part"),
		"the difficulty is by shortest path only"
	)
	var romanian: String = Presentation.help(Session.new(game).help(), "ro").concepts.floor_choice
	check(
		romanian.contains("nu trait sau numărul de dale construibile"),
		"the Romanian difficulty note says the same"
	)


static func unknown_topic_text() -> void:
	var session := Session.new(Scenario.at_wave(12, Run.V1_RULES, 42))
	var answer := Presentation.help_reply(session.help(), "en", "scratching_post", false)
	check(answer.get("error") == "unknown_topic", "an unknown topic is refused")
	for language: String in LANGUAGES:
		var details: Dictionary = answer.details
		var message := Presentation.error("unknown_topic", language, details)
		check(message.contains("item_info"), "%s the message points to item_info" % language)


static func champion_stamina_matches_board() -> void:
	var game := Scenario.at_wave(6, Run.V1_RULES, 42, 2)
	game.s.achievements.treats = 20
	game = Scenario.reseat(game)
	check(game.apply({"op": "challenge_dustball"}) == "", "the Dustball is accepted")
	var preview: Dictionary = game.preview.optional_boss
	var reply := {}
	check(game.apply({"op": "start_wave"}, false, reply) == "", "the wave starts")
	var result: Dictionary = reply.result
	var rows: Array = result.bosses
	var reported: int = rows[0].stamina
	check(preview.get("stamina") == reported, "the preview and start_wave agree: %s" % [rows])
	for _step in range(3000):
		if game.s.phase != "COMBAT":
			break
		game.apply({"op": "step_ticks", "count": 1})
		for enemy in game.s.combat.enemies:
			if enemy.kind == "great_dustball":
				check(
					enemy.hp == reported,
					(
						"the board spawns it with the reported stamina %d, not %d"
						% [reported, enemy.hp]
					)
				)
				return
	check(false, "the Dustball spawned")


static func laser_until() -> void:
	var game := Scenario.at_wave(10, Run.V1_RULES, 618915089)
	game.s.consumables["laser_pointer"] = 1
	game = Scenario.reseat(game)
	game.apply({"op": "start_wave"})
	game.apply({"op": "step_ticks", "count": 30})
	var started := game.s.tick
	game.events.clear()
	var error := game.apply({"op": "use", "kind": "laser_pointer"})
	check(error == "", "the laser pointer is used: %s" % error)
	var used: Array[Event] = []
	for event: Event in game.events:
		if event.code == "used":
			used.append(event)
	check(used.size() == 1, "one used event")
	var until: int = used[0].fields.until
	check(until > 0, "the laser use carries a real end tick, not 0: %s" % until)
	check(until == started + CombatData.LASER_CHASE_TICKS, "until is the end of the chase")
	game.events.clear()
	game.apply({"op": "step_ticks", "count": CombatData.LASER_CHASE_TICKS + 1})
	var ended := -1
	for event: Event in game.events:
		if event.code == "laser_chase_ended":
			ended = event.tick
	check(ended == until, "the chase ends at until (ended %d, until %d)" % [ended, until])
