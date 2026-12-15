extends RefCounted
## The modifier pipeline: its application order, the timed modifiers' state, and that the
## stats it resolves are exactly the inline formulas it replaced.

const Combat = preload("res://sim/combat.gd")
const Modifiers = preload("res://sim/modifiers.gd")
const ModifierState = preload("res://sim/state/modifier_state.gd")
const RunState = preload("res://sim/state/run_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const KittenState = preload("res://sim/state/kitten_state.gd")
const Data = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Economy = preload("res://sim/economy.gd")
const Board = preload("res://sim/board.gd")
const Event = preload("res://sim/event.gd")


static func _expect(errors: Array, condition: bool, message: String) -> void:
	if not condition:
		errors.append("Modifiers: " + message)


static func run() -> Array:
	var errors: Array = []
	_order(errors)
	_timed(errors)
	_weapon_formula(errors)
	_speed_formula(errors)
	_state(errors)
	_held(errors)
	return errors


## held() remembers its last answer, but never past a grant, a new tick or another list.
static func _held(errors: Array) -> void:
	var list: Array[ModifierState] = []
	_expect(errors, Modifiers.held(list, 0).is_empty(), "an empty list holds nothing")
	Modifiers.use_consumable(list, "tamago", 0)
	_expect(
		errors,
		Modifiers.held(list, 10).has("settle_drain") and not Modifiers.held(list, 10).has("speed"),
		"held must list the stats a running buff changes"
	)
	_expect(
		errors,
		Modifiers.held(list, EconomyData.BUFF_DURATION.tamago).is_empty(),
		"a spent buff holds nothing"
	)
	Modifiers.use_consumable(list, "tamago", EconomyData.BUFF_DURATION.tamago)
	_expect(
		errors,
		Modifiers.held(list, EconomyData.BUFF_DURATION.tamago).has("steals_fish"),
		"renewing a buff on the same tick must refresh held"
	)
	_expect(
		errors,
		(
			Modifiers.resolve_held("settle_drain", 2, list, 400) == 1
			and Modifiers.resolve_held("speed", 100, list, 400) == 100
		),
		"resolve_held must resolve the held stats and pass the others through"
	)


static func _order(errors: Array) -> void:
	var shared := Modifiers.derived("damage", "add", 1, "element", "trait")
	_expect(
		errors,
		(
			Modifiers.derived("interval", "add", 1, "element", "trait").stat == "interval"
			and Modifiers.derived("damage", "mul_percent", 1, "element", "trait").op == 2
			and Modifiers.derived("damage", "add", 1, "element", "trait") == shared
		),
		"derived modifiers of one source must differ by stat and op, and be shared otherwise"
	)
	var effects: Array[ModifierState] = [
		ModifierState.new("speed", "mul_percent", 300, "enemy", "sprint"),
		ModifierState.new("speed", "mul_percent", 50, "global", "slow"),
		ModifierState.new("speed", "set", 55, "enemy", "tile_speed"),
		ModifierState.new("damage", "add", 1000, "global", "other stat"),
	]
	# set, then multiply: global (50%) before enemy (300%), truncating at each step.
	_expect(
		errors,
		Modifiers.resolve("speed", 100, effects, 0) == 81,
		"set must come first and a global multiplier before an enemy one (55 -> 27 -> 81)"
	)
	effects.reverse()
	_expect(
		errors,
		Modifiers.resolve("speed", 100, effects, 0) == 81,
		"the order must not depend on gathering order"
	)
	var adds: Array[ModifierState] = [
		ModifierState.new("damage", "mul_percent", 50, "global", "half"),
		ModifierState.new("damage", "add", 4, "enemy", "b"),
		ModifierState.new("damage", "add", -20, "enemy", "a"),
	]
	# 10 - 20 clamps to 1, + 4 = 5, * 50% = 2.
	_expect(
		errors,
		Modifiers.resolve("damage", 10, adds, 0) == 2,
		(
			"adds must apply before multipliers, by source within a scope, "
			+ "clamping damage at 1 after every step"
		)
	)
	var timed: Array[ModifierState] = [ModifierState.new("damage", "add", 5, "global", "power", 10)]
	_expect(
		errors,
		(
			Modifiers.resolve("damage", 1, timed, 9) == 6
			and Modifiers.resolve("damage", 1, timed, 10) == 1
		),
		"a timed modifier must hold while the tick is below until_tick and end on it"
	)


static func _timed(errors: Array) -> void:
	var list: Array[ModifierState] = []
	_expect(
		errors,
		Modifiers.use_consumable(list, "slow", 100) == 100 + EconomyData.BUFF_DURATION.slow,
		"a first use must last its duration"
	)
	_expect(
		errors,
		Modifiers.use_consumable(list, "power", 150) == 150 + EconomyData.BUFF_DURATION.power,
		"another consumable starts its own modifier"
	)
	_expect(
		errors,
		list.map(func(m: ModifierState) -> String: return m.source) == ["power", "slow"],
		"global modifiers must keep consumable definition order, whatever order they were used in"
	)
	_expect(
		errors,
		Modifiers.use_consumable(list, "power", 200) == 150 + 2 * EconomyData.BUFF_DURATION.power,
		"using a running consumable again must extend it by its duration"
	)
	list[0].until_tick = 420
	list[1].until_tick = 420
	_expect(
		errors,
		Modifiers.ending(list, 420) == ["power", "slow"] and Modifiers.ending(list, 419).is_empty(),
		"buffs ending on the same tick must end in definition order"
	)
	var enemy := EnemyState.new(1, "mouse", 0, 5)
	Modifiers.grant(enemy.modifiers, EnemyState.distraction(30), "replace")
	Modifiers.grant(enemy.modifiers, EnemyState.distraction(12), "replace")
	_expect(
		errors,
		enemy.modifiers.size() == 1 and enemy.distracted_until() == 12,
		"a lure's hold must replace the one before it, not stack"
	)


## The inline damage, accuracy and interval formulas before the pipeline, checked against it
## for every weapon, level, crew, target, power buff and shield wall.
static func _weapon_formula(errors: Array) -> void:
	var s := RunState.new(1)
	var mismatches := 0
	for kind: String in Data.WEAPONS:
		var profile: Dictionary = Data.WEAPONS[kind]
		var profile_damage: int = profile.damage
		var profile_accuracy: int = profile.accuracy_percent
		var profile_interval: int = profile.interval_ticks
		for level in range(1, EconomyData.MAX_EQUIPMENT_LEVEL + 1):
			for xp: int in [0, EconomyData.VETERAN_XP]:
				var kitten := KittenState.new(0, xp)
				var veteran := xp >= EconomyData.VETERAN_XP
				for target_kind: String in Data.ENEMIES.keys() + ["boss", "vacuum"]:
					var target := EnemyState.new(0, target_kind, 0, 10)
					for power: bool in [false, true]:
						s.modifiers.clear()
						if power:
							Modifiers.use_consumable(s.modifiers, "power", 0)
						for reduction: int in [0, 30, 99]:
							# The base damage of each level, and small ones where the clamp at 1 matters.
							for base_damage: int in [
								profile_damage + Data.DAMAGE_PER_LEVEL * (level - 1), 1, 2, 3, 5
							]:
								var damage := base_damage
								if veteran:
									damage += Data.VETERAN_EXTRA_DAMAGE
								if not veteran:
									var armor: Dictionary = Data.enemy(target_kind).get(
										"armor", Data.NO_TRAITS
									)
									if not armor.is_empty():
										var rookie_penalty: int = armor.rookie_penalty
										damage = maxi(1, damage - rookie_penalty)
								if power:
									damage += Data.POWER_EXTRA_DAMAGE
								if reduction > 0:
									@warning_ignore("integer_division")
									damage = maxi(1, damage * (100 - reduction) / 100)
								var effects := Combat.weapon_modifiers(s, kitten, target, reduction)
								var base := base_damage
								if (
									Modifiers.resolve("damage", base, effects, 0) != damage
									or (
										Modifiers.resolve("accuracy", profile_accuracy, effects, 0)
										!= (
											profile_accuracy
											+ (Data.VETERAN_EXTRA_ACCURACY if veteran else 0)
										)
									)
									or (
										Modifiers.resolve("interval", profile_interval, effects, 0)
										!= (
											profile_interval
											+ (Data.VETERAN_EXTRA_INTERVAL if veteran else 0)
										)
									)
								):
									mismatches += 1
	_expect(
		errors,
		mismatches == 0,
		"%d weapon stat combinations differ from the inline formulas" % mismatches
	)


## The inline movement formula (tile speed, slow halving, sprint) against the pipeline.
static func _speed_formula(errors: Array) -> void:
	var traits: Dictionary = EconomyData.element("wrapper").tile_speed
	var mismatches := 0
	for level in range(0, EconomyData.MAX_EQUIPMENT_LEVEL + 1):
		for slowed: bool in [false, true]:
			for sprint: int in [0, 300, 150]:
				var speed := 100
				var effects: Array[ModifierState] = []
				if level > 0:
					var min_speed: int = traits.min
					var base_speed: int = traits.base
					var speed_per_level: int = traits.per_level
					speed = maxi(min_speed, base_speed + speed_per_level * (level - 1))
					effects.append(Modifiers.derived("speed", "set", speed, "enemy", "tile_speed"))
				if slowed:
					speed >>= 1
					effects.append(
						ModifierState.from_effect(
							EconomyData.CONSUMABLES.slow.effects[0], "slow", 10
						)
					)
				if sprint > 0:
					@warning_ignore("integer_division")
					speed = speed * sprint / 100
					effects.append(
						Modifiers.derived("speed", "mul_percent", sprint, "enemy", "sprint")
					)
				effects.reverse()
				if Modifiers.resolve("speed", 100, effects, 0) != speed:
					mismatches += 1
				effects.append(EnemyState.distraction(5))
				if (
					Modifiers.resolve("speed", 100, effects, 0) != 0
					or Modifiers.resolve("speed", 100, effects, 5) != speed
				):
					mismatches += 1
	_expect(
		errors,
		mismatches == 0,
		"%d speed combinations differ from the inline formula or the lure's hold" % mismatches
	)


## Timed modifiers keep the state dictionary layout saves always had.
static func _state(errors: Array) -> void:
	var s := RunState.new(7)
	s.floors.append(Board.generate(7, 1))
	Economy.init(s)
	s.phase = "COMBAT"
	s.tick = 40
	s.consumables.slow = 1
	s.consumables.power = 1
	Economy.command(s, {"op": "use", "kind": "slow"})
	Economy.command(s, {"op": "use", "kind": "power"})
	var d := s.to_dict()
	var saved_buffs: Dictionary = d.buffs
	var saves_as_buffs: bool = (
		(
			saved_buffs
			== {
				"power": 40 + EconomyData.BUFF_DURATION.power,
				"slow": 40 + EconomyData.BUFF_DURATION.slow,
				"salmon_nigiri": 0,
				"tuna_maki": 0,
				"tamago": 0,
				"ebi_nigiri": 0,
				"unagi_roll": 0,
				"catnip_scent": 0
			}
		)
		and saved_buffs.keys() == EconomyData.BUFF_DURATION.keys()
		and not d.has("modifiers")
	)
	_expect(
		errors,
		saves_as_buffs,
		"consumable modifiers must save as buffs, in definition order: %s" % [saved_buffs]
	)
	var copy := RunState.from_dict(d, s.ruleset)
	_expect(
		errors,
		copy.to_dict() == d and copy.modifiers.size() == 2,
		"timed modifiers must round-trip through the state dictionary"
	)
	var unused_buffs: bool = RunState.new(7).to_dict().buffs == {"power": 0, "slow": 0}
	_expect(errors, unused_buffs, "unused consumables must save as 0")
	var codes: Array = s.events.map(func(event: Event) -> String: return event.code)
	_expect(
		errors,
		codes == ["used", "buff_started", "used", "buff_started", "buff_stacked"],
		"using a timed consumable must announce its buff"
	)
	s.events.clear()
	s.comfort = 50
	s.consumables.comfort = 1
	_expect(
		errors,
		(
			Economy.command(s, {"op": "use", "kind": "comfort"}).is_empty()
			and s.comfort == 100
			and s.modifiers.size() == 2
			and s.events.size() == 1
			and s.events[0].code == "used"
		),
		"the comfort consumable must restore comfort at once, with no modifier or buff"
	)
	var enemy := EnemyState.new(3, "mouse", 0, 5)
	Modifiers.grant(enemy.modifiers, EnemyState.distraction(77), "replace")
	var saved := enemy.to_dict()
	var saves_hold: bool = (
		saved.get("distracted_until") == 77
		and not saved.has("modifiers")
		and EnemyState.from_dict(saved).to_dict() == saved
		and enemy.copy().distracted_until() == 77
	)
	_expect(errors, saves_hold, "a lure's hold must save as distracted_until and survive copies")
