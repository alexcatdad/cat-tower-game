extends RefCounted

const Board = preload("res://sim/board.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyActions = preload("res://sim/economy_actions.gd")
const Data = preload("res://definitions/economy.gd")
const Run = preload("res://sim/run.gd")
const RunState = preload("res://sim/state/run_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const CombatState = preload("res://sim/state/combat_state.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const Events = preload("res://tests/events.gd")
const Event = preload("res://sim/event.gd")


static func _state(rules: String = Run.LEGACY_RULES) -> RunState:
	var s := RunState.new(719, 1, Ruleset.resolve(rules))
	s.phase = "CONCLAVE"
	s.comfort = 75
	s.floors.append(Board.generate(719, 1))
	s.combat = CombatState.new(4, 0)
	Economy.init(s)
	Economy.add_floor(s)
	Economy.prepare(s)
	return s


static func _expect(errors: Array, condition: Variant, message: String) -> void:
	if typeof(condition) != TYPE_BOOL or not condition:
		errors.append(message)


static func _same(a: RunState, b: RunState) -> bool:
	return a.to_dict() == b.to_dict()


static func _test_infirmary(errors: Array) -> void:
	var s := _state()
	var floor := s.floors[0]
	s.inventory.infirmary = 1
	_expect(
		errors,
		(
			Economy.command(s, {"op": "place", "kind": "infirmary", "cell": -3}).is_empty()
			and s.infirmaries == 1
		),
		"Economy: placing an Infirmary should enable faster recovery."
	)
	s.floors.append(Board.generate(257, 2))
	var upper := s.floors[1]
	_expect(
		errors,
		(
			Economy
			. command(s, {"op": "place", "kind": "cannon", "cell": upper.buildable[0]})
			. is_empty()
		),
		"Economy: the upper floor should accept manned equipment."
	)
	_expect(
		errors,
		(
			Economy
			. command(s, {"op": "place", "kind": "cannon", "cell": upper.buildable[1]})
			. is_empty()
		),
		"Economy: the upper floor should accept a second cannon."
	)
	var first := upper.elements[0]
	var second := upper.elements[1]
	var treated := first.kitten
	var untreated := second.kitten
	s.phase = "COMBAT"
	s.tick = 10
	Economy.injure(s, treated)
	var treated_due := s.tick + Data.INFIRMARY_TICKS
	_expect(
		errors,
		s.kittens[treated].injured_until == treated_due and s.recovery_due == treated_due,
		"Economy: the Infirmary should shorten recovery on an upper floor."
	)
	var infirmary: ElementState = floor.elements.back()
	Economy.destroy(s, floor, infirmary)
	_expect(
		errors, s.infirmaries == 0, "Economy: destroying the Infirmary should remove its bonus."
	)
	Economy.injure(s, untreated)
	var untreated_due := s.tick + Data.RECOVERY_TICKS
	_expect(
		errors,
		s.kittens[untreated].injured_until == untreated_due and s.recovery_due == treated_due,
		"Economy: subsequent injuries should use the standard duration and preserve the earlier deadline."
	)
	s.tick = treated_due
	Economy.produce(s)
	_expect(
		errors,
		(
			s.kittens[treated].injured_until == 0
			and s.kittens[untreated].injured_until == untreated_due
			and s.recovery_due == untreated_due
		),
		"Economy: the first deadline should clear only the treated kitten's injury."
	)


static func _test_academy(errors: Array) -> void:
	var s := _state()
	_expect(
		errors,
		Economy.command(s, {"op": "place", "kind": "academy", "cell": -3}).is_empty(),
		"Economy: the Academy should occupy an available attachment slot."
	)
	var starting_roster := s.kittens.size()
	s.phase = "COMBAT"
	s.tick = Data.station("academy").interval
	Economy.produce(s)
	_expect(
		errors,
		s.pending.get("recruit", 0) == 1 and s.kittens.size() == starting_roster,
		"Economy: Academy training should queue a recruit for settlement."
	)
	Economy.settle(s)
	var recruit := s.kittens[-1]
	_expect(
		errors,
		s.kittens.size() == starting_roster + 1 and recruit.role == "regular" and recruit.xp == 0,
		"Economy: an Academy recruit should join as a rookie."
	)


## A lone Academy on a state with these boss specialists already won, in that order.
static func _training_state(rules: String, won: Array[String]) -> RunState:
	var s := _state(rules)
	for floor in s.floors:
		floor.elements.clear()
	s.production_due = -1
	s.infirmaries = 0
	for kind in won:
		Economy.recruit_specialist(s, kind)
	Economy._add_element(s, s.floors[0], "academy", -1)
	s.phase = "COMBAT"
	return s


static func _academy_of(s: RunState) -> ElementState:
	for element in s.floors[0].elements:
		if element.kind == "academy":
			return element
	return null


## Produces `count` Academy recruits, settling after every `settle_every` of them and at the
## end, and returns the specialty of each recruit that joined, "" for rookies.
static func _train(s: RunState, count: int, settle_every: int) -> Array[String]:
	var academy := _academy_of(s)
	var roster := s.kittens.size()
	for production in range(count):
		s.tick = academy.due
		Economy.produce(s)
		if (production + 1) % settle_every == 0 or production + 1 == count:
			s.settled_wave = 0
			Economy.settle(s)
	var made: Array[String] = []
	for index in range(roster, s.kittens.size()):
		made.append(s.kittens[index].specialty)
	return made


## Every ACADEMY_TRAIN_EVERY-th recruit from level ACADEMY_TRAIN_LEVEL on is a copy of a won
## boss specialist, cycling through them in won order; none won, or legacy rules, trains none.
static func _test_academy_training(errors: Array) -> void:
	var base := (Data.ACADEMY_TRAIN_LEVEL - 1) * Data.STATION_UPGRADE_EVERY
	var total := base + 3 * Data.ACADEMY_TRAIN_EVERY
	var trained_slots: Array[int] = []
	for turn in range(3):
		trained_slots.append(base + (turn + 1) * Data.ACADEMY_TRAIN_EVERY)
	var none := _training_state(Run.RULES, [])
	var made := _train(none, total, 1)
	_expect(
		errors,
		made.size() == total and made.all(func(kind: String) -> bool: return kind.is_empty()),
		"Economy: an Academy with no boss specialist won must recruit only rookies (%s)." % [made]
	)
	_expect(
		errors,
		none.trained == 0 and not none.to_dict().has("training"),
		"Economy: an untrained run must not save training state."
	)
	var rows: Array = [
		[["heavyweight"], ["heavyweight", "heavyweight", "heavyweight"], 1],
		[["heavyweight"], ["heavyweight", "heavyweight", "heavyweight"], total],
		[["dust_buster", "cord_cutter"], ["dust_buster", "cord_cutter", "dust_buster"], 1],
		[["dust_buster", "cord_cutter"], ["dust_buster", "cord_cutter", "dust_buster"], total]
	]
	for row: Array in rows:
		var won: Array[String] = []
		var won_kinds: Array = row[0]
		won.assign(won_kinds)
		var expected: Array = row[1]
		var settle_every: int = row[2]
		var s := _training_state(Run.RULES, won)
		var roster := s.kittens.size()
		made = _train(s, total, settle_every)
		var slots: Array[int] = []
		var kinds: Array[String] = []
		for index in range(made.size()):
			if not made[index].is_empty():
				slots.append(index + 1)
				kinds.append(made[index])
		_expect(
			errors,
			slots == trained_slots and kinds == expected,
			(
				"Economy: won %s must train %s at recruits %s, got %s at %s (settled every %s)."
				% [won, expected, trained_slots, kinds, slots, settle_every]
			)
		)
		var copy := s.kittens[roster + trained_slots[0] - 1]
		_expect(
			errors,
			(
				copy.role == "specialist"
				and copy.xp == Data.VETERAN_XP
				and Economy.won_specialties(s) == won
			),
			"Economy: a trained copy must start as a veteran specialist (%s)." % [copy.to_dict()]
		)
		var announced := Events.of(s.events, "specialist_trained")
		_expect(
			errors,
			announced.size() == 3 and Events.schema_errors(s.events).is_empty(),
			"Economy: each trained recruit must be announced once."
		)
	var legacy := _training_state(Run.LEGACY_RULES, [])
	Economy.recruit_specialist(legacy, "heavyweight")
	made = _train(legacy, total, 1)
	_expect(
		errors,
		(
			made.all(func(kind: String) -> bool: return kind.is_empty())
			and legacy.trained == 0
			and not legacy.to_dict().has("training")
		),
		"Economy: legacy rules must keep every Academy recruit a rookie (%s)." % [made]
	)
	_test_training_save(errors, base)


## A run saved between a training production and its settlement loads back and carries on
## exactly like the live run, and keeps cycling the won specialists.
static func _test_training_save(errors: Array, base: int) -> void:
	var s := _training_state(Run.RULES, ["dust_buster", "cord_cutter"])
	var academy := _academy_of(s)
	for _production in range(base + Data.ACADEMY_TRAIN_EVERY):
		s.tick = academy.due
		Economy.produce(s)
	_expect(
		errors,
		s.training.size() == 1 and s.trained == 1 and s.to_dict().has("training"),
		"Economy: a trained recruit awaiting settlement must be part of the state."
	)
	var loaded := RunState.from_dict(s.to_dict(), s.ruleset)
	_expect(
		errors,
		(
			JSON.stringify(loaded.to_dict(), "", true) == JSON.stringify(s.to_dict(), "", true)
			and loaded.training == s.training
			and loaded.trained == 1
		),
		"Economy: training state must survive save and load."
	)
	for state: RunState in [s, loaded]:
		state.settled_wave = 0
		Economy.settle(state)
	var next_live := _train(s, Data.ACADEMY_TRAIN_EVERY, 1)
	var next_loaded := _train(loaded, Data.ACADEMY_TRAIN_EVERY, 1)
	_expect(
		errors,
		(
			s.kittens[s.kittens.size() - Data.ACADEMY_TRAIN_EVERY - 1].specialty == "dust_buster"
			and next_live == next_loaded
			and next_live.back() == "cord_cutter"
			and loaded.to_dict() == s.to_dict()
		),
		(
			"Economy: a loaded run must keep cycling the won specialists (%s / %s)."
			% [next_live, next_loaded]
		)
	)


## The Kitchen serves a sushi food buff every KITCHEN_SUSHI_EVERY productions, rotating through
## SUSHI, only where the ruleset has food_buffs.
static func _test_kitchen_sushi(errors: Array) -> void:
	var bonus: Dictionary = Data.station("kitchen").bonus[0]
	var rotation: Array = [3, 6, 9, 12, 15, 18].map(
		func(produced: int) -> String: return Economy.bonus_output(bonus, produced)
	)
	_expect(
		errors,
		rotation == Data.SUSHI + [Data.SUSHI[0]] and Data.SUSHI.size() == 5,
		(
			"Economy: the kitchen bonus must rotate nigiri, maki, tamago, ebi, unagi and start over (%s)."
			% [rotation]
		)
	)
	for rules: String in [Run.RULES, Run.LEGACY_RULES]:
		var s := _state(rules)
		var kitchen := s.floors[0].elements[0]
		s.phase = "COMBAT"
		var served: Array = []
		for _production in range(Data.SUSHI.size() * Data.KITCHEN_SUSHI_EVERY):
			var before := s.pending.duplicate()
			s.tick = kitchen.due
			Economy.produce(s)
			for kind: String in Data.SUSHI:
				if s.pending.get(kind, 0) > before.get(kind, 0):
					served.append(kind)
		var power := Data.SUSHI.size() * Data.KITCHEN_SUSHI_EVERY
		if rules == Run.LEGACY_RULES:
			_expect(
				errors,
				served.is_empty() and s.pending.power == power,
				"Economy: legacy kitchens must serve no sushi (%s)." % [served]
			)
			Economy.settle(s)
			var saved_buffs: Dictionary = s.to_dict().buffs
			_expect(
				errors,
				not s.consumables.has("salmon_nigiri") and saved_buffs.keys() == ["power", "slow"],
				"Economy: legacy runs must neither stock nor save sushi buffs."
			)
			s.consumables["salmon_nigiri"] = 1
			_expect(
				errors,
				Economy.command(s, {"op": "use", "kind": "salmon_nigiri"}) == "unknown_consumable",
				"Economy: legacy runs must not use sushi buffs."
			)
			continue
		_expect(
			errors,
			served == Data.SUSHI and s.pending.power == power,
			(
				"Economy: every third kitchen production must add the next of the five sushi (%s)."
				% [served]
			)
		)
		var treats := s.achievements.treats
		Economy.settle(s)
		_expect(
			errors,
			(
				Data.SUSHI.all(func(kind: String) -> bool: return s.consumables[kind] == 1)
				and s.achievements.treats == treats + power
			),
			"Economy: settlement must stock one of each sushi, and only power counts as treats."
		)
		_expect(
			errors,
			(
				Economy.command(s, {"op": "use", "kind": "tuna_maki"}).is_empty()
				and s.buff_until("tuna_maki") == s.tick + Data.BUFF_DURATION.tuna_maki
				and s.consumables.tuna_maki == 0
			),
			"Economy: using tuna maki must start its timed buff."
		)
		var copy := RunState.from_dict(s.to_dict(), s.ruleset)
		_expect(
			errors,
			_same(copy, s) and copy.buff_until("tuna_maki") == s.buff_until("tuna_maki"),
			"Economy: a running sushi buff must survive the state dictionary."
		)


## The Ranger School serves a catnip scent every RANGER_CATNIP_EVERY productions, only where the
## ruleset has food_buffs; the scent is a combat consumable like the sushi.
static func _test_ranger_catnip(errors: Array) -> void:
	for rules: String in [Run.RULES, Run.LEGACY_RULES]:
		var s := _state(rules)
		var slot := -1
		while s.floors[0].elements.any(
			func(element: ElementState) -> bool: return element.cell == slot
		):
			slot -= 1
		var ranger := Economy._add_element(s, s.floors[0], "ranger", slot)
		s.phase = "COMBAT"
		var served: Array[int] = []
		for production in range(1, 2 * Data.RANGER_CATNIP_EVERY + 1):
			var before: int = s.pending.get(Data.CATNIP_SCENT, 0)
			s.tick = ranger.due
			Economy.produce(s)
			if s.pending.get(Data.CATNIP_SCENT, 0) > before:
				served.append(production)
		if rules == Run.LEGACY_RULES:
			_expect(
				errors,
				served.is_empty() and s.pending.intel == 2 * Data.RANGER_CATNIP_EVERY,
				"Economy: legacy ranger schools must serve no catnip scent (%s)." % [served]
			)
			Economy.settle(s)
			var saved_buffs: Dictionary = s.to_dict().buffs
			_expect(
				errors,
				not s.consumables.has(Data.CATNIP_SCENT) and not saved_buffs.has(Data.CATNIP_SCENT),
				"Economy: legacy runs must neither stock nor save the catnip scent."
			)
			s.consumables[Data.CATNIP_SCENT] = 1
			_expect(
				errors,
				(
					Economy.command(s, {"op": "use", "kind": Data.CATNIP_SCENT})
					== "unknown_consumable"
				),
				"Economy: legacy runs must not use the catnip scent."
			)
			continue
		_expect(
			errors,
			served == [Data.RANGER_CATNIP_EVERY, 2 * Data.RANGER_CATNIP_EVERY],
			"Economy: every third ranger production must add a catnip scent (%s)." % [served]
		)
		Economy.settle(s)
		_expect(
			errors,
			s.consumables[Data.CATNIP_SCENT] == 2,
			"Economy: settlement must stock the catnip scents."
		)
		for kind: String in ["ebi_nigiri", "unagi_roll", Data.CATNIP_SCENT]:
			s.consumables[kind] = 1
			s.tick = 100
			_expect(
				errors,
				(
					Economy.command(s, {"op": "use", "kind": kind}).is_empty()
					and s.buff_until(kind) == 100 + Data.BUFF_DURATION[kind]
					and s.consumables[kind] == 0
				),
				"Economy: using %s must start its 300-tick buff in combat." % kind
			)
		var copy := RunState.from_dict(s.to_dict(), s.ruleset)
		_expect(
			errors,
			(
				_same(copy, s)
				and copy.buff_until(Data.CATNIP_SCENT) == s.buff_until(Data.CATNIP_SCENT)
			),
			"Economy: a running catnip scent must survive the state dictionary."
		)
		s.phase = "CONCLAVE"
		s.consumables[Data.CATNIP_SCENT] = 1
		_expect(
			errors,
			Economy.command(s, {"op": "use", "kind": Data.CATNIP_SCENT}) == "wrong_phase",
			"Economy: the catnip scent is a combat consumable."
		)


## The Toy Workshop serves a laser pointer every TOY_LASER_EVERY productions where the ruleset
## has laser_pointer, and the pointer needs Chonkinator on the board.
static func _test_toy_laser(errors: Array) -> void:
	for rules: String in [Run.RULES, Run.LEGACY_RULES]:
		var s := _state(rules)
		var slot := -1
		while s.floors[0].elements.any(
			func(element: ElementState) -> bool: return element.cell == slot
		):
			slot -= 1
		var toy := Economy._add_element(s, s.floors[0], "toy", slot)
		s.phase = "COMBAT"
		var served: Array[int] = []
		for production in range(1, 2 * Data.TOY_LASER_EVERY + 1):
			var before: int = s.pending.get(Data.LASER_POINTER, 0)
			s.tick = toy.due
			Economy.produce(s)
			if s.pending.get(Data.LASER_POINTER, 0) > before:
				served.append(production)
		if rules == Run.LEGACY_RULES:
			_expect(
				errors,
				served.is_empty(),
				"Economy: legacy toy workshops must serve no laser pointer (%s)." % [served]
			)
			Economy.settle(s)
			var saved_consumables: Dictionary = s.to_dict().consumables
			_expect(
				errors,
				(
					not s.consumables.has(Data.LASER_POINTER)
					and not saved_consumables.has(Data.LASER_POINTER)
				),
				"Economy: legacy runs must neither stock nor save the laser pointer."
			)
			s.consumables[Data.LASER_POINTER] = 1
			s.phase = "COMBAT"
			_expect(
				errors,
				(
					Economy.command(s, {"op": "use", "kind": Data.LASER_POINTER})
					== "unknown_consumable"
				),
				"Economy: legacy runs must not use the laser pointer."
			)
			continue
		_expect(
			errors,
			served == [Data.TOY_LASER_EVERY, 2 * Data.TOY_LASER_EVERY],
			(
				"Economy: every %dth toy production must add a laser pointer (%s)."
				% [Data.TOY_LASER_EVERY, served]
			)
		)
		Economy.settle(s)
		_expect(
			errors,
			s.consumables[Data.LASER_POINTER] == 2,
			"Economy: settlement must stock the laser pointers."
		)
		# A regular wave has no Chonkinator: the pointer is refused and kept.
		s.phase = "COMBAT"
		s.events.clear()
		_expect(
			errors,
			(
				Economy.command(s, {"op": "use", "kind": Data.LASER_POINTER}) == "no_laser_target"
				and s.consumables[Data.LASER_POINTER] == 2
				and s.events.is_empty()
			),
			"Economy: without Chonkinator on the board the laser pointer must be refused and kept."
		)
		_expect(
			errors,
			not EconomyActions.actions(s).has({"op": "use", "kind": Data.LASER_POINTER}),
			"Economy: the action list must not offer a laser pointer without a target."
		)
		s.phase = "CONCLAVE"
		_expect(
			errors,
			Economy.command(s, {"op": "use", "kind": Data.LASER_POINTER}) == "wrong_phase",
			"Economy: the laser pointer is a combat consumable."
		)


## The fields of the events a state holds with this code.
static func _event_fields(s: RunState, code: String) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for event in s.events:
		if event.code == code:
			found.append(event.fields)
	return found


## A Toy Workshop at a free slot of the first floor, in combat so it produces.
static func _toy_state(rules: String) -> Array:
	var s := _state(rules)
	var slot := -1
	while s.floors[0].elements.any(
		func(element: ElementState) -> bool: return element.cell == slot
	):
		slot -= 1
	var toy := Economy._add_element(s, s.floors[0], "toy", slot)
	s.phase = "COMBAT"
	return [s, toy]


## The weapons a toy workshop queued, by production number, over the productions 1 to count.
static func _toy_weapon_log(s: RunState, toy: ElementState, count: int) -> Dictionary:
	var served_log := {}
	for production in range(1, count + 1):
		var before := s.pending.duplicate()
		s.tick = toy.due
		Economy.produce(s)
		var served: Array = []
		for kind: String in Data.TOY_WEAPONS + [Data.LASER_POINTER]:
			if s.pending.get(kind, 0) > before.get(kind, 0):
				served.append(kind)
		served_log[production] = served
	return served_log


## The Toy Workshop delivers a finished weapon every TOY_WEAPON_EVERY productions, a cannon and a
## sling in turn, only where the ruleset has toy_weapons. Storage rules apply as for any craft.
static func _test_toy_weapons(errors: Array) -> void:
	var legacy: Array = _toy_state(Run.LEGACY_RULES)
	var legacy_state: RunState = legacy[0]
	var legacy_toy: ElementState = legacy[1]
	var legacy_log := _toy_weapon_log(legacy_state, legacy_toy, 4 * Data.TOY_WEAPON_EVERY)
	_expect(
		errors,
		legacy_log.values().all(func(served: Array) -> bool: return served.is_empty()),
		"Economy: legacy toy workshops must deliver no weapons and no laser pointers."
	)
	var made: Array = _toy_state(Run.RULES)
	var s: RunState = made[0]
	var toy: ElementState = made[1]
	var served_log := _toy_weapon_log(s, toy, 4 * Data.TOY_WEAPON_EVERY)
	var expected := {5: ["cannon"], 10: ["sling"], 15: ["cannon"], 20: ["sling", "laser_pointer"]}
	for production: int in served_log:
		var served: Array = served_log[production]
		var weapons := served.filter(func(kind: String) -> bool: return kind != Data.LASER_POINTER)
		var want: Array = expected.get(production, [])
		_expect(
			errors,
			served == want or (production in [4, 8, 12, 16] and served == [Data.LASER_POINTER]),
			"Economy: toy production %d served %s, wanted %s." % [production, served, want]
		)
		_expect(
			errors,
			weapons == want.filter(func(kind: String) -> bool: return kind != Data.LASER_POINTER),
			(
				"Economy: toy production %d must deliver the rotation's weapon (%s)."
				% [production, weapons]
			)
		)
	_expect(
		errors,
		served_log[20] == ["sling", Data.LASER_POINTER],
		(
			"Economy: the 20th toy production must deliver the weapon and the laser pointer (%s)."
			% [served_log[20]]
		)
	)
	s.capacity = 1000
	var cannons_before: int = s.inventory.get("cannon", 0)
	var slings_before: int = s.inventory.get("sling", 0)
	Economy.settle(s)
	_expect(
		errors,
		(
			s.inventory.get("cannon", 0) == cannons_before + 2
			and s.inventory.get("sling", 0) == slings_before + 2
		),
		"Economy: settlement must store the finished weapons (%s)." % [s.inventory]
	)
	_expect(
		errors,
		s.consumables[Data.LASER_POINTER] == 5,
		"Economy: the laser pointer bonus must keep its own rhythm."
	)
	var delivered := _event_fields(s, "delivered")
	var cannons := delivered.filter(
		func(fields: Dictionary) -> bool: return fields.kind == "cannon"
	)
	_expect(
		errors,
		cannons.size() == 1 and cannons[0].count == 2 and cannons[0].station == "toy",
		"Economy: a weapon delivery must name the toy workshop (%s)." % [cannons]
	)


## A full storage sells each finished weapon at the overflow refund instead of keeping it.
static func _test_toy_weapons_overflow(errors: Array) -> void:
	var made: Array = _toy_state(Run.RULES)
	var s: RunState = made[0]
	var toy: ElementState = made[1]
	_toy_weapon_log(s, toy, 2 * Data.TOY_WEAPON_EVERY)
	s.pending.erase("mine")
	s.pending.erase("slow")
	s.capacity = Economy.inventory_used(s.inventory)
	var fish := s.fish
	var stored_before := s.inventory.duplicate()
	Economy.settle(s)
	var sold := _event_fields(s, "surplus_sold")
	var refund: int = maxi(1, Data.PRICES.cannon >> 2) + maxi(1, Data.PRICES.sling >> 2)
	var wave_fish: int = _event_fields(s, "wave_earned")[0].fish
	var sold_kinds: Array = sold.map(func(fields: Dictionary) -> Variant: return fields.kind)
	_expect(
		errors,
		(
			sold_kinds == ["cannon", "sling"]
			and s.fish == fish + wave_fish + refund
			and s.inventory == stored_before
		),
		"Economy: a full storage must sell the toy workshop's weapons for the overflow refund."
	)


## The weapon rotation follows the station's production count, which a save keeps.
static func _test_toy_weapons_save(errors: Array) -> void:
	var made: Array = _toy_state(Run.RULES)
	var s: RunState = made[0]
	var toy: ElementState = made[1]
	_toy_weapon_log(s, toy, 7)
	var copy := RunState.from_dict(s.to_dict(), s.ruleset)
	var is_toy := func(element: ElementState) -> bool: return element.kind == "toy"
	var copy_toy: ElementState = copy.floors[0].elements.filter(is_toy)[0]
	var rest := _toy_weapon_log(copy, copy_toy, 8)
	var original_rest := _toy_weapon_log(s, toy, 8)
	_expect(
		errors,
		rest == original_rest and rest[3] == ["sling"] and _same(copy, s),
		"Economy: a reloaded toy workshop must continue the weapon rotation (%s)." % [rest]
	)


static func _test_station_removal(errors: Array) -> void:
	var s := _state()
	var floor := s.floors[0]
	var kitchen := floor.elements[0]
	var cardboard := floor.elements[1]
	s.phase = "COMBAT"
	s.tick = kitchen.due
	Economy.produce(s)
	_expect(
		errors,
		s.pending == {"power": 1} and s.production_due == cardboard.due,
		"Economy: kitchen output should queue at its deadline while cardboard remains due."
	)
	var cardboard_due := cardboard.due
	s.tick = cardboard_due
	Economy.destroy(s, floor, cardboard)
	Economy.produce(s)
	_expect(
		errors,
		s.pending == {"power": 1} and s.production_due == kitchen.due,
		(
			"Economy: destroying the next scheduled station should preserve earlier output and "
			+ "remove its deadline."
		)
	)
	var replacement_slot := cardboard.cell
	s.phase = "CONCLAVE"
	s.inventory.cardboard = 1
	_expect(
		errors,
		(
			Economy
			. command(s, {"op": "place", "kind": "cardboard", "cell": replacement_slot})
			. is_empty()
		),
		"Economy: the freed attachment slot should accept a replacement."
	)
	var replacement := floor.elements[-1]
	_expect(
		errors,
		(
			replacement.due == cardboard_due + Data.station("cardboard").interval
			and replacement.produced == 0
		),
		"Economy: rebuilding should start a fresh station schedule."
	)
	s.phase = "COMBAT"
	s.tick = replacement.due - 1
	Economy.produce(s)
	_expect(
		errors,
		not s.pending.has("scrap"),
		"Economy: the replacement should wait for its own deadline."
	)
	s.tick += 1
	Economy.produce(s)
	_expect(
		errors,
		s.pending == {"power": 2, "scrap": 1},
		"Economy: rebuilding should resume production without inheriting the destroyed station's output."
	)


static func _test_assignment_limits(errors: Array) -> void:
	var s := _state()
	var floor := s.floors[0]
	Economy.command(s, {"op": "place", "kind": "cannon", "cell": floor.buildable[0]})
	var cannon := floor.elements[-1]
	var snapshot := s.copy()
	for id: Variant in [-2, s.kittens.size(), 2_147_483_647, 0.5]:
		_expect(
			errors,
			(
				(
					Economy.command(s, {"op": "assign", "id": cannon.id, "kitten": id})
					== "kitten_unavailable"
				)
				and _same(s, snapshot)
			),
			"Economy: invalid roster IDs must be rejected without changing assignment."
		)
	var last := s.kittens.size() - 1
	_expect(
		errors,
		(
			Economy.command(s, {"op": "assign", "id": cannon.id, "kitten": last}).is_empty()
			and cannon.kitten == last
		),
		"Economy: the last roster ID must remain assignable."
	)
	_expect(
		errors,
		(
			Economy.command(s, {"op": "assign", "id": cannon.id, "kitten": -1}).is_empty()
			and cannon.kitten == -1
		),
		"Economy: minus one must still explicitly clear the crew."
	)


static func _test_simultaneous_deliveries(errors: Array) -> void:
	var s := _state()
	var floor := s.floors[0]
	for starter: ElementState in floor.elements.duplicate():
		Economy.command(s, {"op": "demolish", "id": starter.id})
	s.inventory.toy = 2
	s.inventory.kitchen = 1
	for slot: int in [-1, -2]:
		_expect(
			errors,
			Economy.command(s, {"op": "place", "kind": "toy", "cell": slot}).is_empty(),
			"Economy: simultaneous delivery fixture must place both Toy Workshops."
		)
	var deadline: int = Data.station("toy").interval
	var kitchen_interval: int = Data.station("kitchen").interval
	s.tick = deadline - kitchen_interval
	_expect(
		errors,
		Economy.command(s, {"op": "place", "kind": "kitchen", "cell": -3}).is_empty(),
		"Economy: simultaneous delivery fixture must place the Kitchen."
	)
	s.capacity = 1
	for quantity: int in s.inventory.values():
		s.capacity += quantity
	s.achievements.treats = Data.COMFORT_MILESTONE - 1
	s.phase = "COMBAT"
	s.tick = deadline - 1
	Economy.produce(s)
	_expect(
		errors,
		s.pending.is_empty(),
		"Economy: simultaneous outputs must wait for the shared deadline."
	)

	var replay := s.copy()
	var reverse := s.copy()
	reverse.floors[0].elements.reverse()
	var fish := s.fish
	var mines: int = s.inventory.get("mine", 0)
	var roster_size := s.kittens.size()
	var refund := maxi(1, int(Data.PRICES.mine) >> 2)
	var wave_reward := 3 + s.combat.kills + (2 if s.combat.leaks == 0 else 0)
	for trial: RunState in [s, replay, reverse]:
		trial.tick = deadline
		Economy.produce(trial)
		_expect(
			errors,
			trial.pending == {"mine": 2, "power": 1},
			"Economy: two mines and one power consumable should queue on the same tick."
		)
		var expected_order := ["power", "mine"] if trial == reverse else ["mine", "power"]
		_expect(
			errors,
			trial.pending.keys() == expected_order,
			"Economy: reversal should exercise both orderings of the queued product types."
		)
		var start_event := trial.events.size()
		Economy.settle(trial)
		_expect(
			errors,
			(
				trial.inventory.mine == mines + 1
				and trial.fish == fish + wave_reward + refund
				and trial.achievements.crafted == 2
			),
			"Economy: exactly one mine should fill storage and one should sell."
		)
		_expect(
			errors,
			(
				trial.consumables.power == 1
				and trial.consumables.comfort == 1
				and trial.kittens.size() == roster_size + 1
			),
			"Economy: power and the treat milestone should deliver independently of full item storage."
		)
		var sold: int = Events.coarse(trial.events.slice(start_event)).count(
			{"code": "surplus_sold", "args": ["mine", refund]}
		)
		_expect(
			errors,
			sold == 1 and trial.pending.is_empty(),
			"Economy: settlement should emit one sale and clear the queue."
		)
		var filled: int = Events.coarse(trial.events.slice(start_event)).count(
			{"code": "delivery_filled_storage", "args": [trial.capacity, trial.capacity]}
		)
		_expect(
			errors,
			filled == 1,
			"Economy: filling storage should emit exactly one notice alongside overflow."
		)
		var settled := trial.copy()
		Economy.settle(trial)
		_expect(
			errors, _same(trial, settled), "Economy: retrying settlement should never pay again."
		)
	_expect(
		errors,
		_same(s, replay),
		"Economy: reproducing the same tick and settlement should match state and events exactly."
	)
	var received := Events.coarse(s.events)
	var reversed := Events.coarse(reverse.events)
	for event: Dictionary in received:
		_expect(
			errors,
			reversed.count(event) == received.count(event),
			"Economy: reversing simultaneous producers must preserve receipt types and counts."
		)
	reverse.floors[0].elements.reverse()
	reverse.events = s.events.duplicate()
	_expect(
		errors,
		_same(s, reverse),
		"Economy: reversing simultaneous producers may reorder receipts but should not change state."
	)


static func _test_ballista_shop(errors: Array) -> void:
	var kind := Data.BALLISTA
	for rules: String in [Run.RULES, Run.LEGACY_RULES]:
		var old := Run.new(42, rules)
		var snapshot := old.inspect()
		var snapshot_prices: Dictionary = snapshot.prices
		var snapshot_inventory: Dictionary = snapshot.inventory
		var snapshot_weapons: Dictionary = snapshot.weapons.base
		_expect(
			errors,
			(
				not snapshot_prices.has(kind)
				and not snapshot_inventory.has(kind)
				and not snapshot_weapons.has(kind)
				and snapshot.shop == ["cannon", "wrapper", "mine", "infirmary"]
			),
			"Economy: standard and legacy must preserve seed 42 offers and omit the endurance ballista."
		)
		old.s.inventory[kind] = 1
		var cell := old.s.floors[0].buildable[0]
		_expect(
			errors,
			old.apply({"op": "place", "kind": kind, "cell": cell}) == "no_element",
			"Economy: the ballista should be unavailable outside endurance."
		)

	var game: Run
	var offer := -1
	for seed in range(32):
		game = Run.new(seed, Run.ENDURANCE_RULES)
		var shop: Array = game.inspect().shop
		offer = shop.find(kind)
		if offer >= 0:
			break
	_expect(errors, offer >= 0, "Economy: endurance offers should include the ballista.")
	if offer < 0:
		return
	var before: Dictionary = game.inspect()
	var before_weapons: Dictionary = before.weapons.base
	_expect(
		errors,
		before.prices[kind] == Data.PRICES[kind] and before_weapons.has(kind),
		"Economy: endurance must advertise the ballista's price and weapon profile."
	)
	_expect(
		errors,
		(
			game.apply({"op": "buy", "index": offer}).is_empty()
			and game.s.fish == before.fish - Data.PRICES[kind]
		),
		"Economy: buying a ballista should charge its listed price."
	)
	var before_floors: Array = before.floors
	var first_floor: Dictionary = before_floors.front()
	var buildable: Array = first_floor.buildable
	var cell: int = buildable.front()
	var place := {"op": "place", "kind": kind, "floor": 0, "cell": cell}
	_expect(
		errors, game.actions().has(place), "Economy: actions should list legal ballista placements."
	)
	var receipt := {}
	_expect(
		errors,
		game.apply(place, false, receipt).is_empty() and receipt.result.kitten >= 0,
		"Economy: a placed ballista should receive an available kitten and a placement receipt."
	)
	game.s.fish = Data.PRICES[kind] + 1
	_expect(
		errors,
		(
			game.apply({"op": "upgrade", "id": receipt.result.id}, false, receipt).is_empty()
			and receipt.result.level == 2
			and game.s.fish == 0
		),
		"Economy: upgrading a ballista should use the normal price and return its upgraded level."
	)


static func _test_storage_upgrades(errors: Array) -> void:
	var legacy := _state()
	_expect(
		errors,
		(
			Economy.command(legacy, {"op": "expand_storage"}) == "unknown_command"
			and not EconomyActions.actions(legacy).has({"op": "expand_storage"})
		),
		"Economy: legacy towers must not offer storage upgrades."
	)
	var s := _state(Run.RULES)
	_expect(
		errors,
		not EconomyActions.actions(s).has({"op": "expand_storage"}),
		"Economy: an unaffordable storage upgrade should not be listed."
	)
	s.stock.scrap = 3
	_expect(
		errors,
		EconomyActions.actions(s).has({"op": "expand_storage"}),
		"Economy: Conclave should list an affordable storage upgrade."
	)
	s.stock.scrap = 2
	var feedback := {}
	_expect(
		errors,
		(
			(
				Economy.command(s, {"op": "expand_storage"}, false, false, feedback)
				== "insufficient_resources"
			)
			and feedback.details.scrap.missing == 1
			and s.capacity == Data.INITIAL_CAPACITY
		),
		"Economy: a storage upgrade without enough scrap should be rejected and itemized."
	)
	s.stock.scrap = 16
	var capacities: Array = []
	for price: int in Data.STORAGE_UPGRADE_COSTS:
		var before := s.stock.scrap
		_expect(
			errors,
			(
				Economy.command(s, {"op": "expand_storage"}).is_empty()
				and s.stock.scrap == before - price
			),
			"Economy: each storage upgrade should cost its listed scrap."
		)
		capacities.append(s.capacity)
	_expect(
		errors,
		(
			capacities
			== [Data.INITIAL_CAPACITY + 2, Data.INITIAL_CAPACITY + 4, Data.INITIAL_CAPACITY + 6]
		),
		"Economy: each storage upgrade should add two slots."
	)
	_expect(
		errors,
		(
			Economy.command(s, {"op": "expand_storage"}) == "max_storage"
			and s.stock.scrap == 0
			and Economy.storage_upgrade_quote(s).is_empty()
		),
		"Economy: storage upgrades should stop after three purchases."
	)
	s.phase = "COMBAT"
	s.storage_upgrades = 0
	s.stock.scrap = 3
	_expect(
		errors,
		Economy.command(s, {"op": "expand_storage"}) == "wrong_phase",
		"Economy: storage upgrades are Conclave-only."
	)


static func _test_comfort_milestones(errors: Array) -> void:
	var thresholds: Array = []
	for index in range(7):
		thresholds.append(Data.comfort_milestone(index))
	_expect(
		errors,
		thresholds == [8, 20, 40, 70, 108, 154, 208],
		"Economy: comfort milestones should follow 8, 20, 40 then gaps growing by 8."
	)
	var s := _state(Run.RULES)
	var roster := s.kittens.size()
	s.pending.power = 7
	Economy.settle(s)
	_expect(errors, s.consumables.comfort == 0, "Economy: no milestone before 8 treats.")
	s.settled_wave = 0
	s.pending.power = 33
	Economy.settle(s)
	_expect(
		errors,
		(
			s.achievements.treats == 40
			and s.achievements.comfort_milestones == 3
			and s.consumables.comfort == 3
			and s.kittens.size() == roster + 1
		),
		"Economy: crossing several milestones at once should award each, with one specialist only."
	)
	_expect(
		errors,
		Events.coarse(s.events).has({"code": "comfort_milestone", "args": [40]}),
		"Economy: later milestones should announce their treat threshold."
	)


static func _test_active_floor_crew(errors: Array) -> void:
	var s := _state()
	var lower := s.floors[0]
	s.inventory.cannon = 6
	for index in range(2):
		Economy.command(s, {"op": "place", "kind": "cannon", "cell": lower.buildable[index]})
	var old_crew: Array[int] = []
	for element in lower.elements:
		if element.kitten >= 0:
			old_crew.append(element.kitten)
	_expect(errors, old_crew.size() == 2, "Economy: both cannons should start crewed.")
	# Every other kitten is injured; a new floor's weapon takes a crew from the dormant floor.
	for kitten in s.kittens:
		if not old_crew.has(kitten.id):
			kitten.injured_until = s.tick + 1000
	s.floors.append(Board.generate(257, 2))
	Economy.add_floor(s)
	var upper := s.floors[1]
	s.events.clear()
	Economy.command(s, {"op": "place", "kind": "cannon", "cell": upper.buildable[0]})
	var fresh := upper.elements[-1]
	var moves := s.events.filter(func(event: Event) -> bool: return event.code == "crew_moved")
	var move: Event = moves[0] if not moves.is_empty() else null
	_expect(
		errors,
		(
			moves.size() == 1
			and move.fields.kitten == fresh.kitten
			and move.fields.floor == 1
			and move.fields.id == fresh.id
			and move.fields.from_floor == 0
			and move.fields.from_kind == "cannon"
		),
		"Economy: automatic crew moving between floors should emit crew_moved: %s" % [moves]
	)
	_expect(
		errors,
		fresh.kitten >= 0,
		"Economy: an active-floor weapon should take a dormant floor's automatic crew."
	)
	var kept := 0
	var survivor: ElementState = null
	for element in lower.elements:
		if element.kitten >= 0:
			kept += 1
			survivor = element
	_expect(errors, kept == 1, "Economy: only one dormant crew should be released.")
	# An explicit assignment stays.
	Economy.command(s, {"op": "assign", "id": survivor.id, "floor": 0, "kitten": survivor.kitten})
	Economy.command(s, {"op": "place", "kind": "cannon", "cell": upper.buildable[1]})
	_expect(
		errors,
		survivor.kitten >= 0,
		"Economy: an explicit assignment should survive automatic reassignment."
	)
	s.events.clear()
	var removed := Economy.command(s, {"op": "assign", "id": fresh.id, "kitten": -1})
	_expect(
		errors,
		removed.is_empty() and s.events.back().code == "crew_removed",
		"Economy: assign with kitten -1 should report crew_removed."
	)
	for kitten in s.kittens:
		kitten.injured_until = s.tick + 1000
	s.events.clear()
	Economy.command(s, {"op": "place", "kind": "cannon", "cell": upper.buildable[2]})
	var codes: Array = s.events.map(func(event: Variant) -> String: return event.code)
	_expect(
		errors,
		codes.has("placed_without_crew"),
		"Economy: placing a weapon nobody can crew should say so."
	)


## An injured kitten's weapon takes a healthy idle kitten at once, a weapon assigned by command
## included; without an idle kitten the weapon_unmanned event says why.
static func _test_injury_crew(errors: Array) -> void:
	var s := _state()
	var floor := s.floors[0]
	s.inventory.cannon = 2
	for index in range(2):
		Economy.command(s, {"op": "place", "kind": "cannon", "cell": floor.buildable[index]})
	var weapons: Array[ElementState] = []
	for element in floor.elements:
		if element.kind == "cannon":
			weapons.append(element)
	_expect(errors, weapons.size() == 2 and s.kittens.size() >= 3, "Economy: injury setup")
	# Automatic crew: an idle kitten steps in.
	var injured_auto := weapons[0].kitten
	s.events.clear()
	Economy.injure(s, injured_auto, weapons[0].id)
	_expect(
		errors,
		weapons[0].kitten >= 0 and weapons[0].kitten != injured_auto,
		"Economy: an idle kitten should crew the weapon of an injured kitten."
	)
	# Assigned by command: the same idle kitten steps in.
	var chosen := weapons[1].kitten
	Economy.command(s, {"op": "assign", "id": weapons[1].id, "kitten": chosen})
	s.events.clear()
	Economy.injure(s, chosen, weapons[1].id)
	var codes: Array = s.events.map(func(event: Variant) -> String: return event.code)
	_expect(
		errors,
		weapons[1].kitten >= 0 and not codes.has("weapon_unmanned"),
		"Economy: a weapon assigned by command should also get an idle kitten: %s" % [codes]
	)
	# No idle kitten left: the weapon stays unmanned and the event says so.
	for kitten in s.kittens:
		var crewing := kitten.id == weapons[0].kitten or kitten.id == weapons[1].kitten
		if not crewing:
			kitten.injured_until = s.tick + 1000
	s.events.clear()
	var last := weapons[1].kitten
	Economy.injure(s, last, weapons[1].id)
	codes = s.events.map(func(event: Variant) -> String: return event.code)
	_expect(
		errors,
		weapons[1].kitten < 0 and codes.has("weapon_unmanned"),
		"Economy: without an idle kitten the weapon is unmanned and says so: %s" % [codes]
	)


## A station gains a level on every STATION_UPGRADE_EVERY-th production up to STATION_MAX_LEVEL,
## each level shortens its interval by an eighth of the base, and the new interval counts from the
## production that levelled it up. Driven through produce() on the ticks the station falls due.
static func _test_station_levels(errors: Array) -> void:
	var s := _state(Run.RULES)
	var kitchen: ElementState = null
	for element: ElementState in s.floors[0].elements:
		if element.kind == "kitchen":
			kitchen = element
	_expect(errors, kitchen != null, "Economy: the starting kit must hold a Kitchen.")
	if kitchen == null:
		return
	s.phase = "COMBAT"
	s.events.clear()
	var interval: int = Data.station("kitchen").interval
	var every: int = Data.STATION_UPGRADE_EVERY
	var level := 1
	for production in range(1, 3 * every + 1):
		var due := kitchen.due
		s.tick = due
		Economy.produce(s)
		if production % every == 0 and level < Data.STATION_MAX_LEVEL:
			level += 1
		var step := interval - (interval >> 3) * (level - 1)
		_expect(
			errors,
			kitchen.produced == production and kitchen.level == level,
			"Economy: production %d should leave a station at level %d." % [production, level]
		)
		_expect(
			errors,
			kitchen.due == due + step,
			(
				"Economy: after production %d the next is %d ticks away, not %d."
				% [production, step, kitchen.due - due]
			)
		)
	var upgrades: Array = s.events.filter(
		func(event: Event) -> bool:
			return event.code == "production_upgraded" and event.fields.id == kitchen.id
	)
	_expect(
		errors,
		upgrades.size() == Data.STATION_MAX_LEVEL - 1,
		(
			"Economy: a station must announce each level up once and stop at the maximum level (%d)."
			% upgrades.size()
		)
	)
	_expect(
		errors,
		(
			kitchen.level == Data.STATION_MAX_LEVEL
			and interval - (interval >> 3) * (Data.STATION_MAX_LEVEL - 1) > 0
		),
		"Economy: a station at the maximum level keeps a positive interval."
	)


## A station destroyed on the very tick its level-up output falls due. Combat.tick destroys before
## Economy.produce runs on a tick, so the station never serves that output, never levels up and
## announces nothing; the pending output of earlier ticks stays. Destroyed after producing on that
## tick (the other order), the level-up has already happened and is announced for a station that
## is then gone.
static func _test_station_destroyed_on_level_up_tick(errors: Array) -> void:
	for produce_first: bool in [false, true]:
		var s := _state(Run.RULES)
		var floor := s.floors[0]
		var kitchen: ElementState = null
		for element: ElementState in floor.elements:
			if element.kind == "kitchen":
				kitchen = element
		_expect(errors, kitchen != null, "Economy: the starting kit must hold a Kitchen.")
		if kitchen == null:
			return
		s.phase = "COMBAT"
		s.events.clear()
		var every: int = Data.STATION_UPGRADE_EVERY
		for production in range(1, every):
			s.tick = kitchen.due
			Economy.produce(s)
		var pending_before: int = s.pending.get("power", 0)
		_expect(
			errors,
			kitchen.produced == every - 1 and kitchen.level == 1 and pending_before == every - 1,
			"Economy: the station should stand one output short of its level up."
		)
		var id := kitchen.id
		s.tick = kitchen.due
		if produce_first:
			Economy.produce(s)
			Economy.destroy(s, floor, kitchen, false, "chewed")
		else:
			Economy.destroy(s, floor, kitchen, false, "chewed")
			Economy.produce(s)
		var upgrades: Array = s.events.filter(
			func(event: Event) -> bool:
				return event.code == "production_upgraded" and event.fields.id == id
		)
		var served := 1 if produce_first else 0
		var label := "after producing" if produce_first else "before producing"
		_expect(
			errors,
			not floor.elements.has(kitchen) and s.lost_elements.has(str(id)),
			"Economy: a station destroyed on its level-up tick (%s) is gone and recorded." % label
		)
		_expect(
			errors,
			upgrades.size() == served and kitchen.level == 1 + served,
			(
				"Economy: destroyed on its level-up tick (%s), a station announces %d level ups."
				% [label, served]
			)
		)
		_expect(
			errors,
			s.pending.get("power", 0) == pending_before + served,
			(
				"Economy: destroyed on its level-up tick (%s), output %d is not queued."
				% [label, served]
			)
		)
		var cardboard := floor.elements[0]
		_expect(
			errors,
			s.production_due == cardboard.due,
			"Economy: only the surviving station keeps a production deadline (%s)." % label
		)
		var before := s.copy()
		s.tick = kitchen.due
		Economy.produce(s)
		_expect(
			errors,
			s.pending == before.pending and s.events.size() == before.events.size(),
			"Economy: a destroyed station produces nothing on later ticks (%s)." % label
		)


## Every 5th Cardboard output also serves a platform, outside the legacy rules. The 20th output
## is a multiple of both 4 and 5, so it delivers a relocate and a platform together.
static func _test_cardboard_platforms(errors: Array) -> void:
	var s := _state(Run.RULES)
	var cardboard: ElementState = null
	for element: ElementState in s.floors[0].elements:
		if element.kind == "cardboard":
			cardboard = element
	_expect(errors, cardboard != null, "Economy: the starting kit must hold a Cardboard Workshop.")
	if cardboard == null:
		return
	s.phase = "COMBAT"
	for output in range(1, 21):
		var platforms: int = s.pending.get("platform", 0)
		var relocates: int = s.pending.get("relocate", 0)
		Economy._produce_station(s, cardboard)
		var platform_now: int = s.pending.get("platform", 0)
		var relocate_now: int = s.pending.get("relocate", 0)
		_expect(
			errors,
			platform_now - platforms == (1 if output % Data.CARDBOARD_PLATFORM_EVERY == 0 else 0),
			"Economy: only every 5th Cardboard output should add a platform (output %d)." % output
		)
		_expect(
			errors,
			relocate_now - relocates == (1 if output % Data.CARDBOARD_RELOCATE_EVERY == 0 else 0),
			"Economy: the platform must not displace the relocate bonus (output %d)." % output
		)
	_expect(
		errors,
		s.pending.get("platform") == 4 and s.pending.get("relocate") == 5,
		"Economy: the 20th output should deliver both a relocate and a platform."
	)
	Economy.settle(s)
	_expect(
		errors,
		s.consumables.platform == 4 and s.consumables.relocate == 5,
		"Economy: a settled wave should deliver the platforms to the consumable stock."
	)
	var legacy := _state(Run.LEGACY_RULES)
	legacy.phase = "COMBAT"
	for element: ElementState in legacy.floors[0].elements:
		if element.kind == "cardboard":
			for _output in range(20):
				Economy._produce_station(legacy, element)
	_expect(
		errors,
		not legacy.pending.has("platform") and not legacy.consumables.has("platform"),
		"Economy: the legacy v0.1 rules should never produce or stock a platform."
	)


static func run() -> Array:
	var errors: Array = []
	_test_cardboard_platforms(errors)
	_test_station_levels(errors)
	_test_station_destroyed_on_level_up_tick(errors)
	_test_injury_crew(errors)
	_test_active_floor_crew(errors)
	_test_station_removal(errors)
	_test_assignment_limits(errors)
	_test_simultaneous_deliveries(errors)
	_test_ballista_shop(errors)
	var s := _state()
	_expect(errors, _same(s, _state()), "Economy: starter and shop should be seeded.")
	var floor := s.floors[0]
	_expect(
		errors,
		floor.elements.size() == 2,
		"Economy: starter stations should occupy attachment slots."
	)
	var snapshot := s.copy()
	var invalid := {"op": "place", "kind": "cannon", "cell": floor.goal}
	_expect(
		errors,
		Economy.command(s, invalid) == "invalid_tile" and _same(s, snapshot),
		"Economy: a rejected placement should leave the entire state unchanged."
	)
	s.fish = 0
	snapshot = s.copy()
	_expect(
		errors,
		Economy.command(s, {"op": "reroll"}) == "insufficient_fish" and _same(s, snapshot),
		"Economy: an unfunded reroll should leave offers and reroll count unchanged."
	)
	s.fish = 22
	var reserved := s.shop[0]
	_expect(
		errors,
		Economy.command(s, {"op": "reserve", "index": 0}).is_empty(),
		"Economy: reserve should hold an offer."
	)
	_expect(
		errors,
		Economy.command(s, {"op": "reroll"}).is_empty() and s.fish == 19,
		"Economy: paid reroll should debit the configured fee."
	)
	var offers := s.shop.duplicate()
	Economy.prepare(s)
	_expect(
		errors,
		offers == s.shop and s.reserved == [reserved],
		"Economy: repeated preparation should preserve refreshed offers and reservations."
	)
	_expect(
		errors,
		(
			Economy.command(s, {"op": "claim", "index": 0}).is_empty()
			and s.fish == 19 - Data.PRICES[reserved]
			and s.reserved.is_empty()
		),
		"Economy: a held offer should survive a reroll and be purchasable."
	)
	var first := floor.buildable[0]
	var second := floor.buildable[1]
	_expect(
		errors,
		Economy.command(s, {"op": "place", "kind": "cannon", "cell": first}).is_empty(),
		"Economy: inventory placement should succeed on a legal tile."
	)
	var cannon := floor.elements[-1]
	_expect(
		errors, cannon.kitten >= 0, "Economy: a placed cannon should be assigned a free kitten."
	)
	var kitten := cannon.kitten
	s.consumables.relocate = 1
	_expect(
		errors,
		(
			Economy.command(s, {"op": "relocate", "id": cannon.id, "cell": second}).is_empty()
			and cannon.cell == second
			and s.consumables.relocate == 0
		),
		"Economy: relocation should preserve the equipment ID and consume one item."
	)
	s.floors.append(Board.generate(257, 2))
	Economy.add_floor(s)
	var upper := s.floors[1]
	_expect(
		errors, upper.elements.is_empty(), "Economy: later floors should start with fresh boards."
	)
	_expect(
		errors,
		(
			Economy
			. command(s, {"op": "place", "kind": "cannon", "cell": upper.buildable[0]})
			. is_empty()
		),
		"Economy: remaining equipment should be available on the next floor."
	)
	var upper_cannon := upper.elements[0]
	_expect(
		errors,
		(
			Economy.command(s, {"op": "assign", "id": upper_cannon.id, "kitten": kitten}).is_empty()
			and cannon.kitten == -1
			and upper_cannon.kitten == kitten
		),
		"Economy: personnel transfers should clear the kitten's earlier assignment."
	)
	snapshot = s.copy()
	for c: Dictionary in EconomyActions.actions(s):
		var candidate := s.copy()
		_expect(
			errors,
			Economy.command(candidate, c).is_empty(),
			"Economy: listed action should be legal."
		)
	_expect(errors, _same(snapshot, s), "Economy: listing legal actions should preserve state.")
	Economy.produce(s)
	_expect(
		errors, _same(snapshot, s), "Economy: waiting in Conclave should not progress production."
	)
	s.phase = "PAUSED"
	snapshot = s.copy()
	Economy.produce(s)
	_expect(
		errors,
		(
			Economy.command(s, {"op": "demolish", "id": upper_cannon.id}) == "wrong_phase"
			and _same(snapshot, s)
		),
		"Economy: pause should freeze production and reject construction."
	)
	s.phase = "COMBAT"
	for tick in range(1, Data.station("kitchen").interval):
		s.tick = tick
		Economy.produce(s)
	_expect(
		errors, s.pending.is_empty(), "Economy: stations should wait for their first deadlines."
	)
	for tick in range(Data.station("kitchen").interval, Data.station("cardboard").interval + 1):
		s.tick = tick
		Economy.produce(s)
	_expect(
		errors,
		(
			s.pending.get("power", 0) > 0
			and s.pending.get("scrap", 0) > 0
			and s.consumables.power == 0
		),
		"Economy: old floors should queue production during combat."
	)
	Economy.destroy(s, upper, upper_cannon)
	_expect(
		errors,
		(
			upper.elements.is_empty()
			and s.kittens[kitten].injured_until == 0
			and Events.coarse(s.events).back() == {"code": "kitten_displaced", "args": [kitten]}
		),
		"Economy: destruction should remove the equipment and displace its kitten unhurt."
	)
	Economy.injure(s, kitten)
	_expect(
		errors,
		s.kittens[kitten].injured_until > s.tick and cannon.kitten == -1,
		"Economy: an injury should bench the kitten, and dormant floors are not crewed."
	)
	# Clear the spare so the specialist check below starts from an empty cannon.
	cannon.kitten = -1
	s.capacity = 0
	s.pending.mine = 2
	s.achievements.treats = Data.COMFORT_MILESTONE - 1
	var before := s.fish
	var starting_roster := s.kittens.size()
	Economy.settle(s)
	_expect(
		errors,
		(
			s.fish == before + 11
			and s.consumables.comfort == 1
			and s.stock.scrap > 0
			and s.pending.is_empty()
		),
		"Economy: settlement should deliver goods, sell overflow, and award the comfort milestone."
	)
	var specialist := s.kittens[-1]
	_expect(
		errors,
		(
			s.kittens.size() == starting_roster + 1
			and specialist.role == "specialist"
			and specialist.xp >= Data.VETERAN_XP
		),
		"Economy: the treat milestone should recruit a specialist qualified as a veteran."
	)
	s.phase = "CONCLAVE"
	Economy.command(s, {"op": "place", "kind": "cannon", "cell": upper.buildable[1]})
	var newest_cannon := upper.elements[0]
	Economy.prepare(s)
	_expect(
		errors,
		newest_cannon.kitten == specialist.id,
		"Economy: automatic assignment should prefer the available specialist over rookies."
	)
	s.phase = "COMBAT"
	snapshot = s.copy()
	Economy.settle(s)
	_expect(
		errors, _same(s, snapshot), "Economy: repeated settlement should never duplicate rewards."
	)
	_expect(
		errors,
		(
			Economy.command(s, {"op": "use", "kind": "power"}).is_empty()
			and s.buff_until("power") > s.tick
		),
		"Economy: combat power should activate a timed buff."
	)
	_expect(
		errors,
		Economy.command(s, {"op": "use", "kind": "comfort"}).is_empty() and s.comfort == 100,
		"Economy: the comfort reward should restore comfort."
	)
	s.tick = s.recovery_due - 1
	Economy.produce(s)
	_expect(
		errors,
		s.kittens[kitten].injured_until > s.tick,
		"Economy: a kitten should stay unavailable until its recovery deadline."
	)
	s.tick += 1
	Economy.produce(s)
	_expect(
		errors,
		s.kittens[kitten].injured_until == 0 and s.recovery_due == -1,
		"Economy: the recovery deadline should clear the kitten's injury once."
	)
	_test_infirmary(errors)
	_test_academy(errors)
	_test_academy_training(errors)
	_test_kitchen_sushi(errors)
	_test_ranger_catnip(errors)
	_test_toy_laser(errors)
	_test_toy_weapons(errors)
	_test_toy_weapons_overflow(errors)
	_test_toy_weapons_save(errors)
	_test_storage_upgrades(errors)
	_test_comfort_milestones(errors)
	return errors
