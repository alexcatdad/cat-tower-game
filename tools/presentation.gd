extends RefCounted
## Turns events, errors and inspection snapshots into player copy.
##
## The copy lives in res://locale/ as Godot translation CSV files keyed by stable ids (see
## tools/translations.gd and docs/LOCALIZATION.md). locale/game.csv holds the shared game copy;
## locale/cli.csv layers the command-line adapter's copy on top: hints that name commands such
## as unplug, usage lines and the stderr log. Another front end can load its own layer.

const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const BlindNotes = preload("res://tools/blind_notes.gd")
const ActionPrices = preload("res://tools/action_prices.gd")
const ActorData = preload("res://definitions/actors.gd")
const TowerData = preload("res://definitions/tower.gd")
const Event = preload("res://sim/event.gd")
const SimCombat = preload("res://sim/combat.gd")
const Translations = preload("res://tools/translations.gd")
const EventNotes = preload("res://tools/event_notes.gd")
const RemixText = preload("res://tools/remix_text.gd")
const StationNotes = preload("res://tools/station_notes.gd")
const ItemNotes = preload("res://tools/item_notes.gd")
const ErrorNotes = preload("res://tools/error_notes.gd")
const ConsumableNumbers = preload("res://tools/consumable_numbers.gd")
const FloorTraitText = preload("res://tools/floor_trait_text.gd")
const DiscoveryNotes = preload("res://tools/discovery_notes.gd")

const LAYERS := ["res://locale/game.csv", "res://locale/cli.csv"]
const DEFAULT_LOCALE := "en"
## Commands that move or stop the game clock, which does not run between waves.
const CLOCK_OPS := ["pause", "resume", "step_ticks", "play_ticks"]
## Simulation ticks in one second of game time (Session.TICKS_PER_SECOND).
const TICKS_PER_SECOND := 20
## Bosses whose name labels an inspection or a preview.
const BOSSES := [
	"chonkinator", "vacuum", "great_dustball", "squirrel_kingpin", "moth_queen", "roomba", "human"
]
## Boss preview mechanics codes from the sim, by their copy key.
const MECHANICS := {
	"vacuum_mechanics": "boss.vacuum.mechanics",
	"boss_mechanics": "boss.chonkinator.mechanics",
	"great_dustball_mechanics": "boss.great_dustball.mechanics",
	"squirrel_kingpin_mechanics": "boss.squirrel_kingpin.mechanics",
	"moth_queen_mechanics": "boss.moth_queen.mechanics",
	"roomba_mechanics": "boss.roomba.mechanics",
}
## The challenge bosses; copy is keyed boss.<boss>.status.<status>, .unlock and .ready.
## How a wave's boss stands when the wave ends (the wave_ended event's boss field).
const BOSS_OUTCOMES := ["repelled", "exhausted", "reached_nap_spot", "climbing", "unplugged"]
const CHALLENGES := ["great_dustball", "squirrel_kingpin", "moth_queen", "roomba"]
## Every phase the game can report: those a reply waits in, then those that pass within a command.
const PHASES := [
	"CONCLAVE",
	"COMBAT",
	"PAUSED",
	"FLOOR_CHOICE",
	"VICTORY",
	"FAILURE",
	"PREPARATION",
	"RESOLUTION",
	"EXPANSION"
]

## How many leading schema fields of a code make up its positional args, for codes
## that gained named fields after replies first carried args. Others use every field.
const ARG_COUNT := {
	"enemy_arrived": 2,
	"wave_ended": 3,
	"dustball_split": 1,
	"bunny_split": 1,
	"dustball_escaped": 0,
	"boss_destroyed": 2,
	"wave_earned": 2,
	"trap_disarmed": 4,
	"enemy_settled": 3,
	"kitten_injured": 2,
	"placed": 5,
	"upgrade": 4,
	"assign": 2,
	"relocate": 2,
	"demolish": 2,
	"production_upgraded": 2,
	"shop_refreshed": 0,
	"battle_moved": 4,
	"delivered": 2,
	"boss_floor": 1,
	"used": 1,
	"storage_expanded": 0,
	"treat_milestone": 1,
	"comfort_milestone": 1,
}

static var _catalog: Translations


## The loaded copy, read once per process and shared with Godot's TranslationServer.
static func catalog() -> Translations:
	if _catalog == null:
		_catalog = Translations.new()
		_catalog.load_files(LAYERS)
		_catalog.register()
	return _catalog


static func locale(setting: String) -> String:
	var language := setting.strip_edges().to_lower().replace("-", "_").get_slice("_", 0)
	return language if catalog().locales.has(language) else DEFAULT_LOCALE


static func text(key: String, language: String, fields: Dictionary = {}) -> String:
	return catalog().text(key, language, fields)


static func error(code: String, language: String, details: Dictionary = {}) -> String:
	if not details.is_empty():
		var explained := _explained_error(code, language, details)
		if not explained.is_empty():
			# Copy that opens with an item name (cannon, tun) still starts a sentence.
			return explained.left(1).to_upper() + explained.substr(1)
		if code.ends_with("_unavailable") and details.has("blocker"):
			var reason: String = details.blocker
			if reason == "treats":
				reason = "progress"
			if not reason.is_empty():
				return (
					text("error." + code, language)
					+ " "
					+ text("state_challenge." + reason, language, details)
				)
		if code == "storage_full":
			if details.get("op", "") == "pack_up":
				return text("error.storage_full.pack_up", language, details)
			return text("error.storage_full.detailed", language, details)
		if code == "insufficient_resources":
			var message := text("error.insufficient_resources.detailed", language)
			for resource: String in ["fish", "scrap"]:
				var cost: Dictionary = details.get(resource, {})
				if cost.get("missing", 0) > 0:
					message += (
						" "
						+ text("error.insufficient_resources.missing_" + resource, language, cost)
					)
			return message
	# An error without copy still reads as a sentence.
	return catalog().text("error." + code, language, {}, code.replace("_", " ").capitalize() + ".")


static func fatal(code: String, language: String) -> String:
	if code.begins_with("usage:"):
		return text("fatal.usage", language, {"usage": code.trim_prefix("usage:")})
	return text("fatal.error", language, {"code": code, "message": error(code, language)})


## The positional args replies have always carried, read from the named fields.
static func event_args(event: Event) -> Array:
	var declared: Variant = Event.fields_of(event.code)
	var names: Array = event.fields.keys() if declared == null else declared
	var args: Array = []
	var limit: int = ARG_COUNT.get(event.code, names.size())
	for index in range(mini(names.size(), limit)):
		args.append(event.fields.get(names[index]))
	return args


## The copy keys an event code can use: one per code, or one per variant for
## shot (hit, miss) and enemy_removed (its reasons).
static func event_keys(code: String) -> Array:
	match code:
		"shot":
			return ["event.shot.hit", "event.shot.miss"]
		"enemy_removed":
			return [
				"event.enemy_removed." + Event.KILLED,
				"event.enemy_removed." + Event.LEAKED,
				"event.enemy_removed." + Event.SPLIT
			]
		"comfort_low":
			return [
				"event.comfort_low.stocked", "event.comfort_low.empty", "event.comfort_low.none"
			]
		"run_lost":
			return ["arrival", "settled", "boss", "none"].map(
				func(c: String) -> String: return "event.run_lost." + c
			)
		"wave_ended":
			return (
				["event.wave_ended"]
				+ BOSS_OUTCOMES.map(
					func(outcome: String) -> String: return "state_wave_ended." + outcome
				)
			)
		"crew_removed", "placed_without_crew":
			return ["state_event." + code]
	return ["event." + code]


static func _event_key(event: Event) -> String:
	match event.code:
		"shot":
			return "event.shot." + ("hit" if event.fields.get("hit") else "miss")
		"enemy_removed":
			return "event.enemy_removed." + str(event.fields.get("reason"))
		"run_lost":
			var cause := str(event.fields.get("cause", ""))
			return "event.run_lost." + (cause if cause != "" else "none")
		"comfort_low":
			if str(event.fields.get("item", "")).is_empty():
				return "event.comfort_low.none"
			return (
				"event.comfort_low."
				+ ("stocked" if _whole(event.fields.get("stock", 0)) > 0 else "empty")
			)
		"wave_ended":
			var outcome := str(event.fields.get("boss", ""))
			return (
				"state_wave_ended." + outcome if BOSS_OUTCOMES.has(outcome) else "event.wave_ended"
			)
		"crew_removed", "placed_without_crew":
			return "state_event." + str(event.code)
		"area_damage", "boss_contact", "production_upgraded":
			return BlindNotes.event_key(event.code, event.fields)
		"boss_destroyed":
			# A mine that goes off against the boss is used up, not a victim of the boss.
			var kind := str(event.fields.get("kind", ""))
			if EconomyData.element(kind).get("boss_contact_triggers", false):
				return "event.boss_destroyed_mine"
	return "event." + event.code


## An event's fields, with those a saved older event lacks filled from the definitions: the
## station behind a delivery, the cost of a reroll, the interval of an upgraded station.
static func _event_fields(event: Event) -> Dictionary:
	var fields := event.fields.duplicate(true)
	match event.code:
		"delivered":
			if not fields.has("station"):
				fields.station = EconomyData.producer(str(fields.get("kind", "")))
		"buy", "demolish":
			EventNotes.add_money(event.code, fields)
		"shop_refreshed":
			if not fields.has("price"):
				fields.price = EconomyData.REROLL_PRICE
		"production_upgraded":
			if not fields.has("interval"):
				var recipe := EconomyData.station(str(fields.get("kind", "")))
				var base: int = _whole(recipe.get("interval", 0))
				fields.interval = base - (base >> 3) * (_whole(fields.get("level", 1)) - 1)
	return fields


static func event_message(event: Event, language: String) -> String:
	var fields := _event_fields(event)
	if event.code == "enemy_debut":
		# The event carries capability codes; the message spells them out.
		fields.capabilities = capability_text(str(fields.kind), fields.capabilities, language)
	if event.code == "boss_takes_part":
		var codes: Array = fields.get("capabilities", [])
		fields.capabilities = capability_text(str(fields.kind), codes, language) if codes else ""
	if event.code == "human_prestiged":
		_remix_text(fields, language)
	if event.code == "shop_stocked":
		var offered: Array = fields.get("offers", [])
		var named := func(kind: String) -> String:
			var shown := text_item(kind, language)
			return shown if shown == kind else "%s (%s)" % [shown, kind]
		var slotted: Array = []
		for slot in range(offered.size()):
			var offered_kind: String = offered[slot]
			slotted.append(
				text(
					"r18_event.shop_slot",
					language,
					{"slot": slot, "offer": named.call(offered_kind)}
				)
			)
		fields.offers = _list(slotted, language)
	return (
		catalog().text(_event_key(event), language, fields, event.code)
		+ _event_detail(event.code, fields, language)
	)


## Spells out a prestige generation's remix facts (event fields or inspection) as display names.
static func _remix_text(fields: Dictionary, language: String) -> void:
	RemixText.spell(fields, language, text_item, text_enemy, text("clarity_word.none", language))


## An enemy kind's display name.
static func text_enemy(kind: String, language: String) -> String:
	return catalog().format("{kind:enemy}", language, {"kind": kind})


## What follows an event's own sentence: the effect of a consumable used, how many of a reroll's
## offers repeat the slot's earlier kind, the slots a storage milestone added, which boss a
## specialist kitten rewards and its trick. Parts are left out when older events lack fields.
static func _event_detail(code: String, fields: Dictionary, language: String) -> String:
	match code:
		"buy", "demolish", "enemy_debut", "specialist_trained":
			return EventNotes.event_detail(code, fields, language, text)
		"used":
			var kind := str(fields.get("kind", ""))
			var key := "r6_used." + kind
			if not catalog().has(key, language):
				return ""
			var numbers := ConsumableNumbers.numbers()
			numbers.ticks = _whole(EconomyData.BUFF_DURATION.get(kind, 0))
			numbers.until = fields.get("until", 0)
			BlindNotes.stack_total(numbers, fields)
			var used_text := " " + text(key, language, numbers)
			var buff_ticks := _whole(numbers.ticks)
			if buff_ticks > 0:
				used_text += " " + text("r10_used.seconds", language, tick_seconds(buff_ticks))
			return used_text
		"shop_refreshed":
			if fields.has("unchanged") and fields.has("slots"):
				return " " + text("r7_event.reroll_repeats", language, fields)
			if fields.has("unchanged"):
				return " " + text("r6_event.reroll_repeats", language, fields)
		"phase":
			var phase_code := str(fields.get("phase", ""))
			if phase_code in ["PREPARATION", "RESOLUTION", "EXPANSION"]:
				return " " + text("r8_phase." + phase_code, language)
		"wave_ended":
			var made: Dictionary = fields.get("produced", {})
			if fields.has("produced") and not made.is_empty():
				var rows: Array = []
				for made_kind: String in made:
					rows.append(
						"%s × %d" % [text_item(made_kind, language), _whole(made[made_kind])]
					)
				return " " + text("r8_event.produced", language, {"items": _list(rows, language)})
		"battle_moved":
			var moved_parts: Array = []
			if fields.has("dormant_crew"):
				moved_parts.append(text("r7_event.battle_crew", language, fields))
			if fields.has("routes"):
				var moved_routes: Array = fields.routes
				moved_parts.append(
					text(
						"r8_event.battle_routes",
						language,
						{"routes": entrance_routes_text(moved_routes, language)}
					)
				)
			var packable: Dictionary = fields.get("pack_up", {})
			if not packable.is_empty():
				moved_parts.append(DiscoveryNotes.pack_up_text(packable, language, text))
			if not moved_parts.is_empty():
				return " " + " ".join(moved_parts)
		"boss_takes_part":
			if str(fields.get("capabilities", "")) != "":
				return " " + text("r20_event.boss_takes_part_mechanics", language, fields)
		"boss_occupies":
			var nap: Dictionary = ActorData.ACTORS.chonkinator.nap
			return (
				" "
				+ text(
					"r7_event.boss_occupies",
					language,
					{"drain": _whole(nap.drain), "interval": _whole(nap.interval)}
				)
			)
		"boss_destroyed":
			if fields.has("floor_number"):
				return " " + text("r11_event.boss_floor", language, fields)
		"wave_earned":
			if fields.has("kills"):
				var arrival_key := (
					"r12_event.arrival_bonus"
					if _whole(fields.get("no_arrival_bonus", 0)) > 0
					else "r12_event.arrival_none"
				)
				fields.arrival = text(arrival_key, language, fields)
				fields.kill_fish = _whole(fields.fish) - 3 - _whole(fields.no_arrival_bonus)
				return " " + text("r11_event.wave_earned", language, fields)
		"crew_assigned":
			if _whole(fields.get("previous", -1)) >= 0:
				return " " + text("r10_event.crew_previous", language, fields)
		"surplus_sold":
			return " " + text("r7_event.surplus", language)
		"delivered":
			var parts: Array = []
			var station_floors: Array = fields.get("floors", [])
			if not station_floors.is_empty():
				var floor_labeller := func(index: int) -> String:
					return text(
						"r10_event.floor_label", language, {"number": index + 1, "index": index}
					)
				var floor_labels: Array = station_floors.map(floor_labeller)
				parts.append(
					text(
						"r7_event.delivered_floors",
						language,
						{"floors": _list(floor_labels, language)}
					)
				)
			var recruits: Array = fields.get("kittens", [])
			if not recruits.is_empty():
				var added := {"kittens": _list(recruits, language)}
				parts.append(text("r7_event.delivered_kittens", language, added))
			if not parts.is_empty():
				return " " + " ".join(parts)
		"storage_expanded":
			if fields.has("capacity"):
				fields.crafted = EconomyData.STORAGE_MILESTONE
				return " " + text("r6_event.storage_gain", language, fields)
		"specialist_joined":
			var source := _specialist_source(str(fields.get("kind", "")))
			if not source.is_empty():
				var detail := " " + text("r6_event.specialist_source", language, {"source": source})
				var trick: Dictionary = EconomyData.SPECIALISTS.get(str(fields.kind), {})
				if trick.has("trick"):
					var trick_text := text("r12_trick." + str(trick.trick), language, trick)
					detail += (
						" " + text("r12_event.specialist_trick", language, {"trick": trick_text})
					)
				return detail
	return ""


## A tick count as seconds at the simulation's 20 ticks per second, with ticks_per_second.
static func tick_seconds(ticks: int) -> Dictionary:
	var per_second := TICKS_PER_SECOND
	return {
		"seconds": snappedf(float(ticks) / per_second, 0.1),
		"ticks": ticks,
		"ticks_per_second": per_second
	}


## The boss actor whose defeat recruits this specialist, or "" for one with no such source.
static func _specialist_source(specialist: String) -> String:
	for actor_id: String in ActorData.ACTORS:
		var actor: Dictionary = ActorData.ACTORS[actor_id]
		if actor.get("reward_specialist", "") == specialist:
			return actor_id
	return ""


## Reply rows: tick, phase, code, positional args, named fields and a localized message.
static func events(rows: Array, language: String) -> Array:
	var result: Array = []
	for row: Event in rows:
		result.append(
			{
				"tick": row.tick,
				"phase": row.phase,
				"code": row.code,
				"args": event_args(row),
				"fields": _event_fields(row),
				"message": event_message(row, language)
			}
		)
	return result


## The latest events as short rows (tick, code, message) for an inspect reply.
static func recent_events(rows: Array[Event], language: String) -> Array:
	var result: Array = []
	for row: Event in rows:
		result.append({"tick": row.tick, "code": row.code, "message": event_message(row, language)})
	return result


static func phase(code: String, language: String) -> String:
	return catalog().text("phase.%s.name" % code, language, {}, code)


static func phase_label(code: String, language: String) -> String:
	return catalog().text("phase.%s.label" % code, language, {}, code)


## One stderr observer line: summary, enemy, crew or command, filled from fields.
static func observer_line(line: String, language: String, fields: Dictionary) -> String:
	return text("observer." + line, language, fields)


static func tick_label(language: String) -> String:
	return text("log.tick", language)


static func _v1_inspection(snapshot: Dictionary, language: String) -> void:
	snapshot.mode_label = text("mode.v1.label", language)
	var phase_code: String = snapshot.phase
	snapshot.phase_label = phase_label(phase_code, language)
	var prices: Dictionary = snapshot.get("prices", {})
	if prices.has("lure"):
		var description := text(
			"element.lure.description",
			language,
			{"per_level": EconomyData.LURE_DELAY_PER_LEVEL, "recharge": EconomyData.LURE_RECHARGE}
		)
		snapshot.item_info = {
			"lure": {"label": text("element.lure.name", language), "description": description}
		}
	if snapshot.phase == "VICTORY":
		snapshot.human = {
			"label": text("boss.human.name", language),
			"op": "human_prestige",
			"description": text("r24_victory.human", language)
		}
	if snapshot.has("dustball"):
		var dustball: Dictionary = snapshot.dustball
		_challenge("great_dustball", dustball, language)
		if dustball.available:
			dustball.op = "challenge_dustball"
	for boss: String in snapshot.get("challenges", {}):
		var challenge: Dictionary = snapshot.challenges[boss]
		_challenge(boss, challenge, language)
	var combat_view: Dictionary = snapshot.get("combat", {})
	var boss: Dictionary = combat_view.get("boss", {})
	if boss.get("kind") == "vacuum":
		boss.label = text("boss.vacuum.name", language)
		var stage: String = boss.stage
		boss.stage_label = text("boss.vacuum.stage." + stage, language)
		if boss.stage == "cord_exposed":
			boss.stage_description = text(
				"boss.vacuum.cord_drain",
				language,
				{"interval": CombatData.VACUUM_CORD_DRAIN_INTERVAL}
			)
			if snapshot.phase == "COMBAT":
				boss.op = "unplug"
		elif boss.stage != "unplugged" and snapshot.phase in ["COMBAT", "PAUSED"]:
			var condition := (
				"event.vacuum_stamina_depleted" if boss.hp == 0 else "boss.vacuum.stamina_remaining"
			)
			boss.stage_description = text(condition, language)


## Labels an optional challenge's inspection view.
static func _challenge(boss: String, view: Dictionary, language: String) -> void:
	view.label = text("boss.%s.name" % boss, language)
	view.status_label = text("boss.%s.status.%s" % [boss, view.status], language)
	view.unlock_description = text(
		"boss.%s.unlock" % boss,
		language,
		{"treats": view.treats_required, "floors": view.get("tier", 1)}
	)
	if view.has("treats_produced"):
		var progress_key := str(view.get("blocker", "progress"))
		if (
			progress_key == "progress"
			and _whole(view.treats_produced) >= _whole(view.treats_required)
		):
			progress_key = "progress_met"
		view.progress_description = text(
			"state_challenge." + progress_key,
			language,
			{
				"produced": view.treats_produced,
				"required": view.treats_required,
				"floors": view.get("tier", 1)
			}
		)
	if view.available:
		view.description = text("boss.%s.ready" % boss, language)


static func _upgrade_quote(quote: Dictionary, language: String) -> void:
	var cost: Dictionary = quote.cost
	_scrap_note(quote, language)
	quote.message = (
		text(
			"quote.upgrade",
			language,
			{
				"kind": quote.kind,
				"floor_number": quote.floor + 1,
				"floor": quote.floor,
				"id": quote.id,
				"next_level": quote.next_level,
				"fish_required": cost.fish.required,
				"fish_available": cost.fish.available,
				"scrap_required": cost.scrap.required,
				"scrap_available": cost.scrap.available
			}
		)
		+ quote.get("scrap_note", "")
	)


static func action_quotes(actions: Array, quotes: Array, language: String) -> Array:
	var by_id := {}
	for quote: Dictionary in quotes:
		by_id[quote.id] = quote
	for action: Dictionary in actions:
		if action.op == "upgrade" and by_id.has(action.id):
			var quote: Dictionary = by_id[action.id]
			_upgrade_quote(quote, language)
			action.quote = quote
	return actions


static func _enemy_name(kind: String, language: String) -> String:
	return catalog().text("enemy.%s.name" % kind, language, {}, kind)


## The display name of a boss body kind such as "boss" (Chonkinator) or "vacuum".
static func text_body(kind: String, language: String) -> String:
	return _body_name(kind, language)


## The name of a boss body or enemy kind: a body's kind (Chonkinator's is "boss") is named by
## its actor, any other kind by its enemy name.
static func _body_name(kind: String, language: String) -> String:
	for actor_id: String in ActorData.ACTORS:
		var actor: Dictionary = ActorData.ACTORS[actor_id]
		if actor.get("body", "") == kind:
			return catalog().text("boss.%s.name" % actor_id, language, {}, kind)
	return _enemy_name(kind, language)


static func inspection(snapshot: Dictionary, language: String) -> Dictionary:
	# The dispatcher passes a fresh inspection snapshot.
	for quote: Dictionary in snapshot.get("upgrade_quotes", []):
		_upgrade_quote(quote, language)
	if snapshot.has("storage"):
		var storage: Dictionary = snapshot.storage
		storage.message = (
			error("storage_full", language, storage)
			if storage.full
			else text("storage.occupancy", language, storage)
		)
		var held: Array = []
		var holds: Dictionary = storage.get("holds", {})
		for kind: String in holds:
			held.append("%s × %d" % [text_item(kind, language), _whole(holds[kind])])
		storage.holds_description = text(
			"state_storage.holds", language, {"items": _list(held, language)}
		)
		if storage.has("upgrade"):
			var storage_upgrade: Dictionary = storage.upgrade
			var storage_scrap: Dictionary = storage_upgrade.scrap
			if _whole(storage_scrap.missing) > 0:
				storage.upgrade.message = text(
					"clarity_storage.scrap_limited",
					language,
					{
						"slots": storage.upgrade.slots,
						"required": storage.upgrade.scrap.required,
						"available": storage.upgrade.scrap.available,
						"stations": _scrap_stations(language)
					}
				)
	if snapshot.has("prestige_remix"):
		var remix: Dictionary = snapshot.prestige_remix
		var spelled := remix.duplicate(true)
		_remix_text(spelled, language)
		remix.description = text("prestige_remix.description", language, spelled)
	if snapshot.has("buffs"):
		# Only active buffs keep an end tick; buff_remaining still lists every kind.
		var tick := _whole(snapshot.get("tick", 0))
		var buffs: Dictionary = snapshot.buffs
		for kind: String in buffs.keys():
			if _whole(buffs[kind]) <= tick:
				buffs.erase(kind)
		snapshot.buffs_note = text("state_buffs.note", language)
	var combat_view: Dictionary = snapshot.get("combat", {})
	var chonk: Dictionary = combat_view.get("boss", {})
	if chonk.get("on_board", true) == false:
		chonk.position_note = text("state_boss.off_board", language)
	if snapshot.has("active_floor"):
		var active: int = snapshot.active_floor
		var note := (
			"handoff_floor_choice_note"
			if snapshot.get("phase") == "FLOOR_CHOICE"
			else "handoff_active_floor_note"
		)
		snapshot.active_floor_note = text(
			note,
			language,
			{
				"floor": active,
				"floor_number": active + 1,
				"next_floor": active + 1,
				"next_floor_number": active + 2
			}
		)
	if snapshot.get("phase") == "FLOOR_CHOICE":
		snapshot.floor_choice_note = text("recheck_floor_choice.stranded", language)
	if snapshot.get("mode") == "v1":
		_v1_inspection(snapshot, language)
	_station_info(snapshot, language)
	if snapshot.has("preview"):
		var preview: Dictionary = snapshot.preview
		if preview.has("budget"):
			preview.budget_note = text("recheck_preview.budget", language, preview)
			var reward_key := (
				"v1_preview.reward" if snapshot.get("mode") == "v1" else "r13_preview.reward"
			)
			preview.reward_note = text(reward_key, language)
		if preview.has("pattern"):
			var pattern: String = preview.pattern
			preview.pattern_label = text("raid." + pattern, language)
		if preview.get("boss") == "Vacuum":
			preview.boss_label = text("boss.vacuum.name", language)
		if preview.has("optional_boss"):
			var optional: Dictionary = preview.optional_boss
			optional.label = text("boss.%s.name" % optional.kind, language)
			var optional_key: String = MECHANICS.get(
				optional.get("mechanics"), "boss.%s.mechanics" % optional.kind
			)
			optional.mechanics = text(optional_key, language, optional)
			BlindNotes.champion_route_note(optional, language, text)
		if preview.has("mechanics"):
			var fields := boss_numbers(language)
			fields.merge(preview, true)
			var mechanics_code: String = preview.mechanics
			var mechanics_key: String = MECHANICS.get(mechanics_code, mechanics_code)
			if mechanics_code == "boss_mechanics" and preview.has("descending"):
				mechanics_key = "boss.chonkinator.mechanics_descending"
			preview.mechanics = text(mechanics_key, language, fields)
			if mechanics_code == "boss_mechanics":
				preview.boss_mechanics = boss_mechanics(language, _whole(fields.stamina))
				var nap_rule: Dictionary = ActorData.ACTORS.chonkinator.nap
				preview.mechanics += (
					" "
					+ text(
						"r7_boss.nap_comfort",
						language,
						{"drain": _whole(nap_rule.drain), "interval": _whole(nap_rule.interval)}
					)
				)
		if snapshot.has("final_wave"):
			var names := {}
			for kind: String in preview.get("types", []):
				names[kind] = _enemy_name(kind, language)
			for spawn: Dictionary in preview.get("schedule", []):
				var spawn_kind: String = spawn.kind
				if not names.has(spawn_kind):
					names[spawn_kind] = _enemy_name(spawn_kind, language)
				spawn.kind_label = names[spawn_kind]
			if not names.is_empty():
				preview.enemy_labels = names
		for kind: String in preview.get("capabilities", {}):
			preview.capabilities[kind] = capability_text(kind, preview.capabilities[kind], language)
		for spawn: Dictionary in preview.get("route", []):
			# Climb previews from before the route carried floor indices numbered floors from 1.
			if not spawn.has("floor_number"):
				spawn.floor_number = spawn.floor
				spawn.floor = _whole(spawn.floor) - 1
			if spawn.has("slot"):
				var slot_key := (
					"state_route.slot" if _whole(spawn.slot) >= 0 else "state_route.no_slot"
				)
				spawn.slot_label = text(
					slot_key,
					language,
					{
						"floor_number": spawn.floor_number,
						"entry": spawn.get("entry", 0),
						"slot": spawn.slot,
						"slot_cell": spawn.get("slot_cell", 0)
					}
				)
	_clarity_inspection(snapshot, language)
	_r4_inspection(snapshot, language)
	_r5_inspection(snapshot, language)
	_r6_inspection(snapshot, language)
	_r7_inspection(snapshot, language)
	_r8_inspection(snapshot, language)
	DiscoveryNotes.inspection(snapshot, language, text, text_item)
	_r10_inspection(snapshot, language)
	_r11_inspection(snapshot, language)
	FloorTraitText.annotate(snapshot, language, catalog())
	BlindNotes.choice_dormant_notes(snapshot, language, text)
	return snapshot


# Clarity copy: help, explained errors, capabilities and the inspection notes game/guide.gd
# adds. Its copy keys start with clarity_ (except the older capability.<code> rows).


## The help reply: the guide's commands and concepts, each with its copy and the names of the
## phases it works in.
static func help(data: Dictionary, language: String) -> Dictionary:
	var result := data.duplicate(true)
	var data_phase: String = data.phase
	result.summary = text(
		"clarity_help.summary", language, {"phase": phase_label(data_phase, language)}
	)
	for command: Dictionary in result.commands:
		var command_op: String = command.op
		command.description = text(
			"clarity_help.command." + command_op,
			language,
			{
				"reroll": EconomyData.REROLL_PRICE,
				"lapse": EconomyData.RESERVE_LAPSE_WAVES,
				"max_level": EconomyData.MAX_EQUIPMENT_LEVEL,
				"base": EconomyData.PACK_UP_BASE_SCRAP,
				"per_level": EconomyData.PACK_UP_SCRAP_PER_LEVEL
			}
		)
		var name_phase := func(code: String) -> String: return phase_label(code, language)
		var command_phases: Array = command.phases
		command.phase_names = command_phases.map(name_phase)
		if command.has("kind_phases"):
			var named := {}
			var kind_phases: Dictionary = command.kind_phases
			for kind: String in kind_phases:
				var kind_codes: Array = kind_phases[kind]
				named[kind] = kind_codes.map(name_phase)
			command.kind_phases = named
	var concepts := {}
	var phase_fields := {}
	for code: String in PHASES:
		phase_fields[code.to_lower()] = phase_label(code, language)
	for concept: String in data.concepts:
		concepts[concept] = text(
			"clarity_help.concept." + concept,
			language,
			phase_fields.merged(
				{
					"scrap": text_item("scrap", language),
					"unit": SimCombat.MOVEMENT_UNIT,
					"base": CombatData.WAVE_BUDGET_BASE,
					"per_wave": CombatData.WAVE_BUDGET_PER_WAVE,
					"slowdown_from": CombatData.FINAL_WAVE,
					"sushi_every": EconomyData.KITCHEN_SUSHI_EVERY,
					"catnip_every": EconomyData.RANGER_CATNIP_EVERY,
					"relocate_every": 4,
					"slow_every": 2,
					"station_every": EconomyData.STATION_UPGRADE_EVERY,
					"station_max": EconomyData.STATION_MAX_LEVEL,
					"max": TowerData.MAX_COMFORT,
					"lapse": EconomyData.RESERVE_LAPSE_WAVES,
					"scrap_stations": _scrap_stations(language),
					"station_list": StationNotes.list(language, text, catalog().has),
					"veteran_xp": EconomyData.VETERAN_XP,
					"shop_offers": TowerData.SHOP_OFFERS,
					"max_level": EconomyData.MAX_EQUIPMENT_LEVEL,
					"lookout_max": _whole(EconomyData.OUTPUTS.intel.max),
					"milestone_a": EconomyData.comfort_milestone(0),
					"milestone_b": EconomyData.comfort_milestone(1),
					"milestone_c": EconomyData.comfort_milestone(2)
				}
			)
		)
	for appended: Array in [
		["cells", "r7_help.cells"],
		["units", "r7_help.units"],
		["stations", "r7_help.stations"],
		["placement", "r7_help.placement"],
		["glossary", "r7_help.glossary"],
		["units", "r8_help.units"],
		["glossary", "r8_help.glossary"],
		["shop", "r8_help.shop"],
		["boss", "r8_help.boss"],
		["floor_choice", "r8_help.floor_choice"],
		["floors", "r8_help.floors"],
		["boss", "r9_help.boss"],
		["glossary", "r9_help.capabilities"],
		["glossary", "r10_help.terms"],
		["glossary", "r11_help.terms"],
		["glossary", "r11_inspect.labels"],
		["glossary", "r11_inspect.storage"],
		["glossary", "r11_inspect.achievements"],
		["glossary", "r12_help.spawn"],
		["glossary", "r12_help.injury"],
		["glossary", "r13_help.terms"]
	]:
		var concept_id: String = appended[0]
		var appended_key: String = appended[1]
		if concepts.has(concept_id):
			concepts[concept_id] += (
				" "
				+ text(
					appended_key,
					language,
					{
						"shop_offers": TowerData.SHOP_OFFERS,
						"window": CombatData.SPAWN_WINDOW,
						"recovery": EconomyData.RECOVERY_TICKS,
						"ward": EconomyData.INFIRMARY_TICKS
					}
				)
			)
	var fresh_percent := _whole(data.get("fresh_floor_percent", 100))
	if fresh_percent < 100:
		concepts.budget += (
			" "
			+ text(
				"r5_budget.fresh",
				language,
				{
					"first": TowerData.WAVES_PER_FLOOR + 1,
					"per_floor": TowerData.WAVES_PER_FLOOR,
					"percent": fresh_percent,
					"ramp": CombatData.FRESH_FLOOR_RAMP_WAVES
				}
			)
		)
	result.concepts = concepts
	result.args_note = text("r13_help.args", language)
	var phase_rows: Array = []
	for code: String in PHASES:
		phase_rows.append(
			{
				"phase": code,
				"label": phase_label(code, language),
				"description": text("r5_phase." + code, language)
			}
		)
	result.phases = phase_rows
	return result


## The sections a topic request can name, besides each concept id.
const HELP_SECTIONS := ["commands", "concepts", "glossary", "phases"]


## The help reply for a request. By default it is short: the commands with their arguments and
## phases, and the names and sizes of the sections. A topic returns one section (commands,
## concepts, glossary, phases) or one concept note by id; full returns everything. Returns
## {"result": reply} or {"error": code, "details": {...}} for a topic help does not have.
static func help_reply(data: Dictionary, language: String, topic: String, full: bool) -> Dictionary:
	var whole := help(data, language)
	if full:
		return {"result": whole}
	var concepts: Dictionary = whole.concepts
	var notes := concepts.duplicate()
	notes.erase("glossary")
	var args_note := text("r13_help.args", language)
	var sections := {
		"commands": {"commands": whole.commands, "args_note": args_note},
		"concepts": {"concepts": notes},
		"glossary": {"glossary": concepts.get("glossary", "")},
		"phases": {"phases": whole.phases}
	}
	if topic.is_empty():
		var topics: Array = []
		for section: String in HELP_SECTIONS:
			topics.append({"topic": section, "bytes": JSON.stringify(sections[section]).length()})
		for concept: String in concepts:
			if concept != "glossary":
				topics.append({"topic": concept, "bytes": str(concepts[concept]).length()})
		var short_commands: Array = []
		var whole_commands: Array = whole.commands
		for command: Dictionary in whole_commands:
			var short := {
				"op": command.op,
				"now": command.now,
				"args": command.args,
				"phases": command.phase_names
			}
			if command.has("kind_phases"):
				short.kind_phases = command.kind_phases
			short_commands.append(short)
		return {
			"result":
			{
				"phase": whole.phase,
				"summary": whole.summary,
				"commands": short_commands,
				"args_note": args_note,
				"topics": topics,
				"topics_note": text("r10_help.topics_note", language),
				"full_bytes": JSON.stringify(whole).length(),
			}
		}
	if sections.has(topic):
		var picked: Dictionary = sections[topic]
		var section := picked.duplicate()
		section.topic = topic
		section.phase = whole.phase
		return {"result": section}
	if concepts.has(topic):
		return {"result": {"topic": topic, "phase": whole.phase, "text": concepts[topic]}}
	var names: Array = HELP_SECTIONS.duplicate()
	for concept: String in concepts:
		if not names.has(concept):
			names.append(concept)
	return {"error": "unknown_topic", "details": {"topic": topic, "topics": names}}


## The stamina numbers a boss's mechanics copy names, from the definitions: what weapon hits,
## structures the boss collides with, the nap drain and the laser pointer take off it.
static func boss_numbers(language: String) -> Dictionary:
	var weapons: Array = []
	for kind: String in CombatData.WEAPONS:
		var weapon: Dictionary = CombatData.WEAPONS[kind]
		weapons.append("%s %d" % [text_item(kind, language), _whole(weapon.damage)])
	var contact: Dictionary = ActorData.ACTORS.chonkinator.contact
	var obstacles: Array = []
	var obstacle_kinds: Array[String] = ["wall", "cannon", "sling", "ballista", "wrapper", "mine"]
	for kind: String in obstacle_kinds:
		obstacles.append("%s %d" % [text_item(kind, language), _contact_cost(kind, contact)])
	var low := 1_000_000
	var high := 0
	var resistance: Dictionary = contact.resistance
	for kind: String in EconomyData.station_kinds():
		var cost := _whole(resistance.get(kind, contact.default_resistance))
		low = mini(low, cost)
		high = maxi(high, cost)
	var nap: Dictionary = ActorData.ACTORS.chonkinator.nap
	return {
		"stamina": CombatData.BOSS_STAMINA,
		"weapons": ", ".join(weapons),
		"per_level": CombatData.DAMAGE_PER_LEVEL,
		"power": CombatData.POWER_EXTRA_DAMAGE,
		"obstacles": ", ".join(obstacles),
		"low": low,
		"high": high,
		"level_step": _whole(contact.per_level),
		"load": _whole(contact.load),
		"nap_drain": _whole(nap.drain),
		"nap_interval": _whole(nap.interval),
		"laser": CombatData.LASER_CHASE_STAMINA,
		"laser_ticks": CombatData.LASER_CHASE_TICKS
	}


## The stamina a level 1 structure costs the climbing boss on contact: its resistance, the
## extra damage of a trap that adds some, and a trap's blast on the boss.
static func _contact_cost(kind: String, contact: Dictionary) -> int:
	var traits := EconomyData.element(kind)
	var resistance: Dictionary = contact.resistance
	var cost := (
		_whole(resistance.get(kind, contact.default_resistance))
		+ _whole(traits.get("boss_contact_damage", 0))
	)
	if traits.get("boss_contact_triggers", false):
		for effect: Dictionary in traits.get("on_enter", []):
			if effect.effect == "damage_area":
				cost += _whole(effect.base) + _whole(effect.per_level)
	return cost


## A full sentence for an error whose details say more than its code, or "".
static func _explained_error(code: String, language: String, details: Dictionary) -> String:
	var noted := ErrorNotes.explain(code, language, details, text)
	if not noted.is_empty():
		return noted
	details = ErrorNotes.sent_values(code, details)
	match code:
		"wrong_phase":
			var phases: Array = details.get("phases", [])
			if phases.is_empty():
				return ""
			var op := str(details.op)
			if details.has("kind"):
				op += " " + str(details.kind)
			var label_phase := func(phase_code: String) -> String:
				return phase_label(phase_code, language)
			var phase_fields := {
				"op": op,
				"phases": _list(phases.map(label_phase), language),
				"phase": phase_label(str(details.phase), language)
			}
			var idle := str(details.phase) == "CONCLAVE" and str(details.op) in CLOCK_OPS
			var wrong_key := "clarity_error.wrong_phase"
			if idle:
				wrong_key = "clarity_error.wrong_phase.conclave_idle"
			return text(wrong_key, language, phase_fields)
		"already_assigned":
			if details.get("kitten") == -1:
				return text("clarity_error.already_assigned.none", language, details)
			return ""
		"unknown_command":
			var fields := {"op": str(details.get("op"))}
			if details.has("suggestion"):
				fields.suggestion = details.suggestion
				return text("clarity_error.unknown_command.suggestion", language, fields)
			return text("clarity_error.unknown_command.named", language, fields)
		"invalid_attachment":
			var free: Array = details.get("free_slots", [])
			var key := (
				"clarity_error.invalid_attachment"
				if not free.is_empty()
				else "clarity_error.invalid_attachment.full"
			)
			var message := text(
				key,
				language,
				{
					"kind": details.kind,
					"last_slot": details.last_slot,
					"free": _list(free, language)
				}
			)
			var elsewhere: Array = details.get("other_floors", [])
			var others: Array = []
			for other: Dictionary in elsewhere:
				var open_slots: Array = other.free_slots
				var open_fields := {
					"floor_number": other.floor_number, "free": _list(open_slots, language)
				}
				others.append(text("r4_error.free_on", language, open_fields))
			if details.get("station", false) == true:
				var floors_text := _list(others, language)
				message += " " + text("r4_error.free_elsewhere", language, {"floors": floors_text})
			return message
		"occupied":
			if not details.has("holder_kind"):
				return ""
			return text("clarity_error.occupied", language, details)
		"invalid_tile":
			if details.get("station", true):
				return ""
			var tile_key := "clarity_error.invalid_tile"
			var cell_kind := str(details.get("cell_kind", ""))
			if not cell_kind.is_empty() and catalog().has(tile_key + "." + cell_kind, language):
				tile_key += "." + cell_kind
			return text(tile_key, language, details)
		"no_element":
			var stored: Array = []
			for kind: String in details.get("inventory", {}):
				stored.append(
					"%s × %d" % [text_item(kind, language), _whole(details.inventory[kind])]
				)
			var key := (
				"clarity_error.no_element"
				if details.get("known", true)
				else "clarity_error.no_element.unknown"
			)
			if str(details.kind).strip_edges().is_empty():
				key = "clarity_error.no_element.missing"
			var message := text(
				key, language, {"kind": details.kind, "stored": _list(stored, language)}
			)
			var placed_rows: Array = details.get("placed", [])
			var placed: Array = []
			for row: Dictionary in placed_rows:
				placed.append(text("r4_error.placed_on", language, row))
			if not placed.is_empty():
				var where := {"kind": details.kind, "where": _list(placed, language)}
				message += " " + text("r4_error.placed", language, where)
			var similar := ErrorNotes.similar_kinds(str(details.kind), language, text_item)
			if not similar.is_empty() and not details.get("known", true):
				message += " " + text("r8_error.similar_kinds", language, {"kinds": similar})
			return message
		"unmanned_type":
			var manned_kinds: Array = details.get("manned", [])
			var manned: Array = manned_kinds.map(
				func(kind: String) -> String: return text_item(kind, language)
			)
			return text(
				"clarity_error.unmanned_type",
				language,
				{"kind": details.kind, "manned": _list(manned, language)}
			)
		"invalid_element":
			return BlindNotes.lost_element_text(details, language, text, text_item, _body_name)
		"invalid_offer":
			return BlindNotes.offer_error(details, language, text, _list)
		"insufficient_fish":
			if details.has("fish"):
				var fish_fields: Dictionary = details.fish
				return text("clarity_error.insufficient_fish", language, fish_fields)
	return ""


## Entrances with their shortest route lengths as one phrase, such as "main entrance at cell
## 30: 41 steps; flank entrance at cell 12: 38 steps".
static func entrance_routes_text(rows: Array, language: String) -> String:
	var parts: Array = []
	for row: Dictionary in rows:
		var steps := _whole(row.steps)
		parts.append(
			text(
				"r8_route.entrance_closed" if steps < 0 else "r8_route.entrance",
				language,
				{
					"kind": text("r8_route.kind." + str(row.kind), language),
					"entry": _whole(row.entry),
					"steps": maxi(steps, 0)
				}
			)
		)
	return "; ".join(parts)


## An element, consumable or output kind's display name.
static func text_item(kind: String, language: String) -> String:
	return catalog().format("{kind:item}", language, {"kind": kind})


## Items joined for a sentence, or the locale's word for none.
static func _list(items: Array, language: String) -> String:
	if items.is_empty():
		return text("clarity_word.none", language)
	return ", ".join(items.map(func(item: Variant) -> String: return str(item)))


## The stations whose production includes scrap, by display name.
static func _scrap_stations(language: String) -> String:
	var names: Array = []
	for kind: String in EconomyData.ELEMENTS:
		if EconomyData.station(kind).get("output") == "scrap":
			names.append(text_item(kind, language))
	return _list(names, language)


## Marks what holds an upgrade quote back, with a note when only scrap does while fish suffices.
static func _scrap_note(quote: Dictionary, language: String) -> void:
	var cost: Dictionary = quote.cost
	quote.floor_number = _whole(quote.floor) + 1
	var fish_short: bool = cost.fish.missing > 0
	var scrap_short: bool = cost.scrap.missing > 0
	quote.limited_by = (
		"both"
		if fish_short and scrap_short
		else "fish" if fish_short else "scrap" if scrap_short else ""
	)
	if quote.limited_by == "scrap":
		quote.scrap_note = (
			" "
			+ text(
				"clarity_quote.scrap_limited",
				language,
				{"missing": cost.scrap.missing, "stations": _scrap_stations(language)}
			)
		)


## A wave preview's capability codes for one kind as one description. Previews saved before
## kinds had several codes hold a single code.
static func capability_text(kind: String, codes: Variant, language: String) -> String:
	var parts: Array = []
	for code: String in [codes] if codes is String else codes:
		var fields := capability_fields(kind, code)
		if fields.has("consumables"):
			var held: Array = fields.consumables
			fields.items = _list(
				held.map(func(item: String) -> String: return text_item(item, language)), language
			)
		if fields.has("kinds"):
			var trap_kinds: Array = fields.kinds
			fields.traps = _list(
				trap_kinds.map(func(trap: String) -> String: return text_item(trap, language)),
				language
			)
		parts.append(text(capability_key(code, language), language, fields))
	return "; ".join(parts)


## The copy key of a capability code: the older capability.<code> rows, else
## clarity_capability.<code>.
static func capability_key(code: String, language: String) -> String:
	var key := "capability." + code
	return key if catalog().has(key, language) else "clarity_capability." + code


## The numbers a capability's copy names, from the enemy's definition.
static func capability_fields(kind: String, code: String) -> Dictionary:
	if ActorData.ACTORS.has(kind) and not CombatData.ENEMIES.has(kind):
		return ActorData.capability_fields(kind, code)
	var enemy: Dictionary = CombatData.enemy(kind)
	if code.begins_with("ability_"):
		var fields: Dictionary = CombatData.ability(kind, code.trim_prefix("ability_")).duplicate()
		if fields.has("every"):
			fields.step = _whole(fields.every) + 1
		return fields
	match code:
		"steals_fish":
			return {"steals_fish": enemy.steals_fish}
		"splits_on_defeat":
			return enemy.on_death.split
		"fragment":
			return {"parent": CombatData.fragment_parent(kind)}
	return {}


## Copy for the notes game/guide.gd adds to an inspection.
static func _clarity_inspection(snapshot: Dictionary, language: String) -> void:
	for offer: Dictionary in snapshot.get("shop_offers", []):
		offer.label = (
			text("clarity_shop.sold", language)
			if offer.status == "sold"
			else text("clarity_shop.for_sale", language, offer)
		)
		if offer.get("slots_free", 1) == 0:
			offer.slots_note = text("r9_shop.no_slot", language)
	for offer: Dictionary in snapshot.get("reserved_offers", []):
		offer.label = text("clarity_shop.reserved", language, offer)
	for boss: String in snapshot.get("challenges", {}):
		var view: Dictionary = snapshot.challenges[boss]
		if view.has("stakes"):
			var stakes: Dictionary = view.stakes
			view.stakes_description = EventNotes.stakes_text(stakes, language, text)
	if snapshot.has("floor_choice_guide"):
		var guide: Dictionary = snapshot.floor_choice_guide
		guide.description = text("clarity_choice.description", language)
		var guide_rows: Array = guide.options
		var lengths: Array = guide_rows.map(
			func(option: Dictionary) -> int: return _whole(option.shortest_path)
		)
		var range_fields := {"low": lengths.min(), "high": lengths.max()}
		for option: Dictionary in guide.options:
			var difficulty: String = option.difficulty
			var label_fields := range_fields.duplicate()
			label_fields.shortest_path = option.shortest_path
			option.difficulty_label = text(
				"clarity_choice.difficulty." + difficulty, language, label_fields
			)
			option.description = text("clarity_choice.option", language, option)
			var option_routes: Array = option.get("entrance_routes", [])
			option.entrance_routes_description = entrance_routes_text(option_routes, language)
		var choices: Array = snapshot.get("choices", [])
		var next_floor_number: int = _whole(snapshot.get("active_floor", 0)) + 2
		var guide_options: Array = guide.options
		for index in range(mini(choices.size(), guide_options.size())):
			var layout: Dictionary = choices[index]
			var option: Dictionary = guide_options[index]
			layout.floor_number = next_floor_number
			layout.shortest_path = option.shortest_path
			layout.difficulty = option.difficulty
			layout.difficulty_label = option.difficulty_label
			layout.entrance_routes = option.get("entrance_routes", [])
	if snapshot.has("window_entries"):
		snapshot.window_entries_description = text("clarity_inspect.window_entries", language)


## What each item the player has, sees or has placed does: stations, weapons, walls, traps.
static func _station_info(snapshot: Dictionary, language: String) -> void:
	var kinds := {}
	for kind: String in snapshot.get("prices", {}):
		kinds[kind] = true
	for kind: String in snapshot.get("inventory", {}):
		kinds[kind] = true
	for floor: Dictionary in snapshot.get("floors", []):
		for element: Dictionary in floor.get("elements", []):
			kinds[element.kind] = true
	var info: Dictionary = snapshot.get("item_info", {})
	var shop_prices: Dictionary = snapshot.get("prices", {})
	for kind: String in kinds:
		var station: Dictionary = EconomyData.station(kind)
		if station.is_empty():
			if not info.has(kind) and EconomyData.ELEMENTS.has(kind):
				var description := ItemNotes.description(
					kind, language, text, text_item, _contact_cost, shop_prices
				)
				if not description.is_empty():
					info[kind] = {
						"kind": kind, "label": text_item(kind, language), "description": description
					}
			continue
		var station_text := StationNotes.description(kind, language, text, catalog().has)
		if station_text.is_empty():
			continue
		info[kind] = {"kind": kind, "label": text_item(kind, language), "description": station_text}
	if not info.is_empty():
		snapshot.item_info = info


## Round 4 copy: the wave number's meaning, history rows with the boss outcome, a boss that
## occupies the Nap Spot, descriptions of every consumable, kitten ranks and posts, comfort
## milestone progress, comfort drains, floor slot summaries and preview labels.
static func _r4_inspection(snapshot: Dictionary, language: String) -> void:
	if snapshot.has("active_floor"):
		var active: int = snapshot.active_floor
		snapshot.active_floor_number = active + 1
	if snapshot.has("wave"):
		snapshot.wave_note = text(
			"r4_inspect.wave_note",
			language,
			{"wave": snapshot.wave, "settled": snapshot.get("settled_wave", 0)}
		)
	var history: Array = snapshot.get("history", [])
	for row: Dictionary in history:
		var outcome: String = row.get("boss", "")
		if not outcome.is_empty():
			row.boss_label = text("r4_history.boss." + outcome, language)
	var combat_view: Dictionary = snapshot.get("combat", {})
	var more_bosses: Array = combat_view.get("more_bosses", [])
	var bodies: Array = [combat_view.get("boss", {})] + more_bosses
	for body: Dictionary in bodies:
		if body.has("kind"):
			body.kind_label = _body_name(str(body.kind), language)
		if body.get("occupying", false) == true:
			var nap: Dictionary = ActorData.ACTORS.chonkinator.nap
			body.status_label = text(
				"r4_boss.occupying",
				language,
				{"drain": _whole(nap.drain), "interval": _whole(nap.interval)}
			)
	_r4_comfort_drains(snapshot, language)
	_r4_consumables(snapshot, language)
	if snapshot.has("kittens"):
		var xp_fields := {"veteran_xp": EconomyData.VETERAN_XP}
		snapshot.kitten_info = {
			"rookie": text("r4_kitten.rank.rookie", language, xp_fields),
			"veteran": text("r4_kitten.rank.veteran", language, xp_fields),
			"regular": text("r4_kitten.role.regular", language),
			"specialist": text("r4_kitten.role.specialist", language, xp_fields)
		}
		EventNotes.add_breeds(snapshot, language, text)
	var achievements: Dictionary = snapshot.get("achievements", {})
	if achievements.has("comfort_milestone_progress"):
		var progress: Dictionary = achievements.comfort_milestone_progress
		var key := "r4_milestone.next" if progress.has("next_at") else "r4_milestone.none"
		var description := text(key, language, progress)
		if progress.get("specialist", false) == true:
			description += " " + text("r4_milestone.specialist", language)
		progress.description = description
	var floors: Array = snapshot.get("floors", [])
	for index in range(floors.size()):
		var floor_view: Dictionary = floors[index]
		if not floor_view.has("station_slots"):
			continue
		var slots: Dictionary = floor_view.station_slots
		var free: Array = slots.free
		floor_view.station_slots_description = text(
			"r4_floor.slots",
			language,
			{
				"used": slots.used,
				"total": slots.total,
				"free": _list(free, language),
				"floor_number": index + 1
			}
		)
	EventNotes.training_rows(floors, language, text)
	if snapshot.has("preview"):
		_r4_preview(snapshot, language)


## Round 5 copy: the stock and reroll notes, stored items with no cell, occupancy, enemy kind
## names, the budget rule, floor choice indexes, the route slot note and action costs.
static func _r5_inspection(snapshot: Dictionary, language: String) -> void:
	if snapshot.has("stock"):
		snapshot.stock_note = text(
			"r5_inspect.stock_note", language, {"scrap": text_item("scrap", language)}
		)
	if snapshot.has("shop_offers"):
		snapshot.reroll_price = EconomyData.REROLL_PRICE
		snapshot.reroll_note = text(
			"r5_inspect.reroll", language, {"price": EconomyData.REROLL_PRICE}
		)
	var storage: Dictionary = snapshot.get("storage", {})
	var stuck: Array = storage.get("unplaceable", [])
	for entry: Dictionary in stuck:
		var line := text("r5_storage.unplaceable", language, entry)
		line += EventNotes.slot_holders(entry.get("slot_holders", []), language, text)
		var elsewhere: Array = entry.get("floors_with_room", [])
		if not elsewhere.is_empty():
			var room_labeller := func(index: int) -> String:
				return text(
					"r10_event.floor_label", language, {"number": index + 1, "index": index}
				)
			var labels: Array = elsewhere.map(room_labeller)
			line += (
				" " + text("r5_storage.elsewhere", language, {"floors": _list(labels, language)})
			)
		var reason := str(entry.get("reason", ""))
		if not reason.is_empty():
			line += " " + text("r6_storage." + reason, language, entry)
		entry.description = line
	var floors: Array = snapshot.get("floors", [])
	if not floors.is_empty():
		snapshot.floors_note = text("r5_floors.note", language)
	for floor_view: Dictionary in floors:
		if floor_view.has("station_slots"):
			var slots: Dictionary = floor_view.station_slots
			if _whole(slots.total) > 0:
				floor_view.station_slots_description += (
					" " + text("r5_floor.slot_cells", language, {"total": slots.total})
				)
	var combat_view: Dictionary = snapshot.get("combat", {})
	var enemies: Array = combat_view.get("enemies", [])
	for enemy: Dictionary in enemies:
		enemy.kind_label = _enemy_name(str(enemy.kind), language)
	if not enemies.is_empty():
		combat_view.enemies_note = text("r5_combat.enemies_note", language)
	var choices: Array = snapshot.get("choices", [])
	var next_index: int = _whole(snapshot.get("active_floor", 0)) + 1
	for choice: Dictionary in choices:
		choice.floor = next_index
	if snapshot.has("preview"):
		_r5_preview(snapshot, language)


static func _r5_preview(snapshot: Dictionary, language: String) -> void:
	var preview: Dictionary = snapshot.preview
	var labels := {}
	var types: Array = preview.get("types", [])
	var kinds: Array = types.duplicate()
	var schedule: Array = preview.get("schedule", [])
	for spawn: Dictionary in schedule:
		if not kinds.has(spawn.kind):
			kinds.append(spawn.kind)
	var capabilities: Dictionary = preview.get("capabilities", {})
	for kind: String in capabilities:
		if not kinds.has(kind) and CombatData.ENEMIES.has(kind):
			kinds.append(kind)
	for kind: String in kinds:
		labels[kind] = _enemy_name(kind, language)
	if not labels.is_empty():
		preview.enemy_labels = labels
	if preview.has("budget"):
		var note: String = preview.budget_note + BlindNotes.budget_growth(preview, language, text)
		var percent := _whole(preview.get("fresh_floor_percent", 100))
		var first_percent := _whole(preview.get("fresh_floor_first_percent", 100))
		var ramp: int = CombatData.FRESH_FLOOR_RAMP_WAVES
		if first_percent < 100:
			note += (
				" "
				+ text(
					"r5_budget.fresh",
					language,
					{
						"first": TowerData.WAVES_PER_FLOOR + 1,
						"per_floor": TowerData.WAVES_PER_FLOOR,
						"percent": first_percent,
						"ramp": ramp
					}
				)
			)
		if preview.get("fresh_floor", false) == true:
			note += (
				" "
				+ text(
					"r5_budget.this_wave",
					language,
					{
						"floor_number": _whole(snapshot.get("active_floor", 0)) + 1,
						"percent": percent,
						"ramp": ramp,
						"regular": preview.get("regular_budget", 0)
					}
				)
			)
		preview.budget_note = note
	if preview.has("route"):
		preview.route_note = text("r5_route.note", language)


## Round 6 notes: what the preview shows at each lookout level, what a boss row's hp counts, how
## a floor choice's numbers are counted, the crew in numbers and the tiles enemies walk on.
static func _r6_inspection(snapshot: Dictionary, language: String) -> void:
	if snapshot.has("preview"):
		var preview: Dictionary = snapshot.preview
		preview.lookout_note = text(
			"r6_preview.lookout",
			language,
			{
				"lookout": _whole(snapshot.get("lookout", 0)),
				"lookout_max": _whole(EconomyData.OUTPUTS.intel.max)
			}
		)
	var combat_view: Dictionary = snapshot.get("combat", {})
	var boss: Dictionary = combat_view.get("boss", {})
	if not boss.is_empty():
		boss.hp_note = text("r6_boss.hp", language)
	var choices: Array = snapshot.get("choices", [])
	if not choices.is_empty() and snapshot.get("phase") == "FLOOR_CHOICE":
		snapshot.choices_note = text("r6_choice.note", language)
	if snapshot.has("floor_choice_guide"):
		var guide: Dictionary = snapshot.floor_choice_guide
		var options: Array = guide.get("options", [])
		var equal := true
		for option: Dictionary in options:
			if option.shortest_path != options[0].shortest_path:
				equal = false
		if equal:
			for option: Dictionary in options:
				option.difficulty_label = text("r6_choice.same_path", language)
				option.description = text("clarity_choice.option", language, option)
			for layout: Dictionary in choices:
				layout.difficulty_label = text("r6_choice.same_path", language)


## Round 7 notes: the crew counted by floor, upgrade prices on placed items, where tile traps
## act, what a boss wave's preview leaves out and which route each enemy kind takes.
static func _r7_inspection(snapshot: Dictionary, language: String) -> void:
	var crew: Dictionary = snapshot.get("crew_summary", {})
	if crew.has("at_posts_active_floor"):
		crew.description = text(
			"r7_inspect.crew",
			language,
			{
				"kittens": crew.kittens,
				"active": crew.at_posts_active_floor,
				"dormant": crew.at_posts_dormant_floors,
				"idle": crew.idle,
				"injured": crew.injured
			}
		)
	var floors: Array = snapshot.get("floors", [])
	var priced := false
	for floor_view: Dictionary in floors:
		for element: Dictionary in floor_view.get("elements", []):
			priced = priced or element.has("upgrade_fish")
	if priced:
		snapshot.upgrade_prices_note = text(
			"r7_inspect.upgrade_note", language, {"max_level": EconomyData.MAX_EQUIPMENT_LEVEL}
		)
	if snapshot.has("choices_note"):
		snapshot.choices_note += " " + text("r7_inspect.choice_index", language)
	var info: Dictionary = snapshot.get("item_info", {})
	for kind: String in [
		"mine",
		"wrapper",
		"lure",
		"spring_paw",
		"cucumber",
		"scratching_post",
		"pillow_wall",
		"tunnel"
	]:
		if info.has(kind):
			var entry: Dictionary = info[kind]
			entry.description = str(entry.description) + " " + text("r7_item.tile_effect", language)
	if not snapshot.has("preview"):
		return
	var preview: Dictionary = snapshot.preview
	if preview.has("boss") and not preview.has("budget"):
		preview.regular_enemies_note = text(
			"r7_preview.boss_wave", language, {"boss": str(preview.boss)}
		)
	if preview.has("enemy_labels"):
		var labels: Dictionary = preview.enemy_labels
		var route_types := {}
		for kind: String in labels:
			route_types[kind] = str(CombatData.enemy(kind).get("route", "basic"))
		preview.route_types = route_types
		if preview.has("route_note"):
			preview.route_note += " " + text("r7_preview.route_types", language)
		else:
			preview.route_types_note = text("r7_preview.route_types", language)


## Round 8 notes: the alerts as sentences, what the preview describes and what each enemy kind
## costs and does on arrival, what treats and xp are.
static func _r8_inspection(snapshot: Dictionary, language: String) -> void:
	if snapshot.has("choices_note"):
		snapshot.choices_note += " " + text("r8_choice.terms", language)
	var alerts: Array = snapshot.get("alerts", [])
	for alert: Dictionary in alerts:
		var fields := alert.duplicate()
		if alert.code == "consumables_in_stock":
			var held: Array = []
			var stock: Dictionary = alert.stock
			var stackable: Dictionary = snapshot.get("max_stacks", {})
			for kind: String in stock:
				var line := "%s × %d" % [text_item(kind, language), _whole(stock[kind])]
				if stackable.has(kind):
					var rule := DiscoveryNotes.stacking_rule(kind, language, text, text_item)
					line += ": " + rule.trim_suffix(".")
				held.append(line)
			fields.items = _list(held, language)
		if alert.code in ["weapons_unmanned", "boss_route_unmanned", "active_floor_unarmed"]:
			fields.floor_number = _whole(alert.floor) + 1
		if alert.code == "vacuum_cord_exposed":
			fields.floor_number = _whole(alert.floor) + 1
		if alert.code in ["weapons_unmanned", "boss_route_unmanned"]:
			var unmanned_ids: Array = alert.ids
			fields.ids = _list(unmanned_ids, language)
		fields.max = TowerData.MAX_COMFORT
		var alert_key := "r9_alert." if alert.code == "boss_route_unmanned" else "r8_alert."
		alert.message = text(alert_key + str(alert.code), language, fields)
		if alert.has("comfort_lasts_ticks"):
			var lasts_ticks: int = alert.comfort_lasts_ticks
			var lasts_seconds := maxi(1, roundi(float(lasts_ticks) / TICKS_PER_SECOND))
			alert.comfort_lasts_seconds = lasts_seconds
			alert.message += (
				" " + text("r8_alert.boss_comfort_lasts", language, {"seconds": lasts_seconds})
			)
		if alert.has("injured_until"):
			alert.message += EventNotes.crew_reasons(alert, language, text)
		if alert.has("capabilities"):
			# The codes are the boss's own mechanics, spelled out as in the wave preview.
			var boss_kind := str(alert.kind)
			alert.capabilities = capability_text(boss_kind, alert.capabilities, language)
			alert.message += (
				" "
				+ text(
					"r20_alert.mechanics",
					language,
					{"kind": boss_kind, "capabilities": alert.capabilities}
				)
			)
		for boss_stock: String in ["acts_on", "ignored_by"]:
			if alert.has(boss_stock):
				var boss_held: Array = []
				var boss_items: Dictionary = alert[boss_stock]
				for kind: String in boss_items:
					boss_held.append(
						"%s × %d" % [text_item(kind, language), _whole(boss_items[kind])]
					)
				fields.items = _list(boss_held, language)
				alert.message += " " + text("r10_alert." + boss_stock, language, fields)
	if snapshot.has("alerts"):
		snapshot.alerts_note = text("r8_inspect.alerts_note", language)
	var preview: Dictionary = snapshot.get("preview", {})
	if preview.has("wave"):
		preview.wave_note = text("r8_preview.wave", language, {"wave": preview.wave})
	var labels: Dictionary = preview.get("enemy_labels", {})
	if not labels.is_empty():
		var facts := {}
		for kind: String in labels:
			var traits := CombatData.enemy(kind)
			var row := {"budget_cost": _whole(traits.get("cost", 0))}
			row.comfort_on_arrival = _whole(traits.get("leak", 0))
			if traits.has("steals_fish"):
				row.fish_stolen_on_arrival = _whole(traits.steals_fish)
			var settle: Dictionary = CombatData.ability(kind, "settle_in")
			if not settle.is_empty():
				row.settled_drain = {
					"comfort": _whole(settle.drain), "every_ticks": _whole(settle.interval)
				}
			facts[kind] = row
		preview.enemy_facts = facts
		preview.enemy_facts_note = text("r8_preview.enemy_facts", language)


## Round 10 notes: what a shop offer's slots_free and the storage's deliveries mean, the
## stations a run starts with, what the combat block holds between waves and the route and name
## of each enemy kind beside its facts.
static func _r10_inspection(snapshot: Dictionary, language: String) -> void:
	var floors: Array = snapshot.get("floors", [])
	if snapshot.has("shop_offers"):
		snapshot.shop_offers_note = text("r10_inspect.shop_offers", language)
	if snapshot.has("storage") and not floors.is_empty():
		var storage: Dictionary = snapshot.storage
		var newest := floors.size() - 1
		storage.note = text(
			"r10_inspect.storage_note", language, {"floor_number": newest + 1, "floor": newest}
		)
	var history: Array = snapshot.get("history", [])
	if floors.size() == 1 and history.is_empty():
		var starters: Array = []
		var first: Dictionary = floors[0]
		var first_elements: Array = first.get("elements", [])
		for element: Dictionary in first_elements:
			if _whole(element.cell) < 0:
				starters.append(
					text(
						"r10_inspect.start_station",
						language,
						{"kind": element.kind, "cell": element.cell, "id": element.id}
					)
				)
		if not starters.is_empty():
			snapshot.starting_stations_note = text(
				"r10_inspect.start_stations", language, {"stations": _list(starters, language)}
			)
	var combat: Dictionary = snapshot.get("combat", {})
	if combat.get("in_progress", true) == false:
		combat.note = text("r10_inspect.between_waves", language, combat)
	var preview: Dictionary = snapshot.get("preview", {})
	var facts: Dictionary = preview.get("enemy_facts", {})
	var labels: Dictionary = preview.get("enemy_labels", {})
	for kind: String in facts:
		var row: Dictionary = facts[kind]
		var route_type := str(CombatData.enemy(kind).get("route", "basic"))
		row.label = labels.get(kind, _enemy_name(kind, language))
		row.route_type = route_type


## Round 11 notes: the display name of every id the JSON uses, where storage capacity comes from,
## what the two achievement counters count, the shop's draw rule, the structures on a boss's
## route and what the floor choice difficulty compares.
static func _r11_inspection(snapshot: Dictionary, language: String) -> void:
	var enemies := {}
	for kind: String in CombatData.ENEMIES:
		enemies[kind] = _enemy_name(kind, language)
	snapshot.labels = {"enemies": enemies}
	if snapshot.has("enemy_codes"):
		var codes: Dictionary = snapshot.enemy_codes
		snapshot.enemy_info = BlindNotes.enemy_info(codes, language, capability_text)
		snapshot.erase("enemy_codes")
	if snapshot.has("shop_offers") and snapshot.has("prices"):
		var prices: Dictionary = snapshot.prices
		var starters: Array = []
		for kind: String in prices:
			if EconomyData.has_tag(kind, "first_offer"):
				starters.append(kind)
		var rule := {"other_slots": TowerData.SHOP_OFFERS - 1, "other_pool_size": prices.size() - 1}
		var starter_names: Array = starters.map(
			func(kind: String) -> String: return text_item(kind, language)
		)
		rule.description = text(
			"r11_inspect.shop_rule",
			language,
			{
				"first_kinds": _list(starter_names, language),
				"other_slots": rule.other_slots,
				"other_pool": rule.other_pool_size
			}
		)
		snapshot.shop_rule = rule
	var preview: Dictionary = snapshot.get("preview", {})
	if preview.has("route_structures"):
		preview.route_structures_note = text("r11_preview.route_structures", language)
	if snapshot.has("floor_choice_guide"):
		var guide: Dictionary = snapshot.floor_choice_guide
		guide.difficulty_basis = "shortest_path"
		guide.difficulty_basis_note = text("r11_choice.basis", language)
		for option: Dictionary in guide.options:
			option.difficulty_basis = "shortest_path"
		for layout: Dictionary in snapshot.get("choices", []):
			layout.difficulty_basis = "shortest_path"


## What an action costs, from the prices the ruleset has (see tools/action_prices.gd).
static func action_prices(actions: Array, snapshot: Dictionary, language: String = "") -> Array:
	var priced := ActionPrices.prices(actions, snapshot)
	if not language.is_empty():
		BlindNotes.add_together_notes(priced, language, text)
	return priced


## What drains comfort during a wave, as facts: the boss at the Nap Spot and each settled enemy.
static func _r4_comfort_drains(snapshot: Dictionary, language: String) -> void:
	var drains: Array = snapshot.get("comfort_drains", [])
	for drain: Dictionary in drains:
		var key := "r4_drain." + str(drain.source)
		drain.description = text(key, language, drain)
	if not drains.is_empty():
		snapshot.comfort_drains_note = text("r4_drain.note", language)


## An item_info entry for every consumable the campaign has, with the numbers of its definition.
static func _r4_consumables(snapshot: Dictionary, language: String) -> void:
	var stock: Dictionary = snapshot.get("consumables", {})
	if stock.is_empty():
		return
	var info: Dictionary = snapshot.get("item_info", {})
	var fields := ConsumableNumbers.numbers()
	var stackable: Dictionary = snapshot.get("max_stacks", {})
	for kind: String in stock:
		var entry_fields := fields.duplicate()
		var duration: int = _whole(EconomyData.BUFF_DURATION.get(kind, 0))
		entry_fields.ticks = duration
		var description_id := "r4_consumable." + kind
		if stackable.has(kind):
			# Where the ruleset stacks it, using it while it runs adds a copy instead of extending.
			var most := _whole(stackable[kind])
			entry_fields.max_stacks = most
			entry_fields.total = most * _whole(fields.get(kind, 0))
			description_id += "_stacks"
		var entry := {
			"kind": kind,
			"label": text_item(kind, language),
			"description": text(description_id, language, entry_fields),
			"spent_by": "relocate" if kind == "relocate" else "use"
		}
		var kind_phases: Array = ["CONCLAVE"]
		if EconomyData.CONSUMABLES.has(kind):
			var consumable: Dictionary = EconomyData.CONSUMABLES[kind]
			kind_phases = consumable.get("phases", ["COMBAT"])
		entry.works_in = kind_phases.map(
			func(code: String) -> String: return phase_label(code, language)
		)
		if duration > 0:
			entry.duration_ticks = duration
		ConsumableNumbers.note_cap(entry, snapshot, language, text)
		info[kind] = entry
	snapshot.item_info = info
	if stock.has("relocate"):
		snapshot.consumables_note = BlindNotes.consumables_note(stock, language, text)


## Labels the preview: each scheduled spawn's entrance role, the raid pattern and the budget.
static func _r4_preview(snapshot: Dictionary, language: String) -> void:
	var preview: Dictionary = snapshot.preview
	var floors: Array = snapshot.get("floors", [])
	if floors.is_empty():
		return
	var top: Dictionary = floors.back()
	var entries: Array = top.get("entries", [])
	var window: Array = top.get("window_entries", [])
	var schedule: Array = preview.get("schedule", [])
	for spawn: Dictionary in schedule:
		var entry: int = _whole(spawn.get("entry", -1))
		var role := ""
		if entries.has(entry):
			role = "main" if entries.find(entry) == 0 else "flank"
		elif window.has(entry):
			role = "window"
		if not role.is_empty():
			spawn.entry_role = role
			spawn.entry_label = text("r4_entry." + role, language, {"cell": entry})
	if preview.has("pattern"):
		var pattern: String = preview.pattern
		preview.pattern_description = text("r4_pattern." + pattern, language)
	if schedule.size() > 0:
		preview.schedule_note = text("r4_preview.schedule", language)
	if preview.has("budget"):
		var costs: Array = []
		for kind: String in CombatData.ENEMIES:
			var enemy: Dictionary = CombatData.ENEMIES[kind]
			var cost: int = _whole(enemy.get("cost", 0))
			if cost > 0:
				costs.append("%s %d" % [_enemy_name(kind, language), cost])
		preview.budget_note = text(
			"recheck_preview.budget",
			language,
			{"budget": preview.budget, "costs": ", ".join(costs)}
		)


## A climbing boss's numbers as fields: its stamina, each way it loses stamina with the
## amount, the resistance under which a structure is destroyed and what no consumable changes.
static func boss_mechanics(language: String, stamina: int) -> Dictionary:
	var drains: Array = []
	var contact: Dictionary = ActorData.ACTORS.chonkinator.contact
	for kind: String in CombatData.WEAPONS:
		var weapon: Dictionary = CombatData.WEAPONS[kind]
		var hit := {"source": "weapon_hit", "kind": kind, "amount": _whole(weapon.damage)}
		hit.description = text(
			"r4_boss.drain.weapon_hit",
			language,
			{"item": text_item(kind, language), "amount": hit.amount}
		)
		drains.append(hit)
	var load: int = _whole(contact.load)
	var resistance: Dictionary = contact.resistance
	var contact_kinds: Array = ["wall", "cannon", "sling", "ballista", "wrapper", "mine"]
	contact_kinds.append_array(EconomyData.station_kinds())
	var destroyed_kinds: Array[String] = []
	var surviving_kinds: Array[String] = []
	for kind: String in contact_kinds:
		var base := _whole(resistance.get(kind, contact.default_resistance))
		var amount := _contact_cost(kind, contact)
		var per_level := _whole(contact.per_level)
		var structure := {
			"source": "structure_contact",
			"kind": kind,
			"amount": amount,
			"base": base,
			"resistance": base,
			"extra": amount - base,
			"destroyed": base < load,
			"survives_from_level": 1 if base >= load else 1 + ceili(float(load - base) / per_level)
		}
		if base < load:
			destroyed_kinds.append(kind)
		else:
			surviving_kinds.append(kind)
		structure.description = text(
			"r4_boss.drain.structure",
			language,
			{
				"item": text_item(kind, language),
				"amount": amount,
				"result": text("r4_boss.destroyed" if base < load else "r4_boss.survives", language)
			}
		)
		drains.append(structure)
	var nap: Dictionary = ActorData.ACTORS.chonkinator.nap
	var nap_drain := {
		"source": "nap_spot", "amount": _whole(nap.drain), "every_ticks": _whole(nap.interval)
	}
	nap_drain.description = text("r4_boss.drain.nap_spot", language, nap_drain)
	drains.append(nap_drain)
	var laser := {
		"source": "laser_pointer",
		"amount": CombatData.LASER_CHASE_STAMINA,
		"stops_climb_ticks": CombatData.LASER_CHASE_TICKS
	}
	laser.description = text("r4_boss.drain.laser_pointer", language, laser)
	drains.append(laser)
	return {
		"stamina": stamina,
		"drains": drains,
		"damage_per_weapon_level": CombatData.DAMAGE_PER_LEVEL,
		"damage_while_power_active": CombatData.POWER_EXTRA_DAMAGE,
		"structure_cost_per_level": _whole(contact.per_level),
		"destroyed_at_level_1": destroyed_kinds,
		"surviving_at_level_1": surviving_kinds,
		"nap_comfort_drain": {"amount": _whole(nap.drain), "every_ticks": _whole(nap.interval)},
		"structure_note": _structure_note(destroyed_kinds, surviving_kinds, contact, language),
		"fields_note": text("r9_boss.fields_note", language),
		"destroy_threshold": load,
		"destroy_threshold_description": text("r4_boss.threshold", language, {"load": load}),
		"unaffected_by": ["slow"],
	}


## The sentence that explains a collision row's amount, base and extra, and names the kinds
## destroyed at level 1 and the kinds that stay.
static func _structure_note(
	destroyed: Array[String], surviving: Array[String], contact: Dictionary, language: String
) -> String:
	var named := func(kinds: Array[String]) -> String:
		var names: Array = kinds.map(func(kind: String) -> String: return text_item(kind, language))
		return _list(names, language)
	return text(
		"r7_boss.structure_note",
		language,
		{
			"per_level": _whole(contact.per_level),
			"load": _whole(contact.load),
			"destroyed": named.call(destroyed),
			"surviving": named.call(surviving)
		}
	)


## int(value) for a Variant: numbers truncate, strings parse.
static func _whole(value: Variant) -> int:
	return Translations.whole(value)
