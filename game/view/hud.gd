extends CanvasLayer
## The HUD: run status on top; below, storage and the shop for building, the selected
## structure's actions, and the session's other commands as buttons. It only reads state
## and sends commands through Session.submit, like every other client.

signal view_requested(view: String)
signal new_run_requested
signal guide_closed
signal command_sent
## A command was submitted: the command and its error code, empty when it was applied.
signal replied(command: Dictionary, error: String)
## Any HUD button was pressed (for the click sound).
signal button_pressed
## A storage item was picked to place ("" when cleared).
signal item_picked(kind: String)
## A consumable that needs a target tile was picked: its kind, floor and the cells it can go on.
signal use_picked(kind: String, floor_index: int, cells: Array[int])

const ScoutReport = preload("res://game/view/scout_report.gd")
const WaveNotes = preload("res://game/view/wave_notes.gd")
const Plush = preload("res://game/view/plush.gd")
const Sheets = preload("res://game/view/sheets.gd")
const PANEL_WIDTH := 246.0
## Fit a complete play area even in a small Retina window. Godot scales the canvas to pixels.
const DESKTOP_SIZE := Vector2i(1280, 800)
## Dark plum text on the cream felt plates.
const INK := Plush.INK
## Keep enough height between the counters and shop for the board on shorter portrait windows.
const PORTRAIT_SIZE := Vector2i(430, 940)
## Touch targets: Apple asks for 44 points, Android 48; list rows get a little more.
const TOUCH_MIN := 48.0
const PHONE_PANEL := 0.19
const PHONE_TOP := 174.0
const ResPath = preload("res://game/view/res_path.gd")
const ItemCard = preload("res://game/view/item_card.gd")
const Presentation = preload("res://tools/presentation.gd")
const WaveCounters = preload("res://game/view/wave_counters.gd")
const Board = preload("res://sim/board.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Economy = preload("res://sim/economy.gd")
const Guide = preload("res://game/guide.gd")
const TowerData = preload("res://definitions/tower.gd")
const Session = preload("res://game/session.gd")
const RunState = preload("res://sim/state/run_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Actors = preload("res://definitions/actors.gd")

## Commands the board, the hotbar and its pop-ups already cover, left out of the generic row.
const BOARD_OPS: Array[String] = [
	"place",
	"choose_floor",
	"buy",
	"reserve",
	"claim",
	"reroll",
	"upgrade",
	"assign",
	"relocate",
	"demolish",
	"pack_up",
	"toggle",
	"challenge",
	"challenge_dustball"
]
const MAX_BUTTONS := 12
## Short player tooltips for command buttons. Commands not listed fall back to their help copy.
const TIPS := {
	"start_wave": "Start the next wave. Enemies come in through the entrance.",
	"reroll": "Pay fish to replace every offer in the shop.",
	"expand_storage": "Spend scrap for more storage slots.",
	"pause": "Freeze the wave. Resume carries on from the same moment.",
	"resume": "Carry on with the paused wave.",
	"unplug": "Unplug the Vacuum now that its cord is showing.",
	"challenge": "Add an optional boss to the next wave for extra fish.",
	"challenge_dustball": "Add the Great Dustball to the next wave for extra fish.",
	"new_run": "Start a fresh run. The current one is replaced.",
	"save": "Save the run now.",
}
## The stations' full names, so a station never reads like a weapon of the same short id.
const STATION_NAMES := {
	"kitchen": "Kitchen",
	"cardboard": "Cardboard Workshop",
	"toy": "Toy Workshop",
	"academy": "Academy",
	"ranger": "Ranger School",
	"infirmary": "Infirmary",
}
const TOAST_SECONDS := 3.5
## What a player reads for the refusals the board's taps cause most; the command text in
## Presentation names cells and fields for agents.
const PLAYER_ERRORS := {
	"invalid_tile": "%s can't go on that tile: it isn't free to build on.",
	"invalid_attachment": "%s is a station, so it goes on a free station lot (a stitched square).",
	"not_a_pad": "%s is a weapon, so it goes on a green pad beside a lane, never on the lane.",
	"not_a_lane": "%s goes on a lane, where enemies walk, not on a pad.",
}

## Plain names for the phases, shown in the status line.
const PHASE_NAMES := {
	"CONCLAVE": "Build phase",
	"COMBAT": "Wave under way",
	"FLOOR_CHOICE": "Choose a floor",
	"FAILURE": "Defeat: the Nap Spot lost its calm",
	"VICTORY": "Victory: the tower held",
}

var session: Session
var picked := ""
## The command waiting for a target tile (a consumable's use or a move), without its cell, or empty.
var using: Dictionary = {}
var selected: ElementState = null
var shown_floor := -1
## One set of legal actions shared by all controls in this refresh.
var _actions: Array = []
var crew := preload("res://game/view/crew_picker.gd").new()
var _status := Label.new()
var _counters := WaveCounters.new()
## The wave and phase line with the campaign's wave dots under it.
var _title := PanelContainer.new()
var _track := Control.new()
var notes := WaveNotes.new()
var _icons: Dictionary[String, Texture2D] = {}
var _toast := Label.new()
## Seconds the refusal text has been showing; it fades out after TOAST_SECONDS.
var _toast_age := 0.0
var _card := Label.new()
var _hold := 0
var _held := false
var _panel := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _shelf: ScrollContainer
var _shelf_offset := 0
var _shelf_phase := ""
## The pop-up's felt frame. It holds the scroll, so rows scroll inside its border, not over it.
var _popup := PanelContainer.new()
## On a phone the commands that must always be in reach (start wave, pause, the views and the
## speeds) sit here, below the scrolling shop.
var _dock := VBoxContainer.new()
## The hotbar along the bottom: storage (or, in a wave, the items to use), start wave and speeds.
var _hotbar := PanelContainer.new()
## The views, top right on a desktop (in the hotbar on a phone).
var _views := HBoxContainer.new()
var _views_plate := PanelContainer.new()
## The pop-up the build phase shows: "shop", "pack" (pack up), "challenges", or "" for none. Its
## hotbar tile opens and closes it.
var tab := "shop"
var coaching := false
const PACK_PAGE := 12
var _pack_page := 0
## A hotbar tile's side, and the hotbar's height with a row of named tiles (desktop, phone).
const TILE := 72.0
const TILE_PHONE := 52.0
## Pop-up tiles are larger than hotbar tiles, as in the mockup (desktop, phone).
const POP_TILE := Vector2(1.27, 1.5)
var _pop := 1.0
## The gap between hotbar tiles.
const TRAY_GAP := 4.0
const HOTBAR_HEIGHT := 132.0
const HOTBAR_HEIGHT_PHONE := 226.0
const VIEWS_WIDTH := 84.0
## A desktop hotbar's least width, so it keeps its shape with few or no tiles.
## A desktop view tile's least size.
const VIEW_TILE := Vector2(VIEWS_WIDTH, 72.0)
## The column keeps its bottom rows (start wave, speeds) in view until the player scrolls up.
var _at_bottom := false
var _shown_key := ""
## The storage rows shown this build phase, in the order they appeared.
var _storage_rows: Array[String] = []
var _boss_hint := ""
var _wave_items: Array[String] = []
var _clocks: Dictionary[String, Label] = {}
## Whether the window is laid out as a phone (portrait), and whether it has been laid out at all.
var portrait := false
var _wide_phone := false
var _laid_out := false
## The logical size the desktop window was last laid out at.
var _desktop_size := Vector2i.ZERO
## The unsafe margins of the screen in logical units (notch, rounded corners, home bar): x top,
## y bottom, z left, w right. Zero on a desktop. Backgrounds run full-bleed, controls stay inside.
var safe := Vector4.ZERO
## Review aid: a fixed safe area in units (top, bottom, left, right) in place of the device's.
var safe_override := Vector4(-1, -1, -1, -1)
## The view on screen ("tower", "floor" or "wave"), so the view buttons can show where we are.
var view := "wave":
	set(value):
		# A wave started from this view already rebuilt the controls when the click landed.
		if (
			value == view
			and view == "wave"
			and session != null
			and session.phase() == "COMBAT"
			and _shown_key == _action_key(session.view())
		):
			return
		view = value
		if session != null:
			# Stations are placed and changed in the floor view only, so nothing station-shaped
			# stays picked or selected when the wave view comes up.
			if view == "wave":
				if not picked.is_empty() and EconomyData.is_station(picked):
					picked = ""
					item_picked.emit("")
				if selected != null and EconomyData.is_station(selected.kind):
					selected = null
			_rebuild()


func _init() -> void:
	add_child(notes)
	# The counters are felt plates, each a picture and its number; they stack down the top left
	# on a desktop and wrap across the top of a phone.
	_counters.held.connect(_hold_input)
	add_child(_counters)
	# The wave and phase head the screen, with a dot for every wave of the campaign below them.
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", 0)
	_title.add_theme_stylebox_override("panel", Plush.plate(0.95, 10.0))
	_title.add_child(stack)
	_title.mouse_filter = Control.MOUSE_FILTER_PASS
	_title.accessibility_description = (
		"Wave: how far the campaign has come, out of its last wave; a dot for each wave.\n"
		+ "Phase: the build phase between waves, or the wave under way."
	)
	_title.gui_input.connect(_hold_input.bind(_title.accessibility_description))
	add_child(_title)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Near-white with a soft plum edge, as in the approved mockup.
	_status.add_theme_color_override("font_color", Color(1.0, 0.97, 0.93))
	_status.add_theme_color_override("font_outline_color", Color(0.36, 0.22, 0.32, 0.5))
	_status.add_theme_constant_override("outline_size", 3)
	_status.add_theme_font_override("font", Plush.bold())
	stack.add_child(_status)
	_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_track.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_track.draw.connect(func() -> void: WaveNotes.draw_track(_track, session, portrait))
	stack.add_child(_track)
	_toast.add_theme_font_size_override("font_size", 18)
	_toast.add_theme_font_override("font", Plush.bold())
	_outline(_toast)
	# A refusal can run long, so it wraps inside a plate over the board instead of off the window.
	_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_left = -300.0 - panel_width() * 0.5
	_toast.offset_right = 300.0 - panel_width() * 0.5
	_toast.offset_top = 124.0
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast)
	_card.add_theme_font_size_override("font_size", 18)
	_card.custom_minimum_size = Vector2(300, 0)
	_card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card.add_theme_stylebox_override("normal", Plush.plate(0.96, 12.0))
	_card.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_card.visible = false
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_card)
	_card.z_index = 10
	var scroll := _scroll
	var bar := scroll.get_v_scroll_bar()
	Plush.stitch_track(bar)
	var follow := func() -> void:
		if _at_bottom:
			scroll.scroll_vertical = int(bar.max_value)
	bar.changed.connect(follow)
	var track := func(value: float) -> void: _at_bottom = value >= bar.max_value - bar.page - 1.0
	bar.value_changed.connect(track)
	_views.add_theme_constant_override("separation", 6)
	_views.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_views_plate.add_theme_stylebox_override("panel", Plush.plate(0.96, 6.0))
	_views_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_views_plate.add_child(_views)
	add_child(_views_plate)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_popup.add_theme_stylebox_override("panel", Plush.plate(0.96, 8.0))
	_popup.mouse_filter = Control.MOUSE_FILTER_PASS
	_popup.add_child(scroll)
	add_child(_popup)
	_dock.add_theme_constant_override("separation", 6)
	_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hotbar.add_theme_stylebox_override("panel", Plush.plate(0.96, 8.0))
	_hotbar.mouse_filter = Control.MOUSE_FILTER_STOP
	_hotbar.visible = false
	_hotbar.add_child(_dock)
	add_child(_hotbar)
	# The pop-up's buttons sit together on one plate, sized to them.
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(column)
	var backdrop := PanelContainer.new()
	backdrop.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(backdrop)
	_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(_panel)
	_panel.theme = Plush.button_theme()
	_dock.theme = _panel.theme
	var modal := CanvasLayer.new()
	modal.layer = 81
	add_child(modal)
	modal.add_child(crew)
	crew.chosen.connect(_send)


## View buttons sit above the field. The bottom corner holds Scout and sound.
func panel_width() -> float:
	return 0.0 if portrait else 106.0


func insets() -> Vector2:
	if portrait:
		var panel := _phone_panel_height() + 20.0 if _popup.visible else 0.0
		var live := session != null and session.phase() in ["COMBAT", "PAUSED"]
		var bar := 136.0 if live and _wave_items.is_empty() else HOTBAR_HEIGHT_PHONE
		return Vector2(safe.w, panel + bar + 24.0 + safe.y)
	return Vector2(safe.w, HOTBAR_HEIGHT + 12.0 + safe.y)


## The height of the status bar at the top.
func top_height() -> float:
	if _wide_phone:
		return 128.0 + safe.x
	return (PHONE_TOP if portrait else 74.0) + safe.x


## What covers the bottom left of the window: the phone panel.
func bottom_cover() -> float:
	return insets().y if portrait else 0.0


func _phone_panel_height() -> float:
	var height := roundf(get_viewport().get_visible_rect().size.y * PHONE_PANEL)
	if tab == "guide":
		return maxf(208.0, height)
	return maxf(204.0, height) if selected != null else height


## A button's width in the pop-up: one column on desktop (clear of its scrollbar), two on a phone.
func _column_width() -> float:
	if portrait:
		return floorf((get_viewport().get_visible_rect().size.x - 64.0) * 0.5)
	return PANEL_WIDTH - 28.0


## Portrait windows span the hotbar across the screen. Desktop windows centre it.
func fit_window() -> void:
	var window := get_window()
	var tall := window.size.y > window.size.x
	var old_safe := safe
	safe = _safe_area(window)
	var desktop_size := window.size
	if tall == portrait and _laid_out and safe == old_safe and desktop_size == _desktop_size:
		return
	_laid_out = true
	portrait = tall
	_desktop_size = desktop_size
	# Content scales by canvas items and expands to the window's shape, so nothing is cropped.
	# A phone is scaled so a unit is a point; a desktop window is laid out at DESKTOP_SIZE.
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = PORTRAIT_SIZE if portrait else DESKTOP_SIZE
	var size := get_viewport().get_visible_rect().size
	_card.position = (
		Vector2((size.x - 300) / 2, 170)
		if portrait
		else Vector2(size.x - 330 - VIEWS_WIDTH - 12, 70)
	)
	_wide_phone = portrait and size.x - safe.z - safe.w >= 630.0
	_title.tooltip_text = "" if portrait else _title.accessibility_description
	_counters.fit(portrait)
	_status.add_theme_font_size_override("font_size", 16 if portrait else 21)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_constant_override("line_spacing", -2)
	_track.queue_redraw()
	var edge := 8.0 if portrait else 16.0
	_counters.position = Vector2(edge + safe.z, 10.0 + safe.x)
	_counters.size = (
		Vector2(size.x - edge * 2.0 - safe.z - safe.w, 0.0)
		if portrait
		else Vector2(PANEL_WIDTH, 0.0)
	)
	_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_title.offset_top = (118.0 if portrait else 12.0) + safe.x
	_title.custom_minimum_size.x = minf(size.x - safe.z - safe.w - 24, 408 if portrait else 510)
	_title.offset_left = -_title.custom_minimum_size.x * 0.5
	_title.offset_right = -_title.offset_left
	if _wide_phone:
		_title.offset_top = 62.0 + safe.x
		_title.offset_left = 8.0 + safe.z - size.x * 0.5
		_title.offset_right = size.x * 0.5 - safe.w - 216.0
	_title.offset_bottom = _title.offset_top
	# The hotbar sits at the bottom centre (across a phone); the pop-up stands on it.
	_hotbar.set_anchors_and_offsets_preset(
		Control.PRESET_BOTTOM_WIDE if portrait else Control.PRESET_CENTER_BOTTOM
	)
	_hotbar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hotbar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hotbar.offset_bottom = -12.0 - safe.y
	_hotbar.offset_top = _hotbar.offset_bottom
	if portrait:
		_hotbar.offset_left = 8.0 + safe.z
		_hotbar.offset_right = -8.0 - safe.w
	_popup.set_anchors_and_offsets_preset(
		Control.PRESET_BOTTOM_WIDE if portrait else Control.PRESET_CENTER_BOTTOM
	)
	_popup.grow_horizontal = Control.GROW_DIRECTION_BOTH
	if portrait:
		_popup.offset_left = 8.0 + safe.z
		_popup.offset_right = -8.0 - safe.w
	_views_plate.visible = not portrait and _hotbar.visible
	_views_plate.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_views_plate.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_views_plate.offset_right = -12.0 - safe.w
	_views_plate.offset_left = _views_plate.offset_right
	_views_plate.offset_top = 12.0 + safe.x
	_at_bottom = false
	_scroll.scroll_vertical = 0
	_fit_popup()
	var half := minf(300.0, size.x * 0.5 - 16.0)
	_toast.offset_left = -half
	_toast.offset_right = half
	_toast.offset_top = top_height() + 2.0
	_toast.add_theme_font_size_override("font_size", 17)
	if session != null:
		_shown_key = ""
		_rebuild()


## Stands the pop-up on the hotbar, as tall as its rows up to a cap. Over the cap it stops at the
## last whole line of a row (offers share one row), in whole pixels, so the scroll reaches the end.
func _fit_popup() -> void:
	var view_size := get_viewport().get_visible_rect().size
	var cap := _phone_panel_height() if portrait else view_size.y * 0.49
	var frame := _popup.get_theme_stylebox("panel").get_minimum_size().y
	var wanted := _panel.get_parent_control().get_combined_minimum_size().y + frame
	# Never so short that a pop-up shows only its heading: the first line of tiles always fits.
	for first: Node in _panel.get_children():
		if first.is_queued_for_deletion() or first.get_child_count() < 2:
			continue
		var lead := first.get_child(1) as Control
		cap = maxf(cap, (first as Control).position.y + lead.get_rect().end.y + frame)
		break
	var whole := frame
	for row: Node in _panel.get_children():
		for part: Node in row.get_children():
			var end := (row as Control).position.y + (part as Control).get_rect().end.y
			whole = maxf(whole, end + frame if end + frame <= cap else whole)
	cap = whole if wanted > cap and whole > frame else cap
	var bottom := -12.0 - safe.y - (_hotbar.size.y + 10.0 if _hotbar.visible else 0.0)
	# Keep the middle of the board clear while browsing the shop.
	if not portrait:
		_popup.offset_left = 16.0 + safe.z - view_size.x * 0.5
		_popup.offset_right = _popup.offset_left + PANEL_WIDTH
	_popup.offset_bottom = roundf(bottom)
	_popup.offset_top = roundf(bottom) - ceilf(minf(wanted, cap))


## Whether this is a phone or tablet. Review aid: CAT_TOWER_MOBILE=1 pretends so on a desktop.
var force_mobile := false


func is_mobile() -> bool:
	return force_mobile or OS.has_feature("mobile")


## The device's unsafe margins in logical units (top, bottom, left, right). The display's safe
## area is in screen pixels; a window that fills the screen maps one to the other by its scale.
func _safe_area(window: Window) -> Vector4:
	if safe_override.x >= 0.0:
		return safe_override
	if not is_mobile():
		return Vector4.ZERO
	var screen := DisplayServer.screen_get_size(window.current_screen)
	var area := DisplayServer.get_display_safe_area()
	if screen.x <= 0 or screen.y <= 0 or area.size == Vector2i.ZERO:
		return Vector4.ZERO
	var units := get_viewport().get_visible_rect().size
	var to_units := Vector2(units.x / float(screen.x), units.y / float(screen.y))
	return Vector4(
		maxf(area.position.y, 0) * to_units.y,
		maxf(screen.y - area.end.y, 0) * to_units.y,
		maxf(area.position.x, 0) * to_units.x,
		maxf(screen.x - area.end.x, 0) * to_units.x,
	)


func bind(p_session: Session) -> void:
	session = p_session
	_rebuild()


## Shows a short message in the toast line.
func toast(text: String) -> void:
	_toast.text = text
	_toast_age = 0.0


## Drops whatever is picked or selected: Escape does this.
func cancel() -> void:
	if crew.visible:
		crew.hide()
		return
	picked = ""
	using = {}
	selected = null
	item_picked.emit("")
	use_picked.emit("", 0, [] as Array[int])
	_rebuild()


func select_element(element: ElementState) -> void:
	selected = element
	# The selection's panel is at the top of the column, so show it instead of the bottom rows.
	if element != null:
		_at_bottom = false
		_scroll.scroll_vertical = 0
	_rebuild()


func _outline(label: Label) -> void:
	label.add_theme_color_override("font_outline_color", Plush.OUTLINE)
	label.add_theme_constant_override("outline_size", 6)


## In portrait combat the space above the board is clear. On desktop keep
## the visitor in the corner beside the dock, or above the open shop.
func _notes_area() -> Rect2:
	if view != "wave" or not _toast.text.is_empty():
		return Rect2()
	var area := get_viewport().get_visible_rect().size
	var x := 16.0 + safe.z
	if session.phase() == "FLOOR_CHOICE":
		var width := minf(516, area.x - 32 - safe.z - safe.w)
		return Rect2((area.x - width) * 0.5, (169 if portrait else 88) + safe.x, width, 64)
	if session.phase() in ["COMBAT", "PAUSED"]:
		if portrait:
			var width := minf(358, area.x - 32 - safe.z - safe.w)
			if area.y - safe.x - safe.y - area.x * 0.55 > (510 if _wide_phone else 565):
				return Rect2((area.x - width) * 0.5, top_height() + 6, width, 76)
		elif _hotbar.position.x > x + 262:
			return Rect2(x, area.y - 110 - safe.y, 252, 86)
	if not portrait and session.phase() == "CONCLAVE" and _popup.visible and selected == null:
		var y := _popup.position.y - 90
		if y > _counters.position.y + _counters.size.y + 6:
			return Rect2(x, y, PANEL_WIDTH, 78)
	return Rect2()


func _process(delta: float) -> void:
	if session == null:
		return
	_fit_popup()
	_toast_age += delta
	if _toast_age > TOAST_SECONDS and not _toast.text.is_empty():
		_toast.text = ""
	notes.refresh(session, _notes_area())
	var s := session.view()
	_counters.refresh(session)
	_refresh_clocks(s)
	var status := (
		"Floor %d  ·  Wave %d of %d  ·  %s"
		% [_floor() + 1, s.wave, s.last_wave(), PHASE_NAMES.get(session.phase(), session.phase())]
	)
	if session.phase() == "COMBAT" and s.last_wave() >= 100:
		status = (
			"Floor %d  ·  Wave %d of %d  ·  %d×"
			% [_floor() + 1, s.wave, s.last_wave(), session.speed]
		)
	if view == "tower":
		var cleared := (s.wave - 1) / TowerData.WAVES_PER_FLOOR
		status = "Your tower  ·  %d floors reclaimed" % cleared
		if cleared == 1:
			status = "Your tower  ·  1 floor reclaimed"
	if session.phase() == "FLOOR_CHOICE" and view == "wave":
		status = "Floor %d reclaimed! Pick the next room below" % s.floors.size()
		if s.ruleset.descending and not s.stored_levels.is_empty():
			status = "Floor %d clear! Defenders packed for free" % s.floors.size()
	if session.phase() == "CONCLAVE" and view == "wave":
		var moving: bool = selected != null and using.get("op") == "relocate"
		if Board.weapon_range(selected.kind if moving else picked, 0) > 0:
			status = "Gold rings cover the bed"
			if not session.run.preview.has("boss"):
				status = "Path steps in reach  ·  Gold guards the bed"
				if (selected.kind if moving else picked) in ["sling", "ballista"]:
					status = "Catch flyers! Gold rings guard the bed"
		elif using.get("kind") == EconomyData.PLATFORM:
			status = "Platform · Gold paws are near the bed"
		elif picked == EconomyData.RUG:
			status = "Arrow Rug · Pick a tile, then aim"
		elif not picked.is_empty():
			status = "Place %s on a lit tile" % _name(picked)
		elif session.run.preview.has("boss"):
			status = _boss_hint
		elif s.wave == 1:
			status = _opening_hint(s)
		elif portrait and not s.history.is_empty() and not notes.details.is_empty():
			var last := s.history[-1]
			status = "Wave %d  ·  %d got through last time  ·  Scout" % [s.wave, last.leaks]
	if session.phase() == "COMBAT" and s.combat.boss != null and not s.combat.boss.defeated:
		var boss := s.combat.boss
		if boss.stage == "cord_exposed":
			status = "Cord exposed! Unplug the Vacuum"
		elif boss.kind == "boss":
			status = "Chonkinator · %d stamina" % boss.hp
			if boss.chase_left > 0:
				status += " · Chasing the dot"
			elif s.consumables.get("laser_pointer", 0) > 0:
				status += " · Use the laser!"
		elif boss.is_vacuum():
			status = "Vacuum · %s · %d stamina" % [boss.stage.capitalize(), boss.hp]
			if boss.hp <= 0:
				status = "Hold on! Unplug after suction"
			elif notes.visible:
				match boss.stage:
					"approach":
						status = (
							"Vacuum approaching · Use Power!"
							if s.consumables.get("power", 0) > 0 and s.buff_until("power") <= s.tick
							else "The Vacuum is approaching"
						)
					"charging":
						status = "Charging · Your crew fires more slowly"
					"suction":
						status = "Suction · Watch your nap comfort!"
		if boss.hp > 0 and ItemCard.refresh_power(s):
			status = "Power fading · Tap Power to refresh!"
	if coaching and view == "wave" and s.wave == 1 and session.phase() == "COMBAT":
		status = "Kittens fire automatically  ·  Watch comfort"
	if coaching and s.wave == 2 and session.phase() == "CONCLAVE":
		coaching = false
		toast(
			(
				"Wave 1 clear! Shop or upgrade a defender."
				if portrait
				else "Wave 1 clear! Spend fish in the shop or tap a defender to upgrade."
			)
		)
	if status != _status.text:
		_status.text = status
		_track.queue_redraw()
	if _action_key(s) != _shown_key:
		_rebuild()


func _action_key(s: RunState) -> String:
	if s.combat == null:
		return "%s|%d|%s" % [session.phase(), s.fish, s.shop]
	# Fish awards change the counter, but never the wave's usable items.
	var key := "%s|%d" % [session.phase(), s.consumables.hash()]
	if s.consumables.get("comfort", 0) > 0:
		key += "|%s" % (s.comfort < TowerData.MAX_COMFORT)
	if s.combat.boss != null:
		var boss := s.combat.boss
		key += "|%s|%d|%s|%s" % [boss.stage, boss.floor, boss.chase_left > 0, boss.defeated]
	return key


func _opening_hint(s: RunState) -> String:
	if not picked.is_empty():
		return "Place %s on a lit tile" % _name(picked)
	var empty := ""
	for element in s.floors[-1].elements:
		if EconomyData.is_manned(element.kind):
			if element.kitten >= 0:
				return "Kitten on duty! Start wave 1"
			empty = element.kind
	if not empty.is_empty():
		return "Select %s to assign a kitten" % _name(empty)
	if s.inventory.get("cannon", 0) > 0:
		return "Protect the nap! Pick a Cannon below"
	return "Pick a defender to protect the nap"


func _row() -> HFlowContainer:
	var row := HFlowContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(row)
	return row


## Adds a button. Its tooltip (hover, or press and hold on touch) is tip, else the command's
## tip (TIPS, then the command help copy).
func _button(
	row: Control,
	text: String,
	action: Callable,
	disabled: bool = false,
	icon_op: String = "",
	tip: String = ""
) -> void:
	var button := Button.new()
	button.text = text
	if tip.is_empty():
		tip = TIPS.get(icon_op, "")
	if tip.is_empty() and not icon_op.is_empty():
		tip = Presentation.text("clarity_help.command." + icon_op, Presentation.DEFAULT_LOCALE)
	button.accessibility_description = tip
	button.tooltip_text = "" if portrait else tip
	button.gui_input.connect(_hold_input.bind(tip))
	action = _unless_held.bind(action)
	var icon := _command_icon(icon_op)
	if icon != null:
		button.icon = icon
	button.disabled = disabled
	button.custom_minimum_size = Vector2(0, TOUCH_MIN if portrait or is_mobile() else 44.0)
	# Every button spans the column and wraps a long label, so rows never reflow as labels
	# change between screens.
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size.x = _column_width()
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	button.pressed.connect(button_pressed.emit)
	row.add_child(button)


## The small badge for a command (art/export/app/command_icons), or null when there is none.
func _command_icon(op: String) -> Texture2D:
	if op.is_empty():
		return null
	if _icons.has(op):
		return _icons[op]
	var path := ResPath.of("art/export/app/command_icons/cmd_%s@2x.png" % op)
	var image: Image = ResPath.load_image(path)
	var texture: Texture2D = null
	if image != null:
		image.resize(32, 32, Image.INTERPOLATE_LANCZOS)
		texture = ImageTexture.create_from_image(image)
	_icons[op] = texture
	return texture


func _floor() -> int:
	var live := session.view().floors.size() - 1
	return live if shown_floor < 0 else mini(shown_floor, live)


func _rebuild() -> void:
	if crew.visible and (selected != crew._post or session.phase() != "CONCLAVE"):
		crew.hide()
	_card.visible = false
	var s := session.view()
	if tab == "guide" and (s.wave != 1 or view != "wave" or session.phase() != "CONCLAVE"):
		tab = "shop"
	_shown_key = _action_key(s)
	_clocks.clear()
	if s.phase != "COMBAT":
		_wave_items.clear()
	var kept_scroll := _scroll.scroll_vertical
	for child in _panel.get_children():
		child.queue_free()
	for child in _dock.get_children():
		child.queue_free()
	for child in _views.get_children():
		child.queue_free()
	var map_only := view == "tower" and session.phase() not in ["COMBAT", "PAUSED"]
	_counters.visible = not map_only or portrait
	_hotbar.visible = session.phase() != "FLOOR_CHOICE" or view != "wave"
	_views_plate.visible = not portrait and _hotbar.visible
	if not _hotbar.visible:
		_popup.hide()
		return
	var conclave := session.phase() == "CONCLAVE" and not map_only
	if conclave and session.run.preview.has("boss"):
		_boss_hint = "%s · %s" % [session.run.preview.boss, ScoutReport.bed_advice(s)]
	_actions = [] if map_only else session.actions(true, _floor())
	# The hotbar: tiles, then the main button and speeds (beside them, or under them on a phone).
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dock.add_child(bar)
	# One row of tiles that scrolls sideways when it is wider than the window.
	if s.phase != _shelf_phase:
		_shelf_phase = s.phase
		_shelf_offset = 0
	var shelf := ScrollContainer.new()
	_shelf = shelf
	shelf.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	shelf.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	shelf.mouse_filter = Control.MOUSE_FILTER_PASS
	bar.add_child(shelf)
	# Room above and to the right of the tiles, so the count badges on their corners show whole.
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_top", 9)
	pad.add_theme_constant_override("margin_right", 7)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shelf.add_child(pad)
	var tray := HBoxContainer.new()
	tray.add_theme_constant_override("separation", int(TRAY_GAP))
	tray.alignment = (BoxContainer.ALIGNMENT_CENTER if portrait else BoxContainer.ALIGNMENT_BEGIN)
	tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(tray)
	var controls := VBoxContainer.new()
	controls.add_theme_constant_override("separation", 6)
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if portrait:
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_dock.add_child(controls)
		_hotbar.custom_minimum_size.x = 0.0
	else:
		if conclave:
			bar.add_child(_separator())
		controls.custom_minimum_size.x = 170.0
		bar.add_child(controls)
		# A steady width: tiles from the left, controls at the right; a long row widens it.
		bar.alignment = BoxContainer.ALIGNMENT_END
		shelf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_hotbar.custom_minimum_size.x = 0.0
		_hotbar.offset_left = 0.0
		_hotbar.offset_right = 0.0
	if conclave:
		var offers := 0
		for kind in s.shop:
			offers += 0 if kind.is_empty() else 1
		var packs := _pack_ups(s)
		var dares := _challenges()
		# A pop-up with nothing left in it (the last pack up done) gives way to the shop.
		if (tab == "pack" and packs.is_empty()) or (tab == "challenges" and dares.is_empty()):
			tab = "shop"
		_tab_tile(
			tray, "shop", "Shop", "buy", offers, "Open or close the shop: buy, reserve and reroll."
		)
		if not packs.is_empty():
			var pack_tip := "Open or close Pack up: store a weapon or trap from an earlier floor."
			_tab_tile(tray, "pack", "Pack up", "pack_up", packs.size(), pack_tip)
		if not dares.is_empty():
			var dare_tip := "Open or close the challenges: add an optional boss for extra fish."
			_tab_tile(tray, "challenges", "Challenges", "challenge", dares.size(), dare_tip)
		tray.add_child(_separator())
		_build_panels(s.fish, packs, dares)
		_storage_tiles(tray, s)
	else:
		_storage_rows.clear()
		if s.phase == "COMBAT":
			_battle_items(tray, s)
	# The cord adds a second action beside Pause without shifting the items or speed keys.
	var primary := HBoxContainer.new()
	primary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	controls.add_child(primary)
	var unplug := _actions.has({"op": "unplug"})
	var row: Container = _row()
	for action: Dictionary in _actions:
		var op: String = action.op
		if op == "step_ticks" or BOARD_OPS.has(op) or (op == "use" and s.phase == "COMBAT"):
			continue
		var use_kind: String = action.get("kind", "")
		# Nothing held, nothing to use.
		var held_count: int = s.consumables.get(use_kind, 0)
		if op == "use" and held_count <= 0:
			continue
		if op == "use":
			var pick := _pick_use.bind(action) if action.has("cells") else _send.bind(action)
			_tile(
				tray,
				_name(use_kind),
				Sheets.still(use_kind, 64),
				pick,
				false,
				"×%d" % held_count,
				_item_description(use_kind),
				false,
				_label(action)
			)
		elif op in ["start_wave", "pause", "resume", "unplug"]:
			_button(
				primary, _label(action).capitalize(), _send.bind(action), false, op, _op_tip(op)
			)
			var main_button: Button = primary.get_child(-1)
			main_button.set_meta("label", _label(action))
			main_button.custom_minimum_size = Vector2(0.0, TOUCH_MIN if portrait else 60.0)
			main_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if not unplug or op == "unplug":
				Plush.primary(main_button)
			var small := unplug and not portrait
			main_button.add_theme_font_size_override("font_size", 16 if small else 20)
			Plush.centre_group(main_button, 0.0 if small else 30.0 if portrait else 34.0)
		# In the build phase the rest (such as expand storage) costs fish, so it sits with the shop.
		elif not conclave or tab == "shop":
			_button(row, _label(action), _send.bind(action), false, op, _op_tip(op))
	primary.visible = primary.get_child_count() > 0
	_size_tray(shelf, pad)
	shelf.visible = tray.get_child_count() > 0
	var views: Dictionary[String, String] = {
		"tower": "See every floor of the tower.",
		"floor": "Manage stations on a reclaimed floor.",
		"wave": "Place weapons and watch the wave on the floor under attack."
	}
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if portrait:
		_dock.add_child(line)
	var holder: Container = (line as Container) if portrait else (_views as Container)
	for name_of_view in views:
		var show_view := view_requested.emit.bind(name_of_view)
		_button(holder, "%s view" % name_of_view, show_view, false, "", views[name_of_view])
		var tab: Button = holder.get_child(holder.get_child_count() - 1)
		tab.set_meta("label", tab.text)
		tab.icon = _view_icon(name_of_view)
		tab.text = name_of_view.capitalize() if not portrait or _wide_phone or map_only else ""
		tab.accessibility_name = name_of_view.capitalize()
		tab.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tab.vertical_icon_alignment = (
			VERTICAL_ALIGNMENT_CENTER if portrait else VERTICAL_ALIGNMENT_TOP
		)
		tab.add_theme_constant_override("icon_max_width", 40 if portrait else 32)
		tab.autowrap_mode = TextServer.AUTOWRAP_OFF
		tab.add_theme_font_size_override("font_size", 14)
		tab.add_theme_font_override("font", Plush.bold())
		tab.custom_minimum_size = (
			Vector2(0.0, TOUCH_MIN) if portrait and not map_only else VIEW_TILE
		)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for state: String in ["normal", "hover", "pressed"]:
			tab.add_theme_stylebox_override(state, Plush.fabric())
		for colour: String in ["font_color", "font_hover_color", "font_pressed_color"]:
			tab.add_theme_color_override(colour, INK)
		if portrait and not tab.text.is_empty():
			Plush.centre_group(tab, 40.0)
		if view == name_of_view:
			_light(tab)
			tab.add_child(Plush.ring(Color(0.94, 0.52, 0.56)))
	if map_only:
		_popup.hide()
		_hotbar.visible = portrait
		bar.hide()
		controls.hide()
		if not portrait:
			line.free()
		return
	# Portrait keeps the speed keys compact so the view buttons get the extra width.
	var speeds := line
	if not portrait:
		controls.add_child(speeds)
	for speed: int in [1, 2, 4]:
		_button(
			speeds,
			"x%d" % speed,
			_send.bind({"op": "set_speed", "speed": speed}),
			false,
			"",
			(
				"Play waves at %d times normal speed." % speed
				+ (" (current)" if speed == session.speed else "")
			),
		)
		var added: Button = speeds.get_child(speeds.get_child_count() - 1)
		added.icon = null if portrait else Plush.speed_icon(speed)
		added.set_meta("label", added.text + (" (current)" if speed == session.speed else ""))
		added.text = "%d×" % speed if portrait else ""
		added.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		added.custom_minimum_size = Vector2.ONE * TOUCH_MIN if portrait else Vector2(0, 32)
		Plush.speed_key(added, speed == session.speed, portrait)
	# Starting over sits below everything else, well away from the shop's reroll, so a click
	# aimed at one never lands on the other.
	if session.phase() in ["FAILURE", "VICTORY"]:
		_button(_row(), "new run", new_run_requested.emit, false, "new_run")
	var has_rows := false
	for child in _panel.get_children():
		if not child.is_queued_for_deletion() and child.get_child_count() > 0:
			has_rows = true
	_popup.visible = (
		view != "tower" and has_rows and (not conclave or not tab.is_empty() or selected != null)
	)
	_scroll.set_deferred("scroll_vertical", kept_scroll)


## A thin stitched line between groups in the hotbar.
func _separator() -> Control:
	var line := VSeparator.new()
	var stitch := StyleBoxLine.new()
	stitch.color = Color(1.0, 0.93, 0.85, 0.45)
	stitch.thickness = 2
	stitch.vertical = true
	line.add_theme_stylebox_override("separator", stitch)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


## The pressed frame and a warm tint, for the view on screen, the current speed and an open shop.
func _light(button: Button) -> void:
	button.add_theme_stylebox_override("normal", button.get_theme_stylebox("pressed"))
	button.add_theme_stylebox_override("hover", button.get_theme_stylebox("pressed"))
	button.self_modulate = Color(1.0, 0.95, 0.74)


## Opens a build-phase pop-up ("shop", "pack" or "challenges"), or closes it when it is open.
func open_tab(name: String) -> void:
	if tab == "guide":
		coaching = false
		guide_closed.emit.call_deferred()
	_pack_page = 0
	if view == "tower":
		view_requested.emit("wave")
		tab = name
	else:
		tab = "" if tab == name and selected == null else name
	selected = null
	_scroll.scroll_vertical = 0
	_rebuild()


## A hotbar tile that opens its pop-up: lit while open, with a count of what it holds.
func _tab_tile(
	tray: Control, name: String, text: String, op: String, count: int, tip: String
) -> void:
	var badge := str(count) if count > 0 else ""
	_tile(tray, text, _command_icon(op), open_tab.bind(name), false, badge, tip, tab == name)


## Sizes the shelf to its row of tiles, up to the room the window leaves; past that it scrolls.
func _size_tray(shelf: ScrollContainer, tray: Control) -> void:
	if not is_inside_tree():
		return
	var wanted := tray.get_combined_minimum_size()
	# Leave room for the desktop play controls, divider and outer padding.
	var room := (
		get_viewport().get_visible_rect().size.x - (40.0 if portrait else 430.0) - safe.z - safe.w
	)
	# Past the room: whole tiles only, the rest scrolling in over a track that shows there is more.
	if wanted.x > room:
		shelf.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
		var scroll := shelf.get_h_scroll_bar()
		Plush.stitch_track(scroll)
		scroll.value_changed.connect(_remember_offset.bind(shelf))
		shelf.set_deferred("scroll_horizontal", _shelf_offset)
		wanted.y += 8.0
		var edge := 0.0
		var fit := 0.0
		for cell: Node in tray.get_child(0).get_children():
			edge += (cell as Control).get_combined_minimum_size().x
			fit = edge if edge <= room else fit
			edge += TRAY_GAP
		room = fit + TRAY_GAP
	shelf.custom_minimum_size = Vector2(minf(wanted.x, room), wanted.y)


func _remember_offset(value: float, source: ScrollContainer) -> void:
	if source == _shelf:
		_shelf_offset = int(value)


func _tile_side() -> float:
	return (TILE_PHONE if portrait else TILE) * _pop


## A hotbar tile: a picture in a felt cubby with its name under it and a count badge on its
## corner. label is what tests and agents find it by (meta "label").
func _tile(
	tray: Control,
	name: String,
	picture: Texture2D,
	action: Callable,
	disabled: bool,
	badge: String,
	tip: String,
	lit := false,
	label := ""
) -> Button:
	var cell := VBoxContainer.new()
	# A pop-up tile's price chip hangs over the cubby's bottom edge, so its name sits lower.
	cell.add_theme_constant_override("separation", 2 if _pop == 1.0 else 10)
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tray.add_child(cell)
	_button(cell, name, action, disabled, "", tip)
	var button: Button = cell.get_child(0)
	button.set_meta("label", name if label.is_empty() else label)
	button.text = ""
	button.icon = picture
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var side := _tile_side()
	button.custom_minimum_size = Vector2(side, side)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		button.add_theme_stylebox_override(
			state, Plush.key(Plush.HONEY if lit else Plush.CREAM, state, 7.0)
		)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	# A tile that cannot be used dims its cubby and picture, never its count.
	if disabled:
		button.self_modulate = Color(0.95, 0.87, 0.92, 0.98)
	if lit:
		button.add_child(Plush.ring())
	if not badge.is_empty() and badge != "×1":
		button.add_child(Plush.badge(badge))
	var caption := Label.new()
	caption.text = name
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.custom_minimum_size.x = side + (6.0 if portrait or _pop != 1.0 else 12.0)
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.max_lines_visible = 2
	var font := Plush.bold()
	caption.add_theme_font_override("font", font)
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var points := 11 if portrait and _pop == 1.0 else 14
	if portrait and _pop > 1.0 and get_viewport().get_visible_rect().size.x >= 500:
		points = 17
		caption.custom_minimum_size.x = 100
	var width := caption.custom_minimum_size.x
	if (
		portrait
		and _pop == 1.0
		and not name.contains(" ")
		and font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > width
	):
		points = 10
	caption.add_theme_font_size_override("font_size", points)
	var high := font.get_multiline_string_size(name, caption.horizontal_alignment, width, points, 2)
	caption.custom_minimum_size.y = high.y
	caption.add_theme_constant_override("line_spacing", -4)
	caption.add_theme_color_override("font_color", Color(1.0, 0.95, 0.9))
	caption.add_theme_color_override("font_outline_color", Plush.OUTLINE)
	caption.add_theme_constant_override("outline_size", 3)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(caption)
	return button


## Keep one position for each item throughout combat, even while a pointer is busy,
## comfort is full, or the last treat is still working.
func _battle_items(tray: Control, s: RunState) -> void:
	var offered := {}
	for action: Dictionary in _actions:
		if action.op == "use":
			offered[action.kind] = action
	var priority := ["power", "laser_pointer", "comfort"]
	for kind: String in priority + EconomyData.CONSUMABLES.keys():
		if _wave_items.has(kind):
			continue
		var instant: bool = (
			kind == "comfort"
			or (kind == "laser_pointer" and session.run.preview.get("boss") == "Chonkinator")
		)
		if (
			offered.has(kind)
			or (instant and s.consumables.get(kind, 0) > 0)
			or s.buff_until(kind) > s.tick
		):
			_wave_items.append(kind)
	for kind in _wave_items:
		var choice: Dictionary = offered.get(kind, {})
		var disabled := choice.is_empty()
		var count: int = s.consumables.get(kind, 0)
		var button := _tile(
			tray,
			_name(kind),
			Sheets.still(kind, 64),
			_send.bind(choice),
			disabled,
			"×%d" % count,
			_item_description(kind),
			false,
			_name(kind) if disabled else _label(choice)
		)
		var clock := Label.new()
		clock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clock.add_theme_font_override("font", Plush.display())
		clock.add_theme_font_size_override("font_size", 12 if portrait else 14)
		clock.add_theme_color_override("font_color", Plush.HONEY)
		clock.add_theme_stylebox_override("normal", Plush.plate(0.98, 1))
		clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		clock.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		clock.grow_vertical = Control.GROW_DIRECTION_BEGIN
		clock.offset_top = -20
		button.add_child(clock)
		_clocks[kind] = clock
	_refresh_clocks(s)


func _refresh_clocks(s: RunState) -> void:
	for kind: String in _clocks:
		var face := _clocks[kind]
		face.text = ItemCard.time_left(s, kind)
		face.visible = not face.text.is_empty()


## Storage as tiles in the hotbar. A stack that runs out keeps its tile (greyed, ×0) until the
## build phase ends, so the tiles after it never move under the pointer.
func _storage_tiles(tray: Control, s: RunState) -> void:
	var stuck := {}
	for entry: Dictionary in Guide.unplaceable(s, _floor()):
		var stuck_kind: String = entry.kind
		stuck[stuck_kind] = _stuck_reason(entry)
	for kind: String in s.inventory:
		if s.inventory[kind] > 0 and not _storage_rows.has(kind):
			_storage_rows.append(kind)
	for kind in _storage_rows:
		var count: int = s.inventory.get(kind, 0)
		var picture := Sheets.still(kind, 64)
		if count <= 0:
			_tile(tray, _name(kind), picture, Callable(), true, "×0", _item_description(kind))
			continue
		var reason: String = stuck.get(kind, "")
		# Stations are placed in the floor view, so in the wave view they wait, greyed out.
		var locked: bool = EconomyData.is_station(kind) and self.view == "wave"
		var lock_tip := _tip("view_tip.station_floor_only") if locked else ""
		var levels: Array = s.stored_levels.get(kind, [])
		var level: int = 1 if levels.is_empty() else levels[0]
		var title := "L%d %s" % [level, _name(kind)] if level > 1 else _name(kind)
		var tile := _tile(
			tray,
			title,
			picture,
			_pick.bind(kind),
			locked,
			"×%d" % count,
			_item_description(kind, reason, lock_tip),
			kind == picked,
			("> " if kind == picked else "") + _name(kind)
		)
		# An item with nowhere to go on the newest floor is tinted; its tip says why.
		if not reason.is_empty():
			tile.self_modulate = Color(1.0, 0.8, 0.8)


## The picture on a view button: the tower storey, a station house, a weapon on the board.
func _view_icon(name_of_view: String) -> Texture2D:
	var side := 40 if portrait else 32
	var key := "view_" + name_of_view + str(side)
	if _icons.has(key):
		return _icons[key]
	var path := ""
	match name_of_view:
		"tower":
			path = "art/pilot/final/tower_slice.png"
		"floor":
			path = "art/pilot/final/bld_cardboard.png"
	var texture: Texture2D = null
	if name_of_view == "wave":
		texture = Sheets.still("cannon", side)
	elif ResPath.has_image(path):
		var image := ResPath.load_image(path)
		if image != null:
			texture = Sheets.fitted(image, side)
	_icons[key] = texture
	return texture


func _build_panels(fish: int, packs: Array[Dictionary], dares: Array[Dictionary]) -> void:
	var s := session.view()
	if selected != null:
		var row := _row()
		var quote := Economy.upgrade_quote(s, _floor(), selected)
		var name := _name(selected.kind)
		var affordable: bool = quote.get("affordable", false)
		if _floor() < s.floors.size() - 1:
			for entry in packs:
				if entry.element == selected:
					var price := EconomyData.pack_up_price(selected.level)
					_button(
						row,
						"Pack up · %d scrap" % price,
						_send.bind({"op": "pack_up", "floor": _floor(), "id": selected.id}),
						false,
						"pack_up",
						"Store %s at level %d." % [name, selected.level]
					)
					break
		_button(
			row,
			"Upgrade (%s)" % _cost(quote) if portrait else "Upgrade %s (%s)" % [name, _cost(quote)],
			_send.bind({"op": "upgrade", "id": selected.id}),
			quote.is_empty() or not affordable,
			"upgrade",
			(
				"Raise %s one level: it hits harder or works better." % name
				if not quote.is_empty()
				else "%s is at its top level." % name
			)
		)
		# The price makes this label wider than the column, so it wraps inside it.
		var upgrade: Button = row.get_child(row.get_child_count() - 1)
		upgrade.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		upgrade.custom_minimum_size = Vector2(_column_width(), 56.0 if portrait else 64.0)
		_move_button(row, selected.id)
		if EconomyData.element(selected.kind).get("gate", false):
			_gate_button(row, selected)
		_button(
			row,
			"Demolish %s" % name,
			_send.bind({"op": "demolish", "id": selected.id}),
			false,
			"demolish",
			"Remove %s and get back half the fish it cost. Its kitten is freed." % name
		)
		_close_line(row, selected, name)
		return
	_pop = POP_TILE.y if portrait else POP_TILE.x
	match tab:
		"guide":
			preload("res://game/view/first_wave.gd").panel(
				s,
				picked,
				_heading,
				_column_width() * (2 if portrait else 1),
				_pick.bind("cannon"),
				open_tab.bind("shop")
			)
		"shop":
			_shop_tiles(s, fish)
		"pack":
			_pack_tiles(packs)
		"challenges":
			_challenge_tiles(dares)
	_pop = 1.0


func start_guide() -> void:
	coaching = true
	tab = "guide"
	_scroll.scroll_vertical = 0
	_rebuild()


## A pop-up's heading on a line of its own (the shop's adds its Reroll chip), with the pop-up's
## tiles flowing in lines under it.
func _heading(title: String) -> HFlowContainer:
	var row := _row()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", int(TRAY_GAP) + 6)
	row.add_theme_constant_override("v_separation", 6)
	var line := HBoxContainer.new()
	line.custom_minimum_size.x = _column_width() * (2.0 if portrait else 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)
	var label := Label.new()
	label.text = title
	label.add_theme_font_override("font", Plush.bold())
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.9))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(label)
	return row


## The shop as tiles: each offer with its fish price on a chip and a paw corner that reserves it,
## then the offers set aside, which a tap claims. A bought offer leaves an empty cubby, so the
## tiles after it never move under the pointer.
func _shop_tiles(s: RunState, fish: int) -> void:
	var sold := s.shop.count("") == s.shop.size() and s.reserved.is_empty()
	var title_text := "Shop · Hold for info" if portrait or is_mobile() else "Shop"
	var row := _heading("Sold out" if sold else title_text)
	_reroll_chip(row.get_child(0) as Control)
	if sold:
		return
	var coin := Sheets.still("fish", 32)
	for index in range(s.shop.size()):
		var kind := s.shop[index]
		if kind.is_empty():
			var held := Economy._reserved_index_of(s, "buy", index, s.shop.size()) >= 0
			var title := "Reserved" if held else "Bought"
			var tip := (
				"Tap the reserved item below to claim it." if held else _tip("clarity_shop.sold")
			)
			_tile(
				row, title, _command_icon("reserve" if held else "buy"), Callable(), true, "", tip
			)
			continue
		var price := s.ruleset.price(kind)
		var buy := _buy.bind(index, kind)
		var label := "Buy %s" % _name(kind)
		var description := _item_description(kind)
		var offer := _tile(
			row,
			_name(kind),
			Sheets.still(kind, 128),
			buy,
			price > fish,
			"",
			description,
			false,
			label
		)
		offer.add_child(Plush.chip(str(price), coin, 17 if portrait else 14))
		_paw(offer, s, index)
	for index in range(s.reserved.size()):
		var kind: String = s.reserved[index]
		var price := s.ruleset.price(kind)
		var tip := _tip("view_tip.claim", {"item": _name(kind), "price": price})
		tip += "\n\n" + ItemCard.describe(kind)
		var claim := _send.bind({"op": "claim", "index": index})
		var blocked: bool = price > fish or not _offered("claim", index)
		var label := "Claim %s" % _name(kind)
		var held := _tile(
			row, _name(kind), Sheets.still(kind, 128), claim, blocked, "", tip, true, label
		)
		held.add_child(Plush.chip(str(price), coin, 17 if portrait else 14))


## The shop's Reroll chip at the heading's right: it replaces every offer for its fish price.
func _reroll_chip(line: Control) -> void:
	var price := EconomyData.REROLL_PRICE
	var reroll := _send.bind({"op": "reroll"})
	_button(line, "Reroll", reroll, not _offered("reroll", -99), "reroll")
	var chip: Button = line.get_child(line.get_child_count() - 1)
	chip.set_meta("label", "reroll shop (%d fish)" % price)
	chip.custom_minimum_size = Vector2(118.0, TOUCH_MIN if portrait or is_mobile() else 34.0)
	chip.size_flags_horizontal = Control.SIZE_SHRINK_END
	chip.autowrap_mode = TextServer.AUTOWRAP_OFF
	chip.alignment = HORIZONTAL_ALIGNMENT_LEFT
	chip.add_theme_constant_override("icon_max_width", 20)
	chip.add_theme_font_override("font", Plush.bold())
	chip.add_theme_font_size_override("font_size", 14)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		chip.add_theme_stylebox_override(state, Plush.fabric())
	for colour: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		chip.add_theme_color_override(colour, INK)
	# The price sits inline after the word, inside the button, as the mockup shows it.
	var cost := Plush.chip(str(price), Sheets.still("fish", 32))
	cost.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	(cost.get_child(0).get_child(1) as Label).add_theme_font_size_override("font_size", 14)
	cost.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	cost.offset_left = -10.0
	cost.offset_right = -10.0
	cost.offset_top = 0.0
	cost.offset_bottom = 0.0
	cost.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cost.grow_vertical = Control.GROW_DIRECTION_BOTH
	chip.add_child(cost)


## The paw printed on an offer's cubby corner reserves the offer for nothing: a small clear
## button over it, softly lit on hover.
func _paw(offer: Button, s: RunState, index: int) -> void:
	var kind: String = s.shop[index]
	var limit: int = EconomyData.RESERVE_LIMIT
	var lapse := EconomyData.RESERVE_LAPSE_WAVES
	var tip := _tip("view_tip.reserve", {"item": _name(kind), "limit": limit, "lapse": lapse})
	if s.reserved.size() >= limit:
		tip = _tip("view_tip.reserve.full", {"limit": limit})
	var reserve := _send.bind({"op": "reserve", "index": index})
	_button(offer, "Reserve", reserve, not _offered("reserve", index), "reserve", tip)
	var paw: Button = offer.get_child(offer.get_child_count() - 1)
	var side := roundf(_tile_side() * 0.35)
	paw.text = ""
	paw.set_meta("label", "Reserve")
	paw.custom_minimum_size = Vector2(side, side)
	paw.set_anchors_preset(Control.PRESET_TOP_RIGHT if portrait else Control.PRESET_BOTTOM_RIGHT)
	paw.offset_left = -side
	paw.offset_top = 0.0 if portrait else -side
	paw.offset_right = 0.0
	paw.offset_bottom = side if portrait else 0.0
	paw.expand_icon = true
	paw.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for state: String in ["normal", "pressed", "disabled", "hover"]:
		paw.add_theme_stylebox_override(state, Plush.key(Color("ffb9ab"), state, 3.0))


## Weapons and traps on earlier floors that the rules let go into storage, with their
## floor index. Empty where the rules offer no pack up.
func _pack_ups(s: RunState) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for entry: Dictionary in _actions:
		if entry.op != "pack_up":
			continue
		var floor_index: int = entry.get("floor", -1)
		if floor_index < 0 or floor_index >= s.floors.size():
			continue
		var ids: Array = entry.ids
		for element in s.floors[floor_index].elements:
			if ids.has(element.id):
				rows.append({"floor": floor_index, "element": element})
	return rows


## Pack up as tiles: each item with its floor on the corner and its scrap price on a chip.
func _pack_tiles(packs: Array[Dictionary]) -> void:
	var row := _heading("Pack up")
	var coin := Sheets.still("scrap", 32)
	@warning_ignore("integer_division")
	var last := (packs.size() - 1) / PACK_PAGE
	_pack_page = clampi(_pack_page, 0, last)
	if last > 0:
		var line := row.get_child(0) as HBoxContainer
		var title := line.get_child(0) as Label
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.text = "Pack up %d/%d" % [_pack_page + 1, last + 1]
		title.add_theme_font_size_override("font_size", 15)
		for step: int in [-1, 1]:
			var to := _pack_page + step
			var tip := "Previous items" if step < 0 else "More items"
			_button(
				line, "‹" if step < 0 else "›", _turn_page.bind(to), to < 0 or to > last, "", tip
			)
			var arrow := line.get_child(-1) as Button
			arrow.custom_minimum_size.x = 44
			arrow.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			if step < 0:
				line.move_child(arrow, 0)
	var first := _pack_page * PACK_PAGE
	for entry: Dictionary in packs.slice(first, first + PACK_PAGE):
		var element: ElementState = entry.element
		var floor_index: int = entry.floor
		var scrap := EconomyData.pack_up_price(element.level)
		var name := _name(element.kind)
		var tip := (
			"Move %s on floor %d into storage for %d scrap. It keeps level %d."
			% [name, floor_index + 1, scrap, element.level]
		)
		var command := _send.bind({"op": "pack_up", "floor": floor_index, "id": element.id})
		var label := "Pack up %s (floor %d, %d scrap)" % [name, floor_index + 1, scrap]
		var picture := Sheets.still(element.kind, 128)
		picture = picture if picture != null else _command_icon("pack_up")
		var badge := "F%d" % (floor_index + 1)
		var tile := _tile(row, name, picture, command, false, badge, tip, false, label)
		# The floor is a small marker tucked inside the cubby's corner, under the picture's weight.
		var corner := tile.get_child(tile.get_child_count() - 1) as Label
		corner.add_theme_font_size_override("font_size", 9)
		corner.offset_top = 2.0
		corner.offset_right = -2.0
		tile.add_child(Plush.chip(str(scrap), coin))


func _turn_page(page: int) -> void:
	_pack_page = page
	_scroll.scroll_vertical = 0
	_rebuild()


## The optional bosses the rules offer for the next wave.
func _challenges() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for action: Dictionary in _actions:
		if action.op in ["challenge", "challenge_dustball"]:
			found.append(action)
	return found


## Challenges as tiles: each boss with the fish it pays on a chip.
func _challenge_tiles(dares: Array[Dictionary]) -> void:
	var row := _heading("Challenges")
	var coin := Sheets.still("fish", 32)
	for action in dares:
		var boss: String = action.get("boss", "great_dustball")
		var actor: Dictionary = Actors.ACTORS.get(boss, {})
		var picture := Sheets.still(str(actor.get("enemy", boss)), 128)
		var name := _tip("boss.%s.name" % boss).trim_prefix("The ")
		var tip := _tip("boss.%s.ready" % boss) + "\n" + str(TIPS.get(action.op, ""))
		var dare := _send.bind(action)
		var shown := picture if picture != null else _command_icon("challenge")
		var tile := _tile(row, name, shown, dare, false, "", tip, false, _label(action))
		tile.add_child(Plush.chip(str(actor.get("reward_fish", 0)), coin))


## The ops the rules offer now, so a button can be disabled when its command is refused.
func _offered(op: String, index: int) -> bool:
	for action: Dictionary in _actions:
		var found: int = action.get("index", -99)
		if action.op == op and found == index:
			return true
	return false


## The last line of a selected item's buttons: Close, and for a weapon a Crew button beside it
## that opens a list of the eligible kittens without making any assignments.
func _close_line(row: Control, element: ElementState, name: String) -> void:
	var kittens := _crew_choices(element)
	var line := HBoxContainer.new()
	line.custom_minimum_size.x = _column_width() * (2 if portrait and not kittens.is_empty() else 1)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)
	if not kittens.is_empty():
		row.move_child(line, 0)
		var label := "Crew: #%d" % element.kitten if element.kitten >= 0 else "Crew: none"
		var pick := crew.present.bind(session.view(), element, kittens, name)
		_button(
			line, label, pick, false, "", "Choose a kitten for the %s or leave it empty." % name
		)
		var button: Button = line.get_child(0)
		button.custom_minimum_size.x = 0.0
		if portrait or is_mobile():
			# Keep even a long crew number visible.
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		else:
			button.autowrap_mode = TextServer.AUTOWRAP_OFF
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_button(line, "Close", select_element.bind(null), false, "", "Deselect %s." % name)
	var close: Button = line.get_child(line.get_child_count() - 1)
	close.custom_minimum_size.x = 84.0 if not kittens.is_empty() else 0.0
	close.size_flags_horizontal = (
		Control.SIZE_SHRINK_END if not kittens.is_empty() else Control.SIZE_EXPAND_FILL
	)


## The rule-checked roster, including -1 when the post can be left empty.
func _crew_choices(element: ElementState) -> Array:
	if EconomyData.is_manned(element.kind):
		for action: Dictionary in _actions:
			var choices: Array = action.get("id_choices", [])
			if action.op == "assign" and choices.has(element.id):
				return action.kittens
	return []


## Player copy from the locale file, with its fields filled.
static func _tip(key: String, fields: Dictionary = {}) -> String:
	return Presentation.text(key, Presentation.DEFAULT_LOCALE, fields)


## Why a stored item has nowhere to go on the selected floor, in a few words.
func _stuck_reason(entry: Dictionary) -> String:
	var slots: int = entry.get("slots_total", 0)
	var reason: String = entry.get("reason", "")
	if not ["station_slots_full", "no_free_cell", "route_blocked"].has(reason):
		reason = "other"
	return _tip("view_tip.stuck." + reason, {"slots": slots})


## The tooltip of a command button whose text depends on the run: what it does and costs.
func _op_tip(op: String) -> String:
	if op != "expand_storage":
		return ""
	var quote := Economy.storage_upgrade_quote(session.view())
	if quote.is_empty():
		return _tip("view_tip.expand_storage.max")
	var scrap: Dictionary = quote.scrap
	return _tip(
		"view_tip.expand_storage",
		{
			"slots": quote.slots,
			"scrap": scrap.required,
			"held": session.view().stock.scrap,
			"left": quote.purchases_left
		}
	)


## How an item meets the route, in a sentence.
func _route_note(kind: String) -> String:
	return _route(kind)[1]


func _route(kind: String) -> Array[String]:
	var traits: Dictionary = EconomyData.ELEMENTS.get(kind, {})
	var route := ""
	var tag := ""
	if EconomyData.is_station(kind):
		tag = "station"
	elif traits.get("chewable", false):
		tag = "blocks path, chewable"
		route = (
			"Enemies plan around it like a wall, and chew through it only when it is"
			+ " the last way to the Nap Spot."
		)
	elif Board.blocks(kind, session.run.ruleset.weapons_block_path):
		tag = "blocks path"
		route = (
			"Blocks its tile: enemies walk around it."
			+ " It can't close the last route to the Nap Spot."
		)
	elif traits.has("route_cost"):
		tag = "costly route"
		route = "Smart-route enemies count its tile as costly and steer around it; others walk on."
	elif traits.has("tunnel"):
		tag = "shortcut"
		route = (
			"Placed in pairs: enemies step from one mouth to the other as if they were next"
			+ " to each other. A lone mouth is an empty tile."
		)
	elif traits.has("route_threat"):
		route = (
			"Doesn't block: enemies walk past its tile. While crewed, smart-route enemies"
			+ " avoid the tiles in its range."
		)
	elif not traits.is_empty() and not EconomyData.is_station(kind):
		route = "Doesn't block: enemies walk past its tile."
	return [tag, route]


## What an item is, how it meets the route, what using it costs, and why it can't be placed or
## picked now: the tooltip and hold card of its shop row or hotbar tile.
func _item_description(kind: String, note := "", lock_tip := "") -> String:
	var route := _route_note(kind)
	var description := ItemCard.describe(kind)
	if not route.is_empty():
		description += "\n" + route
	if ItemCard.CONSUMABLE_TEXT.has(kind):
		var held: int = session.view().consumables.get(kind, 0)
		description += "\n" + _tip("view_tip.use.cost", {"held": held})
		if kind == "platform":
			description += " " + _tip("view_tip.use.target")
	if not note.is_empty():
		description = "Can't be placed now: %s.\n\n%s" % [note, description]
	if not lock_tip.is_empty():
		description = "%s\n\n%s" % [lock_tip, description]
	return description


## Swiping the shop vertically or inventory horizontally cancels the tile press.
const SCROLL_SLOP := 12.0
var _finger := -1
var _finger_start := Vector2.ZERO
var _finger_scrolling := false
var _finger_rest := 0.0
var _finger_shelf := false


func _input(event: InputEvent) -> void:
	if crew.visible:
		return
	var touch := event as InputEventScreenTouch
	if touch != null:
		if touch.pressed:
			var inside := (
				_popup.is_visible_in_tree() and _popup.get_global_rect().has_point(touch.position)
			)
			var on_shelf := (
				is_instance_valid(_shelf)
				and _shelf.is_visible_in_tree()
				and _shelf.get_global_rect().has_point(touch.position)
			)
			if (inside or on_shelf) and _finger == -1:
				_finger_shelf = on_shelf
				_finger = touch.index
				_finger_start = touch.position
				_finger_scrolling = false
				_finger_rest = 0.0
		elif touch.index == _finger:
			var was := _finger_scrolling
			_finger = -1
			_finger_scrolling = false
			if was:
				get_viewport().set_input_as_handled()
		return
	var drag := event as InputEventScreenDrag
	if drag != null and drag.index == _finger:
		if not _finger_scrolling and drag.position.distance_to(_finger_start) > SCROLL_SLOP:
			_finger_scrolling = true
			_cancel_press(_shelf if _finger_shelf else _scroll)
			# A moving finger is not a press-and-hold, so no item card opens under it.
			_hold += 1
			_held = false
			_card.visible = false
		if _finger_scrolling:
			_finger_rest -= drag.relative.x if _finger_shelf else drag.relative.y
			var whole := int(_finger_rest)
			_finger_rest -= whole
			if _finger_shelf:
				_shelf.scroll_horizontal += whole
			else:
				_scroll.scroll_vertical += whole
			get_viewport().set_input_as_handled()
		return
	# The mouse events a phone makes from the touch stay out of the list while it scrolls.
	if _finger_scrolling and (event is InputEventMouseButton or event is InputEventMouseMotion):
		get_viewport().set_input_as_handled()


## Keep board panning separate from shop and inventory swipes.
func owns_finger() -> bool:
	return _finger != -1


func _cancel_press(node: Node) -> void:
	for child in node.get_children():
		var button := child as BaseButton
		if button != null and not button.disabled and button.is_hovered():
			button.disabled = true
			button.disabled = false
		_cancel_press(child)


func _unless_held(action: Callable) -> void:
	if _held:
		_held = false
		return
	action.call()


func _hold_input(event: InputEvent, description: String) -> void:
	var mouse := event as InputEventMouseButton
	if mouse != null:
		if mouse.button_index != MOUSE_BUTTON_LEFT:
			return
	elif not event is InputEventScreenTouch:
		return
	_hold += 1
	if not event.is_pressed():
		return
	_held = false
	if description.is_empty():
		return
	var mine := _hold
	await get_tree().create_timer(0.45).timeout
	if mine == _hold:
		_held = true
		_card.text = description
		_card.visible = true
		# It clears itself, so a hint never sits over the counters.
		var shown_at := mine
		await get_tree().create_timer(3.5).timeout
		if shown_at == _hold or _card.text == description:
			_card.visible = false


## An upgrade quote's price: the sim gives each resource as required, available and missing.
static func _cost(quote: Dictionary) -> String:
	if quote.is_empty():
		return "max"
	var cost: Dictionary = quote.cost
	var fish: Dictionary = cost.fish
	var scrap: Dictionary = cost.scrap
	var fish_needed: int = fish.required
	var scrap_needed: int = scrap.required
	return "%d fish %d scrap" % [fish_needed, scrap_needed]


## Expands the sim's [first, last] cell ranges and tells the board where the item can go.
func _pick_use(action: Dictionary) -> void:
	var kind: String = action.kind
	var floor_index: int = action.floor
	using = {"op": "use", "kind": kind, "floor": floor_index}
	use_picked.emit(kind, floor_index, _cells_of(action))


## Opens or closes a toy gate with the toggle the rules offer. Closing is not offered when the
## closed gate would shut the last route to the Nap Spot, so the button is disabled and says why.
func _gate_button(row: Control, gate: ElementState) -> void:
	var offered: Dictionary = {}
	for action: Dictionary in _actions:
		var op: String = action.op
		var target: int = action.get("id", -1)
		if op == "toggle" and target == gate.id:
			offered = action
	var tip := (
		"Close the gate: enemies walk around its tile."
		if gate.open
		else "Open the gate: enemies walk through its tile."
	)
	if offered.is_empty() and gate.open:
		tip = "Closing the gate now would shut the last route to the Nap Spot."
	_button(
		row,
		"Close gate" if gate.open else "Open gate",
		_send.bind(offered),
		offered.is_empty(),
		"",
		tip
	)


## A Move button for a placed item: the sim's relocate spends one relocate item, which the
## Cardboard Workshop makes. Without one the button is disabled and says where to get it.
func _move_button(row: Control, id: int) -> void:
	var left: int = session.view().consumables.get("relocate", 0)
	var label := "Relocate · %d left" % left
	for action: Dictionary in _actions:
		var choices: Array = action.get("id_choices", [])
		if action.op == "relocate" and choices.has(id):
			_button(
				row,
				label,
				_pick_move.bind(action, id),
				false,
				"",
				"Pick a new tile on this floor for it. Uses one relocate item."
			)
			return
	var every := EconomyData.CARDBOARD_RELOCATE_EVERY
	var nothing := func() -> void: pass
	_button(
		row,
		label,
		nothing,
		true,
		"",
		(
			"No available destination on this floor."
			if left > 0
			else (
				"Moving needs a relocate item. A Cardboard Workshop makes one every %d deliveries."
				% every
			)
		)
	)


## Lights the cells the selected item can move to; the next tap on one sends relocate.
func _pick_move(action: Dictionary, id: int) -> void:
	var floor_index: int = action.floor
	using = {"op": "relocate", "id": id, "floor": floor_index}
	use_picked.emit("relocate", floor_index, _cells_of(action))


## Expands an action's [first, last] cell ranges.
func _cells_of(action: Dictionary) -> Array[int]:
	var cells: Array[int] = []
	var ranges: Array = action.cells
	for range_pair: Array in ranges:
		var first: int = range_pair[0]
		var last: int = range_pair[1]
		for cell in range(first, last + 1):
			cells.append(cell)
	return cells


## The name shown for an item: a station's full name, else its label.
static func _name(kind: String) -> String:
	if STATION_NAMES.has(kind):
		return STATION_NAMES[kind]
	var traits: Dictionary = EconomyData.ELEMENTS.get(kind, {})
	var label: String = traits.get("label", kind.replace("_", " "))
	return label.capitalize()


## Buys an offer. On a phone the new item is picked at once, since storage is down the scrolling
## list and the board is where it goes.
func _buy(index: int, kind: String) -> void:
	var before: int = session.view().inventory.get(kind, 0)
	_send({"op": "buy", "index": index})
	var after: int = session.view().inventory.get(kind, 0)
	if portrait and after > before and EconomyData.is_station(kind) == false:
		picked = kind
		item_picked.emit(picked)
		toast("%s picked: it goes on the board." % _name(kind).capitalize())
		_rebuild()


func _pick(kind: String) -> void:
	picked = "" if picked == kind else kind
	item_picked.emit(picked)
	_toast.text = ""
	_rebuild()


func _label(action: Dictionary) -> String:
	var op: String = action.op
	if op == "use" and action.has("cells"):
		var floor_number: int = action.floor
		var use_name: String = action.kind
		var left: int = session.view().consumables.get(use_name, 0)
		return "use %s (%d held, floor %d)" % [_name(use_name), left, floor_number + 1]
	if op == "use":
		var kind: String = action.kind
		var held: int = session.view().consumables.get(kind, 0)
		return "use %s (%d held)" % [_name(kind), held]
	if op == "reroll":
		return "reroll shop (%d fish)" % EconomyData.REROLL_PRICE
	var parts: Array[String] = [op.replace("_", " ")]
	for key: String in action:
		if key != "op" and key != "quote" and not action[key] is Dictionary:
			parts.append(str(action[key]).replace("_", " "))
	return " ".join(parts)


func _send(command: Dictionary) -> void:
	if (
		shown_floor >= 0
		and command.op in ["place", "upgrade", "assign", "demolish"]
		and not command.has("floor")
	):
		command = command.duplicate()
		command.floor = _floor()
	var reply := session.submit(command)
	var error: String = reply.error
	var details: Dictionary = reply.details
	# The player reads a sentence, never the command's error code.
	_toast.text = Presentation.error(error, "en", details) if not error.is_empty() else ""
	if PLAYER_ERRORS.has(error) and command.has("kind"):
		var item: String = _name(str(command.kind)).capitalize()
		_toast.text = str(PLAYER_ERRORS[error]) % item
	if error.is_empty() and str(command.op) == "use" and command.has("kind"):
		var used := str(command.kind)
		var effect: String = str(ItemCard.USE_NOTE.get(used, ""))
		_toast.text = "Used %s" % _name(used)
		if not effect.is_empty():
			_toast.text += " · " + effect
	if error.is_empty() and command.op == "place":
		var placed: String = command.kind
		var left: int = session.view().inventory.get(placed, 0)
		_toast.text = "%s placed." % _name(placed)
		if left > 0:
			_toast.text += " %d left." % left
	_toast_age = 0.0
	replied.emit(command, error)
	if reply.applied and command.op in ["demolish", "pack_up"]:
		selected = null
		if command.op == "pack_up" and error.is_empty():
			var packed: Dictionary = reply.result
			_toast.text = (
				"Stored %s from floor %d." % [_name(str(packed.kind)), packed.floor_number]
			)
	_rebuild()
	command_sent.emit()


## Sends a command from outside the HUD (a board tap) and shows its error.
func send(command: Dictionary) -> void:
	_send(command)
