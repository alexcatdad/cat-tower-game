extends ColorRect
## Only the information earned by this crew is available in the wave preview.
const Session = preload("res://game/session.gd")
const Presentation = preload("res://tools/presentation.gd")
const Plush = preload("res://game/view/plush.gd")
const Sheets = preload("res://game/view/sheets.gd")
const Combat = preload("res://definitions/combat.gd")
const Economy = preload("res://definitions/economy.gd")
const Board = preload("res://sim/board.gd")
const RunState = preload("res://sim/state/run_state.gd")
const Rulesets = preload("res://definitions/rulesets.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")

signal guide_requested

const LESSONS = preload("res://game/view/first_wave.gd").LESSONS

var _practice := Button.new()
var _help := Button.new()
var _report := ""
var _report_title := ""
var _slide: Tween
var _panel := PanelContainer.new()
var _heading := Label.new()
var _icon := TextureRect.new()
var _body := Label.new()
var _scroll := ScrollContainer.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color(0.1, 0.06, 0.12, 0.64)
	add_child(_panel)
	_panel.add_theme_stylebox_override("panel", Plush.plate(1.0, 20))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	_panel.add_child(column)
	var row := HBoxContainer.new()
	column.add_child(row)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(56, 56)
	row.add_child(_icon)
	_heading.add_theme_font_override("font", Plush.bold())
	_heading.add_theme_font_size_override("font_size", 22)
	_heading.add_theme_color_override("font_color", Color("ffda91"))
	row.add_child(_heading)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_scroll)
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_font_size_override("font_size", 18)
	_scroll.add_child(_body)
	_practice.text = "Guide me on the board"
	_practice.custom_minimum_size.y = 48
	_practice.pressed.connect(hide)
	_practice.pressed.connect(guide_requested.emit)
	column.add_child(_practice)
	_help.custom_minimum_size.y = 48
	_help.pressed.connect(_toggle_help)
	column.add_child(_help)
	var close := Button.new()
	close.custom_minimum_size.y = 52
	close.text = "Back to the board"
	close.pressed.connect(hide)
	column.add_child(close)
	resized.connect(_layout)
	hide()


func _toggle_help() -> void:
	var reading := _body.text == LESSONS
	_heading.text = _report_title if reading else "How to play"
	_body.text = _report if reading else LESSONS
	_help.text = "How to play" if reading else "Scout report"
	_scroll.scroll_vertical = 0


func _layout() -> void:
	var height := 760.0 if size.y > size.x else 550.0
	_panel.size = (size - Vector2(40, 64)).min(Vector2(514, height))
	_panel.position = (size - _panel.size) / 2


static func can_guide(s: RunState) -> bool:
	return s.ruleset.id == Rulesets.V1 and s.prestige_generation == 0 and s.wave <= 6


func present(session: Session, details := "") -> void:
	_practice.visible = can_guide(session.view())
	var preview := session.run.preview
	var boss: String = preview.get("boss", "")
	_heading.text = "Wave %d  ·  %s" % [session.view().wave, boss if boss else "Scout report"]
	_report_title = _heading.text
	var kind: String = {"Vacuum": "vacuum", "Chonkinator": "boss"}.get(boss, "mouse")
	_icon.texture = Sheets.still(kind, 96)
	_body.text = report(session)
	if not details.is_empty():
		_body.text += "\n" + details
	_report = _body.text
	_help.text = "How to play"
	if _practice.visible and not preview.has("boss"):
		_toggle_help()
	_scroll.scroll_vertical = 0
	_layout()
	show()
	if _slide != null:
		_slide.kill()
	_panel.pivot_offset = _panel.size * Vector2(0.5, 1)
	_panel.scale = Vector2.ONE * 0.86
	_slide = create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_slide.tween_property(_panel, "scale", Vector2.ONE, 0.24)


## Use the Cannon's reach as a common scale when comparing rooms.
static func cannon_pads(floor: FloorState) -> Array[int]:
	var near: Array[int] = []
	for cell in floor.pads:
		if Board.covers_bed(floor, cell, "cannon"):
			near.append(cell)
	return near


static func chonkinator_prep(s: RunState) -> String:
	if s.ruleset.id != Rulesets.V1:
		return ""
	match s.wave:
		8:
			return "Chonkinator on wave 10. Guard the Nap Spot with a crewed defender."
		9:
			if s.consumables.get(Economy.LASER_POINTER, 0) <= 0:
				return "Chonkinator on wave 10. A Laser Pointer will be supplied."
			return "Chonkinator on wave 10. Keep your Laser Pointer ready."
		10:
			return "Chonkinator · Guard the bed. Use Laser Pointer when he’s in range."
	return ""


static func _chonkinator_in_range(s: RunState, boss: BossState) -> bool:
	if boss.floor < 0 or boss.cell < 0:
		return false
	var floor := s.floors[boss.floor]
	for post in floor.elements:
		if post.cell >= 0 and post.kitten >= 0:
			var reach := Board.weapon_range(post.kind, post.level)
			if reach > 0 and Board.distance(post.cell, boss.cell, floor.width) <= reach:
				return true
	return false


static func chonkinator_status(s: RunState, boss: BossState) -> String:
	var status := "Chonkinator · %d stamina" % boss.hp
	if boss.chase_left > 0:
		status += " · Chasing the dot"
	elif s.consumables.get(Economy.LASER_POINTER, 0) > 0:
		if boss.occupying:
			status += " · Tap Laser Pointer to stop the nap!"
		elif _chonkinator_in_range(s, boss):
			status += " · In range! Tap Laser Pointer, then Use"
		else:
			status += " · Save Laser Pointer for weapon range"
	return status


static func bed_guards(floor: FloorState, air_only := false) -> int:
	var count := 0
	for post in floor.elements:
		var weapon: Dictionary = Combat.WEAPONS.get(post.kind, {})
		if air_only and not weapon.get("hits_flying", false):
			continue
		if post.kitten >= 0 and Board.covers_bed(floor, post.cell, post.kind, post.level):
			count += 1
	return count


## Short enough for the wave banner. Check for an empty post before suggesting a new one.
static func bed_advice(s: RunState) -> String:
	var floor := s.floors[-1]
	var guards := bed_guards(floor)
	if guards > 0:
		return "1 bed guard" if guards == 1 else "%d bed guards" % guards
	var idle := idle_guard(floor)
	if not idle.is_empty():
		return idle
	if floor.has_lanes() and cannon_pads(floor).is_empty():
		return "Try a Ballista or Platform"
	return "Guard the bed!"


static func idle_guard(floor: FloorState) -> String:
	for post in floor.elements:
		if post.kitten < 0 and Board.covers_bed(floor, post.cell, post.kind, post.level):
			var traits: Dictionary = Economy.ELEMENTS[post.kind]
			var name: String = traits.get("label", post.kind)
			return "Crew the %s by the bed" % name.capitalize()
	return ""


static func report(session: Session) -> String:
	var s := session.view()
	var preview := session.run.preview
	var lines := PackedStringArray()
	var crew := 0
	for element in s.floors[-1].elements:
		if element.kitten >= 0 and Economy.is_manned(element.kind):
			crew += 1
	match preview.get("boss", ""):
		"Vacuum":
			lines.append("Charging slows your crew. Suction removes traps and drains comfort.")
			lines.append("Tap the glowing plug or Unplug as soon as the cord shows.")
		"Chonkinator":
			lines.append("He tramples obstacles and drains comfort once he reaches the bed.")
			lines.append(
				(
					"Use a Laser Pointer when he’s in range. He loses stamina chasing the dot."
					if s.consumables.get("laser_pointer", 0) > 0
					else "A Toy Workshop makes Laser Pointers to distract him."
				)
			)
		_:
			lines.append(_forecast(preview))
	var guards := bed_guards(s.floors[-1])
	if guards == 0:
		var advice := idle_guard(s.floors[-1])
		if not advice.is_empty():
			lines.append(advice + ". Select it and tap Crew.")
		elif s.floors[-1].has_lanes() and cannon_pads(s.floors[-1]).is_empty():
			lines.append(
				"The pads are far from the bed. Use a Yarn Ballista or build a Platform closer."
			)
		elif crew == 0:
			lines.append("No crew here. Place a defender on a gold ring and assign a kitten.")
		else:
			lines.append("The bed is exposed. Place or move a defender onto a gold ring.")
			if s.consumables.get(Economy.PLATFORM, 0) > 0:
				lines.append("No pad nearby? Build a Platform by the bed first.")
	elif guards == 1 and preview.has("boss"):
		lines.append("One kitten guards the bed. Try to get a second defender in range.")
	else:
		lines.append("Defenders in range of the bed  ·  %d" % guards)
	if crew > 0:
		if preview.has("boss") and s.consumables.get("power", 0) > 0 and s.ruleset.buff_stacking:
			var cap: int = Economy.CONSUMABLES.power.max_stacks
			lines.append("Stack up to %d Power. At 2s, use one more to refresh all stacks." % cap)
		lines.append(
			(
				"%d crewed posts  ·  %d Power  ·  %d Comfort items"
				% [crew, s.consumables.get("power", 0), s.consumables.get("comfort", 0)]
			)
		)
	if not preview.has("boss") and bed_guards(s.floors[-1], true) == 0:
		lines.append(
			(
				"Flyers skip traps. Use salmon nigiri in battle so every defender can hit them."
				if s.consumables.get("salmon_nigiri", 0) > 0 and crew > 0
				else "Flyers skip traps. A Sling or Yarn Ballista on a gold ring can guard the bed."
			)
		)
	if not s.history.is_empty():
		var last := s.history[-1]
		lines.append(
			"Wave %d  ·  %d repelled  ·  %d reached the bed" % [last.wave, last.kills, last.leaks]
		)
	return "\n\n".join(lines)


static func _forecast(preview: Dictionary) -> String:
	if not preview.has("count") and not preview.has("count_range"):
		var budget := "Wave budget %d. A bigger budget brings more or tougher visitors."
		return budget % preview.get("budget", 0) + "\nBuild a Ranger School to scout them."
	var types := PackedStringArray()
	if preview.has("count_range"):
		for kind: String in preview.types:
			types.append(Presentation.text_enemy(kind, "en"))
		return "Around %d–%d visitors\n" % preview.count_range + ", ".join(types)
	var counts: Dictionary[String, int] = {}
	for spawn: Dictionary in preview.schedule:
		var kind: String = spawn.kind
		counts[kind] = counts.get(kind, 0) + 1
	for kind: String in counts:
		types.append("%d × %s" % [counts[kind], Presentation.text_enemy(kind, "en")])
	return "%d visitors\n" % preview.count + "   ·   ".join(types)
