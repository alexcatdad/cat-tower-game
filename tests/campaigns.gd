extends RefCounted
## Scripted games that several suites read, played once per process and shared.
## A campaign is read-only: copy its records with Records.reconstruct to keep playing.

const Run = preload("res://sim/run.gd")
const Strategy = preload("res://tools/strategy.gd")

const LIMIT := 4_000
## The V1 campaign holds the fourth offer from the start, so prestige can watch it lapse.
const HOLD_FOURTH_OFFER := [{"op": "reserve", "index": 3}]

static var _played := {}


## Applies the opening commands to a fresh tower, then plays the balanced strategy to
## VICTORY or FAILURE, and returns
##   game: the finished Run, with every event it emitted still in game.events,
##   commands: each accepted command, in order, the opening included,
##   boss: for each command, whether it was issued during a Chonkinator or Vacuum wave,
##   event_ends: for each command, game.events.size() after it,
##   combat_records: wave -> the record() taken when that wave's combat began,
##   error: why play stopped early, or "" once it reached a terminal phase.
static func balanced(rules: String, seed_value: int, opening: Array = []) -> Dictionary:
	var key := JSON.stringify([rules, seed_value, opening])
	if not _played.has(key):
		_played[key] = _play(Run.new(seed_value, rules), opening)
	return _played[key]


static func _play(game: Run, opening: Array) -> Dictionary:
	var commands: Array = []
	var boss_flags: Array = []
	var event_ends: Array = []
	var combat_records := {}
	var played := {
		"game": game,
		"commands": commands,
		"boss": boss_flags,
		"event_ends": event_ends,
		"combat_records": combat_records,
		"error": "",
	}
	for index in range(LIMIT):
		if game.s.phase in ["VICTORY", "FAILURE"]:
			return played
		if game.s.phase == "COMBAT" and not combat_records.has(game.s.wave):
			combat_records[game.s.wave] = game.record()
		var boss := game.s.is_chonkinator() or game.s.is_vacuum()
		var command: Dictionary = (
			opening[index] if index < opening.size() else Strategy.next(game.inspect())
		)
		var error := game.apply(command)
		if not error.is_empty():
			played.error = "Rejected strategy command %s, %s" % [command, error]
			return played
		commands.append(command)
		boss_flags.append(boss)
		event_ends.append(game.events.size())
	if game.s.phase not in ["VICTORY", "FAILURE"]:
		played.error = "Strategy exceeded its command bound"
	return played


## The events emitted by the commands issued during boss waves.
static func boss_events(played: Dictionary) -> Array:
	var events: Array = []
	var start := 0
	var game: Run = played.game
	var commands: Array = played.commands
	var boss_flags: Array = played.boss
	var event_ends: Array = played.event_ends
	for index in range(commands.size()):
		var event_end: int = event_ends[index]
		if boss_flags[index]:
			events.append_array(game.events.slice(start, event_end))
		start = event_end
	return events
