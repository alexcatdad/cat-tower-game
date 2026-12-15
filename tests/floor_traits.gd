extends RefCounted
## Floor traits (ruleset flag floor_traits): the seeded rolls, a choice's trait carried onto the
## chosen floor, each trait's effect, the legacy rules without traits, and saves.

const Run = preload("res://sim/run.gd")
const Board = preload("res://sim/board.gd")
const Combat = preload("res://sim/combat.gd")
const Economy = preload("res://sim/economy.gd")
const FloorTrait = preload("res://sim/floor_trait.gd")
const Modifiers = preload("res://sim/modifiers.gd")
const RunState = preload("res://sim/state/run_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ModifierState = preload("res://sim/state/modifier_state.gd")
const EconomyData = preload("res://definitions/economy.gd")
const TowerData = preload("res://definitions/tower.gd")
const Session = preload("res://game/session.gd")
const Presentation = preload("res://tools/presentation.gd")
const FloorTraitText = preload("res://tools/floor_trait_text.gd")
const Scenario = preload("res://tests/scenario.gd")

const LANGUAGES := ["en", "ro"]

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("FloorTraits: " + message)


static func run() -> Array:
	failures = []
	rolls()
	legacy_has_none()
	choice_carries_trait()
	cozy_and_sunny()
	drafty()
	cluttered()
	quiet()
	save_and_load()
	fast_forward()
	copy()
	return failures


## A run at the floor choice after wave 5: the wave is cleared by emptying its schedule.
static func _choice(rules: String, seed_value: int) -> Run:
	var game := Scenario.at_wave(5, rules, seed_value)
	game.apply({"op": "start_wave"})
	game.s.combat.schedule.clear()
	game.apply({"op": "step_ticks", "count": 1})
	return game


static func _offered(game: Run) -> Array[String]:
	var offered: Array[String] = []
	for choice in game.s.choices:
		offered.append(choice.trait_id)
	return offered


## Rolls depend on the seed, wave and offer alone, never repeat a trait within one floor choice,
## offer every trait somewhere and leave about a third of the offers bare.
static func rolls() -> void:
	var first := FloorTrait.roll(42, 6, 3)
	var second := FloorTrait.roll(42, 6, 3)
	check(first == second, "the same seed and wave must roll the same traits")
	var bare := 0
	var total := 0
	var seen := {}
	var variety := {}
	for seed_value in range(1, 301):
		var rolled := FloorTrait.roll(seed_value, 6, TowerData.FLOOR_CHOICES)
		check(rolled.size() == TowerData.FLOOR_CHOICES, "one trait entry per offer")
		variety[str(rolled)] = true
		var named: Array[String] = []
		for id in rolled:
			total += 1
			if id.is_empty():
				bare += 1
				continue
			check(TowerData.FLOOR_TRAITS.has(id), "%s must be a defined trait" % id)
			check(not named.has(id), "seed %d offered %s twice: %s" % [seed_value, id, rolled])
			named.append(id)
			seen[id] = true
	check(seen.size() == TowerData.FLOOR_TRAITS.size(), "every trait is offered: %s" % [seen])
	check(variety.size() > 20, "different seeds roll different traits")
	check(
		bare * 100 >= total * 28 and bare * 100 <= total * 46,
		"about a third of the offers are bare: %d of %d" % [bare, total]
	)
	check(
		(
			FloorTrait.roll(42, 6, 3) != FloorTrait.roll(42, 11, 3)
			or FloorTrait.roll(7, 6, 3) != FloorTrait.roll(7, 11, 3)
		),
		"the wave takes part in the roll"
	)
	for id: String in TowerData.FLOOR_TRAITS:
		var definition: Dictionary = TowerData.FLOOR_TRAITS[id]
		check(
			definition.has("weight") and definition.has("effects"), "%s lacks weight/effects" % id
		)


## The first floor has no trait, a floor choice rolls the choices' traits from the run's seed
## in the current rules, and the same choice carries no trait in the legacy rules, with the
## same layouts either way.
static func legacy_has_none() -> void:
	var legacy := _choice(Run.LEGACY_RULES, 42)
	var current := _choice(Run.RULES, 42)
	check(legacy.s.phase == "FLOOR_CHOICE" and current.s.phase == "FLOOR_CHOICE", "both at choice")
	check(
		legacy.s.floors[0].trait_id == "" and current.s.floors[0].trait_id == "",
		"the first floor has no trait"
	)
	check(_offered(legacy) == ["", "", ""], "legacy rules offer no traits")
	check(
		not JSON.stringify(legacy.s.to_dict()).contains('"trait"'),
		"legacy state must not carry trait keys"
	)
	var view: Dictionary = Session.new(legacy).inspect()
	var legacy_guide: Dictionary = view.floor_choice_guide
	var legacy_options: Array = legacy_guide.options
	var legacy_option: Dictionary = legacy_options[0]
	check(
		not view.has("floor_trait") and not legacy_option.has("trait"),
		"legacy inspection must not mention traits"
	)
	check(
		_offered(current) == FloorTrait.roll(current.s.seed, current.s.wave, 3),
		"the choices carry the seeded traits: %s" % [_offered(current)]
	)
	for index in range(3):
		var layout: Dictionary = legacy.s.choices[index].to_dict()
		var matching: Dictionary = current.s.choices[index].to_dict()
		matching.erase("trait")
		check(layout == matching, "traits must not shift the layouts (choice %d)" % index)


## Each choice shows its trait and a description; the chosen floor keeps its trait for the
## rest of the run and inspect shows it.
static func choice_carries_trait() -> void:
	var named_seen := 0
	for seed_value: int in [42, 7, 9]:
		for index in range(3):
			var game := _choice(Run.V1_RULES, seed_value)
			var offered := _offered(game)
			var session := Session.new(game)
			var view: Dictionary = session.inspect()
			var guide: Dictionary = view.floor_choice_guide
			var options: Array = guide.options
			var listed: Dictionary = options[index]
			var expected := offered[index] if not offered[index].is_empty() else "none"
			check(listed["trait"] == expected, "option %d shows %s" % [index, expected])
			for language: String in LANGUAGES:
				var shown := Presentation.inspection(session.inspect(), language)
				var shown_guide: Dictionary = shown.floor_choice_guide
				var shown_options: Array = shown_guide.options
				var row: Dictionary = shown_options[index]
				var line: String = row.get("trait_description", "")
				var summary: String = row.get("description", "")
				check(
					not line.is_empty() and not line.contains("{") and summary.contains(line),
					"%s option %d describes its trait: %s" % [language, index, line]
				)
			check(game.apply({"op": "choose_floor", "index": index}) == "", "choose floor")
			check(
				game.s.floors.back().trait_id == offered[index],
				"the chosen floor keeps its trait %s" % offered[index]
			)
			var after: Dictionary = Session.new(game).inspect()
			check(after.floor_trait == expected, "inspect shows the active floor's trait")
			if not offered[index].is_empty():
				named_seen += 1
				var floors: Array = after.floors
				var top: Dictionary = floors.back()
				check(top["trait"] == offered[index], "the floor's state carries its trait")
	check(named_seen > 0, "some chosen floors carried a trait")


static func _rookie_and_veteran() -> RunState:
	var s := RunState.new(415, 6)
	s.floors.append(Board.generate(123, 1))
	s.kittens.append(KittenState.new(0, 0))
	s.kittens.append(KittenState.new(1, EconomyData.VETERAN_XP))
	return s


static func _stats(s: RunState, kitten: int, floor_trait: String) -> Array[int]:
	var weapon := ElementState.new(5, "cannon", 0, kitten)
	var target := EnemyState.new(1, "mouse", 0, 50)
	return Combat._shot_stats(s, weapon, s.kittens[kitten], target, 0, 0, floor_trait)


## Cozy adds accuracy points to every weapon on the floor; sunny adds damage for rookie crews
## only. A trait never leaks into the remembered shots of another floor.
static func cozy_and_sunny() -> void:
	var s := _rookie_and_veteran()
	var plain_rookie := _stats(s, 0, "")
	var plain_veteran := _stats(s, 1, "")
	var cozy_rookie := _stats(s, 0, "cozy")
	var sunny_rookie := _stats(s, 0, "sunny")
	var sunny_veteran := _stats(s, 1, "sunny")
	check(cozy_rookie[1] == plain_rookie[1] + 5, "cozy: +5 accuracy: %s" % [cozy_rookie])
	check(cozy_rookie[2] == plain_rookie[2], "cozy leaves damage alone")
	check(sunny_rookie[2] == plain_rookie[2] + 2, "sunny: rookies +2 damage: %s" % [sunny_rookie])
	check(sunny_veteran[2] == plain_veteran[2], "sunny: veterans are not helped")
	check(sunny_rookie[1] == plain_rookie[1], "sunny leaves accuracy alone")
	check(_stats(s, 0, "") == plain_rookie, "a floor without a trait is unchanged afterwards")
	var target := EnemyState.new(1, "mouse", 0, 50)
	var modifiers := Combat.weapon_modifiers(s, s.kittens[0], target, 0, 0, "cozy")
	check(
		Modifiers.resolve("accuracy", 80, modifiers, 0) == 85,
		"weapon_modifiers must carry the trait's floor modifiers"
	)


static func _walker(kind: String, cells: Array[int]) -> EnemyState:
	var walker := EnemyState.new(1, kind, cells[0], 50)
	walker.path.assign(cells)
	walker.distance = cells.size() - 1
	return walker


## Drafty speeds mobs up by a tenth and each repelled mob pays a fish more.
static func drafty() -> void:
	var s := _rookie_and_veteran()
	Combat.prepare(s, {})
	var cells: Array[int] = [0, 1, 2, 3, 4]
	var mouse := _walker("bunny", cells)
	var base := Combat._speed(s, mouse, {})
	s.floors.back().trait_id = "drafty"
	var fast := Combat._speed(s, mouse, {})
	check(base == 100 and fast == 110, "drafty: 10%% faster mobs: %d to %d" % [base, fast])
	check(_pay("drafty") - _pay("") == 3, "drafty: each of 3 repelled mobs pays 1 more fish")
	check(_pay("cozy") == _pay(""), "other traits leave the pay alone")
	check(_pay("", Run.V1_RULES, 5) == 6, "V1: 5 kills pay 1 fish plus wave and arrival bonuses")
	check(_pay("drafty", Run.V1_RULES, 5) == 11, "V1: drafty still pays for every kill")
	check(_pay("", Run.LEGACY_RULES, 5) == 10, "Legacy: 5 kills still pay 5 fish")


static func _pay(trait_id: String, rules: String = Run.RULES, kills: int = 3) -> int:
	var game := Scenario.at_wave(6, rules, 42, 2)
	game.s.floors[1].trait_id = trait_id
	var before := game.s.fish
	game.apply({"op": "start_wave"})
	game.s.combat.schedule.clear()
	game.s.combat.kills = kills
	game.apply({"op": "step_ticks", "count": 1})
	return game.s.fish - before


## Cluttered slows mobs on wrappers by a quarter more and charges a fish to place a wall.
static func cluttered() -> void:
	var s := _rookie_and_veteran()
	Combat.prepare(s, {})
	var cells: Array[int] = [0, 1, 2, 3, 4]
	var mouse := _walker("bunny", cells)
	var wrapper := ElementState.new(9, "wrapper", 0)
	var tiles := {0: wrapper}
	var traits: Dictionary = EconomyData.element("wrapper").tile_speed
	var base_percent: int = traits.base
	var plain := Combat._speed(s, mouse, tiles)
	s.floors.back().trait_id = "cluttered"
	var slowed := Combat._speed(s, mouse, tiles)
	@warning_ignore("integer_division")
	var expected_slow: int = base_percent * 75 / 100
	check(plain == base_percent, "a wrapper slows to its percent: %d" % plain)
	check(slowed == expected_slow, "cluttered: wrappers slow 25%% more: %d" % slowed)
	check(
		Combat._speed(s, _walker("bunny", cells), {}) == 100,
		"cluttered leaves mobs on bare tiles alone"
	)
	var costs := {}
	for trait_id: String in ["", "cluttered"]:
		var game := Scenario.at_wave(6, Run.RULES, 42, 2)
		var floor: FloorState = game.s.floors[1]
		floor.trait_id = trait_id
		game.s.inventory["wall"] = 1
		game.s.fish = 10
		var cell := -1
		for candidate in floor.buildable:
			if (
				Economy.command(game.s, {"op": "place", "kind": "wall", "cell": candidate}, true)
				== ""
			):
				cell = candidate
				break
		check(cell >= 0, "a wall can be placed somewhere")
		if cell < 0:
			continue
		var place := {"op": "place", "kind": "wall", "cell": cell}
		if trait_id == "cluttered":
			game.s.fish = 0
			var before := game.state_hash()
			check(
				game.apply(place) == "insufficient_fish" and game.state_hash() == before,
				"a wall needs the extra fish and a refusal changes nothing"
			)
			game.s.fish = 10
		check(game.apply(place) == "", "the wall is placed")
		costs[trait_id] = 10 - game.s.fish
	check(costs.get("") == 0 and costs.get("cluttered") == 1, "walls cost +1 fish: %s" % [costs])


## Quiet halves the chance a mob injures a crew.
static func quiet() -> void:
	var plain := _injuries("")
	var calm := _injuries("quiet")
	check(plain > 0 and calm > 0 and calm < plain, "quiet: %d injuries against %d" % [calm, plain])
	check(calm * 10 <= plain * 7, "quiet halves the chance: %d against %d" % [calm, plain])


static func _injuries(trait_id: String) -> int:
	var s := _rookie_and_veteran()
	s.phase = "COMBAT"
	var floor := s.floors[0]
	floor.trait_id = trait_id
	Combat.prepare(s, Board.routes(floor))
	var cannon := ElementState.new(7, "cannon", floor.goal - 1, 0)
	floor.elements.append(cannon)
	var injuries := 0
	for id in range(400):
		s.kittens[0].injured_until = 0
		cannon.kitten = 0
		Combat._threaten_crews(s, floor, EnemyState.new(id, "crawler", floor.goal, 50))
		if s.kittens[0].injured_until > 0:
			injuries += 1
	return injuries


## A floor's trait survives a save, a snapshot restore and a state copy, choices included.
static func save_and_load() -> void:
	var game := _choice(Run.V1_RULES, 42)
	var copy := RunState.from_dict(game.s.to_dict(), game.ruleset)
	var copied: Array[String] = []
	for choice in copy.choices:
		copied.append(choice.trait_id)
	check(copied == _offered(game), "a copied state keeps the choices' traits")
	for pick in range(3):
		var chosen := _choice(Run.V1_RULES, 42)
		var offered := _offered(chosen)
		chosen.apply({"op": "choose_floor", "index": pick})
		var record := chosen.record()
		var snapshot: Dictionary = JSON.parse_string(JSON.stringify(record.snapshot))
		var restored := Run.new(42, Run.V1_RULES)
		check(restored.restore_snapshot(snapshot, 42), "the saved snapshot loads")
		check(
			(
				restored.s.floors.back().trait_id == offered[pick]
				and restored.state_hash() == chosen.state_hash()
			),
			"a restored run keeps the floor's trait %s" % offered[pick]
		)


## Quiet-tick fast-forward agrees with plain stepping on every trait's floor.
static func fast_forward() -> void:
	for trait_id: String in TowerData.FLOOR_TRAITS:
		check(
			_idle(trait_id, true) == _idle(trait_id, false),
			"%s: fast-forward must agree with stepping every tick" % trait_id
		)


static func _idle(trait_id: String, fast: bool) -> String:
	Combat.fast_forward_enabled = fast
	var game := Scenario.at_wave(6, Run.RULES, 4, 2)
	game.s.floors[1].trait_id = trait_id
	Scenario.reseat(game)
	game.apply({"op": "start_wave"})
	for _step in range(40):
		if game.s.phase != "COMBAT":
			break
		game.apply({"op": "step_ticks", "count": 97})
	Combat.fast_forward_enabled = true
	return "%d %s" % [game.s.tick, game.state_hash()]


## Every trait has English and Romanian copy that says what it does, and no stray placeholders.
static func copy() -> void:
	var ids: Array = TowerData.FLOOR_TRAITS.keys() + ["none"]
	for language: String in LANGUAGES:
		for id: String in ids:
			var title := FloorTraitText.name_of(id, language, Presentation.catalog())
			var line := FloorTraitText.describe(id, language, Presentation.catalog())
			check(
				not title.is_empty() and not title.begins_with("floor_trait."),
				"%s name of %s: %s" % [language, id, title]
			)
			check(
				(
					not line.is_empty()
					and not line.begins_with("floor_trait.")
					and not line.contains("{")
				),
				"%s description of %s: %s" % [language, id, line]
			)
