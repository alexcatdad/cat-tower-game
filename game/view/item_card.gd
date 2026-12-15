class_name ItemCard
extends RefCounted
## Plain descriptions of shop and storage items, built from the same definitions the sim runs on,
## so the cards never drift from the rules. Descriptive only: what an item is and does.

const EconomyData = preload("res://definitions/economy.gd")
const CombatData = preload("res://definitions/combat.gd")
const Session = preload("res://game/session.gd")
const RunState = preload("res://sim/state/run_state.gd")
const Modifiers = preload("res://sim/modifiers.gd")

## What a held consumable does, in a few words beside its button (the full text is the hint).
const USE_NOTE := {
	"power": "weapons hit harder",
	"slow": "enemies walk slower",
	"comfort": "refills Nap comfort",
	"salmon_nigiri": "weapons reach flyers and burrowers",
	"tuna_maki": "traps hold, slowing tiles stronger",
	"tamago": "less comfort drained at the Nap Spot",
	"ebi_nigiri": "shield walls give no cover",
	"unagi_roll": "mice cannot sprint",
	"catnip_scent": "smart enemies steer around lures",
	"laser_pointer": "Chonkinator chases a dot",
	"platform": "adds one buildable tile",
}

## What each consumable does, in plain words, with the numbers the rules use.
const CONSUMABLE_TEXT := {
	"power": "+%d damage per stack, up to %d stacks. Use again to refresh them all.",
	"slow": "Visitors walk at %d%% speed. The main bosses ignore it.",
	"comfort": "Restores the Nap Spot's comfort to full.",
	"salmon_nigiri": "Every weapon can hit burrowed and flying enemies.",
	"tuna_maki": "Enemies cannot disarm traps and slowing tiles slow them more.",
	"tamago": "Enemies settled on the Nap Spot drain less comfort and pickpockets steal nothing.",
	"ebi_nigiri": "Shield walls give no protection and split dust motes start with half stamina.",
	"unagi_roll": "Mice cannot sprint, and climbers take longer to cross walls.",
	"catnip_scent": "Smart-route enemies treat wrappers and lures as costly and steer around them.",
	"laser_pointer": "Chonkinator chases the dot for %d game seconds. Use it when he’s in range.",
	"platform": "Builds one new tile on the floor, which structures can then be placed on.",
}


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
	if CONSUMABLE_TEXT.has(kind):
		var text: String = CONSUMABLE_TEXT[kind]
		if kind == "power":
			text = text % [CombatData.POWER_EXTRA_DAMAGE, EconomyData.CONSUMABLES.power.max_stacks]
		elif kind == "slow":
			text = text % CombatData.SLOW_SPEED_PERCENT
		elif kind == "laser_pointer":
			text = text % _seconds(CombatData.LASER_CHASE_TICKS)
		if EconomyData.BUFF_DURATION.has(kind):
			var ticks: int = EconomyData.BUFF_DURATION[kind]
			text += " Lasts %d game seconds." % _seconds(ticks)
		return "%s\n%s" % [kind.replace("_", " ").capitalize(), text]
	var traits: Dictionary = EconomyData.ELEMENTS.get(kind, {})
	var name: String = traits.get("label", kind)
	var lines: Array[String] = [name.capitalize()]
	var weapon: Dictionary = CombatData.WEAPONS.get(kind, {})
	if not weapon.is_empty():
		lines.append(
			(
				"Weapon: reaches %d tiles, %d damage every %d ticks, %d%% accuracy."
				% [
					weapon.range_tiles,
					weapon.damage,
					weapon.interval_ticks,
					weapon.accuracy_percent
				]
			)
		)
		if weapon.get("hits_flying", false):
			lines.append("Can hit flying enemies.")
		if traits.get("manned", false):
			lines.append("Needs a kitten to man it.")
	var station: Dictionary = traits.get("station", {})
	if not station.is_empty():
		var output: String = station.get("output", "")
		if station.get("ward", false):
			lines.append("Station: kittens injured on this floor recover here.")
		elif not output.is_empty():
			lines.append(
				"Station: makes %s every %d ticks." % [output.replace("_", " "), station.interval]
			)
		else:
			lines.append("Station: trains kittens.")
	if traits.has("on_enter"):
		var hit: Dictionary = traits.on_enter[0]
		lines.append(_trap_line(hit))
	elif traits.has("route_cost"):
		lines.append("Trap: slows enemies that cross it. They steer around it when they can.")
	if traits.get("blocks_path", false):
		lines.append("Blocks the path. Enemies must walk around it.")
	if lines.size() == 1:
		lines.append("Placed on a free tile of the floor.")
	return "\n".join(lines)


## What a trap's on-enter effect does to an enemy that steps on it, from the effect's own fields.
static func _trap_line(hit: Dictionary) -> String:
	var effect: String = hit.get("effect", "")
	var ticks: int = hit.get("ticks", 0)
	var recharge: int = hit.get("recharge", 0)
	var tail := " They steer around it when they can."
	match effect:
		"damage_area":
			var base: int = hit.get("base", 0)
			var radius: int = hit.get("radius", 0)
			return (
				(
					(
						"Trap: hurts enemies that step on it (%d damage to everything within "
						+ "%d tile, recharging every %d ticks)."
					)
					% [base, radius, recharge]
				)
				+ tail
			)
		"distract":
			var delay: int = hit.get("per_level", 0)
			return (
				(
					"Trap: holds an enemy that steps on it for %d ticks, recharging every %d ticks."
					% [delay, recharge]
				)
				+ tail
			)
		"fling":
			var tiles: int = hit.get("tiles", 0)
			return (
				(
					"Throws a ground visitor back %d tiles. Each paw can catch each visitor once."
					% tiles
				)
				+ tail
			)
		"scare":
			return "Trap: makes an enemy that steps on it walk back for %d ticks." % ticks + tail
		"scratch":
			var damage: int = hit.get("damage", 0)
			return (
				(
					"Trap: stops an enemy for %d ticks and scratches it for %d damage."
					% [ticks, damage]
				)
				+ tail
			)
		"stun_area":
			var area: int = hit.get("radius", 0)
			return (
				(
					"Trap: when a ground enemy steps on it, everything within %d tile stops for %d ticks."
					% [area, ticks]
				)
				+ tail
			)
	return "Trap: does something to enemies that step on it." + tail
