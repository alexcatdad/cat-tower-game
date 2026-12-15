extends SceneTree
## The gating GDScript suite, in three tiers:
##   rules: rule tests through the public Run and Session API. Scenarios that need a later
##     wave or a boss are built by hand (tests/scenario.gd), not reached by a scripted player.
##   invariants: random legal and malformed commands over seeds and modes (tests/fuzz.gd).
##   golden: pinned replay digests, regenerated on purpose (tests/golden.gd).
## How the scripted players fare (seed 42 winning all fifteen waves, its tick window,
## each strategy winning) is a non-gating balance report: `just balance-report`.

const BoardTests = preload("res://tests/board.gd")
const EconomyTests = preload("res://tests/economy.gd")
const CombatTests = preload("res://tests/combat.gd")
const SessionMeasurementTests = preload("res://tests/session_measurements.gd")
const PersistenceTests = preload("res://tests/persistence.gd")
const SessionTests = preload("res://tests/session.gd")
const DefinitionTests = preload("res://tests/definitions.gd")
const RandomTests = preload("res://tests/random.gd")
const ModifierTests = preload("res://tests/modifiers.gd")
const EncounterTests = preload("res://tests/encounters.gd")
const SpecialistTests = preload("res://tests/specialists.gd")
const FuzzTests = preload("res://tests/fuzz.gd")
const GoldenTests = preload("res://tests/golden.gd")
const LocalizationTests = preload("res://tests/localization.gd")
const FastForwardTests = preload("res://tests/fast_forward.gd")
const ReplyTests = preload("res://tests/replies.gd")
const ClarityTests = preload("res://tests/clarity.gd")
const HandoffTests = preload("res://tests/handoff.gd")
const Round7Tests = preload("res://tests/round7.gd")
const Round8Tests = preload("res://tests/round8.gd")
const Round9Tests = preload("res://tests/round9.gd")
const Round10Tests = preload("res://tests/round10.gd")
const Round11Tests = preload("res://tests/round11.gd")
const Round12Tests = preload("res://tests/round12.gd")
const Round13Tests = preload("res://tests/round13.gd")
const Round15Tests = preload("res://tests/round15.gd")
const PackUpTests = preload("res://tests/pack_up.gd")
const WebpPackTests = preload("res://tests/webp_pack.gd")
const RemixTests = preload("res://tests/remix.gd")
const BatchTests = preload("res://tests/batch.gd")
const StackingTests = preload("res://tests/stacking.gd")
const ConsumableCapTests = preload("res://tests/consumable_cap.gd")
const BalanceReportTests = preload("res://tests/balance_report.gd")
const GraphicalTests = preload("res://tests/graphical.gd")
const TelemetryTests = preload("res://tests/telemetry.gd")
const Round16Tests = preload("res://tests/round16.gd")
const Round17Tests = preload("res://tests/round17.gd")
const BreedTests = preload("res://tests/breeds.gd")
const FloorTraitTests = preload("res://tests/floor_traits.gd")
const Round18Tests = preload("res://tests/round18.gd")
const Round19Tests = preload("res://tests/round19.gd")
const Round20Tests = preload("res://tests/round20.gd")
const Round21Tests = preload("res://tests/round21.gd")
const Round22Tests = preload("res://tests/round22.gd")
const Round23Tests = preload("res://tests/round23.gd")
const MatrixGapTests = preload("res://tests/matrix_gaps.gd")
const LaneTests = preload("res://tests/lanes.gd")
const FuzzLaneTests = preload("res://tests/fuzz_lanes.gd")
const FuzzSaveTests = preload("res://tests/fuzz_saves.gd")
const LaneStressTests = preload("res://tests/lanes_stress.gd")
const Run = preload("res://sim/run.gd")
const Board = preload("res://sim/board.gd")
const CombatData = preload("res://definitions/combat.gd")
const Strategy = preload("res://tools/strategy.gd")
const Records = preload("res://game/records.gd")
const Presentation = preload("res://tools/presentation.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Event = preload("res://sim/event.gd")
const Events = preload("res://tests/events.gd")
const Session = preload("res://game/session.gd")
const Scenario = preload("res://tests/scenario.gd")
const Campaigns = preload("res://tests/campaigns.gd")
var failures: Array = []


func _preview(game: Run) -> Dictionary:
	var view: Dictionary = game.inspect()
	var preview: Dictionary = view.preview
	return preview


func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append(message)


func integration() -> void:
	var game := Run.new(42)
	var initial := game.state_hash()
	var actions := game.actions()
	check(not actions.is_empty() and initial == game.state_hash(), "Observation mutated state")
	check(not game.inspect().has("seed"), "Public state exposes run seed")
	check(
		game.apply({"op": "choose_floor", "index": 1}) != "" and game.state_hash() == initial,
		"Invalid transition mutated state"
	)
	check(game.apply({"op": "start_wave"}) == "", "Wave preparation")
	var unscouted_combat: Dictionary = game.inspect().combat
	check(not unscouted_combat.has("schedule"), "Unscouted schedule exposed")
	var boundary := game.record()
	var slot := OS.get_temp_dir().path_join("cat-tower-test-%d.json" % OS.get_process_id())
	check(Records.write(slot, boundary) == "", "Atomic checkpoint write")
	game.apply({"op": "step_ticks", "count": 25})
	var after := game.state_hash()
	var reload := Records.restore(slot)
	check(reload != null, "Could not restore wave checkpoint")
	if reload != null:
		check(reload.s.tick == 0 and reload.s.phase == "COMBAT", "Restore retained partial wave")
		var paused := Session.new(reload)
		paused.submit({"op": "pause"})
		var frozen := reload.state_hash()
		check(
			(
				paused.submit({"op": "step_ticks", "count": 1}).error != ""
				and paused.submit({"op": "place"}).error != ""
				and frozen == reload.state_hash()
			),
			"Pause allowed mutation"
		)
		paused.submit({"op": "resume"})
		for ticks: int in [4, 12, 9]:
			paused.submit({"op": "step_ticks", "count": ticks})
		check(after == reload.state_hash(), "Tick grouping or pause altered outcome")
	boundary.hash = "invalid"
	check(Records.reconstruct(boundary) == null, "Corrupt checkpoint accepted")
	DirAccess.remove_absolute(slot)
	check(Run.new(42).state_hash() == initial, "Fresh tower inherited progression")
	finale_rules()
	terminal_states()


# The finale's slow immunity, localization and replay, on scenario finales rather than a
# scripted campaign, so they do not depend on the scripted player winning.
func finale_rules() -> void:
	var slow := {"op": "use", "kind": "slow"}
	var legacy := Scenario.at_wave(15, Run.LEGACY_RULES)
	legacy.s.consumables.slow = 1
	Scenario.reseat(legacy)
	legacy.apply({"op": "start_wave"})
	var before_slow := legacy.state_hash()
	var before_journal := legacy.journal.size()
	check(legacy.apply(slow) == "boss_immune_to_slow", "Finale should explain slow immunity")
	check(
		legacy.state_hash() == before_slow and legacy.journal.size() == before_journal,
		"Rejected slow spent stock or changed history"
	)
	check(not legacy.actions().has(slow), "Finale advertised an ineffective consumable")
	check(legacy.apply(slow, true).is_empty(), "Could not recreate historical finale slow")
	check(Records.reconstruct(legacy.record()) != null, "Historical finale slow broke replay")
	var finale := Scenario.at_wave(15)
	check(
		finale.s.floors.size() == 3 and _preview(finale).get("boss") == "Chonkinator",
		"The standard finale must send Chonkinator up three floors"
	)
	var english := Presentation.inspection(finale.inspect(), "en")
	var romanian := Presentation.inspection(finale.inspect(), "ro")
	var english_mechanics: String = english.preview.mechanics
	var romanian_mechanics: String = romanian.preview.mechanics
	check(
		(
			english_mechanics.begins_with("Chonkinator climbs")
			and romanian_mechanics.begins_with("Chonkinator urcă")
		),
		"Finale inspection descriptions should be localized"
	)
	check(
		english.preview.boss == romanian.preview.boss and english.phase == romanian.phase,
		"Localization changed stable identifiers"
	)
	# Hold a slow at the finale.
	finale.s.consumables.slow = 1
	Scenario.reseat(finale)
	finale.apply({"op": "start_wave"})
	check(
		finale.apply(slow, true) == "boss_immune_to_slow",
		"Current rules replay accepted historical finale slow"
	)
	finale.apply({"op": "step_ticks", "count": CombatData.BOSS_STAGE_TICKS * 3})
	var before_localization := finale.state_hash()
	check(
		(
			Presentation.events(finale.events, "en").size()
			== Presentation.events(finale.events, "ro").size()
		),
		"Localization should render every event"
	)
	Presentation.inspection(finale.inspect(), "ro")
	check(finale.state_hash() == before_localization, "Localization mutated the simulation state")
	var restored := Records.reconstruct(JSON.parse_string(JSON.stringify(finale.record())))
	check(restored != null and restored.state_hash() == finale.state_hash(), "Full replay diverged")


# Victory and failure are terminal: neither accepts another wave.
func terminal_states() -> void:
	var victory := Scenario.at_wave(15)
	victory.apply({"op": "start_wave"})
	victory.s.combat.boss.hp = 0
	victory.apply({"op": "step_ticks", "count": 1})
	check(
		victory.s.phase == "VICTORY" and victory.s.history.size() == 1,
		"Defeating the finale boss must win"
	)
	var failure := Run.new(42)
	failure.apply({"op": "start_wave"})
	# One comfort left and nothing placed: the first leak ends the tower.
	failure.s.comfort = 1
	for _index in range(100):
		if failure.s.phase != "COMBAT":
			break
		failure.apply({"op": "step_ticks", "count": 100})
	check(
		failure.s.phase == "FAILURE" and failure.s.comfort == 0,
		"Losing the last comfort must fail the tower"
	)
	check(
		failure.apply({"op": "start_wave"}) != "" and victory.apply({"op": "start_wave"}) != "",
		"Terminal state accepted wave"
	)


func endurance() -> void:
	var game := Run.new(42, Run.ENDURANCE_RULES)
	check(game.inspect().get("final_wave") == 50, "Endurance must expose its finale")
	game.apply({"op": "start_wave"})
	var restored := Records.reconstruct(JSON.parse_string(JSON.stringify(game.record())))
	check(
		(
			restored != null
			and restored.rules == Run.ENDURANCE_RULES
			and restored.state_hash() == game.state_hash()
		),
		"Endurance must reconstruct from its own rules"
	)

	# Empty the prepared schedules to exercise transitions without defending whole waves.
	game = Run.new(42, Run.ENDURANCE_RULES)
	for level: int in [2, 3]:
		game.s.floors.append(Board.generate(42, level))
	game.s.wave = 15
	Scenario.reseat(game)
	game.apply({"op": "start_wave"})
	check(
		game.s.combat.boss == null and not game.s.combat.schedule.is_empty(),
		"Endurance wave 15 must be a regular encounter"
	)
	game.s.combat.schedule.clear()
	game.apply({"op": "step_ticks", "count": 1})
	check(
		game.s.phase == "FLOOR_CHOICE" and game.s.wave == 16,
		"Endurance must open floor four after wave 15"
	)
	game.apply({"op": "choose_floor", "index": 0})
	check(game.s.floors.size() == 4, "Endurance must accept the fourth floor")
	for level in range(5, 11):
		game.s.floors.append(Board.generate(42, level))
	game.s.wave = 49
	Scenario.reseat(game)
	game.apply({"op": "start_wave"})
	game.s.combat.schedule.clear()
	game.apply({"op": "step_ticks", "count": 1})
	check(
		game.s.phase == "CONCLAVE" and game.s.wave == 50,
		"Endurance must prepare its finale on floor ten"
	)
	game.s.consumables.slow = 1
	game.apply({"op": "start_wave"})
	check(game.s.combat.boss.route.size() == 10, "Endurance boss must climb all ten floors")
	check(
		game.apply({"op": "use", "kind": "slow"}) == "boss_immune_to_slow",
		"Endurance finale must retain slow immunity"
	)


func prestige() -> void:
	var game := Run.new(42, Run.V1_RULES)
	var command := {"op": "human_prestige"}
	var initial := game.inspect()
	check(
		initial.mode == "v1" and initial.final_wave == 25 and initial.prestige_generation == 0,
		"V1 inspection must expose its finale and prestige generation"
	)
	var before := game.state_hash()
	check(
		(
			game.apply(command) == "wrong_phase"
			and not game.actions().has(command)
			and game.state_hash() == before
		),
		"Early prestige must leave the run unchanged"
	)
	var restored := Records.reconstruct(JSON.parse_string(JSON.stringify(game.record())))
	check(
		restored != null and restored.rules == Run.V1_RULES and restored.state_hash() == before,
		"V1 must reconstruct from its own rules"
	)

	# A held offer from wave 23 lapses before the finale; clearing each wave's schedule
	# resolves it without a fight.
	game = Scenario.at_wave(23, Run.V1_RULES)
	var reserved := game.s.shop[-1]
	check(
		game.apply({"op": "reserve", "index": 3}).is_empty(),
		"A held offer must be present before prestige"
	)
	for _wave in range(2):
		game.apply({"op": "start_wave"})
		game.s.combat.schedule.clear()
		game.apply({"op": "step_ticks", "count": 1})
	check(
		game.s.phase == "CONCLAVE" and game.s.wave == 25, "Cleared waves must lead to the V1 finale"
	)
	check(Scenario.vacuum_to_cord(game), "The weakened Vacuum must expose its cord")
	check(game.apply({"op": "unplug"}).is_empty(), "Unplugging the exposed cord must be accepted")
	check(
		game.s.phase == "VICTORY" and game.s.wave == 25 and game.s.floors.size() == 5,
		"Unplugging the Vacuum must win the V1 campaign on the fifth floor"
	)
	if game.s.phase != "VICTORY":
		return
	var at_victory := Records.reconstruct(JSON.parse_string(JSON.stringify(game.record())))
	check(
		(
			at_victory != null
			and at_victory.state_hash() == game.state_hash()
			and at_victory.inspect() == game.inspect()
			and at_victory.actions() == game.actions()
		),
		"A V1 victory must save and restore exactly"
	)
	var victory_en := Presentation.inspection(game.inspect(), "en")
	var victory_ro := Presentation.inspection(game.inspect(), "ro")
	check(
		(
			victory_en.human.op == command.op
			and victory_ro.human.op == command.op
			and victory_en.human.description != victory_ro.human.description
		),
		"Human prestige discovery must be localized and retain its operation ID"
	)
	check(
		(
			victory_en.preview.boss == "Vacuum"
			and victory_ro.preview.boss == "Vacuum"
			and victory_en.preview.boss_label != victory_ro.preview.boss_label
			and victory_en.preview.mechanics != victory_ro.preview.mechanics
		),
		"The Vacuum preview must localize its name and mechanics while retaining its ID"
	)
	var exposed := Events.of(game.events, "vacuum_cord_exposed")
	check(exposed.size() == 1, "The V1 finale must announce its exposed cord")
	if not exposed.is_empty():
		var exposed_en: Dictionary = Presentation.events(exposed, "en").front()
		var exposed_ro: Dictionary = Presentation.events(exposed, "ro").front()
		check(
			(
				exposed_en.args == exposed_ro.args
				and exposed_en.message != exposed_ro.message
				and "unplug action is available now" in exposed_en.message
				and "unplug este acum disponibilă" in exposed_ro.message
			),
			"The Vacuum must announce the unplug operation in both languages"
		)
	var victory_tick: int = game.s.tick
	var is_lapse := func(event: Event) -> bool:
		return event.code == "reservation_lapsed" and event.fields.kind == reserved
	check(
		game.s.reserved.is_empty() and game.events.any(is_lapse),
		"An unclaimed held offer must lapse before the finale"
	)
	# Hold an offer at victory so prestige has a reservation to discard.
	game.s.reserved = [reserved]
	game.s.reserved_waves = [game.s.wave]
	check(
		game.actions().has(command) and game.apply(command).is_empty(),
		"V1 victory must permit Human prestige"
	)
	var prestige_event_en: Dictionary = Presentation.events(game.events, "en").back()
	var prestige_args: Array = prestige_event_en.args
	var prestige_event_ro: Dictionary = Presentation.events(game.events, "ro").back()
	check(
		(
			prestige_event_en.code == "human_prestiged"
			and prestige_args[0] == 1
			and prestige_args.size() == 6
			and prestige_event_en.args == prestige_event_ro.args
			and prestige_event_en.message != prestige_event_ro.message
		),
		"Human prestige feedback must retain its generation argument in both languages"
	)
	check(
		game.s.phase == "CONCLAVE" and game.s.tick == 0 and game.s.prestige_generation == 1,
		"Prestige must start a fresh Conclave and increment its generation"
	)
	check(
		game.s.reserved.is_empty() and game.s.rerolls == 0 and game.s.shop_wave == 1,
		"Prestige must discard held offers and open the new tower's shop"
	)
	# A new generation-1 tower, built the way prestige builds it.
	var fresh := Run.new(game.s.seed, Run.V1_RULES)
	fresh._initialize_tower(game.s.seed, 1)
	check(
		game.s.seed != 42 and game.state_hash() == fresh.state_hash(),
		"Prestige must reset all progression on a new seed"
	)
	check(
		(
			victory_tick > 0
			and game.record().seed == 42
			and game.journal.is_empty()
			and game.record().snapshot.state.prestige_generation == 1
			and game.record().snapshot.state.tick == 0
		),
		"Prestige must record the original seed and start a fresh snapshot with an empty journal"
	)
	var journal_size := game.journal.size()
	check(
		game.apply(command) == "wrong_phase" and game.journal.size() == journal_size,
		"Prestige must require a new victory before changing the seed again"
	)
	check(
		(
			game.apply({"op": "start_wave"}).is_empty()
			and game.apply({"op": "step_ticks", "count": 13}).is_empty()
		),
		"Prestige campaign must accept commands at its reset tick"
	)
	var slot := OS.get_temp_dir().path_join("cat-tower-prestige-%d.json" % OS.get_process_id())
	check(Records.write(slot, game.record()).is_empty(), "Prestige checkpoint must write to disk")
	restored = Records.restore(slot)
	check(
		(
			restored != null
			and restored.state_hash() == game.state_hash()
			and restored.record().seed == 42
		),
		"Prestige checkpoint must replay across the reset and retain the original seed"
	)
	DirAccess.remove_absolute(slot)
	var standard := Run.new(42)
	standard.s.phase = "VICTORY"
	check(
		standard.apply(command) == "wrong_phase" and not standard.actions().has(command),
		"Standard victory must not permit Human prestige"
	)


func shop_boundaries() -> void:
	var game := Run.new(42, Run.V1_RULES)
	var reserve := {"op": "reserve", "index": 3}
	var reroll := {"op": "reroll"}
	var held: String = game.s.shop[reserve.index]
	check(
		game.apply(reserve).is_empty() and game.apply(reroll).is_empty(),
		"Conclave must accept a reservation and a reroll"
	)
	var checked_next_wave := false
	var checked_lapse := false
	var reserved_last_wave := false
	for _index in range(120):
		if game.s.phase == "FLOOR_CHOICE":
			break
		if game.s.phase == "CONCLAVE" and game.s.wave == 2 and not checked_next_wave:
			checked_next_wave = true
			check(
				game.s.shop_wave == 2 and game.s.rerolls == 0 and game.s.reserved == [held],
				"The next wave must refresh offers and keep reservations"
			)
		if game.s.phase == "CONCLAVE" and game.s.wave == 3 and not checked_lapse:
			checked_lapse = true
			var lapsed := Events.of(game.events, "reservation_lapsed")
			check(
				(
					game.s.reserved.is_empty()
					and game.s.reserved_waves.is_empty()
					and lapsed.size() == 1
					and lapsed[0].fields.kind == held
				),
				"A reservation left unclaimed for two waves must lapse"
			)
		if game.s.phase == "CONCLAVE" and game.s.wave == 5 and not reserved_last_wave:
			reserved_last_wave = true
			var index: int = game.s.shop.find(
				game.s.shop.filter(func(kind: String) -> bool: return kind != "")[0]
			)
			held = game.s.shop[index]
			check(
				game.apply({"op": "reserve", "index": index}).is_empty(),
				"The last wave of a floor must allow reservations"
			)
			var reroll_error := game.apply(reroll)
			check(
				reroll_error.is_empty(),
				"The last wave of a floor must allow rerolls (%s)" % reroll_error
			)
		var next := Strategy.next(game.inspect())
		if not game.apply(next).is_empty():
			check(false, "Shop boundary setup rejected a strategy command")
			return
	check(
		(
			checked_next_wave
			and checked_lapse
			and reserved_last_wave
			and game.s.phase == "FLOOR_CHOICE"
			and game.s.wave == 6
		),
		"Shop boundary setup must play through the first floor"
	)
	if game.s.phase != "FLOOR_CHOICE":
		return
	var closed_hash := game.state_hash()
	var closed_size := game.journal.size()
	var closed := game.inspect()
	var closed_shop: Array = closed.shop
	check(
		(
			closed_shop.is_empty()
			and closed.shop_wave == 0
			and closed.rerolls == 0
			and closed.reserved == [held]
		),
		"Floor choice must hide expired offers and keep pending reservations visible"
	)
	check(
		(
			game.apply(reroll) == "wrong_phase"
			and game.state_hash() == closed_hash
			and game.journal.size() == closed_size
		),
		"Floor choice must reject rerolls without hashing expired offers differently"
	)
	check(game.s.shop_wave == 5 and game.s.rerolls > 0, "Hiding offers must preserve replay state")
	var restored := Records.reconstruct(game.record())
	check(
		restored != null and restored.state_hash() == closed_hash and restored.inspect() == closed,
		"Reopening at floor choice must preserve the closed shop and pending reservation"
	)
	check(
		game.apply({"op": "choose_floor", "index": 0}).is_empty(),
		"Floor choice must open the next shop"
	)
	var opened := game.inspect()
	var opened_shop: Array = opened.shop
	check(
		(
			opened_shop.size() == 4
			and opened.shop_wave == 6
			and opened.rerolls == 0
			and opened.reserved == [held]
		),
		"The new shop must start with four fresh offers and the existing reservation"
	)
	check(
		game.apply({"op": "claim", "index": 0}).is_empty() and game.s.reserved.is_empty(),
		"A reservation must remain claimable after expansion"
	)
	restored = Records.reconstruct(game.record())
	check(
		restored != null and restored.state_hash() == game.state_hash(),
		"Rerolls and reservations must replay across wave and floor boundaries"
	)


func dustball() -> void:
	var command := {"op": "challenge_dustball"}
	var standard := Run.new(42)
	standard.s.achievements.treats = 8
	check(
		standard.apply(command) == "dustball_unavailable" and not standard.actions().has(command),
		"The optional Dustball challenge must be V1-only"
	)
	var game := Run.new(42, Run.V1_RULES)
	var initial := game.state_hash()
	check(
		game.apply(command) == "dustball_unavailable" and game.state_hash() == initial,
		"The challenge must unlock through production and reject early requests without mutation"
	)
	for _index in range(300):
		if game.actions().has(command):
			break
		var error := game.apply(Strategy.next(game.inspect()))
		if not error.is_empty() or game.s.phase in ["VICTORY", "FAILURE"]:
			break
	if not game.actions().has(command):
		check(false, "Legal V1 play should unlock the optional challenge")
		return

	var ready_en: Dictionary = Presentation.inspection(game.inspect(), "en").dustball
	var ready_ro: Dictionary = Presentation.inspection(game.inspect(), "ro").dustball
	check(
		(
			ready_en.op == command.op
			and ready_ro.op == command.op
			and ready_en.description != ready_ro.description
		),
		"The unlocked challenge must identify the available operation in both languages"
	)

	var wave: int = game.s.wave
	var declined := Records.reconstruct(game.record())
	if declined == null:
		check(false, "The checkpoint before the optional challenge must reconstruct")
		return
	declined.apply({"op": "start_wave"})
	var schedule := declined.s.combat.schedule
	check(
		not schedule.is_empty() and schedule[-1].kind != "great_dustball",
		"Starting a normal wave must decline the optional encounter"
	)
	for mandatory_wave: int in [10, 25]:
		declined.s.wave = mandatory_wave
		declined.s.phase = "CONCLAVE"
		check(
			(
				declined.apply(command) == "dustball_unavailable"
				and not declined.actions().has(command)
			),
			"The optional encounter must not be offered for mandatory bosses"
		)

	check(
		(
			game.apply(command).is_empty()
			and game.inspect().preview.optional_boss.kind == "great_dustball"
		),
		"Accepting the challenge must add optional boss information to the wave preview"
	)
	var accepted_en: Dictionary = (
		Presentation.inspection(game.inspect(), "en").preview.optional_boss
	)
	var accepted_ro: Dictionary = (
		Presentation.inspection(game.inspect(), "ro").preview.optional_boss
	)
	check(
		(
			accepted_en.kind == accepted_ro.kind
			and accepted_en.label != accepted_ro.label
			and accepted_en.mechanics != accepted_ro.mechanics
		),
		"The accepted Dustball preview must localize its name and mechanics while retaining its ID"
	)
	var restored := Records.reconstruct(game.record())
	check(
		restored != null and restored.state_hash() == game.state_hash(),
		"The accepted challenge must survive checkpoint reconstruction"
	)
	check(
		game.apply(command) == "dustball_already_challenged" and not game.actions().has(command),
		"The optional encounter can only be accepted once per generation"
	)
	for _index in range(300):
		if game.s.wave != wave or game.s.phase == "FAILURE":
			break
		var error := game.apply(Strategy.next(game.inspect()))
		if not error.is_empty():
			check(false, "A strategy command was rejected during the optional encounter")
			return
	check(
		(
			game.s.wave == wave + 1
			and game.s.history.size() == wave
			and game.s.settled_wave == wave
			and game.s.pending.is_empty()
		),
		"The optional encounter must settle with its regular wave"
	)
	var splits := 0
	var rewards := 0
	for event: Event in game.events:
		if event.code == "dustball_split":
			splits += 1
		if event.code == "dustball_reward" and event.fields.fish == 12:
			rewards += 1
	check(
		game.s.challenge("great_dustball").status == "won" and splits == 1 and rewards == 1,
		"Defeating the Dustball and its split enemies must award the challenge exactly once"
	)
	restored = Records.reconstruct(game.record())
	check(
		restored != null and restored.state_hash() == game.state_hash(),
		"The finished optional encounter must replay exactly"
	)


func v1_bosses() -> void:
	var chase := Scenario.at_wave(CombatData.V1_CHONKINATOR_WAVE, Run.V1_RULES, 42, 2)
	check(
		chase.s.consumables["laser_pointer"] == 1 and _preview(chase).get("stamina") == 1200,
		"Wave ten Conclave gives one free Laser Pointer and previews 1,200 stamina"
	)
	chase.apply({"op": "start_wave"})
	chase.apply({"op": "step_ticks", "count": 100})
	check(
		(
			chase.apply({"op": "use", "kind": "laser_pointer"}).is_empty()
			and chase.s.consumables["laser_pointer"] == 0
		),
		"The free Laser Pointer can be used once"
	)
	chase.apply({"op": "step_ticks", "count": CombatData.LASER_CHASE_TICKS + 20})
	var replayed := Records.reconstruct(chase.record())
	check(
		(
			chase.s.phase == "COMBAT"
			and chase.s.combat.boss.chase_held == CombatData.LASER_CHASE_TICKS
			and replayed != null
			and replayed.state_hash() == chase.state_hash()
		),
		"A laser chase must replay exactly"
	)
	var old_checkpoint := Scenario.at_wave(CombatData.V1_CHONKINATOR_WAVE, Run.V1_RULES, 42, 2)
	old_checkpoint.s.consumables["laser_pointer"] = 0
	check(
		(
			old_checkpoint.apply({"op": "start_wave"}).is_empty()
			and old_checkpoint.s.consumables["laser_pointer"] == 1
		),
		"A Conclave checkpoint without a Laser Pointer receives one when the wave starts"
	)
	var game := Scenario.at_wave(CombatData.V1_CHONKINATOR_WAVE, Run.V1_RULES, 42, 2)
	check(_preview(game).get("boss") == "Chonkinator", "Wave ten preview must announce Chonkinator")
	var laser := {"op": "use", "kind": "laser_pointer"}
	game.s.consumables["laser_pointer"] = 2
	game.apply({"op": "start_wave"})
	check(
		game.apply(laser) == "no_laser_target" and game.s.consumables["laser_pointer"] == 2,
		"The laser pointer must wait until Chonkinator is on the board"
	)
	# V1 is told top-down: he fights on the live (newest) level only.
	var live := game.s.floors.size() - 1
	var section := game.s.combat.boss.route[live]
	var destroyed_cell := -1 - section.slot
	var earlier_floor := game.s.floors[live]
	# Stage a weak attachment on the seeded climb and leave the way clear for the boss.
	earlier_floor.elements.assign([ElementState.new(900, "kitchen", destroyed_cell)])
	@warning_ignore("integer_division")
	var slot_reached := CombatData.BOSS_STAGE_TICKS / 3 + 5
	game.apply({"op": "step_ticks", "count": slot_reached})
	check(earlier_floor.elements.is_empty(), "Milestone Chonkinator must destroy a weak attachment")
	var cell := game.s.combat.boss.cell
	check(
		(
			game.apply(laser).is_empty()
			and game.apply(laser) == "laser_chase_active"
			and not game.actions().has(laser)
			and game.s.consumables["laser_pointer"] == 1
		),
		"A laser chase must start once and refuse a second pointer while it runs"
	)
	game.apply({"op": "step_ticks", "count": CombatData.LASER_CHASE_TICKS})
	check(
		game.s.combat.boss.cell == cell and game.actions().has(laser),
		"Chonkinator must stand still for the chase and take a pointer again after it"
	)
	game.s.combat.boss.hp = 0
	game.apply({"op": "step_ticks", "count": 1})
	check(
		game.s.phase == "FLOOR_CHOICE" and game.s.wave == 11,
		"Defeating milestone Chonkinator must open floor three"
	)
	game.apply({"op": "choose_floor", "index": 0})
	game.s.inventory["academy"] = 1
	check(
		(
			game
			. apply({"op": "place", "floor": live, "kind": "academy", "cell": destroyed_cell})
			. is_empty()
		),
		"Conclave must allow rebuilding Chonkinator's destroyed slot"
	)

	game = Scenario.at_wave(CombatData.V1_FINAL_WAVE, Run.V1_RULES, 42, 5)
	check(_preview(game).get("boss") == "Vacuum", "Wave 25 preview must announce Vacuum")
	var preview_en: String = Presentation.inspection(game.inspect(), "en").preview.mechanics
	var preview_ro: String = Presentation.inspection(game.inspect(), "ro").preview.mechanics
	check(
		(
			"stamina to zero" in preview_en
			and "burst still runs to completion" in preview_en
			and "la zero" in preview_ro
			and "repriza continuă" in preview_ro
		),
		"The Vacuum preview must explain both requirements in both languages"
	)
	var unplug := {"op": "unplug"}
	check(game.apply(unplug) == "wrong_phase", "Unplug must require active Vacuum combat")
	game.s.consumables["laser_pointer"] = 1
	game.apply({"op": "start_wave"})
	game.apply({"op": "step_ticks", "count": 1})
	check(game.apply(laser) == "no_laser_target", "The Vacuum must not chase a laser pointer")
	var before := game.state_hash()
	var before_commands := game.journal.size()
	check(
		(
			game.apply(unplug) == "cord_not_exposed"
			and game.state_hash() == before
			and game.journal.size() == before_commands
		),
		"Premature unplug must be rejected atomically"
	)
	game.apply({"op": "step_ticks", "count": CombatData.VACUUM_APPROACH_TICKS})
	check(
		(
			game.s.combat.boss.stage == "charging"
			and game.s.comfort == 100
			and not game.actions().has(unplug)
		),
		"Vacuum must telegraph suction before draining comfort"
	)
	game.apply({"op": "step_ticks", "count": CombatData.VACUUM_CHARGE_TICKS})
	check(
		game.s.combat.boss.stage == "suction" and game.s.comfort == 100,
		"Suction must begin only after the charging window"
	)
	game.s.combat.boss.hp = 1
	Scenario.cannon_on_boss(game)
	game.apply({"op": "step_ticks", "count": 1})
	var waiting_en: Dictionary = Presentation.inspection(game.inspect(), "en").combat.boss
	var waiting_ro: Dictionary = Presentation.inspection(game.inspect(), "ro").combat.boss
	check(
		(
			waiting_en.hp == 0
			and waiting_en.stage == "suction"
			and not waiting_en.has("op")
			and "still hidden" in waiting_en.stage_description
			and "încă ascuns" in waiting_ro.stage_description
		),
		"Zero stamina during suction must explain the hidden cord without offering unplug"
	)
	check(
		Events.coarse(game.events).back().code == "vacuum_stamina_depleted",
		"A hit to zero stamina should announce the hidden cord"
	)
	var suction_comfort: int = game.s.comfort
	game.apply({"op": "step_ticks", "count": CombatData.VACUUM_SUCTION_TICKS - 1})
	check(
		game.s.comfort == suction_comfort,
		"Suction must stop draining comfort from the moment the Vacuum's stamina is 0"
	)
	check(
		(
			game.s.combat.boss.stage == "cord_exposed"
			and game.s.phase == "COMBAT"
			and game.s.comfort == 100
		),
		"A weakened Vacuum must complete suction, without draining, before exposing the cord"
	)
	var exposed_en: Dictionary = Presentation.inspection(game.inspect(), "en").combat.boss
	var exposed_ro: Dictionary = Presentation.inspection(game.inspect(), "ro").combat.boss
	check(
		(
			exposed_en.op == "unplug"
			and exposed_ro.op == "unplug"
			and "drains 1 comfort" in exposed_en.stage_description
			and "confortul cu 1" in exposed_ro.stage_description
		),
		"An exposed cord must explain ongoing comfort loss and advertise unplug"
	)
	check(
		Events.coarse(game.events).back().code == "vacuum_cord_exposed",
		"Cord exposure must send the distinct unplug cue to live clients"
	)
	var paused := Session.new(game)
	paused.submit({"op": "pause"})
	check(
		paused.submit(unplug).error == "wrong_phase" and not paused.actions().has(unplug),
		"Unplug must stay unavailable while paused"
	)
	var paused_boss: Dictionary = Presentation.inspection(paused.inspect(), "en").combat.boss
	check(not paused_boss.has("op"), "Paused inspection must not present unplug as actionable")
	paused.submit({"op": "resume"})
	var comfort: int = game.s.comfort
	game.apply({"op": "step_ticks", "count": CombatData.VACUUM_CORD_DRAIN_INTERVAL})
	check(
		game.s.comfort == comfort - 1 and game.actions().has(unplug),
		"Vacuum must drain comfort until unplugged"
	)
	check(
		(
			game.apply(unplug).is_empty()
			and game.s.phase == "VICTORY"
			and game.s.history[-1].kills == 1
		),
		"Unplug must resolve the finale as a victory"
	)
	check(game.apply(unplug) == "wrong_phase", "A resolved Vacuum cannot be unplugged again")


func vacuum_last_tick() -> void:
	for hp: int in [1, 10, 0]:
		var game := Scenario.at_wave(CombatData.V1_FINAL_WAVE, Run.V1_RULES, 42, 1)
		game.apply({"op": "start_wave"})
		var boss := game.s.combat.boss
		boss.stage = "suction"
		boss.stage_tick = CombatData.VACUUM_SUCTION_INTERVAL - 1
		boss.hp = hp
		game.s.comfort = 1
		Scenario.cannon_on_boss(game)  # Its next shot hits for nine damage.
		game.apply({"op": "step_ticks", "count": 1})
		if hp == 0:
			# A Vacuum with no stamina left no longer drains: the last comfort survives the tick.
			check(
				game.s.phase == "COMBAT" and game.s.comfort == 1,
				"A depleted Vacuum's suction must not drain the last comfort"
			)
			continue
		var won := hp == 1
		check(
			(
				game.s.phase == ("VICTORY" if won else "FAILURE")
				and game.s.history.size() == 1
				and game.s.history[0].comfort == 0
				and game.s.history[0].kills == int(won)
				and game.actions().has({"op": "human_prestige"}) == won
			),
			(
				"Only a finishing hit on the lethal suction tick grants victory and prestige (HP %s)"
				% hp
			)
		)


func strategies() -> void:
	var outcomes := {}
	var used := {}
	for strategy: String in Strategy.STRATEGIES:
		if strategy == "balanced":
			# The default strategy: integration() and the session suite play the same game.
			var won := Campaigns.balanced(Run.RULES, 42)
			var won_error: String = won.error
			var won_commands: Array = won.commands
			if not won_error.is_empty() or won_commands.size() > 800:
				failures.append(
					"Strategy balanced: %s, %d commands" % [won_error, won_commands.size()]
				)
			for command: Dictionary in won.commands:
				used["balanced:%s" % command.op] = true
			outcomes[strategy] = won.game.s.phase
			continue
		var game := Run.new(42)
		for _i in range(800):
			var command := Strategy.next(game.inspect(), strategy)
			var error := game.apply(command)
			if not error.is_empty():
				failures.append(
					"Strategy %s issued a rejected command %s, %s" % [strategy, command, error]
				)
				break
			used["%s:%s" % [strategy, command.op]] = true
			if game.s.phase in ["VICTORY", "FAILURE"]:
				break
		outcomes[strategy] = game.s.phase
	# Whether each strategy wins is a balance question: see tools/profiles/balance.json.
	for strategy: String in outcomes:
		check(
			outcomes[strategy] in ["VICTORY", "FAILURE"],
			"The %s strategy must finish seed 42" % strategy
		)
	check(
		not used.has("basic:upgrade") and not used.has("basic:use") and used.has("defense:upgrade"),
		"The basic strategy must never upgrade or use consumables, and defense must upgrade"
	)
	check(
		used.has("economy:expand_storage") and not used.has("balanced:expand_storage"),
		"Only the economy strategy must buy storage upgrades"
	)
	var baseline := Run.new(42)
	var balanced := Run.new(42)
	for _i in range(40):
		baseline.apply(Strategy.next(baseline.inspect()))
		balanced.apply(Strategy.next(balanced.inspect(), "baseline"))
	check(
		baseline.state_hash() == balanced.state_hash(),
		"baseline must stay an alias of the balanced strategy"
	)


func fuzz() -> void:
	failures.append_array(FuzzTests.run())
	print("fuzz exercised: %s" % JSON.stringify(FuzzTests.stats))


# Pass suite names after `--` to run only those, or `--except` then names to skip them,
# so CI can split the suite across processes. With no names, everything runs. Each suite
# reports its failures and time. Tiers (see the top of this file): "fuzz" is the invariant
# tier, "golden" the golden tier, and every other suite is a rule suite.
func _initialize() -> void:
	var suites := {
		"random": RandomTests.run,
		"definitions": DefinitionTests.run,
		"localization": LocalizationTests.run,
		"board": BoardTests.run,
		"economy": EconomyTests.run,
		"combat": CombatTests.run,
		"modifiers": ModifierTests.run,
		"encounters": EncounterTests.run,
		"specialists": SpecialistTests.run,
		"session_measurements": SessionMeasurementTests.run,
		"persistence": PersistenceTests.run,
		"session": SessionTests.run,
		"integration": integration,
		"endurance": endurance,
		"v1_bosses": v1_bosses,
		"vacuum_last_tick": vacuum_last_tick,
		"prestige": prestige,
		"shop_boundaries": shop_boundaries,
		"dustball": dustball,
		"strategies": strategies,
		"fuzz": fuzz,
		"golden": GoldenTests.run,
		"fast_forward": FastForwardTests.run,
		"replies": ReplyTests.run,
		"clarity": ClarityTests.run,
		"handoff": HandoffTests.run,
		"round7": Round7Tests.run,
		"round8": Round8Tests.run,
		"round9": Round9Tests.run,
		"round10": Round10Tests.run,
		"round11": Round11Tests.run,
		"round12": Round12Tests.run,
		"round13": Round13Tests.run,
		"round15": Round15Tests.run,
		"pack_up": PackUpTests.run,
		"webp_pack": WebpPackTests.run,
		"remix": RemixTests.run,
		"batch": BatchTests.run,
		"stacking": StackingTests.run,
		"consumable_cap": ConsumableCapTests.run,
		"balance_report": BalanceReportTests.run,
		"graphical": GraphicalTests.run,
		"telemetry": TelemetryTests.run,
		"round16": Round16Tests.run,
		"round17": Round17Tests.run,
		"breeds": BreedTests.run,
		"floor_traits": FloorTraitTests.run,
		"round18": Round18Tests.run,
		"round19": Round19Tests.run,
		"round20": Round20Tests.run,
		"round21": Round21Tests.run,
		"round22": Round22Tests.run,
		"round23": Round23Tests.run,
		"matrix_gaps": MatrixGapTests.run,
		"lanes": LaneTests.run,
		"fuzz_lanes": FuzzLaneTests.run,
		"fuzz_saves": FuzzSaveTests.run,
		"lanes_stress": LaneStressTests.run,
	}
	var names := OS.get_cmdline_user_args()
	var excluding := not names.is_empty() and names[0] == "--except"
	if excluding:
		names = names.slice(1)
	for name in names:
		if not suites.has(name):
			printerr("Unknown suite %s. Known: %s" % [name, ", ".join(suites.keys())])
			quit(2)
			return
	for name: String in suites:
		if names.is_empty() or names.has(name) != excluding:
			var before := failures.size()
			var started := Time.get_ticks_msec()
			var suite: Callable = suites[name]
			var result: Variant = suite.call()
			if result is Array:
				var rows: Array = result
				failures.append_array(rows)
			print(
				(
					"%s: %d failures in %d ms."
					% [name, failures.size() - before, Time.get_ticks_msec() - started]
				)
			)
	for message: String in failures:
		printerr(message)
	print("Headless suites: %d failures." % failures.size())
	quit(0 if failures.is_empty() else 1)
