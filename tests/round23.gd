extends RefCounted
## Round 23 (blind playtest fixes, fourth pass): the comfort refill is announced with its before
## and after, each floor choice says its weapons-dormant consequence, item kinds accept display
## names, relocate carries the route notes of place, the kitten post shows both floor numbers,
## the victory describes human_prestige as optional and a weapon purchase states the free kittens.

const Run = preload("res://sim/run.gd")
const Event = preload("res://sim/event.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const Presentation = preload("res://tools/presentation.gd")
const Results = preload("res://tools/results.gd")
const Session = preload("res://game/session.gd")
const Board = preload("res://sim/board.gd")
const Layout = preload("res://sim/layout.gd")
const Scenario = preload("res://tests/scenario.gd")
const Events = preload("res://tests/events.gd")
const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Round23: " + message)


static func run() -> Array:
	failures = []
	comfort_refill_and_floor_choice()
	kind_display_names()
	relocate_notes()
	kitten_post_floor_number()
	victory_human_is_optional()
	buy_states_free_kittens()
	return failures


static func comfort_refill_and_floor_choice() -> void:
	var game := Scenario.at_wave(5, Run.V1_RULES, 42)
	game.s.comfort = 65
	check(game.apply({"op": "start_wave"}) == "", "the wave starts")
	# No enemies, so the wave ends at once with the comfort as it was.
	game.s.combat.schedule.clear()
	var guard := 0
	while game.s.phase == "COMBAT" and guard < 20000:
		game.apply({"op": "step_ticks", "count": 50})
		guard += 50
	check(game.s.phase == "FLOOR_CHOICE", "wave 5 ends in a floor choice: %s" % game.s.phase)
	var restored := Events.of(game.events, "comfort_restored")
	check(restored.size() == 1, "one comfort_restored event")
	if restored.size() == 1:
		var restored_event: Event = restored[0]
		var fields: Dictionary = restored_event.fields
		var from: int = fields.get("from", -1)
		check(from > 0 and from <= 65 and fields.get("to") == 100, "before and after: %s" % fields)
		for language: String in LANGUAGES:
			var message := Presentation.event_message(restored_event, language)
			check(
				message.contains(str(from)) and message.contains("100"),
				"%s the refill line gives both values: %s" % [language, message]
			)
	check(Events.schema_errors(game.events).is_empty(), "the events match the schema")
	for language: String in LANGUAGES:
		var view := Presentation.inspection(Session.new(game).inspect(), language)
		var guide: Dictionary = view.floor_choice_guide
		var options: Array = guide.options
		check(not options.is_empty(), "%s the choice has options" % language)
		for option: Dictionary in options:
			var note: String = option.get("after_choosing", "")
			check(
				note.contains("dormant") or note.contains("repaus"),
				"%s each option says the weapons go dormant: %s" % [language, note]
			)


static func kind_display_names() -> void:
	var cases := {
		"yarn ballista": "ballista",
		"Yarn Ballista": "ballista",
		"balistă cu ghemuri": "ballista",
		"feather lure": "lure",
		"cannon": "cannon",
		"nonsense": "nonsense"
	}
	for given: String in cases:
		var placed := Results.canonical_kind({"op": "place", "kind": given, "cell": 3})
		check(placed.kind == cases[given], "place accepts %s: %s" % [given, placed.kind])
	var used := Results.canonical_kind({"op": "use", "kind": "încetinire"})
	check(used.kind == "slow", "use accepts a Romanian display name: %s" % used.kind)
	var other := Results.canonical_kind({"op": "start_wave", "kind": "yarn ballista"})
	check(other.kind == "yarn ballista", "other commands are left as given")


static func relocate_notes() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 42)
	# The serpent layout: the shortest route runs along the north lane and east column, so the
	# southern branch (row 7) is off every route and a wall on row 1 sends enemies south.
	var serpent := Layout.floor_from("t1_serpent")
	game.s.floors[game.s.floors.size() - 1] = serpent
	var floor_state: FloorState = serpent
	var off_cell := 7 * serpent.width + 8
	var other_off := 7 * serpent.width + 9
	var path_cell := 1 * serpent.width + 6
	check(not Board.on_enemy_route(floor_state, off_cell), "the southern lane is off the routes")
	check(other_off >= 0 and path_cell >= 0, "the floor has cells on and off the routes")
	game.s.inventory["mine"] = 1
	game.s.inventory["wall"] = 1
	game.s.consumables["relocate"] = 3
	game = Scenario.reseat(game)
	var ids := {}
	for kind: String in ["mine", "wall"]:
		var placed := {}
		var cell := off_cell if kind == "mine" else other_off
		check(game.apply({"op": "place", "kind": kind, "cell": cell}, false, placed) == "", kind)
		var placed_result: Dictionary = placed.result
		ids[kind] = placed_result.id
	var moved := {}
	var error := game.apply({"op": "relocate", "id": ids.mine, "cell": path_cell}, false, moved)
	check(error == "", "the mine is relocated: %s" % error)
	var moved_result: Dictionary = moved.get("result", {})
	check(moved_result.get("on_enemy_route") == true, "the new cell is on a route")
	var back := {}
	game.apply({"op": "relocate", "id": ids.mine, "cell": off_cell}, false, back)
	var back_result: Dictionary = back.get("result", {})
	check(back_result.get("on_enemy_route") == false, "the old cell is off the routes")
	var walled := {}
	game.apply({"op": "relocate", "id": ids.wall, "cell": path_cell}, false, walled)
	var walled_result: Dictionary = walled.get("result", {})
	check(walled_result.get("routes_changed") == true, "a wall on the path changes the routes")
	for language: String in LANGUAGES:
		var shown: Dictionary = Results.command_result("relocate", walled_result, language)
		check(shown.has("routes_note"), "%s relocate carries routes_note" % language)
		check(shown.has("route_note"), "%s relocate carries the on-route note" % language)


static func kitten_post_floor_number() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 42)
	game.s.inventory["cannon"] = 1
	game = Scenario.reseat(game)
	var floor_state: FloorState = game.s.floors.back()
	check(
		game.apply({"op": "place", "kind": "cannon", "cell": floor_state.buildable[0]}) == "",
		"the cannon is placed"
	)
	var found := false
	var view := Session.new(game).inspect()
	var kittens: Array = view.kittens
	for kitten: Dictionary in kittens:
		if kitten.has("post"):
			var post: Dictionary = kitten.post
			found = true
			var index: int = post.floor
			check(post.floor_number == index + 1, "the post shows both: %s" % [post])
	check(found, "a kitten crews the cannon")


static func victory_human_is_optional() -> void:
	var game := Scenario.at_wave(25, Run.V1_RULES, 42, 5)
	game.s.phase = "VICTORY"
	game = Scenario.reseat(game)
	for language: String in LANGUAGES:
		var view := Presentation.inspection(Session.new(game).inspect(), language)
		var human: Dictionary = view.get("human", {})
		var text: String = human.get("description", "")
		check(
			text.contains("optional") or text.contains("opțional"),
			"%s the victory calls human_prestige optional: %s" % [language, text]
		)


static func buy_states_free_kittens() -> void:
	var game := Scenario.at_wave(3, Run.V1_RULES, 42)
	game.s.fish = 1000
	game.s.inventory.clear()
	game.s.shop[0] = "cannon"
	game.s.shop[1] = "mine"
	var weapon := {}
	var buy_error := game.apply({"op": "buy", "index": 0}, false, weapon)
	check(buy_error == "", "the cannon is bought: %s" % buy_error)
	var bought: Dictionary = weapon.result
	check(bought.has("idle_kittens"), "a weapon purchase states the free kittens")
	var wall := {}
	check(game.apply({"op": "buy", "index": 1}, false, wall) == "", "the mine is bought")
	var wall_result: Dictionary = wall.result
	check(not wall_result.has("idle_kittens"), "a mine needs no crew")
	for language: String in LANGUAGES:
		var shown: Dictionary = Results.command_result("buy", bought, language)
		var note: String = shown.get("crew_note", "")
		check(note.contains(str(bought.idle_kittens)), "%s the crew note gives it" % language)
