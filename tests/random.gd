extends RefCounted
## The sim's own randomness (sim/random.gd): golden vectors for the generator, one board
## layout and one shop, and the independence of per-entity draws.
##
## The golden values were computed independently (plain Python integers) from the
## algorithm documented in sim/random.gd. A change to any of them changes every seed's
## outcome: bump Rulesets.RNG_VERSION and re-baseline instead of editing them.

const Random = preload("res://sim/random.gd")
const Board = preload("res://sim/board.gd")
const Combat = preload("res://sim/combat.gd")
const Data = preload("res://definitions/combat.gd")
const Rulesets = preload("res://definitions/rulesets.gd")
const Run = preload("res://sim/run.gd")
const RunState = preload("res://sim/state/run_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const Event = preload("res://sim/event.gd")

static var failures: Array = []


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("Random: " + message)


static func run() -> Array:
	failures = []
	golden_vectors()
	rendezvous_picks()
	golden_board()
	golden_shop()
	weapon_rolls_are_independent()
	injury_rolls_are_independent()
	return failures


static func golden_vectors() -> void:
	check(Random.VERSION == 2 and Rulesets.RNG_VERSION == 2, "the RNG revision must be 2")
	var mixed: Array = []
	for x: int in [0, 1, 2, 42, 0xFFFF_FFFF, 0x8000_0000]:
		mixed.append(Random.mix32(x))
	check(
		mixed == [0, 1753845952, 3507691905, 388445122, 1734902346, 3427483940],
		"mix32 vectors: %s" % [mixed]
	)
	var keys: Array = []
	for name: String in ["", "a", "shot", "layout"]:
		keys.append(Random.stream_key(name))
	check(
		keys == [1947474976, 1817065451, 2030290722, 2155915703], "stream key vectors: %s" % [keys]
	)
	var derived := [
		Random.derive(42, "shot"),
		Random.derive(42, "shot", [1, 5, 0]),
		Random.derive(-7, "layout", [3]),
		Random.derive(2_147_483_647, "shop", [15, 2]),
		Random.derive(-2_147_483_648, "prestige", [1])
	]
	check(
		derived == [589957270, 1046244053, 1159121026, 3500301318, 2323771972],
		"derive vectors: %s" % [derived]
	)
	var sequence := Random.sequence(42, "layout", [1])
	var draws: Array = []
	for _index in range(5):
		draws.append(sequence.next())
	check(
		draws == [3567153992, 4141514027, 786576571, 2577603296, 4093334131],
		"sequence vectors: %s" % [draws]
	)
	sequence = Random.sequence(42, "layout", [1])
	var below: Array = []
	for _index in range(10):
		below.append(sequence.below(100))
	check(below == [83, 96, 18, 60, 95, 62, 61, 81, 91, 5], "below(100) vectors: %s" % [below])
	check(
		(
			Random.signed32(Random.derive(42, "prestige", [1])) == 1290155224
			and Random.signed32(0xFFFF_FFFF) == -1
		),
		"signed32 vectors"
	)
	# 16-bit-half multiplication must equal true 32-bit wrapping multiplication.
	check(
		(
			Random.mul32(0xFFFF_FFFF, 0xFFFF_FFFF) == 1
			and Random.mul32(0x8000_0000, 2) == 0
			and Random.mul32(0x1234_5678, 0x9ABC_DEF0) == 0x242D_2080
		),
		"mul32 vectors"
	)
	# The linear derivations this replaces correlated (seed, wave + 1) with (seed + 104729, wave).
	check(
		(
			Random.derive(1, Random.WAVE_ROSTER, [2, 0])
			!= Random.derive(1 + 104_729, Random.WAVE_ROSTER, [1, 0])
		),
		"shifted seeds and waves must not share draws"
	)


static func rendezvous_picks() -> void:
	var ids := ["cannon", "sling", "mine", "academy", "toy"]
	var key := Random.derive(42, Random.SHOP, [1, 0, 1])
	var ranked := Random.ranked(key, ids)
	var reversed := ids.duplicate()
	reversed.reverse()
	check(
		ranked == Random.ranked(key, reversed) and Random.pick(key, ids) == ranked[0],
		"picks must not depend on the order of the ids"
	)
	check(ranked == ["mine", "sling", "cannon", "academy", "toy"], "ranked vector: %s" % [ranked])
	# An added id moves into the ranking at its own score; everything else keeps its order.
	var extended := Random.ranked(key, ids + ["zz_new_element"])
	extended.erase("zz_new_element")
	check(extended == ranked, "adding an id must not reorder the others")
	var counts := {}
	for seed_value in range(2_000):
		var picked := Random.pick(Random.derive(seed_value, "test"), ids)
		counts[picked] = counts.get(picked, 0) + 1
	for id: String in ids:
		var count: int = counts.get(id, 0)
		check(count > 330 and count < 470, "picks must be uniform: %s" % [counts])


static func golden_board() -> void:
	var floor := Board.generate(42, 3)
	check(
		(
			floor.width == 12
			and floor.height == 8
			and floor.entries == [48, 24, 72]
			and floor.goal == 58
			and floor.slots == 6
			and floor.buildable.size() == 51
		),
		"seed 42 level 3 layout: %s" % [floor.to_dict()]
	)
	check(
		(
			JSON.stringify(floor.to_dict(), "", true).sha256_text()
			== "20467c113643a9f86813c240c3c2d1e11c3f4f38a990a4cf0167dc2b4bd9fcec"
		),
		(
			"seed 42 level 3 layout digest: %s"
			% JSON.stringify(floor.to_dict(), "", true).sha256_text()
		)
	)


static func golden_shop() -> void:
	var game := Run.new(42)
	check(
		game.s.shop == ["cannon", "wrapper", "mine", "infirmary"],
		"seed 42 wave 1 shop: %s" % [game.s.shop]
	)
	var mines: int = game.s.inventory.get("mine", 0)
	check(
		mines == 1 and not game.s.inventory.has("sling"),
		"seed 42 starting extra: %s" % [game.s.inventory]
	)


## A weapon's hit/miss sequence, by shot number, in one wave on a fixed board.
static func _hits(extra: bool, extra_first: bool) -> Dictionary:
	var s := RunState.new(415, 3)
	s.floors.append(Board.generate(123, 1))
	s.kittens.append(KittenState.new(0, 0))
	s.kittens.append(KittenState.new(1, 0))
	var floor := s.floors[0]
	var routes := Board.routes(floor)
	Combat.prepare(s, routes)
	var path: Array = routes["basic:%d" % floor.entries[0]]
	@warning_ignore("integer_division")
	var middle := path.size() / 2
	var watched_cell: int = path[middle]
	var watched := ElementState.new(5, "cannon", watched_cell, 0)
	floor.elements.append(watched)
	if extra:
		var other_cell: int = path[middle + 1]
		var other := ElementState.new(9, "sling", other_cell, 1)
		if extra_first:
			floor.elements.push_front(other)
		else:
			floor.elements.append(other)
	var hits: Array = []
	var other_shots := 0
	for _tick in range(4_000):
		s.tick += 1
		s.kittens[0].xp = 0  # Keep the watched crew a rookie, so one accuracy applies.
		var outcome := Combat.tick(s, routes)
		for event: Event in s.events:
			if event.code == "shot" and event.value("weapon_id") == 5:
				hits.append(event.value("hit"))
			elif event.code == "shot":
				other_shots += 1
		s.events.clear()
		if not outcome.is_empty():
			break
	return {"hits": hits, "other_shots": other_shots, "state": s}


static func weapon_rolls_are_independent() -> void:
	var alone := _hits(false, false)
	var hits: Array = alone.hits
	var accuracy: int = Data.WEAPONS.cannon.accuracy_percent
	var alone_state: RunState = alone.state
	var expected: Array = []
	for shot in range(hits.size()):
		expected.append(Combat.shot_roll(alone_state, 5, shot) < accuracy)
	check(hits.size() >= 10 and hits == expected, "a weapon's hits must follow its own shot rolls")
	for extra_first: bool in [false, true]:
		var crowded := _hits(true, extra_first)
		var crowded_hits: Array = crowded.hits
		var crowded_other_shots: int = crowded.other_shots
		var shared := mini(hits.size(), crowded_hits.size())
		check(
			crowded_other_shots > 0 and shared >= 10,
			"the extra weapon must fire alongside the watched one"
		)
		check(
			crowded_hits.slice(0, shared) == hits.slice(0, shared),
			(
				"adding another weapon (%s) must not change a weapon's hit/miss sequence"
				% ("first" if extra_first else "last")
			)
		)


static func injury_rolls_are_independent() -> void:
	var outcomes: Array = []
	for reverse: bool in [false, true]:
		var s := RunState.new(415, 1)
		s.floors.append(Board.generate(123, 1))
		var floor := s.floors[0]
		s.kittens.append(KittenState.new(0, 0))
		s.kittens.append(KittenState.new(1, 0))
		var left := ElementState.new(7, "cannon", floor.goal - 1, 0)
		var right := ElementState.new(8, "cannon", floor.goal - floor.width, 1)
		floor.elements.append_array([right, left] if reverse else [left, right])
		var injured: Array = []
		for id in range(100):
			for kitten in s.kittens:
				kitten.injured_until = 0
			left.kitten = 0
			right.kitten = 1
			var crawler := EnemyState.new(id, "crawler", floor.goal, 50)
			Combat._threaten_crews(s, floor, crawler)
			injured.append([s.kittens[0].injured_until > 0, s.kittens[1].injured_until > 0])
		outcomes.append(injured)
	var forward_outcome: Array = outcomes[0]
	var reverse_outcome: Array = outcomes[1]
	check(
		forward_outcome == reverse_outcome, "the order of weapons must not change who gets injured"
	)
