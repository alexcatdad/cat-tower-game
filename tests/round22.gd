extends RefCounted
## Round 22 (blind playtest fixes, third pass): the Vacuum never raises a route alert for its
## dormant floors, a station upgrade names the station and its production count, the budget help
## and preview state the difficulty step, the comfort refill names the final wave, stacked power
## states its total, boss contacts and area damage name the item kind, a placement says when it
## changed the routes, the preview follows placements, and the help, result and event copy
## the testers found unclear says what it does.

const Run = preload("res://sim/run.gd")
const Economy = preload("res://sim/economy.gd")
const Board = preload("res://sim/board.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const Event = preload("res://sim/event.gd")
const Presentation = preload("res://tools/presentation.gd")
const Results = preload("res://tools/results.gd")
const Session = preload("res://game/session.gd")
const Guide = preload("res://game/guide.gd")
const Scenario = preload("res://tests/scenario.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round22: " + message)


static func run() -> Array:
	failures = []
	vacuum_has_no_route_alert()
	upgrade_names_the_station()
	budget_states_the_step()
	comfort_refill_names_the_final_wave()
	consumable_stock_punctuation()
	power_use_states_the_total()
	contact_events_name_the_kind()
	specialist_has_a_breed_name()
	help_and_text_notes()
	placement_notes_and_preview()
	destroyed_items_are_not_offered()
	use_and_reroll_results()
	champion_route_in_preview()
	return failures


static func _unmanned_cannon(game: Run, id: int) -> void:
	var floor_state: FloorState = game.s.floors[0]
	var bare := ElementState.new(id, "cannon", floor_state.buildable[0], -1)
	bare.manual = true
	floor_state.elements.append(bare)


static func _route_alerts(game: Run) -> Array:
	var found: Array = []
	for alert: Dictionary in Session.new(game).inspect().alerts:
		if alert.code == "boss_route_unmanned":
			found.append(alert)
	return found


static func vacuum_has_no_route_alert() -> void:
	var chonk := Scenario.at_wave(15, Run.RULES, 618915089)
	_unmanned_cannon(chonk, 900)
	chonk = Scenario.reseat(chonk)
	check(_route_alerts(chonk).size() == 1, "Chonkinator's wave lists the unmanned floor")
	var finale := Scenario.at_wave(25, Run.V1_RULES, 618915089, 5)
	_unmanned_cannon(finale, 900)
	finale = Scenario.reseat(finale)
	var finale_preview: Dictionary = finale.preview
	check(finale_preview.get("boss") == "Vacuum", "the final wave has the Vacuum")
	check(_route_alerts(finale).is_empty(), "the Vacuum never climbs, so no route alert")
	for language: String in LANGUAGES:
		var text := Presentation.text("boss.vacuum.mechanics", language, {})
		check(
			text.contains("newest floor") or text.contains("cel mai nou etaj"),
			"%s the Vacuum text says it stays on the newest floor" % language
		)
		check(
			text.contains("ends the wave") or text.contains("încheie valul"),
			"%s the Vacuum text says unplugging ends the wave" % language
		)


static func upgrade_names_the_station() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 7)
	var academy := ElementState.new(77, "academy", -3, -1)
	game.s.floors[0].elements.append(academy)
	game.s.phase = "COMBAT"
	game.s.events.clear()
	for _count in range(4):
		Economy._produce_station(game.s, academy, 0)
	var upgrades: Array = game.s.events.filter(
		func(event: Event) -> bool: return event.code == "production_upgraded"
	)
	check(upgrades.size() == 1, "four productions upgrade once: %d" % upgrades.size())
	if upgrades.is_empty():
		return
	var upgrade: Event = upgrades[0]
	check(
		upgrade.fields.floor == 0 and upgrade.fields.produced == 4,
		"the event carries the floor and the count: %s" % [upgrade.fields]
	)
	for language: String in LANGUAGES:
		var message := Presentation.event_message(upgrade, language)
		check(
			(
				message.contains("ID %d" % academy.id)
				and message.contains("4")
				and message.contains("1")
			),
			"%s the upgrade names the station, floor and count: %s" % [language, message]
		)
		var old := Event.new("production_upgraded", {"kind": "kitchen", "level": 2, "id": 0})
		check(
			not Presentation.event_message(old, language).contains("{"),
			"%s an older upgrade event still reads whole" % language
		)


static func budget_states_the_step() -> void:
	var game := Scenario.at_wave(24, Run.V1_RULES, 42)
	var raw := Session.new(game).inspect()
	var preview: Dictionary = raw.preview
	check(preview.get("difficulty_step") == 19, "wave 24 is difficulty step 19: %s" % [preview])
	# 19 + 3 * 19 = 76 before V1's 135 percent.
	check(preview.get("budget") == 102, "the budget stays 102: %s" % [preview.get("budget")])
	for language: String in LANGUAGES:
		var shown: Dictionary = Presentation.inspection(raw, language).preview
		var note: String = shown.budget_note
		check(
			note.contains("19") and note.contains("15"),
			"%s the preview note gives the step and the slowdown wave: %s" % [language, note]
		)
		var help := Presentation.help(Guide.help(game, "CONCLAVE", false), language)
		var concepts: Dictionary = help.concepts
		var budget: String = concepts.budget
		check(
			budget.contains("15") and not budget.contains("{"),
			"%s the budget help names the slowdown: %s" % [language, budget]
		)


static func comfort_refill_names_the_final_wave() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 42)
	for language: String in LANGUAGES:
		var help := Presentation.help(Guide.help(game, "CONCLAVE", false), language)
		var concepts: Dictionary = help.concepts
		var comfort: String = concepts.comfort_item
		check(
			comfort.contains("final wave") or comfort.contains("ultimul val"),
			"%s the comfort help names the final wave exception" % language
		)


static func consumable_stock_punctuation() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 42)
	game.s.consumables["power"] = 2
	game.s.consumables["slow"] = 1
	for language: String in LANGUAGES:
		var view := Presentation.inspection(Session.new(game).inspect(), language)
		var found := false
		for alert: Dictionary in view.alerts:
			if alert.code == "consumables_in_stock":
				found = true
				var message: String = alert.message
				check(
					not message.contains(".,") and not message.contains(".."),
					"%s the stock line has no doubled punctuation: %s" % [language, message]
				)
		check(found, "%s the stock alert is listed" % language)


static func power_use_states_the_total() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 42)
	game.s.consumables["power"] = 2
	check(game.apply({"op": "start_wave"}) == "", "the wave starts")
	for _use in range(2):
		check(game.apply({"op": "use", "kind": "power"}) == "", "power is used")
	var used: Array = game.events.filter(func(event: Event) -> bool: return event.code == "used")
	check(used.size() == 2, "two use events")
	if used.size() < 2:
		return
	var first: Event = used[0]
	var second: Event = used[1]
	var one_stack := Presentation.event_message(first, "en")
	var two_stacks := Presentation.event_message(second, "en")
	check(one_stack.contains("5 extra"), "one stack deals 5: %s" % one_stack)
	check(two_stacks.contains("10 extra"), "two stacks state 10 in all: %s" % two_stacks)
	check(
		Presentation.event_message(second, "ro").contains("10"),
		"the Romanian line states the total"
	)


static func contact_events_name_the_kind() -> void:
	var blast := {"id": 1, "element_id": 25, "kind": "mine", "damage": 2, "blast": 19, "total": 21}
	var area := {"element_id": 25, "kind": "mine", "cell": 34, "damage": 19, "target_ids": [1]}
	for language: String in LANGUAGES:
		var contact := Presentation.event_message(Event.new("boss_contact", blast), language)
		check(
			contact.contains("21") and contact.contains("19"), "%s total: %s" % [language, contact]
		)
		var hurt := Presentation.event_message(Event.new("area_damage", area), language)
		check(
			hurt.contains("25") and not hurt.contains("Element") and not hurt.contains("Obiectul"),
			"%s the blast names the kind: %s" % [language, hurt]
		)
		var old := Event.new(
			"area_damage", {"element_id": 3, "cell": 4, "damage": 5, "target_ids": []}
		)
		check(
			not Presentation.event_message(old, language).contains("{"),
			"%s an older blast event still reads whole" % language
		)
	check(
		Presentation.event_message(Event.new("boss_contact", blast), "en").contains("mine"),
		"the contact line says mine"
	)


static func specialist_has_a_breed_name() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 42)
	game.s.kittens.append(KittenState.new(game.s.kittens.size(), 20, "specialist", "heavyweight"))
	for language: String in LANGUAGES:
		var view := Presentation.inspection(Session.new(game).inspect(), language)
		var seen := 0
		for kitten: Dictionary in view.kittens:
			check(kitten.has("breed_name"), "%s every kitten has a breed_name" % language)
			if kitten.role == "specialist":
				seen += 1
				check(
					not str(kitten.get("breed_line", "")).is_empty(),
					"%s a specialist explains why it has no breed" % language
				)
		check(seen == 1, "%s the specialist is listed" % language)


static func _text(key: String, language: String) -> String:
	return Presentation.text(key, language, {})


static func help_and_text_notes() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 42)
	for language: String in LANGUAGES:
		var help := Presentation.help(Guide.help(game, "CONCLAVE", false), language)
		var summary: String = help.summary
		check(summary.contains("unplug"), "%s help says what now means" % language)
		var concepts: Dictionary = help.concepts
		var boss: String = concepts.boss
		check(
			boss.contains("Chonkinator's stamina") or boss.contains("energia lui Chonkinator"),
			"%s the boss help scopes the leaving line to Chonkinator" % language
		)
		for command: Dictionary in help.commands:
			if command.op == "use":
				check(
					command.has("kind_phases") and not command.has("kind_phase_names"),
					"%s use lists the kind phases once" % language
				)
	var texts := {
		"r12_event.arrival_bonus": ["still paid", "oricum"],
		"r6_used.catnip_scent": ["go around", "ocolesc"],
		"r6_used.ebi_nigiri": ["shielded raccoon", "ratonilor cu scut"],
		"clarity_choice.difficulty.easier": ["travel time", "timp"],
		"event.vacuum_cord_exposed": ["ends the wave", "încheie valul"],
		"r8_alert.vacuum_cord_exposed": ["ends the wave", "încheie valul"],
	}
	for key: String in texts:
		for index in range(2):
			var language: String = LANGUAGES[index]
			var needle: String = texts[key][index]
			var line := Presentation.text(key, language, {})
			check(line.contains(needle), "%s %s says %s: %s" % [language, key, needle, line])
	var relocated := Event.new(
		"relocate", {"kind": "mine", "floor_number": 1, "id": 4, "cell": 55, "floor": 0}
	)
	for language: String in LANGUAGES:
		check(
			Presentation.event_message(relocated, language).contains("55"),
			"%s the relocate line names the cell" % language
		)


static func _boss_path_cell(game: Run) -> int:
	var preview: Dictionary = game.preview
	var route: Array = preview.route
	var last: Dictionary = route.back()
	var entry: int = last.entry
	var floor_state: FloorState = game.s.floors.back()
	var section_path := []
	var width := floor_state.width
	var cell := entry
	while cell % width < floor_state.goal % width:
		section_path.append(cell)
		cell += 1
	for candidate: int in section_path:
		var guard := game.ruleset.entrance_guard
		if (
			floor_state.buildable.has(candidate)
			and not Board.guarded(floor_state, candidate, guard)
		):
			return candidate
	return -1


static func placement_notes_and_preview() -> void:
	var game := Scenario.at_wave(10, Run.V1_RULES, 42)
	game.s.inventory["mine"] = 1
	game.s.inventory["wall"] = 1
	game.s.lookout = 1
	game = Scenario.reseat(game)
	var cell := _boss_path_cell(game)
	check(cell >= 0, "the boss path has a buildable cell")
	if cell < 0:
		return
	var before_preview: Dictionary = game.preview
	var before: Array = before_preview.get("route_structures", [])
	var reply := {}
	check(game.apply({"op": "place", "kind": "mine", "cell": cell}, false, reply) == "", "placed")
	var after_preview: Dictionary = game.preview
	var after: Array = after_preview.get("route_structures", [])
	var listed := false
	for row: Dictionary in after:
		var structures: Array = row.structures
		for structure: Dictionary in structures:
			if structure.cell == cell:
				listed = true
	check(listed, "a mine placed on the boss path is in the preview at once: %s" % [after])
	check(after.size() >= before.size(), "the preview follows the placement")
	# A wall that blocks the main route changes the routes and says so.
	var top: FloorState = game.s.floors.back()
	var wall_cell := -1
	var path: Array = game.routes.get("basic:%d" % top.entries[0], [])
	for index in range(1, path.size() - 1):
		var candidate: int = path[index]
		var guarded := Board.guarded(top, candidate, game.ruleset.entrance_guard)
		var legal := (
			Economy
			. command(game.s, {"op": "place", "kind": "wall", "cell": candidate}, true)
			. is_empty()
		)
		if top.buildable.has(candidate) and candidate != cell and not guarded and legal:
			wall_cell = candidate
			break
	check(wall_cell >= 0, "a buildable cell on the enemy route")
	if wall_cell < 0:
		return
	var wall_reply := {}
	check(
		game.apply({"op": "place", "kind": "wall", "cell": wall_cell}, false, wall_reply) == "",
		"the wall is placed"
	)
	var result: Dictionary = wall_reply.get("result", {})
	check(result.get("routes_changed", false) == true, "the wall changed the routes: %s" % [result])
	for language: String in LANGUAGES:
		var shown: Dictionary = Results.command_result("place", result, language)
		check(shown.has("routes_note"), "%s the place result carries the route note" % language)


static func destroyed_items_are_not_offered() -> void:
	var game := Scenario.at_wave(11, Run.V1_RULES, 42)
	var floor_state: FloorState = game.s.floors[0]
	var element := ElementState.new(901, "mine", floor_state.buildable[0], -1)
	floor_state.elements.append(element)
	Economy.destroy(game.s, floor_state, element, true, "boss")
	for action: Dictionary in game.actions():
		var ids: Array = action.get("id_choices", [])
		check(action.get("id") != 901 and not ids.has(901), "a destroyed id is not offered")


static func use_and_reroll_results() -> void:
	var game := Scenario.at_wave(11, Run.V1_RULES, 42)
	game.s.consumables["platform"] = 1
	game.s.consumables["comfort"] = 1
	game.s.comfort = 50
	var top: FloorState = game.s.floors.back()
	var cell := -1
	for index in range(top.width * top.height):
		if not top.buildable.has(index) and index != top.goal and not top.entries.has(index):
			cell = index
			if index % top.width > 0 and index % top.width < top.width - 1:
				break
	var platform := {}
	var error := game.apply({"op": "use", "kind": "platform", "cell": cell}, false, platform)
	if error == "":
		var platform_result: Dictionary = platform.result
		check(
			not platform_result.has("comfort"),
			"a platform result has no comfort: %s" % [platform_result]
		)
	var restored := {}
	check(game.apply({"op": "use", "kind": "comfort"}, false, restored) == "", "comfort is used")
	var restored_result: Dictionary = restored.result
	check(restored_result.has("comfort"), "the comfort result reports comfort")
	game.s.fish = 100
	var reroll := {}
	check(game.apply({"op": "reroll"}, false, reroll) == "", "reroll works")
	var reroll_result: Dictionary = reroll.result
	for language: String in LANGUAGES:
		var shown: Dictionary = Results.command_result("reroll", reroll_result, language)
		check(
			str(shown.get("unchanged_note", "")).contains(str(reroll_result.unchanged)),
			"%s the reroll explains unchanged" % language
		)


static func champion_route_in_preview() -> void:
	var game := Scenario.at_wave(17, Run.V1_RULES, 42, 4)
	game.s.achievements.treats = 20
	game = Scenario.reseat(game)
	check(
		game.apply({"op": "challenge", "boss": "squirrel_kingpin"}) == "", "the Kingpin is accepted"
	)
	var raw := Session.new(game).inspect()
	var preview: Dictionary = raw.preview
	var optional: Dictionary = preview.optional_boss
	var route: Array = optional.get("route", [])
	check(optional.get("route_type") == "smart", "the Kingpin's route type is listed")
	check(not route.is_empty(), "the Kingpin's route cells are listed")
	for language: String in LANGUAGES:
		var shown: Dictionary = Presentation.inspection(raw, language).preview
		var shown_optional: Dictionary = shown.optional_boss
		var note: String = shown_optional.get("route_note", "")
		check(
			note.contains("smart") and not note.contains("{"),
			"%s the preview explains the route: %s" % [language, note]
		)
