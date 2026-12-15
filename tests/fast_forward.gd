extends RefCounted
## Quiet-tick fast-forward (Combat.fast_forward) against plain stepping: the same campaigns
## played both ways must agree on every event (code, tick, phase and fields) and on the
## state, including with odd step sizes that split quiet spans. `just sweep --repeat`
## (and `just scale-test`) runs the same comparison over many seeds.

const Run = preload("res://sim/run.gd")
const Combat = preload("res://sim/combat.gd")
const Strategy = preload("res://tools/strategy.gd")
const Random = preload("res://sim/random.gd")
const Event = preload("res://sim/event.gd")
const Campaigns = preload("res://tests/campaigns.gd")

const LIMIT := 4_000

static var failures: Array = []


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("Fast forward: " + message)


static func run() -> Array:
	failures = []
	# The balanced games other suites share (bosses, buffs, specialists, splits), played with
	# fast-forward, replayed by stepping every tick.
	replay_plain(Run.RULES, [])
	replay_plain(Run.V1_RULES, Campaigns.HOLD_FOURTH_OFFER)
	# Defenders that hold, lure and slow, with uneven step sizes, through the first waves.
	compare(Run.RULES, 3, "defense", 37, 6)
	# Leaks, settling and thieves: nobody defends.
	compare(Run.RULES, 4, "idle", 0)
	return failures


## Replays a shared balanced campaign (tests/campaigns.gd, seed 42) with plain stepping:
## every command's events and the final state must match.
static func replay_plain(rules: String, opening: Array) -> void:
	var played := Campaigns.balanced(rules, 42, opening)
	var fast: Run = played.game
	var played_error: String = played.error
	var played_commands: Array = played.commands
	var played_event_ends: Array = played.event_ends
	check(played_error.is_empty(), "%s: %s" % [rules, played_error])
	Combat.fast_forward_enabled = false
	var plain := Run.new(42, rules)
	var start := 0
	for index in range(played_commands.size()):
		var played_command: Dictionary = played_commands[index]
		var error := plain.apply(played_command)
		var end: int = played_event_ends[index]
		if not error.is_empty() or plain.events.size() != end:
			check(
				false,
				(
					"%s: command %d gave %d events, fast-forward %d %s"
					% [rules, index, plain.events.size(), end, error]
				)
			)
			break
		for at in range(start, end):
			if _digest(plain.events[at]) != _digest(fast.events[at]):
				check(
					false,
					(
						"%s: event %d is %s plain, %s fast-forward"
						% [rules, at, _digest(plain.events[at]), _digest(fast.events[at])]
					)
				)
				Combat.fast_forward_enabled = true
				return
		start = end
	Combat.fast_forward_enabled = true
	check(plain.state_hash() == fast.state_hash(), "%s: final state differs" % rules)


## Plays one campaign with fast-forward on and off, comparing the state after every command
## and every event. split > 0 replaces each step_ticks count with seeded sizes from 1 to
## split, so quiet spans are cut at arbitrary ticks. waves > 0 stops after that wave.
static func compare(
	rules: String, seed_value: int, strategy: String, split: int, waves: int = 0
) -> void:
	var label := "%s seed %d %s" % [rules, seed_value, strategy]
	var fast := _play(rules, seed_value, strategy, split, true, waves)
	var plain := _play(rules, seed_value, strategy, split, false, waves)
	var fast_error: String = fast.error
	var plain_error: String = plain.error
	var fast_hashes: Array = fast.hashes
	var plain_hashes: Array = plain.hashes
	var fast_phase: String = fast.phase
	check(
		fast_error.is_empty() and plain_error.is_empty(),
		"%s: %s %s" % [label, fast_error, plain_error]
	)
	check(
		fast_hashes.size() == plain_hashes.size(),
		"%s: %d commands, plain %d" % [label, fast_hashes.size(), plain_hashes.size()]
	)
	for index in range(mini(fast_hashes.size(), plain_hashes.size())):
		if fast_hashes[index] != plain_hashes[index]:
			check(false, "%s: state differs after command %d" % [label, index])
			break
	var events: Array = fast.events
	var expected: Array = plain.events
	check(
		events.size() == expected.size(),
		"%s: %d events, plain %d" % [label, events.size(), expected.size()]
	)
	for index in range(mini(events.size(), expected.size())):
		if events[index] != expected[index]:
			check(
				false,
				"%s: event %d is %s, plain %s" % [label, index, events[index], expected[index]]
			)
			break
	check(waves > 0 or fast_phase in ["VICTORY", "FAILURE"], "%s ended in %s" % [label, fast_phase])


static func _play(
	rules: String, seed_value: int, strategy: String, split: int, fast: bool, waves: int
) -> Dictionary:
	Combat.fast_forward_enabled = fast
	var game := Run.new(seed_value, rules)
	var sizes := Random.sequence(seed_value, "fast_forward_test")
	var hashes: Array = []
	var digests: Array = []
	var played := {"hashes": hashes, "events": digests, "error": "", "phase": ""}
	for _index in range(LIMIT):
		if game.s.phase in ["VICTORY", "FAILURE"] or (waves > 0 and game.s.wave > waves):
			break
		var command: Dictionary
		if strategy == "idle":
			command = (
				{
					"CONCLAVE": {"op": "start_wave"},
					"FLOOR_CHOICE": {"op": "choose_floor", "index": 0},
					"COMBAT": {"op": "step_ticks", "count": 997}
				}
				. get(game.s.phase, {})
			)
		else:
			command = Strategy.next(game.inspect(), strategy)
		if split > 0 and command.get("op") == "step_ticks":
			command = {"op": "step_ticks", "count": 1 + sizes.below(split)}
		var error := game.apply(command)
		if not error.is_empty():
			played.error = "rejected %s: %s" % [command, error]
			break
		hashes.append(game.state_hash())
	for event: Event in game.events:
		digests.append(_digest(event))
	played.phase = game.s.phase
	Combat.fast_forward_enabled = true
	return played


static func _digest(event: Event) -> String:
	return JSON.stringify([event.code, event.tick, event.phase, event.fields], "", true)
