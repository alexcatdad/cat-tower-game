extends RefCounted
## The state of the wave in progress, from preparation until the next wave begins.

const CombatState = preload("res://sim/state/combat_state.gd")
const SpawnState = preload("res://sim/state/spawn_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const BossState = preload("res://sim/state/boss_state.gd")

var kills := 0
var leaks := 0
## Combat ticks since the wave started.
var elapsed := 0
## Index of the next schedule entry to spawn. The schedule holds the regular spawns, then
## any that encounter actors add (such as the Great Dustball).
var next := 0
var schedule: Array[SpawnState] = []
var enemies: Array[EnemyState] = []
## Element id (as a string) to the first tick it may act again.
var ready: Dictionary[String, int] = {}
## The bodies of this wave's encounter actors that have one, in encounter order.
var bosses: Array[BossState] = []
## The first of them, or null on a wave without one.
var boss: BossState:
	get:
		return null if bosses.is_empty() else bosses[0]
## Element id (as a string) to the shots that weapon has fired this wave, which numbers
## its next hit roll (see Combat.shot_roll).
var shots: Dictionary[String, int] = {}
## Enemies created mid-wave (split fragments) so far; their ids follow the schedule's and
## the bosses'.
var spawned_extra := 0
## Trap element ids (as strings) a disarming enemy switched off for the rest of this wave.
var disarmed: Dictionary[String, bool] = {}
## Trap element ids (as strings) a stomping enemy flattened, to the tick each works again.
var stomped: Dictionary[String, int] = {}
## Pillow wall element ids (as strings) being chewed, to the tick each is gone.
var chewing: Dictionary[String, int] = {}


func _init(p_kills: int = 0, p_leaks: int = 0) -> void:
	kills = p_kills
	leaks = p_leaks


func to_dict() -> Dictionary:
	var spawns: Array = []
	for spawn in schedule:
		spawns.append(spawn.to_dict())
	var active: Array = []
	for enemy in enemies:
		active.append(enemy.to_dict())
	var d := {
		"kills": kills,
		"leaks": leaks,
		"elapsed": elapsed,
		"next": next,
		"schedule": spawns,
		"enemies": active,
		"ready": ready.duplicate(),
		"shots": shots.duplicate(),
		"boss": boss.to_dict() if boss != null else {},
	}
	# Encounters with one boss at most keep the layout saves always had.
	if bosses.size() > 1:
		var more: Array = []
		for index in range(1, bosses.size()):
			more.append(bosses[index].to_dict())
		d["more_bosses"] = more
	if not disarmed.is_empty():
		d["disarmed"] = disarmed.duplicate()
	if not stomped.is_empty():
		d["stomped"] = stomped.duplicate()
	if not chewing.is_empty():
		d["chewing"] = chewing.duplicate()
	if spawned_extra != 0:
		d["spawned_extra"] = spawned_extra
	return d


static func from_dict(d: Dictionary) -> CombatState:
	var kills: int = d.kills
	var leaks: int = d.leaks
	var combat := CombatState.new(kills, leaks)
	combat.elapsed = d.elapsed
	combat.next = d.next
	for spawn: Dictionary in d.schedule:
		combat.schedule.append(SpawnState.from_dict(spawn))
	for enemy: Dictionary in d.enemies:
		combat.enemies.append(EnemyState.from_dict(enemy))
	var ready: Dictionary = d.ready
	combat.ready.assign(ready)
	var shots: Dictionary = d.shots
	combat.shots.assign(shots)
	var boss_dict: Dictionary = d.boss
	if not boss_dict.is_empty():
		combat.bosses.append(BossState.from_dict(boss_dict))
	for body: Dictionary in d.get("more_bosses", []):
		combat.bosses.append(BossState.from_dict(body))
	var disarmed: Dictionary = d.get("disarmed", {})
	combat.disarmed.assign(disarmed)
	var stomped: Dictionary = d.get("stomped", {})
	combat.stomped.assign(stomped)
	var chewing: Dictionary = d.get("chewing", {})
	combat.chewing.assign(chewing)
	combat.spawned_extra = d.get("spawned_extra", 0)
	return combat


## Rewrites a combat dictionary saved before RNG revision 2 (schema 1) into this layout:
## the shared accuracy and injury streams give way to per-weapon shot counts. Shots
## already fired are not recorded there, so each weapon counts afresh.
static func upgrade_dict(d: Dictionary) -> void:
	d.erase("rng")
	d.erase("injury_rng")
	d["shots"] = {}
