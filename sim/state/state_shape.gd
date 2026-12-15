extends RefCounted
## The types a saved state dictionary must have before the typed readers (`from_dict`) see it.
## Those readers assign each field to a typed variable, and a wrong type there is an engine error
## in the log, not a refusal. A save whose digests match but whose fields were edited (a string
## for a number, a missing key) is refused here instead, quietly. The tables below are the
## fields each `to_dict` writes: `req` always, `opt` only in some rulesets or states.
##
## A field type is "i" integer, "s" string, "b" bool, "a" any array, "d" any dictionary,
## "ai" and "as" arrays of integers or strings, "di" and "db" dictionaries of integers or bools,
## "ds" of strings, "[name]" an array of dictionaries of that shape and "{name}" one dictionary
## of it.

const LayoutData = preload("res://definitions/layouts.gd")

const SHAPES := {
	"run":
	{
		"req":
		{
			"seed": "i",
			"wave": "i",
			"tick": "i",
			"phase": "s",
			"comfort": "i",
			"floors": "[floor]",
			"choices": "[floor]",
			"events": "[event]",
			"combat": "d",
			"history": "[record]",
			"fish": "i",
			"inventory": "di",
			"stock": "di",
			"capacity": "i",
			"shop": "as",
			"reserved": "as",
			"shop_wave": "i",
			"rerolls": "i",
			"settled_wave": "i",
			"pending": "di",
			"production_due": "i",
			"recovery_due": "i",
			"infirmaries": "i",
			"consumables": "di",
			"buffs": "di",
			"achievements": "{achievements}",
			"lookout": "i",
			"kittens": "[kitten]",
			"next_element_id": "i",
		},
		"opt":
		{
			"mode": "s",
			"final_wave": "i",
			"prestige_generation": "i",
			"storage_upgrades": "i",
			"reserved_waves": "ai",
			"training": "{training}",
			"buff_stacks": "di",
			"stored_levels": "d",
			"recovered": "di",
			"challenges": "d",
			"modifiers": "[modifier]",
		},
	},
	"training": {"req": {}, "opt": {"trained": "i", "queued": "ds"}},
	"floor":
	{
		"req":
		{
			"width": "i",
			"height": "i",
			"buildable": "ai",
			"entries": "ai",
			"goal": "i",
			"elements": "[element]",
			"slots": "i",
		},
		"opt": {"trait": "s", "layout_id": "s", "lanes": "ai", "pads": "ai", "lots": "ai"},
	},
	"element":
	{
		"req":
		{
			"id": "i",
			"kind": "s",
			"cell": "i",
			"kitten": "i",
			"level": "i",
			"manual": "b",
			"due": "i",
			"produced": "i",
		},
		"opt": {"open": "b", "facing": "s"},
	},
	"kitten":
	{
		"req": {"id": "i", "xp": "i", "injured_until": "i", "role": "s"},
		"opt": {"specialty": "s", "breed": "s"},
	},
	"achievements": {"req": {"treats": "i", "crafted": "i"}, "opt": {"comfort_milestones": "i"}},
	"record":
	{
		"req": {"wave": "i", "comfort": "i", "kills": "i", "leaks": "i", "duration": "i"},
		"opt": {"boss": "s"},
	},
	"event": {"req": {}, "opt": {"code": "s", "fields": "d", "tick": "i", "phase": "s"}},
	"modifier":
	{
		"req":
		{
			"stat": "s",
			"op": "s",
			"value": "i",
			"scope": "s",
			"source": "s",
			"until_tick": "i",
			"target": "i",
		},
		"opt": {},
	},
	"combat":
	{
		"req":
		{
			"kills": "i",
			"leaks": "i",
			"elapsed": "i",
			"next": "i",
			"schedule": "[spawn]",
			"enemies": "[enemy]",
			"ready": "di",
			"shots": "di",
			"boss": "d",
		},
		"opt":
		{
			"more_bosses": "[boss]",
			"disarmed": "db",
			"stomped": "di",
			"chewing": "di",
			"spawned_extra": "i",
		},
	},
	"spawn":
	{
		"req": {"kind": "s", "entry": "i", "id": "i", "at": "i"},
		"opt": {"partner": "i", "hasted": "b"},
	},
	"enemy":
	{
		"req":
		{
			"id": "i",
			"kind": "s",
			"cell": "i",
			"hp": "i",
			"path": "ai",
			"index": "i",
			"progress": "i",
			"distance": "i",
		},
		"opt":
		{
			"distracted_until": "i",
			"modifiers": "[modifier]",
			"threatened": "db",
			"held_by": "i",
			"dustball_fragment": "b",
			"disarm_spent": "b",
			"partner": "i",
			"hasted": "b",
			"settled_drain_at": "i",
			"entered": "db",
			"scared_until": "i",
		},
	},
	"boss":
	{
		"req":
		{
			"id": "i",
			"kind": "s",
			"cell": "i",
			"hp": "i",
			"floor": "i",
			"distance": "i",
			"progress": "i",
		},
		"opt": {"defeated": "b", "stage": "s", "stage_tick": "i"},
	},
	"dustball": {"req": {"wave": "i", "status": "s"}, "opt": {}},
}

## The field the last mismatch was on, for tests and logs.
static var why := ""


## Whether a layout floor names a layout the library has. Its saved map is checked on its own.
static func _layout_known(saved: Dictionary) -> bool:
	return LayoutData.LAYOUTS.has(str(saved.layout_id))


## Whether a state dictionary (integers already restored) has the types the readers need.
static func matches(state: Dictionary) -> bool:
	if not _fits(state, "run"):
		return false
	var combat: Dictionary = state.combat
	if not combat.is_empty() and not _fits(combat, "combat"):
		return false
	var boss: Dictionary = combat.get("boss", {})
	if not boss.is_empty() and not _fits(boss, "boss"):
		return false
	# The current-rules fields come as a pair.
	if state.has("storage_upgrades") and not state.has("reserved_waves"):
		return false
	# A layout floor's map is read back from the dictionary.
	for list: Array in [state.floors, state.choices]:
		for candidate: Dictionary in list:
			if candidate.get("layout_id", "") != "":
				for key: String in ["lanes", "pads", "lots"]:
					if not candidate.get(key) is Array:
						return false
				if not _layout_known(candidate):
					return false
	# The challenge actors save under their own keys and read as a dustball record.
	for key: String in ["challenges", "dustball"]:
		var challenges: Variant = state.get(key)
		if challenges is Dictionary:
			var by_actor: Dictionary = challenges
			if key == "dustball":
				if not _fits(by_actor, "dustball"):
					return false
			else:
				for actor: Variant in by_actor:
					if not by_actor[actor] is Dictionary or not _fits(by_actor[actor], "dustball"):
						return false
		elif challenges != null:
			return false
	var levels: Variant = state.get("stored_levels", {})
	if not levels is Dictionary:
		return false
	var levels_by_kind: Dictionary = levels
	for kind: Variant in levels_by_kind:
		if not _is_list(levels_by_kind[kind], "i"):
			return false
	return true


static func _fits(value: Variant, shape: String) -> bool:
	if not value is Dictionary:
		return false
	var d: Dictionary = value
	var table: Dictionary = SHAPES[shape]
	var required: Dictionary = table.req
	var optional: Dictionary = table.opt
	for key: String in required:
		var required_type: String = required[key]
		if not d.has(key) or not _is(d[key], required_type):
			why = "%s.%s" % [shape, key]
			return false
	for key: String in optional:
		var optional_type: String = optional[key]
		if d.has(key) and not _is(d[key], optional_type):
			why = "%s.%s" % [shape, key]
			return false
	return true


static func _is(value: Variant, type: String) -> bool:
	match type:
		"i":
			return value is int
		"s":
			return value is String
		"b":
			return value is bool
		"a":
			return value is Array
		"d":
			return value is Dictionary
		"ai", "as":
			return _is_list(value, type.substr(1))
		"di", "db", "ds":
			if not value is Dictionary:
				return false
			var map: Dictionary = value
			for key: Variant in map:
				if not key is String or not _is_list([map[key]], type.substr(1)):
					return false
			return true
	if type.begins_with("["):
		if not value is Array:
			return false
		var rows: Array = value
		for row: Variant in rows:
			if not _fits(row, type.substr(1, type.length() - 2)):
				return false
		return true
	return _fits(value, type.substr(1, type.length() - 2))


# Whether every element of a list is of a scalar type ("i", "s" or "b").
static func _is_list(value: Variant, element: String) -> bool:
	if not value is Array:
		return false
	var items: Array = value
	for item: Variant in items:
		match element:
			"i":
				if not item is int:
					return false
			"s":
				if not item is String:
					return false
			"b":
				if not item is bool:
					return false
	return true
