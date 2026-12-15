extends RefCounted
## The render event contract and the Session: pacing, pause and legacy pause rows.

const Run = preload("res://sim/run.gd")
const Event = preload("res://sim/event.gd")
const Session = preload("res://game/session.gd")
const Records = preload("res://game/records.gd")
const Content = preload("res://definitions/content.gd")
const Strategy = preload("res://tools/strategy.gd")
const Presentation = preload("res://tools/presentation.gd")
const Events = preload("res://tests/events.gd")
const WaveRecord = preload("res://sim/state/wave_record.gd")
const CombatData = preload("res://definitions/combat.gd")
const Campaigns = preload("res://tests/campaigns.gd")

static var failures: Array = []


# export_replay writes only below the replay folder: nothing absolute, upward or odd.
static func _replay_paths_are_confined(session: Session) -> void:
	var slot := session.checkpoint_path
	var hostile: Array = [
		"/tmp/x.json",
		"../x.json",
		"a/../../x.json",
		"a\\..\\x.json",
		"res://x.json",
		"user://x.json",
		"C:/x.json",
		"~/x.json",
		"dir/",
		slot,
	]
	for name: String in hostile:
		if name.is_empty():
			continue
		var before := session.run.state_hash()
		check(
			(
				_error_of(session.submit({"op": "export_replay", "path": name}))
				== "replay_path_unsafe"
			),
			"export_replay refused %s" % name.c_escape()
		)
		check(session.run.state_hash() == before, "a refused replay path changed the run")
	check(not FileAccess.file_exists("/tmp/x.json"), "nothing was written to an absolute path")
	check(
		Session.safe_replay_name("a/b.json") and Session.safe_replay_name("..a/b..json"),
		"plain relative names stay allowed"
	)


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("Session: " + message)


static func run() -> Array:
	failures = []
	wave_events()
	boss_events()
	campaign_loop()
	clock_grouping()
	pause_is_not_journaled()
	legacy_pause_rows()
	return failures


static func _error_of(result: Dictionary) -> String:
	return result.error


static func _applied(result: Dictionary) -> bool:
	return result.applied


# Plays the scripted strategy until the first wave starts.
static func _armed(rules: String = Run.RULES, seed_value: int = 42) -> Run:
	var game := Run.new(seed_value, rules)
	for _index in range(200):
		var command := Strategy.next(game.inspect())
		check(game.apply(command).is_empty(), "the strategy must set up the first wave")
		if game.s.phase == "COMBAT":
			break
	game.events.clear()
	return game


static func wave_events() -> void:
	# Two crewed cannons, so the wave has shots as well as mine blasts.
	var game := Run.new(42)
	# The two tiles before the Nap Spot on seed 42's first floor, which every route passes.
	var goal: int = game.s.floors[0].goal
	for command: Dictionary in [
		{"op": "place", "kind": "cannon", "cell": goal - 1},
		{"op": "place", "kind": "cannon", "cell": goal - 2},
		{"op": "start_wave"}
	]:
		check(game.apply(command).is_empty(), "the wave setup must be legal: %s" % command)
	game.events.clear()
	var events: Array[Event] = []
	var wave := game.s.wave
	while game.s.wave == wave and game.s.phase == "COMBAT":
		game.apply({"op": "step_ticks", "count": 1})
		events.append_array(game.events)
		game.events.clear()
	var record: WaveRecord = game.s.history.back()
	check(
		Events.schema_errors(events).is_empty(),
		"events must match the schema: %s" % [Events.schema_errors(events)]
	)
	var alive := {}
	var kinds := {}
	var spawned := 0
	var killed := 0
	var leaked := 0
	var hits := 0
	var consistent := true
	for event in events:
		check(
			event.tick > 0 and not event.phase.is_empty(),
			"every event must carry its tick and phase"
		)
		match event.code:
			"enemy_spawned":
				consistent = consistent and not alive.has(event.fields.id)
				alive[event.fields.id] = event.fields.hp
				kinds[event.fields.id] = event.fields.kind
				spawned += 1
			"enemy_moved":
				consistent = consistent and alive.has(event.fields.id)
			"shot":
				consistent = (
					consistent and alive.has(event.fields.target_id) and event.phase == "COMBAT"
				)
				if event.fields.hit:
					hits += 1
					consistent = consistent and event.fields.damage > 0
					alive[event.fields.target_id] = event.fields.hp
			"enemy_removed":
				consistent = consistent and alive.has(event.fields.id)
				alive.erase(event.fields.id)
				if event.fields.reason == Event.LEAKED:
					leaked += 1
				# Split leftovers count no kill.
				else:
					var removed_kind: String = kinds[event.fields.id]
					if not CombatData.enemy(removed_kind).get("no_reward", false):
						killed += 1
			"enemy_arrived", "enemy_settled":
				consistent = consistent and alive.has(event.fields.id)
				# A settling enemy counts as an arrival but stays until repelled.
				if event.code == "enemy_settled":
					leaked += 1
	check(consistent, "spawn, move, shot and removal ids must refer to enemies on the board")
	check(
		spawned > 0 and hits > 0 and alive.is_empty(),
		(
			"a cleared wave must spawn, hit and remove every enemy: %d spawned, %d hits, %s left"
			% [spawned, hits, alive]
		)
	)
	check(
		killed == record.kills and leaked == record.leaks,
		"removals must match the wave's kills and leaks"
	)
	# The last removal lands on the tick that ends the wave, before the wave report.
	var last_removal := -1
	var ended := -1
	for index in range(events.size()):
		if events[index].code == "enemy_removed":
			last_removal = index
		if events[index].code == "wave_ended":
			ended = index
	check(
		(
			last_removal >= 0
			and last_removal < ended
			and events[last_removal].tick == events[ended].tick
		),
		"the last enemy's removal must be observable on the wave's final tick"
	)
	# The wave's combat stays readable after it ends, outside the hashed state.
	var hash := game.state_hash()
	var readable: bool = (
		game.s.combat == null
		and game.last_combat != null
		and game.last_combat.kills == record.kills
		and game.last_combat.enemies.is_empty()
		and game.last_combat.elapsed == record.duration
	)
	check(readable, "the last combat must stay readable until the next wave")
	var saved_snapshot: Dictionary = game.record().snapshot
	var saved_state: Dictionary = saved_snapshot.state
	check(
		not saved_state.has("last_combat") and not game.inspect().has("last_combat"),
		"the last combat must stay out of saves and the player view"
	)
	game.last_combat = null
	check(game.state_hash() == hash, "the last combat must stay out of the state hash")
	var session := Session.new(_armed())
	check(session.view() == session.run.s, "view() must share the live state rather than copy it")
	# Replies keep positional args for existing codes and add named fields.
	var rows := Presentation.events(
		events.filter(func(event: Event) -> bool: return event.code == "wave_ended"), "en"
	)
	var first_row: Dictionary = rows[0] if not rows.is_empty() else {}
	var first_message: String = first_row.get("message", "")
	var first_fields: Dictionary = first_row.get("fields", {})
	var produced: Variant = first_fields.get("produced")
	var keeps_rows: bool = (
		rows.size() == 1
		and first_row.args == [record.wave, record.kills, record.leaks]
		and (
			first_row.fields
			== {
				"wave": record.wave,
				"kills": record.kills,
				"leaks": record.leaks,
				"boss": "",
				"produced": produced
			}
		)
		and produced is Dictionary
		and first_message.begins_with("Wave %d ended" % record.wave)
	)
	check(keeps_rows, "reply rows must keep args and messages and add fields")
	for language: String in ["en", "ro"]:
		for row: Dictionary in Presentation.events(events, language):
			var row_message: String = row.message
			var row_code: String = row.code
			check(
				row_message != row_code and not row_message.is_empty(),
				"every event needs %s text: %s" % [language, row.code]
			)


static func boss_events() -> void:
	for rules: String in [Run.RULES, Run.V1_RULES]:
		# The balanced strategy's games, shared with strategies().
		var played := Campaigns.balanced(
			rules, 42, Campaigns.HOLD_FOURTH_OFFER if rules == Run.V1_RULES else []
		)
		var game: Run = played.game
		var played_error: String = played.error
		check(played_error.is_empty(), "the strategy must finish %s: %s" % [rules, played_error])
		var events := Campaigns.boss_events(played)
		check(
			Events.schema_errors(events).is_empty(),
			(
				"boss events must match the schema in %s: %s"
				% [rules, Events.schema_errors(events).slice(0, 3)]
			)
		)
		var spawned := Events.of(events, "enemy_spawned")
		var removed := Events.of(events, "enemy_removed")
		check(
			(
				not spawned.is_empty()
				and spawned.all(
					func(event: Event) -> bool: return event.fields.kind in ["boss", "vacuum"]
				)
				and not Events.of(events, "boss_stage").is_empty()
				and not Events.of(events, "enemy_moved").is_empty()
				and not Events.of(events, "shot").is_empty()
			),
			"the %s bosses must announce their entry, stages, moves and the shots at them" % rules
		)
		check(
			(
				game.s.phase != "VICTORY"
				or (
					removed.size() == spawned.size()
					and removed.all(
						func(event: Event) -> bool: return event.fields.reason == Event.KILLED
					)
				)
			),
			"every defeated %s boss must be removed" % rules
		)


## Lose an undefended tower, retry the same seed, then win and prestige through the dispatcher.
static func campaign_loop() -> void:
	var session := Session.new(Run.new(42, Run.V1_RULES))
	var opening := session.state_hash()
	var prestige := {"op": "human_prestige"}
	for command: Dictionary in [
		{"op": "start_wave"}, {"op": "step_ticks", "count": Run.STEP_LIMIT}
	]:
		check(_applied(session.submit(command)), "undefended wave must accept %s" % command)
	check(session.phase() == "FAILURE" and session.view().comfort == 0, "undefended defeat")
	check(_error_of(session.submit(prestige)) == "wrong_phase", "defeat cannot unlock prestige")
	check(
		(
			_error_of(session.submit({"op": "new_run", "seed": 42})).is_empty()
			and session.state_hash() == opening
		),
		"retry must restore the original tower"
	)
	var played := Campaigns.balanced(Run.V1_RULES, 42, Campaigns.HOLD_FOURTH_OFFER)
	for command: Dictionary in played.commands:
		var error := _error_of(session.submit(command))
		if not error.is_empty():
			check(false, "retry rejected %s on wave %d: %s" % [command, session.view().wave, error])
			return
	var won := session.view()
	check(
		session.phase() == "VICTORY" and won.wave == 25 and won.floors.size() == 5,
		(
			"retry must reclaim all five floors and win, reached %s on wave %d"
			% [session.phase(), won.wave]
		)
	)
	check(_applied(session.submit(prestige)), "victory must unlock Human prestige")
	var next := session.view()
	check(
		(
			session.phase() == "CONCLAVE"
			and next.prestige_generation == 1
			and next.wave == 1
			and next.seed != won.seed
			and next.floors.size() == 1
			and next.history.is_empty()
		),
		"prestige must open a new generation with a fresh tower"
	)


# Feeds wall-clock deltas to a live session and checks the outcome matches tick-by-tick play.
static func clock_grouping() -> void:
	for speed: int in [1, 4]:
		var stepped := _armed()
		var clocked := Session.new(_armed())
		clocked.live = true
		var speed_result := clocked.submit({"op": "set_speed", "speed": speed})
		var speed_error: String = speed_result.error
		check(speed_error.is_empty(), "speed must be settable")
		var manual_result := clocked.submit({"op": "step_ticks", "count": 1})
		check(
			_error_of(manual_result) == "manual_ticks_unavailable",
			"a live session must refuse manual ticks"
		)
		var deltas: Array[int] = [0, 13_000, 49_999, 1, 120_000, 3_000_000, 70_000, 8_000]
		var stepped_events: Array = []
		var clocked_events: Array = []
		for index in range(20_000):
			if clocked.phase() != "COMBAT":
				break
			clocked_events.append_array(clocked.advance(deltas[index % deltas.size()]))
			check(clocked.last_error.is_empty(), "an in-memory session must not fail to save")
			while stepped.s.tick < clocked.run.s.tick:
				stepped.apply({"op": "step_ticks", "count": 1})
			stepped_events.append_array(stepped.events)
			stepped.events.clear()
			check(
				stepped.state_hash() == clocked.state_hash(),
				"clocked ticks must match single steps at %dx" % speed
			)
		check(
			clocked.phase() == "CONCLAVE" and clocked.run.s.wave == 2,
			"the clock must play the wave to its end"
		)
		check(
			(
				Events.coarse(stepped_events) == Events.coarse(clocked_events)
				and stepped_events.size() == clocked_events.size()
			),
			"tick grouping must not change the events"
		)
		var catch_up := Session.new(_armed())
		catch_up.live = true
		catch_up.advance(0)
		catch_up.advance(10_000_000)
		@warning_ignore("integer_division")
		check(
			catch_up.run.s.tick == Session.CATCH_UP_USEC / 50_000,
			"a stall must not be made up past the catch-up limit"
		)


static func pause_is_not_journaled() -> void:
	var path := OS.get_temp_dir().path_join("cat-tower-session-%d.json" % OS.get_process_id())
	var game := _armed()
	game.apply({"op": "step_ticks", "count": 30})
	game.events.clear()
	var session := Session.new(game, path)
	var journal := game.journal.duplicate(true)
	var hash := game.state_hash()
	check(
		(
			_applied(session.submit({"op": "pause"}))
			and session.phase() == "PAUSED"
			and session.is_paused()
		),
		"pause must be accepted in combat"
	)
	var taken := session.take_events()
	var announced: bool = (
		taken.size() == 1 and taken[0].code == "phase" and taken[0].fields.phase == "PAUSED"
	)
	check(announced, "pause must announce the PAUSED phase to clients")
	check(
		game.journal == journal and game.state_hash() == hash and game.s.phase == "COMBAT",
		"pause must leave the run, its hash and its journal alone"
	)
	session.advance(0)
	session.advance(1_000_000)
	check(game.state_hash() == hash, "a paused session's clock must not run")
	var offers_resume: bool = (
		session.actions() == [{"op": "resume"}] and session.inspect().phase == "PAUSED"
	)
	check(offers_resume, "a paused session must offer only resume and report PAUSED")
	for command: Dictionary in [
		{"op": "use", "kind": "power"},
		{"op": "place", "kind": "cannon", "cell": 1},
		{"op": "step_ticks", "count": 1},
		{"op": "play_ticks", "count": 1},
		{"op": "pause"},
		{"op": "save"}
	]:
		check(
			_error_of(session.submit(command)) == "wrong_phase", "pause must reject %s" % command.op
		)
	check(
		_error_of(session.submit({"op": 5})) == "invalid_operation",
		"pause must still reject a malformed op"
	)
	check(
		game.journal == journal and game.state_hash() == hash,
		"rejected commands must not change a paused run"
	)
	check(
		(
			_applied(session.submit({"op": "resume"}))
			and session.phase() == "COMBAT"
			and game.journal == journal
		),
		"resume must restart combat without a journal row"
	)
	check(
		_error_of(session.submit({"op": "resume"})) == "wrong_phase",
		"resume needs a paused session"
	)
	OS.set_environment("CAT_TOWER_REPLAYS", OS.get_temp_dir())
	check(
		(
			_error_of(session.submit({"op": "export_replay", "path": path.get_file() + ".replay"}))
			. is_empty()
		),
		"a session must export its replay"
	)
	var exported := FileAccess.get_file_as_string(path + ".replay")
	check(
		not exported.contains("pause") and not exported.contains("resume"),
		"an export must hold no pause rows"
	)
	var replayed := Records.restore(path + ".replay")
	check(
		replayed != null and replayed.state_hash() == hash and replayed.s.phase == "COMBAT",
		"a run paused and resumed must replay to the same state"
	)
	DirAccess.remove_absolute(path + ".replay")
	OS.set_environment("CAT_TOWER_REPLAYS", "")
	_replay_paths_are_confined(session)
	DirAccess.remove_absolute(path)


# Records saved before pause left the journal hold pause rows and may end paused.
static func legacy_pause_rows() -> void:
	var fresh := Run.new(42)
	fresh.apply({"op": "start_wave"})
	fresh.apply({"op": "step_ticks", "count": 15})
	for name: String in ["legacy-paused", "legacy-resumed"]:
		var path := "res://tests/fixtures/%s.json" % name
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var opened := Records.open(path)
		check(opened.game != null, "a saved %s record must load" % name)
		if opened.game == null or data.content_hash != Content.content_hash():
			# Other definitions replay unverified, so only loading can be checked.
			continue
		var game: Run = opened.game
		var opened_warning: String = opened.warning
		var saved_hash: String = data.hash
		check(
			opened_warning.is_empty() and game.state_hash() == saved_hash,
			"a %s record must replay to its saved digest" % name
		)
		var session := Session.new(game)
		if name == "legacy-paused":
			check(
				(
					game.s.phase == "PAUSED"
					and session.is_paused()
					and session.phase() == "PAUSED"
					and session.actions() == [{"op": "resume"}]
				),
				"a record saved paused must reopen paused"
			)
			check(
				_error_of(session.submit({"op": "place"})) == "wrong_phase",
				"a legacy pause must reject commands"
			)
			var resumed: bool = (
				_applied(session.submit({"op": "resume"}))
				and game.s.phase == "COMBAT"
				and game.journal.back().command == {"op": "resume"}
			)
			check(resumed, "resuming a legacy pause must leave the sim phase with a replayable row")
			check(
				Records.reconstruct(JSON.parse_string(JSON.stringify(game.record()))) != null,
				"a resumed legacy record must still replay"
			)
		session.submit({"op": "step_ticks", "count": 15 - game.s.tick})
		check(
			game.state_hash() == fresh.state_hash(),
			"legacy pause rows must not change the outcome of %s" % name
		)
