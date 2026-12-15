extends RefCounted

const CombatData = preload("res://definitions/combat.gd")
const TowerData = preload("res://definitions/tower.gd")

const BALLISTA := "ballista"
const LURE := "lure"
const LURE_DELAY_PER_LEVEL := 20
const LURE_RECHARGE := 80
const BOUNCER := "bouncer"
# Spring paw, suspicious cucumber and scratching post (tuning defaults; unsold in the legacy v0.1
# rules). Each paw can fling a given ground mob back SPRING_PAW_TILES once, then recharges
# for SPRING_PAW_RECHARGE ticks, SPRING_PAW_RECHARGE_STEP shorter per level above
# 1. The cucumber scares each ground mob once, which walks back for CUCUMBER_SCARE_TICKS. The post
# stops each ground mob once for SCRATCH_TICKS, dealing SCRATCH_DAMAGE.
const SPRING_PAW := "spring_paw"
const SPRING_PAW_TILES := 2
const SPRING_PAW_RECHARGE := 80
const SPRING_PAW_RECHARGE_STEP := 15
const CUCUMBER := "cucumber"
const CUCUMBER_SCARE_TICKS := 40
const SCRATCHING_POST := "scratching_post"
const SCRATCH_TICKS := 20
const SCRATCH_DAMAGE := 3
const BUNKER := "bunker"
const SHELF := "shelf"
const PILLOW_WALL := "pillow_wall"
const TUNNEL := "tunnel"
const GATE := "gate"
const RUG := "rug"
# Ticks enemies spend chewing through a pillow wall before it is gone.
const PILLOW_CHEW_TICKS := 6
# The route cost of a chewable tile: every enemy plans around it and only walks through when no
# other route exists.
const CHEWABLE_ROUTE_COST := 100000
# The gravity shelf stuns every ground mob within its radius for this many ticks, once a wave.
const SHELF_STUN_TICKS := 30
# A shelf's one drop per wave: it recharges for longer than any wave lasts, and the next wave's
# fresh combat state re-arms it.
const ONCE_PER_WAVE := 1000000000

# The Kitchen's sushi food buffs, in the order its bonus serves them, and how many productions
# apart it serves them.
const SUSHI := ["salmon_nigiri", "tuna_maki", "tamago", "ebi_nigiri", "unagi_roll"]
const KITCHEN_SUSHI_EVERY := 3
# The Ranger School's catnip scent, a bonus it serves every this many productions.
const CATNIP_SCENT := "catnip_scent"
const RANGER_CATNIP_EVERY := 3
# The elements whose route cost the catnip scent scales for smart-route mobs.
const CATNIP_ROUTE_KINDS := ["wrapper", "lure"]
# The Toy Workshop's laser pointer, a bonus it serves every this many productions.
const LASER_POINTER := "laser_pointer"
const TOY_LASER_EVERY := 4
# The Toy Workshop's finished weapons: every TOY_WEAPON_EVERY productions it also delivers one
# weapon into storage, alternating through TOY_WEAPONS (cannon, sling, cannon, ...). The weapon
# bonus counts on its own: the 20th production meets both the laser pointer (every 4th) and a
# weapon (every 5th), and both are delivered. Deliveries go through the normal storage rules,
# so a full storage sells the weapon for its overflow refund.
const TOY_WEAPON_EVERY := 5
const TOY_WEAPONS := ["cannon", "sling"]
# The Cardboard Workshop's relocate item comes every CARDBOARD_RELOCATE_EVERY productions and its
# platform every CARDBOARD_PLATFORM_EVERY. Each bonus is checked on its own, so the 20th production
# (a multiple of both) delivers a relocate and a platform together.
const CARDBOARD_RELOCATE_EVERY := 4
const CARDBOARD_PLATFORM_EVERY := 5
# The platform consumable: in a Conclave it makes one unbuildable cell inside a floor's board
# buildable for the rest of the run. Behind the platforms ruleset flag.
const PLATFORM := "platform"

const PRICES := {
	"cannon": 7,
	"sling": 6,
	"wall": 4,
	"wrapper": 3,
	"mine": 4,
	"kitchen": 8,
	"cardboard": 7,
	"toy": 8,
	"academy": 9,
	"ranger": 6,
	"infirmary": 6,
	BALLISTA: 11,
	LURE: 5,
	BOUNCER: 8,
	SPRING_PAW: 5,
	CUCUMBER: 3,
	SCRATCHING_POST: 4,
	BUNKER: 6,
	SHELF: 5,
	PILLOW_WALL: 3,
	TUNNEL: 4,
	GATE: 5,
	RUG: 3,
}
# Human prestige (generation 1 and later): how many shop kinds each generation stops selling. They
# are drawn from the catalogue kinds that are neither first_offer weapons nor weapons that hit
# flyers, so the shop always sells a starter weapon and a flyer-capable one. Kinds already owned
# stay usable; only the shop leaves them out.
const PRESTIGE_CATALOG_EXCLUDES := 2
# Element traits, keyed like PRICES. Behaviour lives here, never in kind names:
#   tags: "weapon" marks crewed attackers (profiles in combat WEAPONS); "first_offer" marks the
#     pool the first shop offer of every refresh is drawn from.
#   manned: accepts a kitten crew.
#   blocks_path: enemies cannot enter its tile, so placement must keep every route open.
#   route_cost: extra weighted-route cost of its tile, base + per_level * level.
#   route_threat: extra weighted-route cost of every tile in range while crewed,
#     base + per_level * level.
#   tile_speed: enemy speed on its tile in percent, base + per_level * (level - 1), at least min.
#   on_enter: effects when an enemy steps onto its tile, sharing one recharge timer per element.
#     damage_area: base + per_level * level damage to every enemy within radius.
#     distract: holds the enemy for per_level * level ticks.
#     fling: throws the enemy `tiles` back along its path (never back past the tile where it
#       entered the floor), then recharges for recharge - recharge_step * (level - 1) ticks.
#     scare: the enemy walks back along its path for `ticks` ticks, then resumes. Once per enemy
#       and element; no recharge.
#     chew: (with the chewable trait) the first ground enemy to step on the tile starts chewing;
#       every ground enemy that steps on it stops until `ticks` ticks have passed, then the
#       element is gone. It never blocks the path (its route_cost is high, so smart routes
#       avoid it when they can), so placement needs no seal check.
#     scratch: the enemy stops for `ticks` ticks and takes `damage`. Once per enemy and element;
#       no recharge.
#   Ground enemies only: flyers never step on a tile, and climbing bosses use boss_contact_*.
#   holds: while crewed by a fit kitten, the first `capacity` mobs to step onto its tile stop
#     there until repelled, and the kitten swipes each of them for damage every interval ticks.
#     Further mobs squeeze past; climbers and flyers are never held.
#   injury_ward: every crewed weapon within `radius` tiles (Manhattan) of it has its kitten
#     immune to combat injury rolls. It does not stop bosses displacing or destroying structures.
#     The cardboard bunker also blocks_path, so placement obeys the seal rule like a wall.
#   on_enter stun_area: the first ground mob to step onto the tile (never a boss or flyer) drops
#     it: every ground mob within `radius` tiles stops for `ticks` ticks. Once per wave.
#   chewable: every enemy route plans around the tile as if it were a wall (CHEWABLE_ROUTE_COST),
#     and only crosses it when no other route exists. Unlike blocks_path it never closes a route,
#     so placement needs no seal check.
#   tunnel: a mouth of a cardboard tunnel. Mouths on a floor pair in id order (first with second,
#     third with fourth) and enemy routes treat a pair as neighbours, so a pair is a shortcut
#     for ground enemies (and a decoy when smart routes weigh it). It never blocks the path; an
#     unpaired mouth is an empty tile.
#   gate: a toy gate. It is placed closed and blocks the path like a wall while closed; the
#     toggle command (between waves only) opens or closes it. Closing it must keep every route
#     open, like placing a wall. Open, enemies walk through it as over an empty tile. Use
#     blocks_path(kind, open) rather than reading blocks_path: it covers gates.
#   facing: the item has an arrow, set when it is placed (place's facing: up, down, left or
#     right; right when omitted) and kept by relocate. Elements save it as `facing`.
#   on_enter nudge: the first time a ground mob (never a boss or flyer) steps onto the tile, it is
#     carried to the tile next to it in the arrow's direction when that tile is on the mob's own
#     route, whichever way along the route that goes (a shortcut or a step back). Each rug nudges
#     a mob at most once, so it can never loop. It never blocks the path or changes routes.
#   boss_contact_damage: extra stamina a climbing boss loses when it collides with it.
#   boss_contact_triggers: a colliding boss also suffers its damage_area effects.
#   vacuum_suckable: the Vacuum's suck_trap effect (definitions/actors.gd) may remove it. Only
#     unmanned traps and structures carry it: never a weapon, holder or station. New traps opt in.
#   station: attached production. output is queued every interval ticks (shortened per level);
#     each bonus queues another output every that many productions. ward shortens injuries.
#     A bonus names one output, or a rotation: the station's n-th serving of that bonus (its
#     production every * n) yields rotation[(n - 1) % size]. Each station counts its own
#     productions, so no randomness is involved. requires names a ruleset flag (see
#     definitions/rulesets.gd) the bonus needs; rulesets without it skip the bonus.
#     training: from station level `level` on, every `every`-th production (counted from that
#     level) trains its recruit as a copy of a won boss specialist (see ACADEMY_TRAIN_LEVEL).
#     requires names the ruleset flag it needs, as for a bonus.
#   label: English display name when it differs from the kind.
const ELEMENTS := {
	"cannon":
	{
		"tags": ["weapon", "first_offer"],
		"manned": true,
		"route_threat": {"base": 1, "per_level": 1}
	},
	"sling":
	{
		"tags": ["weapon", "first_offer"],
		"manned": true,
		"route_threat": {"base": 1, "per_level": 1}
	},
	"wall": {"blocks_path": true, "vacuum_suckable": true},
	"wrapper":
	{
		"route_cost": {"base": 4, "per_level": 1},
		"tile_speed": {"base": 55, "per_level": -8, "min": 25},
		"boss_contact_damage": 18,
		"vacuum_suckable": true
	},
	"mine":
	{
		"route_cost": {"base": 4, "per_level": 1},
		"on_enter":
		[{"effect": "damage_area", "base": 14, "per_level": 5, "radius": 1, "recharge": 42}],
		"boss_contact_triggers": true,
		"vacuum_suckable": true
	},
	"kitchen":
	{
		"station":
		{
			"interval": 900,
			"output": "power",
			"bonus": [{"every": KITCHEN_SUSHI_EVERY, "rotation": SUSHI, "requires": "food_buffs"}]
		}
	},
	"cardboard":
	{
		"station":
		{
			"interval": 1100,
			"output": "scrap",
			"bonus":
			[
				{"every": CARDBOARD_RELOCATE_EVERY, "output": "relocate"},
				{"every": CARDBOARD_PLATFORM_EVERY, "output": PLATFORM, "requires": "platforms"}
			]
		}
	},
	"toy":
	{
		"station":
		{
			"interval": 1450,
			"output": "mine",
			"bonus":
			[
				{"every": 2, "output": "slow"},
				{"every": TOY_LASER_EVERY, "output": LASER_POINTER, "requires": "laser_pointer"},
				{"every": TOY_WEAPON_EVERY, "rotation": TOY_WEAPONS, "requires": "toy_weapons"}
			]
		}
	},
	"academy":
	{
		"station":
		{
			"interval": 2300,
			"output": "recruit",
			"training":
			{
				"level": ACADEMY_TRAIN_LEVEL,
				"every": ACADEMY_TRAIN_EVERY,
				"requires": "boss_specialists"
			}
		}
	},
	"ranger":
	{
		"station":
		{
			"interval": 1250,
			"output": "intel",
			"bonus":
			[{"every": RANGER_CATNIP_EVERY, "output": CATNIP_SCENT, "requires": "food_buffs"}]
		}
	},
	"infirmary": {"station": {"interval": 0, "output": "", "ward": true}},
	BALLISTA:
	{
		"tags": ["weapon"],
		"manned": true,
		"label": "yarn ballista",
		"route_threat": {"base": 1, "per_level": 1}
	},
	LURE:
	{
		"label": "feather lure",
		"route_cost": {"base": 4, "per_level": 1},
		"on_enter":
		[{"effect": "distract", "per_level": LURE_DELAY_PER_LEVEL, "recharge": LURE_RECHARGE}],
		"vacuum_suckable": true
	},
	BOUNCER:
	{
		"manned": true,
		"label": "cushion bouncer",
		"holds": {"capacity": 2, "damage": 5, "interval": 12}
	},
	SPRING_PAW:
	{
		"label": "spring paw",
		"vacuum_suckable": true,
		"route_cost": {"base": 4, "per_level": 1},
		"on_enter":
		[
			{
				"effect": "fling",
				"tiles": SPRING_PAW_TILES,
				"recharge": SPRING_PAW_RECHARGE,
				"recharge_step": SPRING_PAW_RECHARGE_STEP
			}
		]
	},
	CUCUMBER:
	{
		"label": "suspicious cucumber",
		"vacuum_suckable": true,
		"route_cost": {"base": 4, "per_level": 1},
		"on_enter": [{"effect": "scare", "ticks": CUCUMBER_SCARE_TICKS}]
	},
	SCRATCHING_POST:
	{
		"label": "scratching post",
		"vacuum_suckable": true,
		"route_cost": {"base": 4, "per_level": 1},
		"on_enter": [{"effect": "scratch", "ticks": SCRATCH_TICKS, "damage": SCRATCH_DAMAGE}]
	},
	BUNKER:
	{
		"label": "cardboard bunker",
		"blocks_path": true,
		"vacuum_suckable": true,
		"injury_ward": {"radius": 1}
	},
	SHELF:
	{
		"label": "gravity shelf",
		"vacuum_suckable": true,
		"route_cost": {"base": 4, "per_level": 1},
		"on_enter":
		[{"effect": "stun_area", "radius": 1, "ticks": SHELF_STUN_TICKS, "recharge": ONCE_PER_WAVE}]
	},
	PILLOW_WALL:
	{
		"label": "pillow wall",
		"vacuum_suckable": true,
		"chewable": true,
		"on_enter": [{"effect": "chew", "ticks": PILLOW_CHEW_TICKS}]
	},
	TUNNEL: {"label": "cardboard tunnel", "tunnel": true, "vacuum_suckable": true},
	GATE: {"label": "toy gate", "gate": true, "vacuum_suckable": true},
	RUG:
	{
		"label": "arrow rug",
		"facing": true,
		"vacuum_suckable": true,
		"on_enter": [{"effect": "nudge"}]
	},
}
# What each station output does when the wave settles.
#   consumable: adds to the consumable stock; treats also count toward treat milestones.
#   stock: adds to the resource stock. craft: delivers one element of the same kind.
#   recruit: a regular kitten joins. lookout: raises scouting, up to max.
const OUTPUTS := {
	"power": {"effect": "consumable", "treats": true},
	"slow": {"effect": "consumable"},
	"relocate": {"effect": "consumable"},
	"scrap": {"effect": "stock"},
	"mine": {"effect": "craft"},
	"cannon": {"effect": "craft"},
	"sling": {"effect": "craft"},
	"recruit": {"effect": "recruit"},
	"intel": {"effect": "lookout", "max": 2},
	"salmon_nigiri": {"effect": "consumable"},
	"tuna_maki": {"effect": "consumable"},
	"tamago": {"effect": "consumable"},
	"ebi_nigiri": {"effect": "consumable"},
	"unagi_roll": {"effect": "consumable"},
	CATNIP_SCENT: {"effect": "consumable"},
	LASER_POINTER: {"effect": "consumable"},
	PLATFORM: {"effect": "consumable"},
}
# Where the ruleset has consumable_cap, no consumable stock (RunState consumables) holds more than
# CONSUMABLE_CAP. A unit a station, a milestone or a delivery would add above it is converted into
# CONSUMABLE_OVERFLOW_FISH fish instead (stock_overflow), and buying one at the cap is refused.
const CONSUMABLE_CAP := 10
const CONSUMABLE_OVERFLOW_FISH := 1
# How long each timed consumable lasts, in ticks.
const BUFF_DURATION := {
	"power": 260,
	"slow": 320,
	"salmon_nigiri": 260,
	"tuna_maki": 320,
	"tamago": 300,
	"ebi_nigiri": 300,
	"unagi_roll": 300,
	CATNIP_SCENT: 300,
}
# Consumables a player can use, in the order the action list offers them.
#   phases: the phases it can be used in.
#   effects: stat modifiers it grants (see sim/modifiers.gd), each for its BUFF_DURATION. Using
#     it while they hold extends them by another duration (a timed buff, announced as buff_started).
#   max_stacks: where the ruleset has buff_stacking, using it while its effects hold adds another
#     copy of each effect (an `add` effect's value times the stacks) up to this many, and
#     restarts the full BUFF_DURATION instead of extending it; every stack ends together, and a
#     use at the maximum only restarts the duration. Announced as buff_stacked beside
#     buff_started. Without the flag, or without this key, using it extends the buff as above.
#   instant: what it does at once. restore_comfort: sets comfort to `to`; it needs comfort
#     below that and above zero. distract_boss: the body of an encounter actor on the board whose
#     distracted_by lists this consumable stops for `ticks` ticks (it chases a distraction) and
#     loses `stamina`. Without such a body the use fails with the `no_target` error; while that
#     body is still distracted it fails with `busy` (a second use neither stacks nor extends).
#   build_tile (instant): use takes a cell (and optionally a floor, the newest by default) and adds
#     it to that floor's buildable cells. The cell must be an interior cell of the board that is
#     not buildable yet: never the perimeter, an entrance, a window or the Nap Spot.
#   requires: a ruleset flag (see definitions/rulesets.gd) it needs. Rulesets without it never
#     stock or save it, and using it there is unknown_consumable.
# The sushi food buffs counter mob abilities through the flag and ability stats of
# sim/modifiers.gd. Salmon nigiri: every weapon targets burrowed enemies and hits flyers. Tuna
# maki: traps cannot be disarmed and slowing tiles slow more. Tamago: settled enemies drain less
# comfort and pickpockets steal nothing. Ebi nigiri: shield walls give no damage reduction and
# dust motes a bunny splits into start with half stamina. Unagi roll: mice cannot sprint and
# climbers cross walls at UNAGI_CLIMB_WALL_PERCENT of their stride. Catnip scent (the Ranger
# School's): smart-route mobs weigh wrappers and lures CATNIP_ROUTE_PERCENT as costly when they
# pick a route; it never seals one.
const CONSUMABLES := {
	"power":
	{
		"phases": ["COMBAT"],
		"max_stacks": 3,
		"effects":
		[{"stat": "damage", "op": "add", "value": CombatData.POWER_EXTRA_DAMAGE, "scope": "global"}]
	},
	"slow":
	{
		"phases": ["COMBAT"],
		"effects":
		[
			{
				"stat": "speed",
				"op": "mul_percent",
				"value": CombatData.SLOW_SPEED_PERCENT,
				"scope": "global"
			}
		]
	},
	"comfort":
	{
		"phases": ["COMBAT", "CONCLAVE"],
		"instant": [{"effect": "restore_comfort", "to": TowerData.MAX_COMFORT}]
	},
	"salmon_nigiri":
	{
		"phases": ["COMBAT"],
		"requires": "food_buffs",
		"effects":
		[
			{"stat": "burrow_cover", "op": "set", "value": 0, "scope": "global"},
			{"stat": "hits_flying", "op": "set", "value": 1, "scope": "global"}
		]
	},
	"tuna_maki":
	{
		"phases": ["COMBAT"],
		"requires": "food_buffs",
		"effects":
		[
			{"stat": "disarm", "op": "set", "value": 0, "scope": "global"},
			{
				"stat": "tile_speed",
				"op": "mul_percent",
				"value": CombatData.MAKI_TILE_SPEED_PERCENT,
				"scope": "global"
			}
		]
	},
	"tamago":
	{
		"phases": ["COMBAT"],
		"requires": "food_buffs",
		"effects":
		[
			{
				"stat": "settle_drain",
				"op": "mul_percent",
				"value": CombatData.TAMAGO_DRAIN_PERCENT,
				"scope": "global"
			},
			{"stat": "steals_fish", "op": "set", "value": 0, "scope": "global"}
		]
	},
	"ebi_nigiri":
	{
		"phases": ["COMBAT"],
		"requires": "food_buffs",
		"effects":
		[
			{"stat": "shield_wall", "op": "set", "value": 0, "scope": "global"},
			{
				"stat": "split_stamina",
				"op": "mul_percent",
				"value": CombatData.EBI_MOTE_PERCENT,
				"scope": "global"
			}
		]
	},
	"unagi_roll":
	{
		"phases": ["COMBAT"],
		"requires": "food_buffs",
		"effects":
		[
			{"stat": "sprint", "op": "set", "value": 0, "scope": "global"},
			{
				"stat": "climb_wall_percent",
				"op": "set",
				"value": CombatData.UNAGI_CLIMB_WALL_PERCENT,
				"scope": "global"
			}
		]
	},
	CATNIP_SCENT:
	{
		"phases": ["COMBAT"],
		"requires": "food_buffs",
		"effects":
		[
			{
				"stat": "route_cost_percent",
				"op": "set",
				"value": CombatData.CATNIP_ROUTE_PERCENT,
				"scope": "global"
			}
		]
	},
	LASER_POINTER:
	{
		"phases": ["COMBAT"],
		"requires": "laser_pointer",
		"instant":
		[
			{
				"effect": "distract_boss",
				"ticks": CombatData.LASER_CHASE_TICKS,
				"stamina": CombatData.LASER_CHASE_STAMINA,
				"no_target": "no_laser_target",
				"busy": "laser_chase_active"
			}
		]
	},
	PLATFORM:
	{"phases": ["CONCLAVE"], "requires": "platforms", "instant": [{"effect": "build_tile"}]},
}
const RECOVERY_TICKS := 900
const INFIRMARY_TICKS := 450
const MAX_EQUIPMENT_LEVEL := 3
const REROLL_PRICE := 3
const RESERVE_LIMIT := 2
const INITIAL_CAPACITY := 8
const COMFORT_MILESTONE := 8
# Treat totals that each award a comfort reset (current rules). Only the first also
# recruits a specialist. After the listed ones, each gap grows by the growth step.
const COMFORT_MILESTONES := [COMFORT_MILESTONE, 20, 40]
const COMFORT_MILESTONE_NEXT_GAP := 30
const COMFORT_MILESTONE_GAP_GROWTH := 8
const STORAGE_MILESTONE := 12
# A station gains a level after every STATION_UPGRADE_EVERY productions, up to STATION_MAX_LEVEL.
const STATION_UPGRADE_EVERY := 4
const STATION_MAX_LEVEL := 3
# Specialist training, in rulesets with boss_specialists (the Academy's `training`): from
# production level ACADEMY_TRAIN_LEVEL on, every ACADEMY_TRAIN_EVERY-th recruit the station
# produces is a copy of a boss specialist already won this run (the rest stay rookies). Several
# won kinds are taken in the order they were won; with none won the recruit is a plain rookie.
const ACADEMY_TRAIN_LEVEL := STATION_MAX_LEVEL
const ACADEMY_TRAIN_EVERY := 3
# Slots the production milestone adds to storage.
const STORAGE_MILESTONE_SLOTS := 3
# Conclave storage upgrades: scrap price of each purchase, slots added by each.
const STORAGE_UPGRADE_COSTS := [3, 5, 8]
const STORAGE_UPGRADE_SLOTS := 2
# Packing up a weapon or trap from a dormant floor costs scrap: the base plus the per-level
# amount for each level above 1 (1 scrap at level 1, 2 at level 2, 3 at level 3). The item goes
# to storage and keeps its level when placed again.
const PACK_UP_BASE_SCRAP := 1
const PACK_UP_SCRAP_PER_LEVEL := 1

# Demolishing an item (rulesets with demolish_refunds_upgrades) refunds this percent of the fish
# it cost, rounded down and at least 1: its base price plus the fish of each upgrade it received.
# The scrap its upgrades cost comes back by the second percent. Elsewhere it refunds half the
# base price only.
const DEMOLISH_REFUND_PERCENT := 50
const DEMOLISH_SCRAP_REFUND_PERCENT := 100
# An unclaimed reservation lapses once this many waves have passed since it was made.
const RESERVE_LAPSE_WAVES := 2
const VETERAN_XP := 12
# Crew traits: stat modifiers on the weapon a kitten crews (see sim/modifiers.gd), held by every
# crewing kitten with at least xp_at_least experience (VETERAN_XP when left out). veteran: a
# kitten with VETERAN_XP or more, which every specialist starts with. Rookies (kittens below
# VETERAN_XP) suffer the target's armor.rookie_penalty instead.
const CREW_TRAITS := {
	"veteran":
	{
		"effects":
		[
			{"stat": "damage", "op": "add", "value": CombatData.VETERAN_EXTRA_DAMAGE},
			{"stat": "accuracy", "op": "add", "value": CombatData.VETERAN_EXTRA_ACCURACY},
			{"stat": "interval", "op": "add", "value": CombatData.VETERAN_EXTRA_INTERVAL},
		]
	},
}

# Kitten breeds, in rulesets with breeds: every regular recruit (starter kittens and academy
# recruits) rolls one breed from the run's seed (Random.BREED, by kitten id) and keeps it. Boss
# and milestone specialists have no breed. Fields, all optional:
#   effects: stat modifiers on the weapon the kitten crews, in the CREW_TRAITS format, held at
#     every experience level.
#   pierce: each hit also deals its damage to that many enemies behind the target on its path
#     (ground enemies only).
#   aura: {radius, accuracy}: other crewed weapons within radius tiles (Manhattan) of the
#     element the kitten crews gain accuracy points. Several auras add up.
#   injury_proof: combat never injures the kitten.
#   hold_bonus: a holding element (cushion bouncer) it crews holds that many more mobs.
#   recovery_percent: the share of the usual injury time it needs (the Infirmary's shorter
#     time is cut by it too).
#   xp_per_kill: experience a kill earns it (1 when left out).
const BREEDS := {
	"orange":
	{
		"effects":
		[
			{"stat": "accuracy", "op": "add", "value": -10},
			{"stat": "damage", "op": "add", "value": 3},
		]
	},
	"bengal":
	{
		"effects":
		[
			{"stat": "interval", "op": "mul_percent", "value": 80},
			{"stat": "damage", "op": "add", "value": -2},
		]
	},
	"maine_coon":
	{
		"effects":
		[
			{"stat": "damage", "op": "add", "value": 4},
			{"stat": "interval", "op": "mul_percent", "value": 120},
		]
	},
	"siamese": {"pierce": 1},
	"tuxedo": {"aura": {"radius": 1, "accuracy": 5}},
	"sleepy":
	{"effects": [{"stat": "interval", "op": "mul_percent", "value": 200}], "injury_proof": true},
	"ragdoll": {"hold_bonus": 1},
	"british_shorthair": {"recovery_percent": 50},
	"sphynx": {"xp_per_kill": 2},
}

# Boss specialists, in rulesets with boss_specialists: beating a boss recruits the kind its
# actor names as reward_specialist (definitions/actors.gd). Each starts with VETERAN_XP like
# any specialist, and brings one trick to the weapon it crews:
#   knockback: each hit pushes the target back `tiles` tiles along its path, never before its
#     first tile. Boss bodies, and targets the hit repels, stay where they are.
#   splash: each hit also deals percent% of its damage (rounded down, at least min) to every
#     other non-flying enemy within radius tiles (Manhattan) of the target.
#   reach: the weapon may also target burrowed enemies (burrowed) and flyers (flying), even
#     when its profile cannot (a cannon).
const SPECIALISTS := {
	"heavyweight": {"trick": "knockback", "tiles": 1},
	"dust_buster": {"trick": "splash", "percent": 50, "min": 1, "radius": 1},
	"cord_cutter": {"trick": "reach", "burrowed": true, "flying": true},
}

const NO_TRAITS := {}


## The prices of every element a ruleset sells, in PRICES order.
static func price_catalog(excluded: Array) -> Dictionary:
	var prices := PRICES.duplicate()
	for kind: String in excluded:
		prices.erase(kind)
	return prices


static func element(kind: String) -> Dictionary:
	var traits: Dictionary = ELEMENTS.get(kind, NO_TRAITS)
	return traits


## True when an element of this kind stops enemies entering its tile: a wall-like element, or a
## toy gate that is closed.
static func blocks_path(kind: String, open: bool = false) -> bool:
	var traits := element(kind)
	return traits.get("blocks_path", false) or (traits.get("gate", false) and not open)


## A breed's traits (BREEDS), or none for a kitten without one.
static func breed(name: String) -> Dictionary:
	var traits: Dictionary = BREEDS.get(name, NO_TRAITS)
	return traits


static func station(kind: String) -> Dictionary:
	var traits: Dictionary = ELEMENTS.get(kind, NO_TRAITS)
	var station_traits: Dictionary = traits.get("station", NO_TRAITS)
	return station_traits


## Every station kind, in definition order.
static func station_kinds() -> Array[String]:
	var kinds: Array[String] = []
	for kind: String in ELEMENTS:
		var traits: Dictionary = ELEMENTS[kind]
		if traits.has("station"):
			kinds.append(kind)
	return kinds


## The first station kind whose production, or one of its bonus outputs, is this output, or "".
static func producer(output: String) -> String:
	for kind: String in station_kinds():
		var recipe := station(kind)
		if recipe.get("output", "") == output:
			return kind
		for bonus: Dictionary in recipe.get("bonus", []):
			var rotation: Array = bonus.get("rotation", [])
			if bonus.get("output", "") == output or rotation.has(output):
				return kind
	return ""


static func is_station(kind: String) -> bool:
	var traits: Dictionary = ELEMENTS.get(kind, NO_TRAITS)
	return traits.has("station")


## The scrap that packing up an item of this level costs.
static func pack_up_price(level: int) -> int:
	return PACK_UP_BASE_SCRAP + PACK_UP_SCRAP_PER_LEVEL * (level - 1)


static func is_manned(kind: String) -> bool:
	var traits: Dictionary = ELEMENTS.get(kind, NO_TRAITS)
	var manned: bool = traits.get("manned", false)
	return manned


static func has_tag(kind: String, tag: String) -> bool:
	var traits: Dictionary = ELEMENTS.get(kind, NO_TRAITS)
	var tags: Array = traits.get("tags", [])
	return tags.has(tag)


static func comfort_milestone(index: int) -> int:
	if index < COMFORT_MILESTONES.size():
		return COMFORT_MILESTONES[index]
	var threshold: int = COMFORT_MILESTONES.back()
	var gap := COMFORT_MILESTONE_NEXT_GAP
	for _step in range(index - COMFORT_MILESTONES.size() + 1):
		threshold += gap
		gap += COMFORT_MILESTONE_GAP_GROWTH
	return threshold
