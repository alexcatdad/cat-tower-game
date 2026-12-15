extends RefCounted
## One enemy on the current floor. Bosses extend it, since weapons target both alike.

const EnemyState = preload("res://sim/state/enemy_state.gd")
const ModifierState = preload("res://sim/state/modifier_state.gd")
## The source of a lure's hold, which the state dictionary keeps as distracted_until.
const DISTRACT := "distract"
## The source of a gravity shelf's stun.
const STUN := "stun"

var id: int
var kind: String
var cell: int
## Tile indices from the entrance to the Nap Spot. Shared with the route table, never edited.
var path: Array[int] = []
var hp: int
## Position along path.
var index := 0
## Movement accumulated toward the next tile, in hundredths of a stride step.
var progress := 0
## Tiles left to the Nap Spot.
var distance := 0
## Timed modifiers on this enemy, such as a lure's hold, in a stable order (Modifiers.grant).
var modifiers: Array[ModifierState] = []
## Weapon ids (as strings) whose crews this enemy has already rolled to injure.
var threatened: Dictionary[String, bool] = {}
## Element id of the cushion bouncer holding it in place, or -1.
var held_by := -1
## True for the dust bunnies a defeated Great Dustball splits into.
var dustball_fragment := false
## Set once a disarm-ability or stomp-ability enemy has used up its attempt on a trap.
var disarm_spent := false
## Element ids (as strings) of the once-per-enemy tiles (paw, rug, cucumber, post) it has met.
var entered: Dictionary[String, bool] = {}
## A scared enemy walks back along its path while the tick is below this; 0 when never scared.
var scared_until := 0
## The id of the other sock of a pair, or -1.
var partner := -1
## True once its pair partner was repelled: it moves faster for the rest of the wave.
var hasted := false
## A settle-in enemy lying on the Nap Spot: the next tick it drains comfort, or 0 when not settled.
var settled_drain_at := 0


func _init(p_id: int = 0, p_kind: String = "", p_cell: int = 0, p_hp: int = 0) -> void:
	id = p_id
	kind = p_kind
	cell = p_cell
	hp = p_hp


## A copy that shares the path and owns everything else.
func copy() -> EnemyState:
	var other := EnemyState.new(id, kind, cell, hp)
	other.path = path
	other.index = index
	other.progress = progress
	other.distance = distance
	for modifier in modifiers:
		other.modifiers.append(modifier.copy())
	other.threatened = threatened.duplicate()
	other.held_by = held_by
	other.dustball_fragment = dustball_fragment
	other.disarm_spent = disarm_spent
	other.entered = entered.duplicate()
	other.scared_until = scared_until
	other.partner = partner
	other.hasted = hasted
	other.settled_drain_at = settled_drain_at
	return other


## Optional fields are left out at their defaults, matching the original save format.
func to_dict() -> Dictionary:
	var d := {
		"id": id,
		"kind": kind,
		"cell": cell,
		"path": path.duplicate(),
		"hp": hp,
		"index": index,
		"progress": progress,
		"distance": distance,
	}
	# A lure's hold keeps the key it always had; other timed modifiers follow in their order.
	var others: Array = []
	for modifier in modifiers:
		if modifier.source == DISTRACT:
			d["distracted_until"] = modifier.until_tick
		else:
			others.append(modifier.to_dict())
	if not others.is_empty():
		d["modifiers"] = others
	if not threatened.is_empty():
		d["threatened"] = threatened.duplicate()
	if held_by >= 0:
		d["held_by"] = held_by
	if dustball_fragment:
		d["dustball_fragment"] = true
	if disarm_spent:
		d["disarm_spent"] = true
	if partner >= 0:
		d["partner"] = partner
	if hasted:
		d["hasted"] = true
	if settled_drain_at != 0:
		d["settled_drain_at"] = settled_drain_at
	if not entered.is_empty():
		d["entered"] = entered.duplicate()
	if scared_until != 0:
		d["scared_until"] = scared_until
	return d


static func from_dict(d: Dictionary) -> EnemyState:
	var id: int = d.id
	var kind: String = d.kind
	var cell: int = d.cell
	var hp: int = d.hp
	var enemy := EnemyState.new(id, kind, cell, hp)
	var path: Array = d.path
	enemy.path.assign(path)
	enemy.index = d.index
	enemy.progress = d.progress
	enemy.distance = d.distance
	if d.has("distracted_until"):
		var until: int = d.distracted_until
		enemy.modifiers.append(distraction(until))
	for modifier: Dictionary in d.get("modifiers", []):
		enemy.modifiers.append(ModifierState.from_dict(modifier))
	var threatened: Dictionary = d.get("threatened", {})
	enemy.threatened.assign(threatened)
	var held_by: int = d.get("held_by", -1)
	enemy.held_by = held_by
	enemy.dustball_fragment = d.get("dustball_fragment", false)
	enemy.disarm_spent = d.get("disarm_spent", false)
	enemy.partner = d.get("partner", -1)
	enemy.hasted = d.get("hasted", false)
	enemy.settled_drain_at = d.get("settled_drain_at", 0)
	var entered: Dictionary = d.get("entered", {})
	enemy.entered.assign(entered)
	enemy.scared_until = d.get("scared_until", 0)
	return enemy


## A lure's hold until a tick: no movement while it holds.
static func distraction(until: int) -> ModifierState:
	return ModifierState.new("speed", "mul_percent", 0, "enemy", DISTRACT, until)


## A gravity shelf's stun until a tick: no movement while it holds.
static func stun(until: int) -> ModifierState:
	return ModifierState.new("speed", "mul_percent", 0, "enemy", STUN, until)


## The tick a lure holds this enemy until, or 0 when it was never distracted.
func distracted_until() -> int:
	for modifier in modifiers:
		if modifier.source == DISTRACT:
			return modifier.until_tick
	return 0
