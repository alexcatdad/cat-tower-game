extends RefCounted
## The balance report's detail fields: every run summary and aggregate carries survival by
## floor, overflow, layouts, XP, boss stamina left and spending, deterministically.

const SweepRunner = preload("res://tools/sweep_runner.gd")
const Rulesets = preload("res://definitions/rulesets.gd")

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("BalanceReport: " + message)


static func run() -> Array:
	failures = []
	fields_exist()
	return failures


static func fields_exist() -> void:
	var first := SweepRunner.play(42, Rulesets.STANDARD, "baseline", {}, false)
	check(not first.has("error"), "the baseline plays seed 42")
	var summary: Dictionary = first.summary
	for field: String in [
		"floor_survival",
		"overflow_units",
		"overflow_fish",
		"layouts",
		"xp_gained",
		"veterans",
		"bosses",
		"fish_spent",
		"fish_refunded",
		"scrap_spent",
		"spent_by_op"
	]:
		check(summary.has(field), "the summary has " + field)
	var floors: Array = summary.get("floor_survival", [])
	check(floors.size() == summary.floors, "one survival row per floor reached")
	check(floors.all(func(row: Dictionary) -> bool: return row.cleared), "a win clears every floor")
	check(summary.get("fish_spent", 0) > 0, "the baseline spends fish")
	var bosses: Array = summary.get("bosses", [])
	check(not bosses.is_empty(), "wave 10 has a boss row")
	for boss: Dictionary in bosses:
		check(
			boss.left >= 0 and boss.left <= boss.stamina,
			"boss stamina left lies within its stamina"
		)
	var again := SweepRunner.play(42, Rulesets.STANDARD, "baseline", {}, false)
	check(again.summary == summary, "the detail is deterministic for a seed")
	var summary_with_mode := summary.duplicate()
	summary_with_mode.mode = "standard"
	summary_with_mode.strategy = "baseline"
	var group := SweepRunner.aggregate([summary_with_mode])
	var row: Dictionary = group.get("standard/baseline", {})
	for field: String in [
		"survival_by_floor",
		"overflow_units",
		"overflow_fish",
		"layouts",
		"xp_gained",
		"bosses",
		"fish_spent",
		"spent_by_op"
	]:
		check(row.has(field), "the aggregate has " + field)
	check(
		SweepRunner.table(group).contains("survival by floor"), "the table shows survival by floor"
	)
