extends RefCounted
## Copy for what blind playtests found unclear: a destroyed item's id, what each regular enemy
## does, what a pack_up entry's together counts and which command spends a consumable.
## Presentation hands over its text lookup (key, language, fields) and its name lookups as
## Callables.

const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")


## The error for a command on an id that a boss destroyed, or "" when nothing is known of the id.
static func lost_element_text(
	details: Dictionary, language: String, tr: Callable, item_name: Callable, body_name: Callable
) -> String:
	var lost: Dictionary = details.get("destroyed", {})
	if lost.is_empty():
		return ""
	var floor_index: int = lost.floor
	var fields := {
		"id": details.get("id"),
		"kind": item_name.call(str(lost.kind), language),
		"cause": body_name.call(str(lost.cause), language),
		"wave": lost.wave,
		"floor": floor_index,
		"floor_number": floor_index + 1
	}
	return str(tr.call("clarity_error.invalid_element.destroyed", language, fields))


## enemy_info: what each regular enemy kind does, from its capability codes (labels.enemies has
## the names).
static func enemy_info(codes: Dictionary, language: String, describe: Callable) -> Dictionary:
	var info := {}
	for kind: String in codes:
		info[kind] = describe.call(kind, codes[kind], language)
	return info


## A pack_up entry's together: what the number counts, as together_note.
static func add_together_notes(actions: Array, language: String, tr: Callable) -> void:
	for action: Dictionary in actions:
		if action.get("op") == "pack_up" and action.has("together"):
			var listed: Array = action.get("ids", [])
			var fields := {"together": action.together, "count": listed.size()}
			action.together_note = tr.call("clarity_action.pack_up_together", language, fields)


## Which command spends each consumable the run holds.
static func consumables_note(stock: Dictionary, language: String, tr: Callable) -> String:
	var used: Array = stock.keys().filter(func(kind: String) -> bool: return kind != "relocate")
	return str(tr.call("clarity_consumables.note", language, {"kinds": ", ".join(used)}))


## The error for buy, reserve or claim on an index that holds no offer: sold, reserved, or
## outside the shop or the reserve list.
static func offer_error(
	details: Dictionary, language: String, tr: Callable, list: Callable
) -> String:
	var offers: int = details.get("offers", 0)
	var fields := {"index": details.get("index"), "offers": offers, "last": offers - 1}
	if details.get("reason") in ["sold", "reserved"]:
		var available: Array = details.get("available", [])
		fields.available = list.call(available, language)
		if details.get("reason") == "reserved":
			fields.reserved_index = details.get("reserved_index")
			return tr.call("clarity_error.invalid_offer.held", language, fields)
		return tr.call("clarity_error.invalid_offer.sold", language, fields)
	if details.get("list") == "reserved":
		var key := (
			"clarity_error.invalid_offer.reserved"
			if offers > 0
			else "clarity_error.invalid_offer.no_reserved"
		)
		return tr.call(key, language, fields)
	return tr.call("clarity_error.invalid_offer.shop", language, fields)


## The copy key of an event whose sentence depends on its fields: an older saved event lacks the
## kind or floor the current sentence names, and a mine that goes off against a boss has a blast.
static func event_key(code: String, fields: Dictionary) -> String:
	var base := "event." + code
	if code == "production_upgraded":
		return base if fields.has("floor") else base + "_old"
	if not fields.has("kind"):
		return base + "_old"
	var blast: int = fields.get("blast", 0)
	return base + "_blast" if blast > 0 else base


## With stacks running, a use sentence states the damage of all of them.
static func stack_total(numbers: Dictionary, fields: Dictionary) -> void:
	if fields.has("stacks") and numbers.has("power"):
		var per_stack: int = numbers.power
		var stacks: int = fields.stacks
		numbers.power = per_stack * stacks


## The sentences after the budget: the formula and this wave's difficulty step, and the slowdown
## of the rulesets that have one.
static func budget_growth(preview: Dictionary, language: String, tr: Callable) -> String:
	var step: int = preview.get("difficulty_step", 0)
	var fields := {
		"base": CombatData.WAVE_BUDGET_BASE,
		"per_wave": CombatData.WAVE_BUDGET_PER_WAVE,
		"step": step
	}
	var note := " " + str(tr.call("r5_budget.grow", language, fields))
	var percent: int = preview.get("budget_percent", 100)
	if percent != 100:
		fields["percent"] = percent
		note += " " + str(tr.call("r5_budget.percent", language, fields))
	var slowdown: int = preview.get("difficulty_slowdown_from", 0)
	if slowdown > 0:
		fields["from"] = slowdown
		note += " " + str(tr.call("r5_budget.slowdown", language, fields))
	return note


## What an optional boss's route_type and route are: the cells it walks from the main entrance
## on the newest floor, as they stand now (placing items can change them).
static func champion_route_note(optional: Dictionary, language: String, tr: Callable) -> void:
	if optional.has("route"):
		optional.route_note = tr.call("r23_preview.champion_route", language, optional)
	else:
		optional.route_note = tr.call("r23_preview.champion_flies", language, optional)


## A relocate result's notes: whether the move changed the newest floor's routes and whether the
## new cell is on an enemy route.
static func relocate_notes(fields: Dictionary, language: String, tr: Callable) -> void:
	if fields.get("routes_changed", false) == true:
		fields.routes_note = tr.call("r24_result.routes_changed_move", language)
	if fields.has("on_enemy_route"):
		var key := (
			"r24_result.on_route" if fields.on_enemy_route == true else "r24_result.off_route"
		)
		fields.route_note = tr.call(key, language, fields)


## Each floor choice says what choosing it does to the floor now defended: its weapons go
## dormant. Reads the guide options, the offered layouts and the active floor of a snapshot.
static func choice_dormant_notes(snapshot: Dictionary, language: String, tr: Callable) -> void:
	var guide: Dictionary = snapshot.get("floor_choice_guide", {})
	var options: Array = guide.get("options", [])
	var layouts: Array = snapshot.get("choices", [])
	for at in range(mini(options.size(), layouts.size())):
		var option: Dictionary = options[at]
		var layout: Dictionary = layouts[at]
		var next_floor: int = layout.floor
		var current: int = next_floor - 1
		var fields := {
			"floor": next_floor,
			"floor_number": next_floor + 1,
			"current": current,
			"current_number": current + 1
		}
		option.after_choosing = tr.call("r24_choice.dormant", language, fields)
