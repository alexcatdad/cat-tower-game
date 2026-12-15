extends SceneTree
## Per-wave economy and difficulty probe: plays scripted campaigns and prints, for every wave,
## the median (and spread) across seeds of the stocks the player holds when the wave starts and
## of the comfort it costs. It shows where resources pile up and which waves spike.
##
##   godot --headless --script res://tools/economy_probe.gd -- [PROFILE.json] [--seeds 1-32]
##       [--strategies balanced,defense] [--modes v1] [--off pack_up,buff_stacking]
##       [--bonus-power 3]
##
## --off turns the named boolean ruleset flags off in every mode, to measure what a rule adds.
## --bonus-power N gives N extra power before each boss wave, to measure what spare power is worth.

const Overrides = preload("res://tools/overrides.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds: Array = range(1, 17)
	var strategies: Array = ["balanced", "defense", "economy", "basic"]
	var modes: Array = ["v1"]
	var profile := {}
	var off: Array = []
	var bonus_power := 0
	var index := 0
	while index < args.size():
		var arg := args[index]
		if (
			arg in ["--seeds", "--strategies", "--modes", "--off", "--bonus-power"]
			and index + 1 < args.size()
		):
			index += 1
			var value := args[index]
			match arg:
				"--seeds":
					var bounds := value.split("-")
					seeds = range(bounds[0].to_int(), bounds[-1].to_int() + 1)
				"--strategies":
					strategies = Array(value.split(","))
				"--modes":
					modes = Array(value.split(","))
				"--off":
					off = Array(value.split(","))
				"--bonus-power":
					bonus_power = value.to_int()
		else:
			profile = Overrides.read("res://" + arg.trim_prefix("./"))
		index += 1
	var definitions: Dictionary = profile.get("definitions", {})
	var errors := Overrides.install(definitions)
	if not errors.is_empty():
		printerr(JSON.stringify(errors))
		quit(2)
		return
	# Loaded now, after the overrides, like the runner: preloading would compile the definitions first.
	var ruleset_script: Script = load("res://sim/ruleset.gd")
	var sweep_script: Script = load("res://tools/sweep_runner.gd")
	var mode_rules: Dictionary = sweep_script.get_script_constant_map().MODES
	for mode: String in modes:
		var rules: String = mode_rules[mode]
		for flag: String in off:
			var ruleset: Object = ruleset_script.call("resolve", rules)
			ruleset.set(flag, false)
	var runner: Script = load("res://tools/economy_probe_runner.gd")
	if runner == null or not runner.can_instantiate():
		quit(2)
		return
	runner.set("bonus_power", bonus_power)
	var report: Dictionary = runner.call("probe", seeds, strategies, modes)
	print(JSON.stringify(report))
	quit(0)
