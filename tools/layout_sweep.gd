extends SceneTree
## Plays the first floor of V1 runs on every layout of the library and prints, per layout, how the
## baseline strategies fare there: wave of the end, leaks and lowest comfort over the waves fought
## on that floor. Used to find layouts that are unfair or unwinnable.
##
##   godot --headless --script res://tools/layout_sweep.gd -- [--seeds 1-4]
##       [--strategies baseline,defense] [--layouts t1_gen_a,t3_trunk] [--floor-waves 5]

const Board = preload("res://sim/board.gd")
const Layout = preload("res://sim/layout.gd")
const LayoutData = preload("res://definitions/layouts.gd")
const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const Strategy = preload("res://tools/strategy.gd")
const COMMAND_LIMIT := 10_000


func _initialize() -> void:
	var seeds: Array[int] = [1, 2, 3, 4]
	var strategies: Array[String] = ["baseline", "defense"]
	var ids: Array = LayoutData.LAYOUTS.keys()
	var floor_waves := 5
	var args := OS.get_cmdline_user_args()
	var index := 0
	while index + 1 < args.size():
		match args[index]:
			"--seeds":
				seeds = []
				var bounds := args[index + 1].split("-")
				for seed_value in range(int(bounds[0]), int(bounds[bounds.size() - 1]) + 1):
					seeds.append(seed_value)
			"--strategies":
				strategies = []
				for name in args[index + 1].split(","):
					strategies.append(name)
			"--layouts":
				ids = Array(args[index + 1].split(","))
			"--floor-waves":
				floor_waves = int(args[index + 1])
		index += 2
	var report := {}
	for id: String in ids:
		var rows: Array = []
		for strategy in strategies:
			for seed_value in seeds:
				rows.append(_play(id, seed_value, strategy, floor_waves))
		report[id] = rows
	print(JSON.stringify(report))
	quit(0)


func _play(id: String, seed_value: int, strategy: String, floor_waves: int) -> Dictionary:
	var session := Session.new(Run.new(seed_value, Run.V1_RULES))
	var layout := Layout.floor_from(id)
	layout.elements = session.run.s.floors[0].elements
	session.run.s.floors[0] = layout
	session.run.routes = Board.routes(layout, 100, session.run.ruleset.weapons_block_path)
	session.run.preview = Run.Combat.preview(session.run.s)
	for _step in range(COMMAND_LIMIT):
		session.take_events()
		var waves: int = session.run.s.history.size()
		if session.phase() in ["VICTORY", "FAILURE"] or waves >= floor_waves:
			break
		var command := Strategy.next(session.inspect(), strategy)
		var error: String = session.submit(command).error
		if not error.is_empty():
			return {"id": id, "seed": seed_value, "strategy": strategy, "error": error}
	var leaks := 0
	var lowest: int = session.run.s.comfort
	for wave in session.run.s.history:
		leaks += wave.leaks
		lowest = mini(lowest, wave.comfort)
	return {
		"id": id,
		"seed": seed_value,
		"strategy": strategy,
		"outcome": session.phase(),
		"waves": session.run.s.history.size(),
		"leaks": leaks,
		"lowest": lowest,
		"comfort": session.run.s.comfort,
	}
