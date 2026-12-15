extends RefCounted

var _started_at: int
var _finished_at := -1
var _conclave_started_at := -1
var _conclave_milliseconds := 0


func _init(phase: String, now: int) -> void:
	_started_at = now
	observe_phase(phase, now)


func observe_phase(phase: String, now: int) -> void:
	if _finished_at >= 0:
		return
	if phase == "CONCLAVE":
		if _conclave_started_at < 0:
			_conclave_started_at = now
	elif _conclave_started_at >= 0:
		_conclave_milliseconds += now - _conclave_started_at
		_conclave_started_at = -1
	if phase in ["VICTORY", "FAILURE"]:
		_finished_at = now


func snapshot(now: int) -> Dictionary:
	var end := _finished_at if _finished_at >= 0 else now
	var conclave := _conclave_milliseconds
	if _conclave_started_at >= 0:
		conclave += end - _conclave_started_at
	return {
		"elapsed_milliseconds": end - _started_at,
		"conclave_milliseconds": conclave,
	}
