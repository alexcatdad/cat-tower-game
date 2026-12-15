extends RefCounted
## Definition overrides for tools that sweep tuning variants (tools/sweep.gd).
##
## An overrides file names definition constants as "<table>.<CONSTANT>", where <table> is a
## script in definitions/ (combat, economy, tower, rulesets, actors). Each value replaces the
## shipping value; a dictionary merges into the shipping dictionary key by key, so
## {"combat.ENEMIES": {"mouse": {"hp": 99}}} changes one field and keeps every other enemy,
## including enemies added after the file was written. Arrays and scalars replace whole.
## The key "*" applies its value to every entry of a dictionary, as in
## {"combat.ENEMIES": {"*": {"stride": 1}}} or {"rulesets.RULESETS": {"*": {"final_wave": 30}}};
## the other keys of that dictionary apply after it.
##
## Every name and nested key must exist in the shipping definitions, so a typo or a stale
## profile fails before anything runs. Nothing needs classifying: any constant can be
## overridden. Values are values, not expressions: a constant derived from another (say
## DUSTBALL_SPAWN_TICK from SPAWN_WINDOW) keeps its shipping value unless overridden too,
## while a ruleset field read from a combat or economy constant follows its override.
##
## install() compiles the shipping tables, merges the overrides, writes the merged tables
## as definition scripts (constants from values, functions kept from the shipping script),
## and mounts them over res://definitions/ in a resource pack. It must run before any
## script that preloads definitions/ or sim/ loads, since a loaded script keeps the values
## it was compiled with. Nothing on disk in the project changes.

const TABLES := ["combat", "economy", "tower", "rulesets", "actors"]
## The order tables are evaluated in, each stage after the tables it reads.
const STAGES := [["combat", "tower"], ["economy"], ["rulesets", "actors"]]


## Reads an overrides file: {"description"?, "definitions": {...}, ...}. Returns {"error"} or the
## parsed file.
static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": "overrides file not found: " + path}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return {"error": "overrides file is not a JSON object: " + path}
	var file: Dictionary = integers(parsed)
	if file.has("definitions") and not file.definitions is Dictionary:
		return {"error": "definitions must be an object in " + path}
	return file


## JSON reads every number as a float; definitions hold integers.
static func integers(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			var number: float = value
			return int(number) if number == floorf(number) else value
		TYPE_DICTIONARY:
			var result := {}
			for key: Variant in value:
				result[key] = integers(value[key])
			return result
		TYPE_ARRAY:
			var result: Array = []
			for item: Variant in value:
				result.append(integers(item))
			return result
	return value


## Mounts the overridden definitions. Returns the errors, or none once mounted.
## definitions: {"combat.BOSS_STAMINA": 100, ...}.
static func install(definitions: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var by_table := {}
	for name: String in definitions:
		var parts := name.split(".", true, 1)
		if parts.size() != 2 or not TABLES.has(parts[0]):
			errors.append("%s: name a constant as <%s>.<CONSTANT>" % [name, "|".join(TABLES)])
			continue
		if not by_table.has(parts[0]):
			by_table[parts[0]] = {}
		by_table[parts[0]][parts[1]] = definitions[name]
	if not errors.is_empty() or by_table.is_empty():
		return errors
	var directory := OS.get_temp_dir().path_join(
		"cat-tower-overrides-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	)
	DirAccess.make_dir_recursive_absolute(directory)
	# Economy reads combat and tower constants, and rulesets and actors read all three, so each
	# stage is evaluated after the tables it reads are mounted.
	var stages := []
	for stage: Array in STAGES:
		stages.append(stage.filter(func(table: String) -> bool: return by_table.has(table)))
	for stage_index in range(stages.size()):
		var tables: Array = stages[stage_index]
		if tables.is_empty():
			continue
		var files := {}
		for table: String in tables:
			var path := "res://definitions/%s.gd" % table
			var source := FileAccess.get_file_as_string(path)
			var shipping := GDScript.new()
			shipping.source_code = source
			if shipping.reload() != OK:
				errors.append("could not compile " + path)
				continue
			var constants := shipping.get_script_constant_map()
			for constant: String in by_table[table]:
				if not constants.has(constant):
					errors.append("%s.%s: no such constant in %s" % [table, constant, path])
					continue
				var merged: Variant = merge(
					constants[constant],
					by_table[table][constant],
					"%s.%s" % [table, constant],
					errors
				)
				constants[constant] = merged
			var generated := _script(source, constants, path, errors)
			if generated.is_empty():
				continue
			var file_path := directory.path_join("%s.gd" % table)
			var file := FileAccess.open(file_path, FileAccess.WRITE)
			file.store_string(generated)
			file.close()
			files[path] = file_path
		if not errors.is_empty():
			return errors
		var pack := directory.path_join("stage-%d.pck" % stage_index)
		var packer := PCKPacker.new()
		packer.pck_start(pack)
		for path: String in files:
			var source_path: String = files[path]
			packer.add_file(path, source_path)
		packer.flush()
		if not ProjectSettings.load_resource_pack(pack, true):
			errors.append("could not mount the overridden definitions")
			return errors
	return errors


## The shipping value with an override merged in, or the shipping value after recording an error.
static func merge(
	shipping: Variant, override: Variant, label: String, errors: Array[String]
) -> Variant:
	if shipping is Dictionary and override is Dictionary:
		var base: Dictionary = shipping
		var changes: Dictionary = override
		var result: Dictionary = base.duplicate(true)
		if changes.has("*"):
			for key: Variant in result:
				result[key] = merge(result[key], changes["*"], "%s.%s" % [label, key], errors)
		for key: Variant in changes:
			if key == "*":
				continue
			var target: Variant = _key(result, key)
			if target == null:
				errors.append("%s: no key %s in the shipping value" % [label, key])
				continue
			result[target] = merge(result[target], changes[key], "%s.%s" % [label, key], errors)
		return result
	if typeof(shipping) != typeof(override):
		errors.append(
			(
				"%s: expected %s, got %s"
				% [label, type_string(typeof(shipping)), type_string(typeof(override))]
			)
		)
		return shipping
	return override


# Overrides come from JSON, whose keys are strings; a definitions table may key by integer.
static func _key(table: Dictionary, key: Variant) -> Variant:
	if table.has(key):
		return key
	if key is String:
		var text: String = key
		if text.is_valid_int() and table.has(text.to_int()):
			return text.to_int()
	return null


# A definitions script with these constant values and the shipping script's functions.
static func _script(
	source: String, constants: Dictionary, path: String, errors: Array[String]
) -> String:
	var lines := source.split("\n")
	var body := lines.size()
	for index in range(lines.size()):
		if lines[index].begins_with("static func ") or lines[index].begins_with("func "):
			body = index
			while body > 0 and lines[body - 1].begins_with("##"):
				body -= 1
			break
	var header := PackedStringArray()
	for index in range(body):
		var line := lines[index]
		if line.begins_with("extends "):
			header.append(line)
		elif not (
			line.is_empty()
			or line.begins_with("#")
			or line.begins_with("const ")
			or line.begins_with("\t")
			or line.begins_with("}")
			or line.begins_with("]")
			or line.begins_with(")")
		):
			errors.append(
				"%s: cannot regenerate a script with this top-level line: %s" % [path, line]
			)
			return ""
	header.append(
		"# Generated by tools/overrides.gd from the shipping values and an overrides file."
	)
	for name: String in constants:
		var value: Variant = constants[name]
		if value is Script:
			header.append('const %s = preload("%s")' % [name, value.resource_path])
		else:
			header.append("const %s = %s" % [name, var_to_str(value)])
	return "\n".join(header) + "\n\n\n" + "\n".join(lines.slice(body))


## Each override leaf as the loaded definitions now hold it: {label: [expected, loaded]} for
## mismatches.
static func readback(definitions: Dictionary, tables: Dictionary) -> Dictionary:
	var mismatches := {}
	for name: String in definitions:
		var parts := name.split(".", true, 1)
		var table: Dictionary = tables.get(parts[0], {})
		var loaded: Variant = table.get(parts[1])
		_compare(definitions[name], loaded, name, mismatches)
	return mismatches


static func _compare(
	expected: Variant, loaded: Variant, label: String, mismatches: Dictionary
) -> void:
	if expected is Dictionary and loaded is Dictionary:
		var spec: Dictionary = expected
		for key: Variant in loaded:
			var nested := "%s.%s" % [label, key]
			# A key-specific override applies after "*", so it is what the key holds.
			if spec.has(str(key)) or spec.has(key):
				_compare(spec.get(key, spec.get(str(key))), loaded[key], nested, mismatches)
			elif spec.has("*"):
				_compare(spec["*"], loaded[key], nested, mismatches)
		return
	if expected != loaded:
		mismatches[label] = [expected, loaded]
