extends RefCounted

const Data = preload("res://definitions/economy.gd")
const CombatData = preload("res://definitions/combat.gd")
const TowerData = preload("res://definitions/tower.gd")
const Board = preload("res://sim/board.gd")
const RunState = preload("res://sim/state/run_state.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const Event = preload("res://sim/event.gd")
const Random = preload("res://sim/random.gd")
const Remix = preload("res://sim/remix.gd")
const ConsumableCap = preload("res://sim/consumable_cap.gd")
const Modifiers = preload("res://sim/modifiers.gd")
const FloorTrait = preload("res://sim/floor_trait.gd")
const Encounter = preload("res://sim/encounter.gd")
const ActorContext = preload("res://sim/actors/actor_context.gd")


## Stocks a new tower with its ruleset's starting kit.
static func init(s: RunState) -> void:
	var kit: Dictionary = s.ruleset.starting_kit
	s.fish = kit.fish
	var kit_inventory: Dictionary = kit.inventory
	if s.prestige_generation > 0:
		# Human prestige: another starting weapon (sim/remix.gd).
		kit_inventory = Remix.inventory(s.seed, s.prestige_generation, s.ruleset)
	s.inventory.assign(kit_inventory)
	# Drawn by id (rendezvous hashing), so reordering the kit's list changes nothing.
	var random_extra: Array = kit.random_extra
	if not random_extra.is_empty():
		var extra := Random.pick(Random.derive(s.seed, Random.STARTING_KIT), random_extra)
		s.inventory[extra] = s.inventory.get(extra, 0) + 1
	var bonus: Dictionary = kit.get("extra_inventory", {})
	for kind: String in bonus:
		s.inventory[kind] = bonus[kind]
	s.stock = {"scrap": 0}
	s.capacity = Data.INITIAL_CAPACITY
	s.shop = []
	s.reserved = []
	s.shop_wave = 0
	s.rerolls = 0
	s.settled_wave = 0
	s.pending = {}
	s.trained = 0
	s.training = {}
	s.production_due = -1
	s.recovery_due = -1
	s.infirmaries = 0
	s.consumables = {"power": 0, "slow": 0, "comfort": 0, "relocate": 0}
	# Consumables behind a ruleset flag (the sushi) are stocked only where the ruleset has them,
	# so older rules keep their state dictionary.
	for kind: String in Data.CONSUMABLES:
		var consumable: Dictionary = Data.CONSUMABLES[kind]
		if consumable.has("requires") and s.ruleset.enables(consumable):
			s.consumables[kind] = 0
	s.modifiers.clear()
	s.achievements = RunState.AchievementsState.new()
	s.lookout = 0
	s.kittens = []
	s.next_element_id = 0
	var kitten_count: int = kit.kittens
	for _kitten in range(kitten_count):
		_recruit(s)
	if s.ruleset.keeps_current_rules_state():
		enable_current_rules(s)


static func add_floor(s: RunState) -> void:
	if s.floors.size() != 1:
		return
	var floor := s.floors[0]
	if not floor.elements.is_empty():
		return
	var starters: Array = s.ruleset.starting_kit.stations
	if s.prestige_generation > 0:
		starters = Remix.stations(s.seed, s.prestige_generation, s.ruleset)
	for slot in range(mini(floor.slots, starters.size())):
		var station_kind: String = starters[slot]
		_add_element(s, floor, station_kind, -1 - slot)


# Adds the state that post-v0.1 rules need. Legacy v0.1 towers never call this,
# so their state and replay digests stay unchanged.
static func enable_current_rules(s: RunState) -> void:
	s.current_rules = true
	s.storage_upgrades = 0
	s.reserved_waves = []
	s.achievements.tracks_comfort_milestones = true
	s.achievements.comfort_milestones = 0


## The descending campaign supplies a counter even without a Toy Workshop.
static func stock_boss_counter(s: RunState) -> void:
	if (
		s.ruleset.descending
		and s.ruleset.laser_pointer
		and s.wave == CombatData.V1_CHONKINATOR_WAVE
		and s.consumables.get(Data.LASER_POINTER, 0) <= 0
	):
		s.consumables[Data.LASER_POINTER] = 1


static func prepare(s: RunState) -> void:
	stock_boss_counter(s)
	if s.shop_wave != s.wave:
		s.shop_wave = s.wave
		s.rerolls = 0
		var stocked_before := not s.shop.is_empty()
		_refresh(s)
		# The wave's offers replace the last wave's; the first shop of a run has no earlier one.
		if stocked_before:
			var offers: Array[String] = []
			for offer in s.shop:
				if not offer.is_empty():
					offers.append(offer)
			s.events.append(Event.new("shop_stocked", {"wave": s.wave, "offers": offers}))
		_lapse_reservations(s)
	_auto_assign(s)


static func _lapse_reservations(s: RunState) -> void:
	if not s.ruleset.reservations_lapse:
		return
	for index in range(s.reserved.size() - 1, -1, -1):
		if s.wave - s.reserved_waves[index] >= Data.RESERVE_LAPSE_WAVES:
			s.events.append(Event.new("reservation_lapsed", {"kind": s.reserved[index]}))
			s.reserved.remove_at(index)
			s.reserved_waves.remove_at(index)


static func storage_upgrade_quote(s: RunState) -> Dictionary:
	if not s.ruleset.storage_upgrades or s.storage_upgrades >= Data.STORAGE_UPGRADE_COSTS.size():
		return {}
	var price: int = Data.STORAGE_UPGRADE_COSTS[s.storage_upgrades]
	return {
		"slots": Data.STORAGE_UPGRADE_SLOTS,
		"scrap": _resource_cost(price, s.stock.scrap),
		"remaining": Data.STORAGE_UPGRADE_COSTS.size() - s.storage_upgrades,
		"purchases_left": Data.STORAGE_UPGRADE_COSTS.size() - s.storage_upgrades,
	}


static func _refresh(s: RunState) -> void:
	s.shop = _draw_shop(s)


## The offers this wave and reroll count draw, whatever the shop holds now (bought and reserved
## slots stay empty), so an empty slot can tell what it held.
static func _draw_shop(s: RunState) -> Array[String]:
	# Offers are drawn by stable id (rendezvous hashing, see sim/random.gd): the order of
	# the catalog never matters, and a new element only changes a shop it lands in.
	var pool := s.ruleset.price_catalog().keys()
	if s.prestige_generation > 0:
		# Human prestige: the generation's shop leaves some kinds out (sim/remix.gd).
		for kind in Remix.excluded(s.seed, s.prestige_generation, s.ruleset):
			pool.erase(kind)
	# The first offer always comes from the first_offer pool (the starter weapons). Every
	# later offer draws from the rest of the catalog.
	var first_pool := pool.filter(
		func(kind: String) -> bool: return Data.has_tag(kind, "first_offer")
	)
	var first := Random.pick(Random.derive(s.seed, Random.SHOP, [s.wave, s.rerolls, 0]), first_pool)
	if (
		TowerData.SHOP_OFFERS == 4
		and s.ruleset.descending
		and not s.prestige_generation
		and not s.rerolls
	):
		match s.wave:
			1:
				return [first, "mine", "wrapper", Data.LURE]
			2:
				return [first, "cardboard", "academy", "wall"]
			3:
				return [first, "toy", "academy", "ranger"]
	pool.erase(first)
	var choices: Array[String] = [first]
	choices.append_array(
		Random.ranked(Random.derive(s.seed, Random.SHOP, [s.wave, s.rerolls, 1]), pool).slice(
			0, TowerData.SHOP_OFFERS - 1
		)
	)
	return choices


## Why an offer index is unavailable: out_of_range, sold (an empty shop slot that was bought)
## or reserved (an empty shop slot whose offer sits in the reserved list).
static func _offer_reason(op: String, index: int, size: int, reserved_at: int) -> String:
	var reason := "sold"
	if index < 0 or index >= size:
		reason = "out_of_range"
	elif reserved_at >= 0 and op != "claim":
		reason = "reserved"
	return reason


## The reserved-list index holding the offer an empty shop slot used to carry, or -1 when the slot
## was bought instead. The slot's offer is redrawn from the wave and reroll count, and counts as
## reserved when the reserved list holds that kind (from this wave when reservations lapse).
static func _reserved_index_of(s: RunState, op: String, index: int, size: int) -> int:
	if op == "claim" or index < 0 or index >= size:
		return -1
	var drawn := _draw_shop(s)
	if index >= drawn.size():
		return -1
	for at in range(s.reserved.size()):
		var current := not s.ruleset.reservations_lapse or s.reserved_waves[at] == s.wave
		if s.reserved[at] == drawn[index] and current:
			return at
	return -1


static func _recruit(s: RunState, role: String = "regular", specialty: String = "") -> void:
	var xp := Data.VETERAN_XP if role == "specialist" else 0
	var kitten := KittenState.new(s.kittens.size(), xp, role, specialty)
	# Specialists keep their own identity; only regular recruits roll a breed, by kitten id.
	if role == "regular" and s.ruleset.breeds:
		kitten.breed = Random.pick(
			Random.derive(s.seed, Random.BREED, [kitten.id]), Data.BREEDS.keys()
		)
	s.kittens.append(kitten)


## A boss specialist (Data.SPECIALISTS) joins as a veteran and is announced.
static func recruit_specialist(s: RunState, kind: String) -> void:
	_recruit(s, "specialist", kind)
	s.events.append(Event.new("specialist_joined", {"kind": kind, "kitten": s.kittens.size() - 1}))


## The boss specialist kinds (Data.SPECIALISTS) this run has recruited, in the order they were
## first recruited. Kittens never leave and a trained copy only follows its original, so the
## roster remembers it.
static func won_specialties(s: RunState) -> Array[String]:
	var won: Array[String] = []
	for kitten in s.kittens:
		if not kitten.specialty.is_empty() and not won.has(kitten.specialty):
			won.append(kitten.specialty)
	return won


## The kind the next training production teaches, or "" when no specialist was won yet.
static func next_trained_kind(s: RunState) -> String:
	var won := won_specialties(s)
	if won.is_empty():
		return ""
	return won[s.trained % won.size()]


## How many productions until this station trains its next recruit, or -1 when its recipe
## trains nothing under this ruleset. The production that trains is the one counted down to.
static func trains_in(s: RunState, element: ElementState) -> int:
	var training: Dictionary = Data.station(element.kind).get("training", {})
	if training.is_empty() or not s.ruleset.enables(training):
		return -1
	var every: int = training.every
	var base := _training_base(training)
	if element.produced < base:
		return base + every - element.produced
	return every - (element.produced - base) % every


## The productions a station makes before its training level.
static func _training_base(training: Dictionary) -> int:
	var level: int = training.level
	return (level - 1) * Data.STATION_UPGRADE_EVERY


static func _add_element(s: RunState, floor: FloorState, kind: String, cell: int) -> ElementState:
	var due := -1
	var station := Data.station(kind)
	if not station.is_empty():
		if station.get("ward", false):
			s.infirmaries += 1
		else:
			var station_interval: int = station.interval
			due = s.tick + station_interval
			s.production_due = _next_due(s.production_due, due)
	var element := ElementState.new(s.next_element_id, kind, cell)
	element.due = due
	floor.elements.append(element)
	s.next_element_id += 1
	return element


static func _find(elements: Array[ElementState], key: String, value: int) -> ElementState:
	for element in elements:
		if element.get(key) == value:
			return element
	return null


static func _kitten_by_id(s: RunState, id: int) -> KittenState:
	# Recruits have consecutive IDs and never leave the roster.
	if id < 0 or id >= s.kittens.size():
		return null
	return s.kittens[id]


static func _integer(c: Dictionary, key: String, fallback: int = -2147483648) -> int:
	var value: Variant = c.get(key)
	if (value is int or value is float) and value >= -2147483647 and value <= 2147483647:
		var number: float = value
		var whole := int(number)
		if whole == number:
			return whole
	return fallback


static func _unassign(s: RunState, kitten: int) -> void:
	for floor in s.floors:
		for element in floor.elements:
			if element.kitten == kitten:
				element.kitten = -1
				# A post that lost its kitten to another weapon is crewed automatically again;
				# only a deliberate assignment of -1 leaves a weapon empty.
				element.manual = false


## Crews every automatic weapon of the active floor that has no kitten while an idle healthy one
## exists (a wave starts only after this). Deliberately empty (manual) weapons stay empty.
static func crew_idle(s: RunState) -> void:
	_auto_assign(s)


## Crews every weapon the rules allow and reports each post whose kitten changed: crew_moved
## when a kitten came off a dormant floor's weapon, otherwise crew_assigned or crew_removed.
static func _auto_assign(s: RunState) -> void:
	var before := _posts(s)
	var first_event := s.events.size()
	_crew_posts(s)
	var moved := {}
	for index in range(first_event, s.events.size()):
		var event: Event = s.events[index]
		if event.code == "crew_moved":
			moved[event.fields.id] = true
			moved[event.fields.from_id] = true
	for floor_index in range(s.floors.size()):
		for element in s.floors[floor_index].elements:
			var was: int = before.get(element.id, -1)
			if element.kitten == was or moved.has(element.id) or not Data.is_manned(element.kind):
				continue
			var fields := {
				"kind": element.kind,
				"floor_number": floor_index + 1,
				"id": element.id,
				"floor": floor_index
			}
			if element.kitten >= 0:
				# String keys, not the StringName keys that dot assignment adds: the event schema
				# compares the keys with the declared strings.
				fields["kitten"] = element.kitten
				fields["previous"] = was
				s.events.append(Event.new("crew_assigned", fields))
			else:
				s.events.append(Event.new("crew_removed", fields))


## The kitten at each element, by element id (-1 for none).
static func _posts(s: RunState) -> Dictionary:
	var posts := {}
	for floor in s.floors:
		for element in floor.elements:
			posts[element.id] = element.kitten
	return posts


static func _crew_posts(s: RunState) -> void:
	var available: Array[KittenState] = []
	var assigned := {}
	for floor in s.floors:
		for element in floor.elements:
			if element.kitten >= 0:
				assigned[element.kitten] = true
	for kitten in s.kittens:
		if kitten.injured_until <= s.tick and not assigned.has(kitten.id):
			available.append(kitten)
	# Automatic crews on dormant floors are released when the active (newest) floor has
	# automatic weapons still without a kitten and no spare kitten is left for them.
	# Explicit (manual) assignments are never released.
	var released := {}
	var needed := 0
	for element in s.floors[s.floors.size() - 1].elements:
		if Data.is_manned(element.kind) and element.kitten == -1 and not element.manual:
			needed += 1
	for floor_index in range(s.floors.size() - 1):
		for element in s.floors[floor_index].elements:
			if needed <= available.size():
				break
			if (
				element.kitten >= 0
				and not element.manual
				and Data.is_manned(element.kind)
				and s.kittens[element.kitten].injured_until <= s.tick
			):
				available.append(s.kittens[element.kitten])
				released[element.kitten] = {
					"kind": element.kind, "id": element.id, "floor": floor_index
				}
				element.kitten = -1
	available.sort_custom(
		func(a: KittenState, b: KittenState) -> bool:
			return a.id < b.id if a.xp == b.xp else a.xp > b.xp
	)
	# Only the newest floor is crewed automatically: weapons on dormant floors do not fire,
	# and a kitten released from one stays idle.
	for floor_index in range(s.floors.size() - 1, s.floors.size() - 2, -1):
		for element in s.floors[floor_index].elements:
			if available.is_empty():
				return
			if Data.is_manned(element.kind) and element.kitten == -1 and not element.manual:
				var picked: KittenState = available.pop_front()
				element.kitten = picked.id
				if released.has(picked.id):
					var origin: Dictionary = released[picked.id]
					var from_floor: int = origin.floor
					s.events.append(
						Event.new(
							"crew_moved",
							{
								"kitten": picked.id,
								"kind": element.kind,
								"id": element.id,
								"floor": floor_index,
								"floor_number": floor_index + 1,
								"from_kind": origin.kind,
								"from_id": origin.id,
								"from_floor": from_floor,
								"from_floor_number": from_floor + 1
							}
						)
					)


## Healthy kittens with no weapon to crew.
static func _idle_kittens(s: RunState) -> int:
	var assigned := {}
	for floor in s.floors:
		for element in floor.elements:
			if element.kitten >= 0:
				assigned[element.kitten] = true
	var idle := 0
	for kitten in s.kittens:
		if kitten.injured_until <= s.tick and not assigned.has(kitten.id):
			idle += 1
	return idle


static func inventory_used(inventory: Dictionary[String, int]) -> int:
	var count := 0
	for qty: int in inventory.values():
		count += qty
	return count


static func storage_used(s: RunState) -> int:
	return inventory_used(s.inventory) - inventory_used(s.recovered)


static func _deliver(s: RunState, kind: String) -> void:
	if storage_used(s) < s.capacity:
		s.inventory[kind] = s.inventory.get(kind, 0) + 1
	else:
		var price: int = Data.PRICES[kind]
		var refund := maxi(1, price >> 2)
		s.fish += refund
		s.events.append(Event.new("surplus_sold", {"kind": kind, "fish": refund}))


static func _location(
	floor: FloorState, kind: String, cell: int, rules: Ruleset, id: int = -1
) -> String:
	var weapons_block := rules.weapons_block_path
	if Data.is_station(kind):
		if cell >= 0 or cell < -floor.slots:
			return "invalid_attachment"
	elif not Board.cell_refusal(floor, kind, cell).is_empty():
		return Board.cell_refusal(floor, kind, cell)
	elif Board.guarded(floor, cell, rules.entrance_guard):
		return "entrance_guarded"
	if _find(floor.elements, "cell", cell) != null:
		return "occupied"
	if Board.blocks(kind, weapons_block):
		var elements: Array[ElementState] = []
		for element in floor.elements:
			if element.id != id:
				elements.append(element)
		elements.append(ElementState.new(id, kind, cell))
		if not Board.entrances_open(floor.with_elements(elements), weapons_block):
			return "route_blocked"
	return ""


## The stored items, by kind, that a player could place.
static func stored(s: RunState) -> Dictionary:
	var stored := {}
	for item: String in s.inventory:
		if s.inventory[item] > 0:
			stored[item] = s.inventory[item]
	return stored


## Error details for a refused place or relocate cell: where this kind can go instead.
static func _location_feedback(
	s: RunState,
	floor: FloorState,
	kind: String,
	cell: int,
	error: String,
	feedback: Variant,
	given: Variant = null
) -> void:
	if feedback == null or error not in ["invalid_attachment", "invalid_tile", "occupied"]:
		return
	if error == "occupied":
		var holder: ElementState = _find(floor.elements, "cell", cell)
		var held: Dictionary = feedback
		held.details = {
			"kind": kind,
			"cell": cell,
			"floor": s.floors.find(floor),
			"holder_id": holder.id,
			"holder_kind": holder.kind
		}
		return
	# given is the cell as sent, so a reply can echo it (or say it is missing or not whole).
	var details := {"kind": kind, "cell": cell, "given": given, "station": Data.is_station(kind)}
	if Data.is_station(kind):
		var free: Array[int] = []
		for slot in range(floor.slots):
			if _find(floor.elements, "cell", -1 - slot) == null:
				free.append(-1 - slot)
		details.merge({"first_slot": -1, "last_slot": -floor.slots, "free_slots": free})
		# The other floors' free slots, for a station that did not fit here.
		var elsewhere: Array = []
		for at in range(s.floors.size()):
			var other := s.floors[at]
			if other == floor:
				continue
			var vacant: Array[int] = []
			for slot in range(other.slots):
				if _find(other.elements, "cell", -1 - slot) == null:
					vacant.append(-1 - slot)
			if not vacant.is_empty():
				elsewhere.append({"floor": at, "floor_number": at + 1, "free_slots": vacant})
		details.other_floors = elsewhere
	else:
		details.slots = floor.slots
		details.cell_kind = Board.cell_kind(floor, cell)
	var report: Dictionary = feedback
	report.details = details


static func _element_feedback(
	s: RunState,
	feedback: Variant,
	code: String,
	fields: Dictionary,
	element: ElementState,
	floor: int
) -> void:
	fields["id"] = element.id
	fields["level"] = element.level
	fields["floor"] = floor
	s.events.append(Event.new(code, fields))
	if feedback != null:
		var report: Dictionary = feedback
		report.result = {
			"id": element.id,
			"kind": element.kind,
			"cell": element.cell,
			"floor": floor,
			"level": element.level,
			"kitten": element.kitten
		}
		# The kitten crewing it brings its breed's effects (a sleepy cat fires half as often).
		if element.kitten >= 0 and element.kitten < s.kittens.size():
			var crew: KittenState = s.kittens[element.kitten]
			if not crew.breed.is_empty():
				report.result["kitten_breed"] = crew.breed


## The commands this module runs, all of them in the Conclave.
const CONCLAVE_OPS: Array[String] = [
	"reroll",
	"expand_storage",
	"buy",
	"reserve",
	"claim",
	"place",
	"upgrade",
	"demolish",
	"relocate",
	"assign",
	"pack_up",
	"toggle",
]

## Commands that take ids, a list of element ids, instead of one id.
const BATCH_OPS: Array[String] = ["demolish", "pack_up"]


## The invalid_argument refusal for a required or present argument that is missing, null or of the
## wrong type, or "". whole wants an int or a whole-valued float (JSON numbers arrive as floats);
## otherwise the argument is a non-empty string. The details name the argument and echo its value
## as sent. Nothing has changed when this returns an error.
static func _is_whole_number(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		var number: float = value
		return is_finite(number) and number == floorf(number)
	return false


static func _argument_error(
	c: Dictionary, name: String, whole: bool, required: bool, feedback: Variant
) -> String:
	var present := c.has(name) and c[name] != null
	if not present and not required and not c.has(name):
		return ""
	var value: Variant = c.get(name)
	var valid := false
	if present:
		if whole:
			valid = _is_whole_number(value)
		elif value is String:
			var text: String = value
			valid = not text.is_empty()
	if valid:
		return ""
	if feedback != null:
		var report: Dictionary = feedback
		report.details = {
			"argument": name,
			"given": value,
			"missing": not present or (not whole and value is String),
			"expected": "whole number" if whole else "string"
		}
	return "invalid_argument"


static func command(
	s: RunState,
	c: Dictionary,
	preview: bool = false,
	replaying: bool = false,
	feedback: Variant = null
) -> String:
	var report: Dictionary = feedback if feedback != null else {}
	var op: String = str(c.get("op", ""))
	var kind: String = str(c.get("kind", ""))
	if op == "use":
		var kind_error := _argument_error(c, "kind", false, true, feedback)
		if not kind_error.is_empty():
			return kind_error
		var use_cell_error := _argument_error(c, "cell", true, false, feedback)
		if not use_cell_error.is_empty():
			return use_cell_error
		var item: Dictionary = Data.CONSUMABLES.get(kind, Data.NO_TRAITS)
		if not s.ruleset.enables(item):
			item = Data.NO_TRAITS
		if item.is_empty():
			if feedback != null:
				var usable: Array[String] = []
				for known: String in Data.CONSUMABLES:
					var known_item: Dictionary = Data.CONSUMABLES[known]
					if s.ruleset.enables(known_item):
						usable.append(known)
				report.details = {"kind": kind, "kinds": usable, "relocate": kind == "relocate"}
			return "unknown_consumable"
		var phases: Array = item.get("phases", ["COMBAT"])
		if not phases.has(s.phase):
			return "wrong_phase"
		if s.consumables.get(kind, 0) <= 0:
			return "no_consumable"
		# An actor such as the fixed-speed climb ignores what the consumable changes. Older
		# journals can still contain one spent then.
		if s.immune_to(kind) and not replaying:
			return immune_error(kind)
		var target: ActorContext = null
		var tile_floor: FloorState = null
		var tile_cell := 0
		for effect: Dictionary in item.get("instant", []):
			# A platform needs a floor and an unbuildable interior cell on it.
			if effect.effect == "build_tile":
				var cell_error := _argument_error(c, "cell", true, true, feedback)
				if not cell_error.is_empty():
					return cell_error
				var tile_index := _integer(c, "floor") if c.has("floor") else s.floors.size() - 1
				if tile_index < 0 or tile_index >= s.floors.size():
					return "invalid_floor"
				tile_floor = s.floors[tile_index]
				tile_cell = _integer(c, "cell")
				var tile_error := Board.platform_refusal(tile_floor, tile_cell)
				if not tile_error.is_empty():
					if feedback != null and tile_error == "platform_off_board":
						# given is the cell as sent, so a reply can say it is missing or not whole.
						report.details = {"given": c.get("cell")}
					return tile_error
			if effect.effect == "restore_comfort":
				var restore_to: int = effect.to
				if s.comfort <= 0:
					return "comfort_unavailable"
				if s.comfort >= restore_to:
					return "comfort_full"
			# A distraction needs a body on the board to draw away, and does not stack.
			if effect.effect == "distract_boss":
				target = Encounter.distraction_target(s, kind)
				if target == null:
					var no_target: String = effect.no_target
					return no_target
				if target.module.distracted(target):
					var busy: String = effect.busy
					return busy
		if not preview:
			s.consumables[kind] -= 1
			for effect: Dictionary in item.get("instant", []):
				if effect.effect == "restore_comfort":
					var restore_to: int = effect.to
					s.comfort = restore_to
			var max_stacks: int = item.get("max_stacks", 1) if s.ruleset.buff_stacking else 1
			var until := Modifiers.use_consumable(s.modifiers, kind, s.tick, max_stacks)
			# until is the tick its effects hold until: a timed item's buff, or the end of a boss
			# distraction's chase. It is 0 for the other instant items.
			var used_until := until if item.has("effects") else 0
			for effect: Dictionary in item.get("instant", []):
				if effect.effect == "distract_boss":
					var chase_ticks: int = effect.ticks
					used_until = s.tick + chase_ticks
			# stacks counts the running stacks of a stackable buff, else 1.
			var use_stacks := (
				Modifiers.stacks_of(s.modifiers, kind, s.tick) if max_stacks > 1 else 1
			)
			s.events.append(
				Event.new("used", {"kind": kind, "until": used_until, "stacks": use_stacks})
			)
			if item.has("effects"):
				s.events.append(Event.new("buff_started", {"kind": kind, "until": until}))
				if max_stacks > 1:
					var stacks := Modifiers.stacks_of(s.modifiers, kind, s.tick)
					var effects: Array = item.effects
					var effect: Dictionary = effects[0]
					var per_stack: int = effect.value
					s.events.append(
						Event.new(
							"buff_stacked",
							{
								"kind": kind,
								"stacks": stacks,
								"max_stacks": max_stacks,
								"damage": per_stack * stacks,
								"until": until
							}
						)
					)
			for effect: Dictionary in item.get("instant", []):
				if effect.effect == "distract_boss":
					target.module.distract(target, effect)
				if effect.effect == "build_tile":
					Board.add_buildable(tile_floor, tile_cell)
					var tile_at := s.floors.find(tile_floor)
					s.events.append(
						Event.new(
							"platform_built",
							{"floor": tile_at, "floor_number": tile_at + 1, "cell": tile_cell}
						)
					)
			report.result = {"kind": kind, "left": s.consumables[kind]}
			if kind == "comfort":
				report.result.comfort = s.comfort
			if tile_floor != null:
				var built_at := s.floors.find(tile_floor)
				report.result.floor = built_at
				report.result.floor_number = built_at + 1
				report.result.cell = tile_cell
			# Only a timed item has an end tick; an instant one (comfort) has none.
			if item.has("effects"):
				report.result.until = until
				report.result.duration_ticks = until - s.tick
				if max_stacks > 1:
					var now_stacks := Modifiers.stacks_of(s.modifiers, kind, s.tick)
					var effects_now: Array = item.effects
					var effect_now: Dictionary = effects_now[0]
					var one_stack: int = effect_now.value
					report.result.stacks = now_stacks
					report.result.max_stacks = max_stacks
					report.result.damage = one_stack * now_stacks
					report.result.damage_per_stack = one_stack
					report.result.next_use_adds_stack = now_stacks < max_stacks
		return ""
	if op == "pack_up" and not s.ruleset.pack_up:
		return "unknown_command"
	if s.phase != "CONCLAVE":
		# An op that is no command at all is unknown in every phase, not out of phase.
		return "wrong_phase" if op in CONCLAVE_OPS else "unknown_command"
	if op == "reroll":
		if s.fish < Data.REROLL_PRICE:
			if feedback != null:
				report.details = {"fish": _resource_cost(Data.REROLL_PRICE, s.fish)}
			return "insufficient_fish"
		if not preview:
			s.fish -= Data.REROLL_PRICE
			s.rerolls += 1
			var before: Array[String] = s.shop.duplicate()
			_refresh(s)
			# How many slots offer the same kind as before: a new draw can repeat one.
			var unchanged := 0
			for index in range(mini(before.size(), s.shop.size())):
				if before[index] == s.shop[index] and not before[index].is_empty():
					unchanged += 1
			s.events.append(
				Event.new(
					"shop_refreshed",
					{"price": Data.REROLL_PRICE, "unchanged": unchanged, "slots": s.shop.size()}
				)
			)
			var offered: Array = []
			for index in range(s.shop.size()):
				if s.shop[index] != "":
					var offer_kind: String = s.shop[index]
					offered.append(
						{"index": index, "kind": offer_kind, "price": s.ruleset.price(offer_kind)}
					)
			report.result = {
				"price": Data.REROLL_PRICE,
				"fish": s.fish,
				"fish_left": s.fish,
				"rerolls": s.rerolls,
				"unchanged": unchanged,
				"offers": offered
			}
		return ""
	if op == "expand_storage":
		if not s.ruleset.storage_upgrades:
			return "unknown_command"
		var quote := storage_upgrade_quote(s)
		if quote.is_empty():
			return "max_storage"
		if quote.scrap.missing > 0:
			if feedback != null:
				report.details = _short_resources(
					{"fish": _resource_cost(0, s.fish), "scrap": quote.scrap}
				)
			return "insufficient_resources"
		if not preview:
			s.stock.scrap -= quote.scrap.required
			s.storage_upgrades += 1
			s.capacity += Data.STORAGE_UPGRADE_SLOTS
			s.events.append(Event.new("storage_upgraded", {"capacity": s.capacity}))
			report.result = {
				"slots_added": Data.STORAGE_UPGRADE_SLOTS,
				"capacity": s.capacity,
				"scrap_left": s.stock.scrap
			}
		return ""
	if op in ["buy", "reserve", "claim"]:
		var offers: Array[String] = s.reserved if op == "claim" else s.shop
		var index := _integer(c, "index")
		if index < 0 or index >= offers.size() or offers[index] == "":
			if feedback != null:
				# Bought and reserved offers leave an empty slot until the shop refreshes; claimed
				# ones leave the list.
				var reserved_at := _reserved_index_of(s, op, index, offers.size())
				report.details = {
					"index": c.get("index"),
					"offers": offers.size(),
					"reason": _offer_reason(op, index, offers.size(), reserved_at),
					"list": "reserved" if op == "claim" else "shop",
					"reserved_index": reserved_at,
					"available":
					range(offers.size()).filter(func(at: int) -> bool: return offers[at] != "")
				}
			return "invalid_offer"
		kind = offers[index]
		if op == "reserve":
			if s.reserved.size() >= Data.RESERVE_LIMIT:
				return "reserve_full"
		else:
			if ConsumableCap.at_cap(s, kind):
				if feedback != null:
					report.details = {
						"kind": kind, "held": s.consumables[kind], "cap": Data.CONSUMABLE_CAP
					}
				return "consumable_cap"
			var used := storage_used(s)
			if used >= s.capacity:
				if feedback != null:
					var inventory := {}
					for item: String in s.inventory:
						if s.inventory[item] > 0:
							inventory[item] = s.inventory[item]
					report.details = {"used": used, "capacity": s.capacity, "inventory": inventory}
				return "storage_full"
			if s.fish < s.ruleset.price(kind):
				if feedback != null:
					var price: int = s.ruleset.price(kind)
					report.details = {"kind": kind, "fish": _resource_cost(price, s.fish)}
				return "insufficient_fish"
		if not preview:
			if op == "reserve":
				s.reserved.append(kind)
				if s.ruleset.reservations_lapse:
					s.reserved_waves.append(s.wave)
			else:
				s.fish -= s.ruleset.price(kind)
				_deliver(s, kind)
			if op == "claim":
				offers.remove_at(index)
				if s.ruleset.reservations_lapse:
					s.reserved_waves.remove_at(index)
			else:
				offers[index] = ""
			s.events.append(Event.new(op, {"kind": kind}))
			report.result = {
				"kind": kind,
				"index": index,
				"price": 0 if op == "reserve" else s.ruleset.price(kind),
				"claim_price": s.ruleset.price(kind),
				"fish": s.fish,
				"fish_left": s.fish,
				"list": "reserved" if op == "reserve" else "stored"
			}
			if op != "reserve" and Data.is_manned(kind):
				report.result.idle_kittens = _idle_kittens(s)
		return ""
	if op not in ["place", "upgrade", "demolish", "relocate", "assign", "pack_up", "toggle"]:
		return "unknown_command"
	var argument_error := ""
	if op == "place":
		argument_error = _argument_error(c, "kind", false, true, feedback)
	if argument_error.is_empty():
		var needs_cell := op in ["place", "relocate"]
		argument_error = _argument_error(c, "cell", true, needs_cell, feedback)
	if not argument_error.is_empty():
		return argument_error
	var floor_index := _integer(c, "floor") if c.has("floor") else s.floors.size() - 1
	if floor_index < 0 or floor_index >= s.floors.size():
		return "invalid_floor"
	var floor := s.floors[floor_index]
	if c.has("ids") and op in BATCH_OPS:
		return _batch(s, c, floor_index, preview, replaying, feedback)
	if op == "place":
		if not s.ruleset.sells(kind) or s.inventory.get(kind, 0) <= 0:
			if feedback != null:
				var placed_on: Array = []
				for at in range(s.floors.size()):
					var count := 0
					for element in s.floors[at].elements:
						if element.kind == kind:
							count += 1
					if count > 0:
						placed_on.append({"floor": at, "floor_number": at + 1, "count": count})
				report.details = {
					"kind": kind,
					"known": s.ruleset.sells(kind),
					"inventory": stored(s),
					"placed": placed_on
				}
			return "no_element"
		var cell := _integer(c, "cell")
		var error := _location(floor, kind, cell, s.ruleset)
		if not error.is_empty():
			_location_feedback(s, floor, kind, cell, error, feedback, c.get("cell"))
			return error
		# An item with an arrow takes its facing (right when omitted); it is no argument elsewhere.
		var facing := ""
		if Data.element(kind).get("facing", false):
			facing = str(c.get("facing", "right"))
			if not Board.FACINGS.has(facing):
				if feedback != null:
					report.details = {"facing": c.get("facing"), "facings": Board.FACINGS}
				return "invalid_facing"
		elif c.has("facing"):
			if feedback != null:
				report.details = {"kind": kind, "facing": c.get("facing")}
			return "invalid_facing"
		# A floor trait (cluttered) charges fish to place a wall there.
		var surcharge := 0
		if kind == "wall":
			surcharge = FloorTrait.amount(floor.trait_id, "wall_fish")
		if s.fish < surcharge:
			if feedback != null:
				report.details = {"kind": kind, "fish": _resource_cost(surcharge, s.fish)}
			return "insufficient_fish"
		if not preview:
			s.fish -= surcharge
			s.inventory[kind] -= 1
			if s.recovered.has(kind):
				s.recovered[kind] -= 1
				if s.recovered[kind] == 0:
					s.recovered.erase(kind)
			var placed := _add_element(s, floor, kind, cell)
			placed.facing = facing
			# A packed-up item comes back at the level it had (highest first).
			var levels: Array = s.stored_levels.get(kind, [])
			if not levels.is_empty():
				var restored_level: int = levels.pop_front()
				placed.level = restored_level
				if levels.is_empty():
					s.stored_levels.erase(kind)
			# The crew events follow the placed event they result from.
			var before_crew := s.events.size()
			_auto_assign(s)
			var crew_events: Array[Event] = s.events.slice(before_crew)
			s.events.resize(before_crew)
			_element_feedback(
				s,
				feedback,
				"placed",
				{"kind": kind, "floor_number": floor_index + 1, "cell": cell},
				placed,
				floor_index
			)
			if surcharge > 0 and feedback != null:
				var placed_report: Dictionary = feedback
				var placed_result: Dictionary = placed_report.result
				placed_result["fish_spent"] = surcharge
				placed_result["fish_left"] = s.fish
			if feedback != null and not facing.is_empty():
				var facing_report: Dictionary = feedback
				var facing_result: Dictionary = facing_report.result
				facing_result["facing"] = facing
			if feedback != null and cell < 0:
				var collides := Encounter.boss_slot_collision(s, floor_index, cell)
				if not collides.is_empty():
					var route_report: Dictionary = feedback
					var route_result: Dictionary = route_report.result
					route_result.boss_route = {"boss": collides, "floor": floor_index, "cell": cell}
			s.events.append_array(crew_events)
			if Data.is_manned(kind) and placed.kitten == -1:
				s.events.append(
					Event.new(
						"placed_without_crew",
						{
							"kind": kind,
							"floor_number": floor_index + 1,
							"id": placed.id,
							"floor": floor_index,
							"idle_kittens": _idle_kittens(s)
						}
					)
				)
		return ""
	# upgrade, assign, toggle, demolish and pack_up may name the element by the cell it stands on.
	if (
		not c.has("id")
		and c.has("cell")
		and op in ["upgrade", "assign", "toggle", "demolish", "pack_up"]
	):
		c = c.duplicate()
		var at_cell := _find(floor.elements, "cell", _integer(c, "cell"))
		if at_cell != null:
			c["id"] = at_cell.id
	var element := _find(floor.elements, "id", _integer(c, "id"))
	if element == null:
		if feedback != null:
			var lost: Dictionary = s.lost_elements.get(str(c.get("id")), {})
			var missing_report: Dictionary = feedback
			if not lost.is_empty():
				missing_report.details = {"id": c.get("id"), "destroyed": lost.duplicate()}
			else:
				# An id on another floor: say which one, since floor defaults to the newest.
				for other in range(s.floors.size()):
					var other_floor: FloorState = s.floors[other]
					if (
						other != floor_index
						and _find(other_floor.elements, "id", _integer(c, "id"))
					):
						missing_report.details = {
							"id": c.get("id"),
							"floor": floor_index,
							"floor_defaulted": not c.has("floor"),
							"found_on_floor": other
						}
						break
		return "invalid_element"
	kind = element.kind
	var previous_kitten := -1
	var taken_from := {}
	# A demolished or packed-up element sets its kitten free for a weapon still without one.
	var freed_kitten := false
	match op:
		"toggle":
			if not Data.element(kind).get("gate", false):
				if feedback != null:
					report.details = {"kind": kind, "id": element.id}
				return "not_a_gate"
			# Closing a gate is a placement: it must leave every entrance a route.
			if element.open:
				var closed := ElementState.new(element.id, element.kind, element.cell)
				var elements: Array[ElementState] = []
				for other in floor.elements:
					elements.append(closed if other.id == element.id else other)
				if not Board.entrances_open(floor.with_elements(elements)):
					return "route_blocked"
			if not preview:
				element.open = not element.open
				s.events.append(
					Event.new(
						"gate_opened" if element.open else "gate_closed",
						{
							"kind": kind,
							"id": element.id,
							"cell": element.cell,
							"floor": floor_index,
							"floor_number": floor_index + 1
						}
					)
				)
				if feedback != null:
					report.result = {
						"id": element.id,
						"kind": kind,
						"cell": element.cell,
						"open": element.open,
						"floor": floor_index,
						"floor_number": floor_index + 1
					}
			return ""
		"assign":
			if not Data.is_manned(kind):
				if feedback != null:
					report.details = {
						"kind": kind,
						"manned":
						s.ruleset.price_catalog().keys().filter(
							func(item: String) -> bool: return Data.is_manned(item)
						)
					}
				return "unmanned_type"
			var kitten := _integer(c, "kitten")
			var recruit := _kitten_by_id(s, kitten)
			if kitten != -1 and (recruit == null or recruit.injured_until > s.tick):
				return "kitten_unavailable"
			if element.kitten == kitten and element.manual:
				if feedback != null and kitten == -1:
					# No kitten is involved: the weapon already has none.
					report.details = {"kitten": -1, "kind": kind}
				return "already_assigned"
			if not preview:
				previous_kitten = element.kitten
				if kitten >= 0:
					# A kitten crewing another weapon leaves it: that post is now empty.
					for other_index in range(s.floors.size()):
						for other in s.floors[other_index].elements:
							if other.kitten == kitten and other != element:
								taken_from = {
									"id": other.id,
									"kind": other.kind,
									"floor": other_index,
									"floor_number": other_index + 1
								}
					_unassign(s, kitten)
					if not taken_from.is_empty():
						s.events.append(Event.new("crew_removed", taken_from.duplicate()))
				element.kitten = kitten
				element.manual = true
		"upgrade":
			if Data.is_station(kind):
				return "automatic_upgrade"
			if element.level >= Data.MAX_EQUIPMENT_LEVEL:
				return "max_level"
			var cost := _upgrade_cost(s, element)
			if cost.fish.missing > 0 or cost.scrap.missing > 0:
				if feedback != null:
					report.details = cost
				return "insufficient_resources"
			if not preview:
				s.fish -= cost.fish.required
				s.stock.scrap -= cost.scrap.required
				element.level += 1
				_element_feedback(
					s,
					feedback,
					"upgrade",
					{"kind": kind, "floor_number": floor_index + 1},
					element,
					floor_index
				)
				if feedback != null:
					var upgraded: Dictionary = report.result
					upgraded.merge(
						{
							"fish_spent": cost.fish.required,
							"scrap_spent": cost.scrap.required,
							"fish": s.fish,
							"fish_left": s.fish,
							"scrap": s.stock.scrap,
							"scrap_left": s.stock.scrap
						}
					)
			return ""
		"pack_up":
			if Data.is_station(kind):
				return "station_kind"
			if Data.blocks_path(kind):
				return "barricade_kind"
			if floor_index >= s.floors.size() - 1:
				return "active_floor"
			var scrap_price := Data.pack_up_price(element.level)
			var scrap_cost := _resource_cost(scrap_price, s.stock.scrap)
			if scrap_cost.missing > 0:
				if feedback != null:
					report.details = {"fish": _resource_cost(0, s.fish), "scrap": scrap_cost}
				return "insufficient_resources"
			var used := storage_used(s)
			if used >= s.capacity:
				if feedback != null:
					report.details = {
						"used": used,
						"capacity": s.capacity,
						"inventory": stored(s),
						"op": "pack_up"
					}
				return "storage_full"
			if not preview:
				report.result = _store_defender(s, floor_index, element, scrap_price)
			return ""
		"demolish":
			if not preview:
				var released_kitten := element.kitten
				freed_kitten = released_kitten >= 0
				_remove_element(s, floor, element)
				var refunded := demolish_refund(
					s.ruleset.demolish_refunds_upgrades, kind, element.level
				)
				var refund: int = refunded.fish
				var refund_scrap: int = refunded.scrap
				s.fish += refund
				s.stock.scrap += refund_scrap
				report.result = {
					"id": element.id,
					"kind": kind,
					"floor": floor_index,
					"floor_number": floor_index + 1,
					"cell": element.cell,
					"refund_fish": refund,
					"refund_scrap": refund_scrap,
					"fish": s.fish,
					"fish_left": s.fish,
					"scrap": s.stock.scrap,
					"scrap_left": s.stock.scrap,
					"kitten_released": released_kitten
				}
		"relocate":
			if s.consumables.relocate <= 0:
				return "no_consumable"
			var cell := _integer(c, "cell")
			var error := _location(floor, kind, cell, s.ruleset, element.id)
			if not error.is_empty():
				_location_feedback(s, floor, kind, cell, error, feedback, c.get("cell"))
				return error
			if not preview:
				var from_cell := element.cell
				s.consumables.relocate -= 1
				element.cell = cell
				report.result = {
					"id": element.id,
					"kind": kind,
					"floor": floor_index,
					"floor_number": floor_index + 1,
					"from_cell": from_cell,
					"cell": cell,
					"kitten": element.kitten,
					"relocate_left": s.consumables.relocate
				}
	if not preview:
		if op == "assign":
			report.result = {
				"id": element.id,
				"kind": kind,
				"floor": floor_index,
				"floor_number": floor_index + 1,
				"kitten": element.kitten,
				"previous_kitten": previous_kitten,
				"taken_from": taken_from if not taken_from.is_empty() else null
			}
		var fields := {"kind": kind, "floor_number": floor_index + 1, "id": element.id}
		match op:
			"assign":
				fields["kitten"] = element.kitten
			"relocate":
				fields["cell"] = element.cell
			"demolish":
				fields["refund"] = report.result.refund_fish
		fields["floor"] = floor_index
		if op == "assign" and element.kitten == -1:
			# Only a weapon that had a kitten lost its crew; one already empty is merely marked
			# as left unmanned by choice, which changes nothing to report.
			if previous_kitten != -1:
				fields.erase("kitten")
				s.events.append(Event.new("crew_removed", fields))
		else:
			s.events.append(Event.new(op, fields))
		# The weapon this kitten left is refilled by an idle healthy kitten at once, the
		# way the end-of-wave pass does it. Weapons assigned -1 are manual and stay empty.
		if (op == "assign" and not taken_from.is_empty()) or freed_kitten:
			_auto_assign(s)
	return ""


## Clearing a floor returns the full loadout without using shop storage.
static func recover_defenders(s: RunState) -> void:
	var index := s.floors.size() - 1
	for element: ElementState in s.floors[index].elements.duplicate():
		if not Data.is_station(element.kind) and not Data.blocks_path(element.kind):
			_store_defender(s, index, element, 0)
			s.recovered[element.kind] = s.recovered.get(element.kind, 0) + 1


static func _store_defender(
	s: RunState, index: int, element: ElementState, price: int
) -> Dictionary:
	var kind := element.kind
	_remove_element(s, s.floors[index], element)
	s.stock.scrap -= price
	s.inventory[kind] = s.inventory.get(kind, 0) + 1
	var levels: Array = s.stored_levels.get(kind, [])
	levels.append(element.level)
	levels.sort_custom(func(a: int, b: int) -> bool: return a > b)
	s.stored_levels[kind] = levels
	var fields := {
		"kind": kind,
		"id": element.id,
		"floor": index,
		"floor_number": index + 1,
		"level": element.level,
		"scrap_spent": price,
		"scrap_left": s.stock.scrap
	}
	s.events.append(Event.new("packed_up", fields))
	return fields.merged({"stored": s.inventory[kind], "kitten_released": element.kitten})


## demolish or pack_up for each id of c.ids in order, as one command. Every id is checked
## first, on a copy of the state, so one that would fail leaves the run unchanged: the error
## is that id's own, with details naming the failed id and its position. A reply lists each
## id's own result.
static func _batch(
	s: RunState, c: Dictionary, floor_index: int, preview: bool, replaying: bool, feedback: Variant
) -> String:
	var report: Dictionary = feedback if feedback != null else {}
	var listed: Variant = c.ids
	var ids: Array[int] = []
	var seen := {}
	var valid := listed is Array and not c.has("id")
	if valid:
		var items: Array = listed
		valid = not items.is_empty()
		for item: Variant in items:
			var id := _integer({"id": item}, "id")
			valid = valid and id != -2147483648 and not seen.has(id)
			seen[id] = true
			ids.append(id)
	if not valid:
		if feedback != null:
			report.details = {"ids": listed, "id_given": c.has("id")}
		return "invalid_ids"
	var single := c.duplicate()
	single.erase("ids")
	var trial := s.copy()
	for index in range(ids.size()):
		single.id = ids[index]
		var trial_feedback := {}
		var error := command(trial, single, false, replaying, trial_feedback)
		if not error.is_empty():
			if feedback != null:
				var details: Dictionary = trial_feedback.get("details", {})
				details = details.duplicate()
				details.failed_id = ids[index]
				details.failed_index = index
				details.nothing_changed = true
				report.details = details
			return error
	if preview:
		return ""
	var results: Array = []
	var money := 0
	var scrap_money := 0
	for id in ids:
		single.id = id
		var one := {}
		var error := command(s, single, false, replaying, one)
		if not error.is_empty():
			return error
		var one_result: Dictionary = one.get("result", {})
		results.append(one_result)
		money += one_result.get("refund_fish", one_result.get("scrap_spent", 0))
		scrap_money += one_result.get("refund_scrap", 0)
	var op: String = c.op
	report.result = {
		"floor": floor_index,
		"floor_number": floor_index + 1,
		"count": ids.size(),
		"results": results
	}
	if op == "demolish":
		report.result.refund_fish = money
		report.result.refund_scrap = scrap_money
		report.result.fish = s.fish
		report.result.scrap = s.stock.scrap
		report.result.scrap_left = s.stock.scrap
	else:
		report.result.scrap_spent = money
		report.result.scrap_left = s.stock.scrap
	return ""


static func produce(s: RunState) -> void:
	if s.phase != "COMBAT":
		return
	if s.recovery_due >= 0 and s.tick >= s.recovery_due:
		s.recovery_due = -1
		var recovered := false
		for kitten in s.kittens:
			if kitten.injured_until > s.tick:
				s.recovery_due = _next_due(s.recovery_due, kitten.injured_until)
			elif kitten.injured_until > 0:
				kitten.injured_until = 0
				recovered = true
				s.events.append(Event.new("kitten_recovered", {"kitten": kitten.id}))
		if recovered:
			_auto_assign(s)
	if s.production_due < 0 or s.tick < s.production_due:
		return
	s.production_due = -1
	for floor_index in range(s.floors.size()):
		for element in s.floors[floor_index].elements:
			if element.due < 0:
				continue
			while element.due <= s.tick:
				_produce_station(s, element, floor_index)
			s.production_due = _next_due(s.production_due, element.due)


static func _next_due(existing: int, candidate: int) -> int:
	return candidate if existing < 0 else mini(existing, candidate)


static func _produce_station(s: RunState, element: ElementState, floor_index: int = -1) -> void:
	var kind := element.kind
	var recipe := Data.station(kind)
	element.produced += 1
	var recipe_output: String = recipe.output
	_queue(s, recipe_output)
	for bonus: Dictionary in recipe.get("bonus", []):
		var every: int = bonus.every
		if element.produced % every == 0 and s.ruleset.enables(bonus):
			_queue(s, bonus_output(bonus, element.produced))
	var training: Dictionary = recipe.get("training", {})
	if not training.is_empty() and s.ruleset.enables(training):
		var served: int = element.produced - _training_base(training)
		var every: int = training.every
		var training_level: int = training.level
		if element.level >= training_level and served % every == 0:
			var trained_kind := next_trained_kind(s)
			if not trained_kind.is_empty():
				s.trained += 1
				var queued: int = s.pending[recipe_output]
				s.training[queued - 1] = trained_kind
	if (
		element.produced % Data.STATION_UPGRADE_EVERY == 0
		and element.level < Data.STATION_MAX_LEVEL
	):
		element.level += 1
		var upgraded_interval: int = recipe.interval
		s.events.append(
			Event.new(
				"production_upgraded",
				{
					"kind": kind,
					"level": element.level,
					"id": element.id,
					"floor": floor_index,
					"produced": element.produced,
					"every": Data.STATION_UPGRADE_EVERY,
					"interval": upgraded_interval - (upgraded_interval >> 3) * (element.level - 1)
				}
			)
		)
	var interval: int = recipe.interval
	element.due += interval - (interval >> 3) * (element.level - 1)


## What a station bonus serves on the station's produced-th production (a multiple of its
## every): its output, or the next entry of its rotation, counted from the first serving.
static func bonus_output(bonus: Dictionary, produced: int) -> String:
	if not bonus.has("rotation"):
		return bonus.output
	var rotation: Array = bonus.rotation
	@warning_ignore("integer_division")
	var every: int = bonus.every
	return rotation[(produced / every - 1) % rotation.size()]


static func _queue(s: RunState, kind: String) -> void:
	s.pending[kind] = s.pending.get(kind, 0) + 1


static func settle(s: RunState) -> void:
	if s.settled_wave >= s.wave:
		return
	s.settled_wave = s.wave
	var no_arrival_bonus := 2 if s.combat.leaks == 0 else 0
	var kill_fish := s.combat.kills
	if s.ruleset.descending:
		@warning_ignore("integer_division")
		kill_fish = kill_fish / 3
	var earned := 3 + kill_fish + no_arrival_bonus
	# A floor trait (drafty) pays more for each repelled mob.
	var battlefield: FloorState = s.floors.back()
	earned += s.combat.kills * FloorTrait.amount(battlefield.trait_id, "kill_fish")
	s.fish += earned
	s.events.append(
		Event.new(
			"wave_earned",
			{
				"wave": s.wave,
				"fish": earned,
				"kills": s.combat.kills,
				"no_arrival_bonus": no_arrival_bonus
			}
		)
	)
	var crafts := false
	for kind: String in s.pending:
		crafts = crafts or Data.OUTPUTS[kind].effect == "craft"
	var used_before := storage_used(s) if crafts else -1
	for kind: String in s.pending:
		var count: int = s.pending[kind]
		var output: Dictionary = Data.OUTPUTS[kind]
		var recruits: Array[int] = []
		match output.effect:
			"recruit":
				for _kitten in range(count):
					recruits.append(s.kittens.size())
					var position := recruits.size() - 1
					if s.training.has(position):
						var trained_kind: String = s.training[position]
						_recruit(s, "specialist", trained_kind)
						s.events.append(
							Event.new(
								"specialist_trained",
								{"kind": trained_kind, "kitten": s.kittens.size() - 1}
							)
						)
						continue
					_recruit(s)
					var recruit: KittenState = s.kittens.back()
					if not recruit.breed.is_empty():
						s.events.append(
							Event.new(
								"kitten_recruited", {"kitten": recruit.id, "breed": recruit.breed}
							)
						)
			"lookout":
				var lookout_max: int = output.max
				s.lookout = mini(lookout_max, s.lookout + count)
			"stock":
				s.stock[kind] += count
			"craft":
				for _craft in range(count):
					s.achievements.crafted += 1
					if s.achievements.crafted == Data.STORAGE_MILESTONE:
						s.capacity += Data.STORAGE_MILESTONE_SLOTS
						s.events.append(
							Event.new(
								"storage_expanded",
								{"slots": Data.STORAGE_MILESTONE_SLOTS, "capacity": s.capacity}
							)
						)
					_deliver(s, kind)
			"consumable":
				ConsumableCap.add(s, kind, count)
				if output.get("treats", false):
					var before := s.achievements.treats
					s.achievements.treats += count
					if s.ruleset.comfort_milestones:
						_award_comfort_milestones(s)
					elif (
						before < Data.COMFORT_MILESTONE
						and s.achievements.treats >= Data.COMFORT_MILESTONE
					):
						ConsumableCap.add(s, "comfort", 1)
						_recruit(s, "specialist")
						s.events.append(
							Event.new(
								"treat_milestone",
								{"kitten": s.kittens.size() - 1, "item": "comfort"}
							)
						)
		var station_kind := Data.producer(kind)
		s.events.append(
			Event.new(
				"delivered",
				{
					"count": count,
					"kind": kind,
					"station": station_kind,
					"floors": _station_floors(s, station_kind),
					"kittens": recruits
				}
			)
		)
	if used_before >= 0 and used_before < s.capacity and storage_used(s) == s.capacity:
		s.events.append(
			Event.new("delivery_filled_storage", {"used": s.capacity, "capacity": s.capacity})
		)
	s.pending.clear()
	s.training.clear()


## The floor indexes holding a station of this kind, oldest floor first.
static func _station_floors(s: RunState, station_kind: String) -> Array[int]:
	var floors: Array[int] = []
	for floor_index in range(s.floors.size()):
		for element in s.floors[floor_index].elements:
			if element.kind == station_kind:
				floors.append(floor_index)
				break
	return floors


## The battle has moved up: every kitten whose post on a dormant floor was set automatically
## is released and idle. Posts set by command (manual) stay. Returns one crew_released event
## for each, in floor and element order.
static func release_dormant_crews(s: RunState) -> Array[Event]:
	var events: Array[Event] = []
	for floor_index in range(s.floors.size() - 1):
		for element in s.floors[floor_index].elements:
			if element.kitten >= 0 and not element.manual:
				events.append(
					Event.new(
						"crew_released",
						{
							"kitten": element.kitten,
							"kind": element.kind,
							"id": element.id,
							"floor": floor_index,
							"floor_number": floor_index + 1
						}
					)
				)
				element.kitten = -1
	return events


## How many kittens are posted on floors below the newest one.
static func dormant_crew(s: RunState) -> int:
	var count := 0
	for floor_index in range(s.floors.size() - 1):
		for element in s.floors[floor_index].elements:
			if element.kitten >= 0:
				count += 1
	return count


static func _award_comfort_milestones(s: RunState) -> void:
	while s.achievements.treats >= Data.comfort_milestone(s.achievements.comfort_milestones):
		var threshold := Data.comfort_milestone(s.achievements.comfort_milestones)
		s.achievements.comfort_milestones += 1
		ConsumableCap.add(s, "comfort", 1)
		if s.achievements.comfort_milestones == 1:
			_recruit(s, "specialist")
			s.events.append(
				Event.new("treat_milestone", {"kitten": s.kittens.size() - 1, "item": "comfort"})
			)
		else:
			s.events.append(
				Event.new("comfort_milestone", {"treats": threshold, "item": "comfort"})
			)


## Removes a structure for good, with no refund (a boss destroying it). announce_boss: also
## report it as boss_destroyed, whose text names Chonkinator; an actor that announces the
## removal itself passes false.
static func destroy(
	s: RunState,
	floor: FloorState,
	element: ElementState,
	announce_boss: bool = true,
	cause: String = ""
) -> void:
	if not floor.elements.has(element):
		return
	# The run remembers what was lost, so a later command on the id can say why it is gone.
	s.lost_elements[str(element.id)] = {
		"kind": element.kind, "floor": s.floors.find(floor), "wave": s.wave, "cause": cause
	}
	# Structural destruction displaces the crew into the personnel pool unhurt.
	var displaced := element.kitten
	_remove_element(s, floor, element)
	var floor_index := s.floors.find(floor)
	if announce_boss:
		s.events.append(
			Event.new(
				"boss_destroyed",
				{
					"kind": element.kind,
					"cell": element.cell,
					"id": element.id,
					"floor": floor_index,
					"floor_number": floor_index + 1
				}
			)
		)
	s.events.append(
		Event.new(
			"element_destroyed",
			{"id": element.id, "kind": element.kind, "cell": element.cell, "floor": floor_index}
		)
	)
	if displaced >= 0:
		s.events.append(Event.new("kitten_displaced", {"kitten": displaced}))


static func injure(s: RunState, kitten_id: int, weapon_id: int = -1) -> void:
	var kitten := _kitten_by_id(s, kitten_id)
	if kitten == null:
		return
	var breed := Data.breed(kitten.breed)
	var injury_proof: bool = breed.get("injury_proof", false)
	if injury_proof:
		return
	var duration := Data.INFIRMARY_TICKS if s.infirmaries > 0 else Data.RECOVERY_TICKS
	# A quick healer (recovery_percent) needs that share of the time, the Infirmary's included.
	var recovery_percent: int = breed.get("recovery_percent", 100)
	@warning_ignore("integer_division")
	duration = duration * recovery_percent / 100
	kitten.injured_until = s.tick + duration
	s.recovery_due = _next_due(s.recovery_due, kitten.injured_until)
	# An assignment by command ends with the kitten: the weapon is crewed automatically again.
	for floor in s.floors:
		for element in floor.elements:
			if element.kitten == kitten_id:
				element.manual = false
	_unassign(s, kitten_id)
	s.events.append(
		Event.new(
			"kitten_injured",
			{
				"kitten": kitten_id,
				"duration": duration,
				"until": kitten.injured_until,
				"weapon_id": weapon_id
			}
		)
	)
	# A healthy spare kitten steps in to crew the abandoned weapon.
	_auto_assign(s)
	# Without one, the weapon stands idle: say which.
	for floor_index in range(s.floors.size()):
		for element in s.floors[floor_index].elements:
			if element.id == weapon_id and weapon_id >= 0 and element.kitten < 0:
				s.events.append(
					Event.new(
						"weapon_unmanned",
						{
							"weapon_id": weapon_id,
							"kind": element.kind,
							"floor": floor_index,
							"floor_number": floor_index + 1,
							"kitten": kitten_id
						}
					)
				)


## The consumable that restores comfort in this ruleset, or "" when it has none.
static func comfort_consumable(s: RunState) -> String:
	for kind: String in Data.CONSUMABLES:
		var item: Dictionary = Data.CONSUMABLES[kind]
		if not s.ruleset.enables(item):
			continue
		for effect: Dictionary in item.get("instant", []):
			if effect.effect == "restore_comfort":
				return kind
	return ""


## Warnings for a wave about to start: the active (top) floor has no crewed weapon able to
## fire (floor_undefended), or has weapons without a kitten (weapons_unmanned). Both name the
## kittens still crewing dormant floors, which only assign can move.
static func crew_warnings(s: RunState) -> Array[Event]:
	var warnings: Array[Event] = []
	var active := s.floors.size() - 1
	var assigned := {}
	var dormant_crew := 0
	for floor_index in range(s.floors.size()):
		for element in s.floors[floor_index].elements:
			if element.kitten >= 0:
				assigned[element.kitten] = true
				if floor_index < active:
					dormant_crew += 1
	var idle := 0
	for kitten in s.kittens:
		if kitten.injured_until <= s.tick and not assigned.has(kitten.id):
			idle += 1
	var armed := false
	var unmanned: Array = []
	for element in s.floors[active].elements:
		if not Data.has_tag(element.kind, "weapon") or element.cell < 0:
			continue
		if element.kitten < 0:
			unmanned.append(element.id)
		elif s.kittens[element.kitten].injured_until <= s.tick:
			armed = true
	if not armed:
		warnings.append(
			Event.new(
				"floor_undefended",
				{"floor": active, "floor_number": active + 1, "dormant_crew": dormant_crew}
			)
		)
	if not unmanned.is_empty():
		warnings.append(
			Event.new(
				"weapons_unmanned",
				{
					"floor": active,
					"floor_number": active + 1,
					"ids": unmanned,
					"idle_kittens": idle,
					"dormant_crew": dormant_crew
				}
			)
		)
	return warnings


static func _remove_element(s: RunState, floor: FloorState, element: ElementState) -> void:
	floor.elements.erase(element)
	if Data.station(element.kind).get("ward", false):
		s.infirmaries -= 1
	if element.due < 0 or element.due != s.production_due:
		return
	s.production_due = -1
	for remaining_floor in s.floors:
		for remaining in remaining_floor.elements:
			if remaining.due >= 0:
				s.production_due = _next_due(s.production_due, remaining.due)


static func _resource_cost(required: int, available: int) -> Dictionary:
	return {"required": required, "available": available, "missing": maxi(0, required - available)}


## Keeps only the resources that are required and short, for an insufficient_resources reply.
static func _short_resources(cost: Dictionary) -> Dictionary:
	var short := {}
	for resource: String in cost:
		var entry: Dictionary = cost[resource]
		if entry.missing > 0:
			short[resource] = entry
	return short


static func _upgrade_cost(s: RunState, element: ElementState) -> Dictionary:
	var price := upgrade_price(element.kind, element.level)
	var fish_price: int = price.fish
	var scrap_price: int = price.scrap
	return {
		"fish": _resource_cost(fish_price, s.fish),
		"scrap": _resource_cost(scrap_price, s.stock.scrap),
	}


## What upgrading an item from this level costs, whatever the stock: {fish, scrap}.
static func upgrade_price(kind: String, level: int) -> Dictionary:
	var price: int = Data.PRICES[kind]
	return {"fish": price + level, "scrap": level - 1}


## What demolishing an item of this kind and level returns, whatever the stock: {fish, scrap}.
## Where the ruleset refunds upgrades (refunds_upgrades), a share (DEMOLISH_REFUND_PERCENT,
## rounded down, at least 1) of the base price plus the fish of each upgrade from level 1 up to
## the level, and the scrap those upgrades cost. Stations level up by producing, which costs
## nothing, so they get the base share only. Elsewhere, half the base price.
static func demolish_refund(refunds_upgrades: bool, kind: String, level: int) -> Dictionary:
	var price: int = Data.PRICES[kind]
	if not refunds_upgrades:
		return {"fish": maxi(1, price >> 1), "scrap": 0}
	var fish := price
	var scrap := 0
	if not Data.is_station(kind):
		for from_level in range(1, level):
			var upgrade := upgrade_price(kind, from_level)
			var upgrade_fish: int = upgrade.fish
			var upgrade_scrap: int = upgrade.scrap
			fish += upgrade_fish
			scrap += upgrade_scrap
	@warning_ignore("integer_division")
	var refund_fish := maxi(1, fish * Data.DEMOLISH_REFUND_PERCENT / 100)
	@warning_ignore("integer_division")
	var refund_scrap := scrap * Data.DEMOLISH_SCRAP_REFUND_PERCENT / 100
	return {"fish": refund_fish, "scrap": refund_scrap}


static func upgrade_quote(s: RunState, floor_index: int, element: ElementState) -> Dictionary:
	if (
		s.phase != "CONCLAVE"
		or Data.is_station(element.kind)
		or element.level >= Data.MAX_EQUIPMENT_LEVEL
	):
		return {}
	var cost := _upgrade_cost(s, element)
	return {
		"floor": floor_index,
		"id": element.id,
		"kind": element.kind,
		"level": element.level,
		"from_level": element.level,
		"to_level": element.level + 1,
		"next_level": element.level + 1,
		"cost": cost,
		"affordable": cost.fish.missing == 0 and cost.scrap.missing == 0
	}


static func upgrade_quotes(s: RunState) -> Array:
	var quotes: Array = []
	if s.phase == "CONCLAVE":
		for floor_index in range(s.floors.size()):
			for element in s.floors[floor_index].elements:
				var quote := upgrade_quote(s, floor_index, element)
				if not quote.is_empty():
					quotes.append(quote)
	return quotes


## The error for a consumable the wave's actors are immune to (see their immune_consumables).
static func immune_error(kind: String) -> String:
	return "boss_immune_to_%s" % kind
