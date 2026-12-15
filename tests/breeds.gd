extends RefCounted
## Kitten breeds: regular recruits roll a seeded breed in the current rules (ruleset flag
## breeds), each breed's effect, and the legacy ruleset that has none.

const Run = preload("res://sim/run.gd")
const Board = preload("res://sim/board.gd")
const Combat = preload("res://sim/combat.gd")
const Economy = preload("res://sim/economy.gd")
const Random = preload("res://sim/random.gd")
const Data = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const RunState = preload("res://sim/state/run_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const Scenario = preload("res://tests/scenario.gd")
const Events = preload("res://tests/events.gd")
const Event = preload("res://sim/event.gd")

static var failures: Array = []


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("Breeds: " + message)


static func run() -> Array:
	failures = []
	definitions()
	rolls()
	legacy_has_none()
	specialists_have_none()
	saves_keep_breeds()
	recruit_event()
	stat_breeds()
	tuxedo_aura()
	siamese_pierce()
	ragdoll_holds_three()
	sleepy_is_never_injured()
	british_shorthair_heals_fast()
	sphynx_learns_fast()
	return failures


# --- Fixtures ----------------------------------------------------------------------------


## A first-wave combat on one floor in the current rules, crewed by one kitten per breed given
## ("" for none), kitten ids following the list.
static func _combat(breeds: Array[String]) -> RunState:
	var s := RunState.new(415, 1, Ruleset.resolve(Run.RULES))
	s.floors.append(Board.generate(123, 1))
	for breed in breeds:
		var kitten := KittenState.new(s.kittens.size(), 0)
		kitten.breed = breed
		s.kittens.append(kitten)
	Combat.prepare(s, {})
	return s


static func _path(s: RunState) -> Array[int]:
	var floor := s.floors[0]
	var route: Array = Board.routes(floor)["basic:%d" % floor.entries[0]]
	var path: Array[int] = []
	path.assign(route)
	return path


static func _walker(kind: String, hp: int, path: Array[int], index: int, id: int) -> EnemyState:
	var enemy := EnemyState.new(id, kind, path[index], hp)
	enemy.path.assign(path)
	enemy.index = index
	enemy.distance = path.size() - 1 - index
	return enemy


## A crewed weapon on the floor whose next shot hits.
static func _weapon(
	s: RunState, kind: String, cell: int, kitten: int, id: int = 50
) -> ElementState:
	var weapon := ElementState.new(id, kind, cell, kitten)
	s.floors[0].elements.assign([weapon])
	s.combat.ready.clear()
	Scenario.aim(s, id, 0)
	return weapon


## value scaled by percent, rounded down like the modifier pipeline.
static func _percent(value: int, percent: int) -> int:
	@warning_ignore("integer_division")
	return value * percent / 100


static func _breeds_of(game: Run) -> Array[String]:
	var breeds: Array[String] = []
	for kitten in game.s.kittens:
		breeds.append(kitten.breed)
	return breeds


# --- Rolling -----------------------------------------------------------------------------


static func definitions() -> void:
	var expected := [
		"orange",
		"bengal",
		"maine_coon",
		"siamese",
		"tuxedo",
		"sleepy",
		"ragdoll",
		"british_shorthair",
		"sphynx"
	]
	check(EconomyData.BREEDS.keys() == expected, "the nine breeds are defined: %s" % [expected])
	check(Ruleset.resolve(Run.RULES).breeds, "the current rules have breeds")
	check(Ruleset.resolve(Run.V1_RULES).breeds, "v1 has breeds")


## Every starter kitten has a breed picked from the run's seed by kitten id, the same on every
## run of a seed, and a spread of seeds reaches most breeds.
static func rolls() -> void:
	var seen := {}
	for seed_value in range(1, 31):
		var game := Run.new(seed_value, Run.RULES)
		var again := Run.new(seed_value, Run.RULES)
		check(_breeds_of(game) == _breeds_of(again), "seed %d rolls the same breeds" % seed_value)
		for kitten in game.s.kittens:
			var key := Random.derive(seed_value, Random.BREED, [kitten.id])
			check(
				kitten.breed == Random.pick(key, EconomyData.BREEDS.keys()),
				"kitten %d of seed %d rolls by its id" % [kitten.id, seed_value]
			)
			seen[kitten.breed] = true
	check(seen.size() >= 7, "30 seeds should reach most breeds, got %s" % [seen.keys()])
	# A recruit's breed depends on its id and the seed only, never on what rolled before.
	var fresh := Run.new(42, Run.RULES)
	var before := fresh.s.kittens.size()
	Economy._recruit(fresh.s)
	var key := Random.derive(42, Random.BREED, [before])
	check(
		fresh.s.kittens[before].breed == Random.pick(key, EconomyData.BREEDS.keys()),
		"an academy recruit rolls by its id"
	)


static func legacy_has_none() -> void:
	var game := Run.new(42, Run.LEGACY_RULES)
	check(not game.ruleset.breeds, "legacy has no breeds")
	Economy._recruit(game.s)
	for kitten in game.s.kittens:
		check(kitten.breed.is_empty(), "a legacy kitten has no breed")
		check(not kitten.to_dict().has("breed"), "a legacy kitten saves no breed key")


static func specialists_have_none() -> void:
	var game := Run.new(42, Run.RULES)
	Economy.recruit_specialist(game.s, "heavyweight")
	var specialist: KittenState = game.s.kittens.back()
	check(specialist.breed.is_empty(), "a boss specialist has no breed")


static func saves_keep_breeds() -> void:
	var saved := KittenState.new(3, 5)
	saved.breed = "sphynx"
	var data := saved.to_dict()
	var saved_breed: bool = data.get("breed") == "sphynx"
	check(saved_breed, "a breed is saved")
	check(KittenState.from_dict(data).breed == "sphynx", "a breed loads")
	var plain := KittenState.new(4, 0).to_dict()
	check(not plain.has("breed"), "a breedless kitten saves as before")
	check(KittenState.from_dict(plain).breed.is_empty(), "an old save loads without a breed")
	var game := Run.new(77, Run.RULES)
	var breeds := _breeds_of(game)
	var restored := Scenario.reseat(game)
	check(_breeds_of(restored) == breeds, "a reloaded run keeps its kittens' breeds")


## An academy recruit's arrival names its breed.
static func recruit_event() -> void:
	var s := _combat([""])
	s.pending["recruit"] = 2
	Economy.settle(s)
	var named := Events.of(s.events, "kitten_recruited")
	check(named.size() == 2, "each recruit is announced with its breed: %d" % named.size())
	for row: Event in named:
		var breed: String = row.fields.breed
		var id: int = row.fields.kitten
		check(
			EconomyData.BREEDS.has(breed) and s.kittens[id].breed == breed,
			"the announced breed is the kitten's: %s" % [row.fields]
		)
	check(Events.schema_errors(s.events).is_empty(), "recruit events follow the schema")


# --- Effects -----------------------------------------------------------------------------


static func _stats(s: RunState, weapon: ElementState, kitten: int, aura: int = 0) -> Array[int]:
	var target := _walker("mouse", 50, _path(s), 4, 1)
	return Combat._shot_stats(s, weapon, s.kittens[kitten], target, 0, aura, "")


## The breeds that change a shot's stats through modifiers, against a breedless kitten.
static func stat_breeds() -> void:
	var s := _combat(["", "orange", "bengal", "maine_coon", "sleepy", "ragdoll"])
	var path := _path(s)
	var weapon := _weapon(s, "cannon", path[4], 0)
	var base := _stats(s, weapon, 0)
	var orange := _stats(s, weapon, 1)
	check(
		orange[1] == base[1] - 10 and orange[2] == base[2] + 3, "orange: %s vs %s" % [orange, base]
	)
	check(orange[0] == base[0], "orange keeps its interval")
	var bengal := _stats(s, weapon, 2)
	check(bengal[0] == _percent(base[0], 80), "bengal fires 20%% faster: %s vs %s" % [bengal, base])
	check(bengal[2] == maxi(1, base[2] - 2), "bengal hits 2 softer: %s vs %s" % [bengal, base])
	var coon := _stats(s, weapon, 3)
	check(coon[2] == base[2] + 4, "maine coon hits 4 harder: %s vs %s" % [coon, base])
	check(
		coon[0] == _percent(base[0], 120), "maine coon fires 20%% slower: %s vs %s" % [coon, base]
	)
	var sleepy := _stats(s, weapon, 4)
	check(sleepy[0] == base[0] * 2, "sleepy fires half as often: %s vs %s" % [sleepy, base])
	check(_stats(s, weapon, 5) == base, "ragdoll shoots like any kitten")


static func tuxedo_aura() -> void:
	var s := _combat(["", "tuxedo", ""])
	var path := _path(s)
	var floor := s.floors[0]
	var commander := ElementState.new(60, "cannon", path[4], 1)
	var neighbour := ElementState.new(61, "cannon", path[3], 0)
	var far_cell := -1
	for cell in range(floor.width * floor.height):
		if Board.distance(cell, path[4], floor.width) >= 2 and cell != path[4]:
			far_cell = cell
			break
	var far := ElementState.new(62, "cannon", far_cell, 2)
	floor.elements.assign([commander, neighbour, far])
	check(Combat._aura(s, floor, neighbour) == 5, "a commander's neighbour gains 5 accuracy")
	check(Combat._aura(s, floor, commander) == 0, "a commander's own weapon gains nothing")
	check(Combat._aura(s, floor, far) == 0, "a distant weapon gains nothing")
	var plain := _stats(s, neighbour, 0)
	var boosted := _stats(s, neighbour, 0, 5)
	check(boosted[1] == plain[1] + 5, "the aura adds 5 accuracy: %s vs %s" % [boosted, plain])
	check(_stats(s, neighbour, 0) == plain, "a remembered shot does not keep the aura")


static func siamese_pierce() -> void:
	var s := _combat(["siamese", ""])
	var path := _path(s)
	var floor := s.floors[0]
	var target := _walker("mouse", 50, path, 4, 1)
	var next := _walker("mouse", 50, path, 3, 2)
	var last := _walker("mouse", 50, path, 2, 3)
	var moth := _walker("moth", 50, path, 3, 4)
	var enemies: Array[EnemyState] = [target, next, last, moth]
	_weapon(s, "cannon", path[4], 0)
	Combat._fire(s, floor, enemies)
	var dealt := 50 - target.hp
	check(dealt > 0, "the siamese's shot hits")
	check(next.hp == 50 - dealt, "the next enemy behind takes the same damage: %d" % next.hp)
	check(last.hp == 50 and moth.hp == 50, "only one enemy is pierced, never a flyer")
	var pierced := Events.of(s.events, "pierce_damage")
	var reported_once: bool = pierced.size() == 1 and pierced[0].fields.target_id == 2
	check(reported_once, "the pierce is reported once")
	check(Events.schema_errors(s.events).is_empty(), "pierce events follow the schema")
	var other := _combat(["", ""])
	var first := _walker("mouse", 50, path, 4, 1)
	var second := _walker("mouse", 50, path, 3, 2)
	_weapon(other, "cannon", path[4], 0)
	Combat._fire(other, other.floors[0], [first, second])
	check(first.hp < 50 and second.hp == 50, "an ordinary kitten pierces nothing")
	var lone := _combat(["siamese"])
	var front := _walker("mouse", 50, path, 4, 1)
	var flyer := _walker("moth", 50, path, 3, 2)
	_weapon(lone, "cannon", path[4], 0)
	Combat._fire(lone, lone.floors[0], [front, flyer])
	check(front.hp < 50 and flyer.hp == 50, "a flyer behind is not pierced")
	var boss := BossState.new(5, "boss", path[4], 500)
	boss.path.assign(path)
	boss.index = 4
	var follower := _walker("mouse", 50, path, 3, 6)
	var cover := _combat(["siamese"])
	_weapon(cover, "cannon", path[4], 0)
	Combat._fire(cover, cover.floors[0], [boss, follower])
	check(follower.hp == 50, "a boss body is never pierced through")


static func ragdoll_holds_three() -> void:
	var s := _combat(["ragdoll", ""])
	var path := _path(s)
	var floor := s.floors[0]
	for kitten: int in [0, 1]:
		var bouncer := ElementState.new(70, EconomyData.BOUNCER, path[3], kitten)
		floor.elements.assign([bouncer])
		var mice: Array[EnemyState] = []
		for id in range(1, 5):
			mice.append(_walker("mouse", 50, path, 3, id))
		s.combat.enemies.assign(mice)
		var tiles := Combat.tiles(floor)
		for mouse in mice:
			Combat._try_hold(s, tiles, mouse)
		var held := 0
		for mouse in mice:
			if mouse.held_by == 70:
				held += 1
		var expected := 3 if kitten == 0 else 2
		check(held == expected, "kitten %d's bouncer holds %d, holds %d" % [kitten, expected, held])


static func sleepy_is_never_injured() -> void:
	var game := Scenario.at_wave(3)
	game.s.kittens[0].breed = "sleepy"
	game.s.kittens[1].breed = ""
	Economy.injure(game.s, 0)
	check(game.s.kittens[0].injured_until == 0, "a sleepy kitten shrugs off injury")
	check(Events.of(game.s.events, "kitten_injured").is_empty(), "nothing announces an injury")
	Economy.injure(game.s, 1)
	check(
		game.s.kittens[1].injured_until == game.s.tick + EconomyData.RECOVERY_TICKS,
		"another kitten is still injured"
	)


static func british_shorthair_heals_fast() -> void:
	var game := Scenario.at_wave(3)
	game.s.infirmaries = 0
	game.s.kittens[0].breed = "british_shorthair"
	game.s.kittens[1].breed = ""
	Economy.injure(game.s, 0)
	Economy.injure(game.s, 1)
	var tick := game.s.tick
	check(
		game.s.kittens[0].injured_until == tick + _percent(EconomyData.RECOVERY_TICKS, 50),
		"a British Shorthair recovers in half the time"
	)
	check(game.s.kittens[1].injured_until == tick + EconomyData.RECOVERY_TICKS, "others take full")
	game.s.infirmaries = 1
	game.s.kittens[0].injured_until = 0
	Economy.injure(game.s, 0)
	check(
		game.s.kittens[0].injured_until == tick + _percent(EconomyData.INFIRMARY_TICKS, 50),
		"the Infirmary's time is halved again"
	)


static func sphynx_learns_fast() -> void:
	var s := _combat(["sphynx", ""])
	var path := _path(s)
	for kitten: int in [0, 1]:
		var weapon := _weapon(s, "cannon", path[4], kitten)
		var mouse := _walker("mouse", 1, path, 4, 1)
		s.kittens[kitten].xp = 0
		Combat._attack(s, weapon, s.kittens[kitten], mouse)
		check(mouse.hp <= 0, "the fixture's shot kills")
		var expected := 2 if kitten == 0 else 1
		check(s.kittens[kitten].xp == expected, "kitten %d earns %d xp" % [kitten, expected])
	var veteran_at := EconomyData.VETERAN_XP - 1
	var weapon := _weapon(s, "cannon", path[4], 0)
	s.kittens[0].xp = veteran_at
	Combat._attack(s, weapon, s.kittens[0], _walker("mouse", 1, path, 4, 2))
	check(s.kittens[0].xp == veteran_at + 2, "xp passes the veteran mark")
	check(
		Events.of(s.events, "kitten_promoted").size() == 1,
		"a sphynx jumping past the veteran mark is still promoted once"
	)
