extends FlowContainer
## Resources and visitors share the space above the board. The tooltip keeps the full boss note.

signal held(event: InputEvent, description: String)

const CombatState = preload("res://sim/state/combat_state.gd")
const Plush = preload("res://game/view/plush.gd")
const Presentation = preload("res://tools/presentation.gd")
const Session = preload("res://game/session.gd")
const SheetIcon = preload("res://game/view/sheet_icon.gd")
const Sheets = preload("res://game/view/sheets.gd")
const TowerData = preload("res://definitions/tower.gd")

var portrait := false
var _last_scrap := -1
var _fish_icon := SheetIcon.new("fish", 44.0)
var _fish_count := Label.new()
var _scrap_icon := SheetIcon.new("scrap", 44.0)
var _scrap_count := Label.new()
var _comfort_icon := SheetIcon.new("nap_spot", 40.0)
var _comfort_bar := ProgressBar.new()
var _comfort_label := Label.new()
## The plate that shows the coming wave's budget between waves and the enemies left during one.
var _foes_plate: PanelContainer
var _fish_plate: PanelContainer
var _last_fish := -1
var _budget_icon := TextureRect.new()
var _budget_label := Label.new()
## The words under or beside the budget number: "wave budget" or "enemies left".
var _budget_words := Label.new()


func _init() -> void:
	add_theme_constant_override("v_separation", 4)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_comfort_icon.section_state = "cosy"
	_comfort_bar.max_value = TowerData.MAX_COMFORT
	_comfort_bar.show_percentage = false
	_comfort_bar.custom_minimum_size = Vector2(104, 12)
	_comfort_bar.clip_contents = true
	# A groove pressed into the felt: a dark plum rim, deepest along the top lip, and a padded
	# fill inset inside it with a light top edge and a shaded bottom edge.
	var track_back := StyleBoxFlat.new()
	track_back.bg_color = Color(0.78, 0.64, 0.68)
	track_back.set_corner_radius_all(6)
	track_back.set_border_width_all(1)
	track_back.border_width_top = 3
	track_back.border_color = Color(0.36, 0.2, 0.3, 0.9)
	var track_fill := StyleBoxFlat.new()
	track_fill.bg_color = Color(0.88, 0.55, 0.64)
	track_fill.set_corner_radius_all(5)
	track_fill.border_width_top = 2
	track_fill.border_width_bottom = 1
	track_fill.border_color = Color(1.0, 0.84, 0.87)
	track_fill.border_blend = true
	track_fill.expand_margin_top = -3.0
	track_fill.expand_margin_bottom = -1.0
	track_fill.expand_margin_left = -1.0
	track_fill.expand_margin_right = -1.0
	_comfort_bar.add_theme_stylebox_override("background", track_back)
	_comfort_bar.add_theme_stylebox_override("fill", track_fill)
	var comfort := VBoxContainer.new()
	comfort.add_theme_constant_override("separation", 0)
	comfort.alignment = BoxContainer.ALIGNMENT_CENTER
	comfort.mouse_filter = Control.MOUSE_FILTER_IGNORE
	comfort.add_child(_comfort_bar)
	comfort.add_child(_comfort_label)
	_fish_plate = _counter_plate([_fish_icon, _fish_count], "")
	_counter_plate(
		[_scrap_icon, _scrap_count],
		(
			"Scrap: made by the Cardboard Workshop. Upgrading from level 2 up and adding storage"
			+ " cost scrap, and demolishing an upgraded item gives its scrap back."
		)
	)
	_counter_plate(
		[_comfort_icon, comfort],
		(
			"Nap comfort: how calm the cat on the Nap Spot is. Each enemy that reaches it costs"
			+ " comfort, and the run is lost at 0. The comfort item restores it to full."
		)
	)
	_budget_icon.custom_minimum_size = Vector2(40, 38)
	_budget_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_budget_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_foes_plate = _counter_plate([_budget_icon, _budget_label, _budget_words], "")
	var heavier := Plush.bold()
	for label: Label in [_fish_count, _scrap_count, _budget_label, _comfort_label, _budget_words]:
		label.add_theme_color_override("font_color", Plush.INK)
		label.add_theme_font_override("font", heavier)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for small: Label in [_comfort_label, _budget_words]:
		small.add_theme_font_size_override("font_size", 12)
		small.add_theme_color_override("font_color", Color(Plush.INK, 0.72))
	# The counts keep one width, so the fish and scrap plates line up.
	for count: Label in [_fish_count, _scrap_count]:
		count.custom_minimum_size.x = 34.0
	_budget_icon.texture = Sheets.still("raccoon", 64)


func fit(tall: bool) -> void:
	portrait = tall
	for plate: Control in get_children():
		plate.tooltip_text = "" if tall else plate.accessibility_description
	_last_fish = -1
	_last_scrap = -1
	_budget_label.add_theme_font_size_override("font_size", 17 if portrait else 21)
	add_theme_constant_override("h_separation", 4 if portrait else 8)
	_budget_icon.custom_minimum_size.x = 32 if portrait else 40
	_budget_words.add_theme_font_size_override("font_size", 11 if portrait else 12)
	for icon: SheetIcon in [_fish_icon, _scrap_icon]:
		icon.custom_minimum_size.x = 40 if portrait else 44
	move_child(_foes_plate, 2 if portrait else 3)


func _counter_plate(parts: Array[Control], tip: String) -> PanelContainer:
	var lift := Plush.counter_plate(parts, tip)
	lift.gui_input.connect(_plate_hold.bind(lift))
	add_child(lift)
	return lift


## A phone has no hover, so holding a counter shows its note in the hint card.
func _plate_hold(event: InputEvent, plate: Control) -> void:
	held.emit(event, plate.accessibility_description)


func refresh(session: Session) -> void:
	var s := session.view()
	var scrap: int = s.stock.get("scrap", 0)
	if _last_fish < 0:
		var reward_key := "v1_preview.reward" if s.ruleset.descending else "r13_preview.reward"
		_fish_plate.accessibility_description = (
			"Spend fish to buy items, upgrade defenses or reroll the shop. "
			+ Presentation.text(reward_key, Presentation.DEFAULT_LOCALE)
		)
		_fish_plate.tooltip_text = "" if portrait else _fish_plate.accessibility_description
	if _last_fish >= 0 and s.fish != _last_fish:
		_fish_icon.flash("gained" if s.fish > _last_fish else "spent")
	if _last_scrap >= 0 and scrap != _last_scrap:
		_scrap_icon.flash("gained" if scrap > _last_scrap else "spent")
	if _last_fish != s.fish or _last_scrap != scrap:
		_last_fish = s.fish
		_last_scrap = scrap
		_fish_count.text = str(s.fish)
		_scrap_count.text = str(scrap)
		for count: Label in [_fish_count, _scrap_count]:
			var points := Plush.fit_text(
				Plush.bold(), count.text, 40 if portrait else 45, 17 if portrait else 21
			)
			count.add_theme_font_size_override("font_size", points)
	_comfort_bar.value = s.comfort
	_comfort_label.text = "Nap comfort %d" % s.comfort
	var budget: int = session.run.preview.get("budget", 0)
	var combat := session.phase() == "COMBAT" and s.combat != null
	_foes_plate.visible = combat or (session.phase() == "CONCLAVE" and budget > 0)
	if combat:
		var coming: int = maxi(s.combat.schedule.size() - s.combat.next, 0)
		var left := s.combat.enemies.size() + s.combat.bosses.size() + coming
		var full := enemies_left_text(s.combat, s.floors.size() - 1, coming)
		var note := _boss_note(s.combat, s.floors.size() - 1)
		_budget_label.text = str(left)
		var count_text := "enemy left" if left == 1 else "enemies left"
		_budget_words.text = count_text
		if note != "":
			_budget_words.text += "\nEntering" if note == "arriving" else "\nOther floor"
		_foes_plate.accessibility_description = (
			full + "\nEnemies left: those on the board plus those still to come this wave."
		)
	elif _foes_plate.visible:
		_budget_label.text = str(budget)
		_budget_words.text = "wave budget"
		_foes_plate.accessibility_description = (
			"Wave budget: the coming wave's total enemy strength. Each enemy takes a share by how"
			+ " tough it is, so a bigger budget means more enemies or harder ones."
		)
	_foes_plate.tooltip_text = "" if portrait else _foes_plate.accessibility_description


## The enemies-left counter. A boss is counted from the start of its wave but is drawn only on
## the newest floor, so while it is on its way in, or on an older floor, the counter says where it
## is instead of leaving a count with nothing on the board.
static func enemies_left_text(combat: CombatState, top_floor: int, coming: int) -> String:
	var left := combat.enemies.size() + combat.bosses.size() + coming
	var text := Presentation.text(
		"view_tip.enemies_left", Presentation.DEFAULT_LOCALE, {"count": left}
	)
	var note := _boss_note(combat, top_floor)
	return (
		text
		if note.is_empty()
		else (
			text
			+ " "
			+ Presentation.text("view_tip.enemies_left." + note, Presentation.DEFAULT_LOCALE)
		)
	)


static func _boss_note(combat: CombatState, top_floor: int) -> String:
	if not combat.enemies.is_empty():
		return ""
	var note := ""
	for body in combat.bosses:
		if body.floor < 0:
			return "arriving"
		if body.floor != top_floor:
			note = "below"
	return note
