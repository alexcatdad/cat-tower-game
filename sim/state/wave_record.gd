extends RefCounted
## The outcome of one finished wave, kept in the run's history.

const WaveRecord = preload("res://sim/state/wave_record.gd")

var wave: int
var comfort: int
var kills: int
var leaks: int
## Combat ticks the wave lasted.
var duration: int
## How the wave's boss stood as it ended (Run._boss_outcome), or "" for a wave without one.
## Saved only when set, so older saves load and keep their digests.
var boss := ""


func to_dict() -> Dictionary:
	var d := {
		"wave": wave, "comfort": comfort, "kills": kills, "leaks": leaks, "duration": duration
	}
	if not boss.is_empty():
		d["boss"] = boss
	return d


static func from_dict(d: Dictionary) -> WaveRecord:
	var record := WaveRecord.new()
	record.wave = d.wave
	record.comfort = d.comfort
	record.kills = d.kills
	record.leaks = d.leaks
	record.duration = d.duration
	record.boss = d.get("boss", "")
	return record
