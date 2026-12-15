extends RefCounted
## The body of tools/sweep.gd, loaded after any definition overrides are mounted.

const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const Strategy = preload("res://tools/strategy.gd")
const Content = preload("res://definitions/content.gd")
const Rulesets = preload("res://definitions/rulesets.gd")
const TowerData = preload("res://definitions/tower.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Event = preload("res://sim/event.gd")
const Overrides = preload("res://tools/overrides.gd")
const Combat = preload("res://sim/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const WaveRecord = preload("res://sim/state/wave_record.gd")
const CombatState = preload("res://sim/state/combat_state.gd")
const BossState = preload("res://sim/state/boss_state.gd")

const MODES := {
	"standard": Rulesets.STANDARD,
	"endurance": Rulesets.ENDURANCE,
	"v1": Rulesets.V1,
	"legacy": Rulesets.LEGACY,
}
const COMMAND_LIMIT := 10_000
## The commands one run may take: COMMAND_LIMIT, or the profile's sweep.command_limit for a
## campaign too long for it (the 500-wave `high` profile).
static var command_limit := COMMAND_LIMIT
const IDLE := "idle"


static func sweep(options: Dictionary) -> Dictionary:
	var started := Time.get_ticks_msec()
	var profile: Dictionary = options.profile
	var profile_sweep: Dictionary = profile.get("sweep", {})
	command_limit = profile_sweep.get("command_limit", COMMAND_LIMIT)
	var errors: Array = []
	var definitions: Dictionary = profile.get("definitions", {})
	var mismatches := Overrides.readback(definitions, Content.tables())
	for label: String in mismatches:
		errors.append(
			{
				"check": "overrides",
				"error":
				"%s loaded as %s, not %s" % [label, mismatches[label][1], mismatches[label][0]]
			}
		)
	for problem in Content.validation_errors():
		errors.append({"check": "definitions", "error": problem})
	for mode: String in options.modes:
		if not MODES.has(mode):
			errors.append(
				{
					"check": "options",
					"error": "unknown mode %s (%s)" % [mode, ", ".join(MODES.keys())]
				}
			)
	for strategy: String in options.strategies:
		if strategy != IDLE and Strategy.profile(strategy).is_empty():
			errors.append({"check": "options", "error": "unknown strategy %s" % strategy})
	var seed_list: Array = options.seeds
	var report := {
		"ok": false,
		"profile": options.profile_path,
		"description": profile.get("description", ""),
		"content_hash": Content.content_hash(),
		"overridden_constants": definitions.size(),
		"seeds": seed_list.size(),
		"modes": options.modes,
		"strategies": options.strategies,
		"repeat": options.repeat
	}
	if not errors.is_empty():
		report.errors = errors
		return report
	var expectations: Array = profile.get("expect", [])
	var codes := {}
	var wants_start := false
	for expectation: Dictionary in expectations:
		for code: String in expectation.get("events", {}):
			codes[code] = true
		wants_start = wants_start or expectation.has("start")
	var runs: Array = []
	for mode: String in options.modes:
		for strategy: String in options.strategies:
			for seed_value: int in options.seeds:
				var ruleset: String = MODES[mode]
				var result := play(seed_value, ruleset, strategy, codes, wants_start)
				var summary: Dictionary = result.summary
				summary.mode = mode
				summary.strategy = strategy
				if result.has("error"):
					errors.append(
						{
							"mode": mode,
							"strategy": strategy,
							"seed": seed_value,
							"check": "play",
							"error": result.error
						}
					)
					continue
				var final_wave: int = result.final_wave
				for problem: String in invariants(summary, final_wave):
					errors.append(
						{
							"mode": mode,
							"strategy": strategy,
							"seed": seed_value,
							"check": "invariants",
							"error": problem
						}
					)
				if options.repeat:
					# The repeat steps every tick, so it also checks quiet-tick fast-forward.
					Combat.fast_forward_enabled = false
					var again := play(seed_value, ruleset, strategy, codes, wants_start)
					Combat.fast_forward_enabled = true
					var repeated: Dictionary = again.summary
					repeated.mode = mode
					repeated.strategy = strategy
					if repeated != summary:
						var changed: Array = summary.keys().filter(
							func(key: String) -> bool: return repeated.get(key) != summary[key]
						)
						errors.append(
							{
								"mode": mode,
								"strategy": strategy,
								"seed": seed_value,
								"check": "repeat",
								"error": "a repeated run differed in " + ", ".join(changed)
							}
						)
				runs.append(summary)
	var outcomes: Array = expectations.map(
		func(expectation: Dictionary) -> Dictionary: return judge(expectation, runs)
	)
	var met := outcomes.all(func(outcome: Dictionary) -> bool: return outcome.met)
	report.aggregate = aggregate(runs)
	if not outcomes.is_empty():
		report.expectations = outcomes
		report.expectations_met = met
	var without_history := func(summary: Dictionary) -> Dictionary:
		var compact := summary.duplicate()
		compact.erase("history")
		return compact
	report.runs = runs if options.history else runs.map(without_history)
	report.errors = errors
	report.ok = errors.is_empty() and (met or options.report)
	report.wall_milliseconds = Time.get_ticks_msec() - started
	return report


## One scripted campaign through the public session API, as `just simulate` plays it.
static func play(
	seed_value: int, rules: String, strategy: String, codes: Dictionary, wants_start: bool
) -> Dictionary:
	var session := Session.new(Run.new(seed_value, rules))
	var start := starting_state(session.run) if wants_start else {}
	var counts := {}
	for code: String in codes:
		counts[code] = 0
	var detail := {
		"overflow_units": 0,
		"overflow_fish": 0,
		"fish_spent": 0,
		"fish_refunded": 0,
		"scrap_spent": 0,
		"spent_by_op": {},
		"bosses": [],
	}
	var stamina: Array = []
	for _index in range(command_limit):
		for event: Event in session.take_events():
			if counts.has(event.code):
				counts[event.code] += 1
			_observe(event, session.run, detail, stamina)
		if session.phase() in ["VICTORY", "FAILURE"]:
			var summary := summarize(session.run)
			summary.merge(detail)
			if wants_start:
				summary.start = start
			if not codes.is_empty():
				summary.events = counts
			return {"summary": summary, "final_wave": session.run.s.last_wave()}
		var command := (
			idle(session.phase())
			if strategy == IDLE
			else Strategy.next(session.inspect(), strategy)
		)
		var fish_before: int = session.run.s.fish
		var scrap_before: int = session.run.s.stock.scrap
		var in_combat: bool = session.phase() == "COMBAT"
		var error: String = session.submit(command).error
		if not in_combat:
			_account(command, session.run, fish_before, scrap_before, detail)
		if not error.is_empty():
			return {
				"summary": {"seed": seed_value},
				"error": "rejected %s: %s in %s" % [command, error, session.phase()]
			}
	return {"summary": {"seed": seed_value}, "error": "command_limit"}


## Folds one event into the detail tally: stock overflow, and boss stamina at a wave's start
## and end (the run still holds the finished wave's bodies when wave_ended arrives).
static func _observe(event: Event, run: Run, detail: Dictionary, stamina: Array) -> void:
	match event.code:
		"stock_overflow":
			detail.overflow_units += event.value("units", 0)
			detail.overflow_fish += event.value("fish", 0)
		"boss_takes_part":
			stamina.append(event.value("stamina", 0))
		"wave_ended":
			var combat: CombatState = run.s.combat if run.s.combat != null else run.last_combat
			var bosses: Array = detail.bosses
			if combat != null:
				for index in range(combat.bosses.size()):
					var body: BossState = combat.bosses[index]
					(
						bosses
						. append(
							{
								"wave": event.value("wave", 0),
								"kind": body.kind,
								"stamina": stamina[index] if index < stamina.size() else 0,
								"left": maxi(body.hp, 0),
								"outcome": event.value("boss", ""),
							}
						)
					)
			stamina.clear()


## Spending outside combat: the net change in fish and scrap that one accepted command made,
## kept by op. Falling stocks are spent, rising fish (demolish, selling) is refunded.
static func _account(
	command: Dictionary, run: Run, fish_before: int, scrap_before: int, detail: Dictionary
) -> void:
	var fish: int = run.s.fish - fish_before
	var scrap: int = run.s.stock.scrap - scrap_before
	var op: String = command.get("op", "")
	if fish < 0:
		detail.fish_spent -= fish
		var by_op: Dictionary = detail.spent_by_op
		by_op[op] = by_op.get(op, 0) - fish
	elif fish > 0:
		detail.fish_refunded += fish
	if scrap < 0:
		detail.scrap_spent -= scrap


static func idle(phase: String) -> Dictionary:
	match phase:
		"CONCLAVE":
			return {"op": "start_wave"}
		"FLOOR_CHOICE":
			return {"op": "choose_floor", "index": 0}
		"COMBAT":
			return {"op": "step_ticks", "count": 2000}
		_:
			return {}


static func starting_state(run: Run) -> Dictionary:
	var floor: FloorState = run.s.floors.front()
	return {
		"fish": run.s.fish,
		"kittens": run.s.kittens.size(),
		"comfort": run.s.comfort,
		"inventory": run.s.inventory.duplicate(),
		"shop": run.s.shop.size(),
		"capacity": run.s.capacity,
		"stations": floor.elements.map(func(element: ElementState) -> String: return element.kind),
		"width": floor.width,
		"height": floor.height,
		"entries": floor.entries.size(),
		"slots": floor.slots
	}


static func summarize(run: Run) -> Dictionary:
	var kills := 0
	var leaks := 0
	var lowest := run.s.comfort
	var history: Array = []
	for wave in run.s.history:
		kills += wave.kills
		leaks += wave.leaks
		lowest = mini(lowest, wave.comfort)
		history.append(wave.to_dict())
	var xp := 0
	var veterans := 0
	for kitten in run.s.kittens:
		xp += kitten.xp - (EconomyData.VETERAN_XP if kitten.role == "specialist" else 0)
		veterans += 1 if kitten.xp >= EconomyData.VETERAN_XP else 0
	var layouts: Array = []
	for floor_state: FloorState in run.s.floors:
		layouts.append(floor_state.layout_id)
	return {
		"seed": run.s.seed,
		"outcome": run.s.phase,
		"waves": run.s.history.size(),
		"total_waves": run.s.last_wave(),
		"floors": run.s.floors.size(),
		"ticks": run.s.tick,
		"comfort": run.s.comfort,
		"lowest_wave_end_comfort": lowest,
		"kills": kills,
		"leaks": leaks,
		"fish": run.s.fish,
		"kittens": run.s.kittens.size(),
		"xp_gained": xp,
		"veterans": veterans,
		"layouts": layouts,
		"floor_survival":
		floor_survival(run.s.history, run.s.phase == "VICTORY", run.s.last_wave()),
		"last_wave_ticks": run.s.history.back().duration if not run.s.history.is_empty() else 0,
		"history": history,
		"hash": run.state_hash(),
	}


## One row per floor the run reached: its waves played, kills, leaks, the lowest comfort at a
## wave's end and whether the floor was cleared (every wave of it survived).
static func floor_survival(history: Array, won: bool, final_wave: int) -> Array:
	var rows: Array = []
	var per_floor := TowerData.WAVES_PER_FLOOR
	var survived := history.size() if won else history.size() - 1
	for index in range(history.size()):
		var record: WaveRecord = history[index]
		@warning_ignore("integer_division")
		var floor_index: int = index / per_floor
		if floor_index >= rows.size():
			(
				rows
				. append(
					{
						"floor": floor_index + 1,
						"waves": 0,
						"kills": 0,
						"leaks": 0,
						"lowest_comfort": TowerData.MAX_COMFORT,
						"cleared": false,
					}
				)
			)
		var row: Dictionary = rows[floor_index]
		row.waves += 1
		row.kills += record.kills
		row.leaks += record.leaks
		var lowest: int = row.lowest_comfort
		row.lowest_comfort = mini(lowest, record.comfort)
		var last_of_floor := mini((floor_index + 1) * per_floor, final_wave)
		row.cleared = survived >= last_of_floor
	return rows


## Problems with a finished run's summary: a terminal state that cannot happen, or totals that
## disagree.
static func invariants(summary: Dictionary, final_wave: int) -> Array[String]:
	var problems: Array[String] = []
	var history: Array = summary.history
	var won: bool = summary.outcome == "VICTORY"
	if not summary.outcome in ["VICTORY", "FAILURE"]:
		problems.append("nonterminal outcome %s" % summary.outcome)
	if summary.waves < 1 or summary.waves > final_wave or history.size() != summary.waves:
		problems.append(
			"%d waves of %d with %d history rows" % [summary.waves, final_wave, history.size()]
		)
	@warning_ignore("integer_division")
	if summary.floors != (summary.waves - 1) / 5 + 1:
		problems.append("%d floors after %d waves" % [summary.floors, summary.waves])
	if won and (summary.waves != final_wave or summary.comfort <= 0):
		problems.append(
			(
				"victory on wave %d of %d with %d comfort"
				% [summary.waves, final_wave, summary.comfort]
			)
		)
	if not won and summary.comfort != 0:
		problems.append("failure with %d comfort left" % summary.comfort)
	if summary.comfort < 0 or summary.comfort > TowerData.MAX_COMFORT:
		problems.append("comfort %d outside 0..%d" % [summary.comfort, TowerData.MAX_COMFORT])
	var ticks := 0
	var kills := 0
	var leaks := 0
	for index in range(history.size()):
		var row: Dictionary = history[index]
		if (
			row.wave != index + 1
			or row.duration < 1
			or row.comfort < 0
			or row.comfort > TowerData.MAX_COMFORT
		):
			problems.append("invalid history row %s" % row)
		ticks += row.duration
		kills += row.kills
		leaks += row.leaks
	if not history.is_empty() and history.back().comfort != summary.comfort:
		problems.append("terminal comfort differs from the last wave's")
	if ticks != summary.ticks or kills != summary.kills or leaks != summary.leaks:
		problems.append("ticks, kills or leaks disagree with the wave history")
	return problems


static func _matches(expected: Variant, observed: Variant) -> bool:
	if expected is Array:
		var bounds: Array = expected
		if bounds.size() == 2 and (observed is int or observed is float):
			return observed >= bounds[0] and observed <= bounds[1]
	return expected == observed


## Whether every selected run meets an expectation.
static func judge(expectation: Dictionary, runs: Array) -> Dictionary:
	var selected: Array = runs.filter(
		func(summary: Dictionary) -> bool:
			for key: String in ["mode", "strategy", "seed"]:
				if expectation.has(key) and expectation[key] != summary[key]:
					return false
			return true
	)
	var misses: Array = []
	for summary: Dictionary in selected:
		var observed := {}
		var ok := true
		for section: String in ["summary", "start"]:
			var values: Dictionary = summary if section == "summary" else summary.get("start", {})
			for field: String in expectation.get(section, {}):
				observed[field] = values.get(field)
				ok = ok and _matches(expectation[section][field], values.get(field))
		for code: String in expectation.get("events", {}):
			observed[code] = summary.events[code]
			ok = ok and summary.events[code] >= expectation.events[code]
		if not ok:
			misses.append(
				{
					"mode": summary.mode,
					"strategy": summary.strategy,
					"seed": summary.seed,
					"observed": observed
				}
			)
	return {
		"name": expectation.get("name", ""),
		"met": not selected.is_empty() and misses.is_empty(),
		"runs": selected.size(),
		"misses": misses
	}


static func _spread(values: Array) -> Dictionary:
	values.sort()
	var count := values.size()
	@warning_ignore("integer_division")
	return {
		"min": values[0],
		"p25": values[(count - 1) / 4],
		"median": values[(count - 1) / 2],
		"p75": values[(count - 1) * 3 / 4],
		"max": values[-1]
	}


## Wins, comfort distribution, ticks and waves reached, per mode and strategy.
static func aggregate(runs: Array) -> Dictionary:
	var groups := {}
	for summary: Dictionary in runs:
		var key := "%s/%s" % [summary.mode, summary.strategy]
		if not groups.has(key):
			groups[key] = []
		var members: Array = groups[key]
		members.append(summary)
	var result := {}
	for key: String in groups:
		var group: Array = groups[key]
		var wins: int = (
			group
			. filter(func(summary: Dictionary) -> bool: return summary.outcome == "VICTORY")
			. size()
		)
		result[key] = {
			"runs": group.size(),
			"wins": wins,
			"losses": group.size() - wins,
			"win_percent": wins * 100 / group.size(),
			"comfort": _spread(group.map(func(summary: Dictionary) -> int: return summary.comfort)),
			"lowest_wave_end_comfort":
			_spread(
				group.map(func(summary: Dictionary) -> int: return summary.lowest_wave_end_comfort)
			),
			"waves": _spread(group.map(func(summary: Dictionary) -> int: return summary.waves)),
			"ticks": _spread(group.map(func(summary: Dictionary) -> int: return summary.ticks)),
			"overflow_units": _spread_of(group, "overflow_units"),
			"overflow_fish": _spread_of(group, "overflow_fish"),
			"fish_spent": _spread_of(group, "fish_spent"),
			"scrap_spent": _spread_of(group, "scrap_spent"),
			"spent_by_op": _mean_by_op(group),
			"xp_gained": _spread_of(group, "xp_gained"),
			"veterans": _spread_of(group, "veterans"),
			"survival_by_floor": _survival_by_floor(group),
			"layouts": _layouts(group),
			"bosses": _bosses(group),
		}
	return result


static func _spread_of(group: Array, field: String) -> Dictionary:
	return _spread(group.map(func(summary: Dictionary) -> int: return summary[field]))


## Mean fish per run that each op spent, over the group.
static func _mean_by_op(group: Array) -> Dictionary:
	var totals := {}
	for summary: Dictionary in group:
		var by_op: Dictionary = summary.spent_by_op
		for op: String in by_op:
			totals[op] = totals.get(op, 0) + by_op[op]
	var result := {}
	var ops: Array = totals.keys()
	ops.sort()
	for op: String in ops:
		var total: int = totals[op]
		result[op] = snappedf(float(total) / group.size(), 0.1)
	return result


## For each floor: the runs that reached it, the runs that cleared it and the percentage.
static func _survival_by_floor(group: Array) -> Dictionary:
	var reached := {}
	var cleared := {}
	for summary: Dictionary in group:
		for row: Dictionary in summary.floor_survival:
			var key := str(row.floor)
			reached[key] = reached.get(key, 0) + 1
			cleared[key] = cleared.get(key, 0) + (1 if row.cleared else 0)
	var result := {}
	for floor_number in range(1, reached.size() + 1):
		var key := str(floor_number)
		result[key] = {
			"reached": reached[key],
			"cleared": cleared[key],
			"survival_percent": cleared[key] * 100 / reached[key],
		}
	return result


## For each layout id the floors chose ("" is a generated floor): how often it was picked and how
## often its floor was cleared.
static func _layouts(group: Array) -> Dictionary:
	var picked := {}
	var cleared := {}
	for summary: Dictionary in group:
		var layouts: Array = summary.layouts
		var rows: Array = summary.floor_survival
		for index in range(layouts.size()):
			var layout: String = layouts[index]
			if layout.is_empty():
				layout = "generated"
			picked[layout] = picked.get(layout, 0) + 1
			var done: bool = index < rows.size() and rows[index].cleared
			cleared[layout] = cleared.get(layout, 0) + (1 if done else 0)
	var result := {}
	var ids: Array = picked.keys()
	ids.sort()
	for layout: String in ids:
		result[layout] = {"picked": picked[layout], "cleared": cleared[layout]}
	return result


## Boss stamina left at the end of each boss wave: the spread across the runs that met it, and
## how each fight ended.
static func _bosses(group: Array) -> Dictionary:
	var lefts := {}
	var staminas := {}
	var outcomes := {}
	for summary: Dictionary in group:
		for boss: Dictionary in summary.bosses:
			var key := "wave%d/%s" % [boss.wave, boss.kind]
			if not lefts.has(key):
				lefts[key] = []
				outcomes[key] = {}
			var held: Array = lefts[key]
			held.append(boss.left)
			staminas[key] = boss.stamina
			var seen: Dictionary = outcomes[key]
			seen[boss.outcome] = seen.get(boss.outcome, 0) + 1
	var result := {}
	var keys: Array = lefts.keys()
	keys.sort()
	for key: String in keys:
		var held: Array = lefts[key]
		result[key] = {
			"runs": held.size(),
			"stamina": staminas[key],
			"left": _spread(held),
			"outcomes": outcomes[key],
		}
	return result


## A short human table of the aggregate, one line per mode and strategy.
static func table(aggregate: Dictionary) -> String:
	var lines: Array[String] = [
		"mode/strategy       runs  win%  comfort(med)  waves(med)  spent(med)  overflow(med)  xp(med)"
	]
	for key: String in aggregate:
		var row: Dictionary = aggregate[key]
		(
			lines
			. append(
				(
					"%-19s %4d  %4d  %12d  %10d  %10d  %13d  %7d"
					% [
						key,
						row.runs,
						row.win_percent,
						row.comfort.median,
						row.waves.median,
						row.fish_spent.median,
						row.overflow_units.median,
						row.xp_gained.median,
					]
				)
			)
		)
		var floors: Array = []
		var survival: Dictionary = row.survival_by_floor
		for floor_key: String in survival:
			floors.append("f%s %d%%" % [floor_key, survival[floor_key].survival_percent])
		lines.append(
			"  survival by floor: " + ("  ".join(floors) if not floors.is_empty() else "-")
		)
		var bosses: Dictionary = row.bosses
		for boss_key: String in bosses:
			var boss: Dictionary = bosses[boss_key]
			lines.append(
				(
					"  boss %s: stamina %d, left median %d (min %d, max %d) over %d runs"
					% [
						boss_key,
						boss.stamina,
						boss.left.median,
						boss.left.min,
						boss.left.max,
						boss.runs
					]
				)
			)
	return "\n".join(lines)
