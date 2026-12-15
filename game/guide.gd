extends RefCounted
## What a player needs to read the game without its source: the command catalogue behind
## the help op and the phases each command works in (wrong_phase details), plus inspection
## fields that spell out what the state implies (remaining buff ticks, sold shop slots,
## challenge stakes, window entries, floor choice hints).
##
## Everything here reads the run and never changes it. The presentation turns the codes it
## returns into copy (tools/presentation.gd, keys clarity_help.* and clarity_*).

const Run = preload("res://sim/run.gd")
const Board = preload("res://sim/board.gd")
const Combat = preload("res://sim/combat.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyActions = preload("res://sim/economy_actions.gd")
const Encounter = preload("res://sim/encounter.gd")
const EconomyData = preload("res://definitions/economy.gd")
const CombatData = preload("res://definitions/combat.gd")
const ActorData = preload("res://definitions/actors.gd")
const Modifiers = preload("res://sim/modifiers.gd")
const RunState = preload("res://sim/state/run_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const WaveRecord = preload("res://sim/state/wave_record.gd")
const WavePlan = preload("res://sim/wave_plan.gd")

## Every phase a player sees between replies (PREPARATION, EXPANSION and RESOLUTION pass
## within one command).
const ANY := ["CONCLAVE", "COMBAT", "PAUSED", "FLOOR_CHOICE", "VICTORY", "FAILURE"]
const CONCLAVE := ["CONCLAVE"]
## Comfort below this value is listed among the alerts of an inspect.
const ALERT_COMFORT := 50
const COMBAT := ["COMBAT"]

## The commands, in the order help lists them. args: name, JSON type, whether it is required.
## needs: a condition beyond the phase (see _listed and _usable_now). Debug-only ops are left out.
const COMMANDS := [
	{"op": "help", "phases": ANY},
	{"op": "inspect", "phases": ANY},
	{"op": "actions", "phases": ANY},
	{"op": "start_wave", "phases": CONCLAVE},
	{"op": "buy", "phases": CONCLAVE, "args": [["index", "int", true]]},
	{"op": "reserve", "phases": CONCLAVE, "args": [["index", "int", true]]},
	{"op": "claim", "phases": CONCLAVE, "args": [["index", "int", true]]},
	{"op": "reroll", "phases": CONCLAVE},
	{"op": "expand_storage", "phases": CONCLAVE, "needs": "storage_upgrades"},
	{
		"op": "place",
		"phases": CONCLAVE,
		"args":
		[
			["kind", "string", true],
			["cell", "int", true],
			["floor", "int", false],
			["facing", "string", false]
		]
	},
	{
		"op": "upgrade",
		"phases": CONCLAVE,
		"args": [["id", "int", false], ["cell", "int", false], ["floor", "int", false]]
	},
	{
		"op": "assign",
		"phases": CONCLAVE,
		"args":
		[
			["id", "int", false],
			["cell", "int", false],
			["kitten", "int", true],
			["floor", "int", false]
		]
	},
	{
		"op": "relocate",
		"phases": CONCLAVE,
		"args": [["id", "int", true], ["cell", "int", true], ["floor", "int", false]]
	},
	{
		"op": "toggle",
		"phases": CONCLAVE,
		"args": [["id", "int", false], ["cell", "int", false], ["floor", "int", false]]
	},
	{
		"op": "demolish",
		"phases": CONCLAVE,
		"args": [["id", "int", false], ["ids", "int_list", false], ["floor", "int", false]]
	},
	{
		"op": "pack_up",
		"phases": CONCLAVE,
		"args": [["id", "int", false], ["ids", "int_list", false], ["floor", "int", true]],
		"needs": "pack_up"
	},
	{
		"op": "use",
		"phases": ["COMBAT", "CONCLAVE"],
		"args": [["kind", "string", true], ["cell", "int", false], ["floor", "int", false]]
	},
	{
		"op": "challenge",
		"phases": CONCLAVE,
		"args": [["boss", "string", true]],
		"needs": "challenges"
	},
	{"op": "challenge_dustball", "phases": CONCLAVE, "needs": "dustball_challenge"},
	{
		"op": "step_ticks",
		"phases": COMBAT,
		"args": [["count", "int", true]],
		"needs": "manual_ticks"
	},
	{
		"op": "play_ticks",
		"phases": COMBAT,
		"args": [["count", "int", true]],
		"needs": "manual_ticks"
	},
	{"op": "pause", "phases": COMBAT},
	{"op": "resume", "phases": ["PAUSED"]},
	{"op": "unplug", "phases": COMBAT, "needs": "actor_command"},
	{"op": "choose_floor", "phases": ["FLOOR_CHOICE"], "args": [["index", "int", true]]},
	{"op": "human_prestige", "phases": ["VICTORY"], "needs": "prestige"},
	{"op": "set_speed", "phases": ANY, "args": [["speed", "int", true]]},
	{"op": "save", "phases": ["CONCLAVE", "FLOOR_CHOICE", "VICTORY", "FAILURE"]},
	{"op": "load", "phases": ANY},
	{"op": "new_run", "phases": ANY, "args": [["seed", "int", true]]},
	{"op": "export_replay", "phases": ANY, "args": [["path", "string", true]]},
	{"op": "quit", "phases": ANY},
]
## The short concept notes help carries, by copy key clarity_help.concept.<id>.
const CONCEPTS := [
	"floors",
	"cells",
	"slots",
	"placement",
	"crew",
	"consumables",
	"comfort_item",
	"scrap",
	"shop",
	"routes",
	"challenges",
	"glossary",
	"lookout",
	"floor_choice",
	"phases",
	"units",
	"stations",
	"currency",
	"budget",
	"boss",
	"enemies",
	"arrivals"
]
## Words players try for a command, and the command they mean.
const ALIASES := {
	"consume": "use",
	"activate": "use",
	"apply": "use",
	"eat": "use",
	"drink": "use",
	"purchase": "buy",
	"build": "place",
	"put": "place",
	"sell": "demolish",
	"remove": "demolish",
	"salvage": "pack_up",
	"pack": "pack_up",
	"store": "pack_up",
	"move": "relocate",
	"open": "toggle",
	"close": "toggle",
	"crew": "assign",
	"man": "assign",
	"start": "start_wave",
	"next_wave": "start_wave",
	"wave": "start_wave",
	"choose": "choose_floor",
	"pick_floor": "choose_floor",
	"step": "step_ticks",
	"tick": "step_ticks",
	"wait": "step_ticks",
	"state": "inspect",
	"status": "inspect",
	"look": "inspect",
	"commands": "help",
	"?": "help",
}


## Every command the ruleset offers, each with the phases it works in and whether it works in
## the phase the session is in now (now), its arguments (and the values they take now, where
## the state lists them) and the concept note ids. use lists every consumable kind with the
## phases it works in (kind_phases), and values_now the kinds usable now.
static func help(run: Run, phase: String, live: bool) -> Dictionary:
	var commands: Array = []
	for spec: Dictionary in COMMANDS:
		var op: String = spec.op
		if not _listed(spec, run, live):
			continue
		var args: Array = []
		var spec_args: Array = spec.get("args", [])
		for arg: Array in spec_args:
			var arg_name: String = arg[0]
			var entry := {"name": arg[0], "type": arg[1], "required": arg[2]}
			var values: Variant = _values(op, arg_name, run, phase)
			if values != null:
				entry.values = values
			if spec.op == "use" and arg[0] == "kind":
				entry.values_now = values
				entry.values = _consumable_kinds(run).keys()
			elif spec.op == "place" and arg[0] == "kind":
				# Every kind the ruleset sells can be placed once it is in storage; values_now
				# are the ones stored now.
				entry.values_now = values
				entry.values = run.ruleset.price_catalog().keys()
			args.append(entry)
		var phases: Array = spec.phases
		var command := {
			"op": op,
			"args": args,
			"phases": phases.duplicate(),
			"now": phases.has(phase) and _usable_now(spec, run, phase)
		}
		if op == "use":
			command.kind_phases = _consumable_kinds(run)
		commands.append(command)
	return {
		"phase": phase,
		"commands": commands,
		"concepts": CONCEPTS.duplicate(),
		"fresh_floor_percent": run.ruleset.fresh_floor_budget_percent
	}


## The consumable kinds the ruleset has, each with the phases it works in.
static func _consumable_kinds(run: Run) -> Dictionary:
	var kinds := {}
	for kind: String in EconomyData.CONSUMABLES:
		var item: Dictionary = EconomyData.CONSUMABLES[kind]
		if run.ruleset.enables(item):
			var item_phases: Array = item.get("phases", COMBAT)
			kinds[kind] = item_phases.duplicate()
	return kinds


## True when the ruleset has the command at all (its phase aside).
static func _listed(spec: Dictionary, run: Run, live: bool) -> bool:
	match spec.get("needs", ""):
		"storage_upgrades":
			return run.ruleset.storage_upgrades
		"pack_up":
			return run.ruleset.pack_up
		"challenges":
			return not run.ruleset.challenges.is_empty()
		"dustball_challenge":
			return run.ruleset.challenge_actors().has("great_dustball")
		"manual_ticks":
			return not live
		"prestige":
			return run.ruleset.prestige
		"actor_command":
			var op: String = spec.op
			return run.ruleset.accepts_actor_command(op)
	return true


## True when the state allows the command now, beyond its phase: a boss that takes it is on
## the board, or a consumable can be used in this phase.
static func _usable_now(spec: Dictionary, run: Run, phase: String) -> bool:
	if spec.get("needs", "") == "actor_command":
		if phase != "COMBAT":
			return false
		var op: String = spec.op
		for actor: Dictionary in run.s.encounter().actors:
			var errors: Dictionary = actor.get("command_errors", {})
			if errors.has(op):
				return true
		return false
	if spec.op == "use":
		var usable: Array = _values("use", "kind", run, phase)
		return not usable.is_empty()
	return true


## The values an argument takes now, or null when help does not list them.
static func _values(op: String, arg: String, run: Run, phase: String) -> Variant:
	var s := run.s
	match [op, arg]:
		["use", "kind"]:
			var kinds: Array = []
			for kind: String in EconomyData.CONSUMABLES:
				var item: Dictionary = EconomyData.CONSUMABLES[kind]
				var item_phases: Array = item.get("phases", COMBAT)
				if run.ruleset.enables(item) and item_phases.has(phase):
					kinds.append(kind)
			return kinds
		["buy", "index"], ["reserve", "index"]:
			var open: Array = []
			for index in range(s.shop.size()):
				if s.shop[index] != "":
					open.append(index)
			return open
		["claim", "index"]:
			return range(s.reserved.size())
		["place", "kind"]:
			var stored: Array = []
			for kind: String in s.inventory:
				if s.inventory[kind] > 0:
					stored.append(kind)
			return stored
		[_, "floor"]:
			return range(s.floors.size())
		["choose_floor", "index"]:
			return range(s.choices.size())
		["challenge", "boss"]:
			return run.ruleset.challenge_actors().keys()
		["set_speed", "speed"]:
			return [1, 2, 4]
		["step_ticks", "count"], ["play_ticks", "count"]:
			return {"min": 1, "max": Run.STEP_LIMIT}
	return null


## The phases a command works in. A consumable names its own (the comfort item also works in
## the Conclave); an unknown op has none.
static func phases_of(op: String, run: Run, command: Dictionary) -> Array:
	if op == "use":
		var item: Dictionary = EconomyData.CONSUMABLES.get(str(command.get("kind", "")), {})
		if not item.is_empty() and run.ruleset.enables(item):
			return item.get("phases", COMBAT)
	if Encounter.is_challenge(op):
		return CONCLAVE
	for spec: Dictionary in COMMANDS:
		if spec.op == op:
			return spec.phases
	return []


## Details for a wrong_phase error: the command, the phase now and the phases it works in.
static func wrong_phase_details(command: Dictionary, phase: String, run: Run) -> Dictionary:
	var op := str(command.get("op", ""))
	var details := {"op": op, "phase": phase, "phases": phases_of(op, run, command)}
	if op == "use" and command.has("kind"):
		details.kind = command.kind
	return details


## Details for an unknown_command error: the op and, when it looks like one, the command meant.
static func unknown_command_details(command: Dictionary) -> Dictionary:
	var op: Variant = command.get("op")
	var details := {"op": op, "help": {"op": "help"}}
	if op is String:
		var word: String = op
		var lowered := word.to_lower()
		if ALIASES.has(lowered):
			details.suggestion = ALIASES[lowered]
	return details


## Adds what the state implies to an inspection: the floor being defended (and each enemy's
## floor), storage in every phase, how long each buff
## lasts, shop slots by status, challenge stakes, the cells flyers enter by and, in a floor
## choice, what each layout means for difficulty.
static func annotate(out: Dictionary, run: Run) -> void:
	var s := run.s
	var top: FloorState = s.floors.back()
	out.window_entries = Board.window_cells(top)
	# Regular enemies are always on the floor being attacked; bosses carry their own floor.
	var combat: Dictionary = out.get("combat", {})
	var enemies: Array = combat.get("enemies", [])
	for enemy: Dictionary in enemies:
		enemy.floor = s.floors.size() - 1
	# The wave number belongs to the fight as well as to the run.
	if not combat.is_empty():
		combat.wave = s.wave
	elif not s.history.is_empty() and out.has("combat"):
		# Between waves there is no fight: the block holds the wave that last ended.
		var last: WaveRecord = s.history.back()
		combat.merge(
			{"wave": last.wave, "kills": last.kills, "leaks": last.leaks, "in_progress": false}
		)
	# A layout choice carries its position, the index choose_floor takes.
	var layouts: Array = out.get("choices", [])
	for position in range(layouts.size()):
		var layout: Dictionary = layouts[position]
		layout.index = position
		if run.ruleset.floor_traits:
			var offered: String = s.choices[position].trait_id
			layout["trait"] = offered if not offered.is_empty() else "none"
	# The trait of the floor being defended ("none" when it has none).
	if run.ruleset.floor_traits:
		out.floor_trait = top.trait_id if not top.trait_id.is_empty() else "none"
	# Storage occupancy outside the Conclave too (the expansion quote stays a Conclave matter).
	if not out.has("storage"):
		var used := Economy.storage_used(s)
		out.storage = {"used": used, "capacity": s.capacity, "full": used >= s.capacity}
	# Where the capacity comes from: the starting slots, bought expansions and the slots the
	# mine-crafting milestone added.
	var capacity_parts: Dictionary = out.storage
	var expansion_slots: int = s.storage_upgrades * EconomyData.STORAGE_UPGRADE_SLOTS
	capacity_parts.expansion_slots = expansion_slots
	capacity_parts.milestone_slots = s.capacity - EconomyData.INITIAL_CAPACITY - expansion_slots
	capacity_parts.milestone_at_crafted = EconomyData.STORAGE_MILESTONE
	var remaining := {}
	var buffs: Dictionary = out.get("buffs", {})
	for kind: String in buffs:
		var until: int = buffs[kind]
		remaining[kind] = maxi(0, until - s.tick)
	out.buff_remaining = remaining
	_buff_status(out, s)
	if s.phase != "FLOOR_CHOICE":
		var offers: Array = []
		for index in range(s.shop.size()):
			var kind := s.shop[index]
			var price: int = run.ruleset.price(kind) if kind != "" else 0
			var offer := {
				"index": index, "status": "sold" if kind == "" else "for_sale", "price": price
			}
			if kind != "":
				offer.kind = kind
			if kind != "" and EconomyData.is_station(kind):
				var newest_floor: FloorState = s.floors.back()
				offer.slots_free = _free_station_slots(newest_floor)
			offers.append(offer)
		out.shop_offers = offers
		var reserved: Array = []
		for index in range(s.reserved.size()):
			var reserved_price: int = s.ruleset.price(s.reserved[index])
			var entry := {"index": index, "kind": s.reserved[index], "price": reserved_price}
			if s.ruleset.reservations_lapse and index < s.reserved_waves.size():
				var claimed_wave: int = s.reserved_waves[index]
				entry.claim_by_wave = claimed_wave + EconomyData.RESERVE_LAPSE_WAVES - 1
			reserved.append(entry)
		out.reserved_offers = reserved
	var challenges: Dictionary = out.get("challenges", {})
	for boss: String in challenges:
		var challenge: Dictionary = challenges[boss]
		challenge.stakes = stakes(run.ruleset.challenge_actor(boss))
	if s.phase == "FLOOR_CHOICE" and not s.choices.is_empty():
		out.floor_choice_guide = {"options": floor_choice_hints(s.choices, s.ruleset.floor_traits)}
	_enemy_codes(out, run)
	_floors(out, s)
	var stuck := unplaceable(s, s.floors.size() - 1, true)
	if not stuck.is_empty():
		out.storage.unplaceable = stuck
	_budget_rule(out, run)
	_kittens(out, s)
	_milestone(out, s)
	_comfort_drains(out, s)
	_alerts(out, run)


## The capability codes of every kind on the ruleset's roster, which the presentation spells out
## as enemy_info: what each regular enemy does, before and after it is first seen.
static func _enemy_codes(out: Dictionary, run: Run) -> void:
	var codes := {}
	for entry: Dictionary in run.ruleset.roster:
		var kind: String = entry.kind
		var kind_codes := CombatData.capabilities(kind, run.ruleset.mob_abilities)
		kind_codes.erase("fragment")
		codes[kind] = kind_codes
	out.enemy_codes = codes


## The station slots of a floor that hold no station.
static func _free_station_slots(floor: FloorState) -> int:
	var used := 0
	for element in floor.elements:
		if element.cell < 0:
			used += 1
	return maxi(0, floor.slots - used)


## Current facts worth a look, each a code with its numbers (Presentation adds the sentence):
## comfort under half, a boss on the board (and the Vacuum's exposed cord, vacuum_cord_exposed),
## a boss in the wave being prepared or in the next one,
## weapons on the newest floor without a healthy crew, a newest floor with no weapons, and
## consumables in stock. Nothing here is
## advice; an empty list means none of these hold.
static func _alerts(out: Dictionary, run: Run) -> void:
	var s := run.s
	var alerts: Array = []
	if s.comfort < ALERT_COMFORT:
		alerts.append({"code": "comfort_low", "comfort": s.comfort, "threshold": ALERT_COMFORT})
	if s.combat != null:
		for body in s.combat.bosses:
			if not body.defeated and body.hp > 0 and body.floor >= 0:
				var on_board := {
					"code": "boss_on_board", "kind": body.kind, "stamina": body.hp, "wave": s.wave
				}
				_boss_consumables(on_board, s)
				_nap_countdown(on_board, body, s)
				alerts.append(on_board)
			elif body.stage == "cord_exposed" and not body.defeated:
				alerts.append(_cord_alert(body))
	if s.phase in ["CONCLAVE", "FLOOR_CHOICE"]:
		for actor: Dictionary in s.encounter().actors:
			if actor.has("body"):
				var coming := {
					"code": "boss_coming_wave",
					"kind": actor.id,
					"stamina": actor.stamina,
					"wave": s.wave
				}
				_boss_consumables(coming, s)
				_boss_capabilities(coming)
				alerts.append(coming)
	if s.phase in ["CONCLAVE", "COMBAT", "PAUSED"] and s.wave + 1 <= s.last_wave():
		var coming_wave := s.wave + 1
		var upcoming := s.ruleset.encounter(coming_wave, s.last_wave(), s.prestige_generation)
		for actor: Dictionary in upcoming.actors:
			if actor.has("body"):
				var next := {
					"code": "boss_next_wave",
					"kind": actor.id,
					"stamina": actor.stamina,
					"wave": s.wave + 1
				}
				_boss_consumables(next, s)
				_boss_capabilities(next)
				alerts.append(next)
	_boss_route_alerts(alerts, s)
	var unmanned: Array[int] = []
	var injured := {}
	var newest: FloorState = s.floors.back()
	var armed := false
	for element in newest.elements:
		if element.cell < 0 or not EconomyData.has_tag(element.kind, "weapon"):
			continue
		armed = true
		if element.kitten < 0 or s.kittens[element.kitten].injured_until > s.tick:
			unmanned.append(element.id)
			_note_injured(injured, element, s)
	if not unmanned.is_empty():
		var alert := {"code": "weapons_unmanned", "floor": s.floors.size() - 1, "ids": unmanned}
		if not injured.is_empty():
			alert.injured_until = injured
		alerts.append(alert)
	if not armed:
		alerts.append({"code": "active_floor_unarmed", "floor": s.floors.size() - 1})
	var stock := {}
	for kind: String in s.consumables:
		if s.consumables[kind] > 0:
			stock[kind] = s.consumables[kind]
	if not stock.is_empty():
		alerts.append({"code": "consumables_in_stock", "stock": stock})
	out.alerts = alerts
	var preview: Dictionary = out.get("preview", {})
	if not preview.is_empty():
		# The preview describes the wave about to start (or being fought), not the one after it.
		preview.wave = s.wave


## The alert while a staged boss's cord is exposed: where it is, the command that ends it and
## what the motor drains meanwhile (from the actor's definition). It stays until the boss is
## unplugged or the wave ends; the exposure has no timer.
static func _cord_alert(body: BossState) -> Dictionary:
	var alert := {
		"code": "vacuum_cord_exposed", "kind": body.kind, "floor": body.floor, "cell": body.cell
	}
	alert.merge(ActorData.capability_fields(body.kind, "stage_command"))
	return alert


## Adds to a boss alert the capability codes of the boss's stages, so the alert lists its
## mechanics as the wave preview does. Left out for a boss without stages.
static func _boss_capabilities(alert: Dictionary) -> void:
	var codes := ActorData.capabilities(str(alert.kind))
	if not codes.is_empty():
		alert.capabilities = codes


## Adds to a boss alert the consumables in stock that act on this boss (acts_on) and those it
## ignores (ignored_by), each as kind -> count in stock. Left out when none are in stock.
static func _boss_consumables(alert: Dictionary, s: RunState) -> void:
	var definition: Dictionary = ActorData.ACTORS.get(str(alert.kind), {})
	for pair: Array in [["acts_on", "distracted_by"], ["ignored_by", "immune_consumables"]]:
		var held := {}
		var kinds: Array = definition.get(pair[1], [])
		for kind: String in kinds:
			if s.consumables.get(kind, 0) > 0:
				held[kind] = s.consumables[kind]
		if not held.is_empty():
			alert[pair[0]] = held


## Weapons without a healthy crew kitten on the dormant floors a boss crosses, listed while a
## climbing boss is on the board or in the wave being prepared or the next one. Dormant weapons
## fire only when a boss climbs through them (the Vacuum stays on the newest floor); the newest
## floor is covered by weapons_unmanned.
static func _boss_route_alerts(alerts: Array, s: RunState) -> void:
	var boss_kind := ""
	for alert: Dictionary in alerts:
		if boss_kind == "" and str(alert.code).begins_with("boss_"):
			boss_kind = alert.kind
	var actor: Dictionary = ActorData.ACTORS.get(boss_kind, {})
	if boss_kind == "" or actor.get("module", "") != "climb" or s.ruleset.descending:
		return
	for index in range(s.floors.size() - 1):
		var unmanned: Array[int] = []
		var injured := {}
		for element in s.floors[index].elements:
			if element.cell < 0 or not EconomyData.has_tag(element.kind, "weapon"):
				continue
			if element.kitten < 0 or s.kittens[element.kitten].injured_until > s.tick:
				unmanned.append(element.id)
				_note_injured(injured, element, s)
		if not unmanned.is_empty():
			var alert := {
				"code": "boss_route_unmanned", "kind": boss_kind, "floor": index, "ids": unmanned
			}
			if not injured.is_empty():
				alert.injured_until = injured
			alerts.append(alert)


## Records, by weapon id, the tick its injured crew kitten recovers; no kitten, no row.
static func _note_injured(injured: Dictionary, element: ElementState, s: RunState) -> void:
	if element.kitten >= 0:
		injured[str(element.id)] = s.kittens[element.kitten].injured_until


## Per floor: its index and number, the cells flyers come in by (window_entries), the station
## slots and which are free (station_slots), and which placed weapons and traps are at the top
## level.
static func _floors(out: Dictionary, s: RunState) -> void:
	var floors: Array = out.get("floors", [])
	var next_specialty := Economy.next_trained_kind(s)
	for index in range(mini(floors.size(), s.floors.size())):
		var view: Dictionary = floors[index]
		var floor: FloorState = s.floors[index]
		view.floor = index
		view.floor_number = index + 1
		view.window_entries = Board.window_cells(floor)
		# Where a platform can go: the interior cells that are not buildable.
		if s.ruleset.platforms:
			view.unbuildable_interior = Board.interior_gaps(floor)
		var free: Array = []
		var used := 0
		for slot in range(floor.slots):
			var occupied := false
			for element in floor.elements:
				if element.cell == -1 - slot:
					occupied = true
			if occupied:
				used += 1
			else:
				free.append(-1 - slot)
		view.station_slots = {"total": floor.slots, "used": used, "free": free}
		var occupied_cells: Array = []
		var occupied_lookup := {}
		for element in floor.elements:
			if element.cell >= 0:
				occupied_cells.append(element.cell)
				occupied_lookup[element.cell] = true
		occupied_cells.sort()
		view.occupied_cells = occupied_cells
		var free_buildable := 0
		for cell in floor.buildable:
			if not occupied_lookup.has(cell):
				free_buildable += 1
		view.free_buildable_count = free_buildable
		var elements: Array = view.get("elements", [])
		for element_index in range(mini(elements.size(), floor.elements.size())):
			var element: Dictionary = elements[element_index]
			var kind: String = element.kind
			if EconomyData.is_station(kind):
				var trains_in := Economy.trains_in(s, floor.elements[element_index])
				if trains_in >= 0:
					var training: Dictionary = EconomyData.station(kind).training
					var training_level: int = training.level
					element.training = {
						"level": training.level,
						"every": training.every,
						"active": element.level >= training_level,
						"productions_left": trains_in,
						"teaches": next_specialty,
						"trained": s.trained
					}
			else:
				# Weapons and traps produce nothing: no due tick or output count to show.
				element.erase("due")
				element.erase("produced")
				var level: int = element.level
				element.at_max_level = level >= EconomyData.MAX_EQUIPMENT_LEVEL
				if level < EconomyData.MAX_EQUIPMENT_LEVEL:
					var price := Economy.upgrade_price(kind, level)
					element.upgrade_fish = price.fish
					element.upgrade_scrap = price.scrap


## Each running stackable buff (where the ruleset stacks): its stacks of the most, the damage
## it adds to every weapon hit now, the damage one stack adds and whether a use now adds a stack.
static func _buff_status(out: Dictionary, s: RunState) -> void:
	if not s.ruleset.buff_stacking:
		return
	var status := {}
	var running: Dictionary = out.get("buffs", {})
	for kind: String in running:
		var item: Dictionary = EconomyData.CONSUMABLES.get(kind, {})
		var most: int = item.get("max_stacks", 1)
		var effects: Array = item.get("effects", [])
		if most <= 1 or effects.is_empty():
			continue
		var effect: Dictionary = effects[0]
		var one_stack: int = effect.value
		var stacks := Modifiers.stacks_of(s.modifiers, kind, s.tick)
		if stacks <= 0:
			continue
		status[kind] = {
			"stacks": stacks,
			"max_stacks": most,
			"damage": one_stack * stacks,
			"damage_per_stack": one_stack,
			"until": running[kind],
			"next_use_adds_stack": stacks < most
		}
	if not status.is_empty():
		out.buff_status = status


## Stored items with no space on this floor. Inspect also lists alternatives.
static func unplaceable(s: RunState, top: int, alternatives := false) -> Array:
	var stuck: Array = []
	for kind: String in s.inventory:
		var count: int = s.inventory[kind]
		if count <= 0 or EconomyActions.placement_room(s, kind, top) > 0:
			continue
		var elsewhere: Array = []
		for index in range(top if alternatives else 0):
			if EconomyActions.placement_room(s, kind, index) > 0:
				elsewhere.append(index)
		var row := {
			"kind": kind,
			"count": count,
			"floor": top,
			"floor_number": top + 1,
			"floors_with_room": elsewhere
		}
		_unplaceable_reason(row, s.floors[top], kind, s.ruleset.entrance_guard)
		stuck.append(row)
	return stuck


## Why a floor has no cell for a kind: every station slot holds a station, every buildable cell
## holds an item, or the free cells are ones where a path-blocking kind would shut the last route.
static func _unplaceable_reason(
	row: Dictionary, floor: FloorState, kind: String, guard: int
) -> void:
	if EconomyData.is_station(kind):
		row.reason = "station_slots_full"
		row.slots_total = floor.slots
		var holders: Array = []
		for slot in range(floor.slots):
			for element in floor.elements:
				if element.cell == -1 - slot:
					holders.append({"cell": element.cell, "kind": element.kind})
		row.slot_holders = holders
		return
	var taken := {}
	for element in floor.elements:
		taken[element.cell] = true
	var free := 0
	for cell in floor.buildable:
		if not taken.has(cell) and not Board.guarded(floor, cell, guard):
			free += 1
	row.reason = "no_free_cell" if free == 0 else "route_blocked"
	row.free_cells = free


## What a wave's budget is made of: the regular budget, and whether this wave is one of the first
## on a fresh floor, which draw a share of it (`fresh_floor_percent` is this wave's share,
## `fresh_floor_first_percent` the first wave's, rising over FRESH_FLOOR_RAMP_WAVES).
static func _budget_rule(out: Dictionary, run: Run) -> void:
	var preview: Dictionary = out.get("preview", {})
	if not preview.has("budget"):
		return
	preview.regular_budget = WavePlan.regular_budget(run.s)
	preview.fresh_floor_percent = WavePlan.fresh_floor_percent(run.s, run.s.wave)
	preview.fresh_floor = WavePlan.is_fresh_floor_wave(run.s, run.s.wave)
	preview.fresh_floor_first_percent = run.ruleset.fresh_floor_budget_percent
	preview.budget_percent = run.ruleset.budget_percent


## Per kitten: its rank (rookie, or veteran from VETERAN_XP) and the post it crews now.
static func _kittens(out: Dictionary, s: RunState) -> void:
	var views: Array = out.get("kittens", [])
	var posts := {}
	for floor_index in range(s.floors.size()):
		for element in s.floors[floor_index].elements:
			if element.kitten >= 0:
				posts[element.kitten] = {
					"id": element.id,
					"kind": element.kind,
					"floor": floor_index,
					"floor_number": floor_index + 1
				}
	var injured := 0
	var at_posts := 0
	var active_posts := 0
	var idle := 0
	for kitten in s.kittens:
		if kitten.injured_until > s.tick:
			injured += 1
		elif posts.has(kitten.id):
			at_posts += 1
			if posts[kitten.id].floor == s.floors.size() - 1:
				active_posts += 1
		else:
			idle += 1
	out.crew_summary = {
		"kittens": s.kittens.size(),
		"at_posts": at_posts,
		"at_posts_active_floor": active_posts,
		"at_posts_dormant_floors": at_posts - active_posts,
		"idle": idle,
		"injured": injured
	}
	for view: Dictionary in views:
		var xp: int = view.xp
		view.rank = "veteran" if xp >= EconomyData.VETERAN_XP else "rookie"
		if posts.has(view.id):
			view.post = posts[view.id]


## For a boss resting on the Nap Spot: the ticks its drain takes to empty comfort at the current
## comfort, as comfort_lasts_ticks. Left out when it is not resting there or when its stamina
## runs out first (it leaves and the drain stops before comfort is gone).
static func _nap_countdown(alert: Dictionary, body: Variant, s: RunState) -> void:
	if not body.occupying or s.comfort <= 0:
		return
	var nap: Dictionary = ActorData.ACTORS.chonkinator.nap
	var drain: int = nap.drain
	var interval: int = nap.interval
	var comfort: int = s.comfort
	var drains_needed := ceili(float(comfort) / drain)
	var stamina: int = body.hp
	var drains_before_leaving := ceili(float(stamina) / drain) - 1
	if drains_needed > drains_before_leaving:
		return
	alert.comfort_lasts_ticks = drains_needed * interval


## What drains comfort now: the climbing boss napping on the Nap Spot and each settled enemy.
static func _comfort_drains(out: Dictionary, s: RunState) -> void:
	if s.combat == null or s.phase not in ["COMBAT", "PAUSED"]:
		return
	var drains: Array = []
	for body in s.combat.bosses:
		if body.occupying and body.hp > 0:
			var nap: Dictionary = ActorData.ACTORS.chonkinator.nap
			drains.append(
				{
					"source": "boss_nap",
					"id": body.id,
					"amount": nap.drain,
					"every_ticks": nap.interval
				}
			)
	for enemy in s.combat.enemies:
		if enemy.settled_drain_at == 0:
			continue
		var settle := CombatData.ability(enemy.kind, "settle_in")
		if settle.is_empty():
			continue
		var base: int = settle.drain
		drains.append(
			{
				"source": "settled_enemy",
				"kind": enemy.kind,
				"id": enemy.id,
				"amount": Modifiers.resolve_held("settle_drain", base, s.modifiers, s.tick),
				"every_ticks": settle.interval,
				"next_at": enemy.settled_drain_at
			}
		)
	if not drains.is_empty():
		out.comfort_drains = drains


## Treats produced against the next comfort milestone, and how many were reached.
static func _milestone(out: Dictionary, s: RunState) -> void:
	var achievements: Dictionary = out.get("achievements", {})
	if achievements.is_empty():
		return
	var treats: int = s.achievements.treats
	var reached: int
	var next := -1
	if s.achievements.tracks_comfort_milestones:
		reached = s.achievements.comfort_milestones
		next = EconomyData.comfort_milestone(reached)
	else:
		reached = 1 if treats >= EconomyData.COMFORT_MILESTONE else 0
		if reached == 0:
			next = EconomyData.COMFORT_MILESTONE
	var progress := {"treats": treats, "reached": reached}
	if next >= 0:
		progress.next_at = next
		progress.remaining = maxi(0, next - treats)
		progress.specialist = reached == 0
	achievements.comfort_milestone_progress = progress


## What an optional challenge pays and risks, from its actor and champion definitions.
static func stakes(actor: Dictionary) -> Dictionary:
	return Encounter.stakes(actor)


## Per floor choice: its entrances, the shortest enemy path, its build space and a difficulty
## relative to the other choices (shorter paths leave defenses less time: harder).
static func floor_choice_hints(choices: Array[FloorState], with_traits: bool = false) -> Array:
	var hints: Array = []
	for index in range(choices.size()):
		var floor := choices[index]
		var routes := Board.routes(floor)
		var shortest := -1
		for entry: int in floor.entries:
			var path: Array = routes.get("basic:%d" % entry, [])
			if not path.is_empty() and (shortest < 0 or path.size() - 1 < shortest):
				shortest = path.size() - 1
		hints.append(
			{
				"index": index,
				"entrances": floor.entries.size(),
				"flanks": floor.entries.size() - 1,
				"entrance_routes": Board.entrance_routes(floor),
				"shortest_path": shortest,
				"buildable_cells": floor.buildable.size(),
				"slots": floor.slots
			}
		)
		if with_traits:
			hints[index]["trait"] = floor.trait_id if not floor.trait_id.is_empty() else "none"
	var lengths: Array = hints.map(func(hint: Dictionary) -> int: return hint.shortest_path)
	var low: int = lengths.min()
	var high: int = lengths.max()
	for hint: Dictionary in hints:
		if low == high:
			hint.difficulty = "average"
		elif hint.shortest_path == low:
			hint.difficulty = "harder"
		elif hint.shortest_path == high:
			hint.difficulty = "easier"
		else:
			hint.difficulty = "average"
	return hints
