extends RefCounted
## Encounters the shipped rulesets never field, built from fixture rulesets: a boss wave that
## keeps its regular schedule, and two boss actors in one wave. No shipped content changes.
## Also the V1 optional boss challenges, one per floor tier.

const Run = preload("res://sim/run.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const RunState = preload("res://sim/state/run_state.gd")
const Strategy = preload("res://tools/strategy.gd")
const Event = preload("res://sim/event.gd")
const Encounter = preload("res://sim/encounter.gd")
const ActorData = preload("res://definitions/actors.gd")
const Content = preload("res://definitions/content.gd")
const RulesetData = preload("res://definitions/rulesets.gd")
const Combat = preload("res://sim/combat.gd")
const CombatData = preload("res://definitions/combat.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const EconomyData = preload("res://definitions/economy.gd")
const SpawnState = preload("res://sim/state/spawn_state.gd")
const Scenario = preload("res://tests/scenario.gd")
const Records = preload("res://game/records.gd")
const Session = preload("res://game/session.gd")
const Presentation = preload("res://tools/presentation.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const Modifiers = preload("res://sim/modifiers.gd")


static func _expect(errors: Array, condition: bool, message: String) -> void:
	if not condition:
		errors.append("Encounters: " + message)


static func run() -> Array:
	var errors: Array = []
	_boss_with_schedule(errors)
	_two_actors(errors)
	_fixture_validates(errors)
	_vacuum_noise(errors)
	_vacuum_suction(errors)
	_vacuum_validates(errors)
	_challenge_tiers(errors)
	_unchallenged_waves(errors)
	_kingpin(errors)
	_moth_queen(errors)
	_roomba(errors)
	_challenges_validate(errors)
	return errors


## A run whose first wave is the given encounter, set up through the strategy's conclave.
static func _fixture(encounter: Dictionary) -> Run:
	var game := Run.new(42, Run.RULES)
	game.ruleset = game.ruleset.with(
		{"encounters": {1: encounter, "final": {"regular": false, "actors": ["chonkinator"]}}}
	)
	game.s.use_ruleset(game.ruleset)
	game.preview = Combat.preview(game.s)
	for _i in range(40):
		var command := Strategy.next(game.inspect())
		if command.get("op") == "start_wave":
			break
		game.apply(command)
	return game


static func _codes(game: Run) -> Array:
	return game.events.map(func(event: Event) -> String: return event.code)


static func _boss_with_schedule(errors: Array) -> void:
	var game := _fixture({"regular": true, "actors": ["chonkinator"]})
	var preview: Dictionary = game.inspect().preview
	var previews_both: bool = preview.has("budget") and preview.get("boss") == "Chonkinator"
	_expect(
		errors,
		previews_both,
		"a boss wave with a regular schedule must preview both: %s" % [preview]
	)
	game.apply({"op": "start_wave"})
	var combat := game.s.combat
	_expect(
		errors,
		(
			not combat.schedule.is_empty()
			and combat.boss != null
			and combat.boss.id == combat.schedule.size()
		),
		"the boss must join a wave that keeps its schedule, with the id after the schedule's"
	)
	game.events.clear()
	game.apply({"op": "step_ticks", "count": 2})
	var spawned: Array = (
		game
		. events
		. filter(func(event: Event) -> bool: return event.code == "enemy_spawned")
		. map(func(event: Event) -> String: return event.fields.kind)
	)
	_expect(
		errors,
		spawned.has("boss") and spawned.size() >= 2,
		"both the boss and regular enemies must enter: %s" % [spawned]
	)
	_expect(
		errors,
		game.apply({"op": "use", "kind": "slow"}) in ["boss_immune_to_slow", "no_consumable"],
		"the climbing boss must stay immune to slow next to a regular schedule"
	)
	# Beat the boss while the schedule still runs: the wave must go on until it is cleared.
	combat.boss.hp = 0
	var kills := combat.kills
	game.apply({"op": "step_ticks", "count": 1})
	_expect(
		errors,
		game.s.phase == "COMBAT" and combat.kills >= kills + 1,
		"beating the boss must not end a wave whose regular enemies remain"
	)
	var comfort := game.s.comfort
	var boss_cell := combat.boss.cell
	game.apply({"op": "step_ticks", "count": 600})
	_expect(
		errors,
		combat.boss.cell == boss_cell and game.s.comfort >= comfort - 50,
		"a beaten boss must sit out the rest of the wave"
	)
	game.apply({"op": "step_ticks", "count": 3000})
	_expect(
		errors,
		game.s.phase in ["CONCLAVE", "FAILURE"] and game.s.history.size() == 1,
		"the wave must end once its regular enemies are gone too"
	)
	# The other way round: regular enemies gone, the boss still holds the wave.
	var holding := _fixture({"regular": true, "actors": ["chonkinator"]})
	holding.apply({"op": "start_wave"})
	holding.apply({"op": "step_ticks", "count": 1})
	holding.s.combat.next = holding.s.combat.schedule.size()
	holding.s.combat.enemies.clear()
	holding.apply({"op": "step_ticks", "count": 1})
	_expect(errors, holding.s.phase == "COMBAT", "a boss with stamina left must hold the wave open")


static func _two_actors(errors: Array) -> void:
	var game := _fixture({"regular": false, "actors": ["chonkinator", "vacuum"]})
	var preview: Dictionary = game.inspect().preview
	var previewed_actors: Array = preview.get("actors", [])
	var previews_two: bool = (
		preview.get("boss") == "Chonkinator"
		and previewed_actors.size() == 2
		and not preview.has("budget")
	)
	_expect(errors, previews_two, "two actors must both be previewed: %s" % [preview])
	game.apply({"op": "start_wave"})
	var combat := game.s.combat
	_expect(
		errors,
		(
			combat.bosses.size() == 2
			and combat.bosses[0].id == 0
			and combat.bosses[1].id == 1
			and combat.bosses[1].kind == "vacuum"
			and _codes(game).has("vacuum_approach")
		),
		"each body actor must get a body with its own id"
	)
	var saved := game.s.to_dict()
	var saved_combat: Dictionary = saved.combat
	var saved_boss: Dictionary = saved_combat.boss
	var saved_more_bosses: Array = saved_combat.more_bosses
	var bodies_save: bool = (
		saved_boss.kind == "boss"
		and saved_more_bosses.size() == 1
		and RunState.from_dict(saved, game.ruleset).to_dict() == saved
	)
	_expect(errors, bodies_save, "two bodies must save and load")
	var shown: Dictionary = game.inspect().combat
	var shown_boss: Dictionary = shown.boss
	var shown_more_bosses: Array = shown.more_bosses
	var shown_second_boss: Dictionary = shown_more_bosses[0]
	_expect(
		errors,
		not shown_boss.has("route") and not shown_second_boss.has("route"),
		"inspect must hide every boss's route"
	)
	_expect(
		errors,
		game.apply({"op": "unplug"}) == "cord_not_exposed",
		"unplug must reach the Vacuum next to Chonkinator"
	)
	game.events.clear()
	game.apply({"op": "step_ticks", "count": 1})
	var kinds: Array = (
		game
		. events
		. filter(func(event: Event) -> bool: return event.code == "enemy_spawned")
		. map(func(event: Event) -> String: return event.fields.kind)
	)
	_expect(
		errors,
		kinds == ["boss", "vacuum"],
		"both bosses must enter on the first tick: %s" % [kinds]
	)
	var vacuum := combat.bosses[1]
	vacuum.stage = "cord_exposed"
	vacuum.hp = 0
	_expect(errors, game.actions().has({"op": "unplug"}), "an exposed cord must offer unplug")
	_expect(
		errors,
		game.apply({"op": "unplug"}).is_empty() and game.s.phase == "COMBAT" and combat.kills == 1,
		"unplugging one of two bosses must not end the wave"
	)
	_expect(
		errors,
		(
			not game.actions().has({"op": "unplug"})
			and game.apply({"op": "unplug"}) == "nothing_to_unplug"
		),
		"an unplugged Vacuum takes no more commands"
	)
	combat.bosses[0].hp = 0
	game.apply({"op": "step_ticks", "count": 1})
	_expect(
		errors,
		game.s.phase == "CONCLAVE" and game.s.history[0].kills == 2,
		"beating the second boss must clear the wave: %s" % game.s.phase
	)


static func _fixture_validates(errors: Array) -> void:
	var rulesets: Dictionary = RulesetData.RULESETS.duplicate(true)
	rulesets[Run.RULES].encounters = {
		1: {"regular": true, "actors": ["chonkinator", {"actor": "vacuum"}]}
	}
	_expect(
		errors,
		Content.validation_errors({"rulesets": rulesets}).is_empty(),
		"a boss wave with a schedule and two actors must be valid definitions"
	)
	rulesets[Run.RULES].encounters = {
		1: {"regular": true, "actors": ["ghost"]}, 99: {"regular": true, "actors": []}
	}
	var problems := Content.validation_errors({"rulesets": rulesets})
	_expect(
		errors,
		(
			problems.any(func(p: String) -> bool: return "unknown actor ghost" in p)
			and problems.any(func(p: String) -> bool: return "encounter waves" in p)
		),
		"validation must catch unknown actors and waves past the finale: %s" % [problems]
	)
	var actors: Dictionary = ActorData.ACTORS.duplicate(true)
	actors.vacuum.stages[0].next = "nowhere"
	actors.chonkinator.body = "vacuum"
	problems = Content.validation_errors({"actors": actors})
	var is_shared_body := func(p: String) -> bool:
		return p.begins_with("actor vacuum: body") or p.begins_with("actor chonkinator: body")
	_expect(
		errors,
		(
			problems.any(func(p: String) -> bool: return "unknown stage nowhere" in p)
			and problems.any(is_shared_body)
		),
		"validation must catch broken stage links and shared bodies: %s" % [problems]
	)
	actors = ActorData.ACTORS.duplicate(true)
	var vacuum_actor: Dictionary = actors.vacuum
	var vacuum_events: Dictionary = vacuum_actor.events
	vacuum_events.erase("vacuum_suction")
	actors.great_dustball.events["enemy_moved"] = []
	problems = Content.validation_errors({"actors": actors})
	_expect(
		errors,
		(
			problems.any(func(p: String) -> bool: return "event vacuum_suction is neither" in p)
			and problems.any(
				func(p: String) -> bool: return "event enemy_moved must be a new code" in p
			)
		),
		"validation must catch undeclared and shared actor events: %s" % [problems]
	)
	var reads_like_shared: bool = (
		Event.fields_of("dustball_reward") == ["fish"]
		and Event.fields_of("enemy_moved") != null
		and Event.fields_of("no_such_event") == null
	)
	_expect(errors, reads_like_shared, "actor events must read like shared ones")


# The optional boss challenges, one per floor tier: the Great Dustball (1), the Squirrel
# Kingpin (2) and the Moth Queen (3).

const KINGPIN := {"op": "challenge", "boss": "squirrel_kingpin"}
const QUEEN := {"op": "challenge", "boss": "moth_queen"}
const ROOMBA := {"op": "challenge", "boss": "roomba"}
const DUSTBALL := {"op": "challenge_dustball"}


## A V1 Conclave on wave with floor_count floors and the treats every challenge needs.
static func _challenge_run(wave: int, floor_count: int) -> Run:
	var game := Scenario.at_wave(wave, Run.V1_RULES, 42, floor_count)
	game.s.achievements.treats = 20
	return Scenario.reseat(game)


static func _count(game: Run, code: String) -> int:
	return game.events.filter(func(event: Event) -> bool: return event.code == code).size()


## The enemy of a kind on the board, or null.
static func _enemy(game: Run, kind: String) -> EnemyState:
	for enemy in game.s.combat.enemies:
		if enemy.kind == kind:
			return enemy
	return null


## Starts the wave and skips its regular schedule, so the challenge's spawns come next tick.
static func _start_at_challenge(game: Run, kind: String) -> void:
	game.apply({"op": "start_wave"})
	var combat := game.s.combat
	for index in range(combat.schedule.size()):
		if combat.schedule[index].kind == kind:
			combat.next = index
			combat.elapsed = combat.schedule[index].at - 1
			return


static func _challenge_tiers(errors: Array) -> void:
	var first := _challenge_run(3, 1)
	var actions := first.actions()
	_expect(
		errors,
		actions.has(DUSTBALL) and not actions.has(KINGPIN) and not actions.has(QUEEN),
		"one floor must offer only the tier 1 Dustball: %s" % [actions]
	)
	_expect(
		errors,
		(
			first.apply(KINGPIN) == "kingpin_unavailable"
			and first.apply(QUEEN) == "moth_queen_unavailable"
		),
		"higher tiers must refuse a one-floor tower"
	)
	var view: Dictionary = first.inspect().challenges
	var view_kingpin: Dictionary = view.squirrel_kingpin
	var view_dustball: Dictionary = view.great_dustball
	var listed_by_tier: bool = (
		view.keys() == ["great_dustball", "squirrel_kingpin", "moth_queen", "roomba"]
		and view_kingpin.tier == 2
		and not view_kingpin.available
		and view_dustball.command == DUSTBALL
		and first.inspect().dustball.available
	)
	_expect(errors, listed_by_tier, "inspect must list every challenge by tier: %s" % [view])
	var second := _challenge_run(6, 2)
	actions = second.actions()
	_expect(
		errors,
		actions.has(DUSTBALL) and actions.has(KINGPIN) and not actions.has(QUEEN),
		"two floors must offer the Kingpin next to the Dustball: %s" % [actions]
	)
	var third := _challenge_run(11, 3)
	actions = third.actions()
	_expect(
		errors,
		(
			actions.has(DUSTBALL)
			and actions.has(KINGPIN)
			and actions.has(QUEEN)
			and not actions.has(ROOMBA)
		),
		"three floors must offer every challenge but the Roomba: %s" % [actions]
	)
	var shown: Dictionary = Presentation.inspection(third.inspect(), "ro").challenges
	var shown_queen: Dictionary = shown.moth_queen
	var shown_kingpin: Dictionary = shown.squirrel_kingpin
	var labelled: bool = (
		shown_queen.label == "Regina Moliilor"
		and shown_kingpin.label == "Regele Veverițelor"
		and shown_queen.has("description")
		and "3" in shown_queen.unlock_description
	)
	_expect(errors, labelled, "the challenges must be labelled in Romanian: %s" % [shown])
	# One challenge per wave, each once per tower.
	_expect(
		errors,
		third.apply(KINGPIN).is_empty() and _count(third, "kingpin_challenged") == 1,
		"the Kingpin challenge must be accepted with its event"
	)
	actions = third.actions()
	_expect(
		errors,
		(
			not actions.has(DUSTBALL)
			and not actions.has(QUEEN)
			and third.apply(QUEEN) == "moth_queen_unavailable"
			and third.apply(KINGPIN) == "kingpin_already_challenged"
		),
		"a wave must take only one challenge, and each only once: %s" % [actions]
	)
	_expect(
		errors,
		(
			third.apply({"op": "challenge", "boss": "chonkinator"}) == "unknown_challenge"
			and third.apply({"op": "challenge"}) == "unknown_challenge"
		),
		"challenge must name a challenge boss"
	)
	var standard := Scenario.at_wave(6, Run.RULES, 42, 2)
	standard.s.achievements.treats = 99
	_expect(
		errors,
		(
			standard.apply(KINGPIN) == "kingpin_unavailable"
			and standard.apply(DUSTBALL) == "dustball_unavailable"
			and not standard.inspect().has("challenges")
		),
		"rulesets without challenges must refuse them"
	)


## Accepting a challenge only adds its spawns after the regular schedule; declining one
## leaves the wave as it was.
static func _unchallenged_waves(errors: Array) -> void:
	var declined := _challenge_run(6, 2)
	var plain_preview: Dictionary = declined.inspect().preview
	var plain_hash := declined.state_hash()
	declined.apply({"op": "start_wave"})
	var plain: Array = declined.s.combat.schedule.map(
		func(spawn: SpawnState) -> Dictionary: return spawn.to_dict()
	)
	var accepted := _challenge_run(6, 2)
	_expect(
		errors,
		accepted.state_hash() == plain_hash and not accepted.s.to_dict().has("challenges"),
		"an offered challenge must not change the state"
	)
	accepted.apply(KINGPIN)
	var preview: Dictionary = accepted.inspect().preview
	var optional_boss: Dictionary = preview.optional_boss
	var adds_optional_boss: bool = (
		optional_boss.kind == "squirrel_kingpin"
		and optional_boss.escort_count == 3
		and optional_boss.steals_fish == 15
		and optional_boss.reward_fish == 18
		and preview.budget == plain_preview.budget
	)
	_expect(
		errors, adds_optional_boss, "the Kingpin preview must add the optional boss: %s" % [preview]
	)
	accepted.apply({"op": "start_wave"})
	var schedule: Array = accepted.s.combat.schedule.map(
		func(spawn: SpawnState) -> Dictionary: return spawn.to_dict()
	)
	var tail := schedule.slice(plain.size())
	_expect(
		errors,
		(
			schedule.slice(0, plain.size()) == plain
			and (
				tail.map(func(spawn: Dictionary) -> String: return spawn.kind)
				== ["squirrel_kingpin", "squirrel", "squirrel", "squirrel"]
			)
		),
		"the Kingpin and his escort must follow the unchanged regular schedule: %s" % [tail]
	)
	accepted.apply({"op": "step_ticks", "count": 200})
	var restored := Records.reconstruct(accepted.record())
	_expect(
		errors,
		(
			restored != null
			and restored.state_hash() == accepted.state_hash()
			and restored.s.challenge("squirrel_kingpin").status == "scheduled"
		),
		"an accepted challenge must replay"
	)
	var entry: int = accepted.s.floors.back().entries[0]
	var enters_with_kingpin := func(spawn: Dictionary) -> bool:
		return spawn.entry == entry and spawn.at == CombatData.KINGPIN_SPAWN_TICK
	_expect(errors, tail.all(enters_with_kingpin), "the escort must enter with the Kingpin")


static func _kingpin(errors: Array) -> void:
	var game := _challenge_run(6, 2)
	game.apply(KINGPIN)
	_start_at_challenge(game, "squirrel_kingpin")
	game.events.clear()
	game.apply({"op": "step_ticks", "count": 4})
	var spawned: Array = (
		game
		. events
		. filter(func(event: Event) -> bool: return event.code == "enemy_spawned")
		. map(func(event: Event) -> String: return event.fields.kind)
	)
	_expect(
		errors,
		spawned == ["squirrel_kingpin", "squirrel", "squirrel", "squirrel"],
		"the Kingpin's escort must spawn alongside him: %s" % [spawned]
	)
	var kingpin := _enemy(game, "squirrel_kingpin")
	_expect(
		errors,
		kingpin != null and kingpin.hp > CombatData.ENEMIES.squirrel.hp * 5,
		"the Kingpin must be much tougher than a pickpocket"
	)
	var saved := game.s.to_dict()
	var saved_challenges: Dictionary = saved.challenges
	var saves_challenge: bool = (
		saved_challenges.squirrel_kingpin == {"wave": 6, "status": "scheduled"}
		and not saved.has("dustball")
		and RunState.from_dict(saved, game.ruleset).to_dict() == saved
	)
	_expect(errors, saves_challenge, "an accepted Kingpin challenge must save and load")
	# He reaches the Nap Spot: he steals 15 fish and escapes, at no cost in comfort.
	kingpin.index = kingpin.path.size() - 1
	kingpin.cell = kingpin.path.back()
	kingpin.distance = 0
	game.s.fish = 20
	var comfort := game.s.comfort
	game.events.clear()
	game.apply({"op": "step_ticks", "count": 1})
	var stolen: Array = game.events.filter(
		func(event: Event) -> bool: return event.code == "fish_stolen"
	)
	var theft: Event = stolen[0] if stolen.size() == 1 else null
	var stole_and_escaped: bool = (
		theft != null
		and theft.fields.fish == 15
		and theft.fields.left == 5
		and game.s.comfort == comfort
		and _count(game, "kingpin_escaped") == 1
		and game.s.challenge("squirrel_kingpin").status == "lost"
	)
	_expect(
		errors,
		stole_and_escaped,
		"the Kingpin must steal 15 fish and escape, losing the challenge: %s" % [stolen]
	)
	game.s.combat.enemies.clear()
	game.apply({"op": "step_ticks", "count": 1})
	_expect(
		errors,
		game.s.phase == "CONCLAVE" and _count(game, "kingpin_reward") == 0,
		"an escaped Kingpin must pay no reward"
	)
	# Repelled, he pays 18 fish.
	var won := _challenge_run(6, 2)
	won.apply(KINGPIN)
	_start_at_challenge(won, "squirrel_kingpin")
	won.apply({"op": "step_ticks", "count": 4})
	for enemy in won.s.combat.enemies:
		enemy.hp = 0
	won.events.clear()
	won.apply({"op": "step_ticks", "count": 1})
	var rewards: Array = won.events.filter(
		func(event: Event) -> bool: return event.code == "kingpin_reward"
	)
	var won_challenges: Dictionary = won.s.to_dict().challenges
	var won_kingpin: Dictionary = won_challenges.squirrel_kingpin
	var reward: Event = rewards[0] if rewards.size() == 1 else null
	var paid_once: bool = (
		won.s.phase == "CONCLAVE"
		and reward != null
		and reward.fields.fish == 18
		and won.s.challenge("squirrel_kingpin").status == "won"
		and won_kingpin.status == "won"
	)
	_expect(
		errors,
		paid_once,
		"repelling the Kingpin and his escort must pay 18 fish once: %s" % [rewards]
	)


static func _moth_queen(errors: Array) -> void:
	var game := _challenge_run(11, 3)
	_expect(errors, game.apply(QUEEN).is_empty(), "three floors must take the Moth Queen challenge")
	var preview: Dictionary = game.inspect().preview.optional_boss
	var previews_hatching: bool = (
		preview.hatch_every == 120
		and preview.reward_fish == 24
		and preview.hatch_kind == "moth_hatchling"
	)
	_expect(errors, previews_hatching, "the Queen preview must show her hatching: %s" % [preview])
	_start_at_challenge(game, "moth_queen")
	game.apply({"op": "step_ticks", "count": 1})
	var queen := _enemy(game, "moth_queen")
	_expect(
		errors, queen != null and CombatData.flies(queen.kind), "the Moth Queen must enter, flying"
	)
	if queen == null:
		return
	# Held in place, she hatches one moth every 120 ticks.
	queen.modifiers.append(EnemyState.distraction(game.s.tick + 10_000))
	game.events.clear()
	game.apply({"op": "step_ticks", "count": 2 * CombatData.MOTH_QUEEN_HATCH_TICKS})
	var hatched: Array = (
		game
		. events
		. filter(func(event: Event) -> bool: return event.code == "enemy_spawned")
		. map(func(event: Event) -> String: return event.fields.kind)
	)
	_expect(
		errors,
		_count(game, "moth_queen_hatched") == 2 and hatched == ["moth_hatchling", "moth_hatchling"],
		"the Queen must hatch a moth every 120 ticks: %s" % [hatched]
	)
	var young := _enemy(game, "moth_hatchling")
	if young != null:
		var kills := game.s.combat.kills
		young.hp = 0
		game.apply({"op": "step_ticks", "count": 1})
		_expect(errors, game.s.combat.kills == kills, "a hatched moth must pay no reward")
	_expect(
		errors,
		game.s.challenge("moth_queen").status == "scheduled",
		"hatched moths must not decide the challenge"
	)
	var saved := game.s.to_dict()
	_expect(
		errors,
		RunState.from_dict(saved, game.ruleset).to_dict() == saved,
		"a hatching Queen must save and load"
	)
	# Repelled, she hatches no more.
	queen.hp = 0
	game.apply({"op": "step_ticks", "count": 1})
	game.events.clear()
	for enemy in game.s.combat.enemies:
		enemy.hp = 0
	game.apply({"op": "step_ticks", "count": 3 * CombatData.MOTH_QUEEN_HATCH_TICKS})
	var rewards: Array = game.events.filter(
		func(event: Event) -> bool: return event.code == "moth_queen_reward"
	)
	var queen_reward: Event = rewards[0] if rewards.size() == 1 else null
	var queen_paid: bool = (
		_count(game, "moth_queen_hatched") == 0
		and game.s.phase == "CONCLAVE"
		and queen_reward != null
		and queen_reward.fields.fish == 24
		and game.s.challenge("moth_queen").status == "won"
	)
	_expect(
		errors,
		queen_paid,
		"a repelled Queen must stop hatching and pay 24 fish: %s" % [game.s.phase]
	)
	# Reaching the Nap Spot she costs comfort and the challenge.
	var lost := _challenge_run(11, 3)
	lost.apply(QUEEN)
	_start_at_challenge(lost, "moth_queen")
	lost.apply({"op": "step_ticks", "count": 1})
	queen = _enemy(lost, "moth_queen")
	queen.index = queen.path.size() - 1
	queen.distance = 0
	var comfort := lost.s.comfort
	lost.apply({"op": "step_ticks", "count": 1})
	_expect(
		errors,
		(
			lost.s.challenge("moth_queen").status == "lost"
			and _count(lost, "moth_queen_escaped") == 1
			and lost.s.comfort == comfort - int(CombatData.ENEMIES.moth_queen.leak)
		),
		"a Queen reaching the Nap Spot must lose the challenge"
	)


## A four-floor tower with exactly one production station on each of its first three floors.
static func _roomba_run() -> Run:
	var game := _challenge_run(17, 4)
	var stations := [[901, "kitchen"], [902, "cardboard"], [903, "toy"]]
	for floor_state in game.s.floors:
		floor_state.elements = floor_state.elements.filter(
			func(element: ElementState) -> bool: return not EconomyData.is_station(element.kind)
		)
	for index in range(stations.size()):
		var station: Array = stations[index]
		var id: int = station[0]
		var kind: String = station[1]
		game.s.floors[index].elements.append(ElementState.new(id, kind, -1 - index, -1))
	return Scenario.reseat(game)


static func _roomba(errors: Array) -> void:
	var three := _challenge_run(11, 3)
	_expect(
		errors, three.apply(ROOMBA) == "roomba_unavailable", "three floors must refuse the Roomba"
	)
	var poor := Scenario.at_wave(17, Run.V1_RULES, 42, 4)
	poor.s.achievements.treats = 0
	poor = Scenario.reseat(poor)
	_expect(errors, poor.apply(ROOMBA) == "roomba_unavailable", "the Roomba needs its treats")
	var game := _roomba_run()
	_expect(errors, game.actions().has(ROOMBA), "four floors must offer the Roomba")
	_expect(errors, game.apply(ROOMBA).is_empty(), "four floors must take the Roomba challenge")
	_expect(
		errors,
		(
			game.apply(ROOMBA) == "roomba_already_challenged"
			and _count(game, "roomba_challenged") == 1
		),
		"the Roomba challenge must be taken once, with its event"
	)
	var preview: Dictionary = game.inspect().preview.optional_boss
	var roomba_previewed: bool = (
		preview.ram_every == CombatData.ROOMBA_RAM_TICKS
		and preview.reward_fish == CombatData.ROOMBA_REWARD_FISH
		and preview.kind == "roomba"
	)
	_expect(
		errors,
		roomba_previewed,
		"the Roomba preview must announce its ramming in advance: %s" % [preview]
	)
	var shown: Dictionary = Presentation.inspection(Session.new(game).inspect(), "en").challenges
	var roomba_view: Dictionary = shown.roomba
	var roomba_stakes: Dictionary = roomba_view.stakes
	var stakes_description: String = roomba_view.stakes_description
	var rams_described: bool = (
		roomba_stakes.ram_every == CombatData.ROOMBA_RAM_TICKS and "rams" in stakes_description
	)
	_expect(
		errors,
		rams_described,
		"the Roomba's stakes must say it rams stations: %s" % [stakes_description]
	)
	var saved_early := game.s.to_dict()
	_expect(
		errors,
		RunState.from_dict(saved_early, game.ruleset).to_dict() == saved_early,
		"an accepted Roomba challenge must save and load"
	)
	_start_at_challenge(game, "roomba")
	game.events.clear()
	game.apply({"op": "step_ticks", "count": 1})
	var roomba := _enemy(game, "roomba")
	_expect(errors, roomba != null and not CombatData.flies("roomba"), "the Roomba must drive in")
	if roomba == null:
		return
	# Held in place and sturdy, it rams the lowest station on arrival and every 300 ticks.
	roomba.hp = 100_000
	roomba.modifiers.append(EnemyState.distraction(game.s.tick + 10_000))
	var rams := _rams(game)
	_expect(
		errors,
		rams == [[0, "kitchen"]],
		"the Roomba must ram the lowest floor's station the tick it spawns: %s" % [rams]
	)
	game.apply({"op": "step_ticks", "count": CombatData.ROOMBA_RAM_TICKS - 1})
	_expect(errors, _rams(game).size() == 1, "the Roomba must not ram between its intervals")
	game.apply({"op": "step_ticks", "count": 1})
	game.apply({"op": "step_ticks", "count": CombatData.ROOMBA_RAM_TICKS})
	rams = _rams(game)
	_expect(
		errors,
		rams == [[0, "kitchen"], [1, "cardboard"], [2, "toy"]],
		"the Roomba must ram stations from the lowest floor up, each once: %s" % [rams]
	)
	var left := 0
	for floor_state in game.s.floors:
		for element in floor_state.elements:
			if EconomyData.is_station(element.kind):
				left += 1
	_expect(errors, left == 0, "rammed stations must be gone for good (%d left)" % left)
	_expect(
		errors, _count(game, "boss_destroyed") == 3, "each ram must destroy through the boss path"
	)
	game.apply({"op": "step_ticks", "count": CombatData.ROOMBA_RAM_TICKS})
	_expect(errors, _rams(game).size() == 3, "with no station left the Roomba rams nothing")
	var saved := game.s.to_dict()
	_expect(
		errors,
		RunState.from_dict(saved, game.ruleset).to_dict() == saved,
		"a ramming Roomba's wave must save and load"
	)
	# Repelled, it rams no more and the challenge pays.
	roomba.hp = 0
	game.events.clear()
	game.apply({"op": "step_ticks", "count": 1})
	# The rest of the wave is cleared out too, unless the Roomba was its last enemy.
	if game.s.combat != null:
		for enemy in game.s.combat.enemies:
			enemy.hp = 0
		game.apply({"op": "step_ticks", "count": 3 * CombatData.ROOMBA_RAM_TICKS})
	var rewards: Array = game.events.filter(
		func(event: Event) -> bool: return event.code == "roomba_reward"
	)
	var reward: Event = rewards[0] if rewards.size() == 1 else null
	var roomba_paid: bool = (
		reward != null
		and reward.fields.fish == CombatData.ROOMBA_REWARD_FISH
		and game.s.challenge("roomba").status == "won"
		and game.s.phase == "CONCLAVE"
	)
	_expect(
		errors,
		roomba_paid,
		(
			"a repelled Roomba must pay %d fish once: %s"
			% [CombatData.ROOMBA_REWARD_FISH, game.s.phase]
		)
	)
	# With a ward (the infirmary) and stations, only production stations are rammed.
	var ward := _roomba_run()
	ward.s.floors[0].elements.insert(0, ElementState.new(904, "infirmary", -9, -1))
	ward = Scenario.reseat(ward)
	ward.apply(ROOMBA)
	_start_at_challenge(ward, "roomba")
	ward.apply({"op": "step_ticks", "count": 1})
	var ward_rams := _rams(ward)
	_expect(
		errors,
		ward_rams == [[0, "kitchen"]],
		"the Roomba must skip the infirmary: %s" % [ward_rams]
	)
	# Reaching the Nap Spot it costs comfort and the challenge.
	var lost := _roomba_run()
	lost.apply(ROOMBA)
	_start_at_challenge(lost, "roomba")
	lost.apply({"op": "step_ticks", "count": 1})
	roomba = _enemy(lost, "roomba")
	roomba.index = roomba.path.size() - 1
	roomba.distance = 0
	var comfort := lost.s.comfort
	lost.apply({"op": "step_ticks", "count": 1})
	_expect(
		errors,
		(
			lost.s.challenge("roomba").status == "lost"
			and _count(lost, "roomba_escaped") == 1
			and lost.s.comfort == comfort - int(CombatData.ENEMIES.roomba.leak)
		),
		"a Roomba reaching the Nap Spot must lose the challenge"
	)


## The (floor, kind) of every station the Roomba rammed so far, in order.
static func _rams(game: Run) -> Array:
	var rammed: Array = []
	for event in game.events:
		if event.code == "roomba_rammed":
			rammed.append([event.fields.floor, event.fields.kind])
	return rammed


static func _challenges_validate(errors: Array) -> void:
	var rulesets: Dictionary = RulesetData.RULESETS.duplicate(true)
	rulesets[Run.V1_RULES].challenges[2] = {"actor": "vacuum", "treats_required": 8}
	rulesets[Run.V1_RULES].challenges[0] = {"actor": "moth_queen", "treats_required": 8}
	var actors: Dictionary = ActorData.ACTORS.duplicate(true)
	actors.moth_queen.hatch.kind = "ghost"
	actors.roomba.ram.every = 0
	var kingpin_actor: Dictionary = actors.squirrel_kingpin
	kingpin_actor.erase("challenge_errors")
	var problems := Content.validation_errors({"rulesets": rulesets, "actors": actors})
	var has_kingpin_problem := func(p: String) -> bool:
		return "actor squirrel_kingpin: champion needs a challenge_event" in p
	_expect(
		errors,
		(
			problems.any(func(p: String) -> bool: return "tier 2 challenge must be a champion" in p)
			and problems.any(func(p: String) -> bool: return "floor tiers from 1" in p)
			and problems.any(
				func(p: String) -> bool: return "actor moth_queen: hatch needs a known kind" in p
			)
			and problems.any(has_kingpin_problem)
			and problems.any(func(p: String) -> bool: return "actor roomba: ram needs" in p)
		),
		"validation must catch broken challenges: %s" % [problems]
	)


## A Vacuum wave on the top floor whose structures are replaced by the given ones, as
## [kind, cell offset from the Vacuum's cell (a negative one is a station slot), crew] triples.
## The Vacuum stands on that cell, one tick from the end of the given stage.
static func _vacuum_wave(stage: String, placed: Array) -> Run:
	var game := _fixture({"regular": false, "actors": ["vacuum"]})
	game.apply({"op": "start_wave"})
	var floor: FloorState = game.s.floors.back()
	var vacuum := game.s.combat.bosses[0]
	var home := floor.width + 3
	floor.elements.clear()
	var next_id := 900
	for entry: Array in placed:
		var kind: String = entry[0]
		var offset: int = entry[1]
		var crew: int = entry[2]
		var cell := offset if offset < 0 else home + offset
		floor.elements.append(ElementState.new(next_id, kind, cell, crew))
		next_id += 1
	game.combat_tiles = Combat.tiles(floor)
	vacuum.cell = home
	vacuum.stage = stage
	var stage_ticks := 0
	var definitions: Array = game.s.encounter().actors[0].stages
	for definition: Dictionary in definitions:
		if definition.name == stage:
			stage_ticks = definition.ticks
	vacuum.stage_tick = stage_ticks - 1
	game.events.clear()
	return game


static func _vacuum_noise(errors: Array) -> void:
	var game := _vacuum_wave("approach", [["cannon", 1, -1]])
	var combat := game.s.combat
	var vacuum := combat.bosses[0]
	var cannon: ElementState = game.s.floors.back().elements[0]
	cannon.kitten = game.s.kittens[0].id
	var base: int = CombatData.WEAPONS.cannon.interval_ticks
	@warning_ignore("integer_division")
	var noisy: int = base * CombatData.VACUUM_NOISE_INTERVAL_PERCENT / 100
	_expect(
		errors,
		Modifiers.resolve("interval", base, game.s.modifiers, game.s.tick) == base,
		"before the Vacuum charges, weapons keep their interval"
	)
	game.apply({"op": "step_ticks", "count": 1})
	_expect(
		errors,
		vacuum.stage == "charging" and _codes(game).has("vacuum_noise_started"),
		"the noise must start with the charging stage: %s" % [_codes(game)]
	)
	var started: Array = game.events.filter(
		func(event: Event) -> bool: return event.code == "vacuum_noise_started"
	)
	var start_event: Event = started[0]
	var noise_announced: bool = started.size() == 1 and start_event.fields.percent == 50
	_expect(errors, noise_announced, "the noise start must name how much slower weapons fire")
	_expect(
		errors,
		Modifiers.resolve("interval", base, game.s.modifiers, game.s.tick) == noisy,
		"charging must slow every weapon's interval by 50 percent"
	)
	var until_tick: int = game.s.modifiers[0].until_tick
	# The approach ends on the last cell of the Vacuum's path: bring it back next to the cannon
	# (it stands still while charging and sucking) so the cannon keeps firing at it.
	vacuum.cell = cannon.cell - 1
	# Every shot during the whole charging stage waits the longer interval.
	var shots := 0
	var wrong := 0
	for _tick in range(CombatData.VACUUM_CHARGE_TICKS - 1):
		game.events.clear()
		game.apply({"op": "step_ticks", "count": 1})
		for event: Event in game.events:
			if event.code == "shot":
				shots += 1
				var ready_at: int = combat.ready[str(cannon.id)]
				if ready_at - game.s.tick != noisy:
					wrong += 1
	_expect(
		errors,
		shots > 0 and wrong == 0,
		(
			"shots in the charging stage must wait the longer interval: %d shots, %d wrong"
			% [shots, wrong]
		)
	)
	_expect(
		errors,
		vacuum.stage == "charging" and game.s.tick == until_tick - 1,
		"the noise must hold until the tick before the stage ends"
	)
	game.events.clear()
	game.apply({"op": "step_ticks", "count": 1})
	_expect(
		errors,
		vacuum.stage == "suction" and _codes(game).has("vacuum_noise_ended"),
		"the noise must end with the charging stage"
	)
	_expect(
		errors,
		(
			Modifiers.resolve("interval", base, game.s.modifiers, game.s.tick) == base
			and game.s.modifiers.is_empty()
		),
		"after charging, weapons must fire at their normal interval again"
	)
	var normal := 0
	for _tick in range(CombatData.VACUUM_SUCTION_TICKS - 1):
		game.events.clear()
		game.apply({"op": "step_ticks", "count": 1})
		for event: Event in game.events:
			if event.code == "shot":
				var ready_at: int = combat.ready[str(cannon.id)]
				if ready_at - game.s.tick == base:
					normal += 1
	_expect(errors, normal > 0, "shots in the suction stage must keep the normal interval")
	# A save in the middle of the noise keeps it and its end.
	var charging := _vacuum_wave("approach", [["cannon", 1, -1]])
	charging.apply({"op": "step_ticks", "count": 20})
	var saved := charging.s.to_dict()
	var loaded := RunState.from_dict(saved, charging.ruleset)
	_expect(
		errors,
		loaded.to_dict() == saved and loaded.modifiers.size() == 1,
		"a save in the middle of the noise must keep it"
	)
	var until: int = charging.s.modifiers[0].until_tick
	_expect(
		errors,
		(
			loaded.modifiers[0].until_tick == until
			and loaded.modifiers[0].holds(until - 1)
			and not loaded.modifiers[0].holds(until)
		),
		"a loaded noise must end on the tick the stage ends"
	)


static func _vacuum_suction(errors: Array) -> void:
	var width: int = _vacuum_wave("charging", []).s.floors.back().width
	# The nearest unmanned trap within 3 tiles goes; crewed weapons and stations never do.
	var game := _vacuum_wave(
		"charging",
		[
			["cannon", 1, 0],
			["kitchen", -2, -1],
			["mine", 2, -1],
			["wrapper", 4, -1],
			["wall", width + 2, -1],
		]
	)
	var floor: FloorState = game.s.floors.back()
	var fish := game.s.fish
	var mine_cell: int = floor.elements[2].cell
	game.apply({"op": "step_ticks", "count": 1})
	var kinds: Array = floor.elements.map(
		func(element: ElementState) -> String: return element.kind
	)
	_expect(
		errors,
		kinds == ["cannon", "kitchen", "wrapper", "wall"] and _codes(game).has("vacuum_suction"),
		(
			"suction must remove the nearest unmanned trap and keep crewed weapons and stations: %s"
			% [kinds]
		)
	)
	var sucked: Array = game.events.filter(
		func(event: Event) -> bool: return event.code == "vacuum_trap_sucked"
	)
	var sucked_event: Event = sucked[0]
	var trap_announced: bool = (
		sucked.size() == 1
		and sucked_event.fields.id == 902
		and sucked_event.fields.kind == "mine"
		and sucked_event.fields.cell == mine_cell
		and sucked_event.fields.floor == game.s.floors.size() - 1
		and _codes(game).has("element_destroyed")
		and not _codes(game).has("boss_destroyed")
	)
	_expect(errors, trap_announced, "the sucked trap must be announced: %s" % [sucked])
	_expect(errors, game.s.fish == fish, "a sucked trap must give no refund")
	_expect(
		errors,
		not game.combat_tiles.has(mine_cell),
		"the sucked trap's cell must stop being a tile"
	)
	# Another suction takes the next nearest one: the wall, 3 tiles away, before the wrapper at 4.
	var vacuum := game.s.combat.bosses[0]
	vacuum.stage = "charging"
	vacuum.stage_tick = CombatData.VACUUM_CHARGE_TICKS - 1
	game.apply({"op": "step_ticks", "count": 1})
	kinds = floor.elements.map(func(element: ElementState) -> String: return element.kind)
	_expect(
		errors,
		kinds == ["cannon", "kitchen", "wrapper"],
		"the next suction must take the wall at distance 3: %s" % [kinds]
	)
	# Equal distances go to the lowest element id.
	var tied := _vacuum_wave("charging", [["wrapper", 2, -1], ["mine", width + 1, -1]])
	var tied_floor: FloorState = tied.s.floors.back()
	var wrapper_id: int = tied_floor.elements[0].id
	var mine_id: int = tied_floor.elements[1].id
	tied.apply({"op": "step_ticks", "count": 1})
	_expect(
		errors,
		(
			wrapper_id < mine_id
			and tied_floor.elements.size() == 1
			and tied_floor.elements[0].id == mine_id
		),
		"equal distances must go to the lowest element id"
	)
	# Nothing in range, or nothing suckable in range: nothing happens.
	var far := _vacuum_wave(
		"charging", [["mine", 4, -1], ["cannon", 1, 0], ["kitchen", -3, -1], ["bouncer", 2, 0]]
	)
	far.apply({"op": "step_ticks", "count": 1})
	var far_floor: FloorState = far.s.floors.back()
	var nothing_sucked: bool = (
		far_floor.elements.size() == 4 and not _codes(far).has("vacuum_trap_sucked")
	)
	_expect(errors, nothing_sucked, "suction with no unmanned trap in range must do nothing")
	# A save after a suction loads unchanged, and the wave goes on.
	var after := _vacuum_wave("charging", [["mine", 1, -1]])
	after.apply({"op": "step_ticks", "count": 1})
	var saved := after.s.to_dict()
	_expect(
		errors,
		RunState.from_dict(saved, after.ruleset).to_dict() == saved,
		"a save after a suction must load unchanged"
	)
	after.apply({"op": "step_ticks", "count": CombatData.VACUUM_SUCTION_TICKS})
	_expect(errors, after.s.phase == "COMBAT", "the Vacuum wave must go on after a suction")


static func _vacuum_validates(errors: Array) -> void:
	var actors: Dictionary = ActorData.ACTORS.duplicate(true)
	var stages: Array = actors.vacuum.stages
	stages[1].ticks = 0
	stages[2].effects[0].event = "vacuum_nothing"
	var problems := Content.validation_errors({"actors": actors})
	_expect(
		errors,
		(
			problems.any(func(p: String) -> bool: return "noise needs a stage with ticks" in p)
			and problems.any(func(p: String) -> bool: return "event vacuum_nothing is neither" in p)
		),
		(
			"validation must catch a noise without ticks and an undeclared effect event: %s"
			% [problems]
		)
	)
	var elements: Dictionary = EconomyData.ELEMENTS.duplicate(true)
	elements.cannon.vacuum_suckable = true
	elements.kitchen.vacuum_suckable = true
	problems = Content.validation_errors({"elements": elements})
	_expect(
		errors,
		problems.filter(func(p: String) -> bool: return "suckable" in p).size() == 2,
		"validation must reject suckable weapons and stations: %s" % [problems]
	)
	var suckable_set: bool = (
		EconomyData.element("wall").get("vacuum_suckable", false)
		and EconomyData.element("wrapper").get("vacuum_suckable", false)
		and EconomyData.element("mine").get("vacuum_suckable", false)
		and EconomyData.element(EconomyData.LURE).get("vacuum_suckable", false)
		and not EconomyData.element("cannon").get("vacuum_suckable", false)
	)
	_expect(errors, suckable_set, "the suckable set is the unmanned traps and structures")
	var finale := Scenario.at_wave(CombatData.V1_FINAL_WAVE, Run.V1_RULES)
	var shown: Dictionary = finale.inspect().preview
	var text: String = Presentation.inspection(finale.inspect(), "en").preview.mechanics
	var preview_announces: bool = (
		shown.noise_percent == 50
		and shown.suction_range == 3
		and "50%" in text
		and "3 tiles" in text
	)
	_expect(
		errors,
		preview_announces,
		"the Vacuum's preview must announce its noise and suction: %s" % [text]
	)
