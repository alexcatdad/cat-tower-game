extends RefCounted
## Power stacking: using power while it runs adds a stack of its damage, up to max_stacks.

const Run = preload("res://sim/run.gd")
const RunState = preload("res://sim/state/run_state.gd")
const Modifiers = preload("res://sim/modifiers.gd")
const EconomyData = preload("res://definitions/economy.gd")
const CombatData = preload("res://definitions/combat.gd")
const Scenario = preload("res://tests/scenario.gd")
const Event = preload("res://sim/event.gd")
const Events = preload("res://tests/events.gd")

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Stacking: " + message)


static func run() -> Array:
	failures = []
	stacks_to_the_maximum()
	legacy_extends()
	saves_keep_stacks()
	buff_ends_together()
	buff_at_wave_end()
	return failures


static func _fighting(rules: String) -> Run:
	var game := Scenario.at_wave(3, rules)
	game.s.consumables.power = 6
	game = Scenario.reseat(game)
	game.apply({"op": "start_wave"})
	return game


static func _damage(game: Run) -> int:
	return Modifiers.resolve("damage", 10, game.s.modifiers, game.s.tick) - 10


static func stacks_to_the_maximum() -> void:
	var game := _fighting(Run.V1_RULES)
	var extra := CombatData.POWER_EXTRA_DAMAGE
	var most: int = EconomyData.CONSUMABLES.power.max_stacks
	var duration: int = EconomyData.BUFF_DURATION.power
	check(most == 3, "power stacks three times")
	for stack in range(1, most + 1):
		game.apply({"op": "step_ticks", "count": 7})
		var feedback := {}
		check(
			game.apply({"op": "use", "kind": "power"}, false, feedback).is_empty(), "use %d" % stack
		)
		check(
			_damage(game) == extra * stack, "stack %d adds %d: %d" % [stack, extra, _damage(game)]
		)
		check(
			game.s.buff_until("power") == game.s.tick + duration,
			"each use restarts the full duration"
		)
		var result: Dictionary = feedback.get("result", {})
		check(result.get("stacks") == stack, "the reply names the stacks: %s" % [result])
		var stacked: Array = Events.of(game.events, "buff_stacked")
		var last: Event = stacked.back()
		check(
			last.fields.stacks == stack and last.fields.damage == extra * stack,
			"buff_stacked carries the stacks: %s" % [last.fields]
		)
		check(Events.schema_errors(game.events).is_empty(), "events match their schema")
	# At the maximum a use only restarts the duration.
	game.apply({"op": "step_ticks", "count": 50})
	check(game.apply({"op": "use", "kind": "power"}).is_empty(), "a use at the maximum works")
	check(_damage(game) == extra * most, "still %d stacks" % most)
	check(game.s.buff_until("power") == game.s.tick + duration, "the duration restarted")
	check(game.s.consumables.power == 6 - most - 1, "every use spends one")


static func legacy_extends() -> void:
	var game := _fighting(Run.LEGACY_RULES)
	game.apply({"op": "use", "kind": "power"})
	var first_end: int = game.s.buff_until("power")
	game.apply({"op": "use", "kind": "power"})
	var duration: int = EconomyData.BUFF_DURATION.power
	check(_damage(game) == CombatData.POWER_EXTRA_DAMAGE, "v0.1 power never stacks")
	check(game.s.buff_until("power") == first_end + duration, "v0.1 power extends the time")
	check(Events.of(game.events, "buff_stacked").is_empty(), "v0.1 emits no buff_stacked")
	check(not game.s.to_dict().has("buff_stacks"), "v0.1 saves carry no stacks")


static func saves_keep_stacks() -> void:
	var game := _fighting(Run.V1_RULES)
	for _use in range(2):
		game.apply({"op": "use", "kind": "power"})
	var saved := game.s.to_dict()
	check(
		saved.get("buff_stacks") == {"power": 2},
		"the save names the stacks: %s" % [saved.get("buff_stacks")]
	)
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(saved))
	var loaded := RunState.from_dict(parsed, game.ruleset)
	check(
		(
			Modifiers.resolve("damage", 10, loaded.modifiers, loaded.tick)
			== 10 + 2 * CombatData.POWER_EXTRA_DAMAGE
		),
		"a loaded run has the stacks"
	)
	# A save from before stacking restores one stack.
	saved.erase("buff_stacks")
	var old := RunState.from_dict(saved, game.ruleset)
	check(
		(
			Modifiers.resolve("damage", 10, old.modifiers, old.tick)
			== 10 + CombatData.POWER_EXTRA_DAMAGE
		),
		"an older save loads as one stack"
	)


static func buff_ends_together() -> void:
	var game := _fighting(Run.V1_RULES)
	for _use in range(3):
		game.apply({"op": "use", "kind": "power"})
	var duration: int = EconomyData.BUFF_DURATION.power
	game.apply({"op": "step_ticks", "count": duration - 1})
	check(game.s.phase == "COMBAT" and _damage(game) > 0, "the stacks hold until the end tick")
	game.apply({"op": "step_ticks", "count": 2})
	check(_damage(game) == 0, "every stack ends together")
	check(Events.of(game.events, "buff_ended").size() == 1, "one buff_ended")
	# A use after the end starts again from one stack.
	game.apply({"op": "use", "kind": "power"})
	check(_damage(game) == CombatData.POWER_EXTRA_DAMAGE, "a new use starts at one stack")


## A buff still running when the wave is cleared keeps its remaining ticks. The build phase runs
## no ticks, so the next wave starts with the same buff and stacks, and they end on the tick they
## would have ended on.
static func buff_at_wave_end() -> void:
	for rules: String in [Run.V1_RULES, Run.LEGACY_RULES]:
		var game := _fighting(rules)
		for _use in range(2):
			game.apply({"op": "use", "kind": "power"})
		var until: int = game.s.buff_until("power")
		var buffed := _damage(game)
		check(buffed > 0, "%s: the buff is running" % rules)
		# Nothing is left to fight: the next tick clears the wave with the buff still running.
		game.s.combat.next = game.s.combat.schedule.size()
		game.s.combat.enemies.clear()
		game.apply({"op": "step_ticks", "count": 1})
		check(game.s.phase == "CONCLAVE", "%s: the wave is cleared (%s)" % [rules, game.s.phase])
		var left: int = until - game.s.tick
		check(left > 0, "%s: the buff outlives the wave (%d ticks left)" % [rules, left])
		check(game.s.buff_until("power") == until, "%s: clearing keeps the end tick" % rules)
		game.apply({"op": "start_wave"})
		check(game.s.phase == "COMBAT", "%s: the next wave starts" % rules)
		check(_damage(game) == buffed, "%s: the next wave starts with the same buff" % rules)
		game.apply({"op": "step_ticks", "count": left + 1})
		if game.s.phase == "COMBAT":
			check(_damage(game) == 0, "%s: the carried buff ends on its tick" % rules)
