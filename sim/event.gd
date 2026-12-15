extends RefCounted
## One thing that happened in the simulation, for renderers, logs and replies.
##
## An event names what happened (code), when (tick, and the phase it happened in)
## and the details as named fields. The sim only appends events: it never reads
## them back, so emitting them cannot change an outcome. docs/EVENTS.md lists
## every code with its fields.
##
## Floors in fields are 0-based indices (floor), like the floors array and commands. Every
## event with a floor_number (1-based, for display text) also carries that floor index.

const Event = preload("res://sim/event.gd")
const ActorData = preload("res://definitions/actors.gd")

## Fine-grained codes for renderers. They fire many times a tick, so the text log
## leaves them out unless asked for them (CAT_TOWER_LOG=trace).
const DETAIL := {
	"enemy_spawned": true,
	"enemy_moved": true,
	"shot": true,
	"bouncer_swipe": true,
	"boss_contact": true,
	"enemy_removed": true,
	"element_destroyed": true,
	"buff_started": true,
	"buff_stacked": true,
	"buff_ended": true,
	"boss_stage": true,
	"splash_damage": true,
	"pierce_damage": true,
}

## The fields each code carries; encounter actors declare their own codes in their definitions
## (definitions/actors.gd), and fields_of() reads both. Tests check every emitted event against
## them.
const SCHEMA := {
	# Run flow.
	"phase": ["phase"],
	"wave_ended": ["wave", "kills", "leaks", "boss", "produced"],
	"battle_moved":
	[
		"floor",
		"floor_number",
		"dormant_floors",
		"comfort",
		"dormant_crew",
		"released",
		"routes",
		"pack_up"
	],
	"comfort_restored": ["from", "to"],
	"crew_released": ["kitten", "kind", "id", "floor", "floor_number"],
	"floor_undefended": ["floor", "floor_number", "dormant_crew"],
	"weapons_unmanned": ["floor", "floor_number", "ids", "idle_kittens", "dormant_crew"],
	"run_lost": ["wave", "cause", "kind", "comfort"],
	"enemy_debut": ["kind", "capabilities"],
	"boss_takes_part": ["kind", "stamina", "capabilities"],
	"final_specialist": ["kitten"],
	"specialist_joined": ["kind", "kitten"],
	"specialist_trained": ["kind", "kitten"],
	"kitten_recruited": ["kitten", "breed"],
	"pierce_damage": ["weapon_id", "target_id", "damage"],
	"human_prestige_available": [],
	"human_prestiged":
	["generation", "featured", "excluded", "stations", "difficulty_percent", "boss_percent"],
	"dustball_challenged": ["wave"],
	# Combat.
	"enemy_spawned": ["id", "kind", "cell", "floor", "hp"],
	"enemy_moved": ["id", "cell", "index", "floor", "burrowed"],
	"shot": ["weapon_id", "target_id", "hit", "damage", "hp"],
	"area_damage": ["element_id", "kind", "cell", "damage", "target_ids"],
	"splash_damage": ["weapon_id", "cell", "damage", "target_ids"],
	"boss_contact": ["id", "element_id", "kind", "damage", "blast", "total"],
	"enemy_removed": ["id", "reason"],
	"enemy_arrived": ["kind", "comfort", "id", "lost"],
	"fish_stolen": ["kind", "fish", "left", "id"],
	"lure_triggered": ["element_id", "cell", "kind", "enemy_id", "duration"],
	"shelf_dropped": ["element_id", "cell", "duration", "target_ids"],
	"enemy_held": ["element_id", "cell", "kind", "id"],
	"enemy_flung": ["element_id", "cell", "kind", "enemy_id", "tiles"],
	"enemy_scared": ["element_id", "cell", "kind", "enemy_id", "ticks"],
	"gate_opened": ["kind", "id", "cell", "floor", "floor_number"],
	"gate_closed": ["kind", "id", "cell", "floor", "floor_number"],
	"rug_nudged": ["element_id", "cell", "kind", "enemy_id", "to_cell"],
	"pillow_chewing": ["element_id", "cell", "kind", "enemy_id", "ticks"],
	"pillow_chewed": ["element_id", "cell"],
	"enemy_scratched": ["element_id", "cell", "kind", "enemy_id", "ticks", "damage"],
	"bouncer_swipe": ["element_id", "damage", "target_ids"],
	"dustball_split": ["count", "id"],
	"bunny_split": ["count", "id"],
	"trap_disarmed": ["kind", "cell", "enemy_kind", "enemy_id", "element_id"],
	"trap_stomped": ["kind", "cell", "enemy_kind", "enemy_id", "element_id", "until"],
	"trap_recovered": ["kind", "cell", "element_id"],
	"sock_partner_hastened": ["id", "partner", "speed_percent"],
	"enemy_settled": ["kind", "drain", "interval", "id"],
	"buff_started": ["kind", "until"],
	"buff_stacked": ["kind", "stacks", "max_stacks", "damage", "until"],
	"buff_ended": ["kind"],
	"kitten_injured": ["kitten", "duration", "until", "weapon_id"],
	"weapon_unmanned": ["weapon_id", "kind", "floor", "floor_number", "kitten"],
	"comfort_low": ["comfort", "threshold", "item", "stock"],
	"kitten_recovered": ["kitten"],
	"kitten_displaced": ["kitten"],
	"element_destroyed": ["id", "kind", "cell", "floor"],
	"boss_destroyed": ["kind", "cell", "id", "floor", "floor_number"],
	"boss_stage": ["id", "kind", "stage"],
	"boss_floor": ["floor_number", "floor"],
	# Economy.
	"used": ["kind", "until", "stacks"],
	"shop_refreshed": ["price", "unchanged", "slots"],
	"shop_stocked": ["wave", "offers"],
	"storage_upgraded": ["capacity"],
	"buy": ["kind"],
	"reserve": ["kind"],
	"claim": ["kind"],
	"reservation_lapsed": ["kind"],
	"surplus_sold": ["kind", "fish"],
	"stock_overflow": ["kind", "units", "fish"],
	"placed": ["kind", "floor_number", "cell", "id", "level", "floor"],
	"upgrade": ["kind", "floor_number", "id", "level", "floor"],
	"assign": ["kind", "floor_number", "id", "kitten", "floor"],
	"crew_removed": ["kind", "floor_number", "id", "floor"],
	"crew_assigned": ["kind", "floor_number", "id", "floor", "kitten", "previous"],
	"crew_moved":
	[
		"kitten",
		"kind",
		"id",
		"floor",
		"floor_number",
		"from_kind",
		"from_id",
		"from_floor",
		"from_floor_number"
	],
	"kitten_promoted": ["kitten", "xp"],
	"placed_without_crew": ["kind", "floor_number", "id", "floor", "idle_kittens"],
	"relocate": ["kind", "floor_number", "id", "cell", "floor"],
	"platform_built": ["floor", "floor_number", "cell"],
	"demolish": ["kind", "floor_number", "id", "floor", "refund"],
	"packed_up": ["kind", "id", "floor", "floor_number", "level", "scrap_spent", "scrap_left"],
	"production_upgraded": ["kind", "level", "id", "floor", "produced", "every", "interval"],
	"wave_earned": ["wave", "fish", "kills", "no_arrival_bonus"],
	"storage_expanded": ["slots", "capacity"],
	"treat_milestone": ["kitten", "item"],
	"comfort_milestone": ["treats", "item"],
	"delivered": ["count", "kind", "station", "floors", "kittens"],
	"delivery_filled_storage": ["used", "capacity"],
}

## Every code's fields: SCHEMA's, and those the encounter actors declare under events.
static var _schema: Dictionary = {}


## The fields an event code carries, in order, or null for an unknown code.
static func fields_of(event_code: String) -> Variant:
	return _all().get(event_code)


## Every event code: SCHEMA's, then the actors'.
static func codes() -> Array:
	return _all().keys()


static func _all() -> Dictionary:
	if _schema.is_empty():
		_schema = SCHEMA.duplicate()
		for actor: Dictionary in ActorData.ACTORS.values():
			var events: Dictionary = actor.get("events", {})
			_schema.merge(events)
	return _schema


## Why an enemy left the board.
const KILLED := "killed"
const LEAKED := "leaked"
const SPLIT := "split"

var code: String
## Stamped when the run flushes the event.
var tick := -1
var phase := ""
var fields: Dictionary


func _init(p_code: String = "", p_fields: Dictionary = {}) -> void:
	code = p_code
	fields = p_fields


func is_detail() -> bool:
	return DETAIL.has(code)


func value(field: String, default: Variant = null) -> Variant:
	return fields.get(field, default)


func to_dict() -> Dictionary:
	return {"code": code, "tick": tick, "phase": phase, "fields": fields.duplicate(true)}


static func from_dict(d: Dictionary) -> Event:
	var code: String = d.get("code", "")
	var fields: Dictionary = d.get("fields", {})
	var event := Event.new(code, fields.duplicate(true))
	event.tick = d.get("tick", -1)
	event.phase = d.get("phase", "")
	return event
