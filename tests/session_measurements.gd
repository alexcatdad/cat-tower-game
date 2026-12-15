extends RefCounted

const SessionMeasurements = preload("res://game/session_measurements.gd")


static func run() -> Array[String]:
	var failures: Array[String] = []
	var session := SessionMeasurements.new("CONCLAVE", 100)
	session.observe_phase("CONCLAVE", 150)
	if session.snapshot(200) != {"elapsed_milliseconds": 100, "conclave_milliseconds": 100}:
		failures.append("Active Conclave must accrue decision time across commands")
	session.observe_phase("COMBAT", 250)
	session.observe_phase("PAUSED", 275)
	session.observe_phase("FLOOR_CHOICE", 300)
	session.observe_phase("CONCLAVE", 350)
	if session.snapshot(400) != {"elapsed_milliseconds": 300, "conclave_milliseconds": 200}:
		failures.append("Decision time must include every Conclave and exclude other phases")
	session.observe_phase("COMBAT", 450)
	session.observe_phase("VICTORY", 600)
	session.observe_phase("CONCLAVE", 700)
	if session.snapshot(800) != {"elapsed_milliseconds": 500, "conclave_milliseconds": 250}:
		failures.append("Finished playtest totals must stay fixed")
	var restored := SessionMeasurements.new("COMBAT", 900)
	if restored.snapshot(1_000) != {"elapsed_milliseconds": 100, "conclave_milliseconds": 0}:
		failures.append("Restored combat must start a fresh measurement")
	var finished := SessionMeasurements.new("FAILURE", 1_000)
	if finished.snapshot(1_050) != {"elapsed_milliseconds": 0, "conclave_milliseconds": 0}:
		failures.append("Restoring a finished run must leave its measurement at zero")
	return failures
