extends RefCounted
## One player's session with a run: the run, its save slot, the clock, speed and pause.
##
## Adapters (the JSONL CLI in tools/play.gd, or a Godot scene) own input and output
## only. They send commands through submit(), drive real-time combat with advance(),
## and render what take_events() returns. Everything here sits outside the
## simulation: no session setting changes an outcome, and pausing writes nothing to
## the run's journal.
##
## Reading: view() is the live typed state and last_combat() the wave that ended
## last. Both are shared, not copied, so callers must never change them. inspect()
## is the redacted JSON view that players and agents see.

const Session = preload("res://game/session.gd")
const Run = preload("res://sim/run.gd")
const Records = preload("res://game/records.gd")
const Event = preload("res://sim/event.gd")
const RunState = preload("res://sim/state/run_state.gd")
const CombatState = preload("res://sim/state/combat_state.gd")
const SessionMeasurements = preload("res://game/session_measurements.gd")
const Guide = preload("res://game/guide.gd")

const TICKS_PER_SECOND := 20
const SPEEDS := [1, 2, 4]
const MIN_SEED := -2_147_483_648
const MAX_SEED := 2_147_483_647
## The most wall-clock time advance() makes up for after the process stalls.
const CATCH_UP_USEC := 200_000
## How long advance() waits after a failed checkpoint before it tries again.
const RETRY_USEC := 1_000_000
## Ticks per paced chunk at 1x; play_ticks scales it with speed.
const PACE_CHUNK := 4
## How many of the latest events (fine-grained render events left out) recent_events() keeps.
const RECENT_LIMIT := 12
const DEFAULT_CHECKPOINT := "res://.cat-tower/checkpoint.json"
const ENDURANCE_CHECKPOINT := "res://.cat-tower/checkpoint-endurance.json"
const V1_CHECKPOINT := "res://.cat-tower/checkpoint-v1.json"

## The current run. Read it freely; change it only through submit().
var run: Run
## The rules new_run starts. A loaded save keeps its own.
var rules: String
## The absolute save slot. Empty keeps the session in memory.
var checkpoint_path := ""
var speed := 1
## True when advance() drives combat, as in live play. Manual ticks are refused then.
var live := false
## Wall-clock measurements, when enabled.
var measurements: SessionMeasurements = null
## A warning from the last load, such as a save made with other definitions.
## Adapters show it once and clear it.
var warning := ""
## The error of the last advance(), such as a failed checkpoint, or empty.
var last_error := ""
## Called as on_ticks.call(start_tick, end_tick) after each paced chunk of play_ticks.
var on_ticks := Callable()
## While true, step_ticks runs one tick at a time and records each one's wall time
## in timings, in microseconds. The outcome is the same.
var profile := false
var timings := PackedInt64Array()

var _paused := false
var _events: Array[Event] = []
var _recent: Array[Event] = []
var _saved_snapshot := -1
var _save_due := false
var _owed_usec := 0
var _restart_clock := true


func _init(game: Run, path: String = "", rules_id: String = "") -> void:
	run = game
	checkpoint_path = path
	rules = game.rules if rules_id.is_empty() else rules_id
	_saved_snapshot = game.snapshot_serial


## The save slot a ruleset uses when the player names none, as a res:// path.
static func default_checkpoint(rules_id: String) -> String:
	match rules_id:
		Run.ENDURANCE_RULES:
			return ENDURANCE_CHECKPOINT
		Run.V1_RULES:
			return V1_CHECKPOINT
	return DEFAULT_CHECKPOINT


## Where `export_replay` writes: a request names a file under this folder, never elsewhere.
## CAT_TOWER_REPLAYS (set by the operator, not by a request) moves it.
const REPLAY_DIR := "session-progress/replays"


## The folder replays are written to, as a path `absolute` resolves.
static func replay_dir() -> String:
	var configured := OS.get_environment("CAT_TOWER_REPLAYS")
	return REPLAY_DIR if configured.is_empty() else configured


## Whether a request path names a file below the replay folder: relative, without a
## drive or scheme prefix, a `..` segment or a trailing slash.
static func safe_replay_name(name: String) -> bool:
	if name.is_empty() or name.contains("://") or name.contains(":"):
		return false
	if name.begins_with("/") or name.begins_with("\\") or name.begins_with("~"):
		return false
	if name.ends_with("/") or name.ends_with("\\"):
		return false
	for part: String in name.replace("\\", "/").split("/"):
		if part == "..":
			return false
	return true


## Resolves a path the way the CLI always has: res:// and user:// paths, absolute
## paths, and anything else relative to the project.
static func absolute(path: String) -> String:
	var expanded := ProjectSettings.globalize_path(path)
	if expanded.is_absolute_path():
		return expanded.simplify_path()
	return ProjectSettings.globalize_path("res://".path_join(expanded)).simplify_path()


## Opens the run in a save slot, or starts one from the seed and saves it at once.
## Returns {"session": Session or null, "error": code}. A loaded session's warning
## says whether the save came from other definitions.
static func open(path: String, seed_value: int, rules_id: String) -> Dictionary:
	if FileAccess.file_exists(path):
		var opened := Records.open(path)
		var opened_game: Run = opened.game
		var opened_error: String = opened.error
		if opened_game == null:
			return {"session": null, "error": opened_error}
		var loaded := Session.new(opened_game, path, rules_id)
		var opened_warning: String = opened.warning
		loaded.warning = opened_warning
		return {"session": loaded, "error": ""}
	var session := Session.new(Run.new(seed_value, rules_id), path, rules_id)
	session._save_due = true
	var error := session.checkpoint()
	return {"session": null if not error.is_empty() else session, "error": error}


## The phase clients see: the run's, or PAUSED while the session is paused.
func phase() -> String:
	return "PAUSED" if is_paused() else run.s.phase


## Records made before pause left the journal can restore into the PAUSED sim phase.
func is_paused() -> bool:
	return _paused or run.s.phase == "PAUSED"


func view() -> RunState:
	return run.view()


func last_combat() -> CombatState:
	return run.last_combat


func state_hash() -> String:
	return run.state_hash()


func upgrade_quotes() -> Array:
	return run.upgrade_quotes()


## The redacted player view, with the session's phase.
func inspect(debug: bool = false) -> Dictionary:
	var out := run.inspect(debug)
	out.phase = phase()
	Guide.annotate(out, run)
	return out


## The commands that work now, with their arguments, and the concept notes (the help op).
func help() -> Dictionary:
	return Guide.help(run, phase(), live)


## The commands the run would accept now, plus the session's pause or resume. compact
## folds per-cell families into one entry each (see Run.actions).
func actions(compact: bool = false, focus := -1) -> Array:
	if is_paused():
		return [{"op": "resume"}]
	var result := run.actions(compact, focus)
	if run.s.phase == "COMBAT":
		var at := result.size()
		for index in range(result.size()):
			var action: Dictionary = result[index]
			if action.op == "step_ticks":
				at = index
				break
		result.insert(at, {"op": "pause"})
		if live:
			result = result.filter(
				func(action: Dictionary) -> bool: return action.op != "step_ticks"
			)
	return result


## Events raised since the last call, oldest first, each stamped with its tick and phase.
func take_events() -> Array[Event]:
	_collect()
	var taken := _events
	_events = []
	for event in taken:
		if not event.is_detail():
			_recent.append(event)
	if _recent.size() > RECENT_LIMIT:
		_recent = _recent.slice(_recent.size() - RECENT_LIMIT)
	return taken


## The latest RECENT_LIMIT events handed out by take_events(), oldest first. Presentation
## only: it is not state, and a new run or a load starts it afresh.
func recent_events() -> Array[Event]:
	return _recent.duplicate()


## Applies one command and returns {"error": code or "", "result": Variant,
## "details": Dictionary, "applied": bool}. applied is true once the command took
## effect, even when the checkpoint after it failed. Session commands (set_speed,
## pause, resume, save, load, new_run, export_replay, play_ticks) go here too.
func submit(command: Dictionary) -> Dictionary:
	var previous_run := run
	var previous_phase := phase()
	var outcome := _submit(command)
	# Say where a command works, or what an unknown one may have meant.
	var details: Dictionary = outcome.details
	if details.is_empty():
		if outcome.error == "wrong_phase":
			outcome.details = Guide.wrong_phase_details(command, previous_phase, run)
		elif outcome.error == "unknown_command":
			outcome.details = Guide.unknown_command_details(command)
	if run != previous_run or phase() != previous_phase:
		_restart_clock = true
	return outcome


func _submit(c: Dictionary) -> Dictionary:
	var op: Variant = c.get("op")
	match op:
		"set_speed":
			if not Run.integer(c, "speed", 1, 4):
				return _result("invalid_speed")
			var requested_speed: int = c.speed
			if requested_speed not in SPEEDS:
				return _result("invalid_speed")
			speed = requested_speed
			_restart_clock = true
			return _result("", {"speed": speed, "ticks_per_second": TICKS_PER_SECOND * speed})
		"save":
			if phase() in ["COMBAT", "PAUSED"]:
				return _result("wrong_phase")
			var saved_error := _write_checkpoint()
			return _result(saved_error, _position() if saved_error.is_empty() else null)
		"load":
			var opened := Records.open(checkpoint_path)
			var opened_game: Run = opened.game
			var opened_error: String = opened.error
			if opened_game == null:
				return _result(opened_error)
			_replace(opened_game)
			var opened_warning: String = opened.warning
			warning = opened_warning
			return _result("", _position())
		"new_run":
			if not Run.integer(c, "seed", MIN_SEED, MAX_SEED):
				return _result("invalid_seed")
			var new_seed: int = c.seed
			var next_run := Run.new(new_seed, rules)
			if not checkpoint_path.is_empty():
				var error := Records.write(checkpoint_path, next_run.record())
				if not error.is_empty():
					return _result(error)
			_replace(next_run)
			return _result("", _position())
		"export_replay":
			var path_value: Variant = c.get("path")
			if not path_value is String:
				return _result("invalid_replay_path")
			var path: String = path_value
			if path.is_empty():
				return _result("invalid_replay_path")
			if not safe_replay_name(path):
				return _result("replay_path_unsafe")
			var target := absolute(replay_dir().path_join(path))
			if target == checkpoint_path:
				return _result("checkpoint_path_reserved")
			var written := Records.write(target, run.record())
			return _result(
				written, {"path": path, "tick": run.s.tick} if written.is_empty() else null
			)
	if live and op in ["play_ticks", "step_ticks"]:
		return _result("manual_ticks_unavailable")
	var error := checkpoint()
	if not error.is_empty():
		return _result(error)
	if not op is String:
		return _result("invalid_operation")
	var feedback := {}
	if op == "pause":
		error = _pause()
		feedback.result = _position()
	elif op == "resume":
		error = _resume()
		feedback.result = _position()
	elif is_paused():
		error = "wrong_phase"
	elif op == "play_ticks":
		var start_tick := run.s.tick
		error = play_ticks(c)
		if error.is_empty():
			var played: int = c.count
			feedback.result = run.step_result(start_tick, played)
	elif op == "step_ticks" and profile:
		var profiled_from := run.s.tick
		error = _profiled_step(c)
		if error.is_empty():
			var profiled: int = c.count
			feedback.result = run.step_result(profiled_from, profiled)
	else:
		var command := c
		if op == "upgrade":
			# Upgrade quotes are reply decoration, not part of the command.
			command = c.duplicate()
			command.erase("quote")
		error = run.apply(command, false, feedback)
	if not error.is_empty():
		var error_details: Dictionary = feedback.get("details", {})
		return _result(error, null, false, error_details)
	if op == "human_prestige":
		_reset_measurements()
	else:
		_observe_phase()
	# Save each accepted Conclave edit before acknowledging it.
	if run.s.phase == "CONCLAVE":
		_save_due = true
	return _result(checkpoint(), feedback.get("result"), true)


static func _result(
	error: String = "", result: Variant = null, applied: bool = false, details: Dictionary = {}
) -> Dictionary:
	return {"error": error, "result": result, "applied": applied, "details": details}


## Where the run stands: the tick, the phase, the wave and the seed.
func _position() -> Dictionary:
	return {"tick": run.s.tick, "phase": phase(), "wave": run.s.wave, "seed": run.s.seed}


func _pause() -> String:
	if is_paused() or run.s.phase != "COMBAT":
		return "wrong_phase"
	_paused = true
	_session_event("phase", {"phase": "PAUSED"})
	return ""


func _resume() -> String:
	if not is_paused():
		return "wrong_phase"
	if run.s.phase == "PAUSED":
		# A legacy pause row put the sim itself in PAUSED. Leave it the same way,
		# so the journal stays a record the old rules replay.
		return run.apply({"op": "resume"}, true)
	_paused = false
	_session_event("phase", {"phase": "COMBAT"})
	return ""


func _session_event(code: String, fields: Dictionary) -> void:
	_collect()
	var event := Event.new(code, fields)
	event.tick = run.s.tick
	event.phase = phase()
	_events.append(event)


func _collect() -> void:
	if not run.events.is_empty():
		_events.append_array(run.events)
		run.events.clear()


func _replace(game: Run) -> void:
	_collect()
	_events.clear()
	_recent.clear()
	run = game
	_paused = false
	_save_due = false
	_saved_snapshot = run.snapshot_serial
	_reset_measurements()


## Advances real-time combat by wall-clock time, at the session speed, and returns
## the events it raised. Stalls longer than CATCH_UP_USEC are not made up. The clock
## restarts whenever combat starts, resumes, or the speed or run changes, so the
## first call after that only starts it. Outside combat and while paused it does nothing.
## Grouping ticks this way never changes an outcome.
func advance(delta_usec: int) -> Array[Event]:
	last_error = ""
	if run.s.phase != "COMBAT" or is_paused():
		_restart_clock = true
		return take_events()
	if _restart_clock:
		_restart_clock = false
		_owed_usec = 0
		return take_events()
	@warning_ignore("integer_division")
	var interval: int = 1_000_000 / (TICKS_PER_SECOND * speed)
	_owed_usec = mini(_owed_usec + delta_usec, CATCH_UP_USEC)
	if _owed_usec < interval:
		return take_events()
	# The prepared wave is saved at its first tick.
	var error := checkpoint()
	if not error.is_empty():
		last_error = error
		_owed_usec = interval - RETRY_USEC
		return take_events()
	@warning_ignore("integer_division")
	var count: int = _owed_usec / interval
	_owed_usec -= count * interval
	error = run.apply({"op": "step_ticks", "count": count})
	_observe_phase()
	if error.is_empty():
		error = checkpoint()
	last_error = error
	return take_events()


## Runs count ticks of combat at the session speed, sleeping between chunks to keep
## wall-clock pace. Stops early at the end of the wave.
func play_ticks(c: Dictionary) -> String:
	if run.s.phase != "COMBAT" or is_paused():
		return "wrong_phase"
	if not Run.integer(c, "count", 1, Run.STEP_LIMIT):
		return "invalid_count"
	var left: int = c.count
	var deadline := Time.get_ticks_usec()
	while left > 0 and run.s.phase == "COMBAT":
		var start_tick := run.s.tick
		var error := run.apply({"op": "step_ticks", "count": mini(left, speed * PACE_CHUNK)})
		if not error.is_empty():
			return error
		var advanced := run.s.tick - start_tick
		@warning_ignore("integer_division")
		deadline += advanced * 1_000_000 / (TICKS_PER_SECOND * speed)
		var delay := deadline - Time.get_ticks_usec()
		if delay > 0:
			OS.delay_usec(delay)
		if on_ticks.is_valid():
			on_ticks.call(start_tick, run.s.tick)
		left -= advanced
	return ""


func _profiled_step(c: Dictionary) -> String:
	if run.s.phase != "COMBAT":
		return "wrong_phase"
	if not Run.integer(c, "count", 1, Run.STEP_LIMIT):
		return "invalid_count"
	var tick_count: int = c.count
	for _tick in range(tick_count):
		var before := Time.get_ticks_usec()
		var error := run.apply({"op": "step_ticks", "count": 1})
		timings.append(Time.get_ticks_usec() - before)
		if not error.is_empty():
			return error
		if run.s.phase != "COMBAT":
			break
	return ""


func checkpoint_due() -> bool:
	return _save_due or run.snapshot_serial != _saved_snapshot


## Saves the run when a boundary or an accepted Conclave edit made it due.
func checkpoint() -> String:
	if checkpoint_path.is_empty() or not checkpoint_due():
		return ""
	return _write_checkpoint()


func _write_checkpoint() -> String:
	var error := Records.write(checkpoint_path, run.record())
	if error.is_empty():
		_save_due = false
		_saved_snapshot = run.snapshot_serial
	return error


func enable_measurements() -> void:
	measurements = SessionMeasurements.new(phase(), Time.get_ticks_msec())


func _reset_measurements() -> void:
	if measurements != null:
		enable_measurements()


func _observe_phase() -> void:
	if measurements != null:
		measurements.observe_phase(phase(), Time.get_ticks_msec())
