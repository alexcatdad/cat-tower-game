extends RefCounted
## Pack up: a dormant floor's weapon or trap goes to storage for scrap and keeps its level.

const Run = preload("res://sim/run.gd")
const Records = preload("res://game/records.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Event = preload("res://sim/event.gd")
const Scenario = preload("res://tests/scenario.gd")
const ElementState = preload("res://sim/state/element_state.gd")

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("PackUp: " + message)


static func run() -> Array:
	failures = []
	automatic_recovery()
	costs_and_levels()
	errors()
	legacy_rejects()
	round_trip_and_replay()
	return failures


## A V1 Conclave on wave 6 (floors 0 and 1) with a cannon of the given level on floor 0.
static func _setup(level: int, scrap: int = 10) -> Run:
	var game := Scenario.at_wave(6, Run.V1_RULES)
	var s := game.s
	var cannon := ElementState.new(s.next_element_id, "cannon", s.floors[0].buildable[0], -1)
	cannon.level = level
	s.next_element_id += 1
	s.floors[0].elements.append(cannon)
	s.stock.scrap = scrap
	return Scenario.reseat(game)


static func _cannon(game: Run, floor_index: int = 0) -> ElementState:
	for element in game.s.floors[floor_index].elements:
		if element.kind == "cannon" and element.level >= 1:
			return element
	return null


static func automatic_recovery() -> void:
	var game := Scenario.at_wave(5, Run.V1_RULES)
	var floor := game.s.floors[0]
	var stations := floor.elements.size()
	var kinds: Array[String] = ["cannon", "mine", "cannon"]
	for i in range(kinds.size()):
		var item := ElementState.new(game.s.next_element_id, kinds[i], floor.buildable[i], -1)
		game.s.next_element_id += 1
		item.level = i + 1
		if i == 0:
			item.kitten = 0
			item.manual = true
		floor.elements.append(item)
	game.s.capacity = Economy.inventory_used(game.s.inventory)
	game.s.stock.scrap = 0
	game = Scenario.reseat(game)
	var before: int = game.s.inventory.get("cannon", 0)
	check(game.apply({"op": "start_wave"}).is_empty(), "wave five starts")
	game.s.combat.schedule.clear()
	game.apply({"op": "step_ticks", "count": 10000})
	check(game.s.phase == "FLOOR_CHOICE", "recovery happens before choosing the next room")
	check(game.s.floors[0].elements.size() == stations, "stations stay on the cleared floor")
	check(game.s.inventory.get("cannon", 0) == before + 2, "full storage accepts both cannons")
	check(game.s.stored_levels.get("cannon") == [3, 1], "the strongest cannon is first")
	check(game.s.stored_levels.get("mine") == [2], "traps retain upgrades")
	check(Economy.storage_used(game.s) == game.s.capacity, "recovery uses no shop slots")
	var returned := 0
	for event in game.events:
		if event.code == "packed_up":
			returned += 1
			check(event.fields.scrap_spent == 0, "automatic packing is free")
	check(returned == 3, "one event per recovered defender")
	var decoded := Records.decode(JSON.parse_string(JSON.stringify(game.record(), "", false)))
	check(decoded.has("game"), "floor choice loads with recovered gear")
	if not decoded.has("game"):
		return
	var loaded: Run = decoded.game
	check(loaded.apply({"op": "choose_floor", "index": 0}).is_empty(), "start the next room")
	check(
		loaded.s.inventory.get("cannon", 0) == before + 2, "choosing a room never duplicates gear"
	)
	var cell := loaded.s.floors[1].buildable[-1]
	check(loaded.apply({"op": "place", "kind": "cannon", "cell": cell}).is_empty(), "redeploy")
	check(loaded.s.recovered.get("cannon") == 1, "placing spends one recovered copy")
	check(
		Economy.storage_used(loaded.s) == loaded.s.capacity, "redeployment keeps occupancy stable"
	)
	var restored := _cannon(loaded, 1)
	check(restored != null and restored.level == 3, "redeployed cannon keeps its upgrades")


static func costs_and_levels() -> void:
	for level in range(1, EconomyData.MAX_EQUIPMENT_LEVEL + 1):
		var game := _setup(level)
		var element := _cannon(game)
		var price := (
			EconomyData.PACK_UP_BASE_SCRAP + EconomyData.PACK_UP_SCRAP_PER_LEVEL * (level - 1)
		)
		check(price == level, "scrap cost is 1 + (level - 1): %d" % price)
		var before_scrap: int = game.s.stock.scrap
		var before_stored: int = game.s.inventory.get("cannon", 0)
		var feedback := {}
		var error := game.apply({"op": "pack_up", "floor": 0, "id": element.id}, false, feedback)
		check(error.is_empty(), "L%d packs up: %s" % [level, error])
		check(game.s.stock.scrap == before_scrap - price, "L%d pays %d scrap" % [level, price])
		check(game.s.inventory.get("cannon", 0) == before_stored + 1, "L%d is stored" % level)
		check(_cannon(game) == null or _cannon(game).id != element.id, "L%d left its floor" % level)
		var result: Dictionary = feedback.get("result", {})
		check(
			result.get("scrap_spent") == price and result.get("level") == level,
			"reply: %s" % result
		)
		var last: Event = game.events.back()
		check(last.code == "packed_up", "packed_up is emitted: %s" % last.code)
		check(last.fields.scrap_left == game.s.stock.scrap, "packed_up reports the scrap left")
		# It comes back at its level, on the newest floor.
		var cell: int = game.s.floors[1].buildable[-1]
		var placed := game.apply({"op": "place", "floor": 1, "kind": "cannon", "cell": cell})
		check(placed.is_empty(), "L%d is placed again: %s" % [level, placed])
		var back := _cannon(game, 1)
		check(back != null and back.level == level, "L%d keeps its level when placed" % level)
		check(game.s.stored_levels.is_empty(), "the stored level is used up")


static func errors() -> void:
	var game := _setup(2, 1)
	var id := _cannon(game).id
	var unchanged := game.state_hash()
	check(
		game.apply({"op": "pack_up", "floor": 0, "id": id}) == "insufficient_resources",
		"scrap short"
	)
	var feedback := {}
	game.apply({"op": "pack_up", "floor": 0, "id": id}, false, feedback)
	var details: Dictionary = feedback.get("details", {})
	var scrap: Dictionary = details.get("scrap", {})
	check(scrap.get("required") == 2 and scrap.get("missing") == 1, "scrap details: %s" % [details])
	game.s.stock.scrap = 5
	var newest := ElementState.new(
		game.s.next_element_id, "cannon", game.s.floors[1].buildable[0], -1
	)
	game.s.next_element_id += 1
	game.s.floors[1].elements.append(newest)
	game = Scenario.reseat(game)
	check(
		game.apply({"op": "pack_up", "floor": 1, "id": newest.id}) == "active_floor", "newest floor"
	)
	check(
		game.apply({"op": "pack_up", "id": newest.id}) == "active_floor", "floor defaults to newest"
	)
	check(game.apply({"op": "pack_up", "floor": 9, "id": id}) == "invalid_floor", "unknown floor")
	check(game.apply({"op": "pack_up", "floor": 0, "id": 9999}) == "invalid_element", "unknown id")
	var station: ElementState = null
	for element in game.s.floors[0].elements:
		if EconomyData.is_station(element.kind):
			station = element
	check(station != null, "the first floor has a station")
	if station != null:
		check(
			game.apply({"op": "pack_up", "floor": 0, "id": station.id}) == "station_kind",
			"stations stay"
		)
	var free_cell := -1
	for cell: int in game.s.floors[0].buildable:
		if not game.s.floors[0].elements.any(func(e: ElementState) -> bool: return e.cell == cell):
			free_cell = cell
			break
	var barricade := ElementState.new(9001, "wall", free_cell)
	game.s.floors[0].elements.append(barricade)
	check(
		game.apply({"op": "pack_up", "floor": 0, "id": 9001}) == "barricade_kind",
		"barricades are demolished, not packed up"
	)
	game.s.floors[0].elements.erase(barricade)
	game.s.inventory.clear()
	game.s.inventory["wall"] = game.s.capacity
	game = Scenario.reseat(game)
	check(game.apply({"op": "pack_up", "floor": 0, "id": id}) == "storage_full", "storage full")
	check(
		game.s.floors[0].elements.any(func(e: ElementState) -> bool: return e.id == id),
		"refusals change nothing"
	)
	var wave := Scenario.at_wave(6, Run.V1_RULES)
	wave.s.phase = "COMBAT"
	check(wave.apply({"op": "pack_up", "floor": 0, "id": 0}) == "wrong_phase", "wrong phase")
	check(unchanged != "", "hash reads")


static func legacy_rejects() -> void:
	var game := Scenario.at_wave(6, Run.LEGACY_RULES)
	var element: ElementState = game.s.floors[0].elements[0]
	check(
		game.apply({"op": "pack_up", "floor": 0, "id": element.id}) == "unknown_command",
		"the v0.1 rules do not have pack_up"
	)
	check(not game.s.to_dict().has("stored_levels"), "legacy state carries no stored levels")


static func round_trip_and_replay() -> void:
	var game := _setup(3)
	var id := _cannon(game).id
	check(game.apply({"op": "pack_up", "floor": 0, "id": id}).is_empty(), "packs up")
	var record := game.record()
	var decoded := Records.decode(JSON.parse_string(JSON.stringify(record, "", false)))
	check(decoded.has("game"), "the record decodes: %s" % [decoded.keys()])
	var loaded: Run = decoded.game
	check(loaded.s.stored_levels == game.s.stored_levels, "stored levels survive a save")
	check(loaded.state_hash() == game.state_hash(), "a replay reaches the same state")
	var cell: int = loaded.s.floors[1].buildable[-1]
	loaded.apply({"op": "place", "floor": 1, "kind": "cannon", "cell": cell})
	check(_cannon(loaded, 1).level == 3, "the level is kept after loading")
	# A state saved before pack_up existed loads with no stored levels.
	var old := game.s.to_dict()
	old.erase("stored_levels")
	check(
		Run.new(1, Run.V1_RULES).restore_snapshot(
			{
				"state": old,
				"preview": game.preview,
				"routes": game.routes,
				"hash": JSON.stringify(old, "", true).sha256_text()
			},
			game.s.seed
		),
		"an older save loads"
	)
