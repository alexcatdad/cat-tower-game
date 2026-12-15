extends SceneTree

## The JSONL adapter over a Session: reads one command per stdin line, replies on
## stdout and logs readable events on stderr. Gameplay, saves, speed, pause and the
## live clock all live in game/session.gd.

const Run = preload("res://sim/run.gd")
const Event = preload("res://sim/event.gd")
const Session = preload("res://game/session.gd")
const Records = preload("res://game/records.gd")
const CombatData = preload("res://definitions/combat.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const Strategy = preload("res://tools/strategy.gd")
const Benchmark = preload("res://tools/benchmark.gd")
const Presentation = preload("res://tools/presentation.gd")
const ErrorNotes = preload("res://tools/error_notes.gd")
const Results = preload("res://tools/results.gd")
const Arguments = preload("res://sim/arguments.gd")
const Compact = preload("res://tools/compact.gd")

const TICKS_PER_SECOND := Session.TICKS_PER_SECOND
const COMMAND_LIMIT := 10_000
const LINE_LIMIT := 65_536
const MIN_SEED := Session.MIN_SEED
const MAX_SEED := Session.MAX_SEED
# Observer log levels (spec §12): events only, plus a periodic summary, plus verbose
# debug lines, plus trace, which also logs and replies with the fine-grained render
# events (spawns, moves, shots, removals; see docs/EVENTS.md).
const LOG_LEVELS := ["events", "summary", "verbose", "trace"]
const SUMMARY_INTERVAL_TICKS := 100
const VERBOSE_INTERVAL_TICKS := 20

var language := "en"
var session: Session
var run_rules := Run.RULES
var log_level := "events"
var debug_mode := false
## The argument names the command being answered does not take (its reply warns about them).
var ignored_arguments: Array[String] = []
var closing := false
var live_mode := false
var last_frame_usec := 0
var input_thread := Thread.new()
var input_mutex := Mutex.new()
var input_ack := Semaphore.new()
var pending_input: Dictionary


func _initialize() -> void:
	var status := _main(OS.get_cmdline_user_args())
	if status != 0 or not live_mode:
		quit(status)


func _main(args: PackedStringArray) -> int:
	var mode := args[0] if not args.is_empty() else ""
	if mode in ["play", "debug", "observe", "live"]:
		language = Presentation.locale(OS.get_environment("CAT_TOWER_LOCALE"))
		var requested_level := OS.get_environment("CAT_TOWER_LOG").strip_edges().to_lower()
		if not requested_level.is_empty():
			if requested_level not in LOG_LEVELS:
				return _fatal("invalid_log_level")
			log_level = requested_level
	if mode == "replay":
		if args.size() != 2 or args[1].is_empty():
			return _fatal("usage: replay FILE")
		var opened := Records.open(_absolute(args[1]))
		var replayed: Run = opened.game
		if replayed == null:
			return _fatal("invalid_replay")
		var output := {"ok": true, "replay": _summary(replayed)}
		var replay_warning: String = opened.warning
		if not replay_warning.is_empty():
			output.warning = _warning(replay_warning)
		print(JSON.stringify(output))
		return 0
	if mode not in ["play", "debug", "live", "observe", "simulate", "benchmark"]:
		return _fatal(
			(
				"usage: play|debug|live [SEED], observe [SEED [SPEED]], "
				+ "simulate [SEED [RUNS [basic|balanced|defense|economy|baseline|idle]]], "
				+ "benchmark [SEED [RUNS]], replay FILE"
			)
		)
	match OS.get_environment("CAT_TOWER_MODE"):
		"endurance":
			run_rules = Run.ENDURANCE_RULES
		"v1":
			run_rules = Run.V1_RULES
		"", "normal", "standard":
			pass
		_:
			return _fatal("invalid_tower_mode")
	var seed_value := 1
	if args.size() > 1:
		if (
			not args[1].is_valid_int()
			or not Run.integer({"seed": args[1].to_int()}, "seed", MIN_SEED, MAX_SEED)
		):
			return _fatal("invalid_seed")
		seed_value = args[1].to_int()
	if mode in ["play", "debug", "live"]:
		if args.size() > 2:
			return _fatal("usage: play|debug|live [SEED]")
		debug_mode = mode == "debug"
		live_mode = mode == "live"
		return _play(seed_value)
	if mode == "observe":
		if args.size() > 3 or (args.size() == 3 and args[2] not in ["1", "2", "4"]):
			return _fatal("usage: observe [SEED [1|2|4]]")
		if args.size() == 3:
			return _observe(seed_value, args[2].to_int())
		return _observe(seed_value, 1)
	var profiling := mode == "benchmark"
	var runs := 1 if profiling else 20
	var strategy := "baseline"
	if args.size() > (3 if profiling else 4):
		return _fatal("invalid_arguments")
	if args.size() > 2:
		if not args[2].is_valid_int() or args[2].to_int() < 1 or args[2].to_int() > 1000:
			return _fatal("invalid_run_count")
		runs = args[2].to_int()
	if args.size() == 4:
		strategy = args[3]
		if strategy != "idle" and Strategy.profile(strategy).is_empty():
			return _fatal("invalid_strategy")
	if seed_value + runs - 1 > MAX_SEED:
		return _fatal("seed_range_overflow")
	return _batch(seed_value, runs, strategy, profiling)


func _fatal(message: String) -> int:
	printerr(Presentation.fatal(message, language))
	return 1


func _absolute(path: String) -> String:
	return Session.absolute(path)


func _play(seed_value: int) -> int:
	var configured := OS.get_environment("CAT_TOWER_CHECKPOINT")
	var path := _absolute(
		Session.default_checkpoint(run_rules) if configured.is_empty() else configured
	)
	var opened := Session.open(path, seed_value, run_rules)
	if opened.session == null:
		var failure: String = opened.error
		return _fatal(failure)
	session = opened.session
	session.live = live_mode
	session.on_ticks = _report_progress
	if not session.warning.is_empty():
		printerr(_warning(session.warning).message)
	if OS.get_environment("CAT_TOWER_MEASURE") == "1":
		session.enable_measurements()
	_report_events(session.take_events())
	if live_mode:
		if input_thread.start(_read_live_input) != OK:
			return _fatal("stdin_thread_failed")
		Engine.max_fps = 120
		last_frame_usec = Time.get_ticks_usec()
		process_frame.connect(_live_frame)
		return 0
	while not closing:
		var input := _read_input()
		_handle_input(input)
		if input.end:
			break
	return 0


func _read_input() -> Dictionary:
	var line := PackedByteArray()
	var too_long := false
	var end := false
	while true:
		# Godot's stdin read waits for the requested byte count.
		var byte := OS.read_buffer_from_stdin(1)
		if byte.is_empty():
			end = true
			break
		if byte[0] == 10:
			break
		if line.size() >= LINE_LIMIT:
			too_long = true
		else:
			line.append(byte[0])
	return {"line": line, "too_long": too_long, "end": end}


func _handle_input(input: Dictionary) -> void:
	var line: PackedByteArray = input.line
	if input.too_long:
		_reply(null, "request_too_large")
	elif not line.is_empty():
		# JSON.new().parse reports a failure by its code; parse_string also logs an engine error.
		var json := JSON.new()
		var parsed: Variant = json.data if json.parse(line.get_string_from_utf8()) == OK else null
		if parsed is Dictionary:
			var request: Dictionary = parsed
			var request_id: Variant = request.get("request_id")
			request.erase("request_id")
			_handle(request, request_id)
		else:
			_reply(null, "invalid_json_request")


func _read_live_input() -> void:
	while true:
		var input := _read_input()
		input_mutex.lock()
		pending_input = input
		input_mutex.unlock()
		# Keep one line pending so the reader cannot enter a blocking read after quit.
		input_ack.wait()
		input_mutex.lock()
		var done := closing
		input_mutex.unlock()
		if done:
			return


func _live_frame() -> void:
	input_mutex.lock()
	var input := pending_input
	pending_input = {}
	input_mutex.unlock()
	if not input.is_empty():
		_handle_input(input)
		input_mutex.lock()
		closing = closing or input.end
		input_mutex.unlock()
		input_ack.post()
		if closing:
			input_thread.wait_to_finish()
			quit()
			return
	var now := Time.get_ticks_usec()
	var start_tick := session.run.s.tick
	var events := session.advance(now - last_frame_usec)
	last_frame_usec = now
	if not session.last_error.is_empty() or not _visible(events).is_empty():
		_reply(null, session.last_error, null, false, true, {}, events)
	if session.run.s.tick != start_tick:
		_report_progress(start_tick, session.run.s.tick)


## The events a reply and the log show: fine-grained render events only at trace level.
func _visible(events: Array[Event]) -> Array[Event]:
	if log_level == "trace":
		return events
	return events.filter(func(event: Event) -> bool: return not event.is_detail())


func _reply(
	request_id: Variant,
	error: String = "",
	result: Variant = null,
	applied: bool = false,
	notification: bool = false,
	details: Dictionary = {},
	events: Variant = null
) -> void:
	var candidates: Array[Event] = session.take_events() if events == null else events
	var shown := _visible(candidates)
	var reply := {
		"request_id": request_id,
		"ok": error.is_empty(),
		"phase": session.phase(),
		"tick": session.run.s.tick,
		"events": Presentation.events(shown, language)
	}
	if session.run.s.mode == "v1":
		reply.phase_label = Presentation.phase_label(session.phase(), language)
	if notification:
		reply.notification = "combat"
	if not error.is_empty():
		reply.error = {"code": error, "message": Presentation.error(error, language, details)}
		if not details.is_empty():
			reply.error.details = ErrorNotes.reply_details(details)
		if applied:
			reply.applied = true
	elif result != null:
		reply.result = result
	if not session.warning.is_empty():
		reply.warning = _warning(session.warning)
		session.warning = ""
	if not ignored_arguments.is_empty():
		_note_ignored(reply)
	print(JSON.stringify(reply))
	var rows: Array = reply.events
	_log_events(rows)


func _handle(c: Dictionary, request_id: Variant) -> void:
	ignored_arguments = Arguments.ignored(c)
	match c.get("op"):
		# Both reply in their short form unless the request asks for "detail": "full".
		"inspect":
			var inspection := Presentation.inspection(session.inspect(debug_mode), language)
			inspection.recent_events = Presentation.recent_events(session.recent_events(), language)
			var recent_note := Presentation.text(
				"r4_inspect.recent_events", language, {"limit": Session.RECENT_LIMIT}
			)
			if live_mode:
				recent_note += (
					" "
					+ Presentation.text("r6_inspect.live_events", language)
					+ " "
					+ Presentation.text("r7_inspect.live_clients", language)
				)
			inspection.recent_events_note = recent_note
			_reply(
				request_id, "", inspection if _full(c) else Compact.inspection(inspection, language)
			)
		"actions":
			var listed: Array
			if _full(c):
				listed = Presentation.action_quotes(
					session.actions(), session.upgrade_quotes(), language
				)
			else:
				listed = Compact.action_quotes(session.actions(true), session.upgrade_quotes())
			_reply(request_id, "", Presentation.action_prices(listed, session.inspect(), language))
		"help":
			var topic: Variant = c.get("topic", "")
			var answer := Presentation.help_reply(session.help(), language, str(topic), _full(c))
			if answer.has("error"):
				var help_error: String = answer.error
				var help_details: Dictionary = answer.details
				_reply(request_id, help_error, null, false, false, help_details)
			else:
				_reply(request_id, "", answer.result)
		"quit":
			closing = true
			var measurements := session.measurements
			_reply(
				request_id,
				"",
				measurements.snapshot(Time.get_ticks_msec()) if measurements != null else null
			)
		"session_metrics":
			if session.measurements == null:
				_reply(request_id, "measurements_disabled")
			else:
				_reply(request_id, "", session.measurements.snapshot(Time.get_ticks_msec()))
		"state_hash":
			if debug_mode:
				_reply(request_id, "", session.state_hash())
			else:
				_reply(request_id, "debug_mode_required")
		_:
			var outcome := session.submit(Results.canonical_kind(c))
			var error: String = outcome.error
			var applied: bool = outcome.applied
			var details: Dictionary = outcome.details
			var result: Variant = Results.command_result(str(c.get("op")), outcome.result, language)
			_reply(request_id, error, result, applied, false, details)


static func _full(c: Dictionary) -> bool:
	var detail: Variant = c.get("detail")
	return detail is String and detail == "full"


func _warning(code: String) -> Dictionary:
	return {"code": code, "message": Presentation.error(code, language), "replay_verified": false}


## Adds the names of the arguments the command ignored to the reply's warning. A pending
## save warning keeps its code and gains the list.
func _note_ignored(reply: Dictionary) -> void:
	var names := ignored_arguments
	ignored_arguments = []
	var shown := ", ".join(names)
	if reply.has("warning"):
		var existing: Dictionary = reply.warning
		existing.ignored_arguments = names
		return
	reply.warning = {
		"code": "unknown_arguments",
		"message": Presentation.text("warning.unknown_arguments", language, {"names": shown}),
		"ignored_arguments": names
	}


func _phase_name(phase: String) -> String:
	if session.run.s.mode == "v1":
		return Presentation.phase_label(phase, language)
	return Presentation.phase(phase, language)


# Takes reply rows that Presentation already localized, so each event is rendered once.
func _log_events(rows: Array) -> void:
	for event: Dictionary in rows:
		var phase: String = event.phase
		printerr(
			(
				"[%s %d | %s] %s"
				% [Presentation.tick_label(language), event.tick, _phase_name(phase), event.message]
			)
		)


func _report_events(events: Array[Event]) -> void:
	_log_events(Presentation.events(_visible(events), language))


func _observer_line(line: String, fields: Dictionary) -> void:
	printerr(
		(
			"[%s %d | %s] %s"
			% [
				Presentation.tick_label(language),
				session.run.s.tick,
				_phase_name(session.phase()),
				Presentation.observer_line(line, language, fields)
			]
		)
	)


static func _crossed(before: int, after: int, interval: int) -> bool:
	@warning_ignore("integer_division")
	return before / interval != after / interval


func _report_progress(before: int, after: int) -> void:
	var s := session.view()
	if log_level == "events" or s.combat == null:
		return
	if _crossed(before, after, SUMMARY_INTERVAL_TICKS) or s.phase != "COMBAT":
		var combat := s.combat
		_observer_line(
			"summary",
			{
				"seed": s.seed,
				"wave": s.wave,
				"floors": s.floors.size(),
				"comfort": s.comfort,
				"fish": s.fish,
				"enemies": combat.enemies.size(),
				"kills": combat.kills,
				"leaks": combat.leaks
			}
		)
	if log_level not in ["verbose", "trace"] or not _crossed(before, after, VERBOSE_INTERVAL_TICKS):
		return
	for enemy in s.combat.enemies:
		_observer_line(
			"enemy",
			{
				"id": enemy.id,
				"kind": enemy.kind,
				"cell": enemy.cell,
				"hp": enemy.hp,
				"distance": enemy.distance
			}
		)
	var floor: FloorState = s.floors.back()
	for element in floor.elements:
		if element.kitten >= 0 and CombatData.WEAPONS.has(element.kind):
			_observer_line(
				"crew",
				{
					"id": element.id,
					"kind": element.kind,
					"cell": element.cell,
					"level": element.level,
					"kitten": element.kitten
				}
			)


func _observe(seed_value: int, speed: int) -> int:
	session = Session.new(Run.new(seed_value, run_rules))
	session.speed = speed
	session.on_ticks = func(before: int, after: int) -> void:
		_report_events(session.take_events())
		_report_progress(before, after)
	_report_events(session.take_events())
	for _index in range(COMMAND_LIMIT):
		if session.phase() in ["VICTORY", "FAILURE"]:
			print(JSON.stringify({"ok": true, "run": _summary(session.run)}))
			return 0
		var command := Strategy.next(session.inspect())
		if log_level in ["verbose", "trace"] and command.get("op") != "step_ticks":
			_observer_line("command", {"command": JSON.stringify(command)})
		var error: String
		if command.get("op") == "step_ticks":
			error = session.play_ticks(command)
		else:
			error = session.submit(command).error
		if not error.is_empty():
			return _fatal(error)
		_report_events(session.take_events())
	return _fatal("command_limit")


func _fast(seed_value: int, strategy: String, profiling: bool) -> Dictionary:
	var fast := Session.new(Run.new(seed_value, run_rules))
	fast.profile = profiling
	for _index in range(COMMAND_LIMIT):
		if fast.phase() in ["VICTORY", "FAILURE"]:
			return {"summary": _summary(fast.run), "timings": fast.timings}
		var command := (
			_idle(fast.phase()) if strategy == "idle" else Strategy.next(fast.inspect(), strategy)
		)
		var error: String = fast.submit(command).error
		if not error.is_empty():
			return {"error": error, "seed": seed_value, "command": command, "phase": fast.phase()}
		fast.take_events()
	return {"error": "command_limit", "seed": seed_value}


func _idle(phase: String) -> Dictionary:
	match phase:
		"CONCLAVE":
			return {"op": "start_wave"}
		"FLOOR_CHOICE":
			return {"op": "choose_floor", "index": 0}
		"COMBAT":
			return {"op": "step_ticks", "count": 2000}
		_:
			return {}


func _summary(run: Run) -> Dictionary:
	var kills := 0
	var leaks := 0
	var lowest_comfort := run.s.comfort
	var history: Array = []
	for wave in run.s.history:
		kills += wave.kills
		leaks += wave.leaks
		lowest_comfort = mini(lowest_comfort, wave.comfort)
		history.append(wave.to_dict())
	var summary := {
		"seed": run.s.seed,
		"outcome": run.s.phase,
		"waves": run.s.history.size(),
		"floors": run.s.floors.size(),
		"ticks": run.s.tick,
		"game_seconds": run.s.tick / float(TICKS_PER_SECOND),
		"comfort": run.s.comfort,
		"lowest_wave_end_comfort": lowest_comfort,
		"kills": kills,
		"leaks": leaks,
		"fish": run.s.fish,
		"kittens": run.s.kittens.size(),
		"production": run.s.achievements.to_dict(),
		"inventory": run.s.inventory.duplicate(),
		"history": history,
		"hash": run.state_hash(),
	}
	if not run.replay_verified:
		summary.replay_verified = false
	if not run.ruleset.label.is_empty():
		summary.mode = run.ruleset.label
		summary.total_waves = run.s.final_wave
	if run.ruleset.prestige:
		summary.prestige_generation = run.s.prestige_generation
	return summary


func _batch(seed_value: int, runs: int, strategy: String, profiling: bool) -> int:
	var results: Array = []
	var timings := PackedInt64Array()
	var wins := 0
	var start := Time.get_ticks_msec()
	for index in range(runs):
		var result := _fast(seed_value + index, strategy, profiling)
		if result.has("error"):
			printerr(JSON.stringify(result))
			return 1
		results.append(result.summary)
		if result.summary.outcome == "VICTORY":
			wins += 1
		if profiling:
			var run_timings: PackedInt64Array = result.timings
			timings.append_array(run_timings)
	var report := {
		"ok": true,
		"strategy": strategy,
		"wins": wins,
		"losses": runs - wins,
		"wall_milliseconds": Time.get_ticks_msec() - start,
		"runs": results
	}
	if profiling:
		timings.sort()
		var fixture := Benchmark.run()
		report.fixture = fixture
		report.ok = fixture.ok
		report.tick_usec = {
			"p50": _percentile(timings, 50),
			"p95": _percentile(timings, 95),
			"p99": _percentile(timings, 99),
			"max": timings[-1]
		}
	print(JSON.stringify(report))
	return 0 if report.ok else 1


func _percentile(timings: PackedInt64Array, percentile: int) -> int:
	@warning_ignore("integer_division")
	return timings[(timings.size() * percentile + 99) / 100 - 1]
