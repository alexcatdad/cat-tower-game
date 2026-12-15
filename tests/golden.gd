extends RefCounted
## Golden determinism tests: digests pinned from recorded runs. They gate.
##
## A golden digest changes whenever anything its run touches changes: rules, definitions,
## the scripted player (tools/strategy.gd) or the RNG. That is deliberate. It catches
## nondeterminism and unintended drift in campaigns whose saves must keep replaying.
## When a change is meant to move one, regenerate it on purpose: run `just test`, copy the
## digest from the failure message, and say why in the commit.
##
## Rule assertions belong in the rule suites (tests/*.gd), and outcome expectations for
## the scripted players in the balance report (tools/profiles/balance.json).
## tests/random.gd holds the golden vectors for the RNG itself.

const Run = preload("res://sim/run.gd")
const Records = preload("res://game/records.gd")
const Strategy = preload("res://tools/strategy.gd")

# The legacy (v0.1) campaign, seed 42, balanced player. Pinned under RNG revision 2;
# the v0.1 digest before it was db25f18f12f8…e03c. Moved on purpose when wave history rows
# started to record how the wave's boss stood as it ended (WaveRecord.boss). Moved again
# (52ce5feb…cbb7b) when automatic crewing stopped posting kittens on dormant floors and
# choose_floor began releasing the automatic crews of older floors.
const LEGACY_SEED_42 := "ea0d39a89165b4adc41a4af2888a0aebaf876f42914fbe7f4935a0d4df7479b4"
const COMMAND_LIMIT := 600

static var failures: Array = []


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("Golden: " + message)


static func run() -> Array:
	failures = []
	legacy_campaign()
	return failures


static func legacy_campaign() -> void:
	var game := Run.new(42, Run.LEGACY_RULES)
	for _index in range(COMMAND_LIMIT):
		if game.s.phase in ["VICTORY", "FAILURE"]:
			break
		var command := Strategy.next(game.inspect())
		var error := game.apply(command)
		if not error.is_empty():
			check(false, "the legacy campaign rejected %s: %s" % [command, error])
			return
	var record := game.record()
	var record_hash: String = record.hash
	check(
		record_hash == LEGACY_SEED_42,
		"legacy seed 42 must match its pinned run digest; it is now %s" % record_hash
	)
	var restored := Records.reconstruct(JSON.parse_string(JSON.stringify(record)))
	var restored_rules: String = restored.record().rules if restored != null else ""
	check(
		(
			restored != null
			and restored_rules == Run.LEGACY_RULES
			and restored.state_hash() == game.state_hash()
		),
		"legacy records must replay and retain their original rules"
	)
