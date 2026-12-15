extends SceneTree
## The slow soak of the adversarial suites: tests/fuzz_lanes.gd with every op, argument key
## and hostile value, and every item on every cell of every layout, then the mutated saves of
## tests/fuzz_saves.gd with more mutations per save. Prints one JSON report; exit 1 on a failure.
##
##   godot --headless --script res://tools/fuzz_soak.gd -- [SECTION...]
##
## SECTION is hostile, slots, matrix, repeats or saves; none runs them all.

const FuzzLanes = preload("res://tests/fuzz_lanes.gd")
const FuzzSaves = preload("res://tests/fuzz_saves.gd")


func _initialize() -> void:
	var wanted := OS.get_cmdline_user_args()
	var started := Time.get_ticks_msec()
	var failures: Array = []
	var timings := {}
	var lane_sections := {
		"hostile": FuzzLanes.hostile_arguments,
		"slots": FuzzLanes.station_slots,
		"matrix": func() -> void: FuzzLanes.placement_matrix(true),
		"repeats": FuzzLanes.repeats_and_duplicates,
	}
	FuzzLanes.begin(true)
	for name: String in lane_sections:
		if not wanted.is_empty() and not wanted.has(name):
			continue
		var section_start := Time.get_ticks_msec()
		var section: Callable = lane_sections[name]
		section.call()
		timings[name] = Time.get_ticks_msec() - section_start
	failures.append_array(FuzzLanes.finish())
	if wanted.is_empty() or wanted.has("saves"):
		var save_start := Time.get_ticks_msec()
		failures.append_array(FuzzSaves.run(true))
		timings["saves"] = Time.get_ticks_msec() - save_start
	var report := {
		"ok": failures.is_empty(),
		"failures": failures.slice(0, 40),
		"failure_count": failures.size(),
		"lanes": FuzzLanes.stats,
		"saves": FuzzSaves.stats,
		"ms": timings,
		"total_ms": Time.get_ticks_msec() - started,
	}
	print(JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)
