extends SceneTree
## Sweeps scripted campaigns over seeds, strategies and modes, optionally under
## definition overrides, and prints per-run summaries plus an aggregate as one JSON object.
##
##   godot --headless --script res://tools/sweep.gd -- [PROFILE.json] [--seeds 1-32|1,5,9]
##       [--strategies baseline,idle] [--modes standard,endurance,v1,legacy] [--repeat]
##       [--history] [--report]
##
## A profile (tools/profiles/*.json) holds:
##   description: what it probes.
##   definitions: overrides, {"combat.BOSS_STAMINA": 100, ...} (see tools/overrides.gd).
##   sweep: default seeds, strategies, modes and repeat; command-line options win.
##   expect: outcome expectations, each {"name", "mode"?, "strategy"?, "seed"?,
##     "summary"?: {field: value or [min, max]}, "start"?: {field: value or [min, max]},
##     "events"?: {code: minimum count}}.
## Every run is also checked for a valid terminal state and consistent totals, and with
## --repeat replayed once more, stepping every tick without quiet-tick fast-forward
## (Combat.fast_forward), and compared. Those checks and unmet expectations fail the
## sweep (exit 1). --report makes expectations non-gating: they are reported, not enforced.
## Script errors are not detected here; callers grep stderr for "SCRIPT ERROR".

const Overrides = preload("res://tools/overrides.gd")


func _initialize() -> void:
	var options := _options(OS.get_cmdline_user_args())
	if options.has("error"):
		printerr(JSON.stringify({"ok": false, "error": options.error}))
		quit(2)
		return
	var loaded_profile: Dictionary = options.profile
	var definitions: Dictionary = loaded_profile.get("definitions", {})
	var errors := Overrides.install(definitions)
	if not errors.is_empty():
		printerr(JSON.stringify({"ok": false, "error": "invalid overrides", "details": errors}))
		quit(2)
		return
	# Loaded only now, so every sim script compiles against the mounted definitions.
	var runner: Script = load("res://tools/sweep_runner.gd")
	if runner == null or not runner.can_instantiate():
		quit(2)
		return
	var report: Dictionary = runner.call("sweep", options)
	print(JSON.stringify(report))
	if report.has("aggregate") and options.report:
		printerr(runner.call("table", report.aggregate))
	quit(0 if report.ok else 1)


func _options(args: PackedStringArray) -> Dictionary:
	var options := {"profile": {}, "profile_path": "", "report": false, "history": false}
	var cli := {}
	var profile_path := ""
	var index := 0
	while index < args.size():
		var arg := args[index]
		match arg:
			"--repeat":
				cli.repeat = true
			"--history":
				options.history = true
			"--report":
				options.report = true
			"--seeds", "--strategies", "--modes":
				if index + 1 >= args.size():
					return {"error": arg + " needs a value"}
				index += 1
				var values := args[index].split(",", false)
				if arg == "--seeds":
					var seeds := _seeds(args[index])
					if seeds.is_empty():
						return {"error": "--seeds takes N, A-B or a comma list of integers"}
					cli.seeds = seeds
				else:
					cli[arg.substr(2)] = Array(values)
			_:
				if arg.begins_with("--") or not profile_path.is_empty():
					return {"error": "unknown argument " + arg}
				profile_path = arg
				options.profile_path = arg
				var path := (
					arg
					if arg.begins_with("res://") or arg.is_absolute_path()
					else "res://" + arg.trim_prefix("./")
				)
				var profile := Overrides.read(path)
				if profile.has("error"):
					return {"error": profile.error}
				options.profile = profile
		index += 1
	var chosen: Dictionary = options.profile
	var defaults: Dictionary = chosen.get("sweep", {})
	var default_seeds: Array = defaults.get("seeds", [1])
	options.seeds = cli.get("seeds", Array(default_seeds))
	options.strategies = cli.get("strategies", defaults.get("strategies", ["baseline"]))
	options.modes = cli.get("modes", defaults.get("modes", ["standard"]))
	options.repeat = cli.get("repeat", defaults.get("repeat", false))
	return options


static func _seeds(text: String) -> Array:
	var seeds: Array = []
	for part in text.split(",", false):
		var bounds := part.split("-", false)
		if (
			part.begins_with("-")
			or bounds.size() > 2
			or not Array(bounds).all(func(b: String) -> bool: return b.is_valid_int())
		):
			return []
		var low := bounds[0].to_int()
		var high := bounds[-1].to_int()
		if high < low or high - low >= 10_000:
			return []
		seeds.append_array(range(low, high + 1))
	return seeds
