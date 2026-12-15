extends RefCounted

const Board = preload("res://sim/board.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Data = preload("res://definitions/economy.gd")
const CombatData = preload("res://definitions/combat.gd")
const TowerData = preload("res://definitions/tower.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const ActorData = preload("res://definitions/actors.gd")
# Persona preferences: which owned stations to attach first, which stations to buy, which
# traps to lay first. Weapons come from the run's weapon catalog, priciest first (flyer-capable
# ones first while the floor lacks its anti_air quota).
const SUPPORT := ["academy", "toy", "ranger", "infirmary", "kitchen", "cardboard"]
const ECONOMY_STATIONS := ["kitchen", "cardboard", "toy", "academy"]
# Scripted comparison players (spec §17). "baseline" is the long-standing name for balanced.
#   basic: places what it has and buys weapons, but never upgrades, uses consumables or lays traps.
#   balanced: the reference player.
#   defense: two extra weapons per floor, spends fish on upgrades at once, uses buffs from wave 1.
#   economy: also buys production stations and storage upgrades, keeps a larger fish reserve.
#   spender: balanced, but spends every fish on the current floor and never saves weapons for
#     the next one (how the blind playtesters played), so each new floor starts from little.
# anti_air: once the run's roster sends flyers by the coming wave, own this many weapons that
#   can hit them (hits_flying) on the top floor, bought and placed first, near the Nap Spot.
#   Rulesets without flyers (v0.1) never trigger it, so their recorded games stay as they were.
# bouncers: cushion bouncers (holding elements) to keep on the top floor's routes near the Nap
#   Spot, in place of the floor's last weapon and crewed by a spare kitten once the weapons
#   are manned; only where the run sells them.
# pack_up: after a floor change, move weapons from the floor just left into storage (the
#   pack_up command) so the new floor can use them; only where the ruleset has it.
const STRATEGIES := ["basic", "balanced", "defense", "economy", "spender"]
const PROFILES := {
	"basic":
	{
		"weapon_bonus": 0,
		"upgrades": false,
		"consumables": false,
		"traps": false,
		"furnish": [],
		"buy_stations": false,
		"storage": false,
		"hold_scale": 1,
		"buff_wave": 6,
		"anti_air": 0,
		"bouncers": 0
	},
	"balanced":
	{
		"weapon_bonus": 0,
		"upgrades": true,
		"consumables": true,
		"traps": true,
		"furnish": ["cucumber", "pillow_wall", "rug", "tunnel", "platform"],
		"buy_stations": false,
		"storage": false,
		"hold_scale": 1,
		"buff_wave": 6,
		"anti_air": 2,
		"bouncers": 0,
		"pack_up": true
	},
	"defense":
	{
		"weapon_bonus": 2,
		"upgrades": true,
		"consumables": true,
		"traps": true,
		"furnish": ["wall", "bunker", "gate", "spring_paw", "scratching_post"],
		"buy_stations": false,
		"storage": false,
		"hold_scale": 0,
		"buff_wave": 1,
		"anti_air": 2,
		"bouncers": 1,
		"pack_up": true
	},
	"economy":
	{
		"weapon_bonus": 0,
		"upgrades": true,
		"consumables": true,
		"traps": true,
		"furnish": ["wall", "bunker", "shelf", "tunnel", "cucumber", "platform"],
		"buy_stations": true,
		"storage": true,
		"hold_scale": 2,
		"buff_wave": 6,
		"anti_air": 2,
		"bouncers": 0
	},
	"spender":
	{
		"weapon_bonus": 1,
		"upgrades": true,
		"consumables": true,
		"traps": true,
		"furnish":
		["scratching_post", "spring_paw", "wall", "gate", "bunker", "shelf", "pillow_wall", "rug"],
		"buy_stations": false,
		"storage": false,
		"hold_scale": 0,
		"buff_wave": 6,
		"anti_air": 2,
		"bouncers": 0,
		"pack_up": true,
		"stockpile": false
	},
}
# Pack up (rulesets that have it): after a floor change, a persona with "pack_up" moves weapons
# from the floor just left until the new floor holds this many, leaving this many behind.
const PACK_UP_UNTIL := 3
const PACK_UP_KEEP := 2
# Power stacking: stack power on boss waves and the first POWER_FRESH_WAVES waves of a new floor
# while more than POWER_SPARE are in stock.
const POWER_SPARE := 3
const POWER_FRESH_WAVES := 2
const STATION_FISH_RESERVE := 6
# Furnishing (see _furnish): items per floor, fish kept back, and how far apart tunnel mouths go.
const FURNISH_PER_FLOOR := 3
const FURNISH_FISH_RESERVE := 8
const FURNISH_TUNNEL_APART := 4
# Combat step while sushi is in stock, and how close (tiles) a pickpocket gets before tamago.
const SUSHI_STEP := 100
const SUSHI_THIEF_DISTANCE := 4
# Combat step while a laser pointer waits for Chonkinator to threaten the top floor.
const LASER_STEP := 40


static func profile(strategy: String) -> Dictionary:
	return PROFILES.get("balanced" if strategy == "baseline" else strategy, {})


static func next(s: Dictionary, strategy: String = "balanced") -> Dictionary:
	var play := profile(strategy)
	match s.phase:
		"FLOOR_CHOICE":
			var choices: Array = s.choices
			return {"op": "choose_floor", "index": _best_layout(choices)}
		"COMBAT":
			var combat: Dictionary = s.combat
			var boss: Dictionary = combat.get("boss", {})
			if boss.get("stage") == "cord_exposed":
				return {"op": "unplug"}
			if not play.consumables:
				return {"op": "step_ticks", "count": 2000}
			var comfort: int = s.comfort
			var stock: Dictionary = s.consumables
			var buffs: Dictionary = s.buffs
			var tick: int = s.tick
			if comfort > 0 and comfort <= 35 and stock.comfort > 0:
				return {"op": "use", "kind": "comfort"}
			var sushi := _sushi(s)
			if not sushi.is_empty():
				return {"op": "use", "kind": sushi}
			var laser := _laser_wait(s)
			if laser == 0:
				return {"op": "use", "kind": Data.LASER_POINTER}
			var wave: int = s.wave
			var buff_wave: int = play.buff_wave
			if wave >= buff_wave:
				if stock.power > 0 and buffs.power <= tick:
					return {"op": "use", "kind": "power"}
				if _stack_power(s, boss):
					return {"op": "use", "kind": "power"}
				if boss.is_empty() and stock.slow > 0 and buffs.slow <= tick:
					return {"op": "use", "kind": "slow"}
				var step := 100 if laser < 0 else mini(100, laser)
				for kind: String in ["power", "slow"]:
					var buff_until: int = buffs[kind]
					if buff_until > tick:
						step = mini(step, buff_until - tick)
				return {"op": "step_ticks", "count": step}
			if laser > 0:
				return {"op": "step_ticks", "count": laser}
			# With sushi in stock for mobs this wave may send, look again soon enough to serve it.
			if _sushi_awaited(s):
				return {"op": "step_ticks", "count": SUSHI_STEP}
			return {"op": "step_ticks", "count": 100 if stock.comfort > 0 else 2000}
		"CONCLAVE":
			return _prepare(s, play)
		_:
			return {}


## The sushi food buff to serve now, or "": one in stock and not running whose mobs are on the
## floor. Salmon nigiri for flyers and burrowing mobs, tuna maki for a trap disarmer that still
## can, tamago for a settled mob or a pickpocket near the Nap Spot while there is fish to lose.
## Rules without food buffs never stock any, so their recorded games stay as they were.
static func _sushi(s: Dictionary) -> String:
	var combat: Dictionary = s.get("combat", {})
	var enemies: Array = combat.get("enemies", [])
	if enemies.is_empty():
		return ""
	var stock: Dictionary = s.consumables
	var buffs: Dictionary = s.buffs
	var tick: int = s.tick
	var fish: int = s.fish
	for kind: String in Data.SUSHI:
		var owned: int = stock.get(kind, 0)
		var running_until: int = buffs.get(kind, 0)
		if owned <= 0 or running_until > tick:
			continue
		for enemy: Dictionary in enemies:
			var hp: int = enemy.hp
			if hp > 0 and _sushi_counters(kind, enemy, fish):
				return kind
	return ""


static func _sushi_counters(kind: String, enemy: Dictionary, fish: int) -> bool:
	var mob: String = enemy.kind
	if not _sushi_targets(kind, mob):
		return false
	match kind:
		"tuna_maki":
			return not enemy.get("disarm_spent", false)
		"tamago":
			if enemy.has("settled_drain_at"):
				return true
			if fish <= 0:
				return false
			var distance: int = enemy.distance
			var steals: int = CombatData.enemy(mob).get("steals_fish", 0)
			return distance <= SUSHI_THIEF_DISTANCE and steals > 0
	return true


## True when a sushi kind counters what this mob kind does.
static func _sushi_targets(kind: String, mob: String) -> bool:
	match kind:
		"salmon_nigiri":
			return CombatData.flies(mob) or not CombatData.ability(mob, "burrow").is_empty()
		"tuna_maki":
			return (
				not CombatData.ability(mob, "disarm").is_empty()
				or not CombatData.ability(mob, "stomp").is_empty()
			)
		"tamago":
			if not CombatData.ability(mob, "settle_in").is_empty():
				return true
			var steals: int = CombatData.enemy(mob).get("steals_fish", 0)
			return steals > 0
	return false


## True when a sushi in stock counters a mob the run's roster can send by this wave.
static func _sushi_awaited(s: Dictionary) -> bool:
	var roster: Array = []
	var stock: Dictionary = s.consumables
	var wave: int = s.wave
	for kind: String in Data.SUSHI:
		var owned: int = stock.get(kind, 0)
		if owned <= 0:
			continue
		if roster.is_empty():
			var inferred := Ruleset.infer(s)
			roster = inferred.roster
		for entry: Dictionary in roster:
			var from_wave: int = entry.from
			var mob: String = entry.kind
			if from_wave <= wave and _sushi_targets(kind, mob):
				return true
	return false


## When to shine the laser pointer: 0 to use it now, the ticks to step before looking again
## while one in stock waits for its target, or -1 when none waits. It waits for a body that
## chases it (distracted_by) to threaten: to climb onto the top floor, where most weapons
## stand, or to occupy the Nap Spot. A second one waits for the first chase to end. Rules
## without the laser pointer never stock one, so their recorded games stay as they were.
static func _laser_wait(s: Dictionary) -> int:
	var stock: Dictionary = s.consumables
	var pointers: int = stock.get(Data.LASER_POINTER, 0)
	if pointers <= 0:
		return -1
	var combat: Dictionary = s.get("combat", {})
	var more_bosses: Array = combat.get("more_bosses", [])
	var bodies: Array = [combat.get("boss", {})] + more_bosses
	var floors: Array = s.floors
	for body: Dictionary in bodies:
		if body.is_empty() or body.get("defeated", false) or not _chases_laser(str(body.kind)):
			continue
		var chase_left: int = body.get("chase_left", 0)
		if chase_left > 0:
			return chase_left
		var body_floor: int = body.floor
		if body_floor >= floors.size() - 1 or body.get("occupying", false):
			return 0
		return LASER_STEP
	return -1


## True when the actor whose body has this kind chases the laser pointer.
static func _chases_laser(kind: String) -> bool:
	for actor: Dictionary in ActorData.ACTORS.values():
		if actor.get("body") == kind:
			var distracted_by: Array = actor.get("distracted_by", [])
			return distracted_by.has(Data.LASER_POINTER)
	return false


## The cells a weapon may stand on in an inspected floor: its pads on a lane floor, every buildable
## cell otherwise.
static func _weapon_cells(floor: Dictionary) -> Array:
	if floor.has("pads"):
		var pads: Array = floor.pads
		return pads
	var cells: Array = floor.buildable
	return cells


static func _best_layout(choices: Array) -> int:
	var best := 0
	var best_score := -1
	for index in range(choices.size()):
		var floor: Dictionary = choices[index]
		var score := 0
		var goal: int = floor.goal
		var width: int = floor.width
		for cell: int in _weapon_cells(floor):
			if Board.distance(cell, goal, width) <= 3:
				score += 1
		if score > best_score:
			best = index
			best_score = score
	return best


static func _prepare(s: Dictionary, play: Dictionary) -> Dictionary:
	var comfort: int = s.comfort
	var stock: Dictionary = s.consumables
	if play.consumables and comfort > 0 and comfort <= 45 and stock.comfort > 0:
		return {"op": "use", "kind": "comfort"}
	var floors: Array = s.floors
	var tick: int = s.tick
	var floor: Dictionary = floors.back()
	var weapon_types := _weapon_types(s)
	var anti_air := _anti_air_goal(s, play)
	var slots: Array = []
	var slot_count: int = floor.slots
	for slot in range(slot_count):
		slots.append(-1 - slot)
	var weapons: Array = []
	var assignments := {}
	var occupied := {}
	for index in range(floors.size()):
		var level_floor: Dictionary = floors[index]
		var level_elements: Array = level_floor.elements
		for element: Dictionary in level_elements:
			var crewed_by: int = element.kitten
			if crewed_by >= 0:
				assignments[crewed_by] = index
			if index == floors.size() - 1:
				occupied[element.cell] = true
				if weapon_types.has(element.kind):
					weapons.append(element)
	# Cells near an entrance take nothing (the ruleset's entrance_guard): plan as if occupied.
	var guard: int = Ruleset.infer(s).entrance_guard
	if guard > 0:
		var entries: Array = floor.entries
		var floor_width: int = floor.width
		for cell: int in floor.buildable:
			for entry: int in entries:
				if Board.distance(cell, entry, floor_width) <= guard:
					occupied[cell] = true
	var flyer_weapons := 0
	for element: Dictionary in weapons:
		var weapon_kind: String = element.kind
		if _hits_flying(weapon_kind):
			flyer_weapons += 1
	var flyer_short := flyer_weapons < anti_air
	if flyer_short:
		weapon_types = _flying_first(weapon_types)
	var holders := 0
	var floor_elements: Array = floor.elements
	for element: Dictionary in floor_elements:
		var element_kind: String = element.kind
		if Data.element(element_kind).has("holds"):
			holders += 1
	var enlisted := 0
	var uncrewed := -1
	for element: Dictionary in weapons:
		var crew_id: int = element.kitten
		if crew_id >= 0:
			enlisted += 1
		elif uncrewed == -1:
			uncrewed = element.id
	var weapon_bonus: int = play.weapon_bonus
	var target: int = 3 + floors.size() + weapon_bonus
	if flyer_short:
		target = maxi(target, weapons.size() + anti_air - flyer_weapons)
	var packed := _pack_up(s, play, weapons.size(), weapon_types)
	if not packed.is_empty():
		return packed
	var final_wave: int = s.get("final_wave", CombatData.FINAL_WAVE)
	var wave: int = s.wave
	var minimum := 3 if wave < final_wave else 4
	if s.has("final_wave"):
		@warning_ignore("integer_division")
		minimum = maxi(minimum, 2 + floors.size() / 2)
	var free_crew := 0
	var chosen_crew := -1
	var chosen_score := -1
	var kittens: Array = s.kittens
	for kitten: Dictionary in kittens:
		var injured_until: int = kitten.injured_until
		if injured_until > tick or assignments.get(kitten.id, -1) == floors.size() - 1:
			continue
		var score: int = kitten.xp
		if not assignments.has(kitten.id):
			free_crew += 1
			score += 6
		elif enlisted >= minimum:
			continue
		if score > chosen_score:
			chosen_crew = kitten.id
			chosen_score = score
	if uncrewed >= 0 and chosen_crew >= 0:
		return {"op": "assign", "id": uncrewed, "kitten": chosen_crew}
	var routes: Dictionary = s.get("routes", {})
	if routes.is_empty():
		routes = Board.routes(FloorState.from_dict(floor))
	var inventory: Dictionary = s.inventory
	var capacity: int = s.capacity
	var shop: Array = s.shop
	var fish: int = s.fish
	var bouncers: int = play.get("bouncers", 0)
	if holders < bouncers:
		var prices: Dictionary = s.prices
		if (
			prices.has(Data.BOUNCER)
			and free_crew > 0
			and enlisted >= minimum
			and weapons.size() >= target - 1
		):
			if inventory.get(Data.BOUNCER, 0) > 0:
				var cell := _holder_cell(floor, routes, occupied, weapons)
				if cell >= 0:
					return {"op": "place", "kind": Data.BOUNCER, "cell": cell}
			elif s.storage.used < capacity:
				var index: int = shop.find(Data.BOUNCER)
				var bouncer_price: int = Data.PRICES[Data.BOUNCER]
				if index >= 0 and fish >= bouncer_price:
					return {"op": "buy", "index": index}
	if weapons.size() < target and (free_crew > 0 or enlisted < minimum):
		for kind: String in weapon_types:
			if inventory.get(kind, 0) > 0:
				var cell := _weapon_cell(floor, routes, occupied, weapons, kind, anti_air > 0)
				if cell >= 0:
					return {"op": "place", "kind": kind, "cell": cell}
		if s.storage.used < capacity and _has_open_tile(floor, occupied):
			for kind: String in weapon_types:
				var index: int = shop.find(kind)
				if index >= 0 and fish >= Data.PRICES[kind]:
					return {"op": "buy", "index": index}
			if enlisted < minimum - 1 and fish >= Data.PRICES.cannon + Data.REROLL_PRICE:
				return {"op": "reroll"}
	if (
		play.get("stockpile", true)
		and wave <= final_wave - 5
		and wave % 5 in [4, 0]
		and s.storage.used < capacity
	):
		var saved := 0
		for kind: String in weapon_types:
			var held: int = inventory.get(kind, 0)
			saved += held
		if saved < minimum and enlisted >= minimum:
			for kind: String in weapon_types:
				var index: int = shop.find(kind)
				if index >= 0 and fish >= Data.PRICES[kind]:
					return {"op": "buy", "index": index}
	for kind: String in SUPPORT:
		if inventory.get(kind, 0) > 0:
			for slot: int in slots:
				if not occupied.has(slot):
					return {"op": "place", "kind": kind, "cell": slot}
	if (
		play.buy_stations
		and s.storage.used < capacity
		and slots.any(func(slot: int) -> bool: return not occupied.has(slot))
	):
		for kind: String in ECONOMY_STATIONS:
			var index: int = shop.find(kind)
			var station_price: int = Data.PRICES[kind]
			if index >= 0 and fish >= station_price + STATION_FISH_RESERVE:
				return {"op": "buy", "index": index}
	if play.storage and s.has("storage"):
		var storage: Dictionary = s.storage
		if storage.has("upgrade"):
			var upgrade: Dictionary = storage.upgrade
			var scrap_quote: Dictionary = upgrade.scrap
			if scrap_quote.missing == 0:
				return {"op": "expand_storage"}
	if not play.upgrades:
		return _traps_or_start(
			s, play, floor, routes, occupied, weapons.size() >= target and enlisted >= minimum
		)
	var hold_scale: int = play.hold_scale
	var hold: int = (24 if wave < final_wave - 4 else 12 if wave < final_wave else 0) * hold_scale
	for element: Dictionary in weapons:
		var crewed_kitten: int = element.kitten
		var level: int = element.level
		if crewed_kitten >= 0 and level < Data.MAX_EQUIPMENT_LEVEL:
			var stock_totals: Dictionary = s.stock
			var scrap: int = stock_totals.scrap
			if scrap >= level - 1:
				var weapon_price: int = Data.PRICES[element.kind]
				if fish >= weapon_price + level + hold:
					return {"op": "upgrade", "id": element.id}
	return _traps_or_start(
		s, play, floor, routes, occupied, weapons.size() >= target and enlisted >= minimum
	)


static func _traps_or_start(
	s: Dictionary,
	play: Dictionary,
	floor: Dictionary,
	routes: Dictionary,
	occupied: Dictionary,
	ready: bool = false,
) -> Dictionary:
	if not play.traps:
		return {"op": "start_wave"}
	var inventory: Dictionary = s.inventory
	for kind: String in ["mine", "wrapper", "lure"]:
		if inventory.get(kind, 0) > 0:
			var cell := _trap_cell(floor, routes, occupied)
			if cell >= 0:
				return {"op": "place", "kind": kind, "cell": cell}
	if ready:
		var furnishing := _furnish(s, play, floor, routes, occupied)
		if not furnishing.is_empty():
			return furnishing
	return {"op": "start_wave"}


## Lane items (walls, bunkers, toy gates, pillow walls, tunnels, rugs, the V1 traps) and platforms,
## for the persona's "furnish" list, on layout floors only (the open-grid rules keep their
## recorded games). Once the weapons are placed and crewed it places what it holds on the top
## floor, then buys one more when the shop offers it, a fish reserve is left and the floor holds
## fewer than FURNISH_PER_FLOOR such items. Cells come from the same checks the sim uses, so no
## command is refused.
static func _furnish(
	s: Dictionary, play: Dictionary, floor: Dictionary, routes: Dictionary, occupied: Dictionary
) -> Dictionary:
	var kinds: Array = play.get("furnish", [])
	if kinds.is_empty() or not floor.has("layout_id"):
		return {}
	var inventory: Dictionary = s.inventory
	var stock: Dictionary = s.consumables
	if stock.get("platform", 0) > 0 and kinds.has("platform"):
		var pad := _platform_cell(floor)
		if pad >= 0:
			return {"op": "use", "kind": "platform", "cell": pad}
	var state := _floor_state(floor)
	var held := 0
	for element: ElementState in state.elements:
		if kinds.has(element.kind):
			held += 1
	for kind: String in kinds:
		if kind == "platform" or inventory.get(kind, 0) <= 0:
			continue
		var cell := _furnish_cell(state, routes, occupied, kind)
		if cell >= 0:
			var command := {"op": "place", "kind": kind, "cell": cell}
			if kind == Data.RUG:
				command["facing"] = _rug_facing(state, routes, cell)
			return command
	var capacity: int = s.capacity
	if held >= FURNISH_PER_FLOOR or s.storage.used >= capacity:
		return {}
	var shop: Array = s.shop
	var fish: int = s.fish
	var prices: Dictionary = s.prices
	for kind: String in kinds:
		var index := shop.find(kind)
		if index < 0:
			continue
		# What the shop charges, which is more than the base price for a path blocker.
		var price: int = prices.get(kind, Data.PRICES[kind])
		if fish >= price + FURNISH_FISH_RESERVE:
			if _furnish_cell(state, routes, occupied, kind) >= 0:
				return {"op": "buy", "index": index}
	return {}


## The floor as the sim keeps it, from the observation's floor row (which has no save-only fields).
static func _floor_state(floor: Dictionary) -> FloorState:
	var state := FloorState.new()
	state.width = floor.width
	state.height = floor.height
	var buildable: Array = floor.buildable
	state.buildable.assign(buildable)
	var entries: Array = floor.entries
	state.entries.assign(entries)
	state.goal = floor.goal
	state.slots = floor.slots
	state.layout_id = floor.layout_id
	var lanes: Array = floor.lanes
	state.lanes.assign(lanes)
	var pads: Array = floor.pads
	state.pads.assign(pads)
	var lots: Array = floor.lots
	state.lots.assign(lots)
	var rows: Array = floor.elements
	for row: Dictionary in rows:
		var row_id: int = row.id
		var row_kind: String = row.kind
		var row_cell: int = row.cell
		var row_kitten: int = row.kitten
		var element := ElementState.new(row_id, row_kind, row_cell, row_kitten)
		element.level = row.level
		element.open = row.get("open", false)
		element.facing = row.get("facing", "")
		state.elements.append(element)
	return state


## The best lane cell for a lane item, or -1: a cell the floor accepts (class, free, and for a
## blocking kind one that leaves every entrance open). Traps go where most routes cross and near
## the Nap Spot, barricades on the least used lane cell, and a second tunnel mouth well away from
## the first.
static func _furnish_cell(
	floor: FloorState, routes: Dictionary, occupied: Dictionary, kind: String
) -> int:
	var goal: int = floor.goal
	var width: int = floor.width
	var blocking := Board.blocks(kind, false)
	var mouths: Array[int] = []
	for element: ElementState in floor.elements:
		if element.kind == kind and kind == Data.TUNNEL:
			mouths.append(element.cell)
	var best := -1
	var best_score := -1000000
	for cell: int in Board.cells_for(floor, kind):
		if occupied.has(cell) or cell == goal:
			continue
		var crossings := 0
		for path: Array in _ground_routes(routes):
			if path.has(cell):
				crossings += 1
		if crossings == 0:
			continue
		var score := crossings * 16 - Board.distance(cell, goal, width)
		if blocking:
			score = -crossings * 16 - Board.distance(cell, goal, width)
			var elements: Array[ElementState] = floor.elements.duplicate()
			elements.append(ElementState.new(-1, kind, cell))
			if not Board.entrances_open(floor.with_elements(elements)):
				continue
		for mouth: int in mouths:
			if Board.distance(cell, mouth, width) < FURNISH_TUNNEL_APART:
				score -= 1000
		if score > best_score:
			best = cell
			best_score = score
	return best if best_score > -1000 or mouths.is_empty() else -1


## The way along the first ground route through a cell: toward the Nap Spot.
static func _rug_facing(floor: FloorState, routes: Dictionary, cell: int) -> String:
	var width: int = floor.width
	for path: Array in _ground_routes(routes):
		var at := path.find(cell)
		if at >= 0 and at + 1 < path.size():
			var next_cell: int = path[at + 1]
			var step := next_cell - cell
			if step == 1:
				return "right"
			if step == -1:
				return "left"
			return "down" if step == width else "up"
	return "right"


## A plain floor cell beside a lane that a platform may turn into a pad, or -1.
static func _platform_cell(floor: Dictionary) -> int:
	var width: int = floor.width
	var lanes: Array = floor.lanes
	var reserved := {}
	for key: String in ["pads", "entries", "window_entries"]:
		var cells: Array = floor.get(key, [])
		for cell: int in cells:
			reserved[cell] = true
	var lots: Array = floor.get("lots", [])
	for corner: int in lots:
		for offset: int in [0, 1, width, width + 1]:
			reserved[corner + offset] = true
	var goal: int = floor.goal
	reserved[goal] = true
	var interior: Array = floor.get("unbuildable_interior", [])
	for cell: int in interior:
		if reserved.has(cell):
			continue
		for lane: int in lanes:
			if Board.distance(cell, lane, width) == 1:
				return cell
	return -1


## How many flyer-capable weapons the top floor should hold: the profile's anti_air once the
## run's roster sends flyers by the coming wave and the run sells a weapon that hits them, else 0.
## Packs up the highest-level weapon of the floor just left (above PACK_UP_KEEP stay there)
## while the new top floor has fewer than PACK_UP_UNTIL weapons and scrap and storage allow.
## Only where the run offers pack_up and the persona has it on.
static func _pack_up(
	s: Dictionary, play: Dictionary, top_weapons: int, weapon_types: Array
) -> Dictionary:
	var storage: Dictionary = s.get("storage", {})
	var floors: Array = s.floors
	if not play.get("pack_up", false) or not s.has("pack_up") or floors.size() < 2:
		return {}
	if top_weapons >= PACK_UP_UNTIL:
		return {}
	var stock: Dictionary = s.stock
	var scrap: int = stock.scrap
	var used: int = storage.used
	var capacity: int = storage.capacity
	if used >= capacity:
		return {}
	var below := floors.size() - 2
	var lower: Dictionary = floors[below]
	var lower_elements: Array = lower.elements
	var candidates: Array = []
	for element: Dictionary in lower_elements:
		var kind: String = element.kind
		if weapon_types.has(kind):
			candidates.append(element)
	if candidates.size() <= PACK_UP_KEEP:
		return {}
	candidates.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var level_a: int = a.level
			var level_b: int = b.level
			var id_a: int = a.id
			var id_b: int = b.id
			return level_a > level_b or (level_a == level_b and id_a < id_b)
	)
	var best: Dictionary = candidates[0]
	var level: int = best.level
	if Data.pack_up_price(level) > scrap:
		return {}
	return {"op": "pack_up", "floor": below, "id": best.id}


## True when another power stack is worth using now: the run stacks power, one is running below
## its maximum, more than POWER_SPARE remain, and the wave is a boss wave or one of the first
## POWER_FRESH_WAVES of a new floor.
static func _stack_power(s: Dictionary, boss: Dictionary) -> bool:
	var most: Dictionary = s.get("max_stacks", {})
	var stock: Dictionary = s.consumables
	if not most.has("power") or stock.power <= POWER_SPARE:
		return false
	var buffs: Dictionary = s.buffs
	var tick: int = s.tick
	if buffs.power <= tick:
		return false
	var running: Dictionary = s.get("buff_stacks", {})
	var stacks: int = running.get("power", 1)
	var limit: int = most.power
	if stacks >= limit:
		return false
	var wave: int = s.wave
	var fresh := (
		wave > TowerData.WAVES_PER_FLOOR
		and (wave - 1) % TowerData.WAVES_PER_FLOOR < POWER_FRESH_WAVES
	)
	return not boss.is_empty() or fresh


static func _anti_air_goal(s: Dictionary, play: Dictionary) -> int:
	var anti_air: int = play.get("anti_air", 0)
	var catalog: Dictionary = s.weapons
	var base: Dictionary = catalog.base
	if anti_air <= 0 or not base.keys().any(_hits_flying):
		return 0
	var inferred := Ruleset.infer(s)
	var roster: Array = inferred.roster
	var wave: int = s.wave
	for entry: Dictionary in roster:
		var mob: String = entry.kind
		var from_wave: int = entry.from
		if CombatData.flies(mob) and from_wave <= wave:
			return anti_air
	return 0


static func _hits_flying(kind: String) -> bool:
	var weapon: Dictionary = CombatData.WEAPONS.get(kind, {})
	var flies: bool = weapon.get("hits_flying", false)
	return flies


## The same weapons with the flyer-capable ones first, each group keeping its order.
static func _flying_first(kinds: Array) -> Array:
	return (
		kinds.filter(_hits_flying)
		+ kinds.filter(func(kind: String) -> bool: return not _hits_flying(kind))
	)


## The weapons this run sells, priciest first (ties by name).
static func _weapon_types(s: Dictionary) -> Array:
	var catalog: Dictionary = s.weapons
	var base: Dictionary = catalog.base
	var kinds: Array = base.keys()
	kinds.sort_custom(
		func(a: String, b: String) -> bool:
			return a < b if Data.PRICES[a] == Data.PRICES[b] else Data.PRICES[a] > Data.PRICES[b]
	)
	return kinds


static func _has_open_tile(floor: Dictionary, occupied: Dictionary) -> bool:
	for cell: int in _weapon_cells(floor):
		if not occupied.has(cell):
			return true
	return false


## The routes that walk around walls (basic and smart); scripted players ignore climbers
## when siting weapons and traps so older rules keep their recorded games.
static func _ground_routes(routes: Dictionary) -> Array:
	var result: Array = []
	for key: String in routes:
		if not key.begins_with("climb:"):
			result.append(routes[key])
	return result


static func _weapon_cell(
	floor: Dictionary,
	routes: Dictionary,
	occupied: Dictionary,
	weapons: Array,
	kind: String,
	flyers: bool = false,
) -> int:
	var radius := Board.weapon_range(kind, 1)
	var goal: int = floor.goal
	var width: int = floor.width
	# Flyers head straight for the Nap Spot, so a flyer-capable weapon should cover it.
	var guards_goal := flyers and _hits_flying(kind)
	# Layout floors: a weapon whose range stops short of the Nap Spot leaves the pads beside it
	# to one that reaches it, since the bosses rest there; reaching it counts for every weapon.
	var lanes := floor.has("layout_id")
	var best := -1
	var best_score := -1000000
	for cell: int in _weapon_cells(floor):
		if occupied.has(cell):
			continue
		var goal_distance := Board.distance(cell, goal, width)
		if lanes and goal_distance <= 3 and goal_distance > radius:
			continue
		var score := maxi(0, 4 - goal_distance) * 18
		if lanes and goal_distance <= radius:
			score += (radius + 1 - goal_distance) * 60
		elif guards_goal and goal_distance <= radius:
			score += (radius + 1 - goal_distance) * 20
		for path: Array in _ground_routes(routes):
			for route_cell: int in path:
				if Board.distance(cell, route_cell, width) <= radius:
					score += 4 if Board.distance(route_cell, goal, width) <= 5 else 2
				if cell == route_cell:
					score -= 5
		for weapon: Dictionary in weapons:
			var weapon_cell: int = weapon.cell
			score -= maxi(0, 3 - Board.distance(cell, weapon_cell, width)) * 3
		if score > best_score:
			best = cell
			best_score = score
	return best


static func _trap_cell(floor: Dictionary, routes: Dictionary, occupied: Dictionary) -> int:
	var goal: int = floor.goal
	var width: int = floor.width
	var best := -1
	var best_score := -1000000
	for cell: int in floor.buildable:
		if occupied.has(cell):
			continue
		var crossings := 0
		for path: Array in _ground_routes(routes):
			if path.has(cell):
				crossings += 1
		if crossings == 0:
			continue
		var score := crossings * 16 - Board.distance(cell, goal, width)
		if score > best_score:
			best = cell
			best_score = score
	return best


## A route tile near the Nap Spot for a holding element: crossed by many ground routes and
## inside the reach of the top floor's weapons, so held mobs get shot while they wait.
static func _holder_cell(
	floor: Dictionary, routes: Dictionary, occupied: Dictionary, weapons: Array
) -> int:
	var goal: int = floor.goal
	var width: int = floor.width
	var best := -1
	var best_score := -1000000
	for cell: int in floor.buildable:
		if occupied.has(cell) or cell == goal:
			continue
		var crossings := 0
		for path: Array in _ground_routes(routes):
			if path.has(cell):
				crossings += 1
		if crossings == 0:
			continue
		var score := crossings * 16 - Board.distance(cell, goal, width) * 4
		for weapon: Dictionary in weapons:
			var weapon_cell: int = weapon.cell
			var weapon_kind: String = weapon.kind
			var weapon_level: int = weapon.level
			if (
				Board.distance(cell, weapon_cell, width)
				<= Board.weapon_range(weapon_kind, weapon_level)
			):
				score += 6
		if score > best_score:
			best = cell
			best_score = score
	return best
