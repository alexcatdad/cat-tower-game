# gdlint: disable=max-file-lines
extends RefCounted

const Board = preload("res://sim/board.gd")
const Combat = preload("res://sim/combat.gd")
const Data = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Run = preload("res://sim/run.gd")
const Presentation = preload("res://tools/presentation.gd")
const RunState = preload("res://sim/state/run_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const SpawnState = preload("res://sim/state/spawn_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const DustballState = preload("res://sim/state/dustball_state.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const Events = preload("res://tests/events.gd")
const Modifiers = preload("res://sim/modifiers.gd")
const Scenario = preload("res://tests/scenario.gd")
const Economy = preload("res://sim/economy.gd")
const Event = preload("res://sim/event.gd")
const Encounter = preload("res://sim/encounter.gd")
const WavePlan = preload("res://sim/wave_plan.gd")


static func _state(wave: int = 1) -> RunState:
	var s := RunState.new(415, wave)
	s.floors.append(Board.generate(123, 1))
	s.kittens.append(KittenState.new(0, 0))
	s.kittens.append(KittenState.new(1, 12))
	return s


static func _step(s: RunState, routes: Dictionary, count: int) -> String:
	for _i in range(count):
		s.tick += 1
		var result := Combat.tick(s, routes)
		if not result.is_empty():
			return result
	return ""


## Advances a weapon's shot count to the first shot whose hit roll equals roll, so its
## next attack rolls exactly that. Rolls are per weapon, so nothing else is disturbed.
static func aim(s: RunState, weapon_id: int, roll: int) -> void:
	var shot: int = s.combat.shots.get(str(weapon_id), 0)
	while Combat.shot_roll(s, weapon_id, shot) != roll:
		shot += 1
	s.combat.shots[str(weapon_id)] = shot


static func _element(id: int, kind: String, cell: int, kitten: int = -1) -> ElementState:
	return ElementState.new(id, kind, cell, kitten)


static func _target(kind: String, hp: int, cell: int, id: int) -> EnemyState:
	var target := EnemyState.new(id, kind, cell, hp)
	target.distance = 1
	return target


## An enemy walking a route from its first tile.
static func _walker(kind: String, hp: int, path: Array, id: int) -> EnemyState:
	var origin: int = path[0]
	var walker := _target(kind, hp, origin, id)
	walker.path.assign(path)
	walker.distance = path.size() - 1
	return walker


## How many of the enemies the cover hides.
static func _hidden_count(s: RunState, enemies: Array[EnemyState]) -> int:
	var cover: Dictionary = Combat._cover(s, enemies)
	var hidden: Dictionary = cover.hidden
	return hidden.size()


static func _dicts(items: Array) -> Array:
	return items.map(func(item: RefCounted) -> Dictionary: return item.call("to_dict"))


static func _check_raids(errors: Array) -> void:
	for level: int in [2, 3]:
		var wave: int = (level - 1) * 5 + 1
		var raid := _state(wave)
		var floor := Board.generate(125, level)
		raid.floors.append(floor)
		var unscouted := Combat.preview(raid)
		raid.lookout = 1
		var scouted := Combat.preview(raid)
		var pattern := "column_then_flank" if level == 2 else "alternating_flanks"
		if unscouted.has("pattern") or scouted.get("pattern") != pattern or scouted.has("schedule"):
			errors.append("Lookout must reveal the general raid pattern before the exact schedule")
		raid.lookout = 2
		Combat.prepare(raid, {})
		var schedule := raid.combat.schedule
		var current := Combat.preview(raid)
		raid.ruleset.grouped_raids = false
		var legacy_preview := Combat.preview(raid)
		var legacy: Array = legacy_preview.schedule
		raid.ruleset.grouped_raids = true
		if current.schedule != _dicts(schedule) or legacy_preview.has("pattern"):
			errors.append("Lookout must match the prepared schedule for the current rules")
		var roster := schedule.map(func(spawn: SpawnState) -> String: return spawn.kind)
		if roster != legacy.map(func(spawn: Dictionary) -> String: return spawn.kind):
			errors.append("Raid groups must preserve the roster and budget")
		var entries: Array = []
		var previous_tick := 0
		var last_tick := 0
		for spawn in schedule:
			if spawn.at <= previous_tick:
				errors.append("Raid spawns must follow strictly increasing logical ticks")
			if Data.ENEMIES[spawn.kind].entries == "window":
				if floor.entries.has(spawn.entry):
					errors.append("Flyers must keep their window entry inside raid groups")
				last_tick = spawn.at
				continue
			if entries.is_empty() or spawn.entry != entries.back():
				if not entries.is_empty() and spawn.at - previous_tick < 70:
					errors.append("Raids must have a gap between groups")
				entries.append(spawn.entry)
			previous_tick = spawn.at
			last_tick = spawn.at
		if (
			entries.size() != level + 1
			or entries[0] != floor.entries[0]
			or entries[2] != floor.entries[0]
		):
			errors.append("Raids must alternate the main entrance with the flanks")
		for entry: int in floor.entries:
			if not entries.has(entry):
				errors.append("Raids must use every entrance")
		if schedule[0].at != 1 or last_tick != Data.SPAWN_WINDOW + 1:
			errors.append("Raid groups must preserve the first and last spawn tick")


static func _test_endurance_enemies(errors: Array) -> void:
	var beetle: Dictionary = Data.ENEMIES.beetle
	var crawler: Dictionary = Data.ENEMIES.crawler
	if beetle.stride >= Data.ENEMIES.bunny.stride or crawler.stride <= Data.ENEMIES.shielded.stride:
		errors.append(
			"The endurance beetle must move faster and the crawler slower than the campaign enemies"
		)
	if beetle.hp >= Data.ENEMIES.mouse.hp or crawler.hp <= Data.ENEMIES.shielded.hp:
		errors.append("The endurance beetle must have light stamina and the crawler heavy stamina")
	if beetle.cost >= crawler.cost or beetle.leak >= crawler.leak:
		errors.append(
			"The crawler must have a larger budget cost and comfort penalty than the beetle"
		)
	for wave: int in [14, 16, 30, 31]:
		var endurance := _state(wave)
		endurance.lookout = 2
		var standard: Array = Combat.preview(endurance).schedule
		for spawn: Dictionary in standard:
			if Data.ENDURANCE_ENEMY_DEBUTS.has(spawn.kind):
				errors.append("Standard schedules must exclude endurance enemies")
		endurance.use_ruleset(Ruleset.resolve(Run.ENDURANCE_RULES))
		var forecast := Combat.preview(endurance)
		Combat.prepare(endurance, {})
		if forecast.schedule != _dicts(endurance.combat.schedule):
			errors.append("Lookout must preview the same endurance roster that combat uses")
		var used_budget := 0
		for spawn: Dictionary in forecast.schedule:
			var cost: int = Data.ENEMIES[spawn.kind].cost
			used_budget += cost
			if wave < Data.ENDURANCE_ENEMY_DEBUTS.get(spawn.kind, 0):
				errors.append("Endurance enemies appeared before their unlock wave")
		if used_budget != forecast.budget:
			errors.append("Endurance enemies must consume their share of the wave budget")
		var forecast_schedule: Array = forecast.schedule
		for kind: String in Data.ENDURANCE_ENEMY_DEBUTS:
			if wave == Data.ENDURANCE_ENEMY_DEBUTS[kind] and forecast_schedule.front().kind != kind:
				errors.append("Endurance variants must make their debut on their unlock wave")
	for kind: String in Data.ENDURANCE_ENEMY_DEBUTS:
		var debut_wave: int = Data.ENDURANCE_ENEMY_DEBUTS[kind]
		var s := _state(debut_wave)
		s.use_ruleset(Ruleset.resolve(Run.ENDURANCE_RULES))
		s.lookout = 1
		var floor := s.floors[0]
		var routes := Board.routes(floor)
		Combat.prepare(s, routes)
		s.combat.schedule.resize(1)
		var entry := s.combat.schedule[0].entry
		var profile: Dictionary = Data.ENEMIES[kind]
		var stride: int = profile.stride
		var profile_hp: int = profile.hp
		_step(s, routes, stride - 1)
		var enemy := s.combat.enemies[0]
		if enemy.cell != entry or enemy.hp != profile_hp + WavePlan._difficulty_wave(s) - 1:
			errors.append(
				"Endurance variants must spawn with their configured stamina and movement delay"
			)
		_step(s, routes, 1)
		if enemy.cell == entry:
			errors.append("Endurance variants must advance when their movement delay elapses")
		_step(s, routes, 2000)
		if not Data.ability(kind, "settle_in").is_empty():
			var settled := Events.of(s.events, "enemy_settled")
			if settled.size() != 1 or s.comfort >= 100 or s.combat.enemies.size() != 1:
				errors.append(
					"A settle-in enemy must stay on the Nap Spot and keep draining comfort"
				)
		elif s.comfort != 100 - profile.leak:
			errors.append("Endurance variants must apply their configured comfort penalty")
		var en := Presentation.inspection(
			{"final_wave": s.final_wave, "preview": Combat.preview(s)}, "en"
		)
		var ro := Presentation.inspection(
			{"final_wave": s.final_wave, "preview": Combat.preview(s)}, "ro"
		)
		if (
			en.preview.enemy_labels[kind] != profile.name
			or ro.preview.enemy_labels[kind] == profile.name
		):
			errors.append("Lookout must show localized names for revealed endurance variants")


static func _test_weapon_catalog(errors: Array) -> void:
	var game := Run.new(42)
	var initial_hash := game.state_hash()
	var catalog: Dictionary = game.inspect().weapons
	var cannon: Dictionary = catalog.base.cannon
	var veteran: Dictionary = catalog.veteran
	if (
		catalog.base.sling.range_tiles != Board.weapon_range("sling", 1)
		or not catalog.requires_crew
	):
		errors.append("Inspect must expose the sling's range and report the crew requirement")
	var s := _state()
	Combat.prepare(s, {})
	var floor := s.floors[0]
	var weapon := _element(5, "cannon", floor.width, 0)
	floor.elements.append(weapon)
	var cannon_range: int = cannon.range_tiles
	var edge := _target("mouse", 50, weapon.cell + cannon_range, 1)
	var outside := _target("mouse", 50, edge.cell + 1, 0)
	aim(s, weapon.id, 0)
	Combat._fire(s, floor, [outside, edge])
	if (
		edge.hp != 50 - cannon.damage
		or outside.hp != 50
		or s.combat.ready["5"] != cannon.interval_ticks
	):
		errors.append("Inspect's range, damage and interval must agree with base cannon fire")

	var shield := _target("shielded", 50, edge.cell, 2)
	weapon.level = 2
	Modifiers.use_consumable(s.modifiers, "power", 0)
	aim(s, weapon.id, 82)
	Combat._attack(s, weapon, s.kittens[0], shield)
	if shield.hp != 50 or cannon.accuracy_percent != 82:
		errors.append("The cannon must miss a roll equal to its rookie accuracy")
	s.kittens[1].xp = veteran.min_xp
	aim(s, weapon.id, 82)
	Combat._attack(s, weapon, s.kittens[1], shield)
	var damage: int = (
		cannon.damage
		+ catalog.damage_per_level_above_one
		+ veteran.extra_damage
		+ catalog.power_buff_extra_damage
	)
	if (
		shield.hp != 50 - damage
		or s.combat.ready["5"] != cannon.interval_ticks + veteran.extra_interval_ticks
	):
		errors.append(
			"Inspect's damage and interval modifiers must agree with upgraded, buffed veteran fire"
		)
	aim(s, weapon.id, 93)
	Combat._attack(s, weapon, s.kittens[1], shield)
	if (
		shield.hp != 50 - damage
		or cannon.accuracy_percent + veteran.extra_accuracy_percentage_points != 93
	):
		errors.append("The cannon must miss a roll equal to its veteran accuracy")
	shield.hp = 50
	s.modifiers.clear()
	aim(s, weapon.id, 0)
	Combat._attack(s, weapon, s.kittens[0], shield)
	var rookie_damage: int = (
		cannon.damage + catalog.damage_per_level_above_one - catalog.rookie_shield_damage_penalty
	)
	if shield.hp != 50 - rookie_damage:
		errors.append("Inspect's rookie shield penalty must agree with actual fire")

	cannon.damage = 0
	if game.inspect().weapons.base.cannon.damage != 9 or game.state_hash() != initial_hash:
		errors.append(
			"Inspect's catalog must be independent of later inspections and authoritative state"
		)


static func _test_ballista_combat(errors: Array) -> void:
	var state := _state()
	state.use_ruleset(Ruleset.resolve(Run.ENDURANCE_RULES))
	Combat.prepare(state, {})
	var floor := FloorState.new()
	floor.width = 13
	floor.height = 11
	floor.entries = [65]
	floor.goal = 77
	var ballista := _element(5, "ballista", 70, 0)
	floor.elements.append(ballista)
	var routes := Board.routes(floor)
	if routes["basic:65"] == routes["smart:65"]:
		errors.append("Ballista coverage should change the weighted route of a smart raider.")
	var profile: Dictionary = Data.WEAPONS.ballista
	var profile_range: int = profile.range_tiles
	var edge := _target("mouse", 50, 70 + profile_range, 1)
	var outside := _target("mouse", 50, edge.cell + 1, 0)
	aim(state, ballista.id, 0)
	Combat._fire(state, floor, [outside, edge])
	if (
		edge.hp != 50 - profile.damage
		or outside.hp != 50
		or state.combat.ready.get("5") != profile.interval_ticks
	):
		(
			errors
			. append(
				"Ballista firing should follow its defined damage, firing interval, and Manhattan range."
			)
		)
	# Chonkinator reaches the first floor's attachment slot a third of the way up it.
	var finale := Scenario.at_wave(Data.ENDURANCE_FINAL_WAVE, Run.ENDURANCE_RULES)
	finale.apply({"op": "start_wave"})
	var boss := finale.s.combat.boss
	var attached := ElementState.new(900, "ballista", -1 - boss.route[0].slot)
	attached.level = 2
	finale.s.floors[0].elements.append(attached)
	@warning_ignore("integer_division")
	finale.apply({"op": "step_ticks", "count": Data.BOSS_STAGE_TICKS / 3})
	var before := boss.hp
	finale.apply({"op": "step_ticks", "count": 1})
	if (
		boss.route[0].slot < 0
		or before - boss.hp != Data.RESISTANCE.ballista + 3
		or not finale.s.floors[0].elements.has(attached)
	):
		errors.append("A level-two ballista should drain the boss's stamina and survive contact.")


## The sling follows its defined range, damage, interval and accuracy, and shoots flyers.
static func _test_sling_fire(errors: Array) -> void:
	var s := _state()
	Combat.prepare(s, {})
	var floor := s.floors[0]
	var profile: Dictionary = Data.WEAPONS.sling
	var damage: int = profile.damage
	var reach: int = profile.range_tiles
	var interval: int = profile.interval_ticks
	var sling := _element(5, "sling", floor.width, 0)
	floor.elements.append(sling)
	var edge := _target("mouse", 50, sling.cell + reach, 1)
	var outside := _target("mouse", 50, edge.cell + 1, 0)
	aim(s, sling.id, 0)
	Combat._fire(s, floor, [outside, edge])
	if edge.hp != 50 - damage or outside.hp != 50 or s.combat.ready.get("5") != interval:
		errors.append(
			"A sling must hit at its range edge, miss beyond it and recharge its interval"
		)
	# A roll equal to the accuracy misses; the roll below it hits.
	var accuracy: int = profile.accuracy_percent
	edge.hp = 50
	aim(s, sling.id, accuracy)
	Combat._attack(s, sling, s.kittens[0], edge)
	if edge.hp != 50:
		errors.append("A sling must miss a roll equal to its accuracy")
	aim(s, sling.id, accuracy - 1)
	Combat._attack(s, sling, s.kittens[0], edge)
	if edge.hp != 50 - damage:
		errors.append("A sling must hit the roll just under its accuracy")
	# It cannot fire again until its interval has passed.
	s.tick = 3
	edge.hp = 50
	s.combat.ready["5"] = s.tick + 1
	aim(s, sling.id, 0)
	Combat._fire(s, floor, [edge])
	if edge.hp != 50:
		errors.append("A sling must wait for its interval before firing again")
	s.tick += 1
	Combat._fire(s, floor, [edge])
	if edge.hp != 50 - damage:
		errors.append("A sling must fire again on the tick its interval ends")
	# Each level above one adds damage.
	var level_two := _element(6, "sling", floor.width * 5, 0)
	level_two.level = 2
	floor.elements.append(level_two)
	var near := _target("mouse", 50, level_two.cell + 1, 2)
	aim(s, level_two.id, 0)
	Combat._fire(s, floor, [near])
	if near.hp != 50 - damage - Data.DAMAGE_PER_LEVEL:
		errors.append("A level-two sling must hit harder than a level-one one (%d)" % near.hp)


## A mob killed on the tick it reaches the Nap Spot counts as a kill and not as a leak: weapons
## fire before the tick settles who got through, so a mob at zero hp never costs comfort.
static func _test_same_tick_arrival(errors: Array) -> void:
	var cannon_damage: int = Data.WEAPONS.cannon.damage
	for armed: bool in [false, true]:
		var s := _state()
		s.phase = "COMBAT"
		var floor := s.floors[0]
		Combat.prepare(s, Board.routes(floor))
		s.combat.schedule.clear()
		s.combat.next = 0
		var route: Array = Board.routes(floor)["basic:%d" % floor.entries[0]]
		var path: Array[int] = []
		path.assign(route.slice(route.size() - 2))
		var mouse := _walker("mouse", cannon_damage, path, 0)
		mouse.progress = 2399
		s.combat.enemies.assign([mouse])
		if armed:
			floor.elements.append(_element(5, "cannon", floor.goal - 1, 0))
			aim(s, 5, 0)
		var comfort := s.comfort
		var outcome := _step(s, {}, 1)
		var arrived := Events.coarse(s.events).any(
			func(event: Dictionary) -> bool: return event.code == "enemy_arrived"
		)
		if armed:
			if (
				s.combat.kills != 1
				or s.combat.leaks != 0
				or s.comfort != comfort
				or arrived
				or outcome != "cleared"
			):
				(
					errors
					. append(
						"A mob killed on the tick it reaches the Nap Spot must count as a kill, not a leak"
					)
				)
		elif s.combat.kills != 0 or s.combat.leaks != 1 or s.comfort >= comfort or not arrived:
			errors.append("An unopposed mob reaching the Nap Spot must leak and cost comfort")


## A weapon stops firing while its kitten is injured: a spare kitten takes over at once, and with
## none the weapon stays silent until the injured kitten recovers and is crewed again.
static func _test_injured_crew_stops_firing(errors: Array) -> void:
	var s := _state()
	s.phase = "COMBAT"
	var floor := s.floors[0]
	Combat.prepare(s, Board.routes(floor))
	var cannon := _element(5, "cannon", floor.goal - 1, 0)
	floor.elements.append(cannon)
	var target := _target("mouse", 500, floor.goal, 0)
	s.combat.enemies.assign([target])
	s.tick = 100
	aim(s, cannon.id, 0)
	Combat._fire(s, floor, s.combat.enemies)
	if target.hp >= 500:
		errors.append("A crewed weapon must fire before any injury")
	# The spare takes the weapon over, so it fires again once recharged.
	s.combat.ready.clear()
	Economy.injure(s, 0, cannon.id)
	if cannon.kitten != 1:
		errors.append("A spare kitten must crew the weapon of an injured kitten")
	var hp := target.hp
	aim(s, cannon.id, 0)
	Combat._fire(s, floor, s.combat.enemies)
	if target.hp >= hp:
		errors.append("The spare kitten must fire the weapon")
	# With no spare the weapon is unmanned and silent.
	s.combat.ready.clear()
	Economy.injure(s, 1, cannon.id)
	hp = target.hp
	aim(s, cannon.id, 0)
	Combat._fire(s, floor, s.combat.enemies)
	if cannon.kitten != -1 or target.hp != hp:
		errors.append("A weapon with every kitten injured must not fire")
	# The first kitten to recover is put back on the weapon, which then fires again.
	s.tick = s.kittens[0].injured_until
	Economy.produce(s)
	if cannon.kitten < 0 or s.kittens[cannon.kitten].injured_until > 0:
		errors.append("A recovered kitten must be crewed back onto the idle weapon")
	s.combat.ready.clear()
	aim(s, cannon.id, 0)
	Combat._fire(s, floor, s.combat.enemies)
	if target.hp >= hp:
		errors.append("A weapon must fire again once its kitten has recovered")


static func _test_dustball_fragments(errors: Array) -> void:
	var s := _state()
	s.use_ruleset(Ruleset.resolve(Run.V1_RULES))
	s.challenges["great_dustball"] = DustballState.new(s.wave)
	var floor := s.floors[0]
	var routes := Board.routes(floor)
	Combat.prepare(s, routes)
	s.combat.next = s.combat.schedule.size()
	var route_cells: Array = routes["basic:%d" % floor.entries[0]]
	var path: Array[int] = []
	path.assign(route_cells)
	var dustball := _walker("great_dustball", 0, path, s.combat.schedule[-1].id)
	s.combat.enemies = [dustball]
	if Combat.tick(s, routes) != "" or s.combat.enemies.size() != Data.DUSTBALL_SPLIT_COUNT:
		errors.append("Defeating the Dustball must leave all of its fragments to fight")
		return
	var ids := {}
	for enemy in s.combat.enemies:
		if enemy.kind != "bunny" or enemy.cell != dustball.cell or enemy.id <= dustball.id:
			errors.append(
				"Dustball fragments must spawn as distinct dust bunnies on its defeat tile"
			)
		ids[enemy.id] = true
	if ids.size() != Data.DUSTBALL_SPLIT_COUNT:
		errors.append("Dustball fragments must have unique enemy IDs")
	var escaping := s.combat.enemies[0]
	escaping.index = path.size() - 1
	escaping.cell = path.back()
	escaping.distance = 0
	Combat.tick(s, routes)
	if (
		s.challenge("great_dustball").status != "lost"
		or s.combat.leaks != 1
		or not Events.coarse(s.events).has({"code": "dustball_escaped"})
	):
		errors.append("A Dustball fragment reaching the Nap Spot must forfeit the challenge")


static func _test_combat_injury(errors: Array) -> void:
	var s := _state()
	s.phase = "COMBAT"
	var floor := s.floors[0]
	Combat.prepare(s, Board.routes(floor))
	var cannon := _element(7, "cannon", floor.goal - 1, 0)
	floor.elements.append(cannon)
	var far := _target("crawler", 50, floor.goal - 1 - 3 * floor.width, 0)
	Combat._threaten_crews(s, floor, far)
	if not far.threatened.is_empty():
		errors.append("Mobs more than one tile from a crewed weapon must not threaten its kitten")
	var injuries := 0
	for id in range(200):
		s.kittens[0].injured_until = 0
		cannon.kitten = 0
		var crawler := _target("crawler", 50, floor.goal, id)
		Combat._threaten_crews(s, floor, crawler)
		var injured := s.kittens[0].injured_until > 0
		s.kittens[0].injured_until = 0
		cannon.kitten = 0
		Combat._threaten_crews(s, floor, crawler)
		if s.kittens[0].injured_until > 0:
			errors.append("Each mob must roll only once per crewed weapon")
			return
		if injured:
			injuries += 1
	if injuries < 15 or injuries > 45:
		errors.append(
			"Crawlers next to a crew must injure about 15%% of the time, got %d/200" % injuries
		)
	s.kittens[0].injured_until = 0
	cannon.kitten = 0
	var before := 0
	for id in range(200, 400):
		Combat._threaten_crews(s, floor, _target("bunny", 50, floor.goal, id))
		if s.kittens[0].injured_until > 0:
			before += 1
			s.kittens[0].injured_until = 0
			cannon.kitten = 0
	if before >= injuries:
		errors.append("Bunnies must injure less often than crawlers")
	s.kittens[0].injured_until = 0
	s.kittens[1].injured_until = 0
	cannon.kitten = 0
	var id := 400
	while s.kittens[0].injured_until == 0:
		Combat._threaten_crews(s, floor, _target("crawler", 50, floor.goal, id))
		id += 1
	if (
		cannon.kitten != 1
		or not Events.coarse(s.events).has(
			{"code": "kitten_injured", "args": [0, EconomyData.RECOVERY_TICKS]}
		)
	):
		errors.append(
			"An injured crew kitten must leave its weapon and a healthy spare must step in"
		)


static func _ticks_to_cross(
	s: RunState, floor: FloorState, walker: EnemyState, tiles: int, tile_map: Dictionary = {}
) -> int:
	var ticks := 0
	var target := walker.index + tiles
	while walker.index < target and ticks < 10_000:
		s.tick += 1
		ticks += 1
		Combat._move(s, floor, walker, tile_map)
	return ticks


static func _test_pickpocket(errors: Array) -> void:
	var s := _state(Data.SQUIRREL_DEBUT)
	var floor := s.floors[0]
	var routes := Board.routes(floor)
	Combat.prepare(s, routes)
	if s.combat.schedule[0].kind != "squirrel":
		errors.append("The squirrel pickpocket must debut on wave %d" % Data.SQUIRREL_DEBUT)
	var route_cells: Array = routes["basic:%d" % floor.entries[0]]
	var path: Array[int] = []
	path.assign(route_cells)
	s.combat.schedule.clear()
	s.fish = 5
	s.comfort = 80
	var thief := _walker("squirrel", 50, path, 0)
	thief.index = path.size() - 1
	thief.cell = path.back()
	thief.distance = 0
	s.combat.enemies.assign([thief])
	Combat.tick(s, routes)
	if (
		s.fish != 5 - int(Data.ENEMIES.squirrel.steals_fish)
		or s.comfort != 80
		or not s.combat.enemies.is_empty()
	):
		errors.append(
			(
				"A pickpocket must steal fish, spare comfort and escape (%d fish, %d comfort)"
				% [s.fish, s.comfort]
			)
		)
	var broke := _walker("squirrel", 50, path, 1)
	broke.index = path.size() - 1
	broke.cell = path.back()
	broke.distance = 0
	s.combat.enemies.assign([broke])
	s.fish = 1
	Combat.tick(s, routes)
	if s.fish != 0:
		errors.append("A pickpocket can only take the fish there is")


static func _test_bouncer(errors: Array) -> void:
	var s := _state()
	var floor := s.floors[0]
	var routes := Board.routes(floor)
	Combat.prepare(s, routes)
	var route_cells: Array = routes["basic:%d" % floor.entries[0]]
	var path: Array[int] = []
	path.assign(route_cells)
	var bouncer := _element(40, "bouncer", path[3], 0)
	floor.elements.assign([bouncer])
	var tiles := {path[3]: bouncer}
	var mice: Array[EnemyState] = []
	for id in range(3):
		mice.append(_walker("mouse", 50, path, id))
	var gecko := _walker("gecko", 50, path, 3)
	s.combat.enemies.assign(mice + [gecko])
	# Walk everyone well past the bouncer's tile; abilities off so strides are plain.
	s.ruleset.mob_abilities = false
	for tick in range(int(Data.ENEMIES.mouse.stride) * 4 * 8):
		s.tick += 1
		for enemy in s.combat.enemies:
			Combat._move(s, floor, enemy, tiles)
	if mice[0].index != 3 or mice[1].index != 3 or mice[0].held_by != 40 or mice[1].held_by != 40:
		errors.append("A cushion bouncer must hold the first two mobs on its tile")
	if mice[2].index <= 3 or mice[2].held_by != -1:
		errors.append("A third mob must squeeze past a full bouncer")
	if gecko.index <= 3 or gecko.held_by != -1:
		errors.append("Climbers must not be held by a bouncer")
	# Swipes: every held mob takes the swipe damage, then the kitten waits its interval.
	var damage := int(EconomyData.ELEMENTS.bouncer.holds.damage)
	Combat._swipe(s, floor, s.combat.enemies)
	Combat._swipe(s, floor, s.combat.enemies)
	if mice[0].hp != 50 - damage or mice[1].hp != 50 - damage or mice[2].hp != 50:
		errors.append("A bouncer must swipe each held mob once per interval")
	# An injured crew lets the held mobs go.
	s.kittens[0].injured_until = s.tick + 100
	s.tick += 1
	Combat._move(s, floor, mice[0], tiles)
	if mice[0].held_by != -1:
		errors.append("A bouncer whose kitten is injured must release its mobs")
	s.ruleset.mob_abilities = true


## An enemy standing on a tile of its path, a tick short of stepping off it.
static func _poised(kind: String, path: Array[int], index: int, id: int) -> EnemyState:
	var enemy := _walker(kind, 50, path, id)
	enemy.index = index
	enemy.cell = path[index]
	enemy.distance = path.size() - 1 - index
	var stride: int = Data.ENEMIES[kind].stride
	enemy.progress = stride * Combat.MOVEMENT_UNIT - 1
	return enemy


## Spring paw, suspicious cucumber and scratching post: each acts on a ground mob that steps onto
## its tile, flyers and bosses are not affected, and the legacy v0.1 rules do not sell them.
static func _test_tile_traps(errors: Array) -> void:
	var s := _state()
	var floor := s.floors[0]
	var routes := Board.routes(floor)
	Combat.prepare(s, routes)
	var route_cells: Array = routes["basic:%d" % floor.entries[0]]
	var path: Array[int] = []
	path.assign(route_cells)
	if path.size() < 10:
		errors.append("Tile trap fixture needs a path of at least ten tiles")
		return
	s.ruleset.mob_abilities = false
	var stride := int(Data.ENEMIES.mouse.stride)
	# Spring paw: flings the first mob back 2 tiles, then recharges for 80 ticks.
	var paw := _element(50, "spring_paw", path[3])
	var paw_tiles := {path[3]: paw}
	s.tick = 10
	var first := _poised("mouse", path, 2, 0)
	Combat._move(s, floor, first, paw_tiles)
	if first.index != 1 or first.cell != path[1] or first.progress != 0:
		errors.append("A spring paw must fling the first mob two tiles back (%d)" % first.index)
	if s.combat.ready.get("50") != 90 or _codes(s, "enemy_flung").size() != 1:
		errors.append("A spring paw must recharge for 80 ticks and report the fling")
	var flung_event: Event = _codes(s, "enemy_flung")[0]
	if flung_event.fields.tiles != 2 or flung_event.fields.enemy_id != 0:
		errors.append("The fling event must carry the tiles and the enemy")
	s.tick = 20
	var second := _poised("mouse", path, 2, 1)
	Combat._move(s, floor, second, paw_tiles)
	if second.index != 3 or _codes(s, "enemy_flung").size() != 1:
		errors.append("A recharging spring paw must let mobs through")
	s.tick = 90
	var third := _poised("mouse", path, 2, 2)
	Combat._move(s, floor, third, paw_tiles)
	if third.index != 1 or _codes(s, "enemy_flung").size() != 2:
		errors.append("A recharged spring paw must fling again")
	var upgraded := _element(51, "spring_paw", path[3])
	upgraded.level = 3
	s.tick = 100
	Combat._move(s, floor, _poised("mouse", path, 2, 3), {path[3]: upgraded})
	var shortened: int = EconomyData.SPRING_PAW_RECHARGE - EconomyData.SPRING_PAW_RECHARGE_STEP * 2
	if s.combat.ready.get("51") != 100 + shortened:
		errors.append("Spring paw levels must shorten its recharge")
	# Never behind the first tile.
	var near_start := _element(52, "spring_paw", path[1])
	var early := _poised("mouse", path, 0, 4)
	Combat._move(s, floor, early, {path[1]: near_start})
	if early.index != 0 or early.cell != path[0]:
		errors.append("A spring paw must never push a mob behind its first tile")
	# Climbers are flung like other ground mobs; flyers ignore it.
	var gecko := _poised("gecko", path, 2, 5)
	var fast_paw := _element(53, "spring_paw", path[3])
	fast_paw.level = 3
	var pair := {path[3]: fast_paw, path[4]: _element(54, "spring_paw", path[4])}
	s.events.clear()
	Combat._move(s, floor, gecko, pair)
	if gecko.index != 1:
		errors.append("A climbing mob must be flung by a spring paw")
	# The paw rearms before this gecko walks two tiles. A save must remember the fling.
	gecko = EnemyState.from_dict(gecko.to_dict())
	for tick in range(101, 401):
		s.tick = tick
		Combat._move(s, floor, gecko, pair)
	if gecko.index < 5 or _codes(s, "enemy_flung").size() != 2:
		errors.append("A slow gecko must clear both recharged paws after one fling from each")
	var moth := _poised("moth", path, 2, 6)
	var flings_before := _codes(s, "enemy_flung").size()
	Combat._move(s, floor, moth, pair)
	if moth.index != 3 or _codes(s, "enemy_flung").size() != flings_before:
		errors.append("Flyers must ignore a spring paw")

	# Suspicious cucumber: the mob walks back for 40 ticks, resumes, and is scared once.
	var cucumber := _element(60, "cucumber", path[3])
	var cucumber_tiles := {path[3]: cucumber}
	s.events.clear()
	s.tick = 10
	var scared := _poised("mouse", path, 2, 10)
	Combat._move(s, floor, scared, cucumber_tiles)
	if scared.index != 3 or scared.scared_until != 51 or _codes(s, "enemy_scared").size() != 1:
		errors.append("A cucumber must scare a mob that steps onto it for 40 ticks")
	var lowest := scared.index
	var monotone := true
	for tick in range(11, 51):
		s.tick = tick
		var before := scared.index
		Combat._move(s, floor, scared, cucumber_tiles)
		monotone = monotone and scared.index <= before
		lowest = mini(lowest, scared.index)
	if not monotone or lowest >= 3:
		errors.append("A scared mob must walk back along its path (%d)" % lowest)
	var turning := scared.index
	var peak := turning
	for tick in range(51, 51 + 8 * stride):
		s.tick = tick
		Combat._move(s, floor, scared, cucumber_tiles)
		peak = maxi(peak, scared.index)
	if peak <= turning or scared.index < 3:
		errors.append("A scared mob must resume walking forward after 40 ticks")
	if _codes(s, "enemy_scared").size() != 1:
		errors.append("A cucumber must scare each mob at most once")
	var other := _poised("mouse", path, 2, 11)
	s.tick = 600
	Combat._move(s, floor, other, cucumber_tiles)
	if other.scared_until == 0 or s.combat.ready.has("60"):
		errors.append("A cucumber is never used up or recharging: every new mob is scared")
	var cucumber_moth := _poised("moth", path, 2, 12)
	Combat._move(s, floor, cucumber_moth, cucumber_tiles)
	if cucumber_moth.scared_until != 0 or cucumber_moth.index != 3:
		errors.append("Flyers must ignore a cucumber")
	var shy := _poised("mouse", path, 0, 13)
	shy.scared_until = 700
	s.tick = 650
	Combat._move(s, floor, shy, {})
	if shy.index != 0 or shy.cell != path[0]:
		errors.append("A scared mob must stop at the first tile of its path")

	# Scratching post: 3 damage and a 20-tick stop, once per mob.
	var post := _element(70, "scratching_post", path[3])
	var post_tiles := {path[3]: post}
	s.events.clear()
	s.tick = 10
	var scratched := _poised("mouse", path, 2, 20)
	Combat._move(s, floor, scratched, post_tiles)
	if scratched.hp != 50 - EconomyData.SCRATCH_DAMAGE or scratched.index != 3:
		errors.append("A scratching post must deal 3 damage to a mob that steps onto it")
	var held := scratched.progress
	for tick in range(11, 31):
		s.tick = tick
		Combat._move(s, floor, scratched, post_tiles)
	if scratched.progress != held or scratched.index != 3:
		errors.append("A scratching post must stop the mob for 20 ticks")
	s.tick = 31
	Combat._move(s, floor, scratched, post_tiles)
	if scratched.progress <= held:
		errors.append("A scratching post must release the mob after 20 ticks")
	scratched.index = 2
	scratched.cell = path[2]
	scratched.progress = stride * Combat.MOVEMENT_UNIT - 1
	Combat._move(s, floor, scratched, post_tiles)
	if scratched.hp != 50 - EconomyData.SCRATCH_DAMAGE or _codes(s, "enemy_scratched").size() != 1:
		errors.append("A scratching post must act once per mob")
	var next_mob := _poised("mouse", path, 2, 21)
	Combat._move(s, floor, next_mob, post_tiles)
	if next_mob.hp != 50 - EconomyData.SCRATCH_DAMAGE or _codes(s, "enemy_scratched").size() != 2:
		errors.append("A scratching post must scratch every new mob, with no recharge")
	var post_moth := _poised("moth", path, 2, 22)
	Combat._move(s, floor, post_moth, post_tiles)
	if post_moth.hp != 50 or post_moth.distracted_until() != 0:
		errors.append("Flyers must ignore a scratching post")

	# Raccoons switch them off like a mine or a wrapper.
	s.ruleset.mob_abilities = true
	var raccoon := _poised("raccoon", path, 2, 30)
	var raccoon_post := _element(71, "scratching_post", path[3])
	Combat._move(s, floor, raccoon, {path[3]: raccoon_post})
	if not s.combat.disarmed.has("71") or raccoon.hp != 50:
		errors.append("A raccoon must disarm a scratching post")
	s.ruleset.mob_abilities = false

	# Pillow wall: holds every mob that steps on it until 6 ticks after the first, then is gone.
	var pillow := _element(80, "pillow_wall", path[3])
	floor.elements.assign([pillow])
	var pillow_tiles := {path[3]: pillow}
	s.events.clear()
	s.tick = 100
	var chewer := _poised("mouse", path, 2, 40)
	Combat._move(s, floor, chewer, pillow_tiles)
	if chewer.index != 3 or _codes(s, "pillow_chewing").size() != 1:
		errors.append("A pillow wall must start chewing when a mob steps onto it")
	var chewed_progress := chewer.progress
	var pillow_second := _poised("mouse", path, 2, 41)
	s.tick = 102
	Combat._move(s, floor, pillow_second, pillow_tiles)
	if _codes(s, "pillow_chewing").size() != 1 or pillow_second.distracted_until() != 106:
		errors.append("Every mob on a pillow wall is held until the same tick")
	s.tick = 105
	Combat._move(s, floor, chewer, pillow_tiles)
	if chewer.progress != chewed_progress:
		errors.append("A pillow wall must hold the mob while it is chewed")
	s.tick = 106
	Combat._finish_chewing(s)
	if floor.elements.has(pillow) or _codes(s, "pillow_chewed").size() != 1:
		errors.append("A chewed pillow wall must be gone")
	if not s.combat.chewing.is_empty():
		errors.append("A chewed pillow wall must leave no chewing record")
	if EconomyData.element("pillow_wall").get("blocks_path", false):
		errors.append("A pillow wall must never block the path")
	floor.elements.assign([])

	# Arrow rug: carries the first ground mob to the neighbouring tile of its route, once.
	var rug_cell: int = path[3]
	var rug := _element(81, "rug", rug_cell)
	rug.facing = "right"
	floor.elements.assign([rug])
	var rug_tiles := {rug_cell: rug}
	s.events.clear()
	s.tick = 200
	var rug_walker := _poised("mouse", path, 2, 50)
	var rug_target := Board.facing_cell(floor, rug_cell, "right")
	var expected_index := path.find(rug_target)
	Combat._move(s, floor, rug_walker, rug_tiles)
	if expected_index < 0:
		errors.append("The rug test needs the tile beside the rug on the path")
	else:
		if rug_walker.index != expected_index or _codes(s, "rug_nudged").size() != 1:
			errors.append(
				"A rug must carry a mob to the tile beside it when that tile is on its route"
			)
		rug_walker.index = 3
		rug_walker.cell = rug_cell
		Combat._enter(s, floor, rug, rug_walker)
		if rug_walker.index != 3 or _codes(s, "rug_nudged").size() != 1:
			errors.append("A rug must nudge a mob only once")
	rug.facing = "up"
	var sideways := _poised("mouse", path, 2, 51)
	Combat._move(s, floor, sideways, rug_tiles)
	if sideways.index != 3 or _codes(s, "rug_nudged").size() != 1:
		errors.append("A rug facing off the route must leave the mob on its way")
	if EconomyData.element("rug").get("blocks_path", false):
		errors.append("A rug must never block the path")
	floor.elements.assign([])

	# Content: bosses are not triggered (they only collide), and only the v1 rules sell them.
	var current := Ruleset.resolve(Run.V1_RULES)
	for kind: String in ["spring_paw", "cucumber", "scratching_post"]:
		var traits := EconomyData.element(kind)
		if traits.has("boss_contact_triggers") or traits.has("boss_contact_damage"):
			errors.append("%s must not hurt or trigger on a climbing boss" % kind)
		if not Data.RESISTANCE.has(kind):
			errors.append("%s needs a resistance against Chonkinator" % kind)
		for older: String in [Run.LEGACY_RULES, Run.RULES, Run.ENDURANCE_RULES]:
			var rules := Ruleset.resolve(older)
			if not rules.catalog_excludes.has(kind) or rules.price_catalog().has(kind):
				errors.append("The %s rules must not sell %s" % [older, kind])
		if current.catalog_excludes.has(kind) or not current.price_catalog().has(kind):
			errors.append("The v1 rules must sell %s" % kind)
	# Quiet-tick fast-forward is refused while a mob walks back, since it moves every tick.
	var quiet := _state()
	Combat.prepare(quiet, routes)
	var walker := _poised("mouse", path, 5, 40)
	walker.progress = 0
	walker.scared_until = quiet.tick + 30
	quiet.combat.enemies.assign([walker])
	quiet.phase = "COMBAT"
	if Combat.fast_forward(quiet, {}, 20) != 0:
		errors.append("Fast-forward must not skip ticks while a mob is scared")
	s.ruleset.mob_abilities = true


static func _test_climbers(errors: Array) -> void:
	var s := _state(Data.GECKO_DEBUT)
	var floor := s.floors[0]
	# A wall line across column 4 that other mobs must walk around through the edge rows.
	for y in range(1, floor.height - 1):
		floor.elements.append(_element(100 + y, "wall", y * floor.width + 4))
	var routes := Board.routes(floor)
	var entry: int = floor.entries[0]
	var basic: Array = routes["basic:%d" % entry]
	var climb: Array = routes["climb:%d" % entry]
	var tiles := Combat.tiles(floor)
	var over_wall := climb.filter(func(cell: int) -> bool: return tiles.has(cell))
	if (
		basic.any(func(cell: int) -> bool: return tiles.has(cell))
		or over_wall.size() != 1
		or climb.size() >= basic.size()
	):
		errors.append(
			"A climber must take the shorter route over a wall line that others go around"
		)
	# Climbing: leaving a wall tile takes CLIMB_WALL_PERCENT of the stride.
	Combat.prepare(s, routes)
	var gecko := _walker("gecko", 50, climb, 0)
	var at_wall: int = climb.find(over_wall[0])
	_ticks_to_cross(s, floor, gecko, at_wall, tiles)
	var climbing := _ticks_to_cross(s, floor, gecko, 1, tiles)
	var stride := int(Data.ENEMIES.gecko.stride)
	if climbing != stride * Data.CLIMB_WALL_PERCENT / 100:
		errors.append(
			(
				"A climber must take %d%% of its stride to cross a wall (%d)"
				% [Data.CLIMB_WALL_PERCENT, climbing]
			)
		)
	if s.combat.schedule[0].kind != "gecko":
		errors.append("The curtain gecko must debut on wave %d" % Data.GECKO_DEBUT)


## A combat state under the v1 rules, the only ones that field the Household Rebellion.
static func _v1_state(wave: int) -> RunState:
	var s := _state(wave)
	s.use_ruleset(Ruleset.resolve(Run.V1_RULES))
	return s


## At this density a pair can span several other visitors' original arrival times.
static func _test_crowded_schedule(errors: Array) -> void:
	var s := _v1_state(999)
	s.seed = 1
	s.final_wave = 1000
	s.floors[0] = preload("res://sim/layout.gd").floor_from("t5_ring")
	var rows := WavePlan._schedule(s, true)
	if rows.is_empty():
		errors.append("A crowded wave needs visitors")
		return
	var prev: int = 0
	for spawn in rows:
		if spawn.at <= prev:
			errors.append("Scout must give each visitor its own tick in arrival order")
			return
		if spawn.partner >= 0 and spawn.partner < spawn.id:
			var first := rows[spawn.partner]
			if spawn.at - first.at != Data.SOCK_PAIR_GAP_TICKS or spawn.entry != first.entry:
				errors.append("Crowded waves must preserve the gap and entrance of a sock pair")
				return
		prev = spawn.at
	if prev > Data.SPAWN_WINDOW + 1:
		errors.append("This crowd fits inside the regular spawn window")


## Household Rebellion: the odd sock's pair and the slipper's stomp.
static func _test_household(errors: Array) -> void:
	var s := _v1_state(Data.SOCK_DEBUT)
	var floor := s.floors[0]
	var routes := Board.routes(floor)
	Combat.prepare(s, routes)
	var schedule := s.combat.schedule
	var pair_ok := (
		schedule.size() > 2
		and schedule[0].kind == "sock"
		and schedule[1].kind == "sock"
		and schedule[0].partner == 1
		and schedule[1].partner == 0
		and schedule[1].entry == schedule[0].entry
		and schedule[1].at == schedule[0].at + Data.SOCK_PAIR_GAP_TICKS
		and schedule[2].partner == -1
	)
	if not pair_ok:
		errors.append("The odd sock must debut on wave %d as a pair of partners" % Data.SOCK_DEBUT)
	for older: String in [Run.LEGACY_RULES, Run.RULES, Run.ENDURANCE_RULES]:
		var other := _state(Data.SOCK_DEBUT)
		other.use_ruleset(Ruleset.resolve(older))
		Combat.prepare(other, routes)
		if other.combat.schedule.any(func(spawn: SpawnState) -> bool: return spawn.kind == "sock"):
			errors.append("The %s rules must not field the odd sock" % older)
	var route_cells: Array = routes["basic:%d" % floor.entries[0]]
	var path: Array[int] = []
	path.assign(route_cells)
	var stride := int(Data.ENEMIES.sock.stride)

	# Pair: repelling one sock speeds its partner up to 150% for the rest of the wave.
	s.combat.schedule.clear()
	s.combat.next = 0
	var first := _walker("sock", 9, path, 0)
	var second := _walker("sock", 9, path, 1)
	first.partner = 1
	second.partner = 0
	s.combat.enemies.assign([first, second])
	var alone := _walker("sock", 9, path, 2)
	if _ticks_to_cross(s, floor, alone, 1) != stride:
		errors.append("A sock with its partner must move at its usual stride")
	first.hp = 0
	Combat._resolve_enemies(s, Encounter.contexts(s))
	var hastened := _codes(s, "sock_partner_hastened")
	if not second.hasted or hastened.size() != 1 or s.combat.enemies != [second]:
		errors.append("A repelled sock must speed up its partner (once, with an event)")
	var hasted_ticks := _ticks_to_cross(s, floor, second, 1)
	@warning_ignore("integer_division")
	if hasted_ticks != stride * 2 / 3:
		errors.append("A hasted sock must take two thirds of its stride (%d ticks)" % hasted_ticks)
	var saved := second.to_dict()
	if not EnemyState.from_dict(saved).hasted or EnemyState.from_dict(saved).partner != 0:
		errors.append("A hasted sock must save and load")

	# A partner that has not spawned yet arrives hasted; a partner that leaks speeds nothing.
	var early := _v1_state(Data.SOCK_DEBUT)
	Combat.prepare(early, routes)
	var sock_a := _walker("sock", 9, path, 0)
	sock_a.partner = 1
	early.combat.enemies.assign([sock_a])
	early.combat.next = 1
	sock_a.hp = 0
	Combat._resolve_enemies(early, Encounter.contexts(early))
	var late_spawn := early.combat.schedule[1]
	if not late_spawn.hasted:
		errors.append("A sock whose partner is repelled before it spawns must arrive hasted")
	early.combat.elapsed = late_spawn.at
	Combat._spawn(early, routes)
	var arrived: EnemyState = early.combat.enemies.back()
	if arrived.id != 1 or not arrived.hasted or arrived.partner != 0:
		errors.append("A hasted spawn must come out hasted, with its partner recorded")
	var runner := _walker("sock", 9, path, 0)
	runner.partner = 1
	runner.index = path.size() - 1
	runner.distance = 0
	var waiting := _walker("sock", 9, path, 1)
	waiting.partner = 0
	var leaky := _v1_state(Data.SOCK_DEBUT)
	Combat.prepare(leaky, routes)
	leaky.combat.enemies.assign([runner, waiting])
	Combat._resolve_enemies(leaky, Encounter.contexts(leaky))
	if waiting.hasted:
		errors.append("A sock reaching the Nap Spot must not speed up its partner")

	# Stomp: the slipper's first trap is flattened for 120 ticks and recovers.
	var stomp_state := _v1_state(Data.SLIPPER_DEBUT)
	Combat.prepare(stomp_state, routes)
	if stomp_state.combat.schedule[0].kind != "slipper":
		errors.append("The stomping slipper must debut on wave %d" % Data.SLIPPER_DEBUT)
	var slipper := _walker("slipper", 50, path, 0)
	var slipper_stride := int(Data.ENEMIES.slipper.stride)
	slipper.progress = slipper_stride * 100 - 1
	var wrapper := _element(20, "wrapper", path[1])
	var mine := _element(21, "mine", path[2])
	var traps := {path[1]: wrapper, path[2]: mine}
	# The recovery announcement names the placed element, so the traps stand on the floor too.
	stomp_state.floors[0].elements.append_array([wrapper, mine])
	stomp_state.tick = 100
	stomp_state.combat.enemies.assign([slipper])
	Combat._move(stomp_state, floor, slipper, traps)
	var stomped := stomp_state.combat.stomped
	if stomped.get("20", 0) != 100 + Data.SLIPPER_STOMP_TICKS or not slipper.disarm_spent:
		errors.append(
			"A slipper must stomp the first trap it crosses for its ticks: %s" % [stomped]
		)
	if _codes(stomp_state, "trap_stomped").size() != 1:
		errors.append("A stomp must be announced once")
	var follower := _walker("mouse", 50, path, 3)
	follower.index = 1
	follower.cell = path[1]
	var wrapper_speed := Combat._speed(stomp_state, follower, traps)
	if wrapper_speed != Combat.MOVEMENT_UNIT:
		errors.append("A stomped wrapper must not slow anyone (%d)" % wrapper_speed)
	stomp_state.tick = 100 + Data.SLIPPER_STOMP_TICKS - 1
	if Combat._speed(stomp_state, follower, traps) != Combat.MOVEMENT_UNIT:
		errors.append("A trap must stay stomped until the last tick of its stomp")
	stomp_state.tick = 100 + Data.SLIPPER_STOMP_TICKS
	Combat._recover_stomped(stomp_state)
	if (
		not stomp_state.combat.stomped.is_empty()
		or _codes(stomp_state, "trap_recovered").size() != 1
		or Combat._speed(stomp_state, follower, traps) >= Combat.MOVEMENT_UNIT
	):
		errors.append("A stomped wrapper must recover, announce it and slow enemies again")
	# The stomp is spent: the next trap triggers on the slipper.
	slipper.progress = slipper_stride * 100 - 1
	Combat._move(stomp_state, floor, slipper, traps)
	if slipper.hp == 50 or stomp_state.combat.stomped.has("21"):
		errors.append("A slipper stomps one trap only: the next one must trigger")
	# Tuna maki lifts the stomp like a disarm, and the slipper keeps its attempt.
	var maki := _v1_state(Data.SLIPPER_DEBUT)
	Combat.prepare(maki, routes)
	Modifiers.use_consumable(maki.modifiers, "tuna_maki", 0)
	var careful := _walker("slipper", 50, path, 0)
	careful.progress = slipper_stride * 100 - 1
	maki.combat.enemies.assign([careful])
	Combat._move(maki, floor, careful, {path[1]: mine})
	if careful.hp == 50 or careful.disarm_spent or not maki.combat.stomped.is_empty():
		errors.append("Tuna maki must stop a slipper's stomp and keep its attempt")

	# Fast-forward stops short of the tick a stomp ends.
	var quiet := _state()
	Combat.prepare(quiet, routes)
	quiet.phase = "COMBAT"
	quiet.combat.schedule.clear()
	quiet.combat.next = 0
	quiet.combat.enemies.assign([_walker("bunny", 50, path, 0)])
	var free_run := Combat.fast_forward(quiet, {}, 100)
	var stomped_run := _state()
	Combat.prepare(stomped_run, routes)
	stomped_run.phase = "COMBAT"
	stomped_run.combat.schedule.clear()
	stomped_run.combat.next = 0
	stomped_run.combat.enemies.assign([_walker("bunny", 50, path, 0)])
	stomped_run.combat.stomped["20"] = stomped_run.tick + 5
	var cut_run := Combat.fast_forward(stomped_run, {}, 100)
	if free_run <= 4 or cut_run != 4:
		errors.append("Fast-forward must stop before a stomp ends (%d, %d)" % [free_run, cut_run])


static func _test_flyers(errors: Array) -> void:
	var s := _state(Data.MOTH_DEBUT)
	var floor := s.floors[0]
	var routes := Board.routes(floor)
	# Debut: the moth leads its first wave and enters through a window on the top or bottom edge.
	Combat.prepare(s, routes)
	var first := s.combat.schedule[0]
	@warning_ignore("integer_division")
	var row := first.entry / floor.width
	if (
		first.kind != "moth"
		or floor.entries.has(first.entry)
		or (row != 0 and row != floor.height - 1)
	):
		errors.append("The dust moth must debut on wave %d from a window cell" % Data.MOTH_DEBUT)
	var legacy := _state(Data.MOTH_DEBUT)
	legacy.use_ruleset(Ruleset.resolve(Run.LEGACY_RULES))
	Combat.prepare(legacy, routes)
	for spawn in legacy.combat.schedule:
		if spawn.kind == "moth":
			errors.append("Legacy rules must not send flyers")
			break
	# Flight: one orthogonal step per tile, straight to the Nap Spot.
	var flight := Board.flight(floor, first.entry)
	var straight: bool = (
		flight.size() - 1 == Board.distance(first.entry, floor.goal, floor.width)
		and flight.back() == floor.goal
	)
	for index in range(1, flight.size()):
		straight = straight and Board.distance(flight[index - 1], flight[index], floor.width) == 1
	if not straight:
		errors.append("A flyer must take a shortest straight line to the Nap Spot")
	# Walls and traps: a wrapper does not slow it and a mine does not hit it.
	var moth := _walker("moth", 8, flight, 0)
	var stride := int(Data.ENEMIES.moth.stride)
	var wrapper := _element(20, "wrapper", flight[0])
	var tiles := {flight[0]: wrapper, flight[1]: _element(21, "mine", flight[1])}
	for tick in range(stride):
		s.tick += 1
		Combat._move(s, floor, moth, tiles)
	if moth.index != 1 or moth.hp != 8:
		errors.append("A flyer must ignore wrappers and mines (%d, %d)" % [moth.index, moth.hp])
	var mine_effect: Dictionary = EconomyData.element("mine").on_enter[0]
	Combat._damage_area(s, floor, _element(22, "mine", moth.cell), mine_effect, [moth])
	if moth.hp != 8:
		errors.append("Mine blasts must not reach flyers")
	# Weapons: a cannon ignores a flyer in range; a sling shoots it.
	s.combat.enemies.assign([moth])
	floor.elements.assign([_element(30, "cannon", moth.cell + 1, 0)])
	Combat._fire(s, floor, s.combat.enemies)
	if s.combat.ready.has("30") or moth.hp != 8:
		errors.append("Cannons must not target flyers")
	floor.elements.assign([_element(31, "sling", moth.cell + 1, 0)])
	Combat._fire(s, floor, s.combat.enemies)
	if not s.combat.ready.has("31"):
		errors.append("Slings must target flyers")


static func _test_mob_abilities(errors: Array) -> void:
	var s := _state()
	var floor := s.floors[0]
	var routes := Board.routes(floor)
	Combat.prepare(s, routes)
	var route_cells: Array = routes["basic:%d" % floor.entries[0]]
	var path: Array[int] = []
	path.assign(route_cells)
	if path.size() < 10:
		errors.append("Ability fixture needs a path of at least ten tiles")
		return
	# Sprint: the fifth tile takes a third of the usual stride.
	var mouse := _walker("mouse", 50, path, 0)
	var stride := int(Data.ENEMIES.mouse.stride)
	var first_four := _ticks_to_cross(s, floor, mouse, 4)
	var dash := _ticks_to_cross(s, floor, mouse, 1)
	if first_four != 4 * stride or dash > stride / 2:
		errors.append("A sprinting mouse must dash every fifth tile (%d, %d)" % [first_four, dash])
	var legacy := _state()
	legacy.use_ruleset(Ruleset.resolve(Run.LEGACY_RULES))
	Combat.prepare(legacy, routes)
	var plain := _walker("mouse", 50, path, 0)
	_ticks_to_cross(legacy, legacy.floors[0], plain, 4)
	if _ticks_to_cross(legacy, legacy.floors[0], plain, 1) != stride:
		errors.append("Legacy rules must not use mob abilities")

	# Burrow: tiles 6 and 7 are underground; burrowed beetles are untargetable and skip traps.
	var beetle := _walker("beetle", 50, path, 1)
	beetle.index = 6
	beetle.cell = path[6]
	if not Combat._burrowed(s, beetle) or _hidden_count(s, [beetle]) != 1:
		errors.append("A beetle must be underground on its seventh and eighth tiles")
	beetle.index = 5
	if Combat._burrowed(s, beetle):
		errors.append("A beetle must surface between burrows")
	beetle.index = 6
	var cannon := _element(9, "cannon", path[6] + 1 if path[6] + 1 != path[7] else path[6] - 1, 1)
	floor.elements.append(cannon)
	s.combat.ready.clear()
	Combat._fire(s, floor, [beetle], Combat._cover(s, [beetle]))
	if beetle.hp != 50 or s.combat.ready.has("9"):
		errors.append("Weapons must not target a burrowed beetle")
	floor.elements.erase(cannon)

	# Disarm: the raccoon switches off the first trap it steps on, unharmed, once.
	var raccoon := _walker("raccoon", 50, path, 2)
	raccoon.progress = int(Data.ENEMIES.raccoon.stride) * 100 - 1
	var mine := _element(10, "mine", path[1])
	Combat._move(s, floor, raccoon, {path[1]: mine})
	if raccoon.hp != 50 or not s.combat.disarmed.has("10") or not raccoon.disarm_spent:
		errors.append("A raccoon must disarm the first trap it steps on without triggering it")
	var follower := _walker("mouse", 50, path, 3)
	follower.progress = stride * 100 - 1
	Combat._move(s, floor, follower, {path[1]: mine})
	if follower.hp != 50:
		errors.append("A disarmed trap must stay off for the rest of the wave")

	# Shield wall: the enemy just behind a shielded raccoon takes 30% less damage.
	var wall := _target("shielded", 50, path[4], 4)
	wall.distance = 5
	var behind := _target("mouse", 50, path[3], 5)
	behind.distance = 6
	var ahead := _target("mouse", 50, path[5], 6)
	ahead.distance = 4
	var cover := Combat._cover(s, [wall, behind, ahead])
	var walls: Dictionary = cover.walls
	if (
		Combat._protection(s, floor, walls, behind) != 30
		or Combat._protection(s, floor, walls, ahead) != 0
		or Combat._protection(s, floor, walls, wall) != 0
	):
		errors.append("A shield wall must protect only the enemies right behind it")
	var sling := _element(11, "sling", path[3], 1)
	aim(s, sling.id, 0)
	Combat._attack(s, sling, s.kittens[1], behind, 30)
	var full := int(Data.WEAPONS.sling.damage) + Data.VETERAN_EXTRA_DAMAGE
	if behind.hp != 50 - full * 70 / 100:
		errors.append("Shielded enemies must take 30%% less damage (%d)" % behind.hp)

	# Split: a repelled bunny leaves two unrewarded dust motes with fixed stamina.
	var split := _state(9)
	Combat.prepare(split, routes)
	split.combat.next = split.combat.schedule.size()
	var bunny := _walker("bunny", 0, path, 7)
	split.combat.enemies = [bunny]
	split.tick = 1
	Combat.tick(split, routes)
	var motes := split.combat.enemies
	if (
		motes.size() != 2
		or motes[0].kind != "dust_mote"
		or motes[0].hp != 2
		or motes[0].id == motes[1].id
		or split.combat.kills != 1
	):
		errors.append("A bunny must split into two distinct 2-stamina dust motes")
	for mote in motes:
		mote.hp = 0
	split.tick = 2
	Combat.tick(split, routes)
	if split.combat.kills != 1 or not split.combat.enemies.is_empty():
		errors.append("Dust motes must count no kills")

	# Settle in: a crawler on the Nap Spot drains 2 comfort every 20 ticks until repelled.
	var settle := _state()
	Combat.prepare(settle, routes)
	settle.combat.next = settle.combat.schedule.size()
	var crawler := _walker("crawler", 100, path, 8)
	crawler.index = path.size() - 1
	crawler.cell = path.back()
	crawler.distance = 0
	settle.combat.enemies = [crawler]
	settle.tick = 1
	Combat.tick(settle, routes)
	if settle.comfort != 100 or settle.combat.leaks != 1 or settle.combat.enemies.size() != 1:
		errors.append("A crawler must settle on the Nap Spot instead of leaking at once")
	for tick in range(2, 42):
		settle.tick = tick
		Combat.tick(settle, routes)
	if settle.comfort != 96:
		errors.append("A settled crawler must drain 2 comfort every 20 ticks (%d)" % settle.comfort)
	crawler.hp = 0
	settle.tick = 42
	if Combat.tick(settle, routes) != "cleared":
		errors.append("Repelling a settled crawler must let the wave clear")


## The Kitchen's sushi food buffs, each countering mob abilities while it holds.
static func _test_food_buffs(errors: Array) -> void:
	var s := _state()
	var floor := s.floors[0]
	var routes := Board.routes(floor)
	Combat.prepare(s, routes)
	var route_cells: Array = routes["basic:%d" % floor.entries[0]]
	var path: Array[int] = []
	path.assign(route_cells)

	# Salmon nigiri: every weapon targets burrowed beetles, and cannons hit flyers.
	var beetle := _walker("beetle", 50, path, 1)
	beetle.index = 6
	beetle.cell = path[6]
	var cannon := _element(9, "cannon", path[6] + 1 if path[6] + 1 != path[7] else path[6] - 1, 1)
	floor.elements.assign([cannon])
	Modifiers.use_consumable(s.modifiers, "salmon_nigiri", s.tick)
	Combat._fire(s, floor, [beetle], Combat._cover(s, [beetle]))
	if not s.combat.ready.has("9") or not Combat._burrowed(s, beetle):
		errors.append("Salmon nigiri must let weapons target a beetle that stays burrowed")
	var moth := _target("moth", 8, cannon.cell, 2)
	s.combat.ready.clear()
	Combat._fire(s, floor, [moth])
	if not s.combat.ready.has("9"):
		errors.append("Salmon nigiri must let cannons target flyers")
	s.tick = EconomyData.BUFF_DURATION.salmon_nigiri
	s.combat.ready.clear()
	Combat._fire(s, floor, [beetle, moth], Combat._cover(s, [beetle, moth]))
	if s.combat.ready.has("9"):
		errors.append(
			(
				"Once salmon nigiri wears off, burrowed beetles and flyers must be out of a "
				+ "cannon's reach again"
			)
		)

	# Tuna maki: a raccoon cannot disarm, and wrappers slow by another half, down to their min.
	var maki := _state()
	Combat.prepare(maki, routes)
	Modifiers.use_consumable(maki.modifiers, "tuna_maki", 0)
	var raccoon := _walker("raccoon", 50, path, 3)
	raccoon.progress = int(Data.ENEMIES.raccoon.stride) * 100 - 1
	var mine := _element(10, "mine", path[1])
	maki.combat.enemies.assign([raccoon])
	Combat._move(maki, maki.floors[0], raccoon, {path[1]: mine})
	if raccoon.hp == 50 or maki.combat.disarmed.has("10") or raccoon.disarm_spent:
		errors.append("Under tuna maki a raccoon must trigger the trap instead of disarming it")
	var wrapper := _element(11, "wrapper", path[0])
	var tile_speed: Dictionary = EconomyData.element("wrapper").tile_speed
	for level: int in [1, 3]:
		wrapper.level = level
		var percent: int = tile_speed.base + tile_speed.per_level * (level - 1)
		var speed_min: int = tile_speed.min
		var expected: int = maxi(speed_min, percent * Data.MAKI_TILE_SPEED_PERCENT / 100)
		var plain := _walker("bunny", 50, path, 4)
		var buffed := plain.copy()
		Combat._move(s, floor, plain, {path[0]: wrapper})
		Combat._move(maki, maki.floors[0], buffed, {path[0]: wrapper})
		if plain.progress != maxi(speed_min, percent) or buffed.progress != expected:
			errors.append(
				(
					"Tuna maki must halve a level-%d wrapper's speed, at least its min (%d, %d)"
					% [level, plain.progress, buffed.progress]
				)
			)

	# Tamago: a settled crawler drains half as much (at least 1), and pickpockets steal nothing.
	var settle := _state()
	Combat.prepare(settle, routes)
	settle.combat.next = settle.combat.schedule.size()
	Modifiers.use_consumable(settle.modifiers, "tamago", 0)
	var crawler := _walker("crawler", 100, path, 5)
	crawler.index = path.size() - 1
	crawler.cell = path.back()
	crawler.distance = 0
	settle.combat.enemies = [crawler]
	for tick in range(1, 42):
		settle.tick = tick
		Combat.tick(settle, routes)
	var halved := maxi(
		1, int(Data.ENEMIES.crawler.ability.settle_in.drain) * Data.TAMAGO_DRAIN_PERCENT / 100
	)
	if settle.comfort != 100 - 2 * halved:
		errors.append(
			(
				"Under tamago a settled crawler must drain %d comfort every 20 ticks (%d)"
				% [halved, settle.comfort]
			)
		)
	var thief := _walker("squirrel", 50, path, 6)
	thief.index = path.size() - 1
	thief.cell = path.back()
	thief.distance = 0
	crawler.hp = 0
	settle.combat.enemies = [crawler, thief]
	settle.fish = 5
	var comfort := settle.comfort
	settle.tick = 42
	Combat.tick(settle, routes)
	if settle.fish != 5 or settle.comfort != comfort or not settle.combat.enemies.is_empty():
		errors.append("Under tamago a pickpocket must escape with no fish (%d fish)" % settle.fish)


## The ticks a gecko takes to leave the wall tile of a climb route, after the buff (if any) is
## used on arrival at the wall and, for expired, has run out.
static func _wall_crossing(
	floor: FloorState, climb: Array, wall: int, tiles: Dictionary, buff: String, expired: bool
) -> int:
	var s := _state(Data.GECKO_DEBUT)
	s.floors[0] = floor
	Combat.prepare(s, {})
	var gecko := _walker("gecko", 50, climb, 0)
	_ticks_to_cross(s, floor, gecko, climb.find(wall), tiles)
	if not buff.is_empty():
		Modifiers.use_consumable(s.modifiers, buff, s.tick)
		if expired:
			s.tick += EconomyData.BUFF_DURATION[buff]
	return _ticks_to_cross(s, floor, gecko, 1, tiles)


## The ticks a mouse takes to cross its fifth tile (a sprint) after walking four, with the buff
## used once it is there.
static func _dash_ticks(path: Array[int], buff: String, expired: bool) -> int:
	var s := _state()
	Combat.prepare(s, {})
	var mouse := _walker("mouse", 50, path, 0)
	_ticks_to_cross(s, s.floors[0], mouse, 4)
	if not buff.is_empty():
		Modifiers.use_consumable(s.modifiers, buff, s.tick)
		if expired:
			s.tick += EconomyData.BUFF_DURATION[buff]
	return _ticks_to_cross(s, s.floors[0], mouse, 1)


## A 7x5 floor of two equally long corridors (rows 1 and 3) from the entrance (row 2, column 0)
## to the Nap Spot (row 2, column 5): a level 1 wrapper stands in the upper one (cell 10) and a
## level 3 mine in the lower one (cell 24). Plain weights send smart mobs past the cheaper
## wrapper, a doubled wrapper sends them past the mine.
static func _corridor_floor() -> FloorState:
	var floor := FloorState.new()
	floor.width = 7
	floor.height = 5
	floor.entries = [14]
	floor.goal = 19
	floor.slots = 1
	var id := 0
	for cell in range(35):
		var column := cell % 7
		var row := int(cell / 7.0)
		if row == 0 or row == 4 or (row == 2 and column >= 1 and column != 5):
			floor.elements.append(_element(id, "wall", cell))
			id += 1
	floor.elements.append(_element(id, "wrapper", 10))
	var mine := _element(id + 1, "mine", 24)
	mine.level = 3
	floor.elements.append(mine)
	return floor


## Ebi nigiri, unagi roll and catnip scent: each effect holds while the buff runs and is gone
## when it ends.
static func _test_counter_buffs(errors: Array) -> void:
	var floor := _state().floors[0]
	var routes := Board.routes(floor)
	var route_cells: Array = routes["basic:%d" % floor.entries[0]]
	var path: Array[int] = []
	path.assign(route_cells)

	# Ebi nigiri: a shield wall gives no reduction, motes of a bunny split start with half stamina.
	var ebi := _state()
	Combat.prepare(ebi, routes)
	var wall := _target("shielded", 50, path[4], 4)
	wall.distance = 5
	var behind := _target("mouse", 50, path[3], 5)
	behind.distance = 6
	var walls: Dictionary = Combat._cover(ebi, [wall, behind]).walls
	if Combat._protection(ebi, floor, walls, behind) != 30:
		errors.append("Without ebi nigiri a shield wall must protect the enemy behind it")
	Modifiers.use_consumable(ebi.modifiers, "ebi_nigiri", 0)
	if Combat._protection(ebi, floor, walls, behind) != 0:
		errors.append("Under ebi nigiri a shield wall must give no damage reduction")
	ebi.tick = EconomyData.BUFF_DURATION.ebi_nigiri
	if Combat._protection(ebi, floor, walls, behind) != 30:
		errors.append("Once ebi nigiri wears off, a shield wall must protect again")
	var mote_stamina: Array[int] = []
	for tick: int in [1, EconomyData.BUFF_DURATION.ebi_nigiri]:
		var split := _state(9)
		Combat.prepare(split, routes)
		split.combat.next = split.combat.schedule.size()
		Modifiers.use_consumable(split.modifiers, "ebi_nigiri", 0)
		var bunny := _walker("bunny", 0, path, 7)
		split.combat.enemies = [bunny]
		split.tick = tick
		Combat.tick(split, routes)
		var half := maxi(1, int(Data.ENEMIES.dust_mote.hp) * Data.EBI_MOTE_PERCENT / 100)
		mote_stamina.append(split.combat.enemies[0].hp)
		mote_stamina.append(half)
	var motes_ok: bool = (
		mote_stamina[0] == mote_stamina[1]
		and mote_stamina[0] >= 1
		and mote_stamina[2] == Data.ENEMIES.dust_mote.hp
	)
	if not motes_ok:
		errors.append("Ebi nigiri must halve a mote's stamina (at least 1) only while it runs")

	# Unagi roll: a mouse's fifth tile is no sprint, and walls take 8x the stride, not 4x.
	var mouse_stride := int(Data.ENEMIES.mouse.stride)
	var sprint_on := _dash_ticks(path, "", false)
	var sprint_off := _dash_ticks(path, "unagi_roll", false)
	var sprint_back := _dash_ticks(path, "unagi_roll", true)
	if sprint_off != mouse_stride or sprint_on > mouse_stride / 2 or sprint_back != sprint_on:
		errors.append(
			(
				"Under unagi roll a mouse must not sprint, and sprint again after it (%d, %d, %d)"
				% [sprint_on, sprint_off, sprint_back]
			)
		)
	var walled := _state(Data.GECKO_DEBUT).floors[0]
	for y in range(1, walled.height - 1):
		walled.elements.append(_element(100 + y, "wall", y * walled.width + 4))
	var wall_routes := Board.routes(walled)
	var climb: Array = wall_routes["climb:%d" % walled.entries[0]]
	var tiles := Combat.tiles(walled)
	var wall_cells := climb.filter(func(cell: int) -> bool: return tiles.has(cell))
	var wall_cell: int = wall_cells[0]
	var gecko_stride := int(Data.ENEMIES.gecko.stride)
	var plain_cross := _wall_crossing(walled, climb, wall_cell, tiles, "", false)
	var buffed_cross := _wall_crossing(walled, climb, wall_cell, tiles, "unagi_roll", false)
	var expired_cross := _wall_crossing(walled, climb, wall_cell, tiles, "unagi_roll", true)
	if (
		plain_cross != gecko_stride * Data.CLIMB_WALL_PERCENT / 100
		or buffed_cross != gecko_stride * Data.UNAGI_CLIMB_WALL_PERCENT / 100
		or expired_cross != plain_cross
	):
		errors.append(
			(
				"Under unagi roll a gecko must take %d%% of its stride to cross a wall (%d, %d, %d)"
				% [Data.UNAGI_CLIMB_WALL_PERCENT, plain_cross, buffed_cross, expired_cross]
			)
		)
	# Route choice keeps the normal climb weight, buff or not.
	if Board.routes(walled)["climb:%d" % walled.entries[0]] != climb:
		errors.append("The unagi roll must not change the cached climb routes")

	# Catnip scent: a smart mob that spawns under it weighs wrappers and lures twice as costly.
	var corridors := _corridor_floor()
	var plain := Board.routes(corridors)
	var scented := Board.routes(corridors, Data.CATNIP_ROUTE_PERCENT)
	var plain_smart: Array = plain["smart:14"]
	var scented_smart: Array = scented["smart:14"]
	if (
		not plain_smart.has(10)
		or plain_smart.has(24)
		or not scented_smart.has(24)
		or scented_smart.has(10)
	):
		errors.append("Doubled wrapper weights must steer a smart route to the other corridor")
	var heavy := Board.routes(corridors, 1000)
	var heavy_smart: Array = heavy["smart:14"]
	if (
		scented["basic:14"] != plain["basic:14"]
		or scented["climb:14"] != plain["climb:14"]
		or heavy_smart.is_empty()
		or heavy_smart.back() != corridors.goal
	):
		errors.append("Catnip weights must leave other routes alone and never seal a route")
	var catnip := _state(Data.GECKO_DEBUT)
	catnip.floors[0] = corridors
	Combat.prepare(catnip, plain)
	var spawned: Array = []
	for step: int in range(3):
		catnip.modifiers.clear()
		catnip.tick = 1000 * (step + 1)
		if step >= 1:
			Modifiers.use_consumable(catnip.modifiers, EconomyData.CATNIP_SCENT, catnip.tick)
		if step == 2:
			catnip.tick += EconomyData.BUFF_DURATION[EconomyData.CATNIP_SCENT]
		catnip.combat.schedule.clear()
		catnip.combat.schedule.append(SpawnState.new("raccoon", 14, 40 + step))
		catnip.combat.next = 0
		catnip.combat.elapsed = 5
		Combat._spawn(catnip, plain)
		var arrived: EnemyState = catnip.combat.enemies.back()
		spawned.append(arrived.path.has(24))
	if spawned != [false, true, false]:
		errors.append(
			"Only a smart mob spawning under the catnip scent may avoid wrappers (%s)" % [spawned]
		)
	if plain["smart:14"] != Board.routes(corridors)["smart:14"]:
		errors.append("The catnip scent must not change the cached routes")
	var mouse_spawn := _state()
	mouse_spawn.floors[0] = corridors
	Combat.prepare(mouse_spawn, plain)
	Modifiers.use_consumable(mouse_spawn.modifiers, EconomyData.CATNIP_SCENT, 0)
	mouse_spawn.combat.schedule.clear()
	mouse_spawn.combat.schedule.append(SpawnState.new("mouse", 14, 60))
	mouse_spawn.combat.next = 0
	mouse_spawn.combat.elapsed = 5
	Combat._spawn(mouse_spawn, plain)
	var mouse_arrived: EnemyState = mouse_spawn.combat.enemies.back()
	if mouse_arrived.path != plain["basic:14"]:
		errors.append("The catnip scent must leave basic-route mobs alone")

	# Legacy rules never serve or stock the new buffs.
	var legacy := _state()
	legacy.use_ruleset(Ruleset.resolve(Run.LEGACY_RULES))
	for kind: String in ["ebi_nigiri", "unagi_roll", EconomyData.CATNIP_SCENT]:
		var entry: Dictionary = EconomyData.CONSUMABLES[kind]
		if legacy.ruleset.enables(entry):
			errors.append("Legacy rules must not enable %s" % kind)


static func _codes(s: RunState, code: String) -> Array:
	return s.events.filter(func(event: Event) -> bool: return event.code == code)


## Told top-down (V1, `descending`), Chonkinator fights on the live (newest) level only and naps on
## its Nap Spot; the older rules still climb every floor from the first one up.
static func _test_descending_climb(errors: Array) -> void:
	var down := _state(Data.V1_CHONKINATOR_WAVE)
	down.use_ruleset(Ruleset.resolve(Run.V1_RULES))
	down.floors.append(Board.generate(124, 2))
	down.phase = "COMBAT"
	Combat.prepare(down, {})
	_step(down, {}, 2)
	var boss := down.combat.boss
	if boss.floor != 1:
		errors.append("A descending boss must enter on the live level (floor index 1)")
	_step(down, {}, Data.BOSS_STAGE_TICKS - 2)
	if boss.floor != 1 or boss.occupying:
		errors.append(
			"A descending boss must still be walking the live level before its first stage ends"
		)
	_step(down, {}, 2)
	if boss.floor != 1 or not boss.occupying:
		errors.append("A descending boss must occupy the live level's Nap Spot after one stage")
	var saved := RunState.from_dict(down.to_dict(), down.ruleset)
	if saved.to_dict() != down.to_dict():
		errors.append("A descending boss must survive the state dictionary")
	var up := _state(Data.V1_CHONKINATOR_WAVE)
	up.use_ruleset(Ruleset.resolve(Run.V1_RULES).with({"descending": false}))
	up.floors.append(Board.generate(124, 2))
	up.phase = "COMBAT"
	Combat.prepare(up, {})
	_step(up, {}, Data.BOSS_STAGE_TICKS + 2)
	if up.combat.boss.floor != 1 or up.combat.boss.occupying:
		errors.append("A bottom-up boss must climb floor 0 first and reach the newest floor after")


## The laser pointer: Chonkinator chases the red dot, standing still (no climb, no contact, no
## nap) for LASER_CHASE_TICKS and losing LASER_CHASE_STAMINA, then climbs on from where he stood.
static func _test_laser_chase(errors: Array) -> void:
	var laser := {"op": "use", "kind": EconomyData.LASER_POINTER}
	var s := _state(15)
	s.floors.append(Board.generate(124, 2))
	s.floors.append(Board.generate(125, 3))
	s.phase = "COMBAT"
	s.consumables[EconomyData.LASER_POINTER] = 2
	Combat.prepare(s, {})
	if (
		Economy.command(s, laser) != "no_laser_target"
		or s.consumables[EconomyData.LASER_POINTER] != 2
	):
		errors.append(
			"The laser pointer must be refused and kept before Chonkinator enters the board"
		)
	var section := s.combat.boss.route[0]
	var kitchen := _element(11, "kitchen", -1 - section.slot)
	s.floors[0].elements.append(kitchen)
	@warning_ignore("integer_division")
	var slot_tick := Data.BOSS_STAGE_TICKS / 3
	_step(s, {}, slot_tick - 10)
	var plain := s.copy()
	var boss := s.combat.boss
	var hp := boss.hp
	var cell := boss.cell
	s.events.clear()
	if (
		not Economy.command(s, laser).is_empty()
		or boss.hp != hp - Data.LASER_CHASE_STAMINA
		or boss.chase_left != Data.LASER_CHASE_TICKS
		or s.consumables[EconomyData.LASER_POINTER] != 1
	):
		errors.append(
			(
				"The laser pointer must start a %d-tick chase costing %d stamina (hp %d, chase %d)"
				% [Data.LASER_CHASE_TICKS, Data.LASER_CHASE_STAMINA, boss.hp, boss.chase_left]
			)
		)
	var started := _codes(s, "laser_chase_started")
	if (
		started.size() != 1
		or (
			started[0].fields
			!= {
				"id": boss.id,
				"ticks": Data.LASER_CHASE_TICKS,
				"stamina": Data.LASER_CHASE_STAMINA,
				"hp": hp - Data.LASER_CHASE_STAMINA
			}
		)
	):
		errors.append("Using the laser pointer must announce laser_chase_started with its fields")
	if (
		Economy.command(s, laser) != "laser_chase_active"
		or s.consumables[EconomyData.LASER_POINTER] != 1
	):
		errors.append("A second laser pointer during a chase must be refused and kept")
	var saved := RunState.from_dict(s.to_dict(), s.ruleset)
	if saved.to_dict() != s.to_dict() or saved.combat.boss.chase_left != Data.LASER_CHASE_TICKS:
		errors.append("A chase must survive the state dictionary")
	var twin := plain.copy()
	_step(twin, {}, Data.LASER_CHASE_TICKS - 1)
	_step(s, {}, Data.LASER_CHASE_TICKS - 1)
	if (
		boss.cell != cell
		or boss.floor != 0
		or not s.floors[0].elements.has(kitchen)
		or not _codes(s, "laser_chase_ended").is_empty()
	):
		errors.append("A chasing Chonkinator must neither move nor wreck the station on his slot")
	if twin.floors[0].elements.size() != 0:
		errors.append(
			"Without the laser pointer Chonkinator must wreck the station on his slot meanwhile"
		)
	_step(s, {}, 1)
	if (
		_codes(s, "laser_chase_ended").size() != 1
		or boss.chase_left != 0
		or boss.chase_held != Data.LASER_CHASE_TICKS
	):
		errors.append(
			"The chase must end with laser_chase_ended after %d ticks" % Data.LASER_CHASE_TICKS
		)
	_step(s, {}, 12)
	_step(plain, {}, 12)
	if boss.cell != plain.combat.boss.cell or s.floors[0].elements.has(kitchen):
		(
			errors
			. append(
				"After the chase Chonkinator must climb on from where he stood, the chase's ticks behind"
			)
		)
	var saved_boss: Dictionary = s.to_dict().combat.boss
	if saved_boss.get("chase_held") != Data.LASER_CHASE_TICKS:
		errors.append("The ticks Chonkinator stood still must be saved for the rest of the wave")

	# Occupying the Nap Spot: the chase also pauses the nap, so comfort holds.
	var nap := _state(15)
	nap.phase = "COMBAT"
	nap.consumables[EconomyData.LASER_POINTER] = 1
	Combat.prepare(nap, {})
	_step(nap, {}, Data.BOSS_STAGE_TICKS + 1)
	var napping := nap.copy()
	var comfort := nap.comfort
	if not nap.combat.boss.occupying or not Economy.command(nap, laser).is_empty():
		errors.append("The laser pointer must reach Chonkinator on the Nap Spot")
	_step(nap, {}, Data.LASER_CHASE_TICKS)
	_step(napping, {}, Data.LASER_CHASE_TICKS)
	if nap.comfort != comfort or napping.comfort >= comfort:
		errors.append(
			(
				"A chasing Chonkinator must not drain comfort from the Nap Spot (%d, %d)"
				% [nap.comfort, napping.comfort]
			)
		)

	# A chase that exhausts him ends with him.
	var last := _state(15)
	last.phase = "COMBAT"
	last.consumables[EconomyData.LASER_POINTER] = 1
	Combat.prepare(last, {})
	_step(last, {}, 1)
	last.combat.boss.hp = Data.LASER_CHASE_STAMINA
	last.events.clear()
	if not Economy.command(last, laser).is_empty() or _step(last, {}, 1) != "victory":
		errors.append("A laser chase that takes his last stamina must exhaust Chonkinator")
	var is_laser_event := func(code: String) -> bool:
		return code.begins_with("laser_") or code == "boss_exhausted"
	var order: Array = (
		last.events.map(func(event: Event) -> String: return event.code).filter(is_laser_event)
	)
	if order != ["laser_chase_started", "laser_chase_ended", "boss_exhausted"]:
		errors.append("An exhausting chase must end before Chonkinator is exhausted: %s" % [order])


## The first cell at this Manhattan distance from a cell (it need not be buildable).
static func _cell_at(floor: FloorState, from: int, distance: int) -> int:
	for cell in range(floor.width * floor.height):
		if Board.distance(from, cell, floor.width) == distance:
			return cell
	return -1


## Injuries among 200 crawlers that each step next to the crewed cannon.
static func _injury_count(s: RunState, floor: FloorState, cannon: ElementState, from: int) -> int:
	var injuries := 0
	for id in range(from, from + 200):
		s.kittens[0].injured_until = 0
		cannon.kitten = 0
		Combat._threaten_crews(s, floor, _target("crawler", 50, floor.goal, id))
		if s.kittens[0].injured_until > 0:
			injuries += 1
	s.kittens[0].injured_until = 0
	cannon.kitten = 0
	return injuries


static func _test_bunker(errors: Array) -> void:
	var s := _state()
	s.phase = "COMBAT"
	var floor := s.floors[0]
	Combat.prepare(s, Board.routes(floor))
	var cannon := _element(7, "cannon", floor.goal - 1, 0)
	floor.elements.assign([cannon])
	if _injury_count(s, floor, cannon, 0) == 0:
		errors.append("Without a bunker crawlers must injure a crewed cannon's kitten")
	var near := _element(8, "bunker", _cell_at(floor, cannon.cell, 1))
	floor.elements.assign([cannon, near])
	if _injury_count(s, floor, cannon, 0) != 0:
		errors.append("A bunker within 1 tile must make the crew immune to injury")
	var edge := _element(8, "bunker", _cell_at(floor, cannon.cell, 2))
	floor.elements.assign([cannon, edge])
	if _injury_count(s, floor, cannon, 0) == 0:
		errors.append("A bunker 2 tiles away must not protect the crew")
	var crawler := _target("crawler", 50, floor.goal, 900)
	floor.elements.assign([cannon, near])
	Combat._threaten_crews(s, floor, crawler)
	if not crawler.threatened.has("7"):
		errors.append("A mob next to a warded weapon still counts as having rolled")
	if not Ruleset.resolve(Run.V1_RULES).sells("bunker"):
		errors.append("The V1 shop must sell the cardboard bunker")
	if not EconomyData.element("bunker").get("blocks_path", false):
		errors.append("The cardboard bunker must block paths like a wall")


static func _stopped(enemy: EnemyState, tick: int) -> bool:
	return Modifiers.resolve("speed", 100, enemy.modifiers, tick) <= 0


static func _test_shelf(errors: Array) -> void:
	var s := _state()
	var floor := s.floors[0]
	var routes := Board.routes(floor)
	Combat.prepare(s, routes)
	var shelf := _element(50, "shelf", floor.goal - 1)
	floor.elements.assign([shelf])
	var stun_ticks := EconomyData.SHELF_STUN_TICKS
	var near_cell := _cell_at(floor, shelf.cell, 1)
	var far_cell := _cell_at(floor, shelf.cell, 2)
	var lead := _target("mouse", 50, shelf.cell, 0)
	var near := _target("mouse", 50, near_cell, 1)
	var far := _target("mouse", 50, far_cell, 2)
	var moth := _target("moth", 50, near_cell, 3)
	var boss := BossState.new(4, "boss", near_cell, 500)
	s.combat.enemies.assign([lead, near, far, moth, boss])
	s.tick = 10
	Combat._enter(s, floor, shelf, lead)
	if not (_stopped(lead, 11) and _stopped(near, 11)):
		errors.append("A gravity shelf must stun the entering mob and mobs within 1 tile")
	if not (_stopped(lead, 10 + stun_ticks) and not _stopped(lead, 11 + stun_ticks)):
		errors.append("The shelf's stun must last exactly %d ticks" % stun_ticks)
	if _stopped(far, 11) or _stopped(moth, 11) or _stopped(boss, 11):
		errors.append("The shelf must not stun mobs 2 tiles away, flyers or bosses")
	var drops := Events.of(s.events, "shelf_dropped")
	if drops.size() != 1:
		errors.append("A shelf must emit one shelf_dropped event")
	var late := _target("mouse", 50, shelf.cell, 5)
	s.combat.enemies.append(late)
	Combat._enter(s, floor, shelf, late)
	if _stopped(late, 11) or Events.of(s.events, "shelf_dropped").size() != 1:
		errors.append("A shelf must drop only once per wave")
	Combat.prepare(s, routes)
	var rearmed := _target("mouse", 50, shelf.cell, 6)
	s.combat.enemies.assign([rearmed])
	Combat._enter(s, floor, shelf, rearmed)
	if not _stopped(rearmed, 11):
		errors.append("A shelf must re-arm at the next wave")
	Combat.prepare(s, routes)
	var big := BossState.new(7, "boss", shelf.cell, 500)
	s.combat.enemies.assign([big])
	var before := s.events.size()
	Combat._enter(s, floor, shelf, big)
	if s.events.size() != before or not s.combat.ready.is_empty():
		errors.append("A boss stepping onto a shelf must not trigger it")
	var raccoon := _target("raccoon", 50, shelf.cell, 8)
	s.combat.enemies.assign([raccoon])
	Combat._enter(s, floor, shelf, raccoon)
	if _stopped(raccoon, 11) or Events.of(s.events, "trap_disarmed").size() != 1:
		errors.append("A raccoon must disarm a gravity shelf instead of triggering it")
	if not Ruleset.resolve(Run.V1_RULES).sells("shelf"):
		errors.append("The V1 shop must sell the gravity shelf")
	for rules: String in [Run.LEGACY_RULES, Run.RULES, Run.ENDURANCE_RULES]:
		var old := Ruleset.resolve(rules)
		if old.sells("shelf") or old.sells("bunker"):
			errors.append("Rules %s must not sell the bunker or the shelf" % rules)


## A stun bounds a quiet span: fast-forward may not skip past the tick the stun ends.
static func _test_stun_fast_forward(errors: Array) -> void:
	var s := _state()
	var floor := s.floors[0]
	var routes := Board.routes(floor)
	Combat.prepare(s, routes)
	s.phase = "COMBAT"
	s.combat.next = s.combat.schedule.size()
	var route_cells: Array = routes["basic:%d" % floor.entries[0]]
	var path: Array[int] = []
	path.assign(route_cells)
	var mob := _walker("mouse", 50, path, 0)
	mob.modifiers.append(EnemyState.stun(s.tick + 11))
	s.combat.enemies.assign([mob])
	var skipped := Combat.fast_forward(s, {}, 100)
	if skipped != 10 or s.tick != 10:
		errors.append("Fast-forward must stop before a stun ends, skipped %d" % skipped)


static func run() -> Array:
	var errors: Array = []
	_test_food_buffs(errors)
	_test_counter_buffs(errors)
	_test_laser_chase(errors)
	_test_descending_climb(errors)
	_test_ballista_combat(errors)
	_test_sling_fire(errors)
	_test_same_tick_arrival(errors)
	_test_injured_crew_stops_firing(errors)
	_check_raids(errors)
	_test_endurance_enemies(errors)
	_test_weapon_catalog(errors)
	_test_dustball_fragments(errors)
	_test_combat_injury(errors)
	_test_mob_abilities(errors)
	_test_household(errors)
	_test_crowded_schedule(errors)
	_test_flyers(errors)
	_test_climbers(errors)
	_test_bouncer(errors)
	_test_tile_traps(errors)
	_test_bunker(errors)
	_test_shelf(errors)
	_test_stun_fast_forward(errors)
	_test_pickpocket(errors)
	var idle := _state()
	var floor := idle.floors[0]
	var routes := Board.routes(floor)
	Combat.prepare(idle, routes)
	var schedule := _dicts(idle.combat.schedule)
	var base := Combat.preview(idle)
	idle.lookout = 2
	if base.has("schedule") or Combat.preview(idle).get("schedule") != schedule:
		errors.append("Lookout must gate exact wave schedules")
	Combat.prepare(idle, routes)
	if _dicts(idle.combat.schedule) != schedule or _step(idle, routes, 2200) != "failure":
		errors.append("Prepared wave must repeat and an undefended Nap Spot must lose")

	var weapons := _state()
	Combat.prepare(weapons, routes)
	floor = weapons.floors[0]
	var goal := floor.goal
	var cannon := _element(5, "cannon", goal - 1)
	floor.elements.append(cannon)
	var mouse := _target("mouse", 50, goal, 0)
	var shield := _target("shielded", 50, goal, 1)
	Combat._fire(weapons, floor, [mouse, shield])
	if mouse.hp != 50 or shield.hp != 50 or not weapons.combat.ready.is_empty():
		errors.append("Unmanned weapons must remain idle")
	cannon.kitten = 0
	aim(weapons, cannon.id, 0)
	Combat._fire(weapons, floor, [mouse, shield])
	if mouse.hp != 41 or shield.hp != 50:
		errors.append("Rookies must apply direct damage and use stable progress ties")
	var rookie_cooldown := weapons.combat.ready["5"]
	cannon.kitten = 1
	weapons.combat.ready.clear()
	aim(weapons, cannon.id, 0)
	Combat._fire(weapons, floor, [mouse, shield])
	if shield.hp != 35 or weapons.combat.ready["5"] <= rookie_cooldown:
		errors.append("Veterans must fire more slowly and favor armored targets")

	var runner := _state()
	Combat.prepare(runner, routes)
	floor = runner.floors[0]
	var route_cells: Array = routes["basic:%d" % floor.entries[0]]
	var path: Array[int] = []
	path.assign(route_cells)
	var fast := _walker("mouse", 20, path, 0)
	fast.distance = 1
	var slow := fast.copy()
	var wrapper := _element(6, "wrapper", path[0])
	var mine := _element(7, "mine", path[1])
	runner.combat.enemies = [slow]
	Combat._move(runner, floor, fast, {})
	Combat._move(runner, floor, slow, {path[0]: wrapper})
	if slow.progress >= fast.progress:
		errors.append("Wrapper must reduce actual movement")
	slow.progress = 2399
	Combat._move(runner, floor, slow, {path[1]: mine})
	if slow.hp != 1:
		errors.append("Mine must trigger automatically on crossing")
	# The blast reports itself as a text event; the lure checks below count only their own.
	runner.events.clear()

	var bait := _element(8, "lure", path[1])
	bait.level = 2
	var distracted := _walker("mouse", 20, path, 2)
	distracted.distance = 1
	distracted.progress = 2399
	Combat._move(runner, floor, distracted, {path[1]: bait})
	var held_progress := distracted.progress
	for tick in range(1, 41):
		runner.tick = tick
		Combat._move(runner, floor, distracted, {path[1]: bait})
	if distracted.progress != held_progress or distracted.cell != path[1]:
		errors.append("A level-two lure should hold the target for forty movement ticks")
	runner.tick = 41
	Combat._move(runner, floor, distracted, {path[1]: bait})
	if distracted.progress <= held_progress or runner.combat.ready["8"] != 80:
		errors.append("Lure should release its target and recharge independently")
	var during_recharge := _walker("mouse", 20, path, 3)
	during_recharge.distance = 1
	during_recharge.progress = 2399
	runner.tick = 79
	Combat._move(runner, floor, during_recharge, {path[1]: bait})
	if during_recharge.distracted_until() != 0 or Events.coarse(runner.events).size() != 1:
		errors.append("Crossing a recharging lure must neither distract nor emit a new event")
	var after_recharge := _walker("mouse", 20, path, 4)
	after_recharge.distance = 1
	after_recharge.progress = 2399
	runner.tick = 80
	Combat._move(runner, floor, after_recharge, {path[1]: bait})
	if (
		Events.coarse(runner.events)
		!= [
			{"code": "lure_triggered", "args": [8, path[1], "mouse", 2, 40]},
			{"code": "lure_triggered", "args": [8, path[1], "mouse", 4, 40]},
		]
	):
		errors.append("A lure must emit exactly one event per activation, including after recharge")

	var finale := _state(15)
	finale.floors.append(Board.generate(124, 2))
	finale.floors.append(Board.generate(125, 3))
	if Combat.preview(finale).has("route"):
		errors.append("Boss route must require Lookout")
	finale.lookout = 1
	var finale_route: Array = Combat.preview(finale).route
	if finale_route.size() != 3:
		errors.append("Lookout must expose the boss approach for every floor")
	Combat.prepare(finale, {})
	var section := finale.combat.boss.route[0]
	floor = finale.floors[0]
	var entry := section.path[0]
	floor.elements.append(_element(10, "cannon", entry + floor.width, 0))
	var kitchen := _element(11, "kitchen", -1 - section.slot)
	floor.elements.append(kitchen)
	var wall := _element(12, "wall", entry + 1)
	floor.elements.append(wall)
	_step(finale, {}, Data.BOSS_STAGE_TICKS)
	if (
		floor.elements.has(kitchen)
		or not Events.coarse(finale.events).has(
			{"code": "boss_destroyed", "args": ["kitchen", kitchen.cell]}
		)
	):
		errors.append("Boss must destroy the vulnerable attachment and free its slot on contact")
	if (
		floor.elements.size() != 2
		or not floor.elements.has(wall)
		or finale.combat.boss.hp >= Data.BOSS_STAMINA - 15
	):
		(
			errors
			. append(
				"Boss climb must activate old defenses and remove only vulnerable additions on its route"
			)
		)
	if _step(finale, {}, 2300) != "failure" or not finale.combat.boss.occupying:
		errors.append("Undeterred boss must occupy the Nap Spot and drain comfort to zero")
	var last_breath := _state(15)
	Combat.prepare(last_breath, {})
	last_breath.combat.elapsed = Data.BOSS_STAGE_TICKS
	last_breath.combat.boss.hp = Data.NAP_DRAIN
	last_breath.comfort = 1
	if _step(last_breath, {}, 1) != "victory" or last_breath.comfort != 1:
		errors.append("Boss exhaustion must resolve before comfort drain on the same tick")
	return errors
