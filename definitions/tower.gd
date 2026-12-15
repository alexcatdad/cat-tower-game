extends RefCounted

## Tower-wide tuning: comfort, the Conclave shop, floor choices and floor generation.

# Comfort a tower starts with, returns to after a floor and refills to with a comfort
# consumable; also its ceiling.
const MAX_COMFORT := 100
# Comfort levels, as percents of MAX_COMFORT, that warn the player during a wave (comfort_low)
# when comfort falls to or below them, naming the comfort consumable.
const COMFORT_WARNING_PERCENTS := [40, 20]
# Waves fought on each floor; after the last a new floor is chosen.
const WAVES_PER_FLOOR := 5
# Offers in each shop refresh: the first from the first_offer pool, the rest from the catalog.
const SHOP_OFFERS := 4
# Layouts offered after each fifth wave.
const FLOOR_CHOICES := 3
# Floor generation. A floor at level L is width + L + a draw in 0..width_jitter tiles wide
# and height + L + a draw in 0..height_jitter tall. It gains a north flank entrance from
# level flank_levels[0] and a south one from flank_levels[1], and has L + slots exterior slots.
const FLOOR := {
	"width": 9,
	"width_jitter": 2,
	"height": 5,
	"height_jitter": 2,
	"flank_levels": [2, 3],
	"slots": 3,
}

# Floor traits (rulesets with floor_traits). Each floor offered after the first rolls one, or
# none, and keeps it for the rest of the run; it applies while that floor is the battlefield.
# FLOOR_TRAIT_NONE_WEIGHT is the weight of "no trait" against each trait's weight (5 of 15
# is about a third of the choices). The three choices of one floor never repeat a trait.
#   effects: modifiers on the floor (floor scope), see sim/modifiers.gd. A "crew": "rookie"
#     effect applies only to shots of crews below veteran experience.
#   kill_fish: fish each repelled mob adds to the wave's pay.
#   wall_fish: extra fish a placed wall costs on the floor.
# injury_chance is a modifier stat: the percent chance a mob's injury roll succeeds.
const FLOOR_TRAIT_NONE_WEIGHT := 5
const FLOOR_TRAITS := {
	"cozy":
	{"weight": 2, "effects": [{"stat": "accuracy", "op": "add", "value": 5, "scope": "floor"}]},
	"drafty":
	{
		"weight": 2,
		"effects": [{"stat": "speed", "op": "mul_percent", "value": 110, "scope": "floor"}],
		"kill_fish": 1,
	},
	"cluttered":
	{
		"weight": 2,
		"effects": [{"stat": "tile_speed", "op": "mul_percent", "value": 75, "scope": "floor"}],
		"wall_fish": 1,
	},
	"sunny":
	{
		"weight": 2,
		"effects":
		[{"stat": "damage", "op": "add", "value": 2, "scope": "floor", "crew": "rookie"}],
	},
	"quiet":
	{
		"weight": 2,
		"effects": [{"stat": "injury_chance", "op": "mul_percent", "value": 50, "scope": "floor"}],
	},
}
