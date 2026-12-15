extends RefCounted
## Facts the replies state about discoverable rules: what pack_up could move to storage, how a
## stackable consumable stacks and where a running buff stands. Presentation hands over its
## text lookup (key, language, fields) and its item names as Callables.

const EconomyData = preload("res://definitions/economy.gd")
const Translations = preload("res://tools/translations.gd")


## What pack_up could move to storage now, as facts (see EconomyActions.pack_up_facts).
static func pack_up_text(facts: Dictionary, language: String, tr: Callable) -> String:
	var least := Translations.whole(facts.scrap_min)
	var most := Translations.whole(facts.scrap_max)
	var named := {
		"items": Translations.whole(facts.items),
		"cost": str(least) if least == most else "%d-%d" % [least, most],
		"scrap": Translations.whole(facts.scrap),
		"free": Translations.whole(facts.free_storage)
	}
	return str(tr.call("r18_pack.facts", language, named))


## The rule of a stackable consumable: what a use adds, for how long, and the cap.
static func stacking_rule(
	kind: String, language: String, tr: Callable, item_name: Callable
) -> String:
	var item: Dictionary = EconomyData.CONSUMABLES.get(kind, {})
	var effects: Array = item.get("effects", [])
	var one_stack := 0
	if not effects.is_empty():
		var effect: Dictionary = effects[0]
		one_stack = Translations.whole(effect.value)
	var most: int = item.get("max_stacks", 1)
	var named := {
		"kind": str(item_name.call(kind, language)),
		"damage": one_stack,
		"ticks": Translations.whole(EconomyData.BUFF_DURATION.get(kind, 0)),
		"total": one_stack * most
	}
	return str(tr.call("r18_stack.rule", language, named))


## What pack_up could move now, and where a running stackable buff stands.
static func inspection(
	snapshot: Dictionary, language: String, tr: Callable, item_name: Callable
) -> void:
	var pack: Dictionary = snapshot.get("pack_up", {})
	var packable: Dictionary = pack.get("available", {})
	if not packable.is_empty():
		pack.available_note = pack_up_text(packable, language, tr)
	var status: Dictionary = snapshot.get("buff_status", {})
	for kind: String in status:
		var entry: Dictionary = status[kind]
		var adds := "r18_buff.adds" if entry.next_use_adds_stack else "r18_buff.at_most"
		var named := entry.duplicate()
		named.kind = str(item_name.call(kind, language))
		named.per_stack = entry.damage_per_stack
		var message := str(tr.call("r18_buff.status", language, named))
		entry.message = message + " " + str(tr.call(adds, language, named))
