extends RefCounted

const Board = preload("res://sim/board.gd")
const Combat = preload("res://sim/combat.gd")
const CombatData = preload("res://definitions/combat.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyActions = preload("res://sim/economy_actions.gd")
const EconomyData = preload("res://definitions/economy.gd")
const ActorData = preload("res://definitions/actors.gd")
const Content = preload("res://definitions/content.gd")
const Rulesets = preload("res://definitions/rulesets.gd")
const TowerData = preload("res://definitions/tower.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const RunState = preload("res://sim/state/run_state.gd")
const StateCheck = preload("res://sim/state/state_check.gd")
const StateShape = preload("res://sim/state/state_shape.gd")
const WaveRecord = preload("res://sim/state/wave_record.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const FloorTrait = preload("res://sim/floor_trait.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const CombatState = preload("res://sim/state/combat_state.gd")
const Event = preload("res://sim/event.gd")
const Random = preload("res://sim/random.gd")
const Remix = preload("res://sim/remix.gd")
const Encounter = preload("res://sim/encounter.gd")
const WavePlan = preload("res://sim/wave_plan.gd")
const Arguments = preload("res://sim/arguments.gd")
const LEGACY_RULES := Rulesets.LEGACY
const RULES := Rulesets.STANDARD
const ENDURANCE_RULES := Rulesets.ENDURANCE
const V1_RULES := Rulesets.V1
const STEP_LIMIT := 10000
## 2: combat keeps per-weapon shot counts instead of shared RNG streams (RNG revision 2).
## Schema 1 snapshots still load, upgraded, and replay unverified.
const SCHEMA_VERSION := 2
const OLDEST_SCHEMA_VERSION := 1
var s: RunState
var routes: Dictionary
var combat_tiles: Dictionary
var preview: Dictionary
# Commands accepted since the snapshot in _base, which the sim takes at each boundary.
var journal: Array = []
var _base: Dictionary
var _boundary := false
# False once this run was loaded from a record made with other definitions.
var replay_verified := true
## Counts the snapshots taken at boundaries. A session saves when it changes.
var snapshot_serial := 0
## Events flushed since the caller last cleared this list, oldest first.
var events: Array[Event] = []
## The combat of the wave that ended last, kept for renderers until the next
## start_wave. Not part of the state, its hash or its saves.
var last_combat: CombatState = null
## The rules id that records store; ruleset is what it resolves to.
var rules: String
var ruleset: Ruleset
var _initial_seed: int


func _init(seed_value: int = 42, rules_id: String = RULES) -> void:
	rules = rules_id
	ruleset = Ruleset.resolve(rules_id)
	_initial_seed = seed_value
	_initialize_tower(seed_value, 0)
	_rebase()


func _initialize_tower(seed_value: int, generation: int) -> void:
	s = RunState.new(seed_value, 1, ruleset)
	last_combat = null
	s.floors.append(Board.floor_for(ruleset.layout_floors, seed_value, 1))
	if ruleset.prestige:
		s.prestige_generation = generation
	combat_tiles = {}
	Economy.init(s)
	Economy.add_floor(s)
	_conclave()
	_flush()


func _phase(value: String) -> void:
	_flush()
	s.phase = value
	s.events.append(Event.new("phase", {"phase": value}))
	_flush()


func _conclave() -> void:
	_phase("CONCLAVE")
	Economy.prepare(s)
	var top_floor: FloorState = s.floors.back()
	routes = Board.routes(top_floor, 100, ruleset.weapons_block_path)
	preview = Combat.preview(s)


func _flush() -> void:
	for event in s.events:
		event.tick = s.tick
		event.phase = s.phase
		events.append(event)
	s.events.clear()


## How this wave's boss stands as the wave ends: "" for a wave without one, "repelled" (its
## stamina ran out before it reached the Nap Spot), "exhausted" (it napped on the Nap Spot until its
## stamina ran out), "reached_nap_spot" (it is occupying it) or "climbing" (still on its way).
## The Vacuum counts as reached_nap_spot once it has arrived and as "unplugged" once its cord is
## pulled (it reached the Nap Spot first).
func _boss_outcome() -> String:
	var result := ""
	for body: BossState in s.combat.bosses:
		if not body.stage.is_empty():
			# A staged boss never sets occupying: it is at the Nap Spot once its approach is over
			# (distance 0) and only leaves when beaten (unplugged), whatever its stamina.
			if body.defeated or _stage_defeated(body):
				if result != "reached_nap_spot":
					result = "unplugged"
			elif body.distance == 0:
				result = "reached_nap_spot"
			elif result.is_empty():
				result = "climbing"
		elif body.occupying and body.hp > 0:
			result = "reached_nap_spot"
		elif result != "reached_nap_spot":
			if body.hp <= 0 or body.defeated:
				result = "exhausted" if body.occupying else "repelled"
			elif result.is_empty():
				result = "climbing"
	return result


## True when a staged boss stands in a stage that ends it (the Vacuum, unplugged).
func _stage_defeated(body: BossState) -> bool:
	var actor: Dictionary = ActorData.ACTORS[body.kind]
	var stages: Array = actor.get("stages", [])
	for stage: Dictionary in stages:
		if stage.name == body.stage:
			return stage.get("defeated", false)
	return false


func _resolve(outcome: String) -> void:
	# Read before the phase change flushes this tick's events.
	var lost := _run_lost_event() if outcome == "failure" else null
	_phase("RESOLUTION")
	var record := WaveRecord.new()
	record.wave = s.wave
	record.comfort = s.comfort
	record.kills = s.combat.kills
	record.leaks = s.combat.leaks
	record.duration = s.combat.elapsed
	record.boss = _boss_outcome()
	s.history.append(record)
	(
		s
		. events
		. append(
			(
				Event
				. new(
					"wave_ended",
					{
						"wave": s.wave,
						"kills": s.combat.kills,
						"leaks": s.combat.leaks,
						"boss": _boss_outcome(),
						# Nothing is delivered on a lost run, so nothing is reported as produced.
						"produced": {} if outcome == "failure" else s.pending.duplicate()
					}
				)
			)
		)
	)
	if outcome != "failure":
		Economy.settle(s)
	var specialists := Encounter.finish(s, outcome)
	for kind in specialists:
		Economy.recruit_specialist(s, kind)
	var floor_cleared := outcome != "failure" and s.wave % TowerData.WAVES_PER_FLOOR == 0
	if ruleset.descending and (floor_cleared or outcome == "victory"):
		Economy.recover_defenders(s)
	_reach_boundary()
	if outcome == "failure":
		s.events.append(lost)
		_phase("FAILURE")
	elif outcome == "victory":
		# A boss specialist granted on the final wave replaces the generic one.
		if specialists.is_empty():
			Economy._recruit(s, "specialist")
			s.events.append(Event.new("final_specialist", {"kitten": s.kittens.size() - 1}))
		if ruleset.prestige:
			s.events.append(Event.new("human_prestige_available"))
		_phase("VICTORY")
	elif floor_cleared:
		s.events.append_array(Encounter.milestone_events(s))
		s.events.append(
			Event.new("comfort_restored", {"from": s.comfort, "to": TowerData.MAX_COMFORT})
		)
		s.comfort = TowerData.MAX_COMFORT
		s.wave += 1
		last_combat = s.combat
		s.combat = null
		for i in range(TowerData.FLOOR_CHOICES):
			var offer_level := s.floors.size() + 1
			if ruleset.layout_floors:
				var wave_seed := Random.derive(s.seed, Random.FLOOR_CHOICE, [s.wave])
				s.choices.append(Board.floor_for(true, wave_seed, offer_level, i))
			else:
				s.choices.append(
					Board.generate(
						Random.derive(s.seed, Random.FLOOR_CHOICE, [s.wave, i]), offer_level
					)
				)
		# Traits come from a stream of their own, so the layouts above never shift.
		if ruleset.floor_traits:
			var traits := FloorTrait.roll(s.seed, s.wave, s.choices.size())
			for i in range(s.choices.size()):
				s.choices[i].trait_id = traits[i]
		_phase("FLOOR_CHOICE")
	else:
		s.wave += 1
		last_combat = s.combat
		s.combat = null
		_conclave()


## The run_lost event: the wave and what took the last comfort. cause "arrival" is an enemy that
## reached the Nap Spot on this tick (kind names it), "settled" an enemy settled there, "boss" a
## boss occupying it, "" none. Only reads state, so no outcome depends on it.
func _run_lost_event() -> Event:
	var cause := ""
	var kind := ""
	for index in range(s.events.size() - 1, -1, -1):
		var event: Event = s.events[index]
		if event.code in ["enemy_arrived", "fish_stolen", "enemy_settled"]:
			cause = "settled" if event.code == "enemy_settled" else "arrival"
			kind = str(event.fields.get("kind", ""))
			break
	if cause.is_empty():
		for enemy in s.combat.enemies:
			if enemy is BossState:
				var body: BossState = enemy
				if body.occupying and body.hp > 0:
					cause = "boss"
					kind = body.kind
					break
			elif enemy.settled_drain_at > 0:
				cause = "settled"
				kind = enemy.kind
				break
	return Event.new(
		"run_lost", {"wave": s.wave, "cause": cause, "kind": kind, "comfort": s.comfort}
	)


func _step(count: int) -> void:
	var i := 0
	while i < count:
		# Quiet ticks (see Combat.fast_forward) are played in one go, with the same result.
		var quiet := Combat.fast_forward(s, combat_tiles, count - i)
		if quiet > 0:
			i += quiet
			continue
		i += 1
		s.tick += 1
		var outcome := Combat.tick(s, routes, combat_tiles)
		Economy.produce(s)
		if not outcome.is_empty():
			_resolve(outcome)
		if not s.events.is_empty():
			_flush()
		if not outcome.is_empty():
			break


static func integer(command: Dictionary, key: String, low: int, high: int) -> bool:
	var v: Variant = command.get(key)
	if not (v is int or v is float) or v < low or v > high:
		return false
	var number: float = v
	return int(number) == number


func apply(c: Dictionary, replaying: bool = false, feedback: Variant = null) -> String:
	var op: Variant = c.get("op")
	if not op is String:
		return "invalid_operation"
	var op_name: String = op
	# A number that is not finite or not exactly storable never reaches the state or a save.
	var bad := Arguments.bad_number(c)
	if not bad.is_empty():
		if feedback is Dictionary:
			var refused_number: Dictionary = feedback
			refused_number.details = {
				"argument": bad.argument, "given": bad.given, "missing": false, "expected": "number"
			}
		return "invalid_argument"
	var at: int = s.tick
	match op:
		"step_ticks":
			if s.phase != "COMBAT":
				return "wrong_phase"
			if not integer(c, "count", 1, STEP_LIMIT):
				return "invalid_count"
			var count: int = c.count
			_step(count)
			if feedback is Dictionary:
				var stepped: Dictionary = feedback
				stepped.result = step_result(at, count)
		"start_wave":
			if s.phase != "CONCLAVE":
				return "wrong_phase"
			last_combat = null
			Economy.stock_boss_counter(s)
			Economy.crew_idle(s)
			_phase("PREPARATION")
			Combat.prepare(s, routes)
			var debuts := WavePlan.debut_events(s)
			s.events.append_array(debuts)
			s.events.append_array(Encounter.start_events(s))
			if feedback is Dictionary:
				var started: Dictionary = feedback
				started.result = _wave_start_result(debuts)
			s.events.append_array(Economy.crew_warnings(s))
			var battle_floor: FloorState = s.floors.back()
			combat_tiles = Combat.tiles(battle_floor)
			_phase("COMBAT")
			_reach_boundary()
		# Optional boss challenges: challenge (with a boss) or a boss's own op, such as
		# challenge_dustball.
		_ when Encounter.is_challenge(op_name):
			var boss := Encounter.challenge_target(c)
			var error := Encounter.challenge(s, boss)
			if not error.is_empty():
				if feedback is Dictionary and error.ends_with("_unavailable"):
					# The same blocker inspect shows for this challenge.
					var refused: Dictionary = feedback
					var actor := ruleset.challenge_actor(boss)
					refused.details = {
						"boss": boss,
						"blocker": Encounter.challenge_blocker(s, boss),
						"floors": actor.get("tier", 1),
						"produced": s.achievements.treats,
						"required": actor.get("treats_required", 0)
					}
				return error
			preview = Combat.preview(s)
			var challenge_event: String = ruleset.challenge_actor(boss).challenge_event
			s.events.append(Event.new(challenge_event, {"wave": s.wave}))
			if feedback is Dictionary:
				var challenged: Dictionary = feedback
				challenged.result = {
					"boss": boss,
					"wave": s.wave,
					"budget": preview.get("budget", 0),
					"stakes": Encounter.stakes(ruleset.challenge_actor(boss))
				}
			_reach_boundary()
		# Pause is a session concern now. Records made before that still hold these
		# rows, and they replay as the sim phase they used to be, so digests match.
		"pause", "resume" when replaying:
			if op == "pause" and s.phase == "COMBAT":
				_phase("PAUSED")
			elif op == "resume" and s.phase == "PAUSED":
				_phase("COMBAT")
			else:
				return "wrong_phase"
		"choose_floor":
			if s.phase != "FLOOR_CHOICE":
				return "wrong_phase"
			if not integer(c, "index", 0, s.choices.size() - 1):
				if feedback is Dictionary:
					var refused: Dictionary = feedback
					refused.details = {"given": c.get("index"), "choices": s.choices.size()}
				return "invalid_choice"
			_phase("EXPANSION")
			var chosen: int = c.index
			s.floors.append(s.choices[chosen])
			s.choices.clear()
			Economy.add_floor(s)
			# The new floor is now the battlefield; the ones below go dormant.
			var active := s.floors.size() - 1
			var released := Economy.release_dormant_crews(s)
			s.events.append(
				Event.new(
					"battle_moved",
					{
						"floor": active,
						"floor_number": active + 1,
						"dormant_floors": active,
						"comfort": s.comfort,
						"dormant_crew": Economy.dormant_crew(s),
						"released": released.size(),
						"routes":
						Board.entrance_routes(s.floors[active], ruleset.weapons_block_path),
						"pack_up": EconomyActions.pack_up_facts(s)
					}
				)
			)
			s.events.append_array(released)
			_conclave()
			if feedback is Dictionary:
				var moved: Dictionary = feedback
				var moved_result := {
					"floor": active,
					"floor_number": active + 1,
					"comfort": s.comfort,
					"entrance_routes":
					Board.entrance_routes(s.floors[active], ruleset.weapons_block_path),
					"shop": s.shop.duplicate(),
					"shop_restocked": true
				}
				if not s.floors[active].trait_id.is_empty():
					moved_result["trait"] = s.floors[active].trait_id
				var packable := EconomyActions.pack_up_facts(s)
				if not packable.is_empty():
					moved_result["pack_up"] = packable
				moved.result = moved_result
			_reach_boundary()
		"human_prestige":
			if not ruleset.prestige or s.phase != "VICTORY":
				return "wrong_phase"
			var generation := s.prestige_generation + 1
			var next_seed := Random.signed32(Random.derive(s.seed, Random.PRESTIGE, [generation]))
			_initialize_tower(next_seed, generation)
			var remix := Remix.facts(s.seed, generation, ruleset)
			s.events.append(
				Event.new(
					"human_prestiged",
					{
						"generation": generation,
						"featured": remix.featured,
						"excluded": remix.excluded,
						"stations": remix.stations,
						"difficulty_percent": remix.difficulty_percent,
						"boss_percent": remix.boss_percent
					}
				)
			)
			if feedback is Dictionary:
				var report: Dictionary = feedback
				report.result = {"prestige_generation": generation}
			_reach_boundary()
		"pause", "resume":
			return "unknown_command"
		# Commands an encounter actor takes, such as unplugging the Vacuum.
		_ when ruleset.accepts_actor_command(op_name):
			var result := {}
			var error := Encounter.command(s, op_name, result)
			if not error.is_empty():
				return error
			var outcome: String = result.get("outcome", "")
			if feedback is Dictionary:
				var acted: Dictionary = feedback
				acted.result = result.merged({"op": op_name, "tick": s.tick})
			if not outcome.is_empty():
				_resolve(outcome)
		_:
			var error := Economy.command(
				s, c, false, replaying and ruleset.replay_ignores_boss_immunity, feedback
			)
			if not error.is_empty():
				return error
			# A platform changes a floor's build mask, so the cached routes are recomputed too.
			if (
				op in ["place", "demolish", "relocate", "assign", "upgrade", "toggle"]
				or (op == "use" and s.phase == "CONCLAVE")
			):
				var top_floor: FloorState = s.floors.back()
				var before_routes := routes
				routes = Board.routes(top_floor, 100, ruleset.weapons_block_path)
				# Only encounter actors preview board-dependent routes and structures.
				# Regular spawns use the fixed entrances, lookout and wave seed.
				var actors: Array = s.encounter().actors
				if s.phase == "CONCLAVE" and not actors.is_empty():
					preview = Combat.preview(s)
				if op in ["place", "relocate"] and feedback is Dictionary:
					var placed_report: Dictionary = feedback
					var placed_result: Dictionary = placed_report.get("result", {})
					var on_top_floor: bool = placed_result.get("floor", -1) == s.floors.size() - 1
					if routes != before_routes and (op == "place" or on_top_floor):
						placed_result.routes_changed = true
					if op == "relocate" and placed_result.has("cell"):
						var moved_floor: FloorState = s.floors[placed_result.floor]
						var moved_cell: int = placed_result.cell
						placed_result.on_enemy_route = Board.on_enemy_route(
							moved_floor, moved_cell, ruleset.weapons_block_path
						)
	_journal(at, c)
	_flush()
	if _boundary:
		_rebase()
	return ""


## What a step of combat did: the ticks played of those asked for (the wave ending cuts a step
## short), the tick and phase now, and the wave's kills and leaks so far (or at its end).
func step_result(from_tick: int, requested: int) -> Dictionary:
	var fought: CombatState = s.combat if s.combat != null else last_combat
	return {
		"ticks_run": s.tick - from_tick,
		"ticks_requested": requested,
		"tick": s.tick,
		"phase": s.phase,
		"kills": fought.kills if fought != null else 0,
		"leaks": fought.leaks if fought != null else 0
	}


## The facts of the wave that just started: its number, the bosses with their stamina, the
## scheduled enemy count (bosses are listed apart), the regular budget (0 on a boss-only wave)
## the kinds seen for the first time (with their capability codes) and the wave ticks of its
## first and last scheduled entry (-1 when nothing is scheduled).
func _wave_start_result(debuts: Array[Event]) -> Dictionary:
	var bosses: Array[Dictionary] = []
	for actor: Dictionary in s.encounter().actors:
		if actor.has("body"):
			var actor_id: String = actor.id
			var stamina: int = actor.stamina
			bosses.append({"kind": actor_id, "stamina": stamina})
		elif actor.has("challenge_event"):
			# An accepted optional challenge: its champion's hp is the stamina of the row.
			var champion_kind: String = actor.enemy
			bosses.append(
				{
					"kind": actor.id,
					"stamina": WavePlan.spawn_hp(s, champion_kind),
					"optional": true,
					"at_tick": actor.spawn_tick
				}
			)
	var regular: bool = s.encounter().regular
	var debut_kinds: Array[String] = []
	var debut_capabilities := {}
	for debut in debuts:
		debut_kinds.append(str(debut.fields.kind))
		debut_capabilities[str(debut.fields.kind)] = debut.fields.capabilities
	var first_spawn := -1
	var last_spawn := -1
	for spawn in s.combat.schedule:
		if first_spawn < 0 or spawn.at < first_spawn:
			first_spawn = spawn.at
		last_spawn = maxi(last_spawn, spawn.at)
	return {
		"wave": s.wave,
		"boss": bosses[0] if not bosses.is_empty() else null,
		"bosses": bosses,
		"enemy_count": s.combat.schedule.size(),
		"budget": preview.get("budget", 0) if regular else 0,
		"debut_kinds": debut_kinds,
		"debut_capabilities": debut_capabilities,
		"first_spawn_tick": first_spawn,
		"last_spawn_tick": last_spawn
	}


func _reach_boundary() -> void:
	_boundary = true


func _journal(at: int, c: Dictionary) -> void:
	# Contiguous steps replay identically as one step, so live play stores one row per stretch.
	if c.op == "step_ticks" and not journal.is_empty():
		var last_row: Dictionary = journal.back()
		var last: Dictionary = last_row.command
		var last_count: int = last.get("count", 0)
		var step_count: int = c.count
		var total := last_count + step_count
		var last_at: int = last_row.at
		if last.get("op") == "step_ticks" and last_at + last_count == at and total <= STEP_LIMIT:
			last.count = total
			return
	# Store whole numbers as integers, so a record reads back exactly as it was written.
	journal.append({"at": at, "command": _integers(c, [true])})


func _rebase() -> void:
	_boundary = false
	snapshot_serial += 1
	journal = []
	_base = {
		"state": s.to_dict(),
		"preview": preview.duplicate(true),
		"routes": routes.duplicate(true),
		"lost": s.lost_elements.duplicate(true)
	}


## Every legal command, one per cell, kitten and id. With compact, the short form players
## read: per-cell families folded (EconomyActions.action_families) and the likeliest moves first:
## consumables in stock, the phase's own commands, placements, the shop, upgrades, crews,
## relocations and demolitions.
func actions(compact: bool = false, focus := -1) -> Array:
	if not compact:
		var result := EconomyActions.actions(s)
		result.append_array(_phase_actions())
		return result
	var families := EconomyActions.action_families(s, focus)
	var use_actions: Array = families.use
	var ordered: Array = use_actions + _phase_actions()
	for family: String in [
		"place", "shop", "upgrade", "assign", "relocate", "demolish", "pack_up", "toggle"
	]:
		var group: Array = families[family]
		ordered.append_array(group)
	return ordered


func _phase_actions() -> Array:
	var result: Array = []
	match s.phase:
		"CONCLAVE":
			result.append({"op": "start_wave"})
			for boss in Encounter.available_challenges(s):
				result.append(Encounter.challenge_command(boss))
		"COMBAT":
			# A session offers pause in front of this.
			result.append({"op": "step_ticks", "count": 1})
			result.append_array(Encounter.available_commands(s))
		# Only a run restored from a record with a legacy pause row is in this phase.
		"PAUSED":
			result.append({"op": "resume"})
		"FLOOR_CHOICE":
			for i in range(s.choices.size()):
				result.append({"op": "choose_floor", "index": i})
		"VICTORY":
			if ruleset.prestige:
				result.append({"op": "human_prestige"})
	return result


## The live state, for renderers that read it every frame without a copy.
## Callers must not change it: commands are the only way to change a run.
func view() -> RunState:
	return s


func upgrade_quotes() -> Array:
	return Economy.upgrade_quotes(s)


func inspect(debug: bool = false) -> Dictionary:
	var out := s.to_dict()
	out.erase("events")
	# Storage shows in every phase; its upgrade is bought in a Conclave.
	var used := Economy.storage_used(s)
	out.storage = {
		"used": used, "capacity": s.capacity, "full": used >= s.capacity, "holds": Economy.stored(s)
	}
	# The floor index the next or current wave is fought on; lower floors are dormant.
	out.active_floor = s.floors.size() - 1
	if s.prestige_generation > 0:
		# Human prestige: what this generation changed, derived from the seed (sim/remix.gd).
		out.prestige_remix = Remix.facts(s.seed, s.prestige_generation, ruleset)
	if ruleset.buff_stacking:
		var max_stacks := {}
		for kind: String in EconomyData.CONSUMABLES:
			var item: Dictionary = EconomyData.CONSUMABLES[kind]
			var stackable: int = item.get("max_stacks", 1)
			if stackable > 1:
				max_stacks[kind] = stackable
		out.max_stacks = max_stacks
	if ruleset.consumable_cap:
		out.consumable_cap = {
			"cap": EconomyData.CONSUMABLE_CAP, "overflow_fish": EconomyData.CONSUMABLE_OVERFLOW_FISH
		}
	out.demolish = {"refunds_upgrades": ruleset.demolish_refunds_upgrades}
	if ruleset.demolish_refunds_upgrades:
		out.demolish.refund_percent = EconomyData.DEMOLISH_REFUND_PERCENT
		out.demolish.scrap_refund_percent = EconomyData.DEMOLISH_SCRAP_REFUND_PERCENT
	if ruleset.pack_up:
		out.pack_up = {
			"base_scrap": EconomyData.PACK_UP_BASE_SCRAP,
			"scrap_per_level": EconomyData.PACK_UP_SCRAP_PER_LEVEL
		}
	if s.phase == "CONCLAVE":
		var packable := EconomyActions.pack_up_facts(s)
		if not packable.is_empty():
			var pack_view: Dictionary = out.pack_up
			pack_view.available = packable
		var expansion := Economy.storage_upgrade_quote(s)
		if not expansion.is_empty():
			out.storage.upgrade = expansion
	out.routes = routes.duplicate(true)
	out.prices = ruleset.price_catalog()
	out.weapons = Combat.weapon_catalog(ruleset.catalog_excludes)
	out.upgrade_quotes = upgrade_quotes()
	# Each optional challenge: its state, whether it can be accepted now and what unlocks it.
	# A challenge with a save_key (the Dustball) also keeps the view it always had there.
	var challenges := {}
	for boss: String in ruleset.challenge_actors():
		var actor := ruleset.challenge_actor(boss)
		var key: String = actor.get("save_key", "")
		var saved := s.challenge(boss)
		var view: Dictionary = {"status": "unattempted"} if saved == null else saved.to_dict()
		view.available = Encounter.challenge_available(s, boss)
		view.treats_required = actor.treats_required
		view.treats_produced = s.achievements.treats
		if not key.is_empty():
			out[key] = view.duplicate()
		view.tier = actor.tier
		if view.available:
			view.command = Encounter.challenge_command(boss)
		else:
			var blocker := Encounter.challenge_blocker(s, boss)
			if blocker != "treats" and not blocker.is_empty():
				view.blocker = blocker
		challenges[boss] = view
	if not challenges.is_empty():
		out.challenges = challenges
	if not replay_verified:
		out.replay_verified = false
	if debug:
		return out
	out.erase("seed")
	var combat_out: Dictionary = out.combat
	for key: String in ["shots", "schedule", "next", "ready"]:
		combat_out.erase(key)
	_champion_row(combat_out)
	var more_bosses: Array = combat_out.get("more_bosses", [])
	var bodies: Array = [combat_out.get("boss", {})] + more_bosses
	for boss: Dictionary in bodies:
		# A climbing boss that has not entered yet is on no floor: its cell and distance are
		# placeholders, so the row says it is off the board instead of reporting the Nap Spot.
		var boss_floor: int = boss.get("floor", 0)
		if boss.has("occupying") and boss_floor < 0:
			boss.on_board = false
			boss.erase("cell")
			boss.erase("distance")
			boss.erase("progress")
		elif boss.has("occupying"):
			boss.on_board = true
			boss.floor_number = boss_floor + 1
			# Occupying the Nap Spot, the movement counter no longer applies.
			if boss.occupying:
				boss.erase("progress")
		# A climbing boss never updates its stored distance: report the steps left to the Nap Spot
		# on the battle floor, and none while it is on a floor below it.
		var route_sections: Array = boss.get("route", [])
		if (
			not route_sections.is_empty()
			and route_sections[0] is Dictionary
			and boss.has("distance")
			and boss_floor >= 0
		):
			if boss_floor == s.floors.size() - 1:
				var section: Dictionary = route_sections[boss_floor]
				var path: Array = section.path
				boss.distance = maxi(path.size() - 1 - path.find(boss.get("cell", -1)), 0)
			else:
				boss.erase("distance")
		boss.erase("route")
		boss.erase("contact")
	if s.phase == "FLOOR_CHOICE":
		out.shop = []
		out.shop_wave = 0
		out.rerolls = 0
	else:
		out.preview = preview.duplicate(true)
	return out


## An accepted optional challenge's champion has no body, since it is a regular enemy; while it is
## on the board and no other boss is, its enemy row is also reported as combat.boss.
func _champion_row(combat_out: Dictionary) -> void:
	var current: Dictionary = combat_out.get("boss", {})
	if not current.is_empty():
		return
	var champions: Array[String] = []
	for actor: Dictionary in s.encounter().actors:
		if actor.has("challenge_event"):
			var champion_kind: String = actor.enemy
			champions.append(champion_kind)
	var rows: Array = combat_out.get("enemies", [])
	for row: Dictionary in rows:
		var row_kind: String = row.kind
		if champions.has(row_kind) and row.get("dustball_fragment", false) != true:
			var champion_row := row.duplicate(true)
			champion_row.optional = true
			champion_row.on_board = true
			combat_out["boss"] = champion_row
			return


func state_hash() -> String:
	return JSON.stringify(s.to_dict(), "", true).sha256_text()


## A save: the snapshot from the last boundary, the commands since, and the current digest.
func record() -> Dictionary:
	# The private snapshot stays fixed until _rebase replaces it. Hash it once
	# even when each planning edit saves a longer journal against the same base.
	if not _base.has("hash"):
		_base.hash = JSON.stringify(_base.state, "", true).sha256_text()
	var snapshot := _base.duplicate(true)
	return {
		"schema_version": SCHEMA_VERSION,
		"rules": rules,
		"seed": _initial_seed,
		"content_hash": Content.content_hash(),
		"replay_verified": replay_verified,
		"snapshot": snapshot,
		"commands": journal.duplicate(true),
		"hash": state_hash()
	}


## Replaces this run with a decoded snapshot. Returns false unless it matches its digest.
## A snapshot from an older schema is upgraded after its digest checks out.
func restore_snapshot(
	snapshot: Dictionary, initial_seed: int, schema_version: int = SCHEMA_VERSION
) -> bool:
	var valid := [true]
	var state: Variant = _integers(snapshot.get("state"), valid)
	var view: Variant = _integers(snapshot.get("preview"), valid)
	var paths: Variant = _integers(snapshot.get("routes"), valid)
	if not valid[0] or not state is Dictionary or not view is Dictionary or not paths is Dictionary:
		return false
	var state_dict: Dictionary = state
	var view_dict: Dictionary = view
	var paths_dict: Dictionary = paths
	var saved_hash: Variant = snapshot.get("hash")
	if not saved_hash is String or JSON.stringify(state_dict, "", true).sha256_text() != saved_hash:
		return false
	var floors_value: Variant = state_dict.get("floors")
	if not floors_value is Array:
		return false
	var floor_dicts: Array = floors_value
	if floor_dicts.is_empty() or not state_dict.get("choices") is Array:
		return false
	var choice_dicts: Array = state_dict.choices
	for candidate: Variant in floor_dicts + choice_dicts:
		if not candidate is Dictionary:
			return false
		var floor_dict: Dictionary = candidate
		if not floor_dict.get("entries") is Array or not floor_dict.get("buildable") is Array:
			return false
	for key: Variant in paths_dict:
		if not paths_dict[key] is Array:
			return false
		var path_list: Array = paths_dict[key]
		for step: Variant in path_list:
			if not step is int:
				return false
		paths_dict[key] = Array(path_list, TYPE_INT, &"", null)
	var upgraded := schema_version < SCHEMA_VERSION
	if upgraded:
		if not state_dict.get("combat") is Dictionary:
			return false
		var combat_dict: Dictionary = state_dict.combat
		if not combat_dict.is_empty():
			CombatState.upgrade_dict(combat_dict)
	var expected: String = (
		JSON.stringify(state_dict, "", true).sha256_text() if upgraded else snapshot.hash
	)
	if not StateShape.matches(state_dict):
		return false
	var restored := RunState.from_dict(state_dict, ruleset)
	# The typed state must reproduce the saved dictionary exactly, or the save is not ours.
	if restored == null or JSON.stringify(restored.to_dict(), "", true).sha256_text() != expected:
		return false
	if not StateCheck.sound(restored) or not _routes_fit(paths_dict, restored):
		return false
	s = restored
	var lost: Variant = _integers(snapshot.get("lost", {}), [true])
	if lost is Dictionary:
		s.lost_elements = lost
	preview = view_dict
	# Tuning can change even without a schema upgrade. Keep active waves intact
	# and refresh the pending wave's budget and schedule before the player builds.
	if s.phase == "CONCLAVE":
		preview = Combat.preview(s)
	routes = paths_dict
	var battle_floor: FloorState = s.floors.back()
	combat_tiles = Combat.tiles(battle_floor) if s.phase in ["COMBAT", "PAUSED"] else {}
	_initial_seed = initial_seed
	events.clear()
	last_combat = null
	_rebase()
	return true


# The saved route cache holds a path for every entrance and mode, each over cells of the floor
# the battle is on, or a spawn would look up a route that is not there. A key an older save lacks
# is filled from the floor; a path off the board fails the load.
func _routes_fit(paths: Dictionary, restored: RunState) -> bool:
	var battle_floor: FloorState = restored.floors.back()
	var cells := battle_floor.width * battle_floor.height
	var fresh := Board.routes(battle_floor, 100, ruleset.weapons_block_path)
	for key: String in fresh:
		if not paths.has(key):
			paths[key] = fresh[key]
	for key: String in paths:
		var path: Array = paths[key]
		for cell: int in path:
			if cell < 0 or cell >= cells:
				return false
	return true


# JSON reads every number as a float. State holds only integers, so restore them
# and reject any fraction. Objects keep their key order, which settlement relies on.
static func _integers(value: Variant, valid: Array) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			var number: float = value
			if (
				not is_finite(number)
				or number != floorf(number)
				or absf(number) > 9_007_199_254_740_991.0
			):
				valid[0] = false
				return value
			return int(number)
		TYPE_DICTIONARY:
			var source: Dictionary = value
			var result := {}
			for key: Variant in source:
				result[key] = _integers(source[key], valid)
			return result
		TYPE_ARRAY:
			var items: Array = value
			var result: Array = []
			for item: Variant in items:
				result.append(_integers(item, valid))
			return result
	return value
