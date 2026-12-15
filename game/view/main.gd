extends Node
## The graphical client: a Session driven from the render loop, drawn as parallax layers.
## Text play (tools/play.gd) shares the same Session, so nothing here changes outcomes.

const Run = preload("res://sim/run.gd")
const Presentation = preload("res://tools/presentation.gd")
const Session = preload("res://game/session.gd")
const CameraRig = preload("res://game/view/camera_rig.gd")
const BoardView = preload("res://game/view/board_view.gd")
const Plush = preload("res://game/view/plush.gd")
const Hud = preload("res://game/view/hud.gd")
const Iso = preload("res://game/view/iso.gd")
const TowerView = preload("res://game/view/tower_view.gd")
const Story = preload("res://game/view/tower_story.gd")
const ScoutReport = preload("res://game/view/scout_report.gd")
const EconomyData = preload("res://definitions/economy.gd")
const StationsView = preload("res://game/view/stations_view.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Sfx = preload("res://game/view/sfx.gd")
const Backdrop = preload("res://game/view/backdrop.gd")
const DebugLog = preload("res://game/view/debug_log.gd")
const Telemetry = preload("res://game/telemetry.gd")
const ConsentCard = preload("res://game/view/consent_card.gd")
const TelemetryUpload = preload("res://game/telemetry_upload.gd")
const UiDriver = preload("res://game/view/ui_driver.gd")
const FloorPlate = preload("res://game/view/floor_plate.gd")
const FloorState = preload("res://sim/state/floor_state.gd")
const Layout = preload("res://sim/layout.gd")
const Board = preload("res://sim/board.gd")

## The near leaf covers the left edge of the board and its captions, so it stays off until the
## layout leaves it room.
const SHOW_FOREGROUND := false
const DEFAULT_SEED := 1
const SAVE_SLOT := "user://graphical.json"

var session: Session
var rig := CameraRig.new()
var board := BoardView.new()
var hud := Hud.new()
var sfx := Sfx.new()
var room := Backdrop.new()
var tower := TowerView.new()
static var _rearranged := false
static var _show_restart_intro := false
static var _restart_speed := 1
var story := Story.new()
var passage := preload("res://game/view/floor_passage.gd").new()
var sound := Button.new()
var _restart_button := Button.new()
var _restart_dialog := preload("res://game/view/restart_dialog.gd").new()
var _resume_after_restart := false
var context_button := Button.new()
var scout := ScoutReport.new()
var consent_card: ConsentCard
var stations := StationsView.new()
var foreground := Backdrop.new(true)
var debug_log := DebugLog.new()
## The local playtest log; null without the tester's yes, when CAT_TOWER_TELEMETRY=0 or when
## the file cannot be made.
var telemetry: Telemetry = null
var _seed := DEFAULT_SEED
var _uploader: TelemetryUpload = null
# Review aid: CAT_TOWER_SHOT=path saves the window as a PNG after CAT_TOWER_SHOT_FRAME frames.
var _shot_path := _review_env("CAT_TOWER_SHOT")
var _shot_frame := maxi(_review_env("CAT_TOWER_SHOT_FRAME").to_int(), 120)
var _frames := 0
# Review aids: CAT_TOWER_AUTOPLAY=1 starts every wave and takes floor choice 0 at once;
# CAT_TOWER_SHOT_PHASE=NAME saves the shot a moment after the run first reaches that phase.
var _autoplay := _review_env("CAT_TOWER_AUTOPLAY") == "1"
var _shot_phase := _review_env("CAT_TOWER_SHOT_PHASE")
var _phase_frames := 0
var _view := "wave"
var _fitted_phase := ""
var _fitted_bounds := Rect2()


## Review and test aids read CAT_TOWER_* variables only in debug builds, so an exported game
## ignores its environment (no granting items or injecting commands from outside the process).
static func _review_env(variable: String) -> String:
	return OS.get_environment(variable) if OS.is_debug_build() else ""


func _ready() -> void:
	var seed_value := DEFAULT_SEED
	var env_seed := _review_env("CAT_TOWER_SEED")
	if env_seed.is_valid_int():
		seed_value = env_seed.to_int()
	var slot := _review_env("CAT_TOWER_SAVE")
	var path := SAVE_SLOT if slot.is_empty() else slot
	var fresh := not FileAccess.file_exists(path)
	var opened := Session.open(path, seed_value, Run.V1_RULES)
	if opened.session == null:
		push_error("Could not open a session: %s" % opened.error)
		get_tree().quit(1)
		return
	session = opened.session
	# Review aid: CAT_TOWER_LAYOUT=<id> draws the first floor of a run at wave 1 from that layout,
	# keeping its stations on the same lots. Such a session is never saved, so no save or replay
	# holds the swapped floor.
	var review_layout: FloorState = Layout.floor_from(_review_env("CAT_TOWER_LAYOUT"))
	if review_layout != null and session.view().wave == 1 and session.view().floors.size() == 1:
		session.checkpoint_path = ""
		review_layout.elements = session.view().floors[0].elements
		session.run.s.floors[0] = review_layout
		session.run.routes = Board.routes(
			review_layout, 100, session.run.ruleset.weapons_block_path
		)
		session.run.preview = Run.Combat.preview(session.run.s)
	session.live = true
	if _show_restart_intro:
		session.submit({"op": "set_speed", "speed": _restart_speed})
	RenderingServer.set_default_clear_color(Color(0.17, 0.11, 0.13))
	room.bind(session)
	add_child(room)
	add_child(rig)
	rig.layer(3).add_child(board)
	board.bind(session)
	foreground.bind(session)
	add_child(foreground)
	tower.bind(session)
	tower.visit.connect(show_view)
	tower.floor_picked.connect(show_view.bind("tower"))
	add_child(tower)
	stations.bind(session)
	stations.right_margin = hud.panel_width()
	add_child(stations)
	add_child(sfx)
	sfx.bind(session)
	var safe_text := _review_env("CAT_TOWER_SAFE").split(",")
	if safe_text.size() == 4:
		hud.safe_override = Vector4(
			safe_text[0].to_float(),
			safe_text[1].to_float(),
			safe_text[2].to_float(),
			safe_text[3].to_float()
		)
	hud.force_mobile = _review_env("CAT_TOWER_MOBILE") == "1"
	add_child(hud)
	hud.bind(session)
	hud.button_pressed.connect(sfx.play_action.bind("click"))
	hud.command_sent.connect(_fit)
	hud.guide_closed.connect(_fit)
	hud._popup.visibility_changed.connect(_fit, CONNECT_DEFERRED)
	add_child(debug_log)
	# Keep the shop and inventory clear. F3 opens the log on demand.
	debug_log.visible = false
	hud.replied.connect(debug_log.on_reply)
	var overlay := CanvasLayer.new()
	overlay.layer = 80
	add_child(overlay)
	passage._map.bind(session)
	overlay.add_child(passage)
	overlay.add_child(story)
	story.chosen.connect(_story_choice)
	story.startled.connect(sfx.play_rumble)
	overlay.add_child(sound)
	sound.theme = Plush.button_theme()
	sound.custom_minimum_size = Vector2(90, 48)
	sound.pressed.connect(sfx.toggle_sound)
	context_button.theme = sound.theme
	context_button.custom_minimum_size = Vector2(96, 48)
	context_button.pressed.connect(_show_context)
	context_button.hide()
	overlay.add_child(context_button)
	_restart_button.theme = sound.theme
	_restart_button.text = "Restart"
	_restart_button.custom_minimum_size = Vector2(90, 48)
	_restart_button.pressed.connect(_confirm_restart)
	overlay.add_child(_restart_button)
	scout.guide_requested.connect(_guide)
	scout.theme = sound.theme
	overlay.add_child(scout)
	add_child(_restart_dialog)
	_restart_dialog.chosen.connect(_restart_choice)
	sfx.mute_changed.connect(_sound_label)
	_sound_label(sfx.muted)
	_seed = session.view().seed
	hud.item_picked.connect(_on_item_picked)
	hud.use_picked.connect(_on_use_picked)
	hud.view_requested.connect(show_view)
	hud.replied.connect(_log_command)
	hud.new_run_requested.connect(_confirm_restart)
	hud.item_picked.connect(func(kind: String) -> void: _log_ui("pick_item", kind))
	hud.use_picked.connect(
		func(kind: String, _f: int, _c: Array[int]) -> void: _log_ui("pick_use", kind)
	)
	hud.view_requested.connect(func(view: String) -> void: _log_ui("view", view))
	board.cell_tapped.connect(_on_cell_tapped)
	board.lot_tapped.connect(_on_slot_tapped)
	stations.slot_tapped.connect(_on_slot_tapped)
	board.choice_tapped.connect(_on_choice_tapped)
	board.cord_tapped.connect(hud.send.bind({"op": "unplug"}))
	get_viewport().size_changed.connect(_fit)
	_fit()
	story.visibility_changed.connect(_fit)
	if (
		(fresh or _rearranged or _show_restart_intro)
		and not _autoplay
		and _shot_path.is_empty()
		and _review_env("CAT_TOWER_UI").is_empty()
	):
		_rearranged = false
		story.present(session)
	_show_restart_intro = false
	_start_telemetry()
	# Review aid: CAT_TOWER_COMMANDS is a JSON array of commands sent before the first frame.
	# Review aid: CAT_TOWER_GRANT=kind,kind puts one of each in storage, so they can be placed.
	for granted in _review_env("CAT_TOWER_GRANT").split(",", false):
		var held: int = session.view().inventory.get(granted, 0)
		session.view().inventory[granted] = held + 1
	var commands_text := _review_env("CAT_TOWER_COMMANDS")
	var commands: Variant = (
		JSON.parse_string(commands_text) if not commands_text.is_empty() else null
	)
	if commands is Array:
		for command: Variant in commands:
			var typed: Dictionary = command if command is Dictionary else {}
			if not typed.is_empty():
				session.submit(typed)
		_fit()
	# Test aid: CAT_TOWER_UI=scenario:NAME or remote:DIR drives the scene with real input events.
	if not _review_env("CAT_TOWER_UI").is_empty():
		var driver := UiDriver.new()
		driver.setup(session, hud, board, rig, stations, tower, show_view)
		add_child(driver)
	if _review_env("CAT_TOWER_TOWER") == "1":
		show_view("tower")
	if _review_env("CAT_TOWER_VIEW") != "":
		show_view(_review_env("CAT_TOWER_VIEW"))
		var shown_floor := _review_env("CAT_TOWER_STATION_FLOOR")
		if shown_floor.is_valid_int():
			stations.floor_index = shown_floor.to_int()


func _process(delta: float) -> void:
	if session == null:
		return
	rig.steady = not hud.picked.is_empty() or session.phase() == "FLOOR_CHOICE"
	board.coaching = hud.coaching
	board.selected_id = hud.selected.id if hud.selected != null else -1
	var pan_pixels := rig.pan * rig.base_zoom * rig.zoom_factor
	room.pan_pixels = pan_pixels
	foreground.pan_pixels = pan_pixels
	_frames += 1
	debug_log.lift(hud.bottom_cover())
	if not _shot_phase.is_empty() and session.phase() == _shot_phase:
		_phase_frames += 1
	var shot_due := _phase_frames == 20 if not _shot_phase.is_empty() else _frames == _shot_frame
	if shot_due and not _shot_path.is_empty():
		get_viewport().get_texture().get_image().save_png(_shot_path)
		get_tree().quit()
	if _autoplay and _phase_frames == 0:
		if session.phase() == "CONCLAVE":
			session.submit({"op": "set_speed", "speed": 4})
			session.submit({"op": "start_wave"})
		elif session.phase() == "FLOOR_CHOICE":
			session.submit({"op": "choose_floor", "index": 0})
	if session.phase() != _fitted_phase:
		var previous := _fitted_phase
		_fitted_phase = session.phase()
		scout.hide()
		context_button.text = "Help" if ScoutReport.can_guide(session.view()) else "Scout"
		if _fitted_phase == "PAUSED":
			context_button.text = "Play data"
		# The foreground leaf would hide the layout captions while a floor is being chosen.
		foreground.visible = (
			SHOW_FOREGROUND and _fitted_phase != "FLOOR_CHOICE" and _view == "wave"
		)
		if _autoplay:
			print("phase %s wave %d" % [_fitted_phase, session.view().wave])
		if _fitted_phase == "FLOOR_CHOICE":
			# Follow the next deck even if the player inspected an older floor.
			stations.floor_index = -1
			tower.floor_index = -1
		if _fitted_phase in ["VICTORY", "FAILURE"] and not _autoplay:
			story.present(session)
		show_view("wave" if _fitted_phase in ["COMBAT", "FLOOR_CHOICE"] else _view)
		if previous == "COMBAT" and _fitted_phase == "FLOOR_CHOICE":
			passage.play(false)
		elif previous == "FLOOR_CHOICE" and _fitted_phase == "CONCLAVE":
			passage.play(true)
		if _fitted_phase == "CONCLAVE" and session.run.preview.has("boss"):
			if ScoutReport.bed_guards(session.view().floors[-1]) == 0:
				hud.toast("The bed is exposed! Tap Scout to prepare.")
			else:
				hud.toast("Tap Scout for the boss’s weak spot.")
	var inspecting := is_instance_valid(hud.inspector.inspection)
	_update_corner_controls(inspecting)
	if inspecting:
		return
	var events := session.advance(int(delta * 1_000_000.0))
	if telemetry != null:
		telemetry.frame(delta)
		if not events.is_empty():
			telemetry.events(events, _telemetry_state())
	if not events.is_empty():
		hud.notes.on_events(events)
		board.on_events(events)
		sfx.on_events(events)
		debug_log.on_events(events)


## A release build asks on first launch and records only after a yes; a debug build records as
## before, and CAT_TOWER_CONSENT=ask shows the question in a debug build for review.
func _start_telemetry() -> void:
	if not Telemetry.enabled():
		return
	if OS.is_debug_build() and _review_env("CAT_TOWER_CONSENT") != "ask":
		_open_telemetry()
	elif Telemetry.consent() == "yes":
		_open_telemetry()
	elif not story.visible and (Telemetry.consent() == "" or OS.is_debug_build()):
		_ask_consent()


func _guide() -> void:
	show_view("wave")
	hud.cancel()
	hud.start_guide()
	_fit()


func _show_context() -> void:
	if session.is_paused():
		_ask_consent()
	elif session.phase() == "CONCLAVE":
		scout.present(session, hud.notes.details)


func _ask_consent() -> void:
	consent_card = ConsentCard.new()
	consent_card.answered.connect(_on_consent)
	add_child(consent_card)


func _on_consent(yes: bool) -> void:
	Telemetry.set_consent(yes)
	if yes and telemetry == null:
		_open_telemetry()
	elif not yes and telemetry != null:
		telemetry.close("consent_withdrawn")
		telemetry = null
	if session.is_paused():
		hud.toast("Sharing your play log: %s" % ("on" if yes else "off"))


func _open_telemetry() -> void:
	telemetry = Telemetry.new().open({"seed": _seed, "rules": session.rules})
	if telemetry != null:
		telemetry.catch_errors()
		_send_logs()


## Sends earlier logs once per launch: a release build to the address in project settings, a
## debug build only to CAT_TOWER_UPLOAD_URL.
func _send_logs() -> void:
	var url := (
		_review_env("CAT_TOWER_UPLOAD_URL")
		if OS.is_debug_build()
		else TelemetryUpload.configured_url()
	)
	if url.is_empty() or _uploader != null:
		return
	_uploader = TelemetryUpload.new()
	_uploader.url = url
	_uploader.skip = telemetry.path.get_file()
	add_child(_uploader)
	_uploader.send_pending()


func _log_command(command: Dictionary, error: String) -> void:
	if telemetry != null:
		telemetry.command(command, error, session.view().tick, session.phase())


func _log_ui(action: String, detail: String = "") -> void:
	if telemetry != null:
		telemetry.ui(action, detail)


func _telemetry_state() -> Dictionary:
	var s := session.view()
	return {
		"wave": s.wave,
		"tick": s.tick,
		"phase": s.phase,
		"comfort": s.comfort,
		"fish": s.fish,
		"floors": s.floors.size(),
	}


## F4: packs the logs into one zip and shows its folder, so a tester can send it by hand.
func _export_telemetry() -> void:
	var zip := Telemetry.export()
	if zip.is_empty():
		hud.toast("No telemetry logs yet.")
		return
	if telemetry != null:
		telemetry.ui("export")
	OS.shell_show_in_file_manager(zip)
	hud.toast("Telemetry zipped for sending: %s" % zip.get_file())


func _exit_tree() -> void:
	if telemetry != null:
		telemetry.close()


func _fit() -> void:
	hud.fit_window()
	sound.tooltip_text = "" if hud.portrait else "Music and sound effects (M)"
	board.stacked_choices = hud.portrait
	board.hud_top = hud.top_height()
	board.refresh_planning()
	var bounds := board.view_bounds()
	if bounds.size == Vector2.ZERO:
		return
	if bounds != _fitted_bounds:
		rig.reset_view()
		_fitted_bounds = bounds
	var size := get_viewport().get_visible_rect().size
	var sound_y := 116 + hud.safe.x if hud.portrait else size.y - 66 - hud.safe.y
	if story.visible:
		sound_y = 8 + hud.safe.x
	sound.position = Vector2(size.x - 106 - hud.safe.w, sound_y)
	context_button.position = sound.position - (Vector2(104, 0) if hud.portrait else Vector2(0, 56))
	_restart_button.position = (
		sound.position - (Vector2(202, 0) if hud.portrait else Vector2(0, 112))
	)
	_update_corner_controls(is_instance_valid(hud.inspector.inspection))
	var cover := hud.insets()
	var top := hud.top_height()
	if hud.portrait and _view == "wave" and session.phase() in ["COMBAT", "PAUSED"]:
		top += 76.0
	var choosing := _view == "wave" and session.phase() == "FLOOR_CHOICE"
	if choosing:
		cover = Vector2(hud.safe.w, (26.0 if hud.portrait else 72.0) + hud.safe.y)
		top = (302.0 if hud.portrait else 167.0) + hud.safe.x
	var left := hud.safe.z
	if not hud.portrait and hud._popup.visible:
		left += Hud.PANEL_WIDTH + 24.0
	var room := Vector2(size.x - left - cover.x, size.y - top - cover.y)
	var margin := 0.96 if choosing else (0.995 if hud.portrait else 0.96)
	rig.base_zoom = minf(room.x / bounds.size.x, room.y / bounds.size.y) * margin
	rig.min_zoom = 1.0 if hud.portrait else 0.6
	rig.zoom_factor = maxf(rig.zoom_factor, rig.min_zoom)
	rig.pan_limit = bounds.size * Vector2(0.5, 0.3)
	rig.center_shift = Vector2((left - cover.x) * 0.5, (top - cover.y) * 0.5)
	rig.focus = bounds.get_center()
	if _view == "tower":
		var live := session.phase() in ["COMBAT", "PAUSED"]
		var bottom := cover.y if live else (100.0 if hud.portrait else 12.0) + hud.safe.y
		var free := Rect2(hud.safe.z, top, size.x - hud.safe.z - cover.x, size.y - top - bottom)
		var deck := tower.fit(free, hud.portrait)
		rig.visible = tower.reached(tower.shown_index())
		rig.base_zoom = minf(deck.size.x / bounds.size.x, deck.size.y / bounds.size.y) * 0.88
		rig.center_shift = deck.get_center() - size * 0.5
	stations.right_margin = cover.x


func _update_corner_controls(inspecting: bool) -> void:
	sound.visible = not inspecting
	_restart_button.visible = not inspecting and not story.visible and not scout.visible
	context_button.visible = (
		not inspecting
		and not story.visible
		and _view != "tower"
		and (session.phase() == "CONCLAVE" or (session.is_paused() and Telemetry.enabled()))
	)
	if inspecting and scout.visible:
		scout.hide()


func _on_use_picked(kind: String, _floor_index: int, cells: Array[int]) -> void:
	board.clear_rug()
	board.moving_kind = hud.selected.kind if kind == "relocate" and hud.selected != null else ""
	board.use_cells.clear()
	for cell in cells:
		board.use_cells[cell] = true


func _on_item_picked(kind: String) -> void:
	hud.using.clear()
	board.use_cells.clear()
	board.placing = kind
	stations.placing = kind
	hud.select_element(null)


## A slot tapped in the floor view: select the station on it, or place the picked item there.
func _on_slot_tapped(floor_index: int, cell: int) -> void:
	board.clear_rug()
	if _view == "floor" and not hud.using.is_empty():
		_on_cell_tapped(cell)
		return
	var floor_state := session.view().floors[floor_index]
	var found: ElementState = null
	for element in floor_state.elements:
		if element.cell == cell:
			found = element
	if _view == "wave":
		# Looking at a boarded shop opens its own floor. No item is placed on this tap.
		if found == null or not hud.picked.is_empty() or not hud.using.is_empty():
			hud.toast(Presentation.text("view_tip.station_floor_only", Presentation.DEFAULT_LOCALE))
			return
		stations.floor_index = floor_index
		show_view("floor")
	if found != null:
		stations.selected_id = found.id
		board.selected_id = found.id
		hud.select_element(found)
	elif not hud.picked.is_empty():
		hud.send({"op": "place", "kind": hud.picked, "cell": cell, "floor": floor_index})
		var left: int = session.view().inventory.get(hud.picked, 0)
		if left <= 0:
			hud.picked = ""
			board.placing = ""
			stations.placing = ""
	else:
		stations.selected_id = -1
		board.selected_id = -1
		hud.select_element(null)


func _on_cell_tapped(cell: int) -> void:
	if not hud.using.is_empty():
		if board.use_cells.has(cell):
			var command := hud.using.duplicate()
			command.cell = cell
			hud.send(command)
		hud.using = {}
		board.use_cells.clear()
		return
	if board.rug_cell >= 0:
		var origin := board.rug_cell
		var facing: String = (
			board.rug_default if cell == origin else board.rug_targets.get(cell, "")
		)
		board.clear_rug()
		if not facing.is_empty():
			_place_on_board(origin, facing)
			return
	var element := board.element_at(cell)
	if element != null:
		board.selected_id = element.id
		hud.select_element(element)
	elif hud.picked == EconomyData.RUG:
		if board.aim_rug(cell):
			hud.toast("Tap the rug to place it or a lit tile to aim.")
		else:
			hud.toast("Pick a free lane tile for the rug.")
	elif not hud.picked.is_empty():
		if not board.can_place(cell):
			var floor_state := board.current_floor()
			if floor_state != null and floor_state.goal == cell:
				hud.toast("Keep the Nap Spot clear. Pick any lit tile.")
			else:
				hud.toast("Pick a lit tile for %s." % Hud._name(hud.picked))
			return
		if board.tapped_by_touch and not board.touch_repeat:
			# The first touch on a tile previews the placement; a second places it.
			hud.toast("Tap the same tile again to place it here.")
			return
		_place_on_board(cell)
	else:
		board.selected_id = -1
		hud.select_element(null)


func _place_on_board(cell: int, facing := "") -> void:
	var command := {"op": "place", "kind": hud.picked, "cell": cell}
	if not facing.is_empty():
		command.facing = facing
	hud.send(command)
	var left: int = session.view().inventory.get(hud.picked, 0)
	if left <= 0:
		hud.picked = ""
		board.placing = ""
		stations.placing = ""


func _sound_label(muted: bool) -> void:
	sound.text = "Unmute" if muted else "Mute"


func _confirm_restart() -> void:
	_resume_after_restart = session.phase() == "COMBAT"
	if _resume_after_restart:
		session.submit({"op": "pause"})
	hud.set_process_input(false)
	_restart_dialog.present()


func _restart_choice(action: String) -> void:
	hud.set_process_input(true)
	if action == "cancel":
		_cancel_restart()
	else:
		_story_choice(action)


func _cancel_restart() -> void:
	if _resume_after_restart:
		session.submit({"op": "resume"})
	_resume_after_restart = false
	if _restart_button.visible:
		_restart_button.grab_focus()


func _story_choice(action: String) -> void:
	if action == "play":
		if session.view().wave == 1 and session.view().prestige_generation == 0:
			_guide()
		story.dismiss()
		rig.arrive(get_viewport().get_visible_rect().size.y * 0.55)
		await story.hidden
		if Telemetry.enabled() and telemetry == null and Telemetry.consent() == "":
			_ask_consent()
		return
	var command := {"op": "human_prestige"}
	if action != "human_prestige":
		var seed_value := session.view().seed
		if action == "fresh":
			seed_value = randi_range(1, Session.MAX_SEED - 1)
			if seed_value >= session.view().seed:
				seed_value += 1
		command = {"op": "new_run", "seed": seed_value}
	var reply := session.submit(command)
	if not str(reply.error).is_empty():
		_cancel_restart()
		story.hide()
		hud.toast("Could not save the new tower. Check your storage.")
		return
	_log_ui(action)
	_show_restart_intro = action in ["retry", "fresh"]
	_restart_speed = session.speed
	_rearranged = action == "human_prestige"
	get_tree().reload_current_scene.call_deferred()


func _on_choice_tapped(index: int) -> void:
	hud.send({"op": "choose_floor", "index": index})


## Camera controls: wheel and trackpad pinch zoom, right or middle drag and trackpad
## two-finger scroll pan, Home to reset.
## Two fingers on the board: pinch to zoom, drag to pan. One finger stays a tap.
var _touches := {}
var _drag_travel := 0.0
## How far a finger may move and still be a tap, in units.
const TAP_SLOP := 12.0


func _touch_gesture(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event
		if touch.pressed:
			_drag_travel = 0.0
			_touches[touch.index] = touch.position
		else:
			_touches.erase(touch.index)
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event
		if (
			_touches.size() == 1
			and hud.is_mobile()
			and hud.picked.is_empty()
			and hud.using.is_empty()
			and not hud.owns_finger()
		):
			# One finger drags the board once it has moved past a tap's slop.
			_drag_travel += drag.relative.length()
			if _drag_travel > TAP_SLOP:
				rig.pan_by(drag.relative)
		elif _touches.size() == 2 and _touches.has(drag.index):
			var before := _finger_gap()
			_touches[drag.index] = drag.position
			var after := _finger_gap()
			if before > 8.0 and after > 8.0:
				rig.zoom_by(after / before)
			rig.pan_by(drag.relative * 0.5)
		elif _touches.has(drag.index):
			_touches[drag.index] = drag.position


func _finger_gap() -> float:
	var points: Array = _touches.values()
	var first: Vector2 = points[0]
	var second: Vector2 = points[1]
	return first.distance_to(second)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		if session != null and session.live and session.phase() == "COMBAT" and not _autoplay:
			session.submit({"op": "pause"})


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(hud.inspector.inspection):
		return
	if hud.crew.visible:
		if event.is_action_pressed("ui_cancel"):
			hud.crew.hide()
		return
	if scout.visible:
		if event.is_action_pressed("ui_cancel"):
			scout.hide()
		return
	if story.visible or is_instance_valid(consent_card) or _restart_dialog.visible:
		return
	_touch_gesture(event)
	if event is InputEventMouseButton:
		var button: InputEventMouseButton = event
		if button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
			rig.zoom_by(1.1)
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			rig.zoom_by(1.0 / 1.1)
	elif event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event
		if motion.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE) != 0:
			rig.pan_by(motion.relative)
	elif event is InputEventMagnifyGesture:
		var pinch: InputEventMagnifyGesture = event
		rig.zoom_by(pinch.factor)
	elif event is InputEventPanGesture:
		var swipe: InputEventPanGesture = event
		rig.pan_by(-swipe.delta * 8.0)
	elif event is InputEventKey:
		var key: InputEventKey = event
		if key.pressed and key.keycode == KEY_ESCAPE:
			hud.cancel()
		elif key.pressed and not key.echo and key.keycode == Telemetry.EXPORT_KEY:
			_export_telemetry()
			board.selected_id = -1
		elif key.pressed and not key.echo and key.keycode == Telemetry.CONSENT_KEY:
			if Telemetry.enabled():
				_on_consent(Telemetry.consent() != "yes")
		elif key.pressed and key.keycode == KEY_HOME:
			rig.reset_view()
		elif key.pressed and key.keycode == KEY_T:
			toggle_tower()
		elif key.pressed and key.keycode == KEY_1:
			show_view("tower")
		elif key.pressed and key.keycode == KEY_2:
			show_view("floor")
		elif key.pressed and key.keycode == KEY_3:
			show_view("wave")
		elif key.pressed and key.keycode == KEY_TAB:
			show_view(_next_view())
		elif key.pressed and key.keycode == KEY_LEFT and _view == "floor":
			_page(-1)
		elif key.pressed and key.keycode == KEY_RIGHT and _view == "floor":
			_page(1)


## Pages the floor view to the previous (-1) or next (+1) floor.
func _page(step: int) -> void:
	stations.page(step)
	show_view("floor")


## Switches between the wave board and the whole-tower overview.
func toggle_tower() -> void:
	show_view("wave" if tower.visible else "tower")


## The tower picks a storey, the floor manages stations and the wave focuses on combat.
func show_view(view: String) -> void:
	var switching := view != _view
	var from_tower := _view == "tower"
	board.clear_rug()
	var shown := -1
	if view == "floor":
		shown = stations.floor_index
	elif view == "tower":
		shown = tower.floor_index
	var floors := session.view().floors
	# The tower view may show a floor the cat has not reached yet: a misted card, no board.
	var unreached := view == "tower" and not tower.reached(tower.shown_index())
	var index := floors.size() - 1 if shown < 0 else clampi(shown, 0, floors.size() - 1)
	var plated := (
		not floors.is_empty()
		and (view != "wave" or session.phase() != "FLOOR_CHOICE")
		and not FloorPlate.plate_id(floors[index]).is_empty()
	)
	var on_board := view == "wave" or (plated and not unreached)
	board.floor_index = -1 if unreached else shown
	board.village = view != "wave"
	# The tower view only shows state: taps on its board do nothing.
	board.set_process_unhandled_input(on_board and view != "tower")
	tower.visible = view == "tower"
	if view == "tower":
		stations.floor_index = shown if not unreached else -1
	stations.visible = view != "wave" and not plated and not unreached
	rig.visible = on_board
	foreground.visible = SHOW_FOREGROUND and view == "wave" and session.phase() != "FLOOR_CHOICE"
	if view == "wave":
		# Nothing is left half-placed or selected on a station when the battle view comes up.
		if EconomyData.is_station(board.placing) or EconomyData.is_station(stations.placing):
			board.placing = ""
			stations.placing = ""
		if hud.selected != null and EconomyData.is_station(hud.selected.kind):
			board.selected_id = -1
			stations.selected_id = -1
	if hud.shown_floor != board.floor_index:
		hud.selected = null
		hud.using = {}
		board.use_cells.clear()
		stations.selected_id = -1
	hud.shown_floor = board.floor_index
	hud.view = view
	_view = view
	_fit()
	if switching:
		if view == "tower":
			tower.enter()
		elif from_tower and hud.portrait:
			rig.arrive(96.0)
		elif not from_tower:
			rig.arrive(38.0 if view == "wave" else -38.0)


func _next_view() -> String:
	match _view:
		"wave":
			return "floor"
		"floor":
			return "tower"
	return "wave"
