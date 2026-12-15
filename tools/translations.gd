extends RefCounted
## Player copy keyed by stable ids, loaded from Godot translation CSV files.
##
## Each file under res://locale/ uses Godot's translation CSV layout: a header row
## `keys,en,ro,...` and one row per key. The editor can import these files, but a
## headless `--script` run never imports anything, so this loader reads the CSV
## itself at runtime and needs no .translation resources. Later files override
## earlier ones key by key, which is how a front end layers its own copy (such as
## the command-line hints in locale/cli.csv) over the shared game copy.
##
## Messages fill named placeholders from a dictionary of fields:
##   {name}              the field as text (whole floats print without a fraction)
##   {name:enemy}        an enemy kind's display name, from enemy.<kind>.name
##   {name:item}         an element, consumable or output kind's display name
##   {name:boss}         a boss's display name, from boss.<actor id>.name
##   {name:phase}        a phase's display name, from phase.<PHASE>.name
##   {name:specialist}   a boss specialist's display name, from specialist.<kind>.name
##   {name:breed}        a kitten breed's display name, from breed.<id>.name
##   {name:+1}           an index shown 1-based (a floor index as a floor number)
##   {name:min0}         a number shown no lower than zero
##   {name:count}        the size of an array field
##   {name:plural:noun}  the field (or an array field's size) as a count with its
##                       noun, from noun.<category>; each form holds an {n} placeholder
## A lookup without a key returns the kind itself. Plural categories follow CLDR and
## each locale lists the ones it uses in its meta.plural_categories row.

const META_PLURALS := "meta.plural_categories"
const ITEM_NAMESPACES := ["element", "consumable", "output"]

static var _placeholder := RegEx.create_from_string("\\{([a-z_]+)(?::([^{}]+))?\\}")

## Locale -> merged Translation. Fill with load_files().
var translations := {}
## The locales in the order the first file lists them.
var locales := PackedStringArray()


## Reads one translation CSV: {"locales": [...], "messages": {locale: {key: message}}, "error": ""}.
static func read_csv(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"locales": PackedStringArray(), "messages": {}, "error": "cannot open %s" % path}
	var header := file.get_csv_line()
	var columns := {}
	var locales := PackedStringArray()
	var messages := {}
	for index in range(1, header.size()):
		var locale := header[index].strip_edges()
		# Godot skips columns whose header starts with an underscore (notes for translators).
		if locale.is_empty() or locale.begins_with("_"):
			continue
		columns[index] = locale
		locales.append(locale)
		messages[locale] = {}
	while not file.eof_reached():
		var line := file.get_csv_line()
		if line.size() < 2 or line[0].strip_edges().is_empty():
			continue
		# An unquoted comma splits one message across columns and cuts it short.
		if line.size() != header.size():
			return {
				"locales": locales,
				"messages": messages,
				"error":
				(
					"%s: %s has %d columns, expected %d (quote text that holds a comma)"
					% [path.get_file(), line[0].strip_edges(), line.size(), header.size()]
				)
			}
		for index: int in columns:
			messages[columns[index]][line[0].strip_edges()] = (
				line[index].c_unescape() if index < line.size() else ""
			)
	return {"locales": locales, "messages": messages, "error": ""}


## Loads the files in order, later ones overriding earlier ones per key.
func load_files(paths: Array) -> void:
	for path: String in paths:
		var parsed := read_csv(path)
		var failure: String = parsed.error
		assert(failure.is_empty(), failure)
		for locale: String in parsed.locales:
			if not translations.has(locale):
				var translation := Translation.new()
				translation.locale = locale
				translations[locale] = translation
				locales.append(locale)
			var translation: Translation = translations[locale]
			var messages: Dictionary = parsed.messages[locale]
			for key: String in messages:
				var message_text: String = messages[key]
				translation.add_message(key, message_text)


## Hands the loaded translations to Godot's TranslationServer, so tr() and a future
## scene-based front end see the same copy. Call once per process.
func register() -> void:
	for locale: String in translations:
		var translation: Translation = translations[locale]
		TranslationServer.add_translation(translation)


func has(key: String, locale: String) -> bool:
	return not message(key, locale).is_empty()


## The raw message for key, or "" when the locale lacks it.
func message(key: String, locale: String) -> String:
	if not translations.has(locale):
		return ""
	var translation: Translation = translations[locale]
	return String(translation.get_message(key))


## The message for key with its placeholders filled from fields, or fallback when missing.
func text(key: String, locale: String, fields: Dictionary = {}, fallback: Variant = null) -> String:
	var template := message(key, locale)
	if template.is_empty():
		return key if fallback == null else str(fallback)
	return format(template, locale, fields)


func format(template: String, locale: String, fields: Dictionary) -> String:
	var result := ""
	var last := 0
	for found in _placeholder.search_all(template):
		result += template.substr(last, found.get_start() - last)
		var field := found.get_string(1)
		if fields.has(field):
			result += _value(fields[field], found.get_string(2), locale)
		else:
			result += found.get_string()
		last = found.get_end()
	return result + template.substr(last)


func _value(value: Variant, filter: String, locale: String) -> String:
	match filter:
		"":
			return _plain(value)
		"enemy":
			return _name("enemy." + str(value) + ".name", locale, value)
		"boss":
			return _name("boss." + str(value) + ".name", locale, value)
		"phase":
			return _name("phase." + str(value) + ".name", locale, value)
		"specialist":
			return _name("specialist." + str(value) + ".name", locale, value)
		"breed":
			return _name("breed." + str(value) + ".name", locale, value)
		"item":
			for space: String in ITEM_NAMESPACES:
				var key := "%s.%s.name" % [space, value]
				if has(key, locale):
					return message(key, locale)
			return str(value)
		"+1":
			return str(whole(value) + 1)
		"min0":
			return str(maxi(0, whole(value)))
		"count":
			return str(_count(value))
	if filter.begins_with("plural:"):
		var count: int = _count(value) if value is Array else whole(value)
		var form := "%s.%s" % [filter.trim_prefix("plural:"), plural_category(count, locale)]
		return text(form, locale, {"n": count})
	return _plain(value)


func _name(key: String, locale: String, fallback: Variant) -> String:
	var name := message(key, locale)
	return str(fallback) if name.is_empty() else name


## int(value) for a Variant: numbers truncate, strings parse.
static func whole(value: Variant) -> int:
	match typeof(value):
		TYPE_INT:
			var integer: int = value
			return integer
		TYPE_FLOAT:
			var number: float = value
			return int(number)
		TYPE_BOOL:
			var flag: bool = value
			return int(flag)
		TYPE_STRING, TYPE_STRING_NAME:
			var text: String = value
			return int(text)
	return 0


## value.size() for the containers a field can hold.
static func _count(value: Variant) -> int:
	match typeof(value):
		TYPE_ARRAY:
			var items: Array = value
			return items.size()
		TYPE_DICTIONARY:
			var entries: Dictionary = value
			return entries.size()
		TYPE_STRING, TYPE_STRING_NAME:
			var text: String = value
			return text.length()
	return 0


static func _plain(value: Variant) -> String:
	# Fields loaded back from JSON hold whole numbers as floats.
	if value is float:
		return str(whole(value))
	return str(value)


## The CLDR plural category of a whole count in locale.
func plural_category(count: int, locale: String) -> String:
	var categories := message(META_PLURALS, locale).split(" ", false)
	var category := "other"
	match locale:
		"ro":
			if count == 1:
				category = "one"
			elif count == 0 or (count % 100 >= 2 and count % 100 <= 19):
				category = "few"
		_:
			if count == 1:
				category = "one"
	return category if categories.has(category) else "other"


## The placeholder field names a message uses, in order of first use.
static func placeholders(template: String) -> PackedStringArray:
	var names := PackedStringArray()
	for found in _placeholder.search_all(template):
		if not names.has(found.get_string(1)):
			names.append(found.get_string(1))
	return names


## The placeholder filters a message uses, as "field:filter" strings.
static func filters(template: String) -> PackedStringArray:
	var result := PackedStringArray()
	for found in _placeholder.search_all(template):
		if not found.get_string(2).is_empty():
			result.append(found.get_string(1) + ":" + found.get_string(2))
	return result
