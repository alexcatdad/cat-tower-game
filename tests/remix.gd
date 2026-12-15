extends RefCounted
## Human prestige remix: generation 1 and later change the starting kit, the shop, the enemy mix and
## the difficulty from (seed, generation) alone; generation 0 is untouched.

const Run = preload("res://sim/run.gd")
const Records = preload("res://game/records.gd")
const Combat = preload("res://sim/combat.gd")
const CombatData = preload("res://definitions/combat.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyData = preload("res://definitions/economy.gd")
const RunState = preload("res://sim/state/run_state.gd")
const Remix = preload("res://sim/remix.gd")
const Presentation = preload("res://tools/presentation.gd")
const Scenario = preload("res://tests/scenario.gd")
const WavePlan = preload("res://sim/wave_plan.gd")

## A seed whose generations 1 and 2 differ in kit, catalogue and featured enemy.
const SEED := 1

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Remix: " + message)


static func run() -> Array:
	failures = []
	generation_zero_is_unchanged()
	facts_are_deterministic_and_differ()
	catalogue_rules()
	kit_and_shop()
	featured_enemy()
	difficulty_scaling()
	round_trip_and_replay()
	prestige_command()
	return failures


## A V1 tower of this generation, built the way the prestige command builds it.
static func _tower(seed_value: int, generation: int) -> Run:
	var game := Run.new(seed_value, Run.V1_RULES)
	game._initialize_tower(seed_value, generation)
	return game


static func generation_zero_is_unchanged() -> void:
	var game := Run.new(SEED, Run.V1_RULES)
	var stations: Array[String] = []
	for element in game.s.floors[0].elements:
		stations.append(element.kind)
	check(stations == ["kitchen", "cardboard"], "generation 0 keeps the standard starting stations")
	check(game.s.inventory.get("cannon", 0) == 2, "generation 0 keeps its starting cannons")
	check(not game.inspect().has("prestige_remix"), "generation 0 inspection has no remix facts")
	check(
		(
			WavePlan.regular_budget(game.s)
			== (
				(CombatData.WAVE_BUDGET_BASE + CombatData.WAVE_BUDGET_PER_WAVE)
				* CombatData.V1_BUDGET_PERCENT
				/ 100
			)
		),
		"generation 0 keeps the regular budget"
	)
	game.s.wave = 10
	var boss: Dictionary = game.s.encounter().actors[0]
	check(boss.stamina == CombatData.V1_CHONKINATOR_STAMINA, "generation 0 keeps boss stamina")


static func facts_are_deterministic_and_differ() -> void:
	var rules := Run.new(SEED, Run.V1_RULES).ruleset
	var first := Remix.facts(SEED, 1, rules)
	var second := Remix.facts(SEED, 2, rules)
	check(first == Remix.facts(SEED, 1, rules), "generation 1 facts repeat for one seed")
	check(second == Remix.facts(SEED, 2, rules), "generation 2 facts repeat for one seed")
	check(first.stations != second.stations, "starting stations differ between generations")
	check(first.excluded != second.excluded, "excluded shop kinds differ between generations")
	check(first.featured != second.featured, "the featured enemy differs between generations")
	check(first.weapons != second.weapons, "starting weapons differ between generations")
	var drawn: Array = first.stations
	check(drawn.size() == 2 and drawn[0] != drawn[1], "two distinct starting stations are drawn")
	check(first.difficulty_percent == 10 and second.boss_percent == 20, "percents grow by 10")


static func catalogue_rules() -> void:
	var rules := Run.new(SEED, Run.V1_RULES).ruleset
	for seed_value in range(1, 65):
		for generation in range(1, 7):
			var excluded := Remix.excluded(seed_value, generation, rules)
			var distinct := excluded.size() == EconomyData.PRESTIGE_CATALOG_EXCLUDES
			for kind in excluded:
				var profile: Dictionary = CombatData.WEAPONS.get(kind, {})
				distinct = (
					distinct
					and not EconomyData.has_tag(kind, "first_offer")
					and not profile.get("hits_flying", false)
					and excluded.count(kind) == 1
				)
			check(distinct, "excluded kinds are two distinct non-starter, non-anti-air kinds")


static func kit_and_shop() -> void:
	for generation: int in [1, 2]:
		var game := _tower(SEED, generation)
		var facts := Remix.facts(game.s.seed, generation, game.ruleset)
		var stations: Array[String] = []
		for element in game.s.floors[0].elements:
			stations.append(element.kind)
		check(stations == facts.stations, "generation %d places its drawn stations" % generation)
		var weapons: Dictionary = facts.weapons
		var holds_weapons := true
		for kind: String in weapons:
			holds_weapons = holds_weapons and game.s.inventory.get(kind, 0) >= weapons[kind]
		check(holds_weapons, "generation %d stocks its drawn weapon" % generation)
		check(
			game.s.kittens.size() == 4 and game.s.fish == 22 and game.s.wave == 1,
			"generation %d starts with no power carried over" % generation
		)
		var sold := {}
		for wave in range(1, 13):
			for reroll in range(3):
				game.s.wave = wave
				game.s.shop_wave = 0
				game.s.rerolls = reroll
				Economy._refresh(game.s)
				for offer in game.s.shop:
					sold[offer] = true
		for kind: String in facts.excluded:
			check(not sold.has(kind), "generation %d never sells %s" % [generation, kind])
		check(sold.has("cannon") or sold.has("sling"), "a starter weapon stays on sale")
		check(sold.size() > 4, "the remixed shop still sells a varied catalogue")


static func featured_enemy() -> void:
	var rules := Run.new(SEED, Run.V1_RULES).ruleset
	var share := 0.0
	var other_share := 0.0
	var early := true
	for seed_value in range(1, 41):
		var game := _tower(seed_value, 1)
		var featured := Remix.featured(game.s.seed, 1, rules)
		var kinds_by_wave: Array = []
		for wave in range(1, 11):
			kinds_by_wave.append(WavePlan._draw_kinds(game.s, wave))
		check(kinds_by_wave == _redraw(game.s), "wave draws repeat for one tower")
		var seen_by_three := false
		for wave in range(1, 4):
			var kinds: Array = kinds_by_wave[wave - 1]
			seen_by_three = seen_by_three or kinds.has(featured)
		early = early and seen_by_three
		var drawn: Array = kinds_by_wave[9]
		var featured_count := drawn.count(featured)
		share += float(featured_count) / drawn.size()
		for kind: String in ["mouse", "bunny", "raccoon", "shielded", "moth", "squirrel", "gecko"]:
			if kind != featured:
				other_share += float(drawn.count(kind)) / drawn.size() / 6.0
	check(early, "the featured enemy debuts by wave 3")
	check(share > other_share * 1.4, "the featured enemy is drawn clearly more often")


static func _redraw(s: RunState) -> Array:
	var again: Array = []
	for wave in range(1, 11):
		again.append(WavePlan._draw_kinds(s, wave))
	return again


static func difficulty_scaling() -> void:
	# Wave 4's regular budget is 19 + 3 * 4 = 31 before the prestige percent, then V1's 135 percent
	# (31 * 135 / 100 = 41, and the same for each prestige step: 34 -> 45, 37 -> 49, ...).
	var expected := {0: 41, 1: 45, 2: 49, 3: 54, 4: 58, 5: 62, 6: 62, 9: 62}
	var boss := {0: 1450, 1: 1595, 2: 1740, 5: 2175, 8: 2175}
	var vacuum := {0: 1650, 1: 1815, 5: 2475, 7: 2475}
	for generation: int in expected:
		var game := _tower(SEED, generation)
		game.s.wave = 4
		check(
			WavePlan.regular_budget(game.s) == expected[generation],
			"generation %d regular budget" % generation
		)
	for generation: int in boss:
		var game := _tower(SEED, generation)
		game.s.wave = CombatData.V1_CHONKINATOR_WAVE
		var actor: Dictionary = game.s.encounter().actors[0]
		check(actor.stamina == boss[generation], "generation %d Chonkinator stamina" % generation)
	for generation: int in vacuum:
		var game := _tower(SEED, generation)
		game.s.wave = CombatData.V1_FINAL_WAVE
		var actor: Dictionary = game.s.encounter().actors[0]
		check(actor.stamina == vacuum[generation], "generation %d Vacuum stamina" % generation)


static func round_trip_and_replay() -> void:
	var game := _tower(SEED, 2)
	var inspected := game.inspect()
	check(inspected.prestige_remix.generation == 2, "inspection states the generation's remix")
	var english := Presentation.inspection(game.inspect(), "en")
	var romanian := Presentation.inspection(game.inspect(), "ro")
	var english_text: String = english.prestige_remix.description
	check(
		english_text.contains("20%") and english_text != romanian.prestige_remix.description,
		"the remix is described in both languages"
	)
	check(game.apply({"op": "start_wave"}).is_empty(), "a remixed wave starts")
	check(game.apply({"op": "step_ticks", "count": 200}).is_empty(), "a remixed wave runs")
	var restored := Records.reconstruct(JSON.parse_string(JSON.stringify(game.record())))
	check(
		restored != null and restored.state_hash() == game.state_hash(),
		"a prestiged tower survives a save and load"
	)
	if restored != null:
		check(restored.inspect() == game.inspect(), "a restored tower inspects the same")
	var twin := _tower(SEED, 2)
	twin.apply({"op": "start_wave"})
	twin.apply({"op": "step_ticks", "count": 200})
	check(twin.state_hash() == game.state_hash(), "the same seed and generation replay identically")


## The prestige command itself: the event and the new tower state the same facts.
static func prestige_command() -> void:
	var game := Scenario.at_wave(23, Run.V1_RULES)
	for _wave in range(2):
		game.apply({"op": "start_wave"})
		game.s.combat.schedule.clear()
		game.apply({"op": "step_ticks", "count": 1})
	Scenario.vacuum_to_cord(game)
	check(game.apply({"op": "unplug"}).is_empty(), "the Vacuum can be unplugged")
	check(game.apply({"op": "human_prestige"}).is_empty(), "a V1 victory allows prestige")
	var facts := Remix.facts(game.s.seed, 1, game.ruleset)
	var event: Dictionary = Presentation.events(game.events, "en").back()
	var args: Array = event.args
	check(
		args == [1, facts.featured, facts.excluded, facts.stations, 10, 10],
		"the prestige event carries the remix facts"
	)
	var message: String = event.message
	check(message.contains("10%"), "the prestige event describes the difficulty percent")
	check(game.inspect().prestige_remix == facts, "inspection states the same facts")
