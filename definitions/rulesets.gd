extends RefCounted

## Every ruleset (campaign) a run can be created with, keyed by the rules id that records store.
## The simulation resolves one of these once per run (see sim/ruleset.gd) and reads its fields;
## it never compares rules ids or mode tags.

const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")

const LEGACY := "cat-tower-v0.1-godot4.7.2"
const STANDARD := "cat-tower-v0.2-godot4.7.2"
const ENDURANCE := "cat-tower-v0.2-endurance-godot4.7.2"
## The cat-tree redesign (lane floors, layout_floors). It replaced the open-grid V1 campaign under
## the same id: old V1 saves keep their generated floors and now play under these rules.
const V1 := "cat-tower-v1-godot4.7.2"

## Revision of the sim's randomness (sim/random.gd and how the sim derives its draws).
## Every ruleset uses it. Being a definitions constant, it is part of the content hash,
## so a record made under another revision loads unverified instead of passing as ours.
## 1: Godot's RandomNumberGenerator for boards and shops, linear seed offsets, and one
##    shared Park-Miller combat stream. 2: hashed per-decision draws (sim/random.gd).
const RNG_VERSION := 2

# What a new tower starts with. inventory is delivered in order, then one random_extra kind
# (drawn per run by id, so the list's order does not matter), then extra_inventory. stations attach
# to the first floor's slots in order.
const STARTING_KIT := {
	"fish": 22,
	"kittens": 4,
	"inventory": {"cannon": 2, "academy": 1, "toy": 1, "ranger": 1},
	"random_extra": ["sling", "mine"],
	"stations": ["kitchen", "cardboard"],
}

# Enemies a regular wave can draw. Each spawn picks a kind by id (rendezvous hashing, see
# sim/random.gd), so the order here does not matter. from: first wave it appears. debut: on
# its first wave it leads the schedule.
const CAMPAIGN_ROSTER := [
	{"kind": "mouse", "from": 1},
	{"kind": "bunny", "from": 1},
	{"kind": "raccoon", "from": 4},
	{"kind": "shielded", "from": 7},
]
# Chonkinator climbs the tower on the final wave, as the only foe of that wave.
const CHONKINATOR_FINALE := {"final": {"regular": false, "actors": ["chonkinator"]}}
# Post-v0.1 rulesets add flyers, Squirrel Syndicate thieves and climbers; the legacy roster stays as
# it was.
const FLYERS := [{"kind": "moth", "from": CombatData.MOTH_DEBUT, "debut": true}]
const SYNDICATE := [{"kind": "squirrel", "from": CombatData.SQUIRREL_DEBUT, "debut": true}]
const CLIMBERS := [{"kind": "gecko", "from": CombatData.GECKO_DEBUT, "debut": true}]
# The Household Rebellion's regular mobs: a pair of socks and a trap-stomping slipper. Only the v1
# rules field them, so the recorded v0.2 campaigns keep their waves.
const REBELLION := [
	{"kind": "sock", "from": CombatData.SOCK_DEBUT, "debut": true},
	{"kind": "slipper", "from": CombatData.SLIPPER_DEBUT, "debut": true},
]
const STANDARD_ROSTER := CAMPAIGN_ROSTER + FLYERS + SYNDICATE + CLIMBERS
const ENDURANCE_ROSTER := (
	STANDARD_ROSTER
	+ [
		{"kind": "beetle", "from": CombatData.ENDURANCE_ENEMY_DEBUTS.beetle, "debut": true},
		{"kind": "crawler", "from": CombatData.ENDURANCE_ENEMY_DEBUTS.crawler, "debut": true},
	]
)
# Traps added after recorded v0.2 games: only the v1 rules sell them, so older rulesets keep their
# shops (and their seeded offers) as they were.
const V1_TRAPS := [
	EconomyData.SPRING_PAW,
	EconomyData.CUCUMBER,
	EconomyData.SCRATCHING_POST,
	EconomyData.BUNKER,
	EconomyData.SHELF,
	EconomyData.PILLOW_WALL,
	EconomyData.TUNNEL,
	EconomyData.GATE,
	EconomyData.RUG,
]
const V1_ROSTER := (
	STANDARD_ROSTER
	+ [
		{"kind": "beetle", "from": CombatData.ENDURANCE_ENEMY_DEBUTS.beetle, "debut": true},
		{"kind": "crawler", "from": CombatData.V1_CRAWLER_DEBUT, "debut": true},
	]
	+ REBELLION
)

# Fields (all required):
#   mode: tag persisted in the run state ("" for none). Older digests depend on it.
#   final_wave: the last wave. records_final_wave: the state stores it (older digests depend on it).
#   difficulty_slowdown_from: from this wave on, difficulty grows every other wave (0: never).
#   fresh_floor_budget_percent: a regular wave's enemy budget, in percent, on the first wave of
#     each floor after the first, while the player rebuilds there (100: unchanged).
#   budget_percent: every regular wave's enemy budget, in percent of the base formula (100:
#     unchanged), applied before the fresh-floor share.
#   roster: the enemy roster above.
#   encounters: the waves that are not plain regular waves, keyed by wave number, or "final"
#     for the last wave (which follows a raised final_wave). Each is {regular, actors}: regular
#     false leaves out the regular schedule, and actors lists the encounter actors (see
#     actors.gd) by id, or as {"actor": id, field: value} to override the actor's fields.
#   catalog_excludes: elements this ruleset never sells or lets you place.
#   grouped_raids: multi-entrance waves arrive in grouped raids instead of one even stream.
#   combat_injuries: mobs next to crewed weapons can injure the crew.
#   mob_abilities: enemies use their signature ability traits (see definitions/combat.gd).
#   storage_upgrades, reservations_lapse, comfort_milestones: post-v0.1 economy rules.
#   boss_specialists: beating a boss recruits the specialist its actor names (reward_specialist
#     in actors.gd, SPECIALISTS in economy.gd), which replaces the final victory's generic one.
#   food_buffs: the Kitchen serves the sushi food buffs (definitions/economy.gd SUSHI); content
#     that names it under requires exists only where it is on.
#   laser_pointer: the Toy Workshop serves the laser pointer (definitions/economy.gd
#     LASER_POINTER), which distracts Chonkinator; gated through requires like food_buffs.
#   pack_up: the Conclave command pack_up moves a weapon or trap from a dormant floor to storage
#     for scrap (PACK_UP_* in economy.gd), keeping its level (run state stored_levels). Off
#     where recorded games predate it.
#   buff_stacking: a consumable with max_stacks (power) stacks its effect when used while it runs
#     (see CONSUMABLES in economy.gd). Off where recorded games predate it.
#   consumable_cap: no consumable stock holds more than CONSUMABLE_CAP (economy.gd); what a station
#     or milestone would add above it becomes CONSUMABLE_OVERFLOW_FISH fish per unit
#     (stock_overflow), and a purchase at the cap is refused. Off where recorded games predate it.
#   demolish_refunds_upgrades: demolish refunds DEMOLISH_REFUND_PERCENT of the fish an item cost
#     (its base price plus the fish of each upgrade it received) and all the scrap its upgrades
#     cost (economy.gd); off, it refunds half the base price only. Off where recorded games
#     predate it.
#   toy_weapons: the Toy Workshop also delivers finished weapons into storage (definitions/
#     economy.gd TOY_WEAPONS); gated through requires like food_buffs.
#   platforms: the Cardboard Workshop serves the platform (definitions/economy.gd PLATFORM), which
#     a Conclave turns an unbuildable interior cell into a buildable one; gated through requires
#     like food_buffs.
#   breeds: regular recruits roll a kitten breed (definitions/economy.gd BREEDS); older rules
#     keep breedless kittens and their saved state.
#   floor_traits: each floor offered after the first rolls a trait (definitions/tower.gd
#     FLOOR_TRAITS) from a stream of its own, shown on the choice and kept by the chosen floor.
#   weapons_block_path: weapons (the "weapon" tag) block their tile like walls, so enemies path
#     around them and placement keeps a route to the Nap Spot open; climbers cross them like
#     walls. Traps stay walk-over. Off where recorded games predate it.
#   entrance_guard: nothing may be placed or moved within this many steps (Manhattan) of an
#     entrance, so the tile enemies step onto first stays clear. 0 turns it off.
#   descending: the tower is told top-down. The cat starts on the top level and each new floor is a
#     level further down; a climbing boss starts on the live (newest) level and climbs through the
#     conquered ones above it, with its actor's second wind. False: the older bottom-up order.
#   layout_floors: floors are drawn from the layout library (definitions/layouts.gd, sim/layout.gd)
#     instead of generated: ground enemies walk lanes only, weapons stand on pads, stations on
#     lots, traps and barricades on lanes. The lane rules turn weapons_block_path and
#     entrance_guard off.
#   blocker_price_percent: the shop charges this percent of a path blocker's listed price (wall,
#     cardboard bunker; see Ruleset.price). 100 elsewhere.
#   replay_ignores_boss_immunity: journals from before an actor's consumable immunity
#     (immune_consumables in actors.gd) may still use those consumables.
#   challenges: the optional boss challenges, one per floor tier, or {} when the ruleset has
#     none. Keyed by tier: a challenge is offered once the tower has at least that many floors.
#     Each names the champion actor (actors.gd, an id or {"actor": id, overrides}) a challenge
#     adds to the wave and the treats it takes to unlock. Each can be accepted once per tower,
#     for a wave that does not end a floor, and only one challenge joins any one wave.
#   prestige: a victory can be prestiged into a new tower.
#   label: the mode name reports use ("" for the standard campaign).
#   starting_kit: see STARTING_KIT, plus optional extra_inventory.
const RULESETS := {
	LEGACY:
	{
		"mode": "",
		"label": "",
		"final_wave": CombatData.FINAL_WAVE,
		"records_final_wave": false,
		"difficulty_slowdown_from": 0,
		"budget_percent": 100,
		"fresh_floor_budget_percent": 100,
		"roster": CAMPAIGN_ROSTER,
		"encounters": CHONKINATOR_FINALE,
		"catalog_excludes":
		[EconomyData.BALLISTA, EconomyData.LURE, EconomyData.BOUNCER] + V1_TRAPS,
		"grouped_raids": false,
		"combat_injuries": false,
		"mob_abilities": false,
		"storage_upgrades": false,
		"reservations_lapse": false,
		"comfort_milestones": false,
		"boss_specialists": false,
		"food_buffs": false,
		"laser_pointer": false,
		"pack_up": false,
		"buff_stacking": false,
		"consumable_cap": false,
		"demolish_refunds_upgrades": false,
		"toy_weapons": false,
		"platforms": false,
		"breeds": false,
		"floor_traits": false,
		"weapons_block_path": false,
		"entrance_guard": 0,
		"layout_floors": false,
		"descending": false,
		"blocker_price_percent": 100,
		"replay_ignores_boss_immunity": true,
		"challenges": {},
		"prestige": false,
		"starting_kit": STARTING_KIT,
	},
	STANDARD:
	{
		"mode": "",
		"label": "",
		"final_wave": CombatData.FINAL_WAVE,
		"records_final_wave": false,
		"difficulty_slowdown_from": 0,
		"budget_percent": 100,
		"fresh_floor_budget_percent": 100,
		"roster": STANDARD_ROSTER,
		"encounters": CHONKINATOR_FINALE,
		"catalog_excludes": [EconomyData.BALLISTA, EconomyData.LURE] + V1_TRAPS,
		"grouped_raids": true,
		"combat_injuries": true,
		"mob_abilities": true,
		"storage_upgrades": true,
		"reservations_lapse": true,
		"comfort_milestones": true,
		"boss_specialists": true,
		"food_buffs": true,
		"laser_pointer": true,
		"pack_up": true,
		"buff_stacking": true,
		"consumable_cap": false,
		"demolish_refunds_upgrades": true,
		"toy_weapons": true,
		"platforms": true,
		"breeds": true,
		"floor_traits": true,
		"weapons_block_path": false,
		"entrance_guard": 0,
		"layout_floors": false,
		"descending": false,
		"blocker_price_percent": 100,
		"replay_ignores_boss_immunity": false,
		"challenges": {},
		"prestige": false,
		"starting_kit": STARTING_KIT,
	},
	ENDURANCE:
	{
		"mode": "",
		"label": "endurance",
		"final_wave": CombatData.ENDURANCE_FINAL_WAVE,
		"records_final_wave": true,
		"difficulty_slowdown_from": CombatData.FINAL_WAVE,
		"budget_percent": 100,
		"fresh_floor_budget_percent": 100,
		"roster": ENDURANCE_ROSTER,
		"encounters":
		{
			"final":
			{
				"regular": false,
				"actors": [{"actor": "chonkinator", "stamina": CombatData.ENDURANCE_BOSS_STAMINA}]
			}
		},
		"catalog_excludes": [EconomyData.LURE] + V1_TRAPS,
		"grouped_raids": true,
		"combat_injuries": true,
		"mob_abilities": true,
		"storage_upgrades": true,
		"reservations_lapse": true,
		"comfort_milestones": true,
		"boss_specialists": true,
		"food_buffs": true,
		"laser_pointer": true,
		"pack_up": true,
		"buff_stacking": true,
		"consumable_cap": false,
		"demolish_refunds_upgrades": true,
		"toy_weapons": true,
		"platforms": true,
		"breeds": true,
		"floor_traits": true,
		"weapons_block_path": false,
		"entrance_guard": 0,
		"layout_floors": false,
		"descending": false,
		"blocker_price_percent": 100,
		"replay_ignores_boss_immunity": false,
		"challenges": {},
		"prestige": false,
		"starting_kit": STARTING_KIT,
	},
	V1:
	{
		"mode": "v1",
		"label": "v1",
		"final_wave": CombatData.V1_FINAL_WAVE,
		"records_final_wave": true,
		"difficulty_slowdown_from": CombatData.FINAL_WAVE,
		"roster": V1_ROSTER,
		"budget_percent": CombatData.V1_BUDGET_PERCENT,
		"fresh_floor_budget_percent": CombatData.V1_FRESH_FLOOR_BUDGET_PERCENT,
		"encounters":
		{
			CombatData.V1_CHONKINATOR_WAVE:
			{
				"regular": false,
				"actors": [{"actor": "chonkinator", "stamina": CombatData.V1_CHONKINATOR_STAMINA}]
			},
			CombatData.V1_FINAL_WAVE:
			{
				"regular": false,
				"actors": [{"actor": "vacuum", "stamina": CombatData.LANES_VACUUM_STAMINA}]
			},
		},
		"catalog_excludes": [],
		"grouped_raids": true,
		"combat_injuries": true,
		"mob_abilities": true,
		"storage_upgrades": true,
		"reservations_lapse": true,
		"comfort_milestones": true,
		"boss_specialists": true,
		"food_buffs": true,
		"laser_pointer": true,
		"pack_up": true,
		"buff_stacking": true,
		"consumable_cap": true,
		"demolish_refunds_upgrades": true,
		"toy_weapons": true,
		"platforms": true,
		"breeds": true,
		"floor_traits": true,
		"weapons_block_path": false,
		"entrance_guard": 0,
		"layout_floors": true,
		"descending": true,
		"blocker_price_percent": CombatData.LANES_BLOCKER_PRICE_PERCENT,
		"replay_ignores_boss_immunity": false,
		"challenges":
		{
			1: {"actor": "great_dustball", "treats_required": EconomyData.COMFORT_MILESTONE},
			2: {"actor": "squirrel_kingpin", "treats_required": EconomyData.COMFORT_MILESTONE},
			3: {"actor": "moth_queen", "treats_required": EconomyData.COMFORT_MILESTONE},
			4: {"actor": "roomba", "treats_required": EconomyData.COMFORT_MILESTONE},
		},
		"prestige": true,
		"starting_kit":
		{
			"fish": STARTING_KIT.fish,
			"kittens": STARTING_KIT.kittens,
			"inventory": STARTING_KIT.inventory,
			"random_extra": STARTING_KIT.random_extra,
			"stations": STARTING_KIT.stations,
			"extra_inventory": {EconomyData.LURE: 1},
		},
	},
}
