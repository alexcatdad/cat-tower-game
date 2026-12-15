extends Node2D
## Draws the active floor from the run state: tiles, structures, mobs and shot tracers.
## Reads the sim every frame and never changes it.

const Guide = preload("res://game/guide.gd")
const Board = preload("res://sim/board.gd")
const Economy = preload("res://sim/economy.gd")
const Event = preload("res://sim/event.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Session = preload("res://game/session.gd")
const Iso = preload("res://game/view/iso.gd")
const Art = preload("res://game/view/art.gd")
const EconomyData = preload("res://definitions/economy.gd")
const EconomyActions = preload("res://sim/economy_actions.gd")
const CombatData = preload("res://definitions/combat.gd")
const Plush = preload("res://game/view/plush.gd")
const VillageScene = preload("res://game/view/village_scene.gd")
const Sheets = preload("res://game/view/sheets.gd")
const Scout = preload("res://game/view/scout_report.gd")
const FloorTiles = preload("res://game/view/floor_tiles.gd")
const FloorPlate = preload("res://game/view/floor_plate.gd")
const FloorTraitText = preload("res://tools/floor_trait_text.gd")
const Translations = preload("res://tools/translations.gd")

## How opaque the Nap Spot caption is during a wave.
const COMBAT_CAPTION_ALPHA := 0.7

## A board cell was tapped.
signal cell_tapped(cell: int)
## A cell of a station lot was tapped on a floor with lanes: the floor and the lot's slot cell.
signal lot_tapped(floor_index: int, cell: int)
## A layout preview was tapped during the floor choice: its index in the run's choices.
signal choice_tapped(index: int)
## The lit plug uses the same command as the Unplug button.
signal cord_tapped

const CHOICE_GAP := 14.0

## How long a yarn ball takes to fly from its weapon to its target.
const TRACER_SECONDS := 0.32
## The running-stitch trail behind a yarn ball: this many stitches over this share of its arc.
const TRAIL_STITCHES := 6
const TRAIL_SPAN := 0.5
## Keep invaders readable between the larger defenders.
const ENEMY_SCALE := 1.65
## A struck enemy pops a little and flashes cream for this long after the shot lands.
const STRUCK_SECONDS := 0.22
const STRUCK_POP := 0.12
const STRUCK_FLASH := Color(1.35, 1.27, 1.15)
## A weapon rocks back this far, in board pixels, and settles over this long after it fires.
const RECOIL := 8.0
const RECOIL_SECONDS := 0.25
## The hit puff and the smaller muzzle puff, as fractions of the puff sheet's size.
const HIT_SCALE := 0.8
const MUZZLE_SCALE := 0.45
## An entrance glows amber for this long when an enemy comes through it.
const DOOR_SECONDS := 0.7
const LANDING_SECONDS := 0.5
const MINE_BLAST_SECONDS := 0.75
const AMBER := Color(1.0, 0.72, 0.3)
const CREAM := Color(0.99, 0.94, 0.84)
## Event codes that put a status effect over a mob: the sheet state each plays.
const STATUS_FX := {
	"enemy_scared": ["scared_burst_overlay"],
	"lure_triggered": ["distracted_hearts_swirls_overlay"],
	"enemy_scratched": ["scratched_lines_thread_overlay"],
	"enemy_flung": ["landing_puff_overlay"],
	"shelf_dropped": ["stunned_stars_overlay"],
}
const GHOST_SECONDS := 0.9
const WALK_SPEED := 1.4


## A short line from a firing weapon to its target.
class Puff:
	var element := "projectile"
	var state := "hit_puff"
	var at := Vector2.ZERO
	var born := 0.0
	var life := 0.7
	## The mob id the effect follows, or -1 to stay where it started.
	var follow := -1
	## The fraction of the sheet's size it is drawn at.
	var scale := 1.0


class MineBlast:
	var born := 0.0
	var damage := 0


class Tracer:
	var kind := ""
	var from := Vector2.ZERO
	var to := Vector2.ZERO
	var ttl := 0.0


## A mob that was just repelled, playing its one-shot sheet where it fell.
class Ghost:
	var kind := ""
	var at := Vector2.ZERO
	var facing := "SE"
	var born := 0.0


## One thing to draw, sorted back to front by y.
class Drawable:
	var ghost: Ghost = null
	var y := 0.0
	var at := Vector2.ZERO
	var element: ElementState = null
	var enemy: EnemyState = null


## Yarn balls are drawn at this fraction of the sheet's size.
const SHOT_SCALE := 0.55
## An entrance arch's width and height in tiles: wide enough to read as a door, narrow enough to
## leave the pads beside it in view.
const ARCH_WIDTH := 1.35
## Stations stand this wide on their lots, and dim to this tint while the battle camera shows them.
const BUILDING_WIDTH := Iso.TILE_W * 1.46
const SHUTTERED := Color(0.78, 0.72, 0.72)
## Boarded-up stations sit a little quieter than the lit board, with their lanterns out.
const SHUT_LIGHT := Color(0.82, 0.77, 0.86)
## The two planks nailed across a closed station's front.
const PLANK := Color(0.9, 0.7, 0.46)
const PLANK_EDGE := Color(0.7, 0.5, 0.32)
const PLANK_STITCH := Color(1.0, 0.93, 0.78)
## Player copy for the floor choice captions, loaded on first use.
static var _copy: Translations = null
var session: Session
## The floor shown, an index into the run's floors; -1 follows the newest (the battlefield).
var floor_index := -1
## The floor view's framing of a floor with lanes: the whole plate, shops open. Otherwise the
## battle camera: the grid, shops shuttered.
var village := false
var stacked_choices := false
var coaching := false
var _guide: Array = []
## The legal cells of the picked kind, from the session's place action, and what they were read for.
var _legal_key: Array = []
var _helpers := 0
var _buffs: Dictionary[String, bool] = {}
var _crowd_scale := 1.0
var _laser_dot := Vector2.INF
var _plug := Vector2.ZERO
var _plug_radius := 0.0
var _planned_wave := -1
var _upcoming: Array[PackedStringArray] = []
var _legal: Dictionary[int, bool] = {}
## The element id to highlight, or -1.
var selected_id := -1
var hud_top := 0.0
var _route_key: Array = []
var _route_cells: Array[int] = []
var _route_next: Dictionary[int, int] = {}
## The most hit points each enemy id has been seen with, for its health bar.
var _max_hp: Dictionary[int, int] = {}
var rug_cell := -1
var rug_default := ""
var rug_targets: Dictionary[int, String] = {}
## The kind chosen from storage, shown as a hint on free tiles; empty when none.
var placing := "":
	set(value):
		if placing != value:
			_touch_preview = -1
		placing = value
		clear_rug()
## Tiles a picked consumable can be used on, lit while it waits for a tap.
var use_cells: Dictionary[int, bool] = {}
var moving_kind := ""
var _hover_cell := -1
var _touch_preview := -1
## Whether the last tap was a touch, and whether it hit the tile the previous touch previewed.
var tapped_by_touch := false
var touch_repeat := false
## Enemy id to its drawn position, which eases toward the cell the sim reports.
var _drawn: Dictionary[int, Vector2] = {}
var _tracers: Array[Tracer] = []
var _font: Font = Plush.bold()
var _tiles := FloorTiles.new()
## Render clock for sprite animation, in seconds. Walk cycles run up to twice as fast at
## higher game speeds; idles and everything else keep the authored rate.
var _clock := 0.0
var _nap_hit := -1.0
var _crew_plate := Plush.plate(0.96)
## Enemy id to the facing it last moved in.
var _facing: Dictionary[int, String] = {}
## Element id to the way its weapon last faced.
var _aim: Dictionary[int, String] = {}
var _aim_angle: Dictionary[int, float] = {}
var _dt := 0.0
## Weapon element id to the clock time it last fired.
var _fired: Dictionary[int, float] = {}
## Enemy id to its kind, kept to know what fell when it is removed.
var _kinds: Dictionary[int, String] = {}
var _ghosts: Array[Ghost] = []
## Hit puffs: {"at": Vector2, "born": float}, played where a shot lands.
var _puffs: Array[Puff] = []
## Enemy id to the clock time the last shot at it lands, for its pop and flash.
var _struck: Dictionary[int, float] = {}
## Entrance cell to the clock time an enemy last came through it, for its glow.
var _doors: Dictionary[int, float] = {}
var _mine_blasts: Dictionary[int, MineBlast] = {}


func _init() -> void:
	add_child(_tiles)


func bind(p_session: Session) -> void:
	session = p_session
	_planned_wave = -1
	_upcoming.clear()
	_drawn.clear()


## Recount the whole tower when the view or state changes, never on every animation frame.
func refresh_planning() -> void:
	_legal_key.clear()
	var planning := session.phase() == "CONCLAVE" and _on_battlefield()
	var s := session.view()
	_helpers = Economy._idle_kittens(s) if planning else 0
	# Web decodes images on the main thread. Spread first use over planning frames.
	if OS.has_feature("web") and planning and _planned_wave != s.wave:
		_planned_wave = s.wave
		_upcoming.clear()
		match session.run.preview.get("boss", ""):
			"Vacuum":
				_upcoming.append(["vacuum", Sheets.MOTION.vacuum])
			"Chonkinator":
				_upcoming.append(["chonkinator", Sheets.MOTION.chonkinator])
			_:
				for entry: Dictionary in s.ruleset.roster:
					if entry.from <= s.wave:
						_upcoming.append([entry.kind, Sheets.MOTION.get(entry.kind, "walk")])
		_upcoming.append(["projectile", "hit_puff"])
		var ready: Array[String] = []
		for element in current_floor().elements:
			var kind := element.kind
			if CombatData.WEAPONS.has(kind) and kind not in ready:
				ready.append(kind)
				_upcoming.append([kind, "firing"])
				_upcoming.append(["projectile", kind + "_yarn_ball"])
		if session.run.preview.has("boss"):
			for kind in ready:
				if s.consumables.get("power", 0) > 0:
					_upcoming.append([kind, "buffed_power_treat_overlay"])
				for snack: String in EconomyData.SUSHI:
					if s.consumables.get(snack, 0) > 0:
						_upcoming.append([kind, "buffed_sushi_overlay"])
						break


## The floor being shown: the battlefield (the newest floor) unless the floor view pages back.
func current_floor() -> FloorState:
	var floors := session.view().floors
	return floors[shown_index()] if not floors.is_empty() else null


func shown_index() -> int:
	var count := session.view().floors.size()
	return count - 1 if floor_index < 0 else clampi(floor_index, 0, maxi(count - 1, 0))


func _on_battlefield() -> bool:
	return shown_index() == session.view().floors.size() - 1


## Whether the board shows the offered layouts: during a floor choice, except in the floor view,
## which keeps showing a floor.
func _choosing() -> bool:
	return (
		session.phase() == "FLOOR_CHOICE" and not session.view().choices.is_empty() and not village
	)


func on_events(events: Array[Event]) -> void:
	var floor_state := current_floor()
	if floor_state == null:
		return
	for event in events:
		if event.code == "shot":
			_fired[_field_int(event, "weapon_id")] = _clock
		if event.code == "shot" and event.fields.get("hit", false):
			var weapon := _element(floor_state, _field_int(event, "weapon_id"))
			var target_id := _field_int(event, "target_id")
			var target := _enemy(target_id)
			# A shot that kills has already taken its target off the board, so it is aimed
			# at where the target was last drawn.
			var seen := _drawn.has(target_id)
			if weapon != null and (target != null or seen):
				var tracer := Tracer.new()
				tracer.from = Iso.cell_to_screen(weapon.cell, floor_state.width)
				tracer.to = (
					_drawn[target_id]
					if seen
					else Iso.cell_to_screen(target.cell, floor_state.width)
				)
				tracer.ttl = TRACER_SECONDS
				tracer.kind = weapon.kind
				_tracers.append(tracer)
				_struck[target_id] = _clock + TRACER_SECONDS
				_add_fx("projectile", "hit_puff", tracer.to, -1, 0.7, TRACER_SECONDS, HIT_SCALE)
				_add_fx("projectile", "hit_puff", _arc(tracer, 0.0), -1, 0.5, 0.0, MUZZLE_SCALE)
		elif (
			event.code == "area_damage" and event.fields.get("kind") == "mine" and _on_battlefield()
		):
			var blast := MineBlast.new()
			blast.born = _clock
			blast.damage = _field_int(event, "damage")
			_mine_blasts[_field_int(event, "cell")] = blast
			var victims: Array = event.fields.get("target_ids", [])
			for victim: int in victims:
				_struck[victim] = _clock
		elif event.code in STATUS_FX:
			var spec: Array = STATUS_FX[event.code]
			var state: String = spec[0]
			var ticks: int = event.fields.get("duration", 0)
			var life := float(ticks) / Session.TICKS_PER_SECOND if ticks > 0 else 0.9
			if event.code == "shelf_dropped":
				var victims: Array = event.fields.get("target_ids", [])
				for victim: int in victims:
					_add_fx("status_fx", state, Vector2.ZERO, victim, life)
			else:
				_add_fx("status_fx", state, Vector2.ZERO, _field_int(event, "enemy_id"), life)
		elif event.code == "enemy_removed":
			if event.fields.get("reason", "") == Event.LEAKED:
				_nap_hit = _clock
			var id := _field_int(event, "id")
			var reason: String = event.fields.get("reason", "")
			if reason == "killed" and _drawn.has(id) and _kinds.has(id):
				var ghost := Ghost.new()
				ghost.kind = _kinds[id]
				ghost.at = _drawn[id]
				ghost.facing = _facing.get(id, "SE")
				ghost.born = _clock
				_ghosts.append(ghost)
			_drawn.erase(id)
			_facing.erase(id)
			_kinds.erase(id)
			_struck.erase(id)
			_max_hp.erase(id)
		elif event.code == "enemy_spawned":
			_max_hp[_field_int(event, "id")] = _field_int(event, "hp")
			var cell := _field_int(event, "cell")
			if floor_state.entries.has(cell):
				# One burst of stuffing per group. Every arrival keeps the door glowing.
				var last_open: float = _doors.get(cell, -INF)
				if _clock - last_open >= LANDING_SECONDS:
					var door := Iso.cell_to_screen(cell, floor_state.width)
					_add_fx(
						"status_fx", "landing_puff_overlay", door, -1, LANDING_SECONDS, 0.0, 0.8
					)
				_doors[cell] = _clock
		elif event.code == "battle_moved" or event.code == "phase":
			_drawn.clear()
			if event.code == "battle_moved" or session.view().combat == null:
				_doors.clear()
				_puffs.clear()
				_mine_blasts.clear()
			if session.view().combat == null:
				_max_hp.clear()


func _unhandled_input(event: InputEvent) -> void:
	var floor_state := current_floor()
	var choosing := _choosing()
	var unplug := _plug_radius > 0.0 and cord_available()
	if floor_state == null or (session.phase() != "CONCLAVE" and not choosing and not unplug):
		return
	# A touch also arrives as emulated mouse events; the touch itself is the one handled.
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var tapped := false
	var at := Vector2.ZERO
	tapped_by_touch = event is InputEventScreenTouch
	if event is InputEventMouseButton:
		var click: InputEventMouseButton = event
		tapped = click.pressed and click.button_index == MOUSE_BUTTON_LEFT
		at = click.position
	elif event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event
		tapped = touch.pressed
		at = touch.position
	elif event is InputEventMouseMotion and not choosing and not unplug:
		# The hovered cell drives the range preview of the item being placed.
		var motion: InputEventMouseMotion = event
		var hover := Iso.screen_to_cell(
			to_local(motion.position), floor_state.width, floor_state.height
		)
		if hover != _hover_cell:
			_hover_cell = hover
			queue_redraw()
	if not tapped:
		return
	var local := to_local(at)
	if unplug:
		if local.distance_to(_plug) <= _plug_radius:
			get_viewport().set_input_as_handled()
			cord_tapped.emit()
		return
	if choosing:
		var rects := choice_rects()
		for index in range(rects.size()):
			if rects[index].grow(CHOICE_GAP * 0.4).has_point(local):
				choice_tapped.emit(index)
				get_viewport().set_input_as_handled()
		return
	var cell := tapped_cell(local, floor_state)
	var lot := FloorPlate.lot_of(floor_state, cell) if floor_state.has_lanes() else -1
	if lot >= 0:
		lot_tapped.emit(shown_index(), -1 - lot)
		get_viewport().set_input_as_handled()
	elif cell >= 0:
		# On touch there is no hover, so the first tap on a tile previews and a second confirms.
		touch_repeat = tapped_by_touch and cell == _hover_cell
		if tapped_by_touch:
			_hover_cell = cell
			_touch_preview = cell if not touch_repeat else -1
			queue_redraw()
		cell_tapped.emit(cell)
		get_viewport().set_input_as_handled()


## Defenders stand up above their tile. An empty hand can tap the kitten or
## its stand. A held item always targets the exact tile under the pointer.
func tapped_cell(point: Vector2, floor_state: FloorState) -> int:
	var tile := Iso.screen_to_cell(point, floor_state.width, floor_state.height)
	var cell := tile
	if not placing.is_empty() or not use_cells.is_empty():
		return cell
	var front := -INF
	for element in floor_state.elements:
		if element.cell < 0:
			continue
		if tile == element.cell:
			return tile
		if not CombatData.WEAPONS.has(element.kind):
			continue
		var foot := Iso.cell_to_screen(element.cell, floor_state.width)
		var offset := (point - foot + Vector2(0, 52)) / Vector2(54, 65)
		if stacked_choices:
			offset = (point - foot + Vector2(0, 62)) / Vector2(62, 76)
		if foot.y > front and offset.length_squared() <= 1.0:
			front = foot.y
			cell = element.cell
	return cell


## Each preview and its caption form a single tap target.
func choice_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var card := Vector2(414, 192) if stacked_choices else Vector2(360, 446)
	var step := (
		Vector2(0, card.y + CHOICE_GAP) if stacked_choices else Vector2(card.x + CHOICE_GAP, 0)
	)
	for index in session.view().choices.size():
		rects.append(Rect2(step * index, card))
	return rects


## The area the camera should fit: the floor, or every offered layout.
func view_bounds() -> Rect2:
	if _choosing():
		var all := Rect2()
		for rect in choice_rects():
			all = rect if all.size == Vector2.ZERO else all.merge(rect)
		return all
	var floor_state := current_floor()
	if floor_state == null:
		return Rect2()
	if not FloorPlate.plate_id(floor_state).is_empty():
		# Fit the playable diamond. The supports are scenery and can run behind the dock.
		var grid := Iso.floor_bounds(floor_state.width, floor_state.height)
		var top := -56.0
		for pad in floor_state.pads:
			var foot := Iso.cell_to_screen(pad, floor_state.width)
			top = maxf(top, grid.position.y - foot.y + (132.0 if stacked_choices else 146.0))
		return grid.grow_individual(0.0, top, 0.0, -112.0)
	# The entrance arches stand over the grid's edge, so the frame takes them in too.
	var bounds := Iso.floor_bounds(floor_state.width, floor_state.height)
	for cell in floor_state.entries:
		bounds = bounds.merge(_arch_rect(cell, floor_state.width))
	return bounds


## Where an entrance arch is drawn: bottom-centred a little below its cell's centre.
static func _arch_rect(cell: int, width: int) -> Rect2:
	var size := Vector2.ONE * Iso.TILE_W * ARCH_WIDTH
	var foot := Iso.cell_to_screen(cell, width) + Vector2(0, 26)
	return Rect2(foot - Vector2(size.x * 0.5, size.y * 0.82), size)


func _draw_choices() -> void:
	var rects := choice_rects()
	if _guide.is_empty():
		_guide = Guide.floor_choice_hints(session.view().choices)
	var felt := Plush.plate(0.98)
	var hover := Plush.plate(1.0)
	hover.border_color = Plush.HONEY
	hover.set_border_width_all(4)
	for index in rects.size():
		var card := rects[index]
		var active := card.has_point(get_local_mouse_position())
		draw_style_box(hover if active else felt, card)
		var layout := session.view().choices[index]
		var preview := Rect2(card.position + Vector2(8, 8), Vector2(344, 220))
		var button := Rect2(card.position + Vector2(16, 392), Vector2(328, 42))
		if stacked_choices:
			preview.size = Vector2(144, 130)
			button = Rect2(card.position + Vector2(10, 138), Vector2(140, 42))
		var near := Scout.cannon_pads(layout)
		_draw_layout(layout, preview, near)
		_choice_label(card, layout, index, near.size())
		draw_style_box(Plush.key(Plush.HONEY, "hover" if active else "normal"), button)
		draw_string(
			Plush.display(),
			button.position + Vector2(0, 27),
			"Choose room",
			HORIZONTAL_ALIGNMENT_CENTER,
			button.size.x,
			17,
			Plush.INK
		)


func _choice_label(card: Rect2, layout: FloorState, index: int, nearby: int) -> void:
	var at := card.position + (Vector2(162, 30) if stacked_choices else Vector2(16, 251))
	var width := card.end.x - at.x - 12
	var trait_id := layout.trait_id if not layout.trait_id.is_empty() else "none"
	var name := (
		"Standard" if trait_id == "none" else FloorTraitText.name_of(trait_id, "en", _catalog())
	)
	var title := "%d  ·  %s" % [index + 1, name]
	var hint: Dictionary = _guide[index]
	var steps := PackedStringArray()
	for route: Dictionary in hint.entrance_routes:
		steps.append(str(route.steps))
	var paths := "Paths   " + " / ".join(steps) + " steps"
	var detail := "%d slots  ·  %d pads" % [layout.slots, layout.pads.size()]
	var ink := Plush.CREAM
	if layout.has_lanes():
		detail += "  ·  %d by bed" % nearby
		if nearby == 0:
			ink = Color("ffac93")
	draw_string(Plush.display(), at, title, HORIZONTAL_ALIGNMENT_LEFT, width, 21, Plush.HONEY)
	draw_string(_font, at + Vector2(0, 24), detail, HORIZONTAL_ALIGNMENT_LEFT, width, 16, ink)
	draw_string(
		_font, at + Vector2(0, 47), paths, HORIZONTAL_ALIGNMENT_LEFT, width, 16, Plush.CREAM
	)
	if hint.difficulty != "average":
		var easier: bool = hint.difficulty == "easier"
		var note := "Longer approach" if easier else "Shorter approach"
		var color := Color("255952") if easier else Color("8c3d53")
		var tag := Rect2(card.position + Vector2(10, 10), Vector2(140, 30))
		draw_style_box(Plush.key(color, "normal"), tag)
		draw_string(
			_font,
			tag.position + Vector2(0, 20),
			note,
			HORIZONTAL_ALIGNMENT_CENTER,
			tag.size.x,
			14,
			Plush.CREAM
		)
	var effect := (
		FloorTraitText.describe(trait_id, "en", _catalog())
		if trait_id != "none"
		else "No bonuses or penalties."
	)
	var points := 16
	var limit := 118.0 if stacked_choices else 73.0
	while (
		points > 12
		and (
			_font.get_multiline_string_size(effect, HORIZONTAL_ALIGNMENT_LEFT, width, points).y
			> limit
		)
	):
		points -= 1
	draw_multiline_string(
		_font,
		at + Vector2(0, 73),
		effect,
		HORIZONTAL_ALIGNMENT_LEFT,
		width,
		points,
		-1,
		Color.WHITE
	)


func _draw_layout(layout: FloorState, preview: Rect2, nearby: Array[int]) -> void:
	var framed := FloorPlate.framed(layout)
	var dest: Rect2 = framed.dest
	var painted := dest.size != Vector2.ZERO
	if not painted:
		dest = Iso.floor_bounds(layout.width, layout.height)
	var ratio := minf(preview.size.x / dest.size.x, preview.size.y / dest.size.y)
	draw_set_transform(preview.get_center() - dest.get_center() * ratio, 0, Vector2.ONE * ratio)
	if painted:
		var plate := FloorPlate.texture(FloorPlate.plate_id(layout))
		var source: Rect2 = framed.src
		draw_texture_rect_region(plate, dest, source)
	else:
		var buildable := {}
		for cell in layout.buildable:
			buildable[cell] = true
		for cell in range(layout.width * layout.height):
			var center := Iso.cell_to_screen(cell, layout.width)
			var color := FloorTiles.cell_color(layout, cell, buildable)
			draw_colored_polygon(Iso.diamond(center, 1.0), color)
	for pad in nearby:
		var at := Iso.cell_to_screen(pad, layout.width)
		draw_arc(at, 38, 0, TAU, 24, Plush.INK, 19, true)
		draw_arc(at, 38, 0, TAU, 24, Plush.HONEY, 12, true)
	var bed := Sheets.still("nap_spot", 96)
	if bed != null:
		var goal := Iso.cell_to_screen(layout.goal, layout.width)
		draw_texture_rect(bed, Rect2(goal - Vector2(74, 94), Vector2.ONE * 148), false)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)


## The player copy catalog, loaded once for the floor choice captions.
static func _catalog() -> Translations:
	if _copy == null:
		_copy = Translations.new()
		_copy.load_files(["res://locale/game.csv"])
	return _copy


## The element standing on a cell or slot, or null.
func element_at(cell: int) -> ElementState:
	var floor_state := current_floor()
	if floor_state == null:
		return null
	for element in floor_state.elements:
		if element.cell == cell:
			return element
	return null


## Where a cell or station slot is in board space: a slot of a floor with lanes is its lot's centre.
func position_of(cell: int, floor_state: FloorState) -> Vector2:
	if cell < 0 and floor_state.has_lanes() and -1 - cell < floor_state.lots.size():
		return FloorPlate.lot_centre(floor_state.lots[-1 - cell], floor_state.width)
	if cell < 0:
		return Iso.slot_position(cell, floor_state.width, floor_state.height)
	return Iso.cell_to_screen(cell, floor_state.width)


func clear_rug() -> void:
	rug_cell = -1
	rug_targets.clear()


## Offer adjacent path tiles. A second tap on the rug sends walkers back the way they came.
func aim_rug(cell: int) -> bool:
	clear_rug()
	var floor_state := current_floor()
	if placing != EconomyData.RUG or not _legal_cells(floor_state).has(cell):
		return false
	for facing: String in Board.FACINGS:
		var next := Board.facing_cell(floor_state, cell, facing)
		if next >= 0 and (not floor_state.has_lanes() or next in floor_state.lanes):
			rug_targets[next] = facing
	if rug_targets.is_empty():
		return false
	rug_cell = cell
	rug_default = rug_targets.values()[0]
	var paths := Board.routes(floor_state, 100, session.run.ruleset.weapons_block_path)
	for entry: int in floor_state.entries:
		var path: Array = paths.get("basic:%d" % entry, [])
		var at := path.find(cell)
		if at > 0:
			var previous: int = path[at - 1]
			if rug_targets.has(previous):
				rug_default = rug_targets[previous]
				break
	return true


func _draw_rug_preview(floor_state: FloorState) -> void:
	for cell: int in rug_targets:
		var center := position_of(cell, floor_state)
		var tint := Color("a6e8bc") if rug_targets[cell] == rug_default else Color("ffda83")
		draw_colored_polygon(Iso.diamond(center, 4.0), Color("7d483d"))
		draw_colored_polygon(Iso.diamond(center, 10.0), tint)
	_draw_rug(position_of(rug_cell, floor_state), rug_default)


## Whether the selected item can be placed on this cell of the visible floor.
func can_place(cell: int) -> bool:
	var floor_state := current_floor()
	return floor_state != null and not placing.is_empty() and _legal_cells(floor_state).has(cell)


## Cache validated placements while the selected item and floor are unchanged.
func _legal_cells(floor_state: FloorState) -> Dictionary[int, bool]:
	var key: Array = [
		placing,
		shown_index(),
		floor_state.elements.map(func(e: ElementState) -> int: return e.cell),
		session.view().inventory.get(placing, 0),
		floor_state.pads.size()
	]
	if key == _legal_key:
		return _legal
	_legal_key = key
	_legal = {}
	for cell in EconomyActions.placement_cells(session.view(), placing, shown_index()):
		_legal[cell] = true
	return _legal


func _scouted_entry() -> int:
	var gates: Array = session.run.preview.get("route", [])
	for gate: Dictionary in gates:
		if gate.floor == shown_index():
			return gate.entry
	return -1


func _draw_routes(floor_state: FloorState) -> void:
	var boss := session.run.preview.has("boss")
	var gate := _scouted_entry() if boss else -1
	if boss and (gate < 0 or not floor_state.has_lanes() or session.phase() != "CONCLAVE"):
		_route_cells.clear()
		_route_key.clear()
		return
	var key := [
		floor_state,
		gate,
		floor_state.elements.size(),
		floor_state.elements.map(func(e: ElementState) -> Array: return [e.cell, e.open])
	]
	if key != _route_key:
		_route_key = key
		_route_cells = []
		_route_next.clear()
		var paths := Board.routes(
			floor_state, 100, session.run.ruleset.weapons_block_path, not boss
		)
		for entry: int in floor_state.entries:
			if boss and entry != gate:
				continue
			var mode := "climb" if boss else "basic"
			var path: Array = paths.get("%s:%d" % [mode, entry], [])
			for index in path.size():
				var cell: int = path[index]
				var next: int = path[index + 1] if index + 1 < path.size() else cell
				if Board.distance(cell, next, floor_state.width) == 1:
					_route_next[cell] = next
				if (
					cell != floor_state.goal
					and cell not in floor_state.entries
					and cell not in _route_cells
				):
					_route_cells.append(cell)
	var alpha := 0.35 if session.phase() == "COMBAT" else 1.0
	for cell: int in _route_cells:
		var spot := Iso.cell_to_screen(cell, floor_state.width)
		if boss:
			_draw_paw(spot, Color("9b4056"))
			continue
		# A broad cream felt path with a paw print on every tile; lanes already are that path.
		if not floor_state.has_lanes():
			draw_colored_polygon(Iso.diamond(spot, 1.0), Color(1.0, 0.92, 0.8, 0.9 * alpha))
			draw_colored_polygon(Iso.diamond(spot, 6.0), Color(0.99, 0.95, 0.86, 0.6 * alpha))
		var ink := Color(0.85, 0.55, 0.6, 0.5 * alpha)
		draw_circle(spot + Vector2(0, 4), 6.0, ink)
		for toe: Vector2 in [Vector2(-8, -4), Vector2(-3, -9), Vector2(3, -9), Vector2(8, -4)]:
			draw_circle(spot + toe, 2.6, ink)


func _draw_landmarks(floor_state: FloorState) -> void:
	var width := floor_state.width
	var comfort := session.view().comfort
	var nap_state := "cosy"
	if session.phase() == "FAILURE":
		nap_state = "failure"
	elif comfort <= 40:
		nap_state = "restless"
	var age := _clock - _nap_hit
	if age < 0.25 and nap_state != "failure":
		nap_state = "comfort_hit"
	var nap := Sheets.find("nap_spot", nap_state)
	if nap != null:
		var bed := Iso.cell_to_screen(floor_state.goal, width)
		draw_colored_polygon(Iso.diamond(bed, 3.0), Color("a64767"))
		draw_colored_polygon(Iso.diamond(bed, 10.0), Color("e895a9"))
		_soft_shadow(bed, 62.0)
		var size := 1.68
		bed.y += clampf((nap.figure.x - nap.figure.y) * -size, -10.0, 48.0)
		Sheets.draw(
			self, nap, "SE", age if nap_state == "comfort_hit" else _clock, bed, Color.WHITE, size
		)
	var entrance_state := "active_spawn" if session.phase() == "COMBAT" else "quiet"
	var arch := VillageScene.texture("entrance_arch")
	if arch != null:
		# The pilot's cat-ear arch glows a little warmer while enemies are coming.
		var glow := Color(1.12, 0.98, 0.85) if entrance_state == "active_spawn" else Color.WHITE
		for cell in floor_state.entries:
			draw_texture_rect(arch, _arch_rect(cell, width), false, glow)
	else:
		var entrance := Sheets.find("entrance", entrance_state)
		if entrance == null:
			return
		for cell in floor_state.entries:
			Sheets.draw(self, entrance, "SE", _clock, Iso.cell_to_screen(cell, width))


## Draw labels above the sprites. While placing, the coverage numbers take priority.
func _draw_landmark_captions(floor_state: FloorState) -> void:
	var width := floor_state.width
	var moving := not moving_kind.is_empty() and not use_cells.is_empty()
	var kind := moving_kind if moving else placing
	if not moving and not use_cells.is_empty() and floor_state.has_lanes():
		# A platform here puts even the shortest-range defender within reach of the bed.
		var zoom := clampf(0.52 / get_global_transform_with_canvas().get_scale().x, 1.0, 1.6)
		for cell: int in use_cells:
			if Board.covers_bed(floor_state, cell, "sling"):
				draw_set_transform(Iso.cell_to_screen(cell, width), 0.0, Vector2.ONE * zoom)
				draw_circle(Vector2.ZERO, 27.0, Color("633d2c"))
				draw_circle(Vector2.ZERO, 24.0, Color("ffdb68"))
				_draw_paw(Vector2.ZERO, Color("633d2c"))
		draw_set_transform(Vector2.ZERO)
	if (
		session.phase() == "CONCLAVE"
		and floor_state.has_lanes()
		and Board.weapon_range(kind, 0) > 0
	):
		var target := 0.72 if stacked_choices else 0.52
		var magnify := clampf(target / get_global_transform_with_canvas().get_scale().x, 1.0, 2.0)
		var pads := use_cells if moving else _legal_cells(floor_state)
		for cell: int in pads:
			var at := Iso.cell_to_screen(cell, width)
			var count := route_coverage(cell, kind)
			draw_set_transform(at, 0.0, Vector2.ONE * magnify)
			var guards := Board.covers_bed(floor_state, cell, kind)
			if guards:
				draw_circle(Vector2.ZERO, 32.0, Color("633d2c"))
				draw_circle(Vector2.ZERO, 29.0, Color("ffdb68"))
			if not _route_cells.is_empty():
				draw_circle(Vector2.ZERO, 21.0, Color("286658") if count else Color("8c4845"))
				_caption(
					str(count),
					Vector2(0, 12 if stacked_choices else 10),
					false,
					38 if stacked_choices else 28
				)
			elif guards:
				_draw_paw(Vector2.ZERO, Color("633d2c"))
		draw_set_transform(Vector2.ZERO)
		return
	_landmark("Nap Spot", Iso.cell_to_screen(floor_state.goal, width), true)
	if not floor_state.entries.is_empty():
		var gate := _scouted_entry()
		var first: int = floor_state.entries[0]
		var label := "Entrances" if floor_state.entries.size() > 1 else "Entrance"
		if gate >= 0 and session.phase() == "CONCLAVE":
			first = gate
			label = "Boss entrance"
		_landmark(label, Iso.cell_to_screen(first, width))


func _landmark(label: String, cell: Vector2, keep := false) -> void:
	var canvas := get_global_transform_with_canvas()
	var zoom := maxf(canvas.get_scale().x, 0.01)
	var scale_by := clampf(0.46 / zoom, 1.0, 2.4)
	var screen := canvas * (cell + Vector2(0, 34.0 * scale_by))
	var half := (
		_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x * scale_by * zoom * 0.5
		+ 6
	)
	screen.x = clampf(screen.x, half, get_viewport_rect().size.x - half)
	draw_set_transform(canvas.affine_inverse() * screen, 0.0, Vector2.ONE * scale_by)
	_caption(label, Vector2.ZERO, keep)
	draw_set_transform(Vector2.ZERO)


## Tints the cells a weapon reaches (the sim's Manhattan range): the picked weapon on the hovered
## free build tile, else the selected placed weapon.
func _draw_range_preview(floor_state: FloorState) -> void:
	var kind := ""
	var origin := -1
	if can_place(_hover_cell) and _hover_cell >= 0:
		kind = placing
		origin = _hover_cell
	elif selected_id >= 0:
		var chosen := _element(floor_state, selected_id)
		if chosen != null and chosen.cell >= 0:
			kind = chosen.kind
			origin = chosen.cell
	var reach := Board.weapon_range(kind, 0) if not kind.is_empty() else 0
	if kind == "mine":
		reach = _mine_radius()
	if reach <= 0:
		return
	var width := floor_state.width
	for cell in range(width * floor_state.height):
		if Board.distance(cell, origin, width) > reach:
			continue
		var at := Iso.cell_to_screen(cell, width)
		if kind == "mine":
			var rim := Iso.diamond(at, 5.0)
			rim.append(rim[0])
			draw_polyline(rim, Color("814352"), 10.0, true)
			draw_polyline(rim, Color("ffd075"), 5.0, true)
			if cell == origin:
				draw_colored_polygon(Iso.diamond(at, 24.0), Color("ffd075"))
		elif cell != origin:
			draw_colored_polygon(Iso.diamond(at, 8.0), Color(1.0, 0.56, 0.28, 0.43))


## A small paw print on a guarded tile next to an entrance: the doorway, kept clear.
func _draw_paw(at: Vector2, ink := Color(1.0, 0.92, 0.85, 0.55)) -> void:
	draw_circle(at + Vector2(0, 4), 7.0, ink)
	for toe: Vector2 in [Vector2(-9, -5), Vector2(-3, -10), Vector2(3, -10), Vector2(9, -5)]:
		draw_circle(at + toe, 3.0, ink)


## A small outlined caption centred on a point, naming a landmark.
func _caption(text: String, at: Vector2, keep_in_combat := false, points := 28) -> void:
	if not caption_shown(session.phase(), keep_in_combat):
		return
	# The caption that stays during a wave is faint, so enemies under it still read.
	var fade := COMBAT_CAPTION_ALPHA if session.phase() == "COMBAT" else 1.0
	var where := at + Vector2(-200.0, 0.0)
	var ink := Plush.OUTLINE
	ink.a *= fade
	draw_string_outline(_font, where, text, HORIZONTAL_ALIGNMENT_CENTER, 400.0, points, 6, ink)
	draw_string(
		_font, where, text, HORIZONTAL_ALIGNMENT_CENTER, 400.0, points, Color(1, 1, 1, fade)
	)


## Whether a landmark caption is drawn in a phase. During a wave only the Nap Spot's stays, since
## it is what the enemies walk to; the entrance names would cover the enemies arriving.
static func caption_shown(phase: String, keep_in_combat: bool) -> bool:
	return phase != "COMBAT" or keep_in_combat


## Which timed buffs are running now, by consumable kind.
func _active_buffs() -> Dictionary[String, bool]:
	var out: Dictionary[String, bool] = {}
	var state := session.view()
	for modifier in state.modifiers:
		if modifier.until_tick > state.tick:
			out[modifier.source] = true
	return out


## Stand-ins for pieces that have no art yet, so the board shows what is there: a stack of
## cushions, a tunnel mouth and a toy gate. A sheet or texture for the kind replaces them.
func _draw_placeholder(element: ElementState, center: Vector2) -> bool:
	match element.kind:
		EconomyData.PILLOW_WALL:
			draw_colored_polygon(Iso.diamond(center, 14.0), Color(0.6, 0.45, 0.62))
			for lift: float in [0.0, 16.0]:
				var top := center + Vector2(0, -10.0 - lift)
				var cushion := Iso.diamond(top, 16.0)
				draw_colored_polygon(cushion, Color(0.93, 0.74, 0.8))
				cushion.append(cushion[0])
				draw_polyline(cushion, Color(1, 0.96, 0.9, 0.7), 2.0)
			return true
		EconomyData.TUNNEL:
			var mouth := PackedVector2Array()
			for step in range(13):
				var angle := PI + PI * step / 12.0
				mouth.append(center + Vector2(cos(angle) * 34.0, -6.0 + sin(angle) * 40.0))
			draw_colored_polygon(mouth, Color(0.78, 0.6, 0.38))
			var hollow := PackedVector2Array()
			for step in range(13):
				var angle := PI + PI * step / 12.0
				hollow.append(center + Vector2(cos(angle) * 22.0, -6.0 + sin(angle) * 28.0))
			draw_colored_polygon(hollow, Color(0.22, 0.15, 0.2))
			return true
		EconomyData.GATE:
			var wood := Color(0.72, 0.52, 0.32)
			for side: float in [-28.0, 28.0]:
				draw_line(center + Vector2(side, 0), center + Vector2(side, -52.0), wood, 7.0)
			if not element.open:
				for rung: float in [-14.0, -30.0, -46.0]:
					draw_line(center + Vector2(-28, rung), center + Vector2(28, rung), wood, 5.0)
			return true
	return false


## A soft plum shadow on the floor plane: stacked flattened discs, darkest at the centre, half as
## tall as wide like the iso floor. Radius is the outer half-width in pixels.
func _soft_shadow(at: Vector2, radius: float, alpha := 0.07) -> void:
	draw_set_transform(at, 0.0, Vector2(1.0, 0.5))
	for step in range(14):
		draw_circle(
			Vector2.ZERO, radius * (1.0 - step * 0.05), Color(0.24, 0.08, 0.22, alpha * 0.36)
		)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## A small amber mark over a weapon that has no kitten to fire it.
func _draw_unmanned_mark(center: Vector2) -> void:
	var scale_factor := get_global_transform_with_canvas().get_scale().x
	var size := clampf(1.0 / scale_factor, 1.0, 3.2)
	draw_set_transform(center + Vector2(0, -55), 0.0, Vector2.ONE * size)
	draw_circle(Vector2.ZERO, 11.0, Color(0.16, 0.1, 0.22, 0.92))
	draw_circle(Vector2.ZERO, 9.0, Color(0.98, 0.72, 0.2))
	draw_string(
		Plush.display(), Vector2(-6, 6), "!", HORIZONTAL_ALIGNMENT_CENTER, 12, 17, Plush.INK
	)
	draw_set_transform(Vector2.ZERO)


## The seated kitten is part of the equipment sheet. Inspecting its post reveals the
## actual recruit, including transfers, promotions and specialists.
func _draw_crew(floor_state: FloorState) -> void:
	var post := _element(floor_state, selected_id)
	if post == null or post.kitten < 0:
		return
	var kitten := session.view().kittens[post.kitten]
	var title := Art.crew_name(kitten)
	var face := Art.crew_face(kitten)
	var canvas := get_global_transform_with_canvas()
	var scale_factor := canvas.get_scale().x
	var foot := canvas * position_of(post.cell, floor_state)
	var screen := foot - Vector2(0, 162 * scale_factor)
	var width := get_viewport_rect().size.x
	if screen.y - 56 < hud_top:
		var side := 1.0 if foot.x < width * 0.5 else -1.0
		screen.x += side * (104 + 58 * scale_factor)
		screen.y = maxf(hud_top + 60, foot.y - 34 * scale_factor)
	screen.x = clampf(screen.x, 100, width - 100)
	var at := canvas.affine_inverse() * screen
	draw_set_transform(at, 0.0, Vector2.ONE / scale_factor)
	draw_style_box(_crew_plate, Rect2(-92, -56, 184, 56))
	if face != null:
		draw_texture_rect(face, Rect2(-89, -54, 50, 50), false)
	draw_string(Plush.bold(), Vector2(-36, -32), title, HORIZONTAL_ALIGNMENT_LEFT, 125, 14)
	var detail := Art.crew_detail(kitten)
	draw_string(
		_font, Vector2(-36, -13), detail, HORIZONTAL_ALIGNMENT_LEFT, 125, 12, Color("ffe1ad")
	)
	draw_set_transform(Vector2.ZERO)


func _draw_weapon_buffs(element: ElementState, center: Vector2) -> void:
	if _buffs.has("power"):
		var power := Sheets.find(element.kind, "buffed_power_treat_overlay")
		if power != null:
			Sheets.draw(self, power, "SE", _clock, center)
	for kind: String in EconomyData.SUSHI:
		if _buffs.has(kind):
			var sushi := Sheets.find(element.kind, "buffed_sushi_overlay")
			if sushi != null:
				# Use the row with a transparent surround.
				var side := "NE" if element.kind in ["ballista", "sling"] else "SE"
				Sheets.draw(self, sushi, side, _clock, center)
			break


func _draw_mob_overlays(enemy: EnemyState, kind: String, at: Vector2) -> void:
	if enemy.held_by >= 0:
		var held := Sheets.find(kind, "held_bouncer_overlay")
		if held != null:
			Sheets.draw(self, held, "SE", _clock, at)
	var slowed := not enemy is BossState and _buffs.has("slow")
	for modifier in enemy.modifiers:
		if modifier.source == "slow":
			slowed = true
	if slowed:
		# Use two icy rings for a consistent cue across visitors of different sizes.
		draw_set_transform(at, 0, Vector2(1.0, 0.43))
		for ring in 2:
			var start := _clock * 2.5 + ring * PI
			draw_arc(Vector2.ZERO, 44.0, start, start + 2.4, 20, Color("a4edff"), 7, true)
		draw_set_transform(Vector2.ZERO)


func _add_fx(
	element: String,
	state: String,
	at: Vector2,
	follow: int,
	life: float,
	delay: float = 0.0,
	scale: float = 1.0
) -> void:
	var puff := Puff.new()
	puff.scale = scale
	puff.element = element
	puff.state = state
	puff.at = at
	puff.follow = follow
	puff.life = life
	puff.born = _clock + delay
	_puffs.append(puff)


func _draw_ghost(ghost: Ghost) -> void:
	var name_in_art: String = Art.ALIASES.get(ghost.kind, ghost.kind)
	var sheet := Sheets.find(name_in_art, "repelled")
	if sheet != null:
		Sheets.draw(
			self, sheet, ghost.facing, _clock - ghost.born, ghost.at, Color.WHITE, ENEMY_SCALE
		)


## The sheet an element shows now: a fresh shot's firing sheet, else its idle for the level.
func _element_sheet(element: ElementState) -> Sheets.Sheet:
	var level := element.level
	if element.kind == "mine":
		var state := session.view()
		var blast: MineBlast = _mine_blasts.get(element.cell)
		var mode := ""
		if blast != null and _clock - blast.born < 0.32:
			mode = "triggered"
		elif state.combat != null and _on_battlefield():
			var key := str(element.id)
			if state.combat.disarmed.has(key):
				mode = "disarmed_raccoon"
			elif state.combat.ready.get(key, 0) > state.tick or _is_mine_stomped(element):
				mode = "recharging"
		if not mode.is_empty():
			var pose := Sheets.find(element.kind, mode)
			if pose != null:
				return pose
	var fired_at: float = _fired.get(element.id, -100.0)
	if _clock - fired_at < 0.6:
		var firing := Sheets.find(element.kind, "firing")
		if firing != null:
			return firing
	if CombatData.WEAPONS.has(element.kind) and element.kitten < 0:
		var empty := Sheets.find(element.kind, "unmanned_l%d" % level)
		if empty != null:
			return empty
	if element.kind == EconomyData.GATE:
		# Closed holds the last frame of closing, open the last frame of opening.
		return Sheets.find(element.kind, "opening" if element.open else "closing")
	var states := PackedStringArray(
		[
			"idle_paired",
			"manned_idle_l%d" % level,
			"idle_l%d" % level,
			"armed_l%d" % level,
			"working",
			"idle",
			"armed",
		]
	)
	return Sheets.first_of(element.kind, states)


## Weapons turn at this rate (radians per second) so a shot's aim sweeps instead of snapping.
const TURN_RATE := 9.0


## The nearest of the eight compass directions to a screen-space vector.
static func _facing_8(move: Vector2) -> String:
	var sector := posmod(roundi(move.angle() / (TAU / 8.0)), 8)
	return Sheets.COMPASS[sector]


## The facing of a screen-space movement.
func _facing_of(move: Vector2) -> String:
	return ("S" if move.y > 0.0 else "N") + ("E" if move.x > 0.0 else "W")


func _field_int(event: Event, key: String) -> int:
	var value: int = event.fields.get(key, -1)
	return value


func _process(delta: float) -> void:
	if session == null:
		return
	_dt = delta
	if (
		not _upcoming.is_empty()
		and session.phase() == "CONCLAVE"
		and Engine.get_process_frames() % 4 == 0
	):
		var sprite: PackedStringArray = _upcoming.pop_front()
		Sheets.find(sprite[0], sprite[1])
	var floor_state := current_floor()
	if floor_state != null:
		var speed := WALK_SPEED * Iso.TILE_W * session.speed
		for enemy in _enemies():
			var target := Iso.cell_to_screen(enemy.cell, floor_state.width)
			var at: Vector2 = _drawn.get(enemy.id, target)
			_kinds[enemy.id] = enemy.kind
			var next := at.move_toward(target, speed * delta)
			_drawn[enemy.id] = next
			if next.distance_to(at) > 0.5:
				_facing[enemy.id] = _facing_of(next - at)
	_clock += delta
	_puffs = _puffs.filter(func(p: Puff) -> bool: return _clock - p.born < p.life)
	_ghosts = _ghosts.filter(func(g: Ghost) -> bool: return _clock - g.born < GHOST_SECONDS)
	for tracer in _tracers:
		tracer.ttl -= delta
	_tracers = _tracers.filter(func(t: Tracer) -> bool: return t.ttl > 0.0)
	queue_redraw()


func _draw() -> void:
	_plug_radius = 0.0
	_laser_dot = Vector2.INF
	var floor_state := current_floor()
	if floor_state == null:
		return
	if _choosing():
		_tiles.show_floor(null)
		_draw_choices()
		return
	_guide.clear()
	_tiles.show_floor(floor_state, session.view().floors.size() - 1)
	var width := floor_state.width
	if session.phase() == "CONCLAVE" and floor_state.has_lanes():
		_draw_lane_build(floor_state)
	elif session.phase() == "CONCLAVE":
		# Free build tiles are clearly lit; tiles that cannot be built on are dimmed. A picked
		# station lights the free station slots instead, since it only goes there.
		var station := not placing.is_empty() and EconomyData.is_station(placing)
		var lit := 0.30 if not placing.is_empty() and not station else 0.20
		var free := {}
		var guard := session.run.ruleset.entrance_guard
		for cell in floor_state.buildable:
			if Board.guarded(floor_state, cell, guard):
				continue
			free[cell] = true
			if element_at(cell) == null:
				draw_colored_polygon(
					Iso.diamond(Iso.cell_to_screen(cell, width), 12.0), Color(1, 1, 1, lit)
				)
		for cell in range(width * floor_state.height):
			if (
				not free.has(cell)
				and not floor_state.entries.has(cell)
				and cell != floor_state.goal
			):
				draw_colored_polygon(
					Iso.diamond(Iso.cell_to_screen(cell, width), 12.0), Color(0.1, 0.05, 0.15, 0.30)
				)
				if floor_state.buildable.has(cell):
					_draw_paw(Iso.cell_to_screen(cell, width))
		for cell: int in use_cells:
			draw_colored_polygon(
				Iso.diamond(position_of(cell, floor_state), 12.0), Color(1.0, 0.85, 0.3, 0.55)
			)
		_draw_routes(floor_state)
		_draw_mine_cells(floor_state)
		_draw_range_preview(floor_state)
	elif session.phase() == "COMBAT":
		_draw_routes(floor_state)
	_draw_landmarks(floor_state)
	_draw_doors(floor_state)
	# Painter's order: back to front, so near things cover far ones.
	var drawables: Array[Drawable] = []
	for element in floor_state.elements:
		# Stations stand on their lots on a floor with lanes, and on the floor view otherwise.
		if element.cell < 0 and not floor_state.has_lanes():
			continue
		var item := Drawable.new()
		var lift := Iso.TILE_H if element.cell < 0 else 0.0
		item.y = position_of(element.cell, floor_state).y + lift
		item.element = element
		drawables.append(item)
	_buffs = _active_buffs()
	var visitors := _enemies()
	_crowd_scale = 1.0 - 0.33 * smoothstep(8.0, 32.0, float(visitors.size()))
	var crowds := _crowds(visitors)
	var shown: Dictionary[int, int] = {}
	for enemy in visitors:
		var offset := 0.0
		if crowds.has(enemy.cell) and not enemy is BossState:
			var count: int = shown.get(enemy.cell, 0)
			var limit := 1 if crowds[enemy.cell] >= 8 else 2
			if count >= limit:
				continue
			if limit == 2:
				offset = Iso.TILE_W * (-0.12 if count == 0 else 0.12)
			shown[enemy.cell] = count + 1
		var mob := Drawable.new()
		mob.at = _drawn.get(enemy.id, Iso.cell_to_screen(enemy.cell, width))
		mob.at.x += offset
		mob.y = mob.at.y + 1.0
		mob.enemy = enemy
		drawables.append(mob)
	for ghost in _ghosts:
		var gone := Drawable.new()
		gone.ghost = ghost
		gone.at = ghost.at
		gone.y = ghost.at.y + 1.0
		drawables.append(gone)
	drawables.sort_custom(func(a: Drawable, b: Drawable) -> bool: return a.y < b.y)
	var helpers := _helpers
	for item in drawables:
		if item.ghost != null:
			_draw_ghost(item.ghost)
		elif item.element != null:
			_draw_element(item.element, floor_state)
			if helpers > 0 and item.element.cell < 0:
				_draw_helper(position_of(item.element.cell, floor_state), item.element.id)
				helpers -= 1
		else:
			_draw_enemy(item.enemy, item.at)
	if rug_cell >= 0 and session.phase() == "CONCLAVE":
		_draw_rug_preview(floor_state)
	elif not cord_available():
		_draw_landmark_captions(floor_state)
	if coaching and session.view().wave == 1 and session.phase() == "CONCLAVE" and not village:
		_draw_coaching(floor_state)
	if (
		selected_id >= 0
		and session.phase() == "CONCLAVE"
		and placing.is_empty()
		and use_cells.is_empty()
	):
		_draw_crew(floor_state)
	for tracer in _tracers:
		var progress := 1.0 - tracer.ttl / TRACER_SECONDS
		var ball := Sheets.find("projectile", "%s_yarn_ball" % tracer.kind)
		if ball != null:
			_draw_trail(tracer, progress)
			# Small, so the yarn reads as a toy and not a second weapon.
			var at := _arc(tracer, progress)
			# The ball shrinks and fades as it lands, so the struck mob stays readable.
			var land := smoothstep(0.55, 1.0, progress)
			var see := Color(1.0, 1.0, 1.0, 1.0 - 0.9 * land)
			draw_set_transform(at, 0.0, Vector2.ONE * SHOT_SCALE)
			Sheets.draw(
				self, ball, "SE", progress * TRACER_SECONDS, Vector2.ZERO, see, 1.0 - 0.55 * land
			)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			draw_line(
				tracer.from + Vector2(0, -30),
				tracer.to + Vector2(0, -20),
				Color(1.0, 0.9, 0.4, 1.0 - progress),
				3.0
			)
	_draw_mine_blasts(floor_state)
	for entry in _puffs:
		var age := _clock - entry.born
		if age < 0.0:
			continue
		var where := entry.at
		if entry.follow >= 0 and _drawn.has(entry.follow):
			where = _drawn[entry.follow]
		elif entry.follow >= 0:
			continue
		draw_set_transform(where + Vector2(0, -16), 0.0, Vector2.ONE * entry.scale)
		if entry.state == "landing_puff_overlay":
			_draw_landing(age / entry.life)
		elif entry.state == "scratched_lines_thread_overlay":
			_draw_scratches(age / entry.life)
		else:
			var fx := Sheets.find(entry.element, entry.state)
			if fx != null:
				Sheets.draw(self, fx, "FRONT", age, Vector2.ZERO)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for cell in crowds:
		_draw_crowd_size(Iso.cell_to_screen(cell, width), crowds[cell])
	# Keep the chase visible even when the cat's feet are behind a station.
	if _laser_dot.is_finite():
		var light := Sheets.find("laser_pointer", "red_dot_hopping_overlay")
		if light != null:
			var zoom := maxf(get_global_transform_with_canvas().get_scale().x, 0.01)
			Sheets.draw(self, light, "FRONT", _clock, _laser_dot, Color.WHITE, 1.15 / zoom)
	if cord_available():
		var vacuum := session.view().combat.boss
		var foot: Vector2 = _drawn.get(vacuum.id, Iso.cell_to_screen(vacuum.cell, width))
		_draw_plug(foot)


func cord_available() -> bool:
	if session.phase() != "COMBAT" or not _on_battlefield():
		return false
	var body := session.view().combat.boss
	return body != null and body.is_vacuum() and body.stage == "cord_exposed"


func _draw_plug(foot: Vector2) -> void:
	var plug := Sheets.find("vacuum_cord", "exposed")
	if plug == null:
		return
	var canvas := get_global_transform_with_canvas()
	var zoom := maxf(canvas.get_scale().x, 0.01)
	var side := 1.0 if (canvas * foot).x < get_viewport_rect().size.x * 0.5 else -1.0
	_plug_radius = 34.0 / zoom
	_plug = foot + Vector2(side * (72 + _plug_radius), 0.2 * _plug_radius)
	draw_line(foot, _plug, Plush.INK, 5 / zoom, true)
	draw_set_transform(_plug, 0.0, Vector2.ONE / zoom)
	draw_circle(Vector2.ZERO, 37 + 3 * sin(_clock * 7), Color(Plush.HONEY, 0.5), true, -1.0, true)
	draw_circle(Vector2.ZERO, 34, Plush.INK, true, -1.0, true)
	draw_circle(Vector2.ZERO, 31, Plush.HONEY, true, -1.0, true)
	Sheets.draw(self, plug, "SE", _clock, Vector2.ZERO, Color.WHITE, 0.85)
	draw_set_transform(Vector2.ZERO)


func _draw_crowd_size(at: Vector2, count: int) -> void:
	var zoom := maxf(get_global_transform_with_canvas().get_scale().x, 0.01)
	draw_set_transform(at, 0.0, Vector2.ONE * clampf(0.44 / zoom, 0.55, 2.4))
	draw_circle(Vector2.ZERO, 21, Plush.HONEY, true, -1.0, true)
	draw_circle(Vector2.ZERO, 18, Plush.INK, true, -1.0, true)
	var size := 25 if count < 100 else 18
	draw_string(
		Plush.display(),
		Vector2(-32, size * 0.34),
		str(count),
		HORIZONTAL_ALIGNMENT_CENTER,
		64,
		size,
		Plush.CREAM
	)
	draw_set_transform(Vector2.ZERO)


## Tufts of stuffing drift outwards from a visitor's feet and fall back onto the rug.
func _draw_landing(t: float) -> void:
	for i in 6:
		var side := -1 if i % 2 == 0 else 1
		var point := Vector2(side * (12 + t * (36 + 8 * i)), 16 - (60 + i * 14) * t + 104 * t * t)
		var radius := (14.0 + i) * (1.0 - t * 0.7)
		draw_circle(point, radius, Color("ffcdc9", 0.9 * (1.0 - t)), true, -1.0, true)
		draw_circle(point - Vector2(0, 4), radius * 0.8, Color(CREAM, 1.0 - t), true, -1.0, true)


func _draw_scratches(t: float) -> void:
	for i in 3:
		var end := Vector2(20, -44) + Vector2(10, 9) * (i - 1)
		var start := end - Vector2(50, -42) * smoothstep(0, 0.24, t)
		draw_line(start, end, Color(Plush.INK, 1.0 - t), 9, true)
		draw_line(start, end, Color(Plush.HONEY, 1.0 - t), 5, true)


## Where a yarn ball is along its flight, from 0 at the weapon to 1 at the target: a low arc.
func _arc(tracer: Tracer, progress: float) -> Vector2:
	return tracer.from.lerp(tracer.to, progress) + Vector2(0, -sin(progress * PI) * 40.0 - 30.0)


## A short running stitch of cream thread behind a yarn ball, fading back along its arc.
func _draw_trail(tracer: Tracer, progress: float) -> void:
	var step := TRAIL_SPAN / TRAIL_STITCHES
	for stitch in range(1, TRAIL_STITCHES + 1):
		var back := progress - step * stitch
		if back < 0.0:
			break
		var fade := 1.0 - float(stitch) / (TRAIL_STITCHES + 1)
		var colour := Color(CREAM, 0.9 * fade)
		draw_line(_arc(tracer, back), _arc(tracer, back + step * 0.5), colour, 3.0, true)


func _is_mine_stomped(element: ElementState) -> bool:
	var state := session.view()
	return (
		state.combat != null
		and _on_battlefield()
		and state.combat.stomped.get(str(element.id), 0) > state.tick
	)


func _draw_mine_cells(floor_state: FloorState) -> void:
	if placing != "mine":
		return
	for cell: int in _legal_cells(floor_state):
		var at := Iso.cell_to_screen(cell, floor_state.width)
		draw_colored_polygon(Iso.diamond(at, 8.0), Color("154744"))
		draw_colored_polygon(Iso.diamond(at, 15.0), Color("40beae"))
		draw_colored_polygon(Iso.diamond(at, 31.0), Color("b9fff0"))


static func _mine_radius() -> int:
	var effects: Array = EconomyData.element("mine").on_enter
	var effect: Dictionary = effects[0]
	return effect.radius


func _draw_mine_blasts(floor_state: FloorState) -> void:
	if not _on_battlefield():
		return
	for cell: int in _mine_blasts:
		var blast := _mine_blasts[cell]
		var progress := (_clock - blast.born) / MINE_BLAST_SECONDS
		if progress >= 1.0:
			continue
		var at := Iso.cell_to_screen(cell, floor_state.width)
		var fade := 1.0 - progress
		var radius := Iso.TILE_W * (0.28 + 0.42 * smoothstep(0.0, 0.5, progress))
		draw_set_transform(at, 0.0, Vector2(1.0, Iso.TILE_H / Iso.TILE_W))
		draw_circle(Vector2.ZERO, radius, Color("f99454", fade * 0.4), true, -1.0, true)
		draw_arc(Vector2.ZERO, radius, 0, TAU, 48, Color("ffdf80", fade), 11.0, true)
		draw_set_transform(Vector2.ZERO)
		var zoom := maxf(get_global_transform_with_canvas().get_scale().x, 0.01)
		var text := "-%d" % blast.damage
		var point := at + Vector2(0, -24.0 - 20.0 * progress) / zoom
		draw_set_transform(point, 0.0, Vector2.ONE / zoom)
		var baseline := Vector2(-60, 0)
		draw_string_outline(
			_font, baseline, text, HORIZONTAL_ALIGNMENT_CENTER, 120, 26, 6, Plush.INK
		)
		draw_string(_font, baseline, text, HORIZONTAL_ALIGNMENT_CENTER, 120, 26, CREAM)
		draw_set_transform(Vector2.ZERO)


## Each entrance an enemy just came through glows amber on the felt in front of it, fading.
func _draw_doors(floor_state: FloorState) -> void:
	for cell: int in _doors:
		var glow := 1.0 - (_clock - _doors[cell]) / DOOR_SECONDS
		if glow <= 0.0:
			continue
		var at := position_of(cell, floor_state)
		for ring in range(3):
			var colour := Color(AMBER, 0.2 * glow / (ring + 1))
			draw_colored_polygon(Iso.diamond(at, -14.0 * ring), colour)


## Draws a master standing on a point: bottom-centred, scaled to a width.
func _stand(texture: Texture2D, foot: Vector2, target_width: float) -> void:
	var scale_factor := target_width / texture.get_width()
	var size := texture.get_size() * scale_factor
	draw_texture_rect(texture, Rect2(foot - Vector2(size.x * 0.5, size.y - 8.0), size), false)


## The wooden spool stand under every placed weapon, so its pad reads as bearing the weight:
## its width on the board, and where its base and the middle of its top face sit, as fractions
## of the art's height.
const STAND_WIDTH := 106.0
const STAND_BASE := 0.74
const STAND_TOP := 0.259


## Draws the spool stand on a weapon's tile and returns the point on its top face the weapon
## stands on. Without the art the weapon stands on the tile with a soft contact shadow.
func _draw_stand(foot: Vector2) -> Vector2:
	var art := VillageScene.texture("pad_spool")
	if art == null:
		draw_colored_polygon(Iso.diamond(foot + Vector2(0, 3), 8.0), Color(0.12, 0.06, 0.18, 0.2))
		return foot
	var size := art.get_size() * (STAND_WIDTH / art.get_width()) * Vector2(1.0, 0.52)
	var top_left := foot - Vector2(size.x * 0.5, size.y * STAND_BASE)
	draw_texture_rect(art, Rect2(top_left, size), false)
	var top := top_left + Vector2(size.x * 0.5, size.y * STAND_TOP)
	# A soft contact shadow on the top face, under the weapon's feet.
	draw_set_transform(top + Vector2(0, 2), 0.0, Vector2(1.0, 0.5))
	draw_circle(Vector2.ZERO, STAND_WIDTH * 0.36, Color(0.24, 0.12, 0.06, 0.16))
	draw_circle(Vector2.ZERO, STAND_WIDTH * 0.24, Color(0.24, 0.12, 0.06, 0.18))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	return top


## Traps drawn SE or NE by the lane axis through their cell, so they span the lane.
const LANE_SPANNERS: Array[String] = [EconomyData.GATE, EconomyData.PILLOW_WALL, EconomyData.TUNNEL]


## Weapons that face the way enemies come: toward the nearest enemy while one is on the floor,
## otherwise toward the first entrance. Other pieces keep their one view.
func _weapon_facing(element: ElementState, floor_state: FloorState, center: Vector2) -> String:
	var weapon: Dictionary = CombatData.WEAPONS.get(element.kind, {})
	if weapon.is_empty():
		if element.kind in LANE_SPANNERS and element.cell >= 0:
			return Iso.lane_facing(floor_state.lanes, element.cell, floor_state.width)
		return "SE"
	var target := Vector2.INF
	var best := INF
	for enemy in _enemies():
		var seen: Vector2 = _drawn.get(enemy.id, Iso.cell_to_screen(enemy.cell, floor_state.width))
		var gap := center.distance_squared_to(seen)
		if gap < best:
			best = gap
			target = seen
	if target == Vector2.INF and not floor_state.entries.is_empty():
		var entry: int = floor_state.entries[0]
		target = Iso.cell_to_screen(entry, floor_state.width)
	if target == Vector2.INF or target.distance_squared_to(center) < 1.0:
		return _aim.get(element.id, "NW")
	var wanted := (target - center).angle()
	var current: float = _aim_angle.get(element.id, wanted)
	current += clampf(angle_difference(current, wanted), -TURN_RATE * _dt, TURN_RATE * _dt)
	_aim_angle[element.id] = current
	var facing := _facing_8(Vector2.from_angle(current))
	_aim[element.id] = facing
	return facing


## Count the paw prints in reach on the displayed basic routes. Shared tiles count once.
func route_coverage(cell: int, kind: String) -> int:
	var reach := Board.weapon_range(kind, 0)
	if reach <= 0:
		return 0
	var width := current_floor().width
	var count := 0
	for step in _route_cells:
		if Board.distance(cell, step, width) <= reach:
			count += 1
	return count


func _draw_coaching(floor_state: FloorState) -> void:
	for element in floor_state.elements:
		if element.cell >= 0 and CombatData.WEAPONS.has(element.kind):
			return
	if placing.is_empty() and use_cells.is_empty() and selected_id < 0:
		for cell: int in _route_next:
			var start := position_of(cell, floor_state)
			var end := position_of(_route_next[cell], floor_state)
			var progress := fposmod(_clock * 0.8 - float(cell) * 0.22, 1.0)
			var at := start.lerp(end, progress)
			var ahead := start.direction_to(end)
			var across := ahead.orthogonal()
			var chevron := PackedVector2Array(
				[at - (ahead - across) * 8.0, at + ahead * 9.0, at - (ahead + across) * 8.0]
			)
			var alpha := sin(PI * progress)
			draw_polyline(chevron, Color(Plush.INK, alpha), 10.0, true)
			draw_polyline(chevron, Color(AMBER, alpha), 5.0, true)
		return
	if placing != "cannon":
		return
	var legal := _legal_cells(floor_state)
	if legal.is_empty():
		return
	var recommended: int = legal.keys().reduce(
		func(best: int, cell: int) -> int:
			return cell if route_coverage(cell, placing) > route_coverage(best, placing) else best
	)
	var preview := _touch_preview == _hover_cell and legal.has(_touch_preview)
	var target := _touch_preview if preview else recommended
	var at := position_of(target, floor_state)
	var rim := Iso.diamond(at, 7.0)
	rim.append(rim[0])
	var pulse := 1.0 if preview else 0.86 + 0.14 * sin(_clock * 5.0)
	var teal := Color("71f4df", pulse)
	draw_polyline(rim, Plush.INK, 12.0, true)
	draw_polyline(rim, teal, 6.0, true)
	if target == recommended:
		preload("res://game/view/first_wave.gd").draw_star(self, at + Vector2(45, -12), teal)


## The build phase on a floor with lanes: the picked kind's legal cells lit (free lots for a
## station), nothing dimmed, so the painted deck stays readable.
func _draw_lane_build(floor_state: FloorState) -> void:
	var width := floor_state.width
	var lit := Color(1.0, 0.98, 0.85, 0.5)
	if not placing.is_empty() and EconomyData.is_station(placing):
		var taken: Dictionary[int, bool] = {}
		for element in floor_state.elements:
			taken[element.cell] = true
		for lot in range(floor_state.lots.size()):
			if not taken.has(-1 - lot):
				var centre := FloorPlate.lot_centre(floor_state.lots[lot], width)
				draw_colored_polygon(_lot_diamond(centre, 14.0), lit)
	elif not placing.is_empty() and placing != "mine" and rug_cell < 0:
		for cell: int in _legal_cells(floor_state):
			draw_colored_polygon(Iso.diamond(Iso.cell_to_screen(cell, width), 10.0), lit)
	for cell: int in use_cells:
		draw_colored_polygon(
			Iso.diamond(position_of(cell, floor_state), 12.0), Color(1.0, 0.85, 0.3, 0.55)
		)
	_draw_routes(floor_state)
	_draw_mine_cells(floor_state)
	_draw_range_preview(floor_state)


## A lot's 2x2 diamond around its centre, inset by some pixels.
static func _lot_diamond(centre: Vector2, inset: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for corner in Iso.diamond(centre, inset):
		out.append(centre + (corner - centre) * 2.0)
	return out


## Free kittens pace the front edge of occupied lots, staying clear of the lanes.
func _draw_helper(centre: Vector2, id: int) -> void:
	var walk := Sheets.find("kitten", "walk")
	if walk == null:
		return
	var time := _clock + id * 1.37
	var x := 68.0 * sin(time * 0.72)
	var foot := centre + Vector2(x, 58.0 - absf(x) * 0.5)
	var facing := "SE" if cos(time * 0.72) >= 0 else "SW"
	_soft_shadow(foot, 25.0)
	Sheets.draw(self, walk, facing, time, foot, Color.WHITE, 1.7 if stacked_choices else 1.34)


## A station on its lot: the pilot building, boarded up while a wave is under way or the battle
## camera shows it (dimmed instead when a kind has no boarded art).
func _draw_building(element: ElementState, centre: Vector2) -> bool:
	var art := FloorPlate.building(element.kind)
	var closed := not village or session.phase() == "COMBAT"
	var shut: Texture2D = FloorPlate.building(element.kind, true) if closed else null
	var tint := SHUTTERED if closed and shut == null else Color.WHITE
	if shut != null:
		art = shut
		tint = SHUT_LIGHT
	if element.id == selected_id:
		draw_colored_polygon(_lot_diamond(centre, 10.0), Color(1, 1, 1, 0.4))
	_soft_shadow(centre + Vector2(6, 10), 96.0)
	if art == null:
		var states := PackedStringArray(["idle_l%d" % element.level, "idle", "working"])
		var sheet := Sheets.first_of(element.kind, states)
		if sheet == null:
			return false
		var factor := BUILDING_WIDTH / sheet.cell.x
		draw_set_transform(centre + Vector2(0, Iso.TILE_H * 0.5), 0.0, Vector2.ONE * factor)
		Sheets.draw(self, sheet, "SE", _clock, Vector2.ZERO)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return true
	var size := art.get_size() * (BUILDING_WIDTH / art.get_width())
	var foot := centre + Vector2(0, Iso.TILE_H * 0.5 + 4.0)
	var rect := Rect2(foot - Vector2(size.x * 0.5, size.y * 0.97), size)
	draw_texture_rect(art, rect, false, tint)
	if shut != null:
		_draw_planks(rect)
	return true


## Two stitched felt straps crossed over a closed station's front, so a wave under way shows it
## shut: soft warm felt with a running stitch and a button at each end, no hard outline.
func _draw_planks(rect: Rect2) -> void:
	var middle := rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.66)
	var half := rect.size.x * 0.27
	var thick := rect.size.x * 0.05
	for tilt: float in [-0.42, 0.42]:
		var along := Vector2(half, 0.0).rotated(tilt)
		var across := Vector2(0.0, thick).rotated(tilt)
		var soft := PackedVector2Array(
			[
				middle - along - across * 1.5 + Vector2(0, 3),
				middle + along - across * 1.5 + Vector2(0, 3),
				middle + along + across * 1.5 + Vector2(0, 5),
				middle - along + across * 1.5 + Vector2(0, 5)
			]
		)
		draw_colored_polygon(soft, Color(0.25, 0.12, 0.2, 0.28))
		var edge := PackedVector2Array(
			[
				middle - along - across * 1.15,
				middle + along - across * 1.15,
				middle + along + across * 1.15,
				middle - along + across * 1.15
			]
		)
		var face := PackedVector2Array(
			[
				middle - along - across * 0.85,
				middle + along - across * 0.85,
				middle + along + across * 0.85,
				middle - along + across * 0.85
			]
		)
		draw_colored_polygon(edge, PLANK_EDGE)
		draw_colored_polygon(face, PLANK)
		draw_line(
			middle - along - across * 0.85,
			middle + along - across * 0.85,
			Color(1, 1, 1, 0.35),
			thick * 0.3
		)
		var steps := 9
		for i in steps:
			var from := -0.88 + 1.76 * float(i) / float(steps)
			var to := from + 0.1
			draw_line(middle + along * from, middle + along * to, PLANK_STITCH, 1.6)
		for nail: float in [-0.9, 0.9]:
			var spot := middle + along * nail
			draw_circle(spot + Vector2(0, 1.5), thick * 0.55, PLANK_EDGE)
			draw_circle(spot, thick * 0.5, Color(0.96, 0.84, 0.6))


## The woven arrow points northeast. Reflect it along the two screen axes.
func _draw_rug(center: Vector2, facing: String) -> void:
	var flip_x := -1.0 if facing in ["left", "down"] else 1.0
	var flip_y := 1.0 if facing in ["up", "left"] else -1.0
	draw_set_transform(center, 0.0, Vector2(flip_x, flip_y))
	var size := Vector2.ONE * Iso.TILE_W
	draw_texture_rect(Sheets.still(EconomyData.RUG, 256), Rect2(-size * 0.5, size), false)
	draw_set_transform(Vector2.ZERO)


func _draw_element(element: ElementState, floor_state: FloorState) -> void:
	var center := position_of(element.cell, floor_state)
	if element.cell < 0 and _draw_building(element, center):
		return
	if element.id == selected_id:
		draw_colored_polygon(Iso.diamond(center, -6.0), Color(1, 1, 1, 0.45))
	if element.kind == EconomyData.RUG:
		_draw_rug(center, element.facing)
		return
	var sheet := _element_sheet(element)
	if sheet != null:
		var fired: float = _fired.get(element.id, -100.0)
		var since := _clock - fired
		var sheet_time := since if sheet.loops == false else _clock
		if element.kind == EconomyData.GATE:
			sheet_time = 100.0
		if element.kind == "mine":
			var blast: MineBlast = _mine_blasts.get(element.cell)
			sheet_time = maxf(0.0, _clock - blast.born) if blast != null else 0.0
		if CombatData.WEAPONS.has(element.kind) and element.cell >= 0:
			center = _draw_stand(center)
		else:
			# A soft contact shadow, a little past the tile, so the piece sits on the felt.
			draw_colored_polygon(
				Iso.diamond(center + Vector2(0, 3), 8.0), Color(0.12, 0.06, 0.18, 0.16)
			)
			draw_colored_polygon(
				Iso.diamond(center + Vector2(0, 3), 0.0), Color(0.12, 0.06, 0.18, 0.2)
			)
		var facing := _weapon_facing(element, floor_state, center)
		if CombatData.WEAPONS.has(element.kind):
			# It rocks back along its aim as it fires, then settles.
			var kick := clampf(1.0 - since / RECOIL_SECONDS, 0.0, 1.0)
			var aim: float = _aim_angle.get(element.id, 0.0)
			center -= Vector2.from_angle(aim) * RECOIL * kick
		# A weapon with no kitten on it never fires: show it dimmed with a small warning mark.
		var unmanned := CombatData.WEAPONS.has(element.kind) and element.kitten < 0
		var tint := Color(0.66, 0.66, 0.78) if unmanned else Color.WHITE
		var fit := minf(1.0, Iso.TILE_W / sheet.cell.x)
		if CombatData.WEAPONS.has(element.kind):
			fit = 1.5 if stacked_choices else 1.38
		elif element.kind == "mine":
			fit = 1.18
			center.y += 8.0
			if _is_mine_stomped(element):
				tint = Color("9b869f")
			draw_colored_polygon(Iso.diamond(center, 16.0), Color("814352"))
			draw_colored_polygon(Iso.diamond(center, 23.0), Color("ffc779"))
		if element.cell >= 0:
			center.y += clampf((sheet.figure.y - sheet.figure.x) * fit, -9.0, 46.0)
		Sheets.draw(self, sheet, facing, sheet_time, center, tint, fit)
		if unmanned:
			_draw_unmanned_mark(center)
		_draw_weapon_buffs(element, center)
		return
	var sprite := Art.texture(element.kind)
	if sprite != null:
		_stand(sprite, center, 120.0)
		return
	if _draw_placeholder(element, center):
		return
	var color := Art.kind_color(element.kind)
	var top := center + Vector2(0, -34.0 - 6.0 * element.level)
	draw_colored_polygon(Iso.diamond(center, 14.0), color.darkened(0.35))
	draw_colored_polygon(Iso.diamond(top, 14.0), color)
	draw_line(top, center, color.darkened(0.2), 14.0)
	draw_string(
		_font, top + Vector2(-14, 6), Art.glyph(element.kind), HORIZONTAL_ALIGNMENT_CENTER, 28, 18
	)
	if element.kitten >= 0:
		draw_circle(top + Vector2(0, -16), 9.0, Art.KITTEN)


## A small, rounded meter on injured visitors. Boss stamina stays in the HUD.
func _draw_health_bar(enemy: EnemyState, at: Vector2, lift: float, zoom: float) -> void:
	var seen: int = _max_hp.get(enemy.id, 0)
	var most := maxi(seen, enemy.hp)
	_max_hp[enemy.id] = most
	if enemy.hp >= most or enemy.hp <= 0:
		return
	var unit := maxf(1.0, 0.53 / zoom)
	var start := at - Vector2(22 * unit, lift + unit * 14)
	var bar := Vector2(44 * unit, 0)
	var fraction := float(enemy.hp) / most
	var fill := Color("87e2af") if fraction > 0.5 else Plush.HONEY
	if fraction <= 0.25:
		fill = Color("ff7163")
	for layer in 2:
		var color := Plush.INK if layer == 0 else fill
		var radius := unit * (7.0 if layer == 0 else 4.0)
		var end := start + bar * (1.0 if layer == 0 else fraction)
		draw_line(start, end, color, radius * 2.0, true)
		draw_circle(start, radius, color, true, -1.0, true)
		draw_circle(end, radius, color, true, -1.0, true)


static func _enemy_pose(enemy: EnemyState, kind: String) -> String:
	var boss := enemy as BossState
	if boss != null:
		if boss.is_vacuum():
			if boss.stage == "cord_exposed":
				return boss.stage
			if boss.hp <= 0:
				return "depleted"
			return "charging_roar" if boss.stage == "charging" else boss.stage
		if boss.chase_left > 0:
			return "chase_red_dot"
		if boss.occupying:
			return "occupy"
	if kind == "crawler" and enemy.settled_drain_at > 0:
		return "settled"
	return Sheets.MOTION.get(kind, "walk")


## In large waves show two visitors per group, or one for eight or more, and the total.
## Bosses always keep their own sprite, position and stamina display.
static func _crowds(visitors: Array[EnemyState]) -> Dictionary[int, int]:
	var counts: Dictionary[int, int] = {}
	if visitors.size() >= 12:
		for visitor in visitors:
			if not visitor is BossState:
				counts[visitor.cell] = counts.get(visitor.cell, 0) + 1
		for cell: int in counts.keys():
			if counts[cell] < 4:
				counts.erase(cell)
	return counts


func _draw_enemy(enemy: EnemyState, at: Vector2) -> void:
	var name_in_art: String = Art.ALIASES.get(enemy.kind, enemy.kind)
	var sheet := Sheets.find(name_in_art, _enemy_pose(enemy, name_in_art))
	var transform := get_global_transform_with_canvas()
	var zoom := maxf(0.01, transform.get_scale().x)
	var boss := enemy is BossState
	var contact_size := 17.0 if stacked_choices else 14.0
	var radius := 78.0 if boss else maxf(38.0, contact_size / zoom) * _crowd_scale
	draw_set_transform(at, 0, Vector2(1.0, 0.42))
	draw_circle(Vector2.ZERO, radius, Color("6b2b4966"), true, -1.0, true)
	draw_circle(Vector2.ZERO, radius * 0.72, Color("52203852"), true, -1.0, true)
	draw_set_transform(Vector2.ZERO)
	if sheet != null:
		var facing: String = _facing.get(enemy.id, "SE")
		var figure := sheet.figure
		var target := 45.0 if stacked_choices else 35.0
		var grown := clampf(target / (zoom * maxf(figure.x, 1.0)), ENEMY_SCALE, 8.0) * _crowd_scale
		if stacked_choices and not boss:
			var clearance := (transform * at).y - hud_top - 76.0
			var lift := maxf(1.0, figure.y * zoom)
			grown = minf(grown, maxf(ENEMY_SCALE, clearance / lift))
		if boss:
			# Leave room for the header as a large boss steps over the back rail.
			var clearance := (transform * at).y - 78.0
			grown = clampf(clearance / maxf(1.0, figure.y * zoom), 0.76, 1.35)
		var landed: float = _struck.get(enemy.id, -100.0)
		var struck := _clock - landed
		var pop := (
			1.0 - struck / STRUCK_SECONDS if struck >= 0.0 and struck < STRUCK_SECONDS else 0.0
		)
		var tint := Color.WHITE.lerp(STRUCK_FLASH, pop)
		var scale_now := grown * (1.0 + STRUCK_POP * pop)
		var time := _clock if boss else _clock + float(enemy.id % 7) * 0.07
		if boss and not sheet.loops:
			time = float((enemy as BossState).stage_tick) / Session.TICKS_PER_SECOND
		var chase := (enemy as BossState).chase_left if boss else 0
		if chase > 0:
			var t := 1.0 - float(chase) / CombatData.LASER_CHASE_TICKS
			var dot := Vector2(102 * cos(3 * PI * t), 14 - 34 * absf(sin(6 * PI * t))) * grown
			_laser_dot = at + dot
			facing = "SE" if dot.x > 0 else "SW"
		Sheets.draw(self, sheet, facing, time, at, tint, scale_now)
		_draw_mob_overlays(enemy, name_in_art, at)
		if not boss:
			_draw_health_bar(enemy, at, figure.y * scale_now, zoom)
		return
	var sprite := Art.texture(enemy.kind)
	if sprite != null:
		_stand(sprite, at, 170.0 if boss else 96.0)
	else:
		var body := at + Vector2(0, -16)
		draw_circle(body, 14.0, Art.enemy_color(enemy.kind))
		draw_string(
			_font,
			body + Vector2(-14, 6),
			Art.glyph(enemy.kind),
			HORIZONTAL_ALIGNMENT_CENTER,
			28,
			16
		)
	if not boss:
		_draw_health_bar(enemy, at, 92.0 if sprite != null else 32.0, zoom)


func _enemies() -> Array[EnemyState]:
	var out: Array[EnemyState] = []
	var combat := session.view().combat
	if combat == null or session.view().phase != "COMBAT" or not _on_battlefield():
		return out
	out.append_array(combat.enemies)
	for body in combat.bosses:
		if body.floor == session.view().floors.size() - 1:
			out.append(body)
	return out


func _enemy(id: int) -> EnemyState:
	for enemy in _enemies():
		if enemy.id == id:
			return enemy
	return null


func _element(floor_state: FloorState, id: int) -> ElementState:
	for element in floor_state.elements:
		if element.id == id:
			return element
	return null
