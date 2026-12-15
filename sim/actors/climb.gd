extends "res://sim/actors/actor.gd"
## A boss that climbs every floor in turn along a seeded route (Chonkinator). Where it stands
## is a function of the ticks elapsed, which is why speed effects never reach it. See the
## climb fields in definitions/actors.gd.

const Combat = preload("res://sim/combat.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyData = preload("res://definitions/economy.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const ClimbSection = preload("res://sim/state/climb_section.gd")


func prepare(ctx: ActorContext) -> void:
	ctx.body.route = Combat.climb(ctx.s)


func preview(ctx: ActorContext) -> Dictionary:
	var info := super(ctx)
	var descending: bool = ctx.s.ruleset.descending
	if descending:
		# Told top-down: he fights on the live level only, so the preview lists just that floor.
		info.descending = true
	if ctx.s.lookout > 0:
		var route: Array = []
		var on_route: Array = []
		var rules: Dictionary = ctx.actor.contact
		var load_limit: int = rules.load
		var sections: Array[ClimbSection] = Combat.climb(ctx.s)
		if descending:
			sections = [sections.back()]
		for section in sections:
			# floor is the 0-based index commands use; floor_number is for display.
			var floor_index := ctx.s.floors.size() - 1 if descending else route.size()
			route.append(
				{
					"floor": floor_index,
					"floor_number": floor_index + 1,
					"entry": section.path.front(),
					"slot": section.slot,
					"slot_cell": -1 - section.slot if section.slot >= 0 else null
				}
			)
			var hit: Array = []
			var slot_cell: int = -1 - section.slot if section.slot >= 0 else section.path.front()
			for element: ElementState in ctx.s.floors[floor_index].elements:
				if element.cell in section.path or element.cell == slot_cell:
					var resistances: Dictionary = rules.resistance
					var base: int = resistances.get(element.kind, rules.default_resistance)
					var level_cost: int = rules.per_level
					var resistance := base + level_cost * (element.level - 1)
					var row := {
						"id": element.id,
						"kind": element.kind,
						"cell": element.cell,
						"level": element.level,
						"resistance": resistance,
						"destroyed_on_contact": resistance < load_limit
					}
					hit.append(row)
			if not hit.is_empty():
				on_route.append(
					{"floor": floor_index, "floor_number": floor_index + 1, "structures": hit}
				)
		info.route = route
		info.route_structures = on_route
	return info


## On the board (it entered on its first tick) and not yet beaten.
func can_distract(ctx: ActorContext) -> bool:
	return ctx.body != null and not ctx.body.defeated and ctx.body.floor >= 0


func distracted(ctx: ActorContext) -> bool:
	return ctx.body != null and ctx.body.chase_left > 0


## It chases the distraction for effect.ticks ticks, losing effect.stamina at once. An
## exhausted boss resolves on the next tick as usual.
func distract(ctx: ActorContext, effect: Dictionary) -> void:
	var boss := ctx.body
	var ticks: int = effect.ticks
	var stamina: int = effect.stamina
	var started_event: String = ctx.actor.distraction_started_event
	boss.chase_left = ticks
	boss.hp -= stamina
	ctx.s.events.append(
		Event.new(
			started_event,
			{"id": boss.id, "ticks": boss.chase_left, "stamina": stamina, "hp": boss.hp}
		)
	)


@warning_ignore_start("integer_division")


func tick(ctx: ActorContext) -> String:
	var s := ctx.s
	var boss := ctx.body
	# While it chases a distraction its climb clock stands still: no step, no contact.
	if boss.chase_left > 0:
		boss.chase_held += 1
		return ""
	var floor_ticks: int = ctx.actor.floor_ticks
	var elapsed := s.combat.elapsed - 1 - boss.chase_held
	var previous_floor := boss.floor
	var previous_cell := boss.cell
	var step := 0 if s.ruleset.descending else mini(elapsed / floor_ticks, s.floors.size() - 1)
	boss.floor = s.floors.size() - 1 if s.ruleset.descending else step
	var floor := s.floors[boss.floor]
	var section := boss.route[boss.floor]
	var path := section.path
	var local := elapsed - step * floor_ticks
	var index := mini(local * path.size() / floor_ticks, path.size() - 1)
	boss.cell = path[index]
	if previous_floor < 0:
		s.events.append(
			Event.new(
				"enemy_spawned",
				{
					"id": boss.id,
					"kind": boss.kind,
					"cell": boss.cell,
					"floor": boss.floor,
					"hp": boss.hp
				}
			)
		)
	elif previous_floor != boss.floor or previous_cell != boss.cell:
		s.events.append(
			Event.new(
				"enemy_moved",
				{
					"id": boss.id,
					"cell": boss.cell,
					"index": index,
					"floor": boss.floor,
					"burrowed": false
				}
			)
		)
	if previous_floor != boss.floor:
		s.events.append(
			Event.new("boss_floor", {"floor_number": boss.floor + 1, "floor": boss.floor})
		)
	if local == floor_ticks:
		boss.occupying = true
		for code: String in ctx.actor.get("occupy_events", []):
			s.events.append(Event.new(code))
		s.events.append(
			Event.new(
				"boss_stage", {"id": boss.id, "kind": boss.kind, "stage": ctx.actor.occupy_stage}
			)
		)
	var slot_contact_divisor: int = ctx.actor.slot_contact_divisor
	var reaches_slot := section.slot >= 0 and local == floor_ticks / slot_contact_divisor
	var slot_cell := -1 - section.slot if reaches_slot else boss.cell
	var contact_rules: Dictionary = ctx.actor.contact
	contact(s, floor, boss, slot_cell, contact_rules)
	return ""


func resolve(ctx: ActorContext) -> String:
	var s := ctx.s
	var boss := ctx.body
	var floor_ticks: int = ctx.actor.floor_ticks
	# A distracted boss spent this tick chasing (see tick), so it does not nap on it either.
	var chasing := boss.chase_left > 0
	if chasing:
		boss.chase_left -= 1
		if boss.chase_left == 0:
			var ended_event: String = ctx.actor.distraction_ended_event
			s.events.append(Event.new(ended_event, {"id": boss.id}))
	var step := 0 if s.ruleset.descending else boss.floor
	var local := s.combat.elapsed - 1 - boss.chase_held - step * floor_ticks
	var nap: Dictionary = ctx.actor.nap
	var nap_interval: int = nap.interval
	var nap_drain: int = nap.drain
	if not chasing and boss.occupying and (local - floor_ticks) % nap_interval == 0:
		boss.hp -= nap_drain
		if boss.hp > 0:
			s.comfort = maxi(0, s.comfort - nap_drain)
	if boss.hp <= 0:
		boss.hp = 0
		if boss.chase_left > 0:
			boss.chase_left = 0
			var ended_event: String = ctx.actor.distraction_ended_event
			s.events.append(Event.new(ended_event, {"id": boss.id}))
		s.combat.kills += 1
		for code: String in ctx.actor.get("exhausted_events", []):
			s.events.append(Event.new(code))
		s.events.append(Event.new("enemy_removed", {"id": boss.id, "reason": Event.KILLED}))
		return defeated(ctx)
	return ""


@warning_ignore_restore("integer_division")


## Collides the boss with each structure on its cell or the slot it passes, once each.
static func contact(
	s: RunState, floor: FloorState, boss: BossState, slot_cell: int, rules: Dictionary
) -> void:
	for element: ElementState in floor.elements.duplicate():
		if element.cell != boss.cell and element.cell != slot_cell:
			continue
		var key := str(element.id)
		if boss.contact.has(key):
			continue
		boss.contact[key] = true
		var resistances: Dictionary = rules.resistance
		var base_resistance: int = resistances.get(element.kind, rules.default_resistance)
		var per_level: int = rules.per_level
		var resistance := base_resistance + per_level * (element.level - 1)
		boss.hp -= resistance
		var traits := EconomyData.element(element.kind)
		var before_blast := boss.hp
		if traits.get("boss_contact_triggers", false):
			for effect: Dictionary in traits.on_enter:
				if effect.effect == "damage_area":
					Combat._damage_area(s, floor, element, effect, [boss])
		var blast := before_blast - boss.hp
		var contact_damage: int = traits.get("boss_contact_damage", 0)
		boss.hp -= contact_damage
		var contact := {
			"id": boss.id,
			"element_id": element.id,
			"kind": element.kind,
			"damage": resistance + contact_damage,
			# A mine's blast is reported by area_damage too; total is the stamina the contact cost.
			"blast": blast,
			"total": resistance + contact_damage + blast
		}
		s.events.append(Event.new("boss_contact", contact))
		var load_limit: int = rules.load
		if resistance < load_limit:
			Economy.destroy(s, floor, element, true, boss.kind)


func body_to_dict(body: BossState) -> Dictionary:
	var sections: Array = []
	for section in body.route:
		sections.append(section.to_dict())
	var d := {
		"id": body.id,
		"kind": body.kind,
		"hp": body.hp,
		"route": sections,
		"floor": body.floor,
		"cell": body.cell,
		"distance": body.distance,
		"progress": body.progress,
		"occupying": body.occupying,
		"contact": body.contact.duplicate(),
	}
	# Only a wave with a distraction carries these, so other saves keep their layout.
	if body.chase_left != 0:
		d["chase_left"] = body.chase_left
	if body.chase_held != 0:
		d["chase_held"] = body.chase_held
	if body.defeated:
		d["defeated"] = true
	return d


func body_from_dict(d: Dictionary) -> BossState:
	var body := super(d)
	for section: Dictionary in d.route:
		body.route.append(ClimbSection.from_dict(section))
	body.occupying = d.occupying
	var contact_dict: Dictionary = d.contact
	body.contact.assign(contact_dict)
	body.chase_left = d.get("chase_left", 0)
	body.chase_held = d.get("chase_held", 0)
	return body
