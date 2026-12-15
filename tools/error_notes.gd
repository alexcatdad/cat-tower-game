extends RefCounted
## Round 16 error sentences: an unknown consumable, and a numeric field that was missing or not a
## whole number. Kept apart from Presentation, which hands over its text lookup (key, language,
## fields) as a Callable.

const EconomyData = preload("res://definitions/economy.gd")


## The sentence for an error these notes cover, or "".
static func explain(code: String, language: String, details: Dictionary, tr: Callable) -> String:
	if code == "unknown_consumable":
		var kinds: Array = details.get("kinds", [])
		var fields := {"kind": str(details.get("kind")), "kinds": ", ".join(kinds)}
		var key := "clarity_error.unknown_consumable"
		if details.get("relocate", false) == true:
			key += ".relocate"
		return str(tr.call(key, language, fields))
	if code == "invalid_argument":
		var expected_kind: String = {"string": "string", "number": "number"}.get(
			details.get("expected"), "whole"
		)
		var expected_key := "clarity_error.expected." + expected_kind
		var shown := {
			"argument": str(details.get("argument", "")),
			"expected": str(tr.call(expected_key, language, {})),
			"value": JSON.stringify(_plain(details.get("given")))
		}
		var which := "missing" if details.get("missing", false) == true else "wrong"
		return str(tr.call("clarity_error.invalid_argument." + which, language, shown))
	if code == "consumable_cap":
		return str(tr.call("clarity_error.consumable_cap", language, details))
	var field := _field(code)
	if field.is_empty():
		return ""
	var sent: Variant = details.get("index" if code == "invalid_offer" else "given")
	if is_whole_number(sent):
		return ""
	var key := "clarity_error.field_missing" if sent == null else "clarity_error.field_not_whole"
	return str(tr.call(key, language, {"field": field, "value": JSON.stringify(sent)}))


## The details with the cell or index as sent, in full digits, for the sentence that echoes it.
static func sent_values(code: String, details: Dictionary) -> Dictionary:
	var field := _field(code)
	if field.is_empty() or details.is_empty():
		return details
	var sent: Variant = details.get("index" if code == "invalid_offer" else "given")
	var copy := details.duplicate()
	copy[field] = whole_text(sent)
	return copy


## The details as a reply shows them: whole-number floats become ints (a number too large for an
## int becomes its digits as text) and the unset-cell sentinel is dropped, since the input was
## not a whole number (given still holds it as sent).
static func reply_details(details: Dictionary) -> Dictionary:
	var clean := {}
	for key: String in details:
		if key == "cell" and details[key] is int and details[key] == -2147483648:
			continue
		clean[key] = _plain(details[key])
	return clean


static func _plain(value: Variant) -> Variant:
	if value is float and is_whole_number(value):
		var number: float = value
		if absf(number) < 9.0e18:
			return int(number)
		return whole_text(number)
	if value is Dictionary:
		var source: Dictionary = value
		return reply_details(source)
	if value is Array:
		var source: Array = value
		return source.map(func(item: Variant) -> Variant: return _plain(item))
	return value


static func _field(code: String) -> String:
	if code == "invalid_offer":
		return "index"
	if code in ["invalid_tile", "invalid_attachment", "platform_off_board"]:
		return "cell"
	if code == "invalid_choice":
		return "index"
	return ""


## Whether a value as sent is a whole number: an int, or a float with no fraction.
static func is_whole_number(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		var number: float = value
		return is_finite(number) and number == floorf(number)
	return false


## A whole number as sent, in full digits (a float such as 1e20 prints as 100000000000000000000).
static func whole_text(value: Variant) -> String:
	if value is float:
		var number: float = value
		return "%.0f" % number
	return str(value)


## The placeable kind ids whose id or display name (in this language or English) contains the
## given text or is contained in it, such as bouncer for the label cushion bouncer.
static func similar_kinds(given: String, language: String, item_name: Callable) -> String:
	var wanted := given.strip_edges().to_lower()
	if wanted.length() < 3:
		return ""
	var found: Array = []
	for kind: String in EconomyData.ELEMENTS:
		if kind == wanted:
			continue
		var names: Array = [kind]
		for name_language: String in [language, "en"]:
			names.append(str(item_name.call(kind, name_language)).to_lower())
		for candidate: String in names:
			if (
				candidate.length() >= 3
				and (wanted.contains(candidate) or candidate.contains(wanted))
			):
				found.append(kind)
				break
	return ", ".join(found)
