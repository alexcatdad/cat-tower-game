extends RefCounted

## Encounter actors: the bosses and challenges a ruleset places on waves next to (or instead
## of) the regular schedule. Rulesets name them in their encounters (see rulesets.gd), and a
## ruleset entry may override any top-level field here, as {"actor": id, field: value}.
##
## Every actor names the module that runs it (sim/actors/<module>.gd). Modules hold the
## behaviour; everything tunable lives here. Fields every actor may have:
##   module: the behaviour, a file name in sim/actors/.
##   body: the enemy kind of an actor weapons can hit, with stamina as its starting stamina.
##     Its events and state carry that kind, so it must be unique among actors. Actors without
##     a body act through regular enemies (see champion).
##   preview: the fields the wave preview shows for it.
##   immune_consumables: consumables that cannot be used while it is in the wave
##     (error boss_immune_to_<kind>), because it ignores what they change.
##   distracted_by: consumables with a distract_boss effect (definitions/economy.gd) that draw
##     its body away while it is on the board (only climb supports it). It then stops for the
##     effect's ticks, announced as distraction_started_event (id, ticks, stamina lost, hp) and,
##     when it is over or the body is exhausted, distraction_ended_event (id).
##   milestone_event: announced when a wave it was in leads to a floor choice.
##   command_errors: the player commands it accepts (routed to its module), each with the error
##     a command gets when the actor cannot take it now.
##   events: the event codes only this actor emits, each with its fields in order (the shared
##     ones, such as enemy_spawned and boss_stage, are in sim/event.gd). Every event an actor
##     names below must be declared here or there.
##   reward_specialist: the boss specialist (SPECIALISTS in economy.gd) that beating it
##     recruits, in rulesets with boss_specialists. A beaten climb or stages actor is one whose
##     wave did not fail; a champion is beaten when its challenge is won. On the final wave it
##     replaces the generic final specialist.
##
## climb (Chonkinator): climbs every floor in turn along a seeded route (bottom-up; where the
##   ruleset is descending he fights on the newest floor only), spending floor_ticks
##   ticks on each; its position is a function of the ticks elapsed, so speed effects do not
##   apply to it. It collides with each structure on its route once (contact), passes the
##   floor's seeded attachment slot after floor_ticks / slot_contact_divisor ticks, and once it
##   reaches the top floor's Nap Spot it occupies it (occupy_events): every nap.interval ticks
##   it loses nap.drain stamina and, while it has stamina left, drains as much comfort.
##   While a distraction (distracted_by) holds, its climb clock stands still: it neither moves,
##   collides nor naps, and weapons keep firing at it.
##   contact: a structure costs it resistance[kind] (default_resistance otherwise) plus
##   per_level per level above one; structures that resist less than load are destroyed.
## stages (Vacuum): a stage machine on the top floor. Each stage runs for ticks (0: until
##   something ends it) and then moves to next, provided comfort is left. effects run every
##   tick of the stage: approach walks the body along its route over the stage, and
##   drain_comfort drains amount comfort every `every` ticks (with stops_at_zero_stamina it
##   stops from the tick after the body's stamina reaches 0). A stage with after_fire decides
##   its exit after weapons fired, going to when_exhausted once the body has no stamina left.
##   Two effects act once when their stage begins instead of every tick. noise (stat, op, value,
##   optionally scope: a modifier as in sim/modifiers.gd, default scope global) holds a modifier
##   on every shot for the whole stage and removes it as the stage ends; the stage needs ticks.
##   It announces start_event (percent: how much value changes the stat by) and end_event. Only
##   shots fired while it holds feel it, so a weapon that fires on the stage's last tick also
##   waits longer afterwards. suck_trap (range) removes the nearest element on the actor's floor
##   within range tiles (Manhattan, from the body's cell; ties go to the lowest element id)
##   whose kind has the vacuum_suckable trait (definitions/economy.gd: an unmanned trap or
##   structure, never a weapon or station), exactly as a boss destroys a structure
##   (Economy.destroy): no refund, its cell is free again. It announces event (id, kind, cell,
##   floor) and does nothing when none is in range. Neither effect needs fast-forward support:
##   a Vacuum wave is never quiet.
##   An untargetable stage cannot be fired at. commands maps a player command to the stage it
##   moves to; outside such a stage the command fails with command_errors[command]. A stage
##   with defeated ends the actor. Entering a stage announces stage_event_prefix + its name
##   and boss_stage; losing the last stamina outside an after_fire stage announces
##   depleted_event. A finishing hit on the tick comfort runs out still wins.
## champion (Great Dustball, Squirrel Kingpin, Moth Queen, Roomba): an optional boss challenge. It
##   adds one regular enemy of kind enemy to the wave schedule at spawn_tick from the main entrance.
##   If it or one of its own split fragments leaks, the challenge is lost (lost_event); a wave
##   that ends otherwise pays reward_fish (reward_event). Players opt in through the ruleset's
##   challenges, with {"op": "challenge", "boss": <actor id>} or the actor's own challenge_op;
##   accepting announces challenge_event, and a refused challenge fails with
##   challenge_errors.unavailable, or challenge_errors.taken once it was accepted before.
##   save_key: the run state key the challenge's state is saved under (the Great Dustball's
##     records keep "dustball"); without one it is saved under challenges, by actor id.
##   preview: the fields its optional_boss preview shows, such as its mechanics code.
##   escort: count enemies of kind that spawn right after it from the same entrance. They are
##     regular enemies: they do not decide the challenge.
##   hatch: while it is on the board, every `every` ticks after spawn_tick it hatches one
##     enemy of kind where it is, on its path (hatch_event). Hatching stops once it is
##     repelled or leaks. Hatched enemies do not decide the challenge either.
##   ram: while it is on the board, on the tick it spawns and every `every` ticks after, it
##     rams the production station on the lowest floor that still has one: that station is
##     destroyed for good, like Chonkinator's structural destruction (its crew is displaced
##     unhurt), and ram_event announces it (id, kind, floor, floor_number, cell). Nothing
##     happens when no station is left.

const CombatData = preload("res://definitions/combat.gd")

const MODULES := ["climb", "stages", "champion"]
const STAGE_EFFECTS := {
	"approach": [], "drain_comfort": ["every", "amount"], "noise": ["value"], "suck_trap": ["range"]
}
## The event fields of the stage effects that announce something.
const STAGE_EFFECT_EVENTS := {"noise": ["start_event", "end_event"], "suck_trap": ["event"]}

const ACTORS := {
	"chonkinator":
	{
		"module": "climb",
		"body": "boss",
		"stamina": CombatData.BOSS_STAMINA,
		"preview": {"boss": "Chonkinator", "mechanics": "boss_mechanics"},
		"floor_ticks": CombatData.BOSS_STAGE_TICKS,
		"slot_contact_divisor": 3,
		"occupy_stage": "occupying",
		"occupy_events": ["boss_occupies"],
		"nap": {"interval": CombatData.NAP_INTERVAL, "drain": CombatData.NAP_DRAIN},
		"contact":
		{
			"resistance": CombatData.RESISTANCE,
			"default_resistance": 5,
			"per_level": 3,
			"load": CombatData.BOSS_LOAD,
		},
		"exhausted_events": ["boss_exhausted"],
		"immune_consumables": ["slow"],
		"distracted_by": ["laser_pointer"],
		"distraction_started_event": "laser_chase_started",
		"distraction_ended_event": "laser_chase_ended",
		"milestone_event": "chonkinator_milestone",
		"reward_specialist": "heavyweight",
		"events":
		{
			"chonkinator_milestone": [],
			"boss_occupies": [],
			"boss_exhausted": [],
			"laser_chase_started": ["id", "ticks", "stamina", "hp"],
			"laser_chase_ended": ["id"]
		},
	},
	"vacuum":
	{
		"module": "stages",
		"body": "vacuum",
		"stamina": CombatData.VACUUM_STAMINA,
		"preview": {"boss": "Vacuum", "mechanics": "vacuum_mechanics"},
		"stage_event_prefix": "vacuum_",
		"depleted_event": "vacuum_stamina_depleted",
		"stages":
		[
			{
				"name": "approach",
				"ticks": CombatData.VACUUM_APPROACH_TICKS,
				"effects": [{"effect": "approach"}],
				"next": "charging"
			},
			{
				"name": "charging",
				"ticks": CombatData.VACUUM_CHARGE_TICKS,
				"next": "suction",
				"effects":
				[
					{
						"effect": "noise",
						"stat": "interval",
						"op": "mul_percent",
						"value": CombatData.VACUUM_NOISE_INTERVAL_PERCENT,
						"start_event": "vacuum_noise_started",
						"end_event": "vacuum_noise_ended"
					}
				]
			},
			{
				"name": "suction",
				"ticks": CombatData.VACUUM_SUCTION_TICKS,
				"next": "recovering",
				"effects":
				[
					{
						"effect": "suck_trap",
						"range": CombatData.VACUUM_SUCTION_RANGE,
						"event": "vacuum_trap_sucked"
					},
					{
						"effect": "drain_comfort",
						"stops_at_zero_stamina": true,
						"every": CombatData.VACUUM_SUCTION_INTERVAL,
						"amount": CombatData.VACUUM_SUCTION_DRAIN
					}
				]
			},
			{
				"name": "recovering",
				"ticks": CombatData.VACUUM_RECOVERY_TICKS,
				"next": "charging",
				"after_fire": true,
				"when_exhausted": "cord_exposed"
			},
			{
				"name": "cord_exposed",
				"ticks": 0,
				"untargetable": true,
				"commands": {"unplug": "unplugged"},
				"effects":
				[
					{
						"effect": "drain_comfort",
						"every": CombatData.VACUUM_CORD_DRAIN_INTERVAL,
						"amount": 1
					}
				]
			},
			{"name": "unplugged", "ticks": 0, "untargetable": true, "defeated": true},
		],
		"command_errors": {"unplug": "cord_not_exposed"},
		"reward_specialist": "cord_cutter",
		"immune_consumables": ["slow"],
		"events":
		{
			"vacuum_approach": [],
			"vacuum_charging": [],
			"vacuum_suction": [],
			"vacuum_recovering": [],
			"vacuum_cord_exposed": [],
			"vacuum_unplugged": [],
			"vacuum_stamina_depleted": [],
			"vacuum_noise_started": ["percent"],
			"vacuum_noise_ended": [],
			"vacuum_trap_sucked": ["id", "kind", "cell", "floor"],
		},
	},
	"great_dustball":
	{
		"module": "champion",
		"enemy": "great_dustball",
		"spawn_tick": CombatData.DUSTBALL_SPAWN_TICK,
		"reward_fish": CombatData.DUSTBALL_REWARD_FISH,
		"lost_event": "dustball_escaped",
		"reward_event": "dustball_reward",
		"reward_specialist": "dust_buster",
		"challenge_op": "challenge_dustball",
		"challenge_event": "dustball_challenged",
		"challenge_errors":
		{"unavailable": "dustball_unavailable", "taken": "dustball_already_challenged"},
		"save_key": "dustball",
		"preview": {"mechanics": "great_dustball_mechanics"},
		"events": {"dustball_escaped": ["id"], "dustball_reward": ["fish"]},
	},
	"squirrel_kingpin":
	{
		"module": "champion",
		"enemy": "squirrel_kingpin",
		"spawn_tick": CombatData.KINGPIN_SPAWN_TICK,
		"reward_fish": CombatData.KINGPIN_REWARD_FISH,
		"escort": {"kind": "squirrel", "count": CombatData.KINGPIN_ESCORTS},
		"lost_event": "kingpin_escaped",
		"reward_event": "kingpin_reward",
		"challenge_event": "kingpin_challenged",
		"challenge_errors":
		{"unavailable": "kingpin_unavailable", "taken": "kingpin_already_challenged"},
		"preview": {"mechanics": "squirrel_kingpin_mechanics"},
		"events":
		{"kingpin_challenged": ["wave"], "kingpin_escaped": ["id"], "kingpin_reward": ["fish"]},
	},
	"roomba":
	{
		"module": "champion",
		"enemy": "roomba",
		"spawn_tick": CombatData.ROOMBA_SPAWN_TICK,
		"reward_fish": CombatData.ROOMBA_REWARD_FISH,
		"ram": {"every": CombatData.ROOMBA_RAM_TICKS},
		"ram_event": "roomba_rammed",
		"lost_event": "roomba_escaped",
		"reward_event": "roomba_reward",
		"challenge_event": "roomba_challenged",
		"challenge_errors":
		{"unavailable": "roomba_unavailable", "taken": "roomba_already_challenged"},
		"preview": {"mechanics": "roomba_mechanics"},
		"events":
		{
			"roomba_challenged": ["wave"],
			"roomba_rammed": ["id", "kind", "floor", "floor_number", "cell"],
			"roomba_escaped": ["id"],
			"roomba_reward": ["fish"],
		},
	},
	"moth_queen":
	{
		"module": "champion",
		"enemy": "moth_queen",
		"spawn_tick": CombatData.MOTH_QUEEN_SPAWN_TICK,
		"reward_fish": CombatData.MOTH_QUEEN_REWARD_FISH,
		"hatch": {"kind": "moth_hatchling", "every": CombatData.MOTH_QUEEN_HATCH_TICKS},
		"hatch_event": "moth_queen_hatched",
		"lost_event": "moth_queen_escaped",
		"reward_event": "moth_queen_reward",
		"challenge_event": "moth_queen_challenged",
		"challenge_errors":
		{"unavailable": "moth_queen_unavailable", "taken": "moth_queen_already_challenged"},
		"preview": {"mechanics": "moth_queen_mechanics"},
		"events":
		{
			"moth_queen_challenged": ["wave"],
			"moth_queen_hatched": ["count", "id"],
			"moth_queen_escaped": ["id"],
			"moth_queen_reward": ["fish"],
		},
	},
}


## What the wave preview says beforehand about an actor's stages, as capability codes read
## from its definition so the preview cannot drift from the stages: how the stages repeat
## and drain comfort (stage_cycle), noise, trap suction, the stage that takes a player command
## (the Vacuum's exposed cord) and the consumables it ignores. Actors without stages have none.
static func capabilities(actor_id: String) -> Array[String]:
	var codes: Array[String] = []
	var actor: Dictionary = ACTORS.get(actor_id, {})
	var stages: Array = actor.get("stages", [])
	if stages.is_empty():
		return codes
	var effects := _stage_effects(actor)
	if effects.has("drain_comfort"):
		codes.append("stage_cycle")
	if effects.has("noise"):
		codes.append("stage_noise")
	if effects.has("suck_trap"):
		codes.append("stage_suck_trap")
	if not _command_stage(actor).is_empty():
		codes.append("stage_command")
	var immune: Array = actor.get("immune_consumables", [])
	if not immune.is_empty():
		codes.append("stage_immune")
	return codes


## The numbers an actor capability's copy names, from the actor's definition.
static func capability_fields(actor_id: String, code: String) -> Dictionary:
	var actor: Dictionary = ACTORS.get(actor_id, {})
	var effects := _stage_effects(actor)
	var fields := {}
	match code:
		"stage_cycle":
			var stages: Array = actor.stages
			for stage: Dictionary in stages:
				if stage.get("ticks", 0) > 0:
					fields[str(stage.name) + "_ticks"] = stage.ticks
			var drains: Array = effects.drain_comfort
			var drain: Dictionary = drains[0]
			fields.amount = drain.amount
			fields.every = drain.every
		"stage_noise":
			var noises: Array = effects.noise
			var noise: Dictionary = noises[0]
			fields.percent = noise.value - 100
			fields.ticks = noise.ticks
		"stage_suck_trap":
			var sucks: Array = effects.suck_trap
			var suck: Dictionary = sucks[0]
			fields.range = suck.range
		"stage_command":
			var stage := _command_stage(actor)
			var commands: Dictionary = stage.commands
			fields.command = commands.keys()[0]
			for effect: Dictionary in stage.get("effects", []):
				if effect.effect == "drain_comfort":
					fields.amount = effect.amount
					fields.every = effect.every
		"stage_immune":
			fields.consumables = actor.immune_consumables
	return fields


## The effects of an actor's timed stages by effect name, each row with the ticks of its stage.
static func _stage_effects(actor: Dictionary) -> Dictionary:
	var found := {}
	var stages: Array = actor.get("stages", [])
	for stage: Dictionary in stages:
		if stage.has("commands"):
			continue
		for effect: Dictionary in stage.get("effects", []):
			var row: Dictionary = effect.duplicate()
			row.ticks = stage.get("ticks", 0)
			var rows: Array = found.get(effect.effect, [])
			rows.append(row)
			found[effect.effect] = rows
	return found


## The stage that takes a player command, or an empty one.
static func _command_stage(actor: Dictionary) -> Dictionary:
	var stages: Array = actor.get("stages", [])
	for stage: Dictionary in stages:
		if stage.has("commands"):
			return stage
	return {}
