extends RefCounted
## Click-driven scenarios for the graphical client. They run inside the real scene through
## game/view/ui_driver.gd, which sends mouse, touch and key events and reads the screen back.
## `just ui-playtest` runs them (and a short one runs in `just verify`): see docs/TESTING.md.
##
## What a scenario fails on: any engine error, a button that does nothing, a click that the rules
## refuse without telling the player why, a valid action with no way to do it on screen.

const Driver = preload("res://game/view/ui_driver.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const EconomyData = preload("res://definitions/economy.gd")
const Art = preload("res://game/view/art.gd")
const Sheets = preload("res://game/view/sheets.gd")
const ItemCard = preload("res://game/view/item_card.gd")
const Hud = preload("res://game/view/hud.gd")
const Board = preload("res://sim/board.gd")
const Scout = preload("res://game/view/scout_report.gd")

## Commands the player may legitimately have no button for yet. Anything else the rules offer
## that the screen cannot do is a finding. One op per line in tests/ui_known_gaps.txt.
const KNOWN_GAPS_PATH := "res://tests/ui_known_gaps.txt"

## The text a button starts with, to the command whose badge it must carry
## (art/export/app/command_icons).
const ICON_BUTTONS := {
	"upgrade ": "upgrade",
	"demolish ": "demolish",
	"pack up ": "pack_up",
	"start wave": "start_wave",
	"reroll": "reroll",
	"new run": "new_run",
	"pause": "pause",
	"resume": "resume",
}
## Buttons that may do nothing when pressed.
const NO_OP_BUTTONS: Array[String] = ["(current)"]
## Buttons the button sweep leaves alone (they end the phase or the run).
const SWEEP_SKIPS: Array[String] = ["start wave", "new run"]

## The text each command's button carries, to tell which commands the screen can send.
const OP_BUTTONS := {
	"start_wave": "start wave",
	"buy": "buy ",
	"upgrade": "upgrade ",
	"demolish": "demolish ",
	"reroll": "reroll",
	"set_speed": "x4",
	"pause": "pause",
	"resume": "resume",
	"use": "use ",
	"toggle": " gate",
	"reserve": "reserve",
	"claim": "claim ",
	"assign": "crew:",
}
## Commands done by tapping the board or a storage button instead of a labelled button.
const TAP_OPS: Array[String] = ["place", "choose_floor"]

static var ops_offered: Dictionary[String, bool] = {}
static var turn := 0
static var reported_codes: Dictionary[String, bool] = {}


## A repeatable pseudo-random yes: true for about one call in `odds`, set by CAT_TOWER_UI_SEED.
static func coin(odds: int) -> bool:
	turn += 1
	var salt := OS.get_environment("CAT_TOWER_UI_SEED").to_int()
	return (turn * 2654435761 + salt * 40503) % 1000 < 1000 / odds


static func run(d: Driver, name: String) -> void:
	ops_offered.clear()
	match name:
		"smoke":
			await views_and_camera(d)
			await button_sweep(d)
			await build_round(d)
			await play_wave(d)
		"touch":
			await touch_scroll(d)
		"full":
			await views_and_camera(d)
			await button_sweep(d)
			for wave in range(int(OS.get_environment("CAT_TOWER_UI_WAVES").to_int())):
				await build_round(d)
				var more := await play_wave(d)
				if not more:
					break
		_:
			d.fail("scenario", "unknown scenario %s" % name)
	check_command_coverage(d)


# --- Views and camera -------------------------------------------------------------------------


static func views_and_camera(d: Driver) -> void:
	var middle := d.get_viewport().get_visible_rect().size * 0.5
	var keys: Array[Key] = [KEY_1, KEY_2, KEY_3]
	var names: Array[String] = ["tower", "floor", "wave"]
	for index in range(3):
		await d.key(keys[index])
		if d.current_view() != names[index]:
			d.fail(
				"view_key",
				(
					"key %s should show the %s view, got %s"
					% [OS.get_keycode_string(keys[index]), names[index], d.current_view()]
				)
			)
	await d.key(KEY_TAB)
	var after_tab := d.current_view()
	await d.key(KEY_TAB)
	await d.key(KEY_TAB)
	if d.current_view() == after_tab and after_tab != "wave":
		d.fail("view_key", "Tab did not cycle the views")
	await d.key(KEY_3)
	d.drain_errors("switching views")
	# Wheel zoom, right-drag pan, Home reset: each must change the camera.
	var zoom_before := d.rig.zoom_factor
	await d.wheel(middle, true)
	if d.rig.zoom_factor <= zoom_before:
		d.fail("dead_input", "wheel up did not zoom in")
	await d.wheel(middle, false)
	await d.wheel(middle, false)
	if d.rig.zoom_factor >= zoom_before:
		d.fail("dead_input", "wheel down did not zoom out")
	var pan_before := d.rig.pan
	await d.drag(middle, middle + Vector2(-80, 40))
	if d.rig.pan == pan_before:
		d.fail("dead_input", "right-drag did not pan the board")
	await d.key(KEY_HOME)
	if d.rig.pan != Vector2.ZERO or not is_equal_approx(d.rig.zoom_factor, 1.0):
		d.fail("dead_input", "Home did not reset the camera")
	# The tower view's own buttons and a held press for an item card.
	await d.press("tower view")
	if d.current_view() != "tower":
		d.fail("dead_button", "the tower view button did not open the tower view")
	await d.press("wave view")
	if d.current_view() != "wave":
		d.fail("dead_button", "the board view button did not return to the board")
	d.drain_errors("camera")


# --- Touch ------------------------------------------------------------------------------------


## A finger swipe on the shop pop-up never buys a tile, pans the board or opens a card, with and
## without the mouse events a phone makes from touch, and scrolls it when it runs past its cap.
## Runs at phone size (CAT_TOWER_MOBILE=1, 393x852).
static func touch_scroll(d: Driver) -> void:
	var scroll := d.hud._scroll
	await d.frames(5)
	var bar := scroll.get_v_scroll_bar()
	var overflows := bar.max_value > bar.page + 4.0
	for emulate: bool in [true, false]:
		Input.emulate_mouse_from_touch = emulate
		scroll.scroll_vertical = 0
		await d.frames(3)
		var rect := scroll.get_global_rect()
		# The driver takes window pixels, like a screenshot; the rect is in layout points.
		var to_pixels := d.get_viewport().get_final_transform()
		var bottom := to_pixels * (rect.position + Vector2(rect.size.x * 0.5, rect.size.y - 24.0))
		var top := to_pixels * (rect.position + Vector2(rect.size.x * 0.5, 24.0))
		var before := d.session.state_hash()
		var pan_before := d.rig.pan
		await d.swipe(bottom, top, 60)
		if d.rig.pan != pan_before:
			d.fail("touch_scroll", "a swipe on the shop list also panned the board")
		if overflows and scroll.scroll_vertical <= 0:
			d.fail(
				"touch_scroll",
				"a finger swipe up did not scroll the list (emulate mouse %s)" % emulate
			)
		if d.session.state_hash() != before:
			d.fail(
				"touch_scroll",
				"a swipe changed the game (bought something?), emulate mouse %s" % emulate
			)
		if d.hud.inspector._card.visible or is_instance_valid(d.hud.inspector.inspection):
			d.fail(
				"touch_scroll",
				"a slow swipe on the list opened an item card (emulate %s)" % emulate
			)
		var scrolled := scroll.scroll_vertical
		await d.swipe(top, bottom, 60)
		if overflows and scroll.scroll_vertical >= scrolled:
			d.fail(
				"touch_scroll",
				"a finger swipe down did not scroll back (emulate mouse %s)" % emulate
			)
		var shelf := d.hud._shelf
		var track := shelf.get_h_scroll_bar()
		if track.max_value > track.page + 4.0:
			shelf.scroll_horizontal = 0
			var centre := shelf.get_global_rect().get_center()
			var from := to_pixels * (centre + Vector2(102, 0))
			var to := to_pixels * (centre - Vector2(102, 0))
			await d.swipe(from, to, 36)
			var position := shelf.scroll_horizontal
			if position <= 0 or d.rig.pan != pan_before or d.session.state_hash() != before:
				d.fail("touch_scroll", "inventory swipe must move only the shelf")
			await d.press("x2" if emulate else "x1")
			if d.hud._shelf.scroll_horizontal != position:
				d.fail("touch_scroll", "refresh lost the inventory position")
	Input.emulate_mouse_from_touch = true
	d.drain_errors("touch scroll")


# --- Buttons ----------------------------------------------------------------------------------


## Presses every enabled button once and fails on any that changes nothing.
static func button_sweep(d: Driver) -> void:
	var done: Dictionary[String, bool] = {}
	while true:
		var target: Button = null
		for candidate in d.buttons():
			var lower := Driver.label(candidate).to_lower()
			if candidate.disabled or done.has(Driver.label(candidate)):
				continue
			if SWEEP_SKIPS.any(func(skip: String) -> bool: return lower.contains(skip)):
				continue
			target = candidate
			break
		if target == null:
			# The sweep may have closed the shop or opened another pop-up; what comes next buys.
			if d.hud.tab != "shop":
				d.hud.open_tab("shop")
			return
		done[Driver.label(target)] = true
		var label := Driver.label(target)
		var before := d.signature()
		layout_audit(d)
		var acted := await d.click_button(target)
		d.drain_errors("button '%s'" % label)
		check_toast(d, "pressing '%s'" % label)
		if (
			acted
			and d.signature() == before
			and d.toast().is_empty()
			and not NO_OP_BUTTONS.any(func(part: String) -> bool: return label.contains(part))
		):
			d.fail(
				"dead_button",
				(
					"pressing '%s' changed nothing (toast '%s', fish %d)"
					% [label, d.toast(), d.session.view().fish]
				)
			)
		note_ops(d)
	# Back to the plain board for what comes next.
	await d.key(KEY_3)


# --- Building ---------------------------------------------------------------------------------


## A refusal must read as a sentence; a bare code like storage_full is no reason to a player.
static func check_toast(d: Driver, context: String) -> void:
	var text := d.toast()
	if text.is_empty() or reported_codes.has(text):
		return
	reported_codes[text] = true
	var code := RegEx.create_from_string("^[a-z0-9_]+$")
	if code.search(text) != null or text.contains("{"):
		d.fail(
			"raw_error_code",
			(
				"the toast shows the bare code '%s' instead of a sentence (first seen: %s)"
				% [text, context]
			)
		)


## What is on screen right now must fit the window and carry its art.
static func layout_audit(d: Driver) -> void:
	var view := d.get_viewport().get_visible_rect()
	for candidate in d.buttons():
		var rect := candidate.get_global_rect()
		if (
			not view.encloses(rect)
			and not in_visible_scroll(candidate, view)
			and not reported_codes.has("off:" + Driver.label(candidate))
		):
			reported_codes["off:" + Driver.label(candidate)] = true
			d.fail(
				"offscreen_button",
				(
					"button '%s' at %s is not fully inside the %s window"
					% [Driver.label(candidate), rect, view.size]
				)
			)
		var lower := Driver.label(candidate).to_lower()
		for prefix: String in ICON_BUTTONS:
			var op: String = ICON_BUTTONS[prefix]
			var has_file := FileAccess.file_exists(
				"res://art/export/app/command_icons/cmd_%s@2x.png" % op
			)
			if (
				lower.begins_with(prefix)
				and has_file
				and candidate.icon == null
				and not reported_codes.has("icon:" + prefix)
			):
				reported_codes["icon:" + prefix] = true
				d.fail(
					"missing_icon",
					(
						"button '%s' has no command badge although cmd_%s exists"
						% [Driver.label(candidate), op]
					)
				)


## Whether the button sits in a scrolling list that is itself fully on screen: a long list runs
## past the window and its last rows are reached by scrolling, which is what a list is for.
static func in_visible_scroll(button: Control, view: Rect2) -> bool:
	var up := button.get_parent()
	while up != null:
		var list := up as ScrollContainer
		if list != null:
			return view.encloses(list.get_global_rect())
		up = up.get_parent()
	return false


## Every placed piece and every enemy on the board must draw from art, not a coloured stand-in.
static func art_audit(d: Driver) -> void:
	var placeholders: Array[String] = [
		EconomyData.PILLOW_WALL, EconomyData.TUNNEL, EconomyData.GATE, EconomyData.RUG
	]
	for element in d.board.current_floor().elements:
		if placeholders.has(element.kind) or reported_codes.has("art:" + element.kind):
			continue
		if d.board._element_sheet(element) == null and Art.texture(element.kind) == null:
			reported_codes["art:" + element.kind] = true
			d.fail(
				"missing_art",
				"%s is drawn as a coloured stand-in: no sheet or hero art" % element.kind
			)
	var combat := d.session.view().combat
	if combat == null:
		return
	var mobs: Array = []
	mobs.append_array(combat.enemies)
	mobs.append_array(combat.bosses)
	for mob: Variant in mobs:
		var kind: String = mob.kind
		var art_name: String = Art.ALIASES.get(kind, kind)
		if reported_codes.has("art:" + kind):
			continue
		if (
			Sheets.first_of(art_name, ["walk", "climb", "approach"]) == null
			and Art.texture(kind) == null
		):
			reported_codes["art:" + kind] = true
			d.fail(
				"missing_art",
				"enemy %s is drawn as a coloured circle: no walk sheet or hero art" % kind
			)


static func note_ops(d: Driver) -> void:
	for action: Dictionary in d.session.actions(true):
		var op: String = action.op
		ops_offered[op] = true


static func name_of(kind: String) -> String:
	return Hud._name(kind)


## The storage button of a kind: its name alone, led by "> " while it is the picked item.
static func storage_button(d: Driver, kind: String) -> Button:
	var name := name_of(kind)
	for candidate in d.buttons():
		if Driver.label(candidate) == name or Driver.label(candidate) == "> " + name:
			return candidate
	return null


## Where a valid tile for a kind can be clicked, or -1: on the board, on screen, clear of the panel.
static func clickable_cell(d: Driver, cells: Array[int]) -> int:
	var view := d.get_viewport().get_visible_rect()
	var usable := Rect2(view.position, Vector2(view.size.x - d.hud.panel_width(), view.size.y))
	var best := -1
	var most := -1
	var floor := d.board.current_floor()
	var guard_bed := Scout.bed_guards(floor) == 0
	for cell in cells:
		if cell >= 0 and usable.has_point(d.cell_point(cell)) and d.board.element_at(cell) == null:
			var coverage := d.board.route_coverage(cell, d.board.placing)
			if guard_bed and Board.covers_bed(floor, cell, d.board.placing):
				coverage += floor.width * floor.height
			if coverage > most:
				best = cell
				most = coverage
	return best


static func place_cells(action: Dictionary) -> Array[int]:
	var cells: Array[int] = []
	var ranges: Array = action.cells
	for pair: Array in ranges:
		var first: int = pair[0]
		var last: int = pair[1]
		for cell in range(first, last + 1):
			cells.append(cell)
	return cells


## One build phase: buy what is affordable, place everything stored, poke what was placed.
static func build_round(d: Driver) -> void:
	await d.key(KEY_3)
	if d.session.phase() != "CONCLAVE":
		return
	if d.button("Challenges") != null:
		await d.press("Challenges")
		d.buttons()
		await d.press("Shop")
	await reserve_and_claim(d)
	await pack_up_one(d)
	# Buy every shop item the screen offers and the purse allows.
	var guard := 0
	while guard < 12:
		guard += 1
		var bought := false
		for candidate in d.buttons():
			if Driver.label(candidate).begins_with("Buy ") and not candidate.disabled:
				var fish_before: int = d.session.view().fish
				var label := Driver.label(candidate)
				var confirmed := await d.click_button(candidate)
				d.drain_errors("buying")
				if not confirmed:
					continue
				check_toast(d, "buying '%s'" % label)
				if d.session.view().fish >= fish_before:
					# Refused with a message is fine (storage full); nothing at all is not.
					if d.toast().is_empty():
						d.fail(
							"dead_button", "'%s' did not spend any fish and said nothing" % label
						)
					break
				bought = true
				break
		if not bought:
			break
	note_ops(d)
	# Place each kind in storage.
	var placed_once := false
	for entry: Variant in d.session.actions(true):
		var action: Dictionary = entry
		if action.op != "place":
			continue
		var kind: String = action.kind
		var cells := place_cells(action)
		if element_count(d, kind) >= 1 and placed_once and coin(3):
			continue
		if d.session.view().inventory.get(kind, 0) <= 0:
			continue
		# The slots or tiles may have filled while placing earlier items: ask the rules again.
		cells = []
		for fresh: Variant in d.session.actions(true):
			var current: Dictionary = fresh
			var on_board: bool = (
				current.get("floor", d.session.view().floors.size() - 1)
				== d.session.view().floors.size() - 1
			)
			if current.op == "place" and current.kind == kind and on_board:
				cells = place_cells(current)
		if cells.is_empty():
			continue
		var slots_only := cells.all(func(c: int) -> bool: return c < 0)
		if slots_only:
			await place_station(d, kind, cells)
		else:
			await place_on_board(d, kind, cells)
		placed_once = true
		d.drain_errors("placing %s" % kind)
	await unpick(d)
	art_audit(d)
	layout_audit(d)
	await poke_placed(d)
	await assign_crew(d)
	await refusals(d)
	await use_consumables(d)
	note_ops(d)


static func stored_total(d: Driver) -> int:
	var total := 0
	for kind: String in d.session.view().inventory:
		total += d.session.view().inventory[kind]
	return total


## Opens Pack up from its hotbar tile, when the rules offer a pack up, presses one of its tiles and
## checks the item went to storage, then goes back to the shop.
static func pack_up_one(d: Driver) -> void:
	for candidate in d.buttons():
		if Driver.label(candidate) == "Pack up" and d.hud.tab != "pack":
			await d.click_button(candidate)
			break
	for candidate in d.buttons():
		if Driver.label(candidate).begins_with("Pack up ") and not candidate.disabled:
			var stored := stored_total(d)
			var scrap: int = d.session.view().stock.scrap
			var label := Driver.label(candidate)
			if not await d.click_button(candidate):
				break
			d.drain_errors("packing up")
			if stored_total(d) <= stored or d.session.view().stock.scrap >= scrap:
				d.fail("dead_button", "'%s' did not move the item to storage for scrap" % label)
			note_ops(d)
			break
	if d.hud.tab != "shop":
		await d.press("Shop")


## Sets an offer aside with its Reserve button, then pays for it with its Claim button.
static func reserve_and_claim(d: Driver) -> void:
	for candidate in d.buttons():
		if Driver.label(candidate) == "Reserve" and not candidate.disabled:
			var held: int = d.session.view().reserved.size()
			await d.click_button(candidate)
			d.drain_errors("reserving")
			if d.session.view().reserved.size() <= held:
				d.fail("dead_button", "'%s' did not set the offer aside" % Driver.label(candidate))
				return
			break
	note_ops(d)
	for candidate in d.buttons():
		if Driver.label(candidate).begins_with("Claim ") and not candidate.disabled:
			var held: int = d.session.view().reserved.size()
			var confirmed := await d.click_button(candidate)
			d.drain_errors("claiming")
			if not confirmed:
				continue
			if d.session.view().reserved.size() >= held:
				d.fail("dead_button", "'%s' did not claim the offer" % Driver.label(candidate))
			return


## Selects a placed weapon and presses its Assign buttons.
static func assign_crew(d: Driver) -> void:
	var target: ElementState = null
	for element in d.board.current_floor().elements:
		if element.cell >= 0 and EconomyData.is_manned(element.kind):
			target = element
	if target == null:
		return
	d.hud.select_element(target)
	await d.frames(2)
	for candidate in d.buttons():
		if candidate.text.begins_with("Crew: ") and not candidate.disabled:
			var label := candidate.text
			var before := d.session.state_hash()
			await d.click_button(candidate)
			if not d.hud.crew.visible or d.session.state_hash() != before:
				d.fail("dead_button", "Crew should open a read-only roster")
				return
			for option in d.buttons():
				if option.has_meta("kitten") or option.text == "Leave empty":
					await d.click_button(option)
					break
			if d.hud.crew.visible or d.session.state_hash() == before:
				d.fail("dead_button", "choosing a crew member should update the selected post")
			d.drain_errors("assigning")
			check_toast(d, "pressing '%s'" % label)
			break
	note_ops(d)
	d.hud.select_element(null)


static func element_count(d: Driver, kind: String) -> int:
	var total := 0
	for floor_state in d.session.view().floors:
		for element in floor_state.elements:
			if element.kind == kind:
				total += 1
	return total


static func unpick(d: Driver) -> void:
	if d.hud.picked.is_empty():
		return
	var again := storage_button(d, d.hud.picked)
	if again != null:
		await d.click_button(again)


static func place_on_board(d: Driver, kind: String, cells: Array[int]) -> void:
	if storage_button(d, kind) == null:
		d.fail("no_ui_path", "%s is in storage but has no storage button" % kind)
		return
	await pick(d, kind)
	if d.board.placing != kind:
		d.fail("dead_button", "picking %s from storage did not start placing it" % kind)
		return
	var cell := clickable_cell(d, cells)
	if cell < 0:
		await d.key(KEY_HOME)
		cell = clickable_cell(d, cells)
	if cell < 0:
		d.fail(
			"no_ui_path", "no valid tile for %s can be clicked (all hidden or off screen)" % kind
		)
		return
	var before := d.session.state_hash()
	await d.click(d.cell_point(cell))
	if kind == EconomyData.RUG:
		if d.session.state_hash() != before or d.board.rug_cell != cell:
			d.fail("place_failed", "the first rug tap should only preview its direction")
			return
		await d.click(d.cell_point(cell))
	if d.session.state_hash() == before:
		d.fail(
			"place_failed",
			"clicking tile %d with %s picked placed nothing; toast: '%s'" % [cell, kind, d.toast()]
		)
		return
	var placed := d.board.element_at(cell)
	if placed == null or placed.kind != kind:
		d.fail("place_failed", "%s did not land on tile %d" % [kind, cell])
	# One placement leaves the item picked while more of it wait in storage.
	if d.session.view().inventory.get(kind, 0) > 0 and d.hud.picked != kind:
		d.fail("dead_input", "%s was deselected after one placement with more in storage" % kind)


## Click the offered lots directly. Sweeping the whole window can start the wave mid-build.
static func place_station(d: Driver, kind: String, cells: Array[int]) -> void:
	var count := element_count(d, kind)
	# The wave view does not take stations: the storage row is disabled with a tooltip, and
	# entering the wave view with one picked puts it back.
	await d.key(KEY_3)
	var locked := storage_button(d, kind)
	if locked != null and not locked.disabled:
		d.fail("station_in_wave", "station %s can be picked in the wave view" % kind)
	elif locked != null and not locked.tooltip_text.contains("floor view"):
		d.fail("station_in_wave", "station %s's wave-view tooltip does not say why" % kind)
	# First the floor view, where stations live: tap around it with the item picked.
	await d.key(KEY_2)
	await pick(d, kind)
	for cell in cells:
		await d.click(d.cell_point(cell))
		if element_count(d, kind) > count:
			break
	if element_count(d, kind) > count:
		await d.key(KEY_3)
		if not d.hud.picked.is_empty() and EconomyData.is_station(d.hud.picked):
			d.fail("station_in_wave", "a station stays picked after switching to the wave view")
		return
	# Stations are placed in the floor view only: the wave view's storage row is disabled.
	if not known_gaps(d).has("station_floor_view"):
		d.fail(
			"no_ui_path", "station %s cannot be placed on any offered lot in the floor view" % kind
		)
	await d.key(KEY_3)


## Picks a kind from storage unless it is already picked (pressing it again would put it back).
static func pick(d: Driver, kind: String) -> void:
	if d.hud.picked == kind:
		return
	var storage := storage_button(d, kind)
	if storage != null:
		await d.click_button(storage)


static func known_gaps(_d: Driver) -> Array[String]:
	var known: Array[String] = []
	var raw := FileAccess.get_file_as_string(KNOWN_GAPS_PATH)
	for line in raw.split("\n"):
		var op := line.strip_edges()
		if not op.is_empty() and not op.begins_with("#"):
			known.append(op)
	return known


## Selects each placed element, then tries upgrading and demolishing while keeping a defender.
static func poke_placed(d: Driver) -> void:
	await d.key(KEY_3)
	await unpick(d)
	var floor_state := d.board.current_floor()
	var targets: Array[ElementState] = []
	for element in floor_state.elements:
		if element.cell >= 0:
			targets.append(element)
	for element in targets:
		await d.click(d.cell_point(element.cell))
		d.drain_errors("selecting %s" % element.kind)
		if d.hud.selected == null or d.hud.selected.id != element.id:
			d.fail(
				"select_failed",
				"clicking the %s on tile %d did not select it" % [element.kind, element.cell]
			)
			continue
		layout_audit(d)
		for part: String in ["Upgrade ", "Demolish ", "Close"]:
			if d.button(part) == null:
				d.fail(
					"no_ui_path",
					"selected %s shows no '%s' button" % [element.kind, part.strip_edges()]
				)
	if targets.is_empty():
		return
	var first := targets[0]
	await d.click(d.cell_point(first.cell))
	var upgrade := d.button("Upgrade ")
	if upgrade != null and not upgrade.disabled:
		var level_before := first.level
		await d.click_button(upgrade)
		d.drain_errors("upgrading")
		if first.level <= level_before:
			d.fail("dead_button", "'%s' did not raise the level" % upgrade.text)
	var last := targets[targets.size() - 1]
	var defenders := targets.filter(
		func(e: ElementState) -> bool: return EconomyData.is_manned(e.kind)
	)
	if coin(2) and (not EconomyData.is_manned(last.kind) or defenders.size() > 1):
		await d.click(d.cell_point(last.cell))
		var selected_id: int = d.hud.selected.id if d.hud.selected != null else -1
		var demolish := d.button("Demolish ")
		if demolish != null:
			var kind := last.kind
			var id := last.id
			await d.click_button(demolish)
			d.drain_errors("demolishing")
			for element in d.board.current_floor().elements:
				if element.id == id:
					d.fail(
						"dead_button",
						(
							"Demolish did not remove the %s (selected id %d, wanted %d, toast '%s')"
							% [kind, selected_id, id, d.toast()]
						)
					)
	var close := d.button("Close")
	if close != null:
		await d.click_button(close)


## Tapping tiles the rules refuse must say why and change nothing.
static func refusals(d: Driver) -> void:
	await d.key(KEY_3)
	var floor_state := d.board.current_floor()
	var kind := ""
	for entry: Variant in d.session.actions(true):
		var action: Dictionary = entry
		if action.op == "place" and place_cells(action).any(func(c: int) -> bool: return c >= 0):
			kind = action.kind
			break
	if kind.is_empty():
		return
	var storage := storage_button(d, kind)
	if storage == null:
		return
	await d.click_button(storage)
	await d.key(KEY_ESCAPE)
	if not d.hud.picked.is_empty():
		d.fail("dead_input", "Escape did not drop the picked item")
	await pick(d, kind)
	var legal := {}
	for action: Dictionary in d.session.actions(true):
		if action.op == "place" and action.kind == kind:
			for cell in place_cells(action):
				legal[cell] = true
	var refused: Array[int] = [floor_state.goal]
	refused.append_array(floor_state.entries)
	for cell in refused:
		if legal.has(cell) or d.board.element_at(cell) != null:
			continue
		var before := d.session.state_hash()
		d.hud._toast.text = ""
		await d.click(d.cell_point(cell))
		d.drain_errors("refused placement")
		if d.session.state_hash() != before:
			d.fail(
				"invalid_accepted",
				"%s was placed on tile %d, which the rules list as illegal" % [kind, cell]
			)
		check_toast(d, "tapping tile %d with %s picked" % [cell, kind])
		if d.session.state_hash() == before and d.toast().is_empty():
			d.fail(
				"silent_refusal",
				"tapping tile %d with %s picked did nothing and said nothing" % [cell, kind]
			)
	await unpick(d)


static func use_consumables(d: Driver) -> void:
	for candidate in d.buttons():
		if not Driver.label(candidate).begins_with("use ") or candidate.disabled:
			continue
		var before := d.signature()
		var label := Driver.label(candidate)
		var confirmed := await d.click_button(candidate)
		d.drain_errors("using")
		if not confirmed:
			continue
		if not d.hud.using.is_empty():
			var lit: Array = d.board.use_cells.keys()
			var cell := -1
			for tile: int in lit:
				if (
					d.cell_point(tile).x
					< d.get_viewport().get_visible_rect().size.x - d.hud.panel_width()
				):
					cell = tile
					break
			if cell < 0:
				d.fail("no_ui_path", "'%s' lit no tile that can be clicked" % label)
				continue
			await d.click(d.cell_point(cell))
			d.drain_errors("using on a tile")
		if d.signature() == before:
			d.fail("dead_button", "'%s' changed nothing" % label)
		break


# --- Waves ------------------------------------------------------------------------------------


## Combat keeps changing while the click lands. Check the actual command, not the state hash.
static func boss_action(d: Driver, kind: String) -> bool:
	var op := "unplug" if kind == "unplug" else "use"
	var label := "unplug" if op == "unplug" else "use " + name_of(kind)
	var accepted: Array[bool] = []
	var check := func(command: Dictionary, error: String) -> void:
		if command.op == op and command.get("kind", "unplug") == kind:
			accepted.append(error.is_empty())
	d.hud.replied.connect(check)
	await d.press(label)
	d.hud.replied.disconnect(check)
	d.drain_errors("countering the boss")
	if not accepted.has(true):
		d.fail("dead_button", label + " had no effect")
		return false
	return true


## Starts the wave, speeds it up, clicks around while it runs and rides it out. Returns false
## when the run is over.
static func play_wave(d: Driver) -> bool:
	if d.session.phase() != "CONCLAVE":
		return d.session.phase() in ["COMBAT", "FLOOR_CHOICE"]
	if not await d.press("start wave"):
		d.fail("dead_button", "no enabled 'start wave' button in the build phase")
		return false
	await d.frames(5)
	d.drain_errors("starting the wave")
	if d.session.phase() != "COMBAT":
		d.fail("dead_button", "'start wave' did not start the wave (phase %s)" % d.session.phase())
		return false
	await d.press("x4")
	var boss_wave := d.session.run.preview.has("boss")
	if boss_wave:
		var stacks: int = EconomyData.CONSUMABLES.power.max_stacks
		for i in stacks:
			if d.button("use power") == null:
				break
			if not await boss_action(d, "power"):
				return false
	var poke_at := 0
	var finished := func() -> bool: return d.session.phase() != "COMBAT"
	var actionable := func() -> bool:
		return (
			finished.call()
			or d.button("unplug") != null
			or d.button("use laser") != null
			or ItemCard.refresh_power(d.session.view())
		)
	while not finished.call():
		poke_at += 1
		if poke_at > 90:
			d.fail("stuck", "the wave did not finish")
			return false
		await d.run_until(actionable if boss_wave else finished, 4.0)
		if finished.call():
			break
		if boss_wave and actionable.call():
			var counter := "power"
			if d.button("unplug") != null:
				counter = "unplug"
			elif d.button("use laser") != null:
				counter = EconomyData.LASER_POINTER
			if not await boss_action(d, counter):
				return false
			continue
		# Clicks on the board and a hold on the panel while enemies move must not break anything.
		var floor_state := d.board.current_floor()
		var cell := (poke_at * 7) % maxi(floor_state.width * floor_state.height, 1)
		await d.click(d.cell_point(cell))
		d.drain_errors("clicking during combat")
		art_audit(d)
	await d.frames(5)
	d.journal.append(
		(
			"wave over: phase %s, wave %d, comfort %d"
			% [d.session.phase(), d.session.view().wave, d.session.view().comfort]
		)
	)
	d.drain_errors("after the wave")
	match d.session.phase():
		"FLOOR_CHOICE":
			var rects := d.board.choice_rects()
			if rects.is_empty():
				d.fail("no_ui_path", "floor choice has no layout to tap")
				return false
			var at := d.board.get_global_transform_with_canvas() * rects[0].get_center()
			await d.click(at)
			if d.session.phase() == "FLOOR_CHOICE":
				d.fail("dead_input", "tapping the first layout did not choose it")
				return false
			d.drain_errors("choosing a floor")
			return true
		"CONCLAVE":
			return true
	return false


# --- Coverage ---------------------------------------------------------------------------------


## Every command the rules offered at some point needs a button or a tap on screen.
static func check_command_coverage(d: Driver) -> void:
	var known := known_gaps(d)
	for op in ops_offered:
		if TAP_OPS.has(op) or known.has(op):
			continue
		var needle: String = OP_BUTTONS.get(op, op.replace("_", " "))
		var found := false
		for text in d.seen_buttons:
			if text.to_lower().contains(needle):
				found = true
				break
		if not found:
			(
				d
				. fail(
					"no_ui_path",
					(
						"the rules offer '%s' but no button on screen sends it (see tests/ui_known_gaps.txt)"
						% op
					)
				)
			)
