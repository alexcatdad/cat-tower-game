extends RefCounted

const Combat = preload("res://sim/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const RunState = preload("res://sim/state/run_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
## The spec's target scale: 100 defenders (a 10 x 10 grid) and 1,000 active enemies.
## Larger fixtures (4,000 and 16,000 enemies) were retired with the extreme stress
## profiles; raise COLUMNS locally to probe them.
const COLUMNS := 10
const ENEMIES_PER_DEFENDER := 10
const WARMUP_TICKS := 8
const SAMPLES := 120


static func _fixture(columns: int) -> RunState:
	var width := columns * 10
	var floor := FloorState.new()
	floor.width = width
	floor.height = width
	floor.entries = [0]
	floor.goal = width - 1
	var s := RunState.new(415)
	s.floors.append(floor)
	Combat.prepare(s, {})
	s.combat.schedule.clear()
	for id in range(columns * columns):
		@warning_ignore("integer_division")
		var cell := (4 + 9 * (id / columns)) * width + 4 + 9 * (id % columns)
		floor.elements.append(ElementState.new(id, "cannon", cell, id))
		s.kittens.append(KittenState.new(id, id % 2 * EconomyData.VETERAN_XP))
		var path: Array[int] = []
		path.assign(range(cell - 3, cell + 7))
		for offset in range(ENEMIES_PER_DEFENDER):
			var enemy := EnemyState.new(
				s.combat.enemies.size(), "shielded" if offset % 3 == 0 else "mouse", path[0], 1000
			)
			enemy.path = path
			enemy.progress = 200 * offset
			enemy.distance = path.size() - 1
			s.combat.enemies.append(enemy)
	return s


static func _percentile(samples: PackedInt64Array, percentile: int) -> int:
	@warning_ignore("integer_division")
	return samples[(samples.size() * percentile + 99) / 100 - 1]


static func run() -> Dictionary:
	return _run_fixture(COLUMNS)


static func _run_fixture(columns: int) -> Dictionary:
	var defender_count := columns * columns
	var enemy_count := defender_count * ENEMIES_PER_DEFENDER
	var s := _fixture(columns)
	var floor: FloorState = s.floors.front()
	var floor_tiles := Combat.tiles(floor)
	var elapsed := PackedInt64Array()
	var failures: Array[String] = []
	for index in range(WARMUP_TICKS + SAMPLES):
		s.tick += 1
		var start := Time.get_ticks_usec()
		var outcome := Combat.tick(s, {}, floor_tiles)
		var duration := Time.get_ticks_usec() - start
		if not outcome.is_empty() or s.combat.enemies.size() != enemy_count:
			failures.append("Fixture departed from its pinned population at tick %d" % s.tick)
			break
		if index >= WARMUP_TICKS:
			elapsed.append(duration)
	if s.combat.ready.size() != defender_count:
		failures.append("Every defender must attack during the fixture")
	if elapsed.size() != SAMPLES:
		return {"ok": false, "errors": failures}
	elapsed.sort()
	var static_memory_peak := OS.get_static_memory_peak_usage()
	return {
		"ok": failures.is_empty(),
		"errors": failures,
		"fixture":
		{
			"seed": s.seed,
			"width": floor.width,
			"height": floor.height,
			"enemies": enemy_count,
			"defenders": defender_count,
			"warmup_ticks": WARMUP_TICKS,
			"sample_ticks": SAMPLES,
		},
		"combat_tick_usec":
		{
			"p50": _percentile(elapsed, 50),
			"p95": _percentile(elapsed, 95),
			"p99": _percentile(elapsed, 99),
			"max": elapsed[-1]
		},
		"godot_peak_static_memory_bytes": static_memory_peak if static_memory_peak > 0 else null,
	}
