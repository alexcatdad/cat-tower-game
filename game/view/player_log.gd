extends RefCounted
## The on-screen log's lines as a player reads them: what happened, in item and enemy names,
## with no ids, cells, ticks, floor indices or command JSON. Only events worth a line appear;
## the raw lines stay in the F3 view of debug_log.gd.

const Event = preload("res://sim/event.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Presentation = preload("res://tools/presentation.gd")

## Codes that get a `log.<code>` locale line.
const CODES := [
	"placed",
	"buy",
	"demolish",
	"upgrade",
	"delivered",
	"used",
	"shop_stocked",
	"boss_floor",
	"boss_occupies",
	"boss_exhausted",
	"kitten_injured",
	"kitten_recovered",
	"comfort_low",
]
## Codes whose existing text carries nothing internal, so it is shown as is.
const PLAIN := ["wave_ended", "shop_refreshed", "run_lost"]


## The line for an event, or "" when it is not shown to the player.
static func event_line(event: Event, language: String) -> String:
	if event.code in PLAIN:
		return Presentation.event_message(event, language)
	var key := "log." + event.code
	if event.code == "boss_destroyed":
		var kind := str(event.fields.get("kind", ""))
		var mine: bool = EconomyData.element(kind).get("boss_contact_triggers", false)
		key = "log.boss_destroyed_mine" if mine else "log.boss_destroyed"
	elif event.code not in CODES:
		return ""
	var fields := event.fields.duplicate(true)
	if event.code == "shop_stocked":
		var names: Array[String] = []
		for kind: String in fields.get("offers", []):
			names.append(Presentation.text_item(kind, language))
		fields.offers = ", ".join(names)
	if event.code == "delivered" and not fields.has("station"):
		return ""
	if event.code == "comfort_low":
		var stock: int = fields.get("stock", 0)
		var held := "none" if str(fields.get("item", "")).is_empty() else "empty"
		key = "log.comfort_low." + ("stocked" if stock > 0 else held)
	return Presentation.text(key, language, fields)
