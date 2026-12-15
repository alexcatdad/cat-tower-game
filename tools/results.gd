extends RefCounted
## Notes a command's result carries, in the language of the reply: what the numbers of a boss
## wave's start_wave mean, the debut text and spawn timing of a wave, the seconds a consumable
## lasts and where a bought item went. The sim's result holds the facts, the same in every
## language.

const Presentation = preload("res://tools/presentation.gd")
const Translations = preload("res://tools/translations.gd")
const DiscoveryNotes = preload("res://tools/discovery_notes.gd")
const EventNotes = preload("res://tools/event_notes.gd")
const BlindNotes = preload("res://tools/blind_notes.gd")
const EconomyData = preload("res://definitions/economy.gd")


## The command with a kind written as a display name (yarn ballista, balistă cu ghemuri) replaced
## by its id, for the commands that take an item kind. An id or an unknown name stays as given.
static func canonical_kind(c: Dictionary) -> Dictionary:
	var kind: Variant = c.get("kind")
	if not kind is String or c.get("op") not in ["place", "use"]:
		return c
	var given: String = kind
	if EconomyData.ELEMENTS.has(given) or EconomyData.CONSUMABLES.has(given):
		return c
	var wanted := _name_key(given)
	var ids: Array = EconomyData.ELEMENTS.keys() + EconomyData.CONSUMABLES.keys()
	for id: String in ids:
		for language: String in ["en", "ro"]:
			if _name_key(Presentation.text_item(id, language)) == wanted:
				var named := c.duplicate()
				named.kind = id
				return named
	return c


static func _name_key(name: String) -> String:
	return name.strip_edges().to_lower().replace(" ", "_").replace("-", "_")


static func command_result(op: String, result: Variant, language: String) -> Variant:
	if not result is Dictionary:
		return result
	var fields: Dictionary = result
	match op:
		"start_wave":
			fields = fields.duplicate()
			_start_wave(fields, language)
		"use":
			if fields.has("duration_ticks"):
				var timing := Presentation.tick_seconds(Translations.whole(fields.duration_ticks))
				fields.duration_seconds = timing.seconds
				fields.ticks_per_second = timing.ticks_per_second
			if fields.has("until"):
				fields = fields.duplicate()
				fields.repeat_note = _repeat_note(fields, language)
			if fields.has("stacks"):
				fields = fields.duplicate()
				fields.stack_note = _stack_note(fields, language)
			if fields.has("left"):
				fields = fields.duplicate()
				fields.left_in_stock = fields.left
				fields.erase("left")
		"challenge", "challenge_dustball":
			if fields.has("stakes"):
				fields = fields.duplicate()
				var stakes: Dictionary = fields.stakes
				fields.stakes_description = EventNotes.stakes_text(
					stakes, language, Presentation.text
				)
		"place":
			if fields.get("routes_changed", false) == true:
				fields = fields.duplicate()
				fields.routes_note = Presentation.text("r23_result.routes_changed", language)
			if fields.has("boss_route"):
				fields = fields.duplicate()
				var route: Dictionary = fields.boss_route
				fields.boss_route_note = Presentation.text(
					"r19_result.place_boss_route",
					language,
					{
						"boss": route.boss,
						"cell": route.cell,
						"floor": route.floor,
						"floor_number": Translations.whole(route.floor) + 1
					}
				)
		"reroll":
			if fields.has("unchanged"):
				fields = fields.duplicate()
				var offers: Array = fields.get("offers", [])
				fields.unchanged_note = Presentation.text(
					"r7_event.reroll_repeats",
					language,
					{"unchanged": fields.unchanged, "slots": offers.size()}
				)
		"relocate":
			if fields.has("kitten"):
				fields = fields.duplicate()
				fields.kitten_note = Presentation.text("r13_result.relocate", language)
				BlindNotes.relocate_notes(fields, language, Presentation.text)
		"buy", "claim", "reserve":
			if fields.has("list"):
				fields.list_note = Presentation.text("r12_result.list_note", language)
			if fields.has("idle_kittens"):
				fields = fields.duplicate()
				fields.crew_note = Presentation.text(
					"r24_result.idle_kittens", language, {"idle": fields.idle_kittens}
				)
			if op == "reserve" and fields.has("claim_price"):
				fields = fields.duplicate()
				fields.price_note = Presentation.text("r16_result.reserve_price", language)
		"choose_floor":
			fields = fields.duplicate()
			fields.shop_note = _shop_note(fields, language)
			var packable: Dictionary = fields.get("pack_up", {})
			if not packable.is_empty():
				fields.pack_up_note = DiscoveryNotes.pack_up_text(
					packable, language, Presentation.text
				)
		"save", "load":
			fields = fields.duplicate()
			fields.checkpoint_note = Presentation.text("r16_result.checkpoint", language)
	return fields


## What using the same timed kind again while it runs does: stack and restart (where the
## campaign stacks it) or run on for another full duration.
static func _repeat_note(fields: Dictionary, language: String) -> String:
	var kind: String = str(fields.get("kind", ""))
	var named := {
		"ticks": Translations.whole(EconomyData.BUFF_DURATION.get(kind, 0)),
		"until": Translations.whole(fields.until),
		"max_stacks": Translations.whole(fields.get("max_stacks", 0))
	}
	var key := "r17_result.use_stacks" if fields.has("max_stacks") else "r17_result.use_extends"
	return Presentation.text(key, language, named)


## Where a stackable buff stands after a use: its stacks, the damage now and what another use
## now does.
static func _stack_note(fields: Dictionary, language: String) -> String:
	var named := {
		"kind": Presentation.text_item(str(fields.kind), language),
		"stacks": Translations.whole(fields.stacks),
		"max_stacks": Translations.whole(fields.max_stacks),
		"damage": Translations.whole(fields.damage),
		"per_stack": Translations.whole(fields.damage_per_stack),
		"until": Translations.whole(fields.until)
	}
	var key := "r18_buff.adds" if fields.get("next_use_adds_stack", false) else "r18_buff.at_most"
	return (
		Presentation.text("r18_buff.status", language, named)
		+ " "
		+ Presentation.text(key, language, named)
	)


## The shop after a floor change: each slot holds a new offer.
static func _shop_note(fields: Dictionary, language: String) -> String:
	var offers: Array = fields.get("shop", [])
	var slots: Array = []
	for slot in range(offers.size()):
		var kind: String = offers[slot]
		if not kind.is_empty():
			var named := {"slot": slot, "offer": Presentation.text_item(kind, language)}
			slots.append(Presentation.text("r18_event.shop_slot", language, named))
	return Presentation.text(
		"r18_result.shop_restocked", language, {"offers": Presentation._list(slots, language)}
	)


static func _start_wave(fields: Dictionary, language: String) -> void:
	if fields.get("boss") != null:
		fields.note = Presentation.text("r9_result.start_wave_boss", language)
	var debuts: Dictionary = fields.get("debut_capabilities", {})
	var debut_text := {}
	for kind: String in debuts:
		var named := {
			"kind": kind, "capabilities": Presentation.capability_text(kind, debuts[kind], language)
		}
		debut_text[kind] = Presentation.text("event.enemy_debut", language, named)
	if not debut_text.is_empty():
		fields.debut_text = debut_text
	var count := Translations.whole(fields.get("enemy_count", 0))
	if count > 1:
		var first := Translations.whole(fields.get("first_spawn_tick", 0))
		var last := Translations.whole(fields.get("last_spawn_tick", 0))
		@warning_ignore("integer_division")
		var interval := (last - first) / (count - 1)
		fields.spawn_note = Presentation.text(
			"r12_result.spawn", language, {"first": first, "last": last, "interval": interval}
		)
