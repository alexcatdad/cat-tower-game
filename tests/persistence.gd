extends RefCounted

const Run = preload("res://sim/run.gd")
const Records = preload("res://game/records.gd")
const Content = preload("res://definitions/content.gd")
const Strategy = preload("res://tools/strategy.gd")
const Combat = preload("res://sim/combat.gd")

static var failures: Array = []


static func check(ok: Variant, message: String) -> void:
	if typeof(ok) != TYPE_BOOL or not ok:
		failures.append("Persistence: " + message)


static func run() -> Array:
	failures = []
	content_hash()
	lockstep(Run.RULES, 42, 600)
	lockstep(Run.V1_RULES, 42, 2_000)
	lockstep(Run.ENDURANCE_RULES, 7, 80)
	planning_edits()
	merged_steps()
	prestige_resets_journal()
	rejects_damaged_records()
	legacy_records()
	previous_rng_records()
	main_records()
	return failures


# Saves through a real file and JSON parse, the way the CLI does.
static func round_trip(game: Run) -> Run:
	return reload(game.record()).game


static func reload(record: Dictionary) -> Dictionary:
	return Records.decode(JSON.parse_string(JSON.stringify(record, "", false)))


# Strict structural equality: ints stay ints, and dictionaries keep key types and order.
static func same(a: Variant, b: Variant, path: String = "s") -> String:
	if typeof(a) != typeof(b):
		return "%s: %s != %s" % [path, type_string(typeof(a)), type_string(typeof(b))]
	match typeof(a):
		TYPE_DICTIONARY:
			var dict_a: Dictionary = a
			var dict_b: Dictionary = b
			var keys_a: Array = dict_a.keys()
			var keys_b: Array = dict_b.keys()
			if keys_a.size() != keys_b.size():
				return path + ": key count"
			for index in range(keys_a.size()):
				# Godot treats String and StringName keys as the same key; property syntax writes StringName.
				var key_a: Variant = keys_a[index]
				var key_b: Variant = keys_b[index]
				var same_key := not (
					not key_a is String and not key_a is StringName
					or typeof(key_b) not in [TYPE_STRING, TYPE_STRING_NAME]
				)
				if same_key:
					var name_a: String = key_a
					var name_b: String = key_b
					same_key = name_a == name_b
				if not same_key:
					return "%s: key order %s != %s" % [path, key_a, key_b]
				var nested := same(
					dict_a[keys_a[index]], dict_b[keys_b[index]], "%s.%s" % [path, keys_a[index]]
				)
				if not nested.is_empty():
					return nested
		TYPE_ARRAY:
			var list_a: Array = a
			var list_b: Array = b
			if list_a.size() != list_b.size():
				return path + ": length"
			for index in range(list_a.size()):
				var nested := same(list_a[index], list_b[index], "%s[%d]" % [path, index])
				if not nested.is_empty():
					return nested
		_:
			if a != b:
				return "%s: %s != %s" % [path, a, b]
	return ""


static func matches(live: Run, restored: Run, label: String) -> bool:
	return agrees(observe(live), restored, label)


## Everything a restored copy must reproduce, read from the live run once.
static func observe(live: Run, live_hash: String = "") -> Dictionary:
	return {
		"state": live.s.to_dict(),
		"hash": live_hash if live_hash else live.state_hash(),
		"inspect": live.inspect(),
		"debug": live.inspect(true),
		"actions": live.actions(),
		"record": live.record()
	}


static func agrees(seen: Dictionary, restored: Run, label: String) -> bool:
	if restored == null:
		check(false, label + ": the snapshot did not restore")
		return false
	var difference := same(seen.state, restored.s.to_dict())
	check(difference.is_empty(), "%s: restored state differs at %s" % [label, difference])
	check(restored.state_hash() == seen.hash, label + ": restored state hash differs")
	check(
		restored.inspect() == seen.inspect and restored.inspect(true) == seen.debug,
		label + ": restored inspection differs"
	)
	check(restored.actions() == seen.actions, label + ": restored actions differ")
	check(restored.record() == seen.record, label + ": a restored run must save the same record")
	return difference.is_empty()


static func content_hash() -> void:
	var digest := Content.content_hash()
	check(
		(
			digest.length() == 64
			and digest == JSON.stringify(Content.tables(), "", true).sha256_text()
		),
		"the content hash must be a SHA-256 of the canonical definitions"
	)
	check(
		(
			Content.tables().combat.ENEMIES.mouse.hp == 11
			and Content.tables().economy.PRICES.cannon == 7
		),
		"the content hash must cover the definitions constants"
	)
	check(Run.new(1).record().content_hash == digest, "records must carry the content hash")


# Saves and restores the live run at every phase change, after the first Conclave
# command of each kind on each floor count, and mid-wave (after the first 37-tick step
# of each wave), and compares the restored copy with the live run. The restored copy
# then plays the next FOLLOW commands beside the live run, so a restore that only
# diverges once it plays on shows up as a differing hash.
const FOLLOW := 1


static func lockstep(rules: String, seed_value: int, limit: int) -> void:
	var live := Run.new(seed_value, rules)
	var seen := observe(live)
	var seen_record: Dictionary = seen.record
	var shadow: Run = reload(seen_record).game
	if not agrees(seen, shadow, rules + " start"):
		return
	var following := FOLLOW
	var view: Dictionary = seen.inspect
	var phases := {}
	var restored_kinds := {}
	var mid_wave := {}
	for index in range(limit):
		if live.s.phase in ["VICTORY", "FAILURE"]:
			break
		var command := Strategy.next(view)
		var previous: String = live.s.phase
		var mid_combat := false
		if previous == "COMBAT" and index % 7 == 0:
			command = {"op": "step_ticks", "count": 37}
			# Restoring mid-wave replays the wave so far, so restore after the first one only.
			mid_combat = not mid_wave.has(live.s.wave)
			mid_wave[live.s.wave] = true
		var error := live.apply(command)
		check(error.is_empty(), "%s: strategy command %s rejected: %s" % [rules, command, error])
		if not error.is_empty():
			return
		var label := "%s wave %d %s after %s" % [rules, live.s.wave, live.s.phase, command.op]
		var live_hash := ""
		if shadow != null:
			check(
				shadow.apply(command) == error, "%s: restored copy rejected %s" % [rules, command]
			)
			live_hash = live.state_hash()
			if shadow.state_hash() != live_hash:
				check(false, label + ": restored copy diverged")
				return
			following -= 1
			if following == 0:
				shadow = null
		var kind := "%s %d" % [command.op, live.s.floors.size()]
		var first_of_kind: bool = live.s.phase == "CONCLAVE" and not restored_kinds.has(kind)
		if live.s.phase != previous or mid_combat or first_of_kind:
			phases[live.s.phase] = true
			restored_kinds[kind] = true
			seen = observe(live, live_hash)
			seen_record = seen.record
			shadow = reload(seen_record).game
			following = FOLLOW
			if not agrees(seen, shadow, label):
				return
			view = seen.inspect
		else:
			view = live.inspect()
	var expected := ["CONCLAVE", "COMBAT"]
	# Whether the scripted player wins is a balance question (tools/profiles/balance.json);
	# restoring at a victory is checked on a scenario finale in tests/run.gd prestige().
	if rules != Run.ENDURANCE_RULES:
		expected.append("FLOOR_CHOICE")
	for phase: String in expected:
		check(phases.has(phase), "%s: lockstep never restored at %s" % [rules, phase])
	if rules == Run.V1_RULES and live.s.phase == "VICTORY":
		check(live.apply({"op": "human_prestige"}).is_empty(), "V1 victory must allow prestige")
		matches(live, round_trip(live), "V1 after prestige")


## Edits share a checkpoint, never the caller's mutable copy of it.
static func planning_edits() -> void:
	var game := Run.new(1, Run.V1_RULES)
	var opening := game.record()
	var cell := game.s.floors[0].buildable[0]
	check(game.apply({"op": "place", "kind": "cannon", "cell": cell}) == "", "crew fixture")
	var post := game.s.floors[0].elements[-1]
	var kitten := post.kitten
	check(kitten >= 0, "a kitten crews the cannon")
	var before := game.record()
	before.snapshot.hash = "changed"
	before.snapshot.state.fish = -1
	for i in 64:
		var action := {"op": "assign", "id": post.id, "kitten": -1 if i % 2 == 0 else kitten}
		check(game.apply(action) == "", "crew edit %d" % i)
		var saved := game.record()
		check(saved.snapshot == opening.snapshot, "build edits keep the original snapshot")
		check(saved.hash == game.state_hash(), "each edit records its own state")
	check(game.preview == Combat.preview(game.s), "fresh and retained wave plans agree")
	matches(game, round_trip(game), "crew edits")
	game.apply({"op": "start_wave"})
	var combat := game.record()
	check(combat.snapshot.hash == combat.hash, "the wave boundary takes a new digest")
	matches(game, round_trip(game), "wave after crew edits")


static func merged_steps() -> void:
	var ticked := Run.new(42)
	var grouped := Run.new(42)
	for game: Run in [ticked, grouped]:
		game.apply({"op": "start_wave"})
	var restored_at_start: Run = round_trip(ticked)
	for _tick in range(150):
		ticked.apply({"op": "step_ticks", "count": 1})
	grouped.apply({"op": "step_ticks", "count": 150})
	check(
		(
			ticked.journal.size() == 1
			and ticked.journal[0].command == {"op": "step_ticks", "count": 150}
		),
		"contiguous one-tick steps must merge into one journal row"
	)
	check(
		ticked.journal == grouped.journal and ticked.record() == grouped.record(),
		"merging steps must record the same tail as one large step"
	)
	check(ticked.state_hash() == grouped.state_hash(), "tick grouping altered the outcome")
	# Records made before pause became a session concern hold pause rows; replay accepts them.
	ticked.apply({"op": "pause"}, true)
	ticked.apply({"op": "resume"}, true)
	ticked.apply({"op": "step_ticks", "count": 5})
	check(ticked.journal.size() == 4, "a legacy pause row must split merged steps")
	var restored: Run = round_trip(ticked)
	matches(ticked, restored, "merged mid-combat tail")
	# Replaying the merged tail on the wave snapshot must match unmerged play to the end of the wave.
	for game: Run in [ticked, grouped, restored, restored_at_start]:
		var wave: int = game.s.wave
		for _index in range(4_000):
			if game.s.wave != wave or game.s.phase != "COMBAT" and game.s.phase != "PAUSED":
				break
			if game.s.phase == "PAUSED":
				game.apply({"op": "resume"}, true)
			else:
				game.apply({"op": "step_ticks", "count": 3})
	check(
		(
			grouped.state_hash() == ticked.state_hash()
			and restored.state_hash() == ticked.state_hash()
			and restored_at_start.state_hash() == ticked.state_hash()
		),
		"merged steps and restored snapshots must settle the wave identically"
	)
	check(
		(
			ticked.journal.is_empty()
			and ticked.s.phase not in ["COMBAT", "PAUSED"]
			and ticked.record().snapshot.state.tick == ticked.s.tick
		),
		"resolving a wave must start a new snapshot"
	)
	# A merged row never exceeds the per-command limit, so the tail always replays.
	var long_run := Run.new(42)
	long_run._journal(0, {"op": "step_ticks", "count": Run.STEP_LIMIT - 1})
	long_run._journal(Run.STEP_LIMIT - 1, {"op": "step_ticks", "count": 2})
	check(
		long_run.journal.size() == 2 and long_run.journal[0].command.count == Run.STEP_LIMIT - 1,
		"merging must stop at the step limit"
	)


static func prestige_resets_journal() -> void:
	var game := Run.new(42, Run.V1_RULES)
	game.s.phase = "VICTORY"
	game.s.prestige_generation = 3
	game._rebase()
	game.apply({"op": "reserve", "index": 0})
	check(game.journal.size() == 0, "a rejected command must not reach the journal")
	game.journal.append({"at": 0, "command": {"op": "noop_for_test"}})
	check(
		game.apply({"op": "human_prestige"}).is_empty() and game.journal.is_empty(),
		"prestige must reset the journal"
	)
	var record := game.record()
	var tail: Array = record.commands
	check(
		(
			tail.is_empty()
			and record.snapshot.state.prestige_generation == 4
			and record.snapshot.state.tick == 0
			and record.seed == 42
		),
		"the prestige snapshot must hold the fresh generation and the original seed"
	)
	game.apply({"op": "start_wave"})
	game.apply({"op": "step_ticks", "count": 20})
	check(game.journal.size() == 1, "the next generation must journal only its own commands")
	matches(game, round_trip(game), "after prestige")


static func rejects_damaged_records() -> void:
	var game := Run.new(42, Run.V1_RULES)
	game.apply({"op": "start_wave"})
	game.apply({"op": "step_ticks", "count": 40})
	var good: Dictionary = JSON.parse_string(JSON.stringify(game.record(), "", false))
	check(Records.decode(good).game != null, "an intact record must load")
	var drop_snapshot_hash := func(r: Dictionary) -> void:
		var snapshot: Dictionary = r.snapshot
		snapshot.erase("hash")
	var add_pause_row := func(r: Dictionary) -> void:
		var rows: Array = r.commands
		rows.append({"at": 40, "command": {"op": "pause"}})
	var cases := {
		"a wrong final hash": func(r: Dictionary) -> void: r.hash = "0".repeat(64),
		"a missing hash": func(r: Dictionary) -> void: r.erase("hash"),
		"an edited snapshot": func(r: Dictionary) -> void: r.snapshot.state.fish += 1,
		"a missing snapshot hash": drop_snapshot_hash,
		"a missing snapshot": func(r: Dictionary) -> void: r.erase("snapshot"),
		"a fractional count": func(r: Dictionary) -> void: r.snapshot.state.fish = 22.5,
		"an unknown schema": func(r: Dictionary) -> void: r.schema_version = Run.SCHEMA_VERSION + 1,
		"a schema before snapshots": func(r: Dictionary) -> void: r.schema_version = 0,
		"a missing content hash": func(r: Dictionary) -> void: r.erase("content_hash"),
		"an unknown ruleset": func(r: Dictionary) -> void: r.rules = "cat-tower-v9",
		"a gap in the tail": func(r: Dictionary) -> void: r.commands[0].at = 3,
		"an extra command": add_pause_row,
	}
	for label: String in cases:
		var damaged: Dictionary = good.duplicate(true)
		var damage: Callable = cases[label]
		damage.call(damaged)
		var result := Records.decode(damaged)
		check(
			result.game == null and result.error == Records.INVALID,
			"a record with %s must be rejected" % label
		)
	check(
		(
			Records.decode(null).error == Records.INVALID
			and Records.decode([]).error == Records.INVALID
		),
		"a non-object record must be rejected"
	)
	content_mismatch(good, game)
	var slot := OS.get_temp_dir().path_join("cat-tower-persistence-%d.json" % OS.get_process_id())
	check(
		Records.write(slot, game.record()).is_empty() and Records.restore(slot) != null,
		"a written record must load from disk"
	)
	var file := FileAccess.open(slot, FileAccess.WRITE)
	file.store_string('{"schema_version":1,')
	file.close()
	check(Records.open(slot).error == Records.INVALID, "a truncated file must be rejected")
	DirAccess.remove_absolute(slot)
	check(Records.open(slot).error == Records.INVALID, "a missing file must be rejected")


# A record from other definitions loads under the current numbers, marked unverified.
static func content_mismatch(good: Dictionary, live: Run) -> void:
	var tuned: Dictionary = good.duplicate(true)
	tuned.content_hash = "f".repeat(64)
	tuned.hash = "0".repeat(64)  # Unverifiable under other definitions, so not checked.
	var loaded := Records.decode(tuned)
	var game: Run = loaded.game
	check(
		game != null and loaded.error == "" and loaded.warning == Records.CONTENT_MISMATCH,
		"a record from different definitions must load with a warning"
	)
	if game == null:
		return
	check(
		(
			not game.replay_verified
			and game.inspect().replay_verified == false
			and game.record().replay_verified == false
			and game.record().content_hash == Content.content_hash()
		),
		(
			"a record from different definitions must be marked unverified and resave under the "
			+ "current definitions"
		)
	)
	check(
		game.state_hash() == live.state_hash() and game.journal == live.journal,
		"unchanged numbers must replay the same tail"
	)
	check(
		Run.new(42).record().replay_verified and not Run.new(42).inspect().has("replay_verified"),
		"a fresh run must be verified"
	)
	var resaved: Dictionary = JSON.parse_string(JSON.stringify(game.record(), "", false))
	var reloaded := Records.decode(resaved)
	var reloaded_game: Run = reloaded.game
	check(
		(
			reloaded_game != null
			and reloaded.warning == ""
			and not reloaded_game.replay_verified
			and reloaded_game.state_hash() == game.state_hash()
		),
		"a resaved unverified run must load cleanly and stay unverified"
	)
	resaved.hash = "0".repeat(64)
	check(
		Records.decode(resaved).error == Records.INVALID,
		"a hash mismatch under the same definitions must still be rejected"
	)
	var illegal: Dictionary = tuned.duplicate(true)
	var illegal_rows: Array = illegal.commands
	illegal_rows.append({"at": live.s.tick, "command": {"op": "choose_floor", "index": 0}})
	illegal_rows.append({"at": live.s.tick, "command": {"op": "pause"}})
	var stopped: Run = Records.decode(illegal).game
	check(
		(
			stopped != null
			and stopped.state_hash() == live.state_hash()
			and stopped.s.phase == "COMBAT"
		),
		"a tail command that new numbers reject must stop the replay at the last legal state"
	)
	for label: String in ["snapshot", "commands"]:
		var damaged: Dictionary = tuned.duplicate(true)
		if label == "snapshot":
			damaged.snapshot.state.fish += 1
		else:
			damaged.commands[0] = "not a row"
		check(
			Records.decode(damaged).error == Records.INVALID,
			"a damaged %s must be rejected even under different definitions" % label
		)
	var flagged: Dictionary = good.duplicate(true)
	flagged.replay_verified = "no"
	check(
		Records.decode(flagged).error == Records.INVALID,
		"a malformed verification flag must be rejected"
	)


# Records from before schema 1 replay every command from the initial seed. They predate
# RNG revision 2, so the replay is best-effort and the run is unverified.
static func legacy_records() -> void:
	var game := Run.new(42)
	var commands: Array = []
	for _index in range(40):
		var command := Strategy.next(game.inspect())
		commands.append({"at": game.s.tick, "command": command})
		game.apply(command)
	var legacy := {"rules": Run.RULES, "seed": 42, "commands": commands, "hash": "0".repeat(64)}
	var loaded := Records.decode(JSON.parse_string(JSON.stringify(legacy)))
	var restored: Run = loaded.game
	check(
		(
			restored != null
			and loaded.warning == Records.CONTENT_MISMATCH
			and not restored.replay_verified
		),
		"a schema-less record must load from its seed, unverified, with the content warning"
	)
	check(
		restored != null and restored.state_hash() == game.state_hash(),
		"a schema-less record must replay the commands the current rules accept"
	)
	var legacy_rows: Array = legacy.commands
	legacy_rows.append({"at": game.s.tick, "command": {"op": "choose_floor", "index": 0}})
	legacy_rows.append({"at": game.s.tick, "command": {"op": "start_wave"}})
	var stopped: Run = Records.decode(JSON.parse_string(JSON.stringify(legacy))).game
	check(
		stopped != null and stopped.state_hash() == game.state_hash(),
		"a schema-less replay must stop at the first command the current rules reject"
	)
	legacy.commands[0] = "not a row"
	check(
		Records.decode(legacy).error == Records.INVALID,
		"a schema-less record with a damaged row must be rejected"
	)


# Saves written under RNG revision 1 (schema 1, the previous content hash): a snapshot
# between commands in a Conclave, and one taken mid-combat when the combat state still
# held the shared accuracy and injury streams. Both load under the current draws.
static func previous_rng_records() -> void:
	for name: String in ["rng-v1-conclave", "rng-v1-combat"]:
		var path := "res://tests/fixtures/%s.json" % name
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		check(
			data.schema_version == 1 and data.content_hash != Content.content_hash(),
			"%s must be a schema 1 record from other definitions" % name
		)
		var loaded := Records.open(path)
		var game: Run = loaded.game
		check(
			game != null and loaded.error == "" and loaded.warning == Records.CONTENT_MISMATCH,
			"a %s record must load with the content warning: %s" % [name, loaded.error]
		)
		if game == null:
			continue
		check(
			not game.replay_verified and game.inspect().replay_verified == false,
			"a %s record must be marked unverified" % name
		)
		var record := game.record()
		check(
			(
				record.schema_version == Run.SCHEMA_VERSION
				and record.content_hash == Content.content_hash()
				and record.replay_verified == false
			),
			"a %s record must resave under the current schema, unverified" % name
		)
		var resaved: Dictionary = JSON.parse_string(JSON.stringify(record, "", false))
		var reloaded := Records.decode(resaved)
		var reloaded_game: Run = reloaded.game
		check(
			(
				reloaded_game != null
				and reloaded.warning == ""
				and not reloaded_game.replay_verified
				and reloaded_game.state_hash() == game.state_hash()
			),
			"a resaved %s record must reload cleanly and stay unverified" % name
		)
		var damaged: Dictionary = data.duplicate(true)
		damaged.snapshot.state.fish += 1
		check(
			Records.decode(damaged).error == Records.INVALID,
			"a damaged %s snapshot must be rejected" % name
		)
		if name == "rng-v1-combat":
			check(
				(
					game.s.phase == "COMBAT"
					and game.s.tick == 3112
					and not game.s.combat.to_dict().has("rng")
				),
				"the mid-combat record must replay its tail into the upgraded combat state"
			)
			var fired := false
			for _index in range(4_000):
				if game.s.phase != "COMBAT":
					break
				game.apply({"op": "step_ticks", "count": 10})
				fired = fired or game.s.combat != null and not game.s.combat.shots.is_empty()
			check(
				fired and game.s.phase in ["CONCLAVE", "FAILURE", "FLOOR_CHOICE"],
				"the upgraded wave must count shots per weapon and play to its end"
			)
		else:
			var data_rows: Array = data.commands
			check(
				(
					game.s.phase == "CONCLAVE"
					and game.journal.size() == data_rows.size()
					and game.preview == Combat.preview(game.s)
				),
				"the Conclave record must replay its tail and preview the wave under the current draws"
			)


# Saves made on main just before encounter actors and modifiers (schema 2, mid-wave): the
# Chonkinator climb, the Vacuum's stages, a Dustball challenge, and power, slow and lure
# effects running. Their content hash is listed as equivalent, so while the definitions are
# still the ones it names, they load verified and replay to their saved digest. Once the
# definitions change again they load like any other record from older definitions.
static func main_records() -> void:
	for name: String in [
		"main-v1-chonkinator", "main-v1-vacuum", "main-v1-dustball", "main-v1-modifiers"
	]:
		var path := "res://tests/fixtures/%s.json" % name
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var loaded := Records.open(path)
		var game: Run = loaded.game
		check(
			game != null and loaded.error == "",
			"the %s record from main must load: %s" % [name, loaded.error]
		)
		if game == null:
			continue
		if Content.verifies(data.content_hash):
			check(
				(
					loaded.warning == ""
					and game.replay_verified
					and game.state_hash() == data.hash
					and game.s.phase == "COMBAT"
				),
				"the %s record from main must load verified, mid-wave" % name
			)
		else:
			check(
				loaded.warning == Records.CONTENT_MISMATCH and not game.replay_verified,
				"the %s record from older definitions must load unverified" % name
			)
	var state: Dictionary = (
		JSON
		. parse_string(FileAccess.get_file_as_string("res://tests/fixtures/main-v1-modifiers.json"))
		. snapshot
		. state
	)
	var buffs: Dictionary = state.buffs
	check(
		(
			Content.EQUIVALENT_HASHES.values().all(
				func(digest: String) -> bool: return digest.length() == 64
			)
			and buffs.keys() == ["power", "slow"]
		),
		"equivalent hashes must name a content hash"
	)
