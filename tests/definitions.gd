extends RefCounted

const Content = preload("res://definitions/content.gd")
const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Rulesets = preload("res://definitions/rulesets.gd")
const ActorData = preload("res://definitions/actors.gd")
const Ruleset = preload("res://sim/ruleset.gd")
const Run = preload("res://sim/run.gd")
const RunState = preload("res://sim/state/run_state.gd")


static func _expect(errors: Array, condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)


## One broken copy per check, so each must be reported on its own.
static func _test_validation(errors: Array) -> void:
	var problems := Content.validation_errors()
	_expect(
		errors,
		problems.is_empty(),
		"Definitions: the shipping definitions must validate: %s" % [problems]
	)
	var enemies: Dictionary = CombatData.ENEMIES.duplicate(true)
	enemies.raccoon.route = "teleport"
	var mouse: Dictionary = enemies.mouse
	mouse.erase("hp")
	enemies.great_dustball.on_death.split.kind = "ghost"
	# A new ability without capability copy would reach previews undescribed.
	enemies.beetle.ability = {"hover": {}}
	var elements: Dictionary = EconomyData.ELEMENTS.duplicate(true)
	elements.mine.on_enter[0].effect = "explode"
	elements.toy.station.output = "nothing"
	elements.cannon.tags = ["first_offer"]
	elements.kitchen.station.bonus[0].requires = "sushi_bar"
	elements.cardboard.station.bonus[0].rotation = ["scrap", "ghost"]
	var rulesets: Dictionary = Rulesets.RULESETS.duplicate(true)
	var v1_ruleset: Dictionary = rulesets[Rulesets.V1]
	var v1_roster: Array = v1_ruleset.roster
	v1_roster.append({"kind": "ghost", "from": 3})
	var standard_ruleset: Dictionary = rulesets[Rulesets.STANDARD]
	var standard_excludes: Array = standard_ruleset.catalog_excludes
	standard_excludes.append("moat")
	var endurance_ruleset: Dictionary = rulesets[Rulesets.ENDURANCE]
	endurance_ruleset.erase("grouped_raids")
	rulesets[Rulesets.LEGACY].starting_kit = {
		"fish": 1, "kittens": 1, "inventory": {}, "random_extra": ["sling"], "stations": ["cannon"]
	}
	var broken := Content.validation_errors(
		{"enemies": enemies, "elements": elements, "rulesets": rulesets}
	)
	for fragment: String in [
		"enemy raccoon: route",
		"enemy mouse: missing hp",
		"enemy great_dustball: on_death",
		"enemy beetle: capability ability_hover has no copy",
		"element mine: unknown on_enter effect",
		"element toy: unknown station output",
		"element cannon: first offers must be weapons",
		"weapon cannon: its element must carry the weapon tag",
		"element kitchen: station bonus requires unknown ruleset flag sushi_bar",
		"element cardboard: station bonus needs a positive every and a known output or rotation",
		"ruleset %s: roster" % Rulesets.V1,
		"ruleset %s: excludes unknown element moat" % Rulesets.STANDARD,
		"ruleset %s: grouped_raids" % Rulesets.ENDURANCE,
		"ruleset %s: starting station cannon is not a station" % Rulesets.LEGACY,
	]:
		_expect(
			errors,
			broken.any(func(problem: String) -> bool: return problem.begins_with(fragment)),
			"Definitions: validation must report '%s'" % fragment
		)
	var unpriced: Dictionary = EconomyData.ELEMENTS.duplicate(true)
	unpriced.erase("wall")
	_expect(
		errors,
		Content.validation_errors({"elements": unpriced}).has(
			"elements must list exactly the priced kinds, in PRICES order"
		),
		"Definitions: validation must catch an element without traits"
	)


## The laser pointer: a Toy Workshop bonus behind the laser_pointer flag, which only the legacy
## v0.1 rules leave off, and a distraction only Chonkinator's climb chases.
## The platform: a Cardboard Workshop bonus behind the platforms flag, which only the legacy
## v0.1 rules leave out. Its 5th-output bonus is a separate entry from the 4th-output relocate.
static func _test_platform(errors: Array) -> void:
	var bonus: Array = EconomyData.station("cardboard").bonus
	var serves_platform := false
	for entry: Dictionary in bonus:
		if entry.get("output") == EconomyData.PLATFORM:
			serves_platform = (
				entry.every == EconomyData.CARDBOARD_PLATFORM_EVERY
				and entry.get("requires") == "platforms"
			)
	_expect(
		errors,
		serves_platform and EconomyData.CONSUMABLES[EconomyData.PLATFORM].requires == "platforms",
		"Definitions: the Cardboard Workshop must serve the platform behind the platforms flag"
	)
	for rules_id: String in Rulesets.RULESETS:
		_expect(
			errors,
			Ruleset.resolve(rules_id).platforms == (rules_id != Rulesets.LEGACY),
			"Definitions: only the legacy v0.1 rules leave the platform out (%s)" % rules_id
		)


static func _test_laser_pointer(errors: Array) -> void:
	var toy: Dictionary = EconomyData.station("toy")
	var toy_bonus: Array = toy.bonus
	var laser_consumable: Dictionary = EconomyData.CONSUMABLES[EconomyData.LASER_POINTER]
	var serves_laser: bool = (
		toy_bonus.has(
			{
				"every": EconomyData.TOY_LASER_EVERY,
				"output": EconomyData.LASER_POINTER,
				"requires": "laser_pointer"
			}
		)
		and laser_consumable.requires == "laser_pointer"
	)
	_expect(
		errors,
		serves_laser,
		"Definitions: the Toy Workshop must serve the laser pointer behind the laser_pointer flag"
	)
	var effect: Dictionary = EconomyData.CONSUMABLES[EconomyData.LASER_POINTER].instant[0]
	var chases: bool = (
		effect.ticks == CombatData.LASER_CHASE_TICKS
		and effect.stamina == CombatData.LASER_CHASE_STAMINA
		and effect.no_target == "no_laser_target"
	)
	_expect(errors, chases, "Definitions: the laser pointer must use the chase constants")
	for rules_id: String in Rulesets.RULESETS:
		_expect(
			errors,
			Ruleset.resolve(rules_id).laser_pointer == (rules_id != Rulesets.LEGACY),
			"Definitions: only the legacy v0.1 rules leave the laser pointer out (%s)" % rules_id
		)
	var consumables: Dictionary = EconomyData.CONSUMABLES.duplicate(true)
	var broken_laser: Dictionary = consumables[EconomyData.LASER_POINTER]
	var broken_instant: Array = broken_laser.instant
	var broken_effect: Dictionary = broken_instant[0]
	broken_effect.erase("busy")
	var actors: Dictionary = ActorData.ACTORS.duplicate(true)
	actors.vacuum.distracted_by = [EconomyData.LASER_POINTER]
	actors.chonkinator.distracted_by = ["power"]
	var broken := Content.validation_errors({"consumables": consumables, "actors": actors})
	for fragment: String in [
		"consumable laser_pointer: distract_boss needs an error code busy",
		"actor vacuum: distracted_by names laser_pointer",
		"actor chonkinator: distracted_by names power",
	]:
		_expect(
			errors,
			broken.any(func(problem: String) -> bool: return problem.begins_with(fragment)),
			"Definitions: validation must report '%s' (%s)" % [fragment, broken]
		)


static func _test_rulesets(errors: Array) -> void:
	for rules_id: String in Rulesets.RULESETS:
		var ruleset := Ruleset.resolve(rules_id)
		_expect(
			errors,
			ruleset.id == rules_id and Ruleset.resolve(rules_id) == ruleset,
			"Rulesets: each rules id must resolve once to its own ruleset"
		)
		var game := Run.new(42, rules_id)
		_expect(
			errors,
			game.ruleset == ruleset and game.s.ruleset == ruleset,
			"Rulesets: a run and its state must read the ruleset of their rules id"
		)
		_expect(
			errors,
			Ruleset.infer(game.s.to_dict()) == ruleset,
			"Rulesets: a saved state's tags must identify its ruleset"
		)
		var copy := game.s.copy()
		_expect(
			errors,
			copy.ruleset == ruleset and copy.to_dict() == game.s.to_dict(),
			"Rulesets: copies must keep the ruleset"
		)
	_expect(
		errors,
		not Ruleset.is_known("cat-tower-v9") and Ruleset.is_known(Run.V1_RULES),
		"Rulesets: only defined rules ids are known"
	)
	_expect(
		errors,
		Ruleset.resolve("cat-tower-v9").final_wave == Ruleset.standard().final_wave,
		"Rulesets: an unknown id must keep the standard rules"
	)


## The first offer of every shop refresh comes from the first_offer pool, whatever the catalog
## order.
static func _test_first_offer(errors: Array) -> void:
	for rules_id: String in [Run.RULES, Run.ENDURANCE_RULES, Run.V1_RULES]:
		for seed_value in range(48):
			var game := Run.new(seed_value, rules_id)
			for _reroll in range(3):
				var first: String = game.s.shop[0]
				_expect(
					errors,
					EconomyData.has_tag(first, "first_offer") and CombatData.WEAPONS.has(first),
					(
						"Shop: the first offer must be a first_offer weapon (%s seed %d: %s)"
						% [rules_id, seed_value, first]
					)
				)
				_expect(
					errors,
					game.s.shop.count(first) == 1,
					"Shop: the guaranteed offer must not repeat"
				)
				game.s.fish = 100
				game.apply({"op": "reroll"})


## Every element id must be a backticked id in a `###` or `####` catalog heading, and that
## entry needs its Sprite, Animations and Prompt fields.
static func _test_visual_catalog(errors: Array) -> void:
	var file := FileAccess.open("res://docs/VISUAL_CATALOG.md", FileAccess.READ)
	if file == null:
		errors.append("Definitions: docs/VISUAL_CATALOG.md cannot be read")
		return
	var entries: Dictionary[String, String] = {}
	var heading := ""
	var body := ""
	for line: String in (file.get_as_text() + "\n### ").split("\n"):
		if line.begins_with("## ") or line.begins_with("###"):
			for id: String in _heading_ids(heading):
				entries[id] = body
			heading = line if line.begins_with("###") else ""
			body = ""
		else:
			body += line + "\n"
	var ids: Array[String] = []
	for table: Dictionary in [
		CombatData.ENEMIES,
		EconomyData.ELEMENTS,
		EconomyData.CONSUMABLES,
		EconomyData.SPECIALISTS,
		ActorData.ACTORS,
	]:
		for id: String in table:
			if not ids.has(id):
				ids.append(id)
	for id: String in ids:
		if not entries.has(id):
			errors.append(
				"Definitions: id `%s` is in no `###` heading of docs/VISUAL_CATALOG.md" % id
			)
			continue
		for field: String in ["**Sprite:**", "**Animations:**", "**Prompt:**"]:
			if not entries[id].contains(field):
				errors.append("Definitions: catalog entry for `%s` lacks %s" % [id, field])


static func _heading_ids(heading: String) -> Array[String]:
	var found: Array[String] = []
	var parts := heading.split("`")
	for i: int in range(1, parts.size(), 2):
		found.append(parts[i])
	return found


static func run() -> Array:
	var errors: Array = []
	_test_validation(errors)
	_test_rulesets(errors)
	_test_laser_pointer(errors)
	_test_platform(errors)
	_test_first_offer(errors)
	_test_visual_catalog(errors)
	return errors
