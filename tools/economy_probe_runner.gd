extends RefCounted

const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const Strategy = preload("res://tools/strategy.gd")
const SweepRunner = preload("res://tools/sweep_runner.gd")
const Event = preload("res://sim/event.gd")
const WaveRecord = preload("res://sim/state/wave_record.gd")

const COMMAND_LIMIT := 40000
## Boss waves, where --bonus-power hands the player extra power before the wave starts.
const BOSS_WAVES := [10, 25]
## Extra power given before each boss wave (a probe of what spare power is worth; 0: none).
static var bonus_power := 0
const FIELDS := ["fish", "scrap", "power", "slow", "comfort_lost", "leaks", "spent", "refund"]


static func probe(seeds: Array, strategies: Array, modes: Array) -> Dictionary:
	var report := {}
	for mode: String in modes:
		for strategy: String in strategies:
			var rows := {}
			var outcomes := {"wins": 0, "losses": [], "runs": seeds.size()}
			for seed_value: int in seeds:
				var rules: String = SweepRunner.MODES[mode]
				var waves := _campaign(seed_value, rules, strategy)
				if waves.has("lost"):
					var losses: Array = outcomes.losses
					losses.append(waves.lost)
				else:
					outcomes.wins += 1
				var campaign_rows: Dictionary = waves.rows
				for wave: int in campaign_rows:
					if not rows.has(wave):
						rows[wave] = []
					var bucket: Array = rows[wave]
					bucket.append(campaign_rows[wave])
			var table := []
			for wave: int in rows:
				var bucket: Array = rows[wave]
				var line := {"wave": wave, "n": bucket.size()}
				for field: String in FIELDS:
					var values: Array = bucket.map(
						func(row: Dictionary) -> int: return row.get(field, 0)
					)
					values.sort()
					@warning_ignore("integer_division")
					line[field] = [values[0], values[values.size() / 2], values[-1]]
					var total := 0
					for value: int in values:
						total += value
					line[field + "_mean"] = snappedf(float(total) / values.size(), 0.1)
				table.append(line)
			report["%s/%s" % [mode, strategy]] = {"outcomes": outcomes, "waves": table}
	return report


## Per-wave rows for one campaign: stocks at start_wave, comfort lost and leaks in the wave.
static func _campaign(seed_value: int, rules: String, strategy: String) -> Dictionary:
	var session := Session.new(Run.new(seed_value, rules))
	var rows := {}
	var fish_at_conclave := -1
	var refunds := 0
	for _index in range(COMMAND_LIMIT):
		for event: Event in session.take_events():
			pass
		var phase := session.phase()
		var s := session.run.s
		if phase in ["VICTORY", "FAILURE"]:
			var result := {"rows": rows}
			if phase == "FAILURE":
				result.lost = s.wave
			return result
		if phase == "CONCLAVE" and fish_at_conclave < 0:
			fish_at_conclave = s.fish
			refunds = 0
		var command := Strategy.next(session.inspect(), strategy)
		if command.get("op", "") == "start_wave" and bonus_power > 0 and s.wave in BOSS_WAVES:
			s.consumables.power += bonus_power
		if command.get("op", "") == "start_wave":
			rows[s.wave] = {
				"fish": s.fish,
				"scrap": s.stock.scrap,
				"power": s.consumables.get("power", 0),
				"slow": s.consumables.get("slow", 0),
				"spent": fish_at_conclave - s.fish + refunds,
				"comfort_start": s.comfort,
			}
			fish_at_conclave = -1
		var before_fish := s.fish
		var wave := s.wave
		var was_combat := phase == "COMBAT"
		var error: String = session.submit(command).error
		if command.get("op", "") == "demolish" and error.is_empty():
			refunds += s.fish - before_fish
		if not error.is_empty():
			return {"rows": rows, "lost": -1}
		if was_combat and session.phase() != "COMBAT" and rows.has(wave):
			var row: Dictionary = rows[wave]
			var record: WaveRecord = s.history.back()
			row.comfort_lost = row.comfort_start - record.comfort
			row.leaks = record.leaks
			continue
	return {"rows": rows, "lost": -2}
