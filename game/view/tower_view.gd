extends Node2D
## The cat tree is a floor selector. On wide screens the actual deck sits beside it.
signal floor_picked
signal visit(view: String)

const Session = preload("res://game/session.gd")
const VillageScene = preload("res://game/view/village_scene.gd")
const TowerData = preload("res://definitions/tower.gd")
const Plush = preload("res://game/view/plush.gd")
const Art = preload("res://game/view/art.gd")
const EconomyData = preload("res://definitions/economy.gd")
const LEDGES := [0.17, 0.357, 0.54, 0.73, 0.92]

var session: Session
var _slide: Tween
var _tree := Rect2()
var _detail := Rect2()
var _visit := Button.new()
var _previous := Button.new()
var _next := Button.new()
var _caption := Label.new()
var _stops: Dictionary[int, Rect2] = {}
var _badge := Plush.plate(0.98)
var _gold := Plush.key(Plush.HONEY, "normal")
var _overview_only := false
## Follow the newest floor unless the player picked another.
var floor_index := -1


func _init() -> void:
	hide()
	_caption.add_theme_font_override("font", Plush.bold())
	_caption.add_theme_font_size_override("font_size", 19)
	_caption.add_theme_color_override("font_color", Plush.CREAM)
	_caption.add_theme_stylebox_override("normal", Plush.plate(0.96, 10.0))
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_caption)
	Plush.primary(_visit)
	_visit.add_theme_font_size_override("font_size", 20)
	_visit.pressed.connect(
		func() -> void: visit.emit("floor" if reached(shown_index()) else "wave")
	)
	add_child(_visit)
	for button: Button in [_previous, _next]:
		var delta: int = -LEDGES.size() if button == _previous else LEDGES.size()
		button.text = "%+d" % delta
		button.accessibility_description = (
			"Previous five floors" if delta < 0 else "Next five floors"
		)
		button.theme = Plush.button_theme()
		button.add_theme_font_size_override("font_size", 18)
		button.pressed.connect(_page.bind(delta))
		add_child(button)


func enter() -> void:
	if _slide != null:
		_slide.kill()
	position.x = -_tree.end.x - 100
	_slide = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slide.tween_property(self, "position:x", 0.0, 0.34)


func bind(p_session: Session) -> void:
	session = p_session


## True when the tower is told top-down (V1): floor 1 is the top storey and the whole tower stands
## from the first wave.
func _descending() -> bool:
	return session != null and session.run != null and session.run.ruleset.descending


## How many floors the rail shows: the floors reached so far, or, told top-down, the campaign's
## full height (final wave over waves per floor).
@warning_ignore("integer_division")
func storeys() -> int:
	var reached: int = session.view().floors.size()
	if _descending():
		return maxi(reached, (session.view().last_wave() - 1) / TowerData.WAVES_PER_FLOOR + 1)
	return reached


## The floor on screen: the live (newest) one unless the rail picked another.
func shown_index() -> int:
	var live := session.view().floors.size() - 1
	return live if floor_index < 0 else clampi(floor_index, 0, storeys() - 1)


## Whether a floor index is still ahead of the cat (top-down only).
func reached(index: int) -> bool:
	return index < session.view().floors.size()


## Where a floor sits on the rail and in the tower, counted from the top storey.
func _from_top(index: int) -> int:
	return index if _descending() else storeys() - 1 - index


## The floor drawn above (-1 for the top storey) or below (-1 for the ground) the shown one.
func _neighbour(step: int) -> int:
	var pos := _from_top(shown_index()) + step
	if pos < 0 or pos >= storeys():
		return -1
	return pos if _descending() else storeys() - 1 - pos


## Each page uses the five ledges in the illustration.
func page_start() -> int:
	var first := shown_index()
	return first - first % LEDGES.size()


func _page(delta: int) -> void:
	_pick(clampi(shown_index() + delta, 0, storeys() - 1))


## Fit the map and its controls in the clear area. Return the deck's camera rectangle.
func fit(free: Rect2, tall: bool, overview_only := false) -> Rect2:
	_overview_only = overview_only
	var stacked := tall and (overview_only or free.size.x < 610.0)
	var h := minf(free.size.y - (152.0 if tall else 16.0), free.size.x * (1.42 if tall else 0.68))
	if stacked and not overview_only:
		h = maxf(260.0, h * 0.54)
	elif tall and not stacked:
		h = minf(free.size.y - 16.0, free.size.x * 0.72)
	var w := h * 0.5
	var map_width := (
		free.size.x if stacked else (w + 92.0 if tall else minf(free.size.x * 0.41, w + 160))
	)
	var x := free.position.x + (map_width - w - 76.0) * 0.5
	_tree = Rect2(x, free.position.y + 4.0, w, h)
	_detail = free
	if stacked:
		_detail.position.y += h + 4.0
		_detail.size.y -= h + 4.0
	else:
		_detail.position.x += map_width
		_detail.size.x -= map_width
	var cx := _detail.get_center().x
	var y := free.end.y - 64
	var paged := storeys() > LEDGES.size()
	_visit.size = Vector2(minf(300.0, _detail.size.x - (140.0 if paged else 20.0)), 54.0)
	_visit.position = Vector2(cx - _visit.size.x * 0.5, y)
	_previous.visible = paged
	_next.visible = paged
	if paged:
		for button: Button in [_previous, _next]:
			button.tooltip_text = "" if tall else button.accessibility_description
		_previous.disabled = page_start() == 0
		_next.disabled = page_start() + LEDGES.size() >= storeys()
		_previous.size = Vector2(52.0, 54.0)
		_next.size = _previous.size
		_previous.position = _visit.position - Vector2(60.0, 0)
		_next.position = _visit.position + Vector2(_visit.size.x + 8.0, 0)
	var width := minf(530.0, _detail.size.x - 16)
	_caption.size = Vector2(width, 65.0)
	_caption.position = Vector2(cx - width * 0.5, y - 76.0)
	var index := shown_index()
	var last := session.view().floors.size() - 1
	_visit.text = "Open floor %d" % (index + 1) if reached(index) else "Back to the wave"
	if reached(index):
		var crew := 0
		var stations := 0
		for e in session.view().floors[index].elements:
			if EconomyData.is_station(e.kind):
				stations += 1
			elif e.kitten >= 0:
				crew += 1
		var state := "Live" if index == last and session.phase() != "FLOOR_CHOICE" else "Reclaimed"
		_caption.text = (
			"Floor %d  ·  %s  ·  %d on duty  ·  %d stations" % [index + 1, state, crew, stations]
		)
	else:
		_caption.text = (
			"Clear wave %d to reach floor %d." % [index * TowerData.WAVES_PER_FLOOR, index + 1]
		)
	_caption.visible = _detail.size.y >= 282.0
	_detail.size.y = maxf(1.0, _detail.size.y - (148.0 if _caption.visible else 72.0))
	queue_redraw()
	return _detail


func _draw() -> void:
	var map := VillageScene.texture("tower_map")
	if map == null or _tree.size.y <= 0.0:
		return
	draw_texture_rect(map, _tree, false)
	_stops.clear()
	var total := storeys()
	var selected := shown_index()
	var start := page_start()
	for index in range(start, mini(total, start + LEDGES.size())):
		var step := index - start if _descending() else LEDGES.size() - 1 - (index - start)
		var fraction: float = LEDGES[step]
		var y := _tree.position.y + _tree.size.y * fraction
		var x := _tree.end.x + 14.0
		var point := Vector2(x, y)
		var rect := Rect2(point - Vector2(39, 23), Vector2(92, 46))
		var active := selected == index
		var text := "Floor %d" % (index + 1)
		draw_line(point - Vector2(68, 0), point, Plush.STITCH, 5.0, true)
		draw_style_box(_gold if active else _badge, rect)
		var ink := Plush.INK if active else (Plush.CREAM if reached(index) else Color("d0b9c9"))
		draw_string(
			Plush.display(),
			rect.position + Vector2(0, 30),
			text,
			HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x,
			18,
			ink
		)
		var band := _tree.size.y * 0.18
		_stops[index] = Rect2(
			_tree.position.x, y - band * 0.65, rect.end.x - _tree.position.x, band
		)
	if not _overview_only and not reached(selected):
		# A room still occupied by the invaders. Don't reveal its map or rolls.
		var size := Vector2(1.0, 2.0 / 3.0) * minf(_detail.size.x * 0.82, _detail.size.y * 1.46)
		var box := Rect2(_detail.get_center() - size * 0.5, size)
		draw_texture_rect(VillageScene.texture("tower_slice"), box, false, Color("c2a8c2"))
		draw_string(
			Plush.display(),
			box.position + size * Vector2(0.02, 0.47),
			"Floor %d" % (selected + 1),
			HORIZONTAL_ALIGNMENT_CENTER,
			size.x,
			int(size.x * 0.05),
			Plush.INK
		)
		var mouse := Art.texture("mouse")
		var side := size.x * 0.21
		for i in 3:
			var offset := size * Vector2(0.30 + 0.2 * i, 0.73 - (0.03 if i == 1 else 0.0))
			draw_texture_rect(
				mouse,
				Rect2(box.position + offset - Vector2.ONE * side * 0.5, Vector2.ONE * side),
				false
			)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or session == null:
		return
	var key := event as InputEventKey
	if key != null and key.pressed and key.keycode in [KEY_UP, KEY_DOWN]:
		var step := -1 if key.keycode == KEY_UP else 1
		_pick(_neighbour(step))
		get_viewport().set_input_as_handled()
		return
	var at := Vector2.INF
	if event is InputEventMouseButton:
		var click: InputEventMouseButton = event
		if click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			at = click.position
	elif event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event
		if touch.pressed:
			at = touch.position
	if at == Vector2.INF:
		return
	for index: int in _stops:
		if _stops[index].has_point(to_local(at)):
			_pick(index)
			get_viewport().set_input_as_handled()
			return


func _pick(index: int) -> void:
	if index < 0:
		return
	floor_index = -1 if index == session.view().floors.size() - 1 else index
	floor_picked.emit()
