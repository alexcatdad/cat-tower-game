extends RefCounted
## Locale completeness: every key the game can show exists in every locale, with the
## same placeholders, and every plural noun has each form its locale needs.

const Event = preload("res://sim/event.gd")
const CombatData = preload("res://definitions/combat.gd")
const EconomyData = preload("res://definitions/economy.gd")
const ActorData = preload("res://definitions/actors.gd")
const Economy = preload("res://sim/economy.gd")
const Content = preload("res://definitions/content.gd")
const Presentation = preload("res://tools/presentation.gd")
const Translations = preload("res://tools/translations.gd")
const Guide = preload("res://game/guide.gd")

## Where error codes and phases are spelled out, scanned as source text.
const SOURCES := [
	"res://sim", "res://sim/state", "res://sim/actors", "res://game", "res://tools/play.gd"
]
## Strings that sim functions return as wave outcomes, not error codes.
const OUTCOMES := ["victory", "failure", "cleared"]
const ERROR_PATTERNS := [
	'return "([a-z_]+)"',
	'_result\\("([a-z_]+)"',
	'error = "([a-z_]+)"',
	'"error": "([a-z_]+)"',
	'_fatal\\("([a-z_]+)"\\)',
	'_reply\\([^,()]+, "([a-z_]+)"',
]
## Checkpoint records name their error and warning codes as constants.
const RECORD_PATTERNS := ['const [A-Z_]+ := "([a-z_]+)"']
const RECORD_SOURCES := ["res://game/records.gd"]
## Keys whose locales may fill different fields. The English CLI prints the bare
## error code on a fatal error, which scripts match; other locales print its text.
const PLACEHOLDER_EXEMPT := ["fatal.error"]
const PHASE_PATTERNS := ['_phase\\("([A-Z_]+)"\\)', '\\{"phase": "([A-Z_]+)"\\}']
## Values the sim reports that the presentation turns into copy keys.
const ENUMERATIONS := {
	"boss.vacuum.stage.%s":
	["approach", "charging", "suction", "recovering", "cord_exposed", "unplugged"],
	"boss.great_dustball.status.%s": ["unattempted", "scheduled", "won", "lost"],
	"state_challenge.%s": ["progress", "done", "phase", "floor_wave", "floors", "taken"],
	"boss.squirrel_kingpin.status.%s": ["unattempted", "scheduled", "won", "lost"],
	"boss.moth_queen.status.%s": ["unattempted", "scheduled", "won", "lost"],
	"raid.%s": ["column_then_flank", "alternating_flanks"],
}
const FILTERS := ["enemy", "item", "phase", "specialist", "breed", "boss", "+1", "min0", "count"]
const PLURAL_CATEGORIES := ["zero", "one", "two", "few", "many", "other"]


static func run() -> Array:
	var errors: Array = []
	var files := {}
	for path: String in Presentation.LAYERS:
		files[path] = Translations.read_csv(path)
	errors.append_array(file_errors(files))
	errors.append_array(_missing_keys(Presentation.catalog(), required_keys()))
	errors.append_array(_event_placeholder_errors(Presentation.catalog()))
	_test_detection(errors, files)
	return errors


## Keys missing or empty in a locale, placeholders that differ between locales or
## layers, unknown filters, and plural nouns without a form their locale uses.
static func file_errors(files: Dictionary) -> Array:
	var errors: Array = []
	var first := {}
	var categories := _plural_categories(files)
	for path: String in files:
		var parsed: Dictionary = files[path]
		var parse_error: String = parsed.error
		if not parse_error.is_empty():
			errors.append("Locale: %s" % parse_error)
			continue
		var keys := {}
		for locale: String in parsed.locales:
			for key: String in parsed.messages[locale]:
				keys[key] = true
		for key: String in keys:
			var reference := PackedStringArray()
			var reference_locale := ""
			for locale: String in parsed.locales:
				var locale_messages: Dictionary = parsed.messages[locale]
				var message: String = locale_messages.get(key, "")
				var category := key.get_slice(".", key.get_slice_count(".") - 1)
				if (
					message.is_empty()
					and category in PLURAL_CATEGORIES
					and category not in categories.get(locale, PackedStringArray())
				):
					continue  # A plural form this locale does not use.
				if message.is_empty():
					errors.append(
						"Locale: %s has no %s text for %s" % [path.get_file(), locale, key]
					)
					continue
				var names := Translations.placeholders(message)
				names.sort()
				if reference_locale.is_empty():
					reference = names
					reference_locale = locale
				elif names != reference and key not in PLACEHOLDER_EXEMPT:
					errors.append(
						(
							"Locale: %s %s uses placeholders %s in %s but %s in %s"
							% [path.get_file(), key, names, locale, reference, reference_locale]
						)
					)
				for filter in Translations.filters(message):
					var name: String = filter.get_slice(":", 1)
					if name not in FILTERS and not name == "plural":
						errors.append(
							(
								"Locale: %s %s %s uses unknown filter %s"
								% [path.get_file(), locale, key, filter]
							)
						)
			if not reference_locale.is_empty():
				if first.has(key) and first[key] != reference:
					errors.append(
						(
							"Locale: %s overrides %s with placeholders %s instead of %s"
							% [path.get_file(), key, reference, first[key]]
						)
					)
				elif not first.has(key):
					first[key] = reference
	errors.append_array(_plural_errors(files))
	return errors


## Each locale's CLDR plural categories, from its meta.plural_categories row.
static func _plural_categories(files: Dictionary) -> Dictionary:
	var categories := {}
	for path: String in files:
		var parsed: Dictionary = files[path]
		for locale: String in parsed.get("locales", []):
			var locale_messages: Dictionary = parsed.messages[locale]
			var listed: String = locale_messages.get(Translations.META_PLURALS, "")
			if not listed.is_empty():
				categories[locale] = listed.split(" ", false)
	return categories


static func _plural_errors(files: Dictionary) -> Array:
	var errors: Array = []
	var merged := {}
	for path: String in files:
		var parsed: Dictionary = files[path]
		for locale: String in parsed.get("locales", []):
			if not merged.has(locale):
				merged[locale] = {}
			var merged_locale: Dictionary = merged[locale]
			var parsed_messages: Dictionary = parsed.messages[locale]
			merged_locale.merge(parsed_messages, true)
	for locale: String in merged:
		var messages: Dictionary = merged[locale]
		var listed_plurals: String = messages.get(Translations.META_PLURALS, "")
		var categories: PackedStringArray = listed_plurals.split(" ", false)
		if not categories.has("other"):
			errors.append(
				(
					"Locale: %s must list its plural categories, including other, in %s"
					% [locale, Translations.META_PLURALS]
				)
			)
		for key: String in messages:
			var template: String = messages[key]
			for filter in Translations.filters(template):
				if not filter.get_slice(":", 1) == "plural":
					continue
				var noun := filter.get_slice(":", 2)
				for category in categories:
					var form: String = messages.get("%s.%s" % [noun, category], "")
					if form.is_empty():
						errors.append(
							(
								"Locale: %s %s needs the %s form %s.%s"
								% [locale, key, category, noun, category]
							)
						)
					elif not Translations.placeholders(form) == PackedStringArray(["n"]):
						errors.append(
							(
								"Locale: %s plural form %s.%s must use only {n}"
								% [locale, noun, category]
							)
						)
	return errors


## Every key the game can ask for: event, error and phase copy, the names of every
## definition and boss, and the keys the presentation spells out.
static func required_keys() -> Dictionary:
	var keys := {}
	for code: String in Event.codes():
		for key: String in Presentation.event_keys(code):
			keys[key] = "event " + code
	for code: String in error_codes():
		keys["error." + code] = "error " + code
	for phase: String in phases():
		keys["phase.%s.name" % phase] = "phase " + phase
		keys["phase.%s.label" % phase] = "phase " + phase
	for kind: String in CombatData.ENEMIES:
		keys["enemy.%s.name" % kind] = "enemy " + kind
	for kind: String in EconomyData.PRICES.keys() + EconomyData.ELEMENTS.keys():
		keys["element.%s.name" % kind] = "element " + kind
	for kind: String in EconomyData.CONSUMABLES:
		keys["consumable.%s.name" % kind] = "consumable " + kind
		# Instant effects name their own error codes (a distraction without a target).
		var consumable: Dictionary = EconomyData.CONSUMABLES[kind]
		for effect: Dictionary in consumable.get("instant", []):
			for field: String in Content.INSTANT_EFFECT_ERRORS.get(effect.effect, []):
				keys["error." + str(effect[field])] = "consumable " + kind
	for kind: String in EconomyData.OUTPUTS:
		keys["output.%s.name" % kind] = "output " + kind
	for kind: String in EconomyData.SPECIALISTS:
		keys["specialist.%s.name" % kind] = "specialist " + kind
	for breed: String in EconomyData.BREEDS:
		keys["breed.%s.name" % breed] = "breed " + breed
		keys["breed.%s.trait" % breed] = "breed " + breed
	# Actors name their own error codes in their definitions.
	for actor: Dictionary in ActorData.ACTORS.values():
		for kind: String in actor.get("immune_consumables", []):
			keys["error." + Economy.immune_error(kind)] = "actor immunity"
		for command: String in actor.get("command_errors", {}):
			keys["error." + actor.command_errors[command]] = "actor command"
		for refusal: String in actor.get("challenge_errors", {}):
			keys["error." + actor.challenge_errors[refusal]] = "actor challenge"
	for boss: String in Presentation.BOSSES:
		keys["boss.%s.name" % boss] = "boss " + boss
	for key: String in Presentation.MECHANICS.values():
		keys[key] = "boss mechanics"
	for boss: String in Presentation.CHALLENGES:
		for copy: String in ["unlock", "ready"]:
			keys["boss.%s.%s" % [boss, copy]] = "boss challenge"
	for pattern: String in ENUMERATIONS:
		for value: String in ENUMERATIONS[pattern]:
			keys[pattern % value] = "presentation"
	# Every capability a preview can report, under its older or its clarity_ key.
	for code: String in Content.CAPABILITIES:
		keys[Presentation.capability_key(code, Presentation.DEFAULT_LOCALE)] = "capability " + code
	# The help op's copy, one row per command and concept.
	for spec: Dictionary in Guide.COMMANDS:
		keys["clarity_help.command." + spec.op] = "help"
	for concept: String in Guide.CONCEPTS:
		keys["clarity_help.concept." + concept] = "help"
	for template: String in [
		"weapon_ground",
		"weapon_air",
		"wall",
		"wrapper",
		"mine",
		"bouncer",
		"fling",
		"scare",
		"scratch",
		"chew",
		"tunnel",
		"gate",
		"rug",
		"bunker",
		"shelf"
	]:
		keys["desc_item." + template] = "item description"
	for difficulty: String in ["easier", "average", "harder"]:
		keys["clarity_choice.difficulty." + difficulty] = "floor choice"
	var literal := RegEx.create_from_string(
		(
			'"((?:event|error|boss|phase|element|mode|storage|quote|observer|log|fatal|raid|'
			+ 'capability|desc_[a-z]+|clarity_[a-z]+)\\.[a-z0-9_.]+[a-z0-9])"'
		)
	)
	for found in literal.search_all(FileAccess.get_file_as_string("res://tools/presentation.gd")):
		keys[found.get_string(1)] = "tools/presentation.gd"
	for name: String in ["summary", "enemy", "crew", "command"]:
		keys["observer." + name] = "tools/play.gd"
	return keys


static func _missing_keys(catalog: Translations, keys: Dictionary) -> Array:
	var errors: Array = []
	for locale: String in catalog.locales:
		for key: String in keys:
			if not catalog.has(key, locale):
				errors.append("Locale: %s lacks %s (%s)" % [locale, key, keys[key]])
	return errors


## Event copy fills only from the event's own named fields.
static func _event_placeholder_errors(catalog: Translations) -> Array:
	var errors: Array = []
	for code: String in Event.codes():
		for key: String in Presentation.event_keys(code):
			for locale: String in catalog.locales:
				for name in Translations.placeholders(catalog.message(key, locale)):
					var declared_fields: Array = Event.fields_of(code)
					if not declared_fields.has(name):
						errors.append(
							(
								"Locale: %s %s uses {%s}, which %s events lack"
								% [locale, key, name, code]
							)
						)
	return errors


static func _source_files(sources: Array) -> Array:
	var paths: Array = []
	for source: String in sources:
		if source.ends_with(".gd"):
			paths.append(source)
			continue
		for file in DirAccess.get_files_at(source):
			if file.ends_with(".gd"):
				paths.append(source.path_join(file))
	return paths


static func _scan(patterns: Array, sources: Array = SOURCES) -> Array:
	var found := {}
	for path: String in _source_files(sources):
		var source := FileAccess.get_file_as_string(path)
		for pattern: String in patterns:
			for result in RegEx.create_from_string(pattern).search_all(source):
				found[result.get_string(1)] = true
	return found.keys()


## The error and warning codes the sim, the session and the CLI can report.
static func error_codes() -> Array:
	var codes := _scan(ERROR_PATTERNS).filter(
		func(code: String) -> bool: return code not in OUTCOMES
	)
	for code: String in _scan(RECORD_PATTERNS, RECORD_SOURCES):
		if code not in codes:
			codes.append(code)
	return codes


static func phases() -> Array:
	return _scan(PHASE_PATTERNS)


## One broken copy per check, so each must be reported on its own.
static func _test_detection(errors: Array, files: Dictionary) -> void:
	var scanned := error_codes()
	for code: String in [
		"wrong_phase",
		"invalid_checkpoint",
		"checkpoint_content_mismatch",
		"request_too_large",
		"invalid_speed"
	]:
		if code not in scanned:
			errors.append("Locale: the error scan missed %s" % code)
	if "VICTORY" not in phases() or "PAUSED" not in phases():
		errors.append("Locale: the phase scan missed a phase")
	var broken: Dictionary = files.duplicate(true)
	var game: Dictionary = broken[Presentation.LAYERS[0]]
	var game_messages: Dictionary = game.messages
	var game_ro: Dictionary = game_messages.ro
	var game_en: Dictionary = game_messages.en
	game_ro.erase("event.wave_ended")
	game_ro["event.wave_earned"] = "Valul {wave} a adus pești."
	game_en["event.used"] = "Used {kind:shiny}."
	game_ro.erase("count.fish.few")
	game_ro["event.buy"] = "Achiziție."
	game_en["event.wave_earned"] = "Wave {wave} earned {fish:plural:count.fish}."
	game_ro["event.wave_earned"] = "Valul {wave} a adus {fish:plural:count.fishes}."
	var cli: Dictionary = broken[Presentation.LAYERS[1]]
	var cli_messages: Dictionary = cli.messages
	var cli_en: Dictionary = cli_messages.en
	var cli_ro: Dictionary = cli_messages.ro
	cli_en["log.tick"] = "tick {tick}"
	cli_ro["log.tick"] = "pas {tick}"
	cli_en["event.vacuum_cord_exposed"] = "Unplug {it}."
	cli_ro["event.vacuum_cord_exposed"] = "Scoate {it}."
	var reported := "\n".join(file_errors(broken))
	for fragment: String in [
		"has no ro text for event.wave_ended",
		"has no ro text for count.fish.few",
		"unknown filter kind:shiny",
		"overrides event.vacuum_cord_exposed",
		"ro event.wave_earned needs the one form count.fishes.one",
		"event.buy uses placeholders"
	]:
		if not reported.contains(fragment):
			errors.append("Locale: a broken copy must report %s, got %s" % [fragment, reported])
	if (
		"log.tick" in reported
		or "en text for count.fish.few" in reported
		or "en event.wave_earned needs" in reported
	):
		errors.append("Locale: matching new placeholders in every locale must pass: %s" % reported)
	var sparse := Translations.new()
	sparse.load_files([Presentation.LAYERS[0]])
	if _missing_keys(sparse, {"observer.summary": "test"}).size() != sparse.locales.size():
		errors.append("Locale: a key missing from the catalog must be reported once per locale")
