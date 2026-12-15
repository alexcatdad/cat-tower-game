extends RefCounted

# Enemy traits. route: "basic" takes the shortest path, "smart" the threat-weighted one,
# "climb" the shortest path treating walls as slow tiles (CLIMB_WALL_PERCENT of its stride
# to cross each) instead of blocks, "flying" a straight line to the Nap Spot over walls, ignoring
# traps (wrappers, mines, lures); only weapons with hits_flying can target it.
# entries: "main" spawns at the main entrance, "any" at a seeded entrance, "window" at a
# seeded window cell on the floor's top or bottom edge. armor.rookie_penalty
# is subtracted from non-veteran hits; veteran_priority makes veterans target it first.
# budget_filler replaces a draw the remaining wave budget cannot afford. on_death.split
# spawns fragments of another kind when it is defeated. no_reward: repelling it counts no
# kill, earns no fish and teaches the crew nothing (split leftovers).
# steals_fish: reaching the Nap Spot it takes this many fish (as many as there are) and escapes
#   instead of costing comfort (Squirrel Syndicate thieves).
# ability: the mob's signature ability, active only where the ruleset enables mob_abilities.
#   sprint: moving onto every (every + 1)th tile of its path goes speed_percent faster.
#   split: on defeat it leaves count enemies of kind; scale_hp false keeps their listed stamina.
#   disarm: the first active trap of kinds it steps on is switched off for the rest of the wave.
#   shield_wall: enemies within behind_tiles tiles that are further from the Nap Spot take
#     reduction_percent less weapon damage.
#   burrow: after every `every` tiles it stays underground for `tiles` tiles: untargetable,
#     no traps, no crew threat.
#   pair: it spawns as a pair of two, gap ticks apart at the same entrance (the draw's cost
#     covers both). When one of the pair is repelled, the survivor moves at speed_percent of its
#     stride speed for the rest of the wave.
#   stomp: the first trap it crosses (a tile with an on_enter or tile_speed trait) is stomped out
#     of action for ticks ticks, then works again; the stomped trap does not trigger or slow it.
#   settle_in: reaching the Nap Spot it stays and drains drain comfort every interval ticks
#     until repelled, instead of its one-off leak.
const ROOKIE_SHIELD_PENALTY := 5
const DUSTBALL_SPLIT_COUNT := 3
# Fish the Squirrel Kingpin makes off with if he reaches the Nap Spot.
const KINGPIN_STEALS_FISH := 15
# Household Rebellion: the odd sock's partner runs at this percent of its speed once the other
# sock is repelled; the pair spawns this many ticks apart; a slipper stomps a trap for this long.
const SOCK_PAIR_SPEED_PERCENT := 150
const SOCK_PAIR_GAP_TICKS := 6
const SLIPPER_STOMP_TICKS := 120
const ENEMIES := {
	"mouse":
	{
		"name": "Wind-up mouse",
		"cost": 2,
		"hp": 11,
		"stride": 24,
		"leak": 9,
		"injury_percent": 4,
		"route": "basic",
		"entries": "main",
		"ability": {"sprint": {"every": 4, "speed_percent": 300}}
	},
	"bunny":
	{
		"name": "Dust bunny",
		"cost": 1,
		"hp": 7,
		"stride": 18,
		"leak": 7,
		"injury_percent": 2,
		"route": "basic",
		"entries": "main",
		"budget_filler": true,
		"ability":
		{"split": {"kind": "dust_mote", "count": 2, "scale_hp": false, "event": "bunny_split"}}
	},
	"dust_mote":
	{
		"name": "Dust mote",
		"hp": 2,
		"stride": 18,
		"leak": 2,
		"injury_percent": 1,
		"route": "basic",
		"entries": "main",
		"no_reward": true
	},
	"raccoon":
	{
		"name": "Raccoon",
		"cost": 4,
		"hp": 20,
		"stride": 31,
		"leak": 12,
		"injury_percent": 8,
		"route": "smart",
		"entries": "any",
		"ability":
		{
			"disarm":
			{"kinds": ["mine", "wrapper", "spring_paw", "cucumber", "scratching_post", "shelf"]}
		}
	},
	"shielded":
	{
		"name": "Shielded raccoon",
		"cost": 5,
		"hp": 26,
		"stride": 33,
		"leak": 14,
		"injury_percent": 10,
		"route": "smart",
		"entries": "any",
		"armor": {"rookie_penalty": ROOKIE_SHIELD_PENALTY},
		"veteran_priority": true,
		"ability": {"shield_wall": {"behind_tiles": 1, "reduction_percent": 30}}
	},
	"beetle":
	{
		"name": "Clockwork beetle",
		"cost": 3,
		"hp": 10,
		"stride": 12,
		"leak": 8,
		"injury_percent": 5,
		"route": "basic",
		"entries": "main",
		"ability": {"burrow": {"every": 6, "tiles": 2}}
	},
	"crawler":
	{
		"name": "Cushion crawler",
		"cost": 7,
		"hp": 42,
		"stride": 40,
		"leak": 17,
		"injury_percent": 15,
		"route": "basic",
		"entries": "main",
		"ability": {"settle_in": {"interval": 20, "drain": 2}}
	},
	"sock":
	{
		"name": "Odd sock",
		"cost": 4,
		"hp": 9,
		"stride": 21,
		"leak": 8,
		"injury_percent": 3,
		"route": "basic",
		"entries": "main",
		"ability": {"pair": {"speed_percent": SOCK_PAIR_SPEED_PERCENT, "gap": SOCK_PAIR_GAP_TICKS}}
	},
	"slipper":
	{
		"name": "Stomping slipper",
		"cost": 5,
		"hp": 23,
		"stride": 32,
		"leak": 13,
		"injury_percent": 9,
		"route": "basic",
		"entries": "main",
		"ability": {"stomp": {"ticks": SLIPPER_STOMP_TICKS}}
	},
	"gecko":
	{
		"name": "Curtain gecko",
		"cost": 3,
		"hp": 14,
		"stride": 26,
		"leak": 9,
		"injury_percent": 6,
		"route": "climb",
		"entries": "main"
	},
	"squirrel":
	{
		"name": "Squirrel pickpocket",
		"cost": 3,
		"hp": 14,
		"stride": 16,
		"leak": 0,
		"injury_percent": 3,
		"route": "basic",
		"entries": "any",
		"steals_fish": 4
	},
	"moth":
	{
		"name": "Dust moth",
		"cost": 2,
		"hp": 8,
		"stride": 14,
		"leak": 5,
		"route": "flying",
		"entries": "window"
	},
	"great_dustball":
	{
		"name": "The Great Dustball",
		"hp": 85,
		"stride": 27,
		"leak": 25,
		"injury_percent": 15,
		"route": "basic",
		"entries": "main",
		"on_death":
		{"split": {"kind": "bunny", "count": DUSTBALL_SPLIT_COUNT, "event": "dustball_split"}}
	},
	"squirrel_kingpin":
	{
		"name": "Squirrel Kingpin",
		"hp": 120,
		"stride": 22,
		"leak": 0,
		"injury_percent": 12,
		"route": "smart",
		"entries": "main",
		"steals_fish": KINGPIN_STEALS_FISH
	},
	"moth_queen":
	{
		"name": "Moth Queen",
		"hp": 60,
		"stride": 36,
		"leak": 20,
		"route": "flying",
		"entries": "main"
	},
	"roomba":
	{
		"name": "The Roomba",
		"hp": 100,
		"stride": 30,
		"leak": 22,
		"injury_percent": 10,
		"route": "basic",
		"entries": "main"
	},
	"moth_hatchling":
	{
		"name": "Moth hatchling",
		"hp": 8,
		"stride": 14,
		"leak": 5,
		"route": "flying",
		"entries": "window",
		"no_reward": true
	},
}
# Regular wave budget: base plus growth per difficulty wave.
const WAVE_BUDGET_BASE := 19
const WAVE_BUDGET_PER_WAVE := 3
# Human prestige (rulesets with prestige, generation 1 and later) remixes the tower and makes it a
# step harder; it never carries power over. Each generation adds this percent to every regular
# wave's enemy budget and this percent to every boss's stamina, both capped at PRESTIGE_PERCENT_CAP.
const PRESTIGE_BUDGET_PERCENT_PER_GENERATION := 10
const PRESTIGE_BOSS_PERCENT_PER_GENERATION := 10
const PRESTIGE_PERCENT_CAP := 50
# The featured enemy of a generation (drawn from the roster kinds that debut by
# PRESTIGE_FEATURED_ROSTER_BY_WAVE) is listed PRESTIGE_FEATURED_WEIGHT times in the pool a regular
# spawn draws from, and appears from wave PRESTIGE_FEATURED_DEBUT_WAVE at the latest.
const PRESTIGE_FEATURED_ROSTER_BY_WAVE := 10
const PRESTIGE_FEATURED_WEIGHT := 2
const PRESTIGE_FEATURED_DEBUT_WAVE := 3
const ENDURANCE_ENEMY_DEBUTS := {"beetle": 16, "crawler": 31}
# First wave the dust moth (flyer) appears in post-v0.1 rulesets; it leads that wave.
const MOTH_DEBUT := 5
# First wave the curtain gecko (climber) appears in post-v0.1 rulesets; it leads that wave.
const GECKO_DEBUT := 9
# First waves the Household Rebellion's odd sock (a pair) and stomping slipper appear in post-v0.1
# rulesets; each leads its wave.
const SOCK_DEBUT := 8
const SLIPPER_DEBUT := 12
# First wave the Squirrel Syndicate's pickpocket appears in post-v0.1 rulesets; it leads that wave.
const SQUIRREL_DEBUT := 6
# Time a climber takes to cross one wall tile, as a percent of its usual stride.
const CLIMB_WALL_PERCENT := 400
const WEAPONS := {
	"cannon": {"range_tiles": 3, "interval_ticks": 16, "damage": 9, "accuracy_percent": 82},
	"sling":
	{
		"range_tiles": 2,
		"interval_ticks": 10,
		"damage": 6,
		"accuracy_percent": 88,
		"hits_flying": true
	},
	"ballista":
	{
		"range_tiles": 5,
		"interval_ticks": 30,
		"damage": 18,
		"accuracy_percent": 78,
		"hits_flying": true
	},
}
const DAMAGE_PER_LEVEL := 2
const VETERAN_EXTRA_INTERVAL := 5
const VETERAN_EXTRA_ACCURACY := 11
const VETERAN_EXTRA_DAMAGE := 6
const POWER_EXTRA_DAMAGE := 5
# Enemy speed while the slow consumable holds, as a percent of its speed.
const SLOW_SPEED_PERCENT := 50
# Tuna maki: a slowing tile's speed percent is multiplied by this percent, still at least its min.
const MAKI_TILE_SPEED_PERCENT := 50
# Tamago: a settled enemy's comfort drain is multiplied by this percent, rounded down, at least 1.
const TAMAGO_DRAIN_PERCENT := 50
# Ebi nigiri: the stamina of a dust mote a bunny splits into is multiplied by this percent,
# rounded down, at least 1.
const EBI_MOTE_PERCENT := 50
# Unagi roll: a climber's time to cross a wall tile, as a percent of its usual stride (instead
# of CLIMB_WALL_PERCENT). Route choice keeps the CLIMB_WALL_PERCENT weight.
const UNAGI_CLIMB_WALL_PERCENT := 800
# Catnip scent: the route cost percent of a wrapper or lure while a smart-route mob picks its
# route (the cached routes keep the normal weight, a spawn under the buff asks for its own).
const CATNIP_ROUTE_PERCENT := 200
# Laser pointer: the ticks Chonkinator chases the red dot (he neither advances nor collides with
# structures meanwhile) and the stamina the chase costs him.
const LASER_CHASE_TICKS := 60
const LASER_CHASE_STAMINA := 30
const RESISTANCE := {
	"cannon": 6,
	"sling": 5,
	"ballista": 8,
	"wall": 10,
	"wrapper": 2,
	"mine": 2,
	"kitchen": 5,
	"cardboard": 8,
	"toy": 4,
	"academy": 6,
	"ranger": 4,
	"infirmary": 6,
	"spring_paw": 3,
	"cucumber": 2,
	"scratching_post": 3,
	"bunker": 6,
	"shelf": 3,
	"pillow_wall": 2,
	"tunnel": 3,
	"gate": 6,
	"rug": 2,
}
const SPAWN_WINDOW := 1440
const DUSTBALL_SPAWN_TICK := SPAWN_WINDOW + 2
const DUSTBALL_REWARD_FISH := 12
# The tier 2 and 3 optional challenges (see definitions/actors.gd and rulesets.gd).
const KINGPIN_SPAWN_TICK := SPAWN_WINDOW + 2
const KINGPIN_REWARD_FISH := 18
const KINGPIN_ESCORTS := 3
const MOTH_QUEEN_SPAWN_TICK := SPAWN_WINDOW + 2
const MOTH_QUEEN_REWARD_FISH := 24
const MOTH_QUEEN_HATCH_TICKS := 120
# The tier 4 challenge: the Roomba rams the lowest-floor station on arrival and every so often.
const ROOMBA_SPAWN_TICK := SPAWN_WINDOW + 2
const ROOMBA_REWARD_FISH := 30
const ROOMBA_RAM_TICKS := 300
# Cumulative share of the roster, and start/end within the spawn window (%).
const RAID_GROUPS := {
	2: [[50, 0, 43], [75, 49, 68], [100, 74, 100]],
	3: [[40, 0, 36], [60, 42, 54], [80, 60, 74], [100, 80, 100]],
}
# Tuning defaults for the single entrance on V1's top deck. Keep the first wave
# evenly spaced, then introduce rushes without changing the production window.
const OPENING_RAIDS := {
	2: [[40, 0, 37], [100, 52, 100]],
	3: [[50, 0, 30], [75, 43, 61], [100, 75, 100]],
	4: [[25, 0, 24], [75, 34, 65], [100, 80, 100]],
	5: [[30, 0, 25], [55, 39, 58], [100, 75, 100]],
}
const BOSS_STAGE_TICKS := 480
const BOSS_STAMINA := 2200
const ENDURANCE_BOSS_STAMINA := 7500
const FINAL_WAVE := 15
const ENDURANCE_FINAL_WAVE := 50
const V1_FINAL_WAVE := 25
# Percentage of the base budget for regular V1 waves.
const V1_BUDGET_PERCENT := 135
const V1_CHONKINATOR_WAVE := 10
const V1_CRAWLER_DEBUT := 21
# V1's first wave on each new floor (waves 6, 11, 16 and 21), fought while the player rebuilds
# there with the floors above dormant, draws this percent of its regular enemy budget.
const V1_FRESH_FLOOR_BUDGET_PERCENT := 46
const FRESH_FLOOR_RAMP_WAVES := 3
const V1_CHONKINATOR_STAMINA := 1450
const VACUUM_STAMINA := 5700
## The lane rules' Vacuum: the floors hold fewer weapons (pads), so the finale needs less stamina.
## Tuned with `just sweep` over seeds 1-32: the baseline player wins every seed.
const LANES_VACUUM_STAMINA := 1650
## Lane blockers cost this percent of their listed price: closing a whole branch is expensive.
const LANES_BLOCKER_PRICE_PERCENT := 300
const VACUUM_APPROACH_TICKS := 300
const VACUUM_CHARGE_TICKS := 100
const VACUUM_SUCTION_TICKS := 140
const VACUUM_RECOVERY_TICKS := 80
const VACUUM_SUCTION_INTERVAL := 20
const VACUUM_SUCTION_DRAIN := 3
const VACUUM_CORD_DRAIN_INTERVAL := 40
## While the Vacuum charges, every weapon waits this percent of its interval between shots.
const VACUUM_NOISE_INTERVAL_PERCENT := 150
## The Vacuum sucks up the nearest unmanned trap within this many tiles (Manhattan).
const VACUUM_SUCTION_RANGE := 3
const BOSS_LOAD := 9
const NAP_INTERVAL := 20
const NAP_DRAIN := 3
const NO_TRAITS := {}


## An enemy's definition, or an empty one for kinds outside ENEMIES (the scripted bosses).
static func enemy(kind: String) -> Dictionary:
	return ENEMIES.get(kind, NO_TRAITS)


## One ability trait of an enemy kind (e.g. "burrow"), or an empty one.
static func flies(kind: String) -> bool:
	var traits: Dictionary = ENEMIES.get(kind, NO_TRAITS)
	return traits.get("route") == "flying"


static func ability(kind: String, name: String) -> Dictionary:
	var traits: Dictionary = ENEMIES.get(kind, NO_TRAITS)
	var abilities: Dictionary = traits.get("ability", NO_TRAITS)
	var found: Dictionary = abilities.get(name, NO_TRAITS)
	return found


## What a scout can say about an enemy kind, as capability codes (copy keys capability.<code>):
## its route, armor, its signature ability where the ruleset enables abilities, theft, splitting
## on defeat and whether repelling it pays. Every kind has at least its route. Content validation
## checks that each code has copy (Content.CAPABILITIES).
static func capabilities(kind: String, abilities: bool) -> Array[String]:
	var traits: Dictionary = ENEMIES.get(kind, NO_TRAITS)
	var codes := capabilities_of(traits, abilities)
	if not fragment_parent(kind).is_empty():
		codes.push_front("fragment")
	return codes


## The kind whose split (ability or on-death) produces this kind, or "" when none does.
static func fragment_parent(kind: String) -> String:
	for parent: String in ENEMIES:
		var enemy: Dictionary = ENEMIES[parent]
		var ability_traits: Dictionary = enemy.get("ability", NO_TRAITS)
		var death_traits: Dictionary = enemy.get("on_death", NO_TRAITS)
		var split: Dictionary = ability_traits.get("split", death_traits.get("split", NO_TRAITS))
		if split.get("kind", "") == kind:
			return parent
	return ""


## capabilities() for an enemy definition, such as an edited copy under validation.
static func capabilities_of(enemy: Dictionary, abilities: bool) -> Array[String]:
	var codes: Array[String] = []
	match enemy.get("route"):
		"smart":
			codes.append("smart_route_armor" if enemy.has("armor") else "smart_route")
		"climb":
			codes.append("climbs_walls")
		"flying":
			codes.append("flying")
		_:
			codes.append("shortest_route")
	if enemy.has("armor") and enemy.get("route") != "smart":
		codes.append("armor")
	if abilities:
		var ability_traits: Dictionary = enemy.get("ability", NO_TRAITS)
		for ability: String in ability_traits:
			codes.append("ability_" + ability)
	if enemy.has("steals_fish"):
		codes.append("steals_fish")
	if enemy.has("on_death"):
		codes.append("splits_on_defeat")
	if enemy.get("no_reward", false):
		codes.append("no_reward")
	return codes


## The extra percent of a regular wave's enemy budget at this prestige generation.
static func prestige_budget_percent(generation: int) -> int:
	return mini(PRESTIGE_BUDGET_PERCENT_PER_GENERATION * generation, PRESTIGE_PERCENT_CAP)


## The extra percent of a boss's stamina at this prestige generation.
static func prestige_boss_percent(generation: int) -> int:
	return mini(PRESTIGE_BOSS_PERCENT_PER_GENERATION * generation, PRESTIGE_PERCENT_CAP)
