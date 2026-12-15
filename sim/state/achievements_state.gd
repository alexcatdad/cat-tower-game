extends RefCounted
## Lifetime production counters that unlock milestone rewards.

const AchievementsState = preload("res://sim/state/achievements_state.gd")

var treats := 0
var crafted := 0
## Comfort milestones awarded so far. Legacy v0.1 towers award a single milestone
## and never track this counter, so it is saved only when tracked.
var comfort_milestones := 0
var tracks_comfort_milestones := false


func to_dict() -> Dictionary:
	var d := {"treats": treats, "crafted": crafted}
	if tracks_comfort_milestones:
		d["comfort_milestones"] = comfort_milestones
	return d


static func from_dict(d: Dictionary) -> AchievementsState:
	var achievements := AchievementsState.new()
	achievements.treats = d.treats
	achievements.crafted = d.crafted
	achievements.tracks_comfort_milestones = d.has("comfort_milestones")
	if achievements.tracks_comfort_milestones:
		achievements.comfort_milestones = d.comfort_milestones
	return achievements
