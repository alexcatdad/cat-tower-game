extends RefCounted
## Guide the first placement without making any decisions for the player.
const Board = preload("res://sim/board.gd")
const RunState = preload("res://sim/state/run_state.gd")
const Plush = preload("res://game/view/plush.gd")
const Sheets = preload("res://game/view/sheets.gd")
const LESSONS := (
	"Protect the Nap Spot\nEnemies follow the path. If comfort reaches "
	+ "zero, the run ends. Defend five waves to take back a "
	+ "floor.\n\nBuild between waves\nPick a Cannon from the bottom row. "
	+ "High numbers cover more path tiles. Gold rings reach the bed. On "
	+ "touch, tap a pad to preview and tap again to place.\n\nLook after "
	+ "your crew\nTap a defender marked ! and choose Crew. Kittens fire "
	+ "automatically. Slings and Yarn Ballistas can also hit "
	+ "flyers.\n\nSpend your fish\nTap offers for details. Buy in the "
	+ "shop or tap a defender to upgrade. During a wave, use Power for "
	+ "extra damage or Comfort to recover. Inspecting powers pauses the wave.\n\nGo downstairs\n"
	+ "Choose a room and redeploy your defenders. Clearing a floor returns them "
	+ "to storage for free, with all upgrades. Stations keep producing upstairs."
)


static func draw_star(board: Node2D, at: Vector2, color: Color) -> void:
	var star := PackedVector2Array()
	for i in 10:
		var radius := 23.0 if i % 2 == 0 else 11.0
		star.append(at + Vector2.UP.rotated(i * PI / 5.0) * radius)
	board.draw_colored_polygon(star, color)
	star.append(star[0])
	board.draw_polyline(star, Plush.INK, 4.0, true)


static func defense(s: RunState) -> Vector2i:
	var posts := Vector2i.ZERO
	for post in s.floors[-1].elements:
		if Board.weapon_range(post.kind, post.level) > 0:
			if post.kitten >= 0:
				posts.x += 1
			else:
				posts.y += 1
	return posts


static func highlight(s: RunState, kind: String, picked: String) -> bool:
	return s.wave == 1 and kind == "cannon" and picked.is_empty() and defense(s) == Vector2i.ZERO


static func planning(s: RunState, picked: String, tab: String, bed_guards: int) -> String:
	var posts := defense(s)
	match s.wave:
		1:
			if posts.x > 0:
				return "Your kitten fires automatically. Tap Start Wave."
			if posts.y > 0:
				return "Tap the defender marked ! and choose Crew."
			if Board.weapon_range(picked, 0) > 0:
				return (
					"Pick the teal pad. On touch, tap it twice."
					if picked == "cannon"
					else "Pick a numbered pad. On touch, tap it twice."
				)
			if s.inventory.get("cannon", 0) > 0:
				return "Pick Cannon to defend the Nap Spot."
			return "Pick a stored defender or buy one in Shop."
		2:
			if tab == "shop":
				return "Wave 1 clear! %d fish. Tap an offer to see what it does." % s.fish
			if s.shop.count("") < s.shop.size():
				return "Wave 1 clear! %d fish to spend. Open Shop." % s.fish
			return "Tap a stored item to use it or start the wave."
		3:
			if posts.y > 0:
				return "Tap a defender marked !, then choose Crew."
			return "Tap a defender to check its Upgrade and Crew options."
		4:
			if bed_guards == 0:
				return "Pick a defender. Gold rings mark pads that guard the bed."
			return "The bed is covered. Add a Sling to hit flying enemies."
		5:
			return "Bring a Sling for moths. Clear this wave to go downstairs."
		6:
			if posts.x == 0:
				return "Upgrades kept! Tap a stored defender and place it here."
			return "Your defenders are ready. Start Wave when you’re set."
	return ""


static func opening(s: RunState, picked: String) -> String:
	var posts := defense(s)
	if posts.x > 0:
		return "Your kitten aims and shoots. Keep Comfort above zero to survive."
	if posts.y > 0:
		return "A defender needs a kitten to fire. Tap the ! and choose Crew."
	if Board.weapon_range(picked, 0) > 0:
		var recommendation := " Try the starred pad." if picked == "cannon" else ""
		return "Numbers count path tiles in reach. Gold rings cover the bed." + recommendation
	return "Enemies follow the arrows to the bed and cost Comfort. Defend five waves to clear a floor."


static func panel(
	s: RunState,
	picked: String,
	heading: Callable,
	width: float,
	pick_cannon: Callable,
	skip_guide: Callable,
	bed_guards: int
) -> void:
	var row: HFlowContainer = heading.call("Protect the Nap Spot" if s.wave == 1 else "Field guide")
	var body := Label.new()
	body.text = opening(s, picked) if s.wave == 1 else planning(s, picked, "guide", bed_guards)
	body.custom_minimum_size.x = width
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 17)
	body.add_theme_color_override("font_color", Plush.CREAM)
	row.add_child(body)
	var actions := HBoxContainer.new()
	actions.custom_minimum_size.x = width
	row.add_child(actions)
	if s.wave == 1 and defense(s) == Vector2i.ZERO and s.inventory.get("cannon", 0) > 0:
		if picked.is_empty():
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
	skip.text = "Skip"
	skip.custom_minimum_size = Vector2(63, 48)
	skip.pressed.connect(skip_guide)
	actions.add_child(skip)
