extends RefCounted
## Event helpers for tests.

const Event = preload("res://sim/event.gd")
const Presentation = preload("res://tools/presentation.gd")


## The coarse events as {"code", "args"} rows, the shape the sim emitted before
## events had named fields. Rows without args leave the key out.
static func coarse(events: Array) -> Array:
	var rows: Array = []
	for event: Event in events:
		if event.is_detail():
			continue
		var args := Presentation.event_args(event)
		rows.append(
			{"code": event.code, "args": args} if not args.is_empty() else {"code": event.code}
		)
	return rows


## The events of one code.
static func of(events: Array, code: String) -> Array:
	return events.filter(func(event: Event) -> bool: return event.code == code)


## Every schema violation in events: unknown codes, and fields that differ from SCHEMA.
static func schema_errors(events: Array) -> Array:
	var errors: Array = []
	for event: Event in events:
		var declared: Variant = Event.fields_of(event.code)
		if declared == null:
			errors.append("Unknown event code %s" % event.code)
		elif event.fields.keys() != declared:
			errors.append(
				"Event %s has fields %s, expected %s" % [event.code, event.fields.keys(), declared]
			)
	return errors
