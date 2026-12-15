class_name ItemCard
extends RefCounted
## Plain descriptions of shop and storage items, built from the same definitions the sim runs on,
## so the cards never drift from the rules. Descriptive only: what an item is and does.

const EconomyData = preload("res://definitions/economy.gd")
const CombatData = preload("res://definitions/combat.gd")
const Session = preload("res://game/session.gd")
const RunState = preload("res://sim/state/run_state.gd")
const ActorData = preload("res://definitions/actors.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Encounter = preload("res://sim/encounter.gd")
const Modifiers = preload("res://sim/modifiers.gd")

## What a held consumable does, in a few words beside its button (the full text is the hint).
const USE_NOTE := {
	"power": "weapons hit harder",
	"slow": "enemies walk slower",
	"comfort": "refills Nap comfort",
	"salmon_nigiri": "lets cannons hit flyers and weapons hit burrowers",
	"tuna_maki": "traps hold, slowing tiles stronger",
	"tamago": "less comfort drained at the Nap Spot",
	"ebi_nigiri": "shield walls give no cover",
	"unagi_roll": "mice cannot sprint",
	"catnip_scent": "smart enemies steer around lures",
	"laser_pointer": "Chonkinator chases a dot",
	"platform": "adds one buildable tile",
}

const CONSUMABLE_TEXT := {
	"power": "+%d per hit. Stack up to %d Kitchen treats. Each use restarts the timer.",
	"slow": "Use while a crowd approaches. Enemies walk at %d%% speed. The main bosses ignore it.",
	"comfort": "Refills the Nap Spot’s comfort immediately. Save it until comfort drops.",
	"salmon_nigiri":
	"Every weapon can hit flyers and buried enemies in range. Use when they’re near your weapons.",
	"tuna_maki":
	(
		"Use when enemies threaten your traps. They can’t disarm them, and slowing "
		+ "tiles slow them more."
	),
	"tamago":
	(
		"Use against settlers or pickpockets. Settlers drain less Nap Spot comfort "
		+ "and pickpockets steal nothing."
	),
	"ebi_nigiri":
	(
		"Use against shield walls or splitting dust motes. Shield walls lose their "
		+ "cover and new motes start with half stamina."
	),
	"unagi_roll":
	"Use against mice or climbers. Mice can’t sprint and climbers take longer to cross walls.",
	"catnip_scent":
	(
		"Use before enemies that plan their routes arrive. They’re more likely to "
		+ "steer around wrappers and feather lures."
	),
	"laser_pointer": "Chonkinator chases the dot for %s. Use it when he’s in weapon range.",
	"platform": "Adds one buildable tile. Use it to make room for a weapon or trap.",
}

const STATION_PURPOSE := {
	"kitchen": "Makes Power treats",
	"cardboard": "Makes Scrap for upgrades",
	"toy": "Makes Mines",
	"academy": "Recruits kittens for weapons",
	"ranger": "Scouts upcoming waves",
	"infirmary": "Heals injured kittens on this floor",
}

const BUILDING_TIPS := {
	"kitchen": "Use the treats while weapons are firing. Some modes also produce sushi.",
	"cardboard": "Build it to fund upgrades. Also makes Relocate and, in some modes, Platforms.",
	"toy": "Use the mines on busy ground routes. Also makes Slow and, in some modes, other toys.",
	"academy": "Build it when weapons need more crew.",
	"ranger": "Build it for more detail about incoming enemies.",
	"infirmary": "Build it on a floor where crews keep getting hurt.",
}

const DEFENDER_TIPS := {
	"wall": "Reroutes ground enemies. Use it to send them past your defenses.",
	"wrapper": "Slows ground enemies crossing it. Put it where weapons can fire on them.",
	"bouncer": "A kitten holds and hurts ground enemies here. Use it on a busy path.",
	"bunker": "Reroutes ground enemies and protects nearby crews from injury.",
	"tunnel": "Pair two tunnels to lead ground enemies straight into a defended area.",
	"gate": "Open it to let enemies through or close it to reroute them.",
	"rug": "Pushes a ground enemy one tile in the arrow’s direction. Aim it toward your defenses.",
}


static func _duration(ticks: int) -> String:
	return (
		"%s s" % ("%.2f" % (float(ticks) / Session.TICKS_PER_SECOND)).rstrip("0").trim_suffix(".")
	)


static func _seconds(ticks: int) -> int:
	return ceili(float(ticks) / Session.TICKS_PER_SECOND)


## Timers follow simulation time, including a pause, speed change or restored run.
static func time_left(s: RunState, kind: String) -> String:
	var left := s.buff_until(kind) - s.tick
	if kind == EconomyData.LASER_POINTER and s.combat != null and s.combat.boss != null:
		left = s.combat.boss.chase_left
	if left <= 0:
		return ""
	var time := "%ds" % _seconds(left)
	if kind == "power" and s.ruleset.buff_stacking:
		var stacks := Modifiers.stacks_of(s.modifiers, kind, s.tick)
		return "×%d %s" % [stacks, time]
	return time


static func refresh_power(s: RunState) -> bool:
	var left := s.buff_until("power") - s.tick
	return s.consumables.get("power", 0) > 0 and left > 0 and left <= 3 * Session.TICKS_PER_SECOND


static func describe(kind: String) -> String:
	var name := kind.replace("_", " ").capitalize()
	if CONSUMABLE_TEXT.has(kind):
		var body: String = CONSUMABLE_TEXT[kind]
		if kind == "power":
			body = body % [CombatData.POWER_EXTRA_DAMAGE, EconomyData.CONSUMABLES.power.max_stacks]
		elif kind == "slow":
			body = body % CombatData.SLOW_SPEED_PERCENT
		elif kind == EconomyData.LASER_POINTER:
			body = body % _duration(CombatData.LASER_CHASE_TICKS)
		if EconomyData.BUFF_DURATION.has(kind):
			var ticks: int = EconomyData.BUFF_DURATION[kind]
			body += " Lasts %s of game time." % _duration(ticks)
		return "%s\n%s" % [name, body]
	var traits := EconomyData.element(kind)
	var label: String = traits.get("label", name)
	var description: String = DEFENDER_TIPS.get(kind, "Place on a free tile.")
	var weapon: Dictionary = CombatData.WEAPONS.get(kind, {})
	if not weapon.is_empty():
		var interval: int = weapon.interval_ticks
		var coverage := (
			"ground and flying enemies" if weapon.get("hits_flying", false) else "ground enemies"
		)
		description = (
			(
				"Needs a kitten. Fires at %s within %d tiles. %d damage per hit about every "
				+ "%s before crew bonuses."
			)
			% [coverage, weapon.range_tiles, weapon.damage, _duration(interval)]
		)
	elif STATION_PURPOSE.has(kind):
		var station := EconomyData.station(kind)
		description = STATION_PURPOSE[kind]
		if not station.get("ward", false):
			var interval: int = station.interval
			description += (
				" every %s of combat at level 1. Collect after the wave" % _duration(interval)
			)
		description += ". " + BUILDING_TIPS[kind]
	elif traits.has("on_enter") and not DEFENDER_TIPS.has(kind):
		var hit: Dictionary = traits.on_enter[0]
		description = _trap_line(hit)
	return "%s\n%s" % [label.capitalize(), description]


static func challenge(boss: String) -> String:
	var actor: Dictionary = ActorData.ACTORS.get(boss, {})
	var stakes := Encounter.stakes(actor)
	var tip := ""
	match boss:
		"great_dustball":
			tip = (
				"It splits when defeated. Stop every fragment. Put mines where the group "
				+ "will cross."
			)
		"squirrel_kingpin":
			tip = (
				(
					"The Kingpin steals up to %d fish at the Nap Spot, and his escort can steal "
					+ "fish too. Slow them under your weapons or use Tamago to stop the theft."
				)
				% stakes.steals_fish
			)
		"roomba":
			tip = (
				"It can destroy production buildings. Overlap weapon ranges near its path "
				+ "to stop it early."
			)
		"moth_queen":
			tip = (
				"She flies and hatches more moths. Use Slings or Yarn Ballistas, or time "
				+ "Salmon Nigiri for her arrival."
			)
	var offer := (
		"Adds this boss to the next wave. Win the challenge for %d extra fish." % stakes.reward_fish
	)
	if stakes.leak_comfort > 0:
		offer += " If the boss reaches the Nap Spot, lose %d comfort." % stakes.leak_comfort
	return offer + " " + tip


static func selected_note(element: ElementState, s: RunState) -> String:
	var kind := element.kind
	if STATION_PURPOSE.has(kind):
		var purpose: String = STATION_PURPOSE[kind]
		if element.due >= 0:
			return (
				"%s\nNext in %ds of combat • collect after wave"
				% [purpose, _seconds(maxi(0, element.due - s.tick))]
			)
		return purpose
	var weapon: Dictionary = CombatData.WEAPONS.get(kind, {})
	if not weapon.is_empty():
		var damage: int = weapon.damage + CombatData.DAMAGE_PER_LEVEL * (element.level - 1)
		var crew := " • needs a kitten" if element.kitten < 0 else ""
		return "%d base damage • %d tiles%s" % [damage, weapon.range_tiles, crew]
	if kind == "mine":
		var hit: Dictionary = EconomyData.element(kind).on_enter[0]
		var damage: int = hit.base + hit.per_level * element.level
		return "%d damage to nearby ground enemies" % damage
	if kind == "wrapper":
		return "Slows ground enemies that cross this tile"
	return ""


static func _trap_line(hit: Dictionary) -> String:
	var ticks: int = hit.get("ticks", 0)
	var recharge: int = hit.get("recharge", 0)
	var per_level: int = hit.get("per_level", 0)
	match hit.effect:
		"damage_area":
			var damage: int = hit.base + hit.per_level
			return (
				(
					"A ground enemy sets it off, blasting nearby ground enemies for %d damage "
					+ "(+%d per upgrade). Rearms in %s. Use it on a busy route."
				)
				% [damage, hit.per_level, _duration(recharge)]
			)
		"distract":
			return (
				(
					"Holds a ground enemy for %s per level. Rearms in %s. Put it where weapons "
					+ "can fire on the held enemy."
				)
				% [_duration(per_level), _duration(recharge)]
			)
		"fling":
			return (
				"Throws each ground enemy back up to %d tiles once. Rearms in %s at level 1."
				% [hit.tiles, _duration(recharge)]
			)
		"scare":
			return "Sends ground enemies back for %s. Put it on a busy route." % _duration(ticks)
		"scratch":
			return (
				"Stops a ground enemy for %s and deals %d damage. Put it where enemies walk."
				% [_duration(ticks), hit.damage]
			)
		"stun_area":
			return (
				"A ground enemy triggers it once per wave. Nearby ground enemies stop for %s."
				% _duration(ticks)
			)
		"chew":
			return (
				"Ground enemies take %s to chew through. Use it to buy time under your weapons."
				% _duration(ticks)
			)
	return "Triggers when a ground enemy steps on it."
