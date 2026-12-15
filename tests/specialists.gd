extends RefCounted
## Boss specialists: beating a boss recruits its specialist (reward_specialist), and each
## specialist's trick changes the weapon it crews. The legacy ruleset keeps its generic one.

const Run = preload("res://sim/run.gd")
const Board = preload("res://sim/board.gd")
const Combat = preload("res://sim/combat.gd")
const Economy = preload("res://sim/economy.gd")
const Guide = preload("res://game/guide.gd")
const Data = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const ActorData = preload("res://definitions/actors.gd")
const Content = preload("res://definitions/content.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const RunState = preload("res://sim/state/run_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const DustballState = preload("res://sim/state/dustball_state.gd")
const Records = preload("res://game/records.gd")
const Presentation = preload("res://tools/presentation.gd")
const Scenario = preload("res://tests/scenario.gd")
const Events = preload("res://tests/events.gd")
const Event = preload("res://sim/event.gd")

## Crew of the trick fixtures, by kitten id.
const VETERAN := 0
const HEAVYWEIGHT := 1
const DUST_BUSTER := 2
const CORD_CUTTER := 3


static func _expect(errors: Array, condition: bool, message: String) -> void:
	if not condition:
		errors.append("Specialists: " + message)


static func run() -> Array:
	var errors: Array = []
	_standard_finale(errors)
	_legacy_finale(errors)
	_failed_boss(errors)
	_v1_chonkinator(errors)
	_endurance_finale(errors)
	_vacuum(errors)
	_dustball(errors)
	_knockback(errors)
	_splash(errors)
	_reach(errors)
	_persistence(errors)
	_academy_inspect(errors)
	_validation(errors)
	return errors


# --- Granting ---------------------------------------------------------------------------


## Checks that the last kitten is that boss specialist and that the events announced it once.
static func _granted(errors: Array, game: Run, context: String, kind: String) -> void:
	var kitten: KittenState = game.s.kittens.back()
	_expect(
		errors,
		(
			kitten.role == "specialist"
			and kitten.specialty == kind
			and kitten.xp == EconomyData.VETERAN_XP
		),
		"%s must recruit a veteran %s, got %s" % [context, kind, kitten.to_dict()]
	)
	var joined := Events.of(game.events, "specialist_joined")
	var joined_once: bool = (
		joined.size() == 1 and joined[0].fields == {"kind": kind, "kitten": kitten.id}
	)
	_expect(
		errors,
		joined_once,
		(
			"%s must announce its specialist once: %s"
			% [context, joined.map(func(e: Event) -> Dictionary: return e.fields)]
		)
	)
	_expect(
		errors,
		Events.schema_errors(game.events).is_empty(),
		"%s events must follow the schema" % context
	)


static func _standard_finale(errors: Array) -> void:
	var game := Scenario.at_wave(15)
	var roster := game.s.kittens.size()
	game.apply({"op": "start_wave"})
	game.s.combat.boss.hp = 0
	game.apply({"op": "step_ticks", "count": 1})
	_expect(
		errors,
		game.s.phase == "VICTORY" and game.s.kittens.size() == roster + 1,
		"the standard finale must win with one new kitten"
	)
	_granted(errors, game, "beating the V0 Chonkinator", "heavyweight")
	_expect(
		errors,
		Events.of(game.events, "final_specialist").is_empty(),
		"the Heavyweight must replace the generic final specialist"
	)
	var en: Dictionary = (
		Presentation.events(Events.of(game.events, "specialist_joined"), "en").front()
	)
	var ro: Dictionary = (
		Presentation.events(Events.of(game.events, "specialist_joined"), "ro").front()
	)
	var en_message: String = en.message
	var ro_message: String = ro.message
	_expect(
		errors,
		"Heavyweight" in en_message and "Greul Categoriei" in ro_message,
		"the specialist's name must be localized: %s / %s" % [en_message, ro_message]
	)


static func _legacy_finale(errors: Array) -> void:
	var game := Scenario.at_wave(15, Run.LEGACY_RULES)
	var roster := game.s.kittens.size()
	game.apply({"op": "start_wave"})
	game.s.combat.boss.hp = 0
	game.apply({"op": "step_ticks", "count": 1})
	var kitten: KittenState = game.s.kittens.back()
	_expect(
		errors,
		(
			game.s.phase == "VICTORY"
			and game.s.kittens.size() == roster + 1
			and kitten.role == "specialist"
			and kitten.specialty.is_empty()
			and not kitten.to_dict().has("specialty")
		),
		"the legacy finale must recruit its generic specialist"
	)
	_expect(
		errors,
		(
			Events.of(game.events, "final_specialist").size() == 1
			and Events.of(game.events, "specialist_joined").is_empty()
		),
		"the legacy finale must announce the generic specialist"
	)


static func _failed_boss(errors: Array) -> void:
	var game := Scenario.at_wave(15)
	var roster := game.s.kittens.size()
	game.apply({"op": "start_wave"})
	game.s.comfort = 0
	game.apply({"op": "step_ticks", "count": 1})
	_expect(
		errors,
		(
			game.s.phase == "FAILURE"
			and game.s.kittens.size() == roster
			and Events.of(game.events, "specialist_joined").is_empty()
		),
		"a boss that wins grants no specialist"
	)


static func _v1_chonkinator(errors: Array) -> void:
	var game := Scenario.at_wave(Data.V1_CHONKINATOR_WAVE, Run.V1_RULES, 42, 2)
	game.apply({"op": "start_wave"})
	game.s.combat.boss.hp = 0
	game.apply({"op": "step_ticks", "count": 1})
	_expect(
		errors,
		game.s.phase == "FLOOR_CHOICE",
		"beating the V1 Chonkinator must open a floor choice"
	)
	_granted(errors, game, "beating the V1 wave-10 Chonkinator", "heavyweight")


static func _endurance_finale(errors: Array) -> void:
	var game := Scenario.at_wave(Data.ENDURANCE_FINAL_WAVE, Run.ENDURANCE_RULES)
	game.apply({"op": "start_wave"})
	game.s.combat.boss.hp = 0
	game.apply({"op": "step_ticks", "count": 1})
	_expect(errors, game.s.phase == "VICTORY", "beating the endurance boss must win")
	_granted(errors, game, "beating the endurance Chonkinator", "heavyweight")
	_expect(
		errors,
		Events.of(game.events, "final_specialist").is_empty(),
		"the endurance Heavyweight must replace the generic final specialist"
	)


static func _vacuum(errors: Array) -> void:
	var game := Scenario.at_wave(Data.V1_FINAL_WAVE, Run.V1_RULES, 42, 5)
	_expect(errors, Scenario.vacuum_to_cord(game), "the Vacuum must expose its cord")
	_expect(
		errors,
		game.apply({"op": "unplug"}).is_empty() and game.s.phase == "VICTORY",
		"unplugging the Vacuum must win"
	)
	_granted(errors, game, "unplugging the Vacuum", "cord_cutter")
	_expect(
		errors,
		Events.of(game.events, "final_specialist").is_empty(),
		"the Cord Cutter must replace the generic final specialist"
	)
	var restored := Records.reconstruct(JSON.parse_string(JSON.stringify(game.record())))
	var restored_kitten: KittenState = restored.s.kittens.back() if restored != null else null
	_expect(
		errors,
		(
			restored != null
			and restored.state_hash() == game.state_hash()
			and restored_kitten.specialty == "cord_cutter"
		),
		"a Cord Cutter must replay and restore"
	)


## A V1 wave with the Dustball challenge accepted, its regular enemies gone; won unless lose.
static func _dustball_wave(lose: bool) -> Run:
	var game := Scenario.at_wave(3, Run.V1_RULES)
	game.s.challenges["great_dustball"] = DustballState.new(3)
	game = Scenario.reseat(game)
	game.apply({"op": "start_wave"})
	game.s.combat.next = game.s.combat.schedule.size()
	game.s.combat.enemies.clear()
	if lose:
		game.s.challenge("great_dustball").status = "lost"
	game.apply({"op": "step_ticks", "count": 1})
	return game


static func _dustball(errors: Array) -> void:
	var game := _dustball_wave(false)
	var fish := Events.of(game.events, "dustball_reward")
	_expect(
		errors,
		(
			game.s.phase == "CONCLAVE"
			and game.s.challenge("great_dustball").status == "won"
			and fish.size() == 1
		),
		"a cleared challenge wave must win the Dustball's fish"
	)
	_granted(errors, game, "winning the Dustball challenge", "dust_buster")
	var lost := _dustball_wave(true)
	_expect(
		errors,
		(
			lost.s.challenge("great_dustball").status == "lost"
			and Events.of(lost.events, "specialist_joined").is_empty()
		),
		"a lost Dustball challenge must grant no specialist"
	)


# --- Tricks ------------------------------------------------------------------------------


## A first-wave combat on one floor, crewed by a veteran and one of each boss specialist.
static func _combat(rules: String = Run.RULES) -> RunState:
	var s := RunState.new(415, 1, Ruleset.resolve(rules))
	s.floors.append(Board.generate(123, 1))
	s.kittens.append(KittenState.new(VETERAN, EconomyData.VETERAN_XP))
	for kind: String in ["heavyweight", "dust_buster", "cord_cutter"]:
		s.kittens.append(
			KittenState.new(s.kittens.size(), EconomyData.VETERAN_XP, "specialist", kind)
		)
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


## A crewed weapon whose next shot hits.
static func _weapon(
	s: RunState, kind: String, cell: int, kitten: int, id: int = 50
) -> ElementState:
	var weapon := ElementState.new(id, kind, cell, kitten)
	s.floors[0].elements.assign([weapon])
	s.combat.ready.clear()
	var shot: int = s.combat.shots.get(str(id), 0)
	while Combat.shot_roll(s, id, shot) != 0:
		shot += 1
	s.combat.shots[str(id)] = shot
	return weapon


static func _knockback(errors: Array) -> void:
	var s := _combat()
	var path := _path(s)
	var mouse := _walker("mouse", 50, path, 4, 1)
	mouse.progress = 300
	_weapon(s, "cannon", path[4], HEAVYWEIGHT)
	Combat._fire(s, s.floors[0], [mouse])
	_expect(
		errors,
		(
			mouse.hp < 50
			and mouse.index == 3
			and mouse.cell == path[3]
			and mouse.progress == 0
			and mouse.distance == path.size() - 4
		),
		"a Heavyweight's hit must knock its target back one tile"
	)
	var moved := Events.of(s.events, "enemy_moved")
	var knockback_moved: bool = (
		moved.size() == 1
		and moved[0].fields.index == 3
		and Events.schema_errors(s.events).is_empty()
	)
	_expect(errors, knockback_moved, "the knockback must be reported as a move")

	var first := _walker("mouse", 50, path, 0, 2)
	_weapon(s, "cannon", path[0], HEAVYWEIGHT)
	Combat._fire(s, s.floors[0], [first])
	_expect(
		errors,
		first.hp < 50 and first.index == 0 and first.cell == path[0],
		"no knockback before the first tile"
	)

	var repelled := _walker("mouse", 1, path, 4, 3)
	_weapon(s, "cannon", path[4], HEAVYWEIGHT)
	Combat._fire(s, s.floors[0], [repelled])
	_expect(
		errors, repelled.hp <= 0 and repelled.index == 4, "a repelled target is not knocked back"
	)

	var boss := BossState.new(4, "boss", path[4], 500)
	boss.path.assign(path)
	boss.index = 4
	_weapon(s, "cannon", path[4], HEAVYWEIGHT)
	Combat._fire(s, s.floors[0], [boss])
	_expect(
		errors,
		boss.hp < 500 and boss.index == 4 and boss.cell == path[4],
		"boss bodies are never knocked back"
	)

	var plain := _walker("mouse", 50, path, 4, 5)
	_weapon(s, "cannon", path[4], VETERAN)
	Combat._fire(s, s.floors[0], [plain])
	_expect(errors, plain.hp < 50 and plain.index == 4, "an ordinary veteran knocks nothing back")

	var legacy := _combat(Run.LEGACY_RULES)
	var old := _walker("mouse", 50, path, 4, 6)
	_weapon(legacy, "cannon", path[4], HEAVYWEIGHT)
	Combat._fire(legacy, legacy.floors[0], [old])
	_expect(
		errors, old.hp < 50 and old.index == 4, "rulesets without boss specialists ignore the trick"
	)


static func _splash(errors: Array) -> void:
	var s := _combat()
	var path := _path(s)
	var floor := s.floors[0]
	var target := _walker("mouse", 50, path, 4, 1)
	# Nearest the Nap Spot, so the cannon picks it over its neighbours.
	target.distance = 0
	var behind := _walker("mouse", 50, path, 3, 2)
	var ahead := _walker("bunny", 50, path, 5, 3)
	var moth := _walker("moth", 50, path, 3, 4)
	var far := _walker("mouse", 50, path, 4, 5)
	for cell in range(floor.width * floor.height):
		if Board.distance(cell, target.cell, floor.width) == 2:
			far.cell = cell
			break
	_weapon(s, "cannon", path[4], DUST_BUSTER)
	var enemies: Array[EnemyState] = [target, behind, ahead, moth, far]
	Combat._fire(s, floor, enemies)
	var dealt := 50 - target.hp
	@warning_ignore("integer_division")
	var splash := maxi(1, dealt * 50 / 100)
	_expect(
		errors,
		dealt > 0 and behind.hp == 50 - splash and ahead.hp == 50 - splash,
		"a Dust Buster's hit must splash half its damage onto enemies next to the target"
	)
	_expect(
		errors,
		moth.hp == 50 and far.hp == 50,
		"the splash must spare flyers and enemies two tiles away"
	)
	var splashed := Events.of(s.events, "splash_damage")
	var splash_reported: bool = (
		splashed.size() == 1
		and splashed[0].fields.damage == splash
		and splashed[0].fields.target_ids == [2, 3]
		and Events.schema_errors(s.events).is_empty()
	)
	_expect(errors, splash_reported, "the splash must be reported with the enemies it hit")
	# The minimum: a 1-damage hit still splashes 1.
	Combat._trick(s, floor, floor.elements[0], s.kittens[DUST_BUSTER], target, 1, enemies)
	_expect(errors, behind.hp == 50 - splash - 1, "a splash deals at least 1 damage")


static func _reach(errors: Array) -> void:
	var s := _combat()
	var path := _path(s)
	var floor := s.floors[0]
	var moth := _walker("moth", 50, path, 4, 1)
	_weapon(s, "cannon", path[4], VETERAN)
	Combat._fire(s, floor, [moth])
	_expect(errors, moth.hp == 50, "an ordinary cannon cannot hit flyers")
	_weapon(s, "cannon", path[4], CORD_CUTTER)
	Combat._fire(s, floor, [moth])
	_expect(errors, moth.hp < 50, "a Cord Cutter's cannon must hit flyers")

	var beetle := _walker("beetle", 50, path, 1, 2)
	for index in range(1, path.size()):
		beetle.index = index
		if Combat._burrowed(s, beetle):
			break
	beetle.cell = path[beetle.index]
	_expect(errors, Combat._burrowed(s, beetle), "the fixture needs a burrowed beetle")
	_weapon(s, "cannon", beetle.cell, VETERAN)
	Combat._fire(s, floor, [beetle], Combat._cover(s, [beetle]))
	_expect(errors, beetle.hp == 50, "an ordinary cannon cannot hit a burrowed beetle")
	_weapon(s, "cannon", beetle.cell, CORD_CUTTER)
	Combat._fire(s, floor, [beetle], Combat._cover(s, [beetle]))
	_expect(errors, beetle.hp < 50, "a Cord Cutter's cannon must hit a burrowed beetle")

	var legacy := _combat(Run.LEGACY_RULES)
	var old := _walker("moth", 50, path, 4, 3)
	_weapon(legacy, "cannon", path[4], CORD_CUTTER)
	Combat._fire(legacy, legacy.floors[0], [old])
	_expect(errors, old.hp == 50, "rulesets without boss specialists ignore the reach")


# --- Saves and definitions ---------------------------------------------------------------


## The Academy's inspect row says what it will train next, and in words.
static func _academy_inspect(errors: Array) -> void:
	var game := Scenario.at_wave(3)
	game.s.floors[0].elements.clear()
	Economy._add_element(game.s, game.s.floors[0], "academy", -1)
	game = Scenario.reseat(game)
	var waiting := _academy_training_view(game)
	var waiting_active: bool = waiting.get("active", true)
	var waiting_left: int = waiting.get("productions_left", -1)
	var waiting_teaches: String = waiting.get("teaches", "?")
	_expect(
		errors,
		(
			not waiting_active
			and waiting_left == 11
			and waiting_teaches.is_empty()
			and not str(waiting.get("description", "")).is_empty()
		),
		"the Academy's inspect row must count down to its training level: %s" % [waiting]
	)
	Economy.recruit_specialist(game.s, "heavyweight")
	var academy: ElementState = game.s.floors[0].elements[0]
	academy.level = EconomyData.ACADEMY_TRAIN_LEVEL
	academy.produced = 8
	game = Scenario.reseat(game)
	var ready := _academy_training_view(game)
	var ready_active: bool = ready.get("active", false)
	var ready_left: int = ready.get("productions_left", -1)
	var ready_teaches: String = ready.get("teaches", "")
	_expect(
		errors,
		(
			ready_active
			and ready_left == EconomyData.ACADEMY_TRAIN_EVERY
			and ready_teaches == "heavyweight"
			and "Heavyweight" in str(ready.get("description", ""))
		),
		"the Academy's inspect row must name the specialist it trains next: %s" % [ready]
	)
	var legacy := Scenario.at_wave(3, Run.LEGACY_RULES)
	legacy.s.floors[0].elements.clear()
	Economy._add_element(legacy.s, legacy.s.floors[0], "academy", -1)
	_expect(
		errors,
		_academy_training_view(Scenario.reseat(legacy)).is_empty(),
		"legacy rules must show no Academy training"
	)


static func _academy_training_view(game: Run) -> Dictionary:
	var out := game.inspect()
	out.phase = game.s.phase
	Guide.annotate(out, game)
	var view := Presentation.inspection(out, "en")
	var floors: Array = view.floors
	var floor_view: Dictionary = floors[0]
	var rows: Array = floor_view.elements
	var row: Dictionary = rows[0]
	var training: Dictionary = row.get("training", {})
	return training


static func _persistence(errors: Array) -> void:
	var plain := KittenState.new(0, 3)
	_expect(
		errors,
		plain.to_dict() == {"id": 0, "xp": 3, "injured_until": 0, "role": "regular"},
		"a kitten without a specialty must save as before"
	)
	var old := KittenState.from_dict({"id": 1, "xp": 12, "injured_until": 0, "role": "specialist"})
	_expect(errors, old.specialty.is_empty(), "an old save's specialist loads without a specialty")
	var saved := KittenState.new(2, 12, "specialist", "dust_buster").to_dict()
	var saves_specialty: bool = (
		saved.get("specialty") == "dust_buster" and KittenState.from_dict(saved).to_dict() == saved
	)
	_expect(errors, saves_specialty, "a boss specialist must save and load its specialty")


static func _validation(errors: Array) -> void:
	for kind: String in ["heavyweight", "dust_buster", "cord_cutter"]:
		_expect(errors, EconomyData.SPECIALISTS.has(kind), "%s must be defined" % kind)
	var names_specialists: bool = (
		ActorData.ACTORS.chonkinator.reward_specialist == "heavyweight"
		and ActorData.ACTORS.great_dustball.reward_specialist == "dust_buster"
		and ActorData.ACTORS.vacuum.reward_specialist == "cord_cutter"
	)
	_expect(errors, names_specialists, "each boss must name its specialist")
	var actors: Dictionary = ActorData.ACTORS.duplicate(true)
	actors.vacuum.reward_specialist = "ghost"
	var problems := Content.validation_errors({"actors": actors})
	_expect(
		errors,
		problems.any(func(p: String) -> bool: return "actor vacuum: reward_specialist" in p),
		"validation must catch an unknown reward specialist: %s" % [problems]
	)
	var specialists: Dictionary = EconomyData.SPECIALISTS.duplicate(true)
	specialists.heavyweight.trick = "teleport"
	var dust_buster: Dictionary = specialists.dust_buster
	dust_buster.erase("percent")
	specialists.cord_cutter.flying = 1
	problems = Content.validation_errors({"specialists": specialists})
	_expect(
		errors,
		(
			problems.any(
				func(p: String) -> bool: return p.begins_with("specialist heavyweight: trick")
			)
			and problems.any(
				func(p: String) -> bool: return "splash needs a positive integer percent" in p
			)
			and problems.any(func(p: String) -> bool: return "reach needs a boolean flying" in p)
		),
		"validation must catch broken specialist tricks: %s" % [problems]
	)
