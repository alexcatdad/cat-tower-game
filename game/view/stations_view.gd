extends Node2D
## The floor view: one floor's production stations on their attachment slots, drawn large on the
## felt rug, each with a soft shadow. It only reads state; the battle board no longer shows
## stations. Left and Right page through the floors, newest first.

const Session = preload("res://game/session.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Plush = preload("res://game/view/plush.gd")
const Sheets = preload("res://game/view/sheets.gd")
const VillageScene = preload("res://game/view/village_scene.gd")

const SHADOW := Color(0.25, 0.14, 0.3, 0.35)
const SLOT := Color(0.9, 0.62, 0.74, 0.55)
const SLOT_LIT := Color(1.0, 0.9, 0.5, 0.9)
## How tall a station stands on the shelf, as a share of the screen height.
const STAND := 0.34

signal slot_tapped(floor_index: int, cell: int)

var session: Session
## The station id shown selected, and the kind being placed (free slots light up for it).
var selected_id := -1
var placing := ""
## The floor shown, an index into the run's floors; -1 follows the newest floor.
var floor_index := -1
## Pixels on the right that the HUD panel covers; the shelf is laid out left of them.
var right_margin := 0.0
var _clock := 0.0
var _font: Font = ThemeDB.fallback_font


func _init() -> void:
	visible = false


func bind(p_session: Session) -> void:
	session = p_session


## Pages to the next (+1) or previous (-1) floor.
func page(step: int) -> void:
	if session == null:
		return
	var count := session.view().floors.size()
	floor_index = clampi(shown_floor() + step, 0, maxi(count - 1, 0))


func shown_floor() -> int:
	if session == null:
		return 0
	var count := session.view().floors.size()
	return count - 1 if floor_index < 0 else clampi(floor_index, 0, maxi(count - 1, 0))


func _process(delta: float) -> void:
	if visible:
		_clock += delta
		queue_redraw()


## Where the slots stand: the left edge, the spacing and the ground line.
func _layout(count: int) -> Dictionary:
	var size := get_viewport_rect().size
	var room := size.x - right_margin
	var step := minf(room * 0.84 / count, size.y * 0.42)
	return {"step": step, "left": room * 0.5 - step * count * 0.5, "base": size.y * 0.56}


func _unhandled_input(event: InputEvent) -> void:
	if not visible or session == null or not event is InputEventMouseButton:
		return
	var click: InputEventMouseButton = event
	if not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	var floors := session.view().floors
	if floors.is_empty():
		return
	var index := shown_floor()
	var count := maxi(floors[index].slots, 1)
	var place := _layout(count)
	var step: float = place.step
	var left: float = place.left
	var base: float = place.base
	var height := get_viewport_rect().size.y * STAND
	var plate := Rect2()
	if VillageScene.available():
		plate = VillageScene.plate_rect(get_viewport_rect().size)
	for slot in range(1, count + 1):
		var centre := Vector2(left + step * (slot - 0.5), base)
		var area := Rect2(centre - Vector2(step * 0.5, height), Vector2(step, height + 80.0))
		if plate.size != Vector2.ZERO:
			var box := VillageScene.building_size(plate)
			var foot := VillageScene.lot_point(plate, slot - 1)
			area = Rect2(foot - Vector2(box.x * 0.5, box.y * 0.7), box)
		if area.has_point(click.position):
			get_viewport().set_input_as_handled()
			slot_tapped.emit(index, -slot)
			return


func _draw() -> void:
	if not visible or session == null:
		return
	var size := get_viewport_rect().size
	var floors := session.view().floors
	if floors.is_empty():
		return
	var index := shown_floor()
	var floor_state := floors[index]
	var count := maxi(floor_state.slots, 1)
	if VillageScene.available():
		_draw_village(floor_state, count, index, floors.size())
		return
	var place := _layout(count)
	var step: float = place.step
	var left: float = place.left
	var base: float = place.base
	var stations: Dictionary[int, ElementState] = {}
	for element in floor_state.elements:
		if element.cell < 0:
			stations[-element.cell] = element
	for slot in range(1, count + 1):
		var centre := Vector2(left + step * (slot - 0.5), base)
		var element: ElementState = stations.get(slot)
		# A soft contact shadow on the rug under each slot.
		draw_set_transform(centre + Vector2(0, 6), 0.0, Vector2(1.0, 0.28))
		draw_circle(Vector2.ZERO, step * 0.42, SHADOW)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if element != null and element.id == selected_id:
			draw_circle(centre + Vector2(0, 8), step * 0.38, Color(1, 1, 1, 0.3))
		if element == null:
			draw_colored_polygon(
				PackedVector2Array(
					[
						centre + Vector2(0, -22),
						centre + Vector2(60, 0),
						centre + Vector2(0, 22),
						centre + Vector2(-60, 0)
					]
				),
				SLOT_LIT if not placing.is_empty() else SLOT
			)
			_caption("free slot %d" % slot, centre + Vector2(0, 60.0), step)
			continue
		var states := PackedStringArray(["idle_l%d" % element.level, "idle", "working"])
		var sheet := Sheets.first_of(element.kind, states)
		if sheet != null:
			var factor := size.y * STAND / sheet.cell.y
			draw_set_transform(centre, 0.0, Vector2.ONE * factor)
			Sheets.draw(self, sheet, "SE", _clock, Vector2.ZERO)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var name_text := element.kind.replace("_", " ").capitalize()
		_caption("%s\nlevel %d" % [name_text, element.level], centre + Vector2(0, 60.0), step)
	_draw_title(index, floors.size(), size)


## The pilot look: stations are buildings on a village plate and kittens stroll between them.
func _draw_village(floor_state: Variant, count: int, index: int, floor_count: int) -> void:
	var size := get_viewport_rect().size
	var plate := VillageScene.plate_rect(size)
	var kinds: Dictionary[int, String] = {}
	var elements: Dictionary[int, ElementState] = {}
	for element: ElementState in floor_state.elements:
		if element.cell < 0:
			kinds[-element.cell] = element.kind
			elements[-element.cell] = element
	VillageScene.draw(self, size, _clock, kinds)
	var box := VillageScene.building_size(plate)
	for slot in range(1, count + 1):
		var foot := VillageScene.lot_point(plate, slot - 1)
		var element: ElementState = elements.get(slot)
		if element != null and element.id == selected_id:
			draw_circle(foot + Vector2(0, 6), box.x * 0.3, Color(1, 1, 1, 0.3))
		if element == null:
			if not placing.is_empty():
				draw_colored_polygon(
					PackedVector2Array(
						[
							foot + Vector2(0, -22),
							foot + Vector2(60, 0),
							foot + Vector2(0, 22),
							foot + Vector2(-60, 0)
						]
					),
					SLOT_LIT
				)
			_village_caption("free slot %d" % slot, foot + Vector2(0, 30.0))
		else:
			var name_text := element.kind.replace("_", " ").capitalize()
			# Under the building's base (it reaches 0.3 of its height below the foot), not across it.
			var below := foot + Vector2(0, box.y * 0.3 + 22.0)
			_village_caption("%s, level %d" % [name_text, element.level], below)
	_draw_title(index, floor_count, size)


## The view's title, centred left of the HUD panel; names the arrow keys only when they page.
func _draw_title(index: int, floor_count: int, size: Vector2) -> void:
	var hint := " (arrow keys change floor)" if floor_count > 1 else ""
	_caption(
		"Floor %d of %d: stations%s" % [index + 1, floor_count, hint],
		Vector2((size.x - right_margin) * 0.5, 96.0),
		(size.x - right_margin) * 0.9
	)


## A small stitched-sign caption in the village's own palette.
func _village_caption(text: String, at: Vector2) -> void:
	var width := 220.0
	var where := at + Vector2(-width * 0.5, 0)
	var plum := Color(0.35, 0.24, 0.42, 0.9)
	draw_string_outline(_font, where, text, HORIZONTAL_ALIGNMENT_CENTER, width, 18, 6, plum)
	draw_string(_font, where, text, HORIZONTAL_ALIGNMENT_CENTER, width, 18, Color(1, 0.96, 0.9))


func _caption(text: String, at: Vector2, width: float) -> void:
	var size := 22 if width < 200.0 else 28
	var lines := text.split("\n")
	for line in range(lines.size()):
		var where := at + Vector2(-width * 0.5, line * (size + 4.0))
		var row := lines[line]
		draw_string_outline(
			_font, where, row, HORIZONTAL_ALIGNMENT_CENTER, width, size, 8, Plush.OUTLINE
		)
		draw_string(_font, where, row, HORIZONTAL_ALIGNMENT_CENTER, width, size, Color.WHITE)
