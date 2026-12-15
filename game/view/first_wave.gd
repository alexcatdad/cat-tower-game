extends RefCounted
## Guide the first two placements without making any decisions for the player.
const Board = preload("res://sim/board.gd")
const RunState = preload("res://sim/state/run_state.gd")
const Plush = preload("res://game/view/plush.gd")
const Sheets = preload("res://game/view/sheets.gd")
const LESSONS := (
	"Protect the Nap Spot\nMice follow the path. If comfort reaches "
	+ "zero, the run ends. Defend five waves to take back a "
	+ "floor.\n\nBuild between waves\nPick a Cannon from the bottom row. "
	+ "High numbers cover more path tiles. Gold rings reach the bed. On "
	+ "touch, tap a pad to preview and tap again to place.\n\nLook after "
	+ "your crew\nTap a defender marked ! and choose Crew. Kittens fire "
	+ "automatically. Slings and Yarn Ballistas can also hit "
	+ "flyers.\n\nSpend your fish\nHold items for details. Buy in the "
	+ "shop or tap a defender to upgrade. During a wave, use Power for "
	+ "extra damage or Comfort to recover.\n\nGo downstairs\nChoose a "
	+ "room and redeploy your defenders. Clearing a floor returns them "
	+ "to storage for free, with all upgrades. Stations keep producing upstairs."
)


static func panel(
	s: RunState,
	picked: String,
	heading: Callable,
	width: float,
	pick_cannon: Callable,
	skip_guide: Callable
) -> void:
	var ready := 0
	var idle := false
	for post in s.floors[-1].elements:
		if Board.weapon_range(post.kind, post.level) > 0:
			if post.kitten >= 0:
				ready += 1
			else:
				idle = true
	var title := "1  ·  Protect the nap"
	var lesson := (
		"Mice follow the path to your bed. Each one that slips through "
		+ "costs comfort. Pick a free Cannon."
	)
	var available: bool = s.inventory.get("cannon", 0) > 0
	if ready >= 2:
		title = "4  ·  Ready to go"
		lesson = (
			"Tap Start Wave. Kittens fire on their own. Keep comfort above zero "
			+ "for five waves to reclaim this floor."
		)
	elif idle:
		title = "Crew needed"
		lesson = (
			"Tap the defender marked ! and choose Crew. A defender needs a "
			+ "kitten on duty to fire."
		)
	elif not picked.is_empty() and Board.weapon_range(picked, 0) <= 0:
		title = "Try a defender"
		lesson = "Pick a Cannon to switch back. Hold an item to learn what it does."
	elif ready == 1:
		title = "3  ·  Cover the bed"
		lesson = (
			"Place another defender. A gold ring means it can reach the bed. "
			+ "Otherwise cover another stretch of path."
		)
	elif not picked.is_empty():
		title = "2  ·  Pick a pad"
		lesson = (
			"Numbers count path tiles in range. Pick a high number. On touch, "
			+ "tap once to preview and again to place."
		)
	elif not available:
		title = "Find a defender"
		lesson = "Pick a Sling or Yarn Ballista, or open Shop to buy a defender with fish."
	var row: HFlowContainer = heading.call(title)
	var body := Label.new()
	body.text = lesson
	body.custom_minimum_size.x = width
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 17)
	body.add_theme_color_override("font_color", Plush.CREAM)
	row.add_child(body)
	var actions := HBoxContainer.new()
	actions.custom_minimum_size.x = body.custom_minimum_size.x
	row.add_child(actions)
	if ready < 2 and available and picked != "cannon" and not idle:
		var pick := Button.new()
		pick.text = "Pick Cannon"
		pick.icon = Sheets.still("cannon", 48)
		pick.add_theme_constant_override("icon_max_width", 32)
		pick.pressed.connect(pick_cannon)
		Plush.primary(pick)
		pick.add_theme_font_size_override("font_size", 15)
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(pick)
	var skip := Button.new()
	skip.text = "Skip" if ready < 2 else "Open shop"
	skip.custom_minimum_size = Vector2(63, 48)
	skip.pressed.connect(skip_guide)
	actions.add_child(skip)
