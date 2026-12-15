extends RefCounted
## Shared fabrics, type and button faces for the tower.

const ResPath = preload("res://game/view/res_path.gd")
const OUTLINE := Color("45263a")
const FELT := Color("503347")
const STITCH := Color("efbd87")
const INK := Color("47263c")
const CREAM := Color("fff3db")
const HONEY := Color("ffcd68")
const FONT_PATH := "res://art/brand/Nunito.ttf"
static var _buttons: Theme
static var _arrows: Dictionary[int, Texture2D] = {}
static var _frames: Dictionary[String, StyleBoxTexture] = {}
static var _bold: FontVariation
static var _display: FontVariation


## A felt panel: rounded, with a stitched-looking cream edge and a soft shadow.
static func plate(alpha: float, margin: float = 8.0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(FELT, alpha)
	box.set_corner_radius_all(20)
	box.set_content_margin_all(margin)
	box.set_border_width_all(2)
	box.border_color = STITCH
	box.shadow_color = Color(0.18, 0.1, 0.22, 0.35)
	box.shadow_size = 10
	box.shadow_offset = Vector2(0, 5)
	return box


## Headless checks can run on a clean checkout before Godot has imported the font.
static func bold() -> FontVariation:
	if _bold == null:
		_bold = FontVariation.new()
		if FileAccess.file_exists(FONT_PATH):
			var font := FontFile.new()
			font.load_dynamic_font(FONT_PATH)
			_bold.base_font = font
		else:
			_bold.base_font = load(FONT_PATH) as FontFile
		_bold.variation_opentype = {"weight": 800}
	return _bold


static func display() -> FontVariation:
	if _display == null:
		_display = FontVariation.new()
		_display.base_font = bold().base_font
		_display.variation_opentype = {"weight": 1000}
	return _display


## A soft raised key with a shaded lower lip. Content insets stay fixed on press.
static func key(color: Color, state: String, inset := 6.0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	if state == "hover":
		box.bg_color = color.lightened(0.24)
	elif state == "pressed":
		box.bg_color = color.darkened(0.1)
	elif state == "disabled":
		box.bg_color = color.lerp(FELT, 0.45)
	box.border_color = box.bg_color.darkened(0.21)
	box.set_border_width_all(1)
	box.border_width_bottom = 2 if state == "pressed" else 4
	box.set_corner_radius_all(14)
	box.set_content_margin_all(inset)
	box.shadow_color = Color(0.17, 0.06, 0.12, 0.28)
	box.shadow_size = 3
	box.shadow_offset = Vector2(0, 2)
	return box


## Speed buttons show one, two or three play arrows instead of "x1", "x2", "x4".
static func speed_icon(speed: int) -> Texture2D:
	if _arrows.has(speed):
		return _arrows[speed]
	var arrows := 1 if speed == 1 else (2 if speed == 2 else 3)
	var side := 14
	var image := Image.create_empty(arrows * side, side, false, Image.FORMAT_RGBA8)
	for arrow in range(arrows):
		for y in range(side):
			var half := (side * 0.5 - absf(y - side * 0.5 + 0.5)) / (side * 0.5)
			var width := int(half * side * 0.9)
			for x in range(width):
				image.set_pixel(arrow * side + x, y, Color(0.36, 0.2, 0.34))
	var texture := ImageTexture.create_from_image(image)
	_arrows[speed] = texture
	return texture


static func speed_key(button: Button, active: bool, portrait: bool) -> void:
	button.disabled = active
	if portrait:
		button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		button.add_theme_font_size_override("font_size", 17)
		button.add_theme_font_override("font", bold())
		for state: String in ["normal", "hover", "pressed"]:
			button.add_theme_stylebox_override(state, key(Color("69455e"), state, 2))
		for colour: String in ["font_color", "font_hover_color", "font_pressed_color"]:
			button.add_theme_color_override(colour, CREAM)
		button.add_theme_stylebox_override("disabled", key(Color("a6dfc7"), "pressed", 2))
		button.add_theme_color_override("font_disabled_color", INK)
	else:
		for state: String in ["normal", "hover", "pressed"]:
			button.add_theme_stylebox_override(state, fabric())
		button.add_theme_stylebox_override("disabled", key(HONEY, "normal", 2))
		button.add_theme_color_override("icon_disabled_color", Color.WHITE)


static func primary(button: Button) -> void:
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		button.add_theme_stylebox_override(state, key(HONEY, state))
		button.add_theme_color_override("font_" + state + "_color", INK)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_focus_color", INK)
	button.add_theme_font_override("font", display())


## A felt plate in the counters: its parts side by side, and what it means on hover or hold. It
## sits on a soft plum contact shadow, deepest under its bottom edge, so it reads as raised felt.
static func counter_plate(parts: Array[Control], tip: String) -> PanelContainer:
	var lift := PanelContainer.new()
	var shadow := StyleBoxFlat.new()
	shadow.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	shadow.set_corner_radius_all(10)
	shadow.shadow_color = Color(0.3, 0.15, 0.24, 0.26)
	shadow.shadow_size = 6
	shadow.shadow_offset = Vector2(0.0, 2.0)
	shadow.set_expand_margin_all(-3.0)
	lift.add_theme_stylebox_override("panel", shadow)
	lift.accessibility_description = tip
	lift.tooltip_text = tip
	lift.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	lift.mouse_filter = Control.MOUSE_FILTER_PASS
	var plate := PanelContainer.new()
	var frame := fabric()
	if frame != null:
		plate.add_theme_stylebox_override("panel", frame)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lift.add_child(plate)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for part in parts:
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		part.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(part)
	plate.add_child(row)
	return lift


## A count for a tile's top-right corner: white on raspberry felt with a cream rim.
static func badge(text: String) -> Label:
	var count := Label.new()
	count.text = text.trim_prefix("×")
	count.add_theme_font_override("font", display())
	count.add_theme_font_size_override("font_size", 13)
	count.add_theme_color_override("font_color", Color.WHITE)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(0.77, 0.28, 0.42)
	pill.set_corner_radius_all(10)
	pill.set_border_width_all(2)
	pill.border_color = Color(1.0, 0.95, 0.89)
	pill.content_margin_left = 5.0
	pill.content_margin_right = 5.0
	count.add_theme_stylebox_override("normal", pill)
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	count.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	count.offset_top = -5.0
	count.offset_right = 4.0
	return count


## A price on a tile's bottom edge: a small cream pill with the currency's picture and the amount.
static func chip(text: String, picture: Texture2D, points := 14) -> PanelContainer:
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(1.0, 0.95, 0.88)
	pill.set_corner_radius_all(9)
	pill.set_border_width_all(1)
	pill.border_color = Color(0.86, 0.7, 0.56)
	pill.content_margin_left = 5.0
	pill.content_margin_right = 6.0
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", pill)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(line)
	var coin := TextureRect.new()
	coin.texture = picture
	coin.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	coin.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	coin.custom_minimum_size = Vector2(19.0, 19.0)
	coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(coin)
	var amount := Label.new()
	amount.text = text
	amount.add_theme_font_override("font", bold())
	amount.add_theme_font_size_override("font_size", points)
	amount.add_theme_color_override("font_color", Color(0.3, 0.2, 0.36))
	amount.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(amount)
	# A point on the cubby's bottom edge that the pill grows out of to its own size (sized from the
	# preset before it is in the tree, it would keep a taller guess), straddling the edge.
	chip.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	chip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	chip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	chip.offset_left = 0.0
	chip.offset_right = 0.0
	chip.offset_top = 8.0
	chip.offset_bottom = 8.0
	return chip


## A thin stitched track for a row that scrolls sideways, so the player sees there is more. An
## upright bar (a pop-up's) gets a cream pill thumb in a faint felt groove instead, so its thumb
## never reads as a seam of the plate's stitched edge.
static func stitch_track(bar: ScrollBar) -> void:
	var grip: StyleBox
	var track: StyleBox = StyleBoxEmpty.new()
	var tall := bar is VScrollBar
	if tall:
		var pill := StyleBoxFlat.new()
		pill.bg_color = Color(1.0, 0.93, 0.85, 0.85)
		pill.set_corner_radius_all(3)
		var groove := StyleBoxFlat.new()
		groove.bg_color = Color(STITCH, 0.18)
		groove.set_corner_radius_all(3)
		grip = pill
		track = groove
	else:
		# Dashes of cream thread, tiled along the grip, as the plates' stitched edges are.
		var dash := Image.create_empty(8, 2, false, Image.FORMAT_RGBA8)
		dash.fill_rect(Rect2i(0, 0, 5, 2), STITCH)
		var thread := StyleBoxTexture.new()
		thread.texture = ImageTexture.create_from_image(dash)
		thread.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
		grip = thread
	# The bar takes its thickness from its track, not its grip, so the bare track still has some.
	for box: StyleBox in [grip, track]:
		box.set_content_margin(SIDE_LEFT if tall else SIDE_TOP, 2.0 if tall else 1.0)
		box.set_content_margin(SIDE_RIGHT if tall else SIDE_BOTTOM, 2.0 if tall else 1.0)
	for part: String in ["grabber", "grabber_highlight", "grabber_pressed"]:
		bar.add_theme_stylebox_override(part, grip)
	bar.add_theme_stylebox_override("scroll", track)


## A ring round a lit tile: gold for the Shop tile while its pop-up is open, coral for the view
## on screen.
static func ring(colour := Color(0.98, 0.8, 0.42)) -> Panel:
	var line := StyleBoxFlat.new()
	line.draw_center = false
	line.set_border_width_all(2)
	line.border_color = colour
	line.set_corner_radius_all(10)
	line.set_expand_margin_all(1.0)
	var ring := Panel.new()
	ring.add_theme_stylebox_override("panel", line)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return ring


## Moves a button's icon and text into one group centred on the button, as the start wave button
## shows them; a Button alone keeps its icon at the edge. Tests find it by its "label" meta.
static func centre_group(button: Button, icon_side: float) -> void:
	var group := HBoxContainer.new()
	group.alignment = BoxContainer.ALIGNMENT_CENTER
	group.add_theme_constant_override("separation", 8)
	group.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var picture := TextureRect.new()
	picture.texture = button.icon
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.custom_minimum_size = Vector2(icon_side, icon_side)
	picture.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var words := Label.new()
	words.text = button.text
	words.add_theme_font_override("font", button.get_theme_font("font"))
	words.add_theme_font_size_override("font_size", button.get_theme_font_size("font_size"))
	words.add_theme_color_override("font_color", button.get_theme_color("font_color"))
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The button keeps its icon, unseen, so checks that look for a command badge still find it.
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		button.add_theme_color_override("icon_%s_color" % state, Color.TRANSPARENT)
	button.text = ""
	picture.visible = icon_side > 0.0
	group.add_child(picture)
	group.add_child(words)
	button.add_child(group)


## Fit a changing label on one line, measuring the actual glyphs including spaces.
static func fit_text(font: Font, text: String, width: float, preferred: int) -> int:
	var pixels := preferred
	while (
		pixels > 11 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width
	):
		pixels -= 1
	return pixels


## The shared theme uses the cream fabric kit when available.
static func button_theme() -> Theme:
	if _buttons != null:
		return _buttons
	var built := Theme.new()
	built.default_font = bold()
	var states := {
		"normal": Color(0.16, 0.12, 0.22, 0.92),
		"hover": Color(0.26, 0.20, 0.36, 0.95),
		"pressed": Color(0.36, 0.28, 0.48, 0.95),
		"disabled": Color(0.16, 0.12, 0.22, 0.6),
	}
	var framed := true
	for state: String in states:
		var frame: StyleBox = fabric(state)
		if frame == null:
			framed = false
			var flat := StyleBoxFlat.new()
			flat.bg_color = states[state]
			flat.set_corner_radius_all(8)
			flat.set_content_margin_all(8)
			frame = flat
		built.set_stylebox(state, "Button", frame)
	# The kit frames are cream felt, so the text is dark; the flat fallback is dark.
	var ink := Color(0.22, 0.14, 0.30) if framed else Color.WHITE
	built.set_color("font_color", "Button", ink)
	built.set_color("font_focus_color", "Button", ink)
	built.set_color("font_hover_color", "Button", ink)
	built.set_color("font_pressed_color", "Button", ink)
	built.set_color("font_disabled_color", "Button", Color(ink, 0.5))
	built.set_font_size("font_size", "Button", 16)
	_buttons = built
	return built


## The small frame uses a half-size stitch so narrow controls retain a readable face.
static func fabric(state: String = "") -> StyleBoxTexture:
	if _frames.has(state):
		return _frames[state]
	var small := state.is_empty()
	var face := "normal" if small else state
	var image := ResPath.load_image("art/export/app/ui_kit/ui_button_frame_%s@2x.png" % face)
	if image == null:
		return null
	var used := image.get_region(image.get_used_rect())
	if small:
		used.resize(used.get_width() / 2, used.get_height() / 2, Image.INTERPOLATE_LANCZOS)
	var box := StyleBoxTexture.new()
	box.texture = ImageTexture.create_from_image(used)
	box.texture_margin_left = 15.0 if small else 30.0
	box.texture_margin_right = box.texture_margin_left
	box.texture_margin_top = 14.0 if small else 28.0
	box.texture_margin_bottom = box.texture_margin_top
	box.content_margin_left = 8.0 if small else 14.0
	box.content_margin_right = 14.0
	box.content_margin_top = 3.0 if small else 6.0
	box.content_margin_bottom = box.content_margin_top
	_frames[state] = box
	return box
