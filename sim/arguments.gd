extends RefCounted
## What a command's argument names and numbers may be. A name the command does not take is kept
## but reported (the reply's `warning`); a number that is not finite, or outside the range a save
## stores exactly, is refused with invalid_argument before it can reach the journal or a save.

## Every number an argument may hold: JSON stores them as doubles, which keep whole numbers exact
## up to 2^53.
const NUMBER_LIMIT := 9_007_199_254_740_991

## The argument names each command takes. A name outside the list is ignored by the command.
const KNOWN: Dictionary = {
	"buy": ["index"],
	"reserve": ["index"],
	"claim": ["index"],
	"reroll": [],
	"expand_storage": [],
	"place": ["kind", "cell", "floor", "facing"],
	"upgrade": ["id", "cell", "floor", "quote"],
	"assign": ["id", "kitten", "floor"],
	"relocate": ["id", "cell", "floor"],
	"demolish": ["id", "ids", "cell", "floor"],
	"pack_up": ["id", "ids", "cell", "floor"],
	"use": ["kind", "cell", "floor"],
	"challenge": ["boss"],
	"start_wave": [],
	"step_ticks": ["count"],
	"play_ticks": ["count"],
	"pause": [],
	"resume": [],
	"unplug": [],
	"choose_floor": ["index"],
	"human_prestige": [],
	"inspect": [],
	"actions": [],
	"help": ["topic"],
	"set_speed": ["speed"],
	"new_run": ["seed"],
	"save": [],
	"load": [],
	"export_replay": ["path"],
	"session_metrics": [],
	"state_hash": [],
	"quit": [],
}

## Accepted by every command: inspect, actions and help read it, and the others ignore it, so
## scripted tools that always send it get no warning.
const UNIVERSAL: Array[String] = ["op", "detail"]


## The argument names of a command that it does not take, in the order sent. Empty for an op
## this table does not list (the dispatcher refuses an unknown op by itself).
static func ignored(c: Dictionary) -> Array[String]:
	var names: Array[String] = []
	var op: Variant = c.get("op")
	if not op is String or not KNOWN.has(op):
		return names
	var known: Array = KNOWN[op]
	for key: Variant in c:
		var text := str(key)
		if text not in known and text not in UNIVERSAL:
			names.append(text)
	return names


## The first argument holding a number that is not finite or beyond NUMBER_LIMIT, looking inside
## lists and objects: {"argument": name, "given": text}, or {} when every number is fine.
static func bad_number(c: Dictionary) -> Dictionary:
	for key: Variant in c:
		var shown: Variant = _bad(c[key])
		if shown != null:
			return {"argument": str(key), "given": shown}
	return {}


## The number as text when it is out of range, else null.
static func _bad(value: Variant) -> Variant:
	if value is float:
		var number: float = value
		if is_nan(number):
			return "NaN"
		if is_inf(number):
			return "Infinity" if number > 0.0 else "-Infinity"
		if absf(number) > NUMBER_LIMIT:
			return "%.0f" % number
	elif value is int:
		var whole: int = value
		if whole > NUMBER_LIMIT or whole < -NUMBER_LIMIT:
			return str(whole)
	elif value is Dictionary:
		var members: Dictionary = value
		for key: Variant in members:
			var inner: Variant = _bad(members[key])
			if inner != null:
				return inner
	elif value is Array:
		var items: Array = value
		for item: Variant in items:
			var inner: Variant = _bad(item)
			if inner != null:
				return inner
	return null
