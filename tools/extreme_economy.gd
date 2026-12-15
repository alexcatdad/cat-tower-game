extends SceneTree
## Deterministic synthetic economy state. Run directly as a headless script.

const Board = preload("res://sim/board.gd")
const Data = preload("res://definitions/economy.gd")
const Economy = preload("res://sim/economy.gd")
const EconomyActions = preload("res://sim/economy_actions.gd")
const RunState = preload("res://sim/state/run_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const CombatState = preload("res://sim/state/combat_state.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const Rulesets = preload("res://definitions/rulesets.gd")
const Event = preload("res://sim/event.gd")
const SEED := 719
const FLOORS := 10
const DEFENDERS_PER_FLOOR := 10
const STAFF := 128
const BATCH_START := 2_147_483_600
const BATCH_TICKS := 40_000
const STOCK_COUNT := 1_000_000
const FISH := 1_000_000_000
const REROLLS := 128
const BUFF_USES := 512
var failures: Array[String] = []


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _same(a: RunState, b: RunState) -> bool:
	return a.to_dict() == b.to_dict()


func _state() -> RunState:
	var s := RunState.new(SEED, 4)
	s.tick = BATCH_START
	s.phase = "CONCLAVE"
	s.comfort = 33
	# The V1 catalog on generated open-grid floors, with sequential (not stacking) buffs and
	# without the post-v0.1 economy rules, as this
	# fixture has always used.
	s.use_ruleset(
		Ruleset.resolve(Rulesets.V1).with(
			{
				"storage_upgrades": false,
				"reservations_lapse": false,
				"comfort_milestones": false,
				"layout_floors": false,
				"buff_stacking": false
			}
		)
	)
	s.combat = CombatState.new(1000, 0)
	Economy.init(s)
	s.kittens.clear()
	for id in range(STAFF):
		s.kittens.append(KittenState.new(id, id % 17))
	s.fish = FISH
	s.inventory = {"cannon": FLOORS * DEFENDERS_PER_FLOOR, "mine": STOCK_COUNT, "lure": 1}
	for kind: String in Data.station_kinds():
		s.inventory[kind] = FLOORS * 3
	# The first floor exists before the Conclave opens, as in a real run; _build keeps it.
	s.floors.append(Board.generate(SEED, 1))
	Economy.prepare(s)
	return s


func _place(s: RunState, kind: String, cell: int, floor_index: int) -> String:
	return Economy.command(s, {"op": "place", "kind": kind, "cell": cell, "floor": floor_index})


func _stock_size(s: RunState) -> int:
	var size := 0
	for quantity: int in s.inventory.values():
		size += quantity
	return size


func _shop(s: RunState) -> void:
	var clone := s.copy()
	var reserve := {"op": "reserve", "index": 0}
	for state: RunState in [s, clone]:
		for index in range(Data.RESERVE_LIMIT):
			_expect(
				Economy.command(state, {"op": "reserve", "index": index}).is_empty(),
				"Reserve rejected before its cap"
			)
		_expect(
			Economy.command(state, {"op": "reserve", "index": 2}) == "reserve_full",
			"Reserve cap was bypassed"
		)
		_expect(
			Economy.command(state, reserve) == "invalid_offer", "A held offer remained reservable"
		)
		for _roll in range(REROLLS):
			_expect(
				Economy.command(state, {"op": "reroll"}).is_empty(), "Funded reroll was rejected"
			)
			var seen := {}
			for item: String in state.shop:
				seen[item] = true
			_expect(seen.size() == 4, "Reroll contained duplicate offers")
	_expect(
		(
			_same(s, clone)
			and s.fish == FISH - REROLLS * Data.REROLL_PRICE
			and s.reserved.size() == Data.RESERVE_LIMIT
		),
		"Rerolls diverged, charged the wrong amount, or dropped holds"
	)

	var claim := {"op": "claim", "index": 0}
	for capacity: int in [0, _stock_size(s)]:
		s.capacity = capacity
		var before := s.copy()
		_expect(
			Economy.command(s, claim) == "storage_full" and _same(s, before),
			"A full-capacity claim mutated stock"
		)
	s.capacity += 1
	var price: int = Data.PRICES[s.reserved[0]]
	var previous_fish: int = s.fish
	s.fish = price - 1
	_expect(Economy.command(s, claim) == "insufficient_fish", "A short claim took payment")
	s.fish = price
	_expect(
		Economy.command(s, claim).is_empty() and s.fish == 0 and _stock_size(s) == s.capacity,
		"An exactly funded claim with one slot should fill storage"
	)
	s.fish = previous_fish - price


func _build(s: RunState) -> int:
	var stations := 0
	var station_kinds := Data.station_kinds()
	for floor_index in range(FLOORS):
		if floor_index >= s.floors.size():
			s.floors.append(Board.generate(SEED + floor_index, floor_index + 1))
		var floor: FloorState = s.floors[floor_index]
		for slot in range(floor.slots):
			var kind: String = station_kinds[(slot + floor_index) % station_kinds.size()]
			if _place(s, kind, -slot - 1, floor_index).is_empty():
				stations += 1
		var former: ElementState = floor.elements.back()
		_expect(
			_place(s, former.kind, -floor.slots - 1, floor_index) == "invalid_attachment",
			"Attachment beyond the last legal slot was accepted"
		)
		for index in range(DEFENDERS_PER_FLOOR):
			_expect(
				_place(s, "cannon", floor.buildable[index], floor_index).is_empty(),
				"A legal defender placement failed"
			)
	var lower: FloorState = s.floors.front()
	var upper: FloorState = s.floors.back()
	var source: ElementState = lower.elements.back()
	var target: ElementState = upper.elements.back()
	_expect(
		(
			(
				Economy
				. command(
					s,
					{"op": "assign", "floor": FLOORS - 1, "id": target.id, "kitten": source.kitten}
				)
				. is_empty()
			)
			and source.kitten == -1
		),
		"Cross-floor assignment did not release its earlier post"
	)
	Economy.prepare(s)
	var assigned := {}
	var assignment_count := 0
	for floor in s.floors:
		for element in floor.elements:
			if element.kitten >= 0:
				assigned[element.kitten] = true
				assignment_count += 1
	_expect(
		(
			assigned.size() == assignment_count
			# The post that moved up leaves a weapon on a dormant floor unmanned: only the newest
			# floor's weapons are crewed automatically.
			and assignment_count == FLOORS * DEFENDERS_PER_FLOOR - 1
			and source.kitten == -1
		),
		"Automatic assignment failed to restore unique coverage"
	)

	_expect(
		_place(s, "lure", upper.buildable[DEFENDERS_PER_FLOOR], FLOORS - 1).is_empty(),
		"V1 lure placement failed"
	)
	var upgrade := {"op": "upgrade", "floor": FLOORS - 1, "id": upper.elements.back().id}
	_expect(Economy.command(s, upgrade).is_empty(), "Level two upgrade failed")
	var details := {}
	var rejection := Economy.command(s, upgrade, false, false, details)
	var itemized: Dictionary = details.get("details", {})
	var scrap_detail: Dictionary = itemized.get("scrap", {})
	var missing: int = scrap_detail.get("missing", 0)
	_expect(
		rejection == "insufficient_resources" and missing == 1,
		"Missing scrap was not rejected and itemized"
	)
	s.stock.scrap = 1
	_expect(
		Economy.command(s, upgrade).is_empty() and s.stock.scrap == 0,
		"Exact scrap did not fund a level three upgrade"
	)
	_expect(Economy.command(s, upgrade) == "max_level", "Upgrade cap was bypassed")
	var initial := s.copy()
	for invalid: Variant in [0.25, 2_147_483_647, 2_147_483_648, -2_147_483_648, INF, NAN]:
		_expect(
			Economy.command(s, {"op": "buy", "index": invalid}) == "invalid_offer",
			"Invalid numeric offer index was accepted"
		)
	_expect(_same(s, initial), "Invalid numeric commands mutated state")
	return stations


func _production(s: RunState) -> Dictionary:
	var first_due := s.production_due
	var snapshot := s.copy()
	Economy.produce(s)
	_expect(_same(s, snapshot), "Production advanced during Conclave")
	s.phase = "COMBAT"
	s.tick = first_due - 1
	Economy.produce(s)
	_expect(s.pending.is_empty(), "A station produced before its first deadline")
	s.tick = first_due
	Economy.produce(s)
	_expect(not s.pending.is_empty(), "Production missed its first deadline")
	var stepped := s.copy()
	s.tick = BATCH_START + BATCH_TICKS
	Economy.produce(s)
	for tick in range(first_due + 1, s.tick + 1):
		stepped.tick = tick
		Economy.produce(stepped)
	var same_floors: bool = s.to_dict().floors == stepped.to_dict().floors
	_expect(
		s.pending == stepped.pending and same_floors and s.production_due == stepped.production_due,
		"Catch-up production diverged from one-tick processing"
	)
	_expect(s.production_due > s.tick, "A production deadline was left in the past")
	var pending: Dictionary[String, int] = s.pending.duplicate()
	_expect(
		pending.size() == Data.OUTPUTS.size(),
		"The fixture failed to exercise all registered outputs"
	)
	var upgraded := 0
	for floor in s.floors:
		for element in floor.elements:
			if element.due >= 0:
				_expect(
					element.level == 3 and element.produced >= 8,
					"An active station missed its production upgrade thresholds"
				)
				upgraded += 1

	s.capacity = _stock_size(s)
	var previous_cap := s.capacity
	var previous_fish := s.fish
	var previous_kittens := s.kittens.size()
	var previous_event_count := s.events.size()
	Economy.settle(s)
	var sold: int = int(pending.mine) - 3
	# Storage is full, so every crafted weapon is sold at a quarter of its price, and a consumable
	# above the cap turns into fish.
	var crafted: int = int(pending.mine) + int(pending.cannon) + int(pending.sling)
	var crafted_fish := sold * maxi(1, int(Data.PRICES.mine) >> 2)
	crafted_fish += int(pending.cannon) * maxi(1, int(Data.PRICES.cannon) >> 2)
	crafted_fish += int(pending.sling) * maxi(1, int(Data.PRICES.sling) >> 2)
	var overflow_fish := 0
	for kind: String in Data.OUTPUTS:
		var output: Dictionary = Data.OUTPUTS[kind]
		if output.effect == "consumable" and s.ruleset.consumable_cap:
			overflow_fish += maxi(0, int(pending[kind]) - Data.CONSUMABLE_CAP)
	_expect(
		(
			s.capacity == previous_cap + 3
			and s.inventory.mine == STOCK_COUNT + 3
			and s.achievements.crafted == crafted
		),
		"Storage milestone and capacity-limited mine delivery were inconsistent"
	)
	# With 1,000 kills and no leaks, V1 pays 333 kill fish, 3 base and 2 bonus.
	var wave_fish := 338
	_expect(
		s.fish == previous_fish + wave_fish + crafted_fish + overflow_fish,
		"Overflow sales or regular settlement credited the wrong amount"
	)
	_expect(
		(
			s.kittens.size() == previous_kittens + int(pending.recruit) + 1
			and s.consumables.comfort == 1
			and s.achievements.treats == pending.power
			and s.lookout == 2
			and s.stock.scrap == pending.scrap
			and s.consumables.slow == mini(pending.slow, Data.CONSUMABLE_CAP)
			and s.consumables.power == mini(pending.power, Data.CONSUMABLE_CAP)
			and s.consumables.relocate == mini(pending.relocate, Data.CONSUMABLE_CAP)
			and s.pending.is_empty()
		),
		"Settlement lost output, recruits, or a milestone reward"
	)
	var delivered := {}
	var overflow_events := 0
	for event: Event in s.events.slice(previous_event_count):
		if event.code == "delivered":
			delivered[event.fields.kind] = event.fields.count
		elif event.code == "surplus_sold":
			overflow_events += 1
	_expect(
		delivered == pending and overflow_events == sold + pending.cannon + pending.sling,
		"Delivery events did not match credited and sold stock"
	)
	snapshot = s.copy()
	Economy.settle(s)
	_expect(_same(snapshot, s), "A second settlement changed the economy")
	s.wave += 1
	s.pending = {"power": 1, "mine": 1}
	Economy.settle(s)
	_expect(
		(
			s.capacity == previous_cap + 3
			and s.consumables.comfort == 1
			and s.kittens.size() == snapshot.kittens.size()
		),
		"Crossed milestones paid a second reward"
	)
	return {
		"queued": pending,
		"overflow_mines_sold": sold,
		"upgraded_stations": upgraded,
		"capacity_after": s.capacity
	}


func _actions(s: RunState) -> int:
	s.phase = "CONCLAVE"
	var snapshot := s.copy()
	var actions := EconomyActions.actions(s)
	_expect(_same(s, snapshot), "Listing a large command set mutated the economy")
	var assign_count := 0
	for action: Dictionary in actions:
		if action.op == "assign":
			assign_count += 1
		_expect(
			Economy.command(s, action, true).is_empty(), "An advertised command failed validation"
		)
	_expect(
		assign_count >= 40_000, "The fixture failed to exercise large-roster assignment choices"
	)
	var floor: FloorState = s.floors.back()
	var lure: ElementState = floor.elements.back()
	var target: int = floor.buildable[DEFENDERS_PER_FLOOR + 1]
	var relocations := s.consumables.relocate
	_expect(
		(
			Economy.command(s, {"op": "relocate", "id": lure.id, "cell": target}).is_empty()
			and lure.cell == target
			and s.consumables.relocate == relocations - 1
		),
		"Relocation failed to preserve the item and charge once"
	)
	_expect(
		Economy.command(s, {"op": "use", "kind": "slow"}) == "wrong_phase",
		"Conclave accepted a combat-only buff"
	)
	_expect(
		(
			Economy.command(s, {"op": "use", "kind": "comfort"}).is_empty()
			and s.comfort == 100
			and s.consumables.comfort == 0
		),
		"Conclave comfort reset did not consume its reward"
	)
	s.phase = "COMBAT"
	return actions.size()


func _deadlines(s: RunState) -> Dictionary:
	s.consumables.power = BUFF_USES
	for _use in range(BUFF_USES):
		_expect(
			Economy.command(s, {"op": "use", "kind": "power"}).is_empty(),
			"A stocked power buff was rejected"
		)
	var deadline := s.tick + BUFF_USES * Data.BUFF_DURATION.power
	_expect(
		s.buff_until("power") == deadline and s.consumables.power == 0,
		"Stacked buff deadline or count was incorrect"
	)
	_expect(
		Economy.command(s, {"op": "use", "kind": "power"}) == "no_consumable",
		"Empty power stock was usable"
	)
	s.consumables.power = 2
	s.tick = deadline
	_expect(
		(
			Economy.command(s, {"op": "use", "kind": "power"}).is_empty()
			and s.buff_until("power") == deadline + Data.BUFF_DURATION.power
		),
		"Buff activation at expiry used the wrong base"
	)
	s.tick = s.buff_until("power") + 1
	_expect(
		(
			Economy.command(s, {"op": "use", "kind": "power"}).is_empty()
			and s.buff_until("power") == s.tick + Data.BUFF_DURATION.power
		),
		"Expired buff activation used its old deadline"
	)
	var slow_count := s.consumables.slow
	_expect(
		(
			Economy.command(s, {"op": "use", "kind": "slow"}).is_empty()
			and s.buff_until("slow") == s.tick + Data.BUFF_DURATION.slow
			and s.consumables.slow == slow_count - 1
		),
		"Slow failed to start its deadline on a regular wave"
	)

	var floor: FloorState = s.floors.back()
	var defender := floor.elements[-2]
	var kitten := defender.kitten
	# Structural destruction displaces the crew unhurt (spec §7, since #8); injuries come from
	# combat. This fixture predates that rule and expected destruction to injure.
	Economy.destroy(s, floor, defender)
	_expect(
		kitten >= 0 and s.kittens[kitten].injured_until == 0,
		"Destroying equipment injured its crew"
	)
	Economy.injure(s, kitten)
	var recovery := s.tick + Data.INFIRMARY_TICKS
	_expect(
		kitten >= 0 and s.kittens[kitten].injured_until == recovery and s.recovery_due == recovery,
		"Infirmary recovery failed above the signed 32-bit boundary"
	)
	s.tick = recovery - 1
	Economy.produce(s)
	_expect(s.kittens[kitten].injured_until == recovery, "The kitten recovered one tick early")
	s.tick = recovery
	Economy.produce(s)
	_expect(
		s.kittens[kitten].injured_until == 0 and s.recovery_due == -1,
		"The kitten missed the recovery deadline"
	)
	return {"initial_stacked_power_ends": deadline, "recovery_at_tick": recovery}


func _initialize() -> void:
	var s := _state()
	_shop(s)
	var stations := _build(s)
	_expect(stations == 85, "Attachment population fell short of the fixture target")
	var production := _production(s)
	var legal_actions := _actions(s)
	var deadlines := _deadlines(s)
	var report := {
		"ok": failures.is_empty(),
		"errors": failures,
		"fixture":
		{
			"seed": SEED,
			"floors": FLOORS,
			"stations": stations,
			"infirmaries": s.infirmaries,
			"starting_staff": STAFF,
			"defenders_before_destruction": FLOORS * DEFENDERS_PER_FLOOR,
			"starting_fish": FISH,
			"starting_mines": STOCK_COUNT,
			"rerolls": REROLLS,
			"reserve_limit": Data.RESERVE_LIMIT,
			"start_tick": BATCH_START,
			"production_ticks": BATCH_TICKS,
			"stacked_power_uses": BUFF_USES,
		},
		"production": production,
		"deadlines": deadlines,
		"staff_after_settlement": s.kittens.size(),
		"legal_actions_checked": legal_actions,
		"state_hash": JSON.stringify(s.to_dict(), "", true).sha256_text(),
	}
	print(JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)
