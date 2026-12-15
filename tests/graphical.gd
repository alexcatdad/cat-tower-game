extends RefCounted
## The graphical client's pure parts: isometric maths, art lookup and the sound manifest.

const Iso = preload("res://game/view/iso.gd")
const Layout = preload("res://sim/layout.gd")
const Art = preload("res://game/view/art.gd")
const EconomyData = preload("res://definitions/economy.gd")
const ItemCard = preload("res://game/view/item_card.gd")
const Scenario = preload("res://tests/scenario.gd")
const Hud = preload("res://game/view/hud.gd")
const Tower = preload("res://game/view/tower_view.gd")
const WaveNotes = preload("res://game/view/wave_notes.gd")
const Scout = preload("res://game/view/scout_report.gd")
const Run = preload("res://sim/run.gd")
const Session = preload("res://game/session.gd")
const Sfx = preload("res://game/view/sfx.gd")
const ElementState = preload("res://sim/state/element_state.gd")
const Sheets = preload("res://game/view/sheets.gd")
const Event = preload("res://sim/event.gd")
const PlayerLog = preload("res://game/view/player_log.gd")
const Presentation = preload("res://tools/presentation.gd")
const BoardView = preload("res://game/view/board_view.gd")
const WaveCounters = preload("res://game/view/wave_counters.gd")
const CombatState = preload("res://sim/state/combat_state.gd")
const BossState = preload("res://sim/state/boss_state.gd")
const EnemyState = preload("res://sim/state/enemy_state.gd")

static var failures: Array = []


static func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append("Graphical: " + message)


static func run() -> Array:
	failures = []
	iso_round_trip()
	art_lookup()
	sound_manifest()
	layers_exist()
	sheets_exist()
	visitor_art()
	crowd_counts()
	rug_aim()
	item_cards()
	combat_items()
	upgrade_prices()
	button_tooltips()
	gate_button()
	reserve_and_claim_buttons()
	assign_buttons()
	new_run_placement()
	eight_way_facing()
	lane_facing()
	player_log_lines()
	enemies_left_counter()
	nap_spot_caption()
	storage_rows_keep_place()
	pack_up_button()
	pack_up_pages()
	unplug_button()
	first_wave_guide()
	scout_report()
	wave_notes()
	tower_and_targets()
	return failures


## Every cell of a floor maps to a point that maps back to the same cell.
static func iso_round_trip() -> void:
	var width := 11
	var height := 7
	for cell in range(width * height):
		var point := Iso.cell_to_screen(cell, width)
		check(Iso.screen_to_cell(point, width, height) == cell, "cell %d round trip" % cell)
	check(
		Iso.screen_to_cell(Vector2(5000, 5000), width, height) == -1, "far point is off the floor"
	)
	var bounds := Iso.floor_bounds(width, height)
	for cell: int in [0, width - 1, width * height - 1, (height - 1) * width]:
		check(bounds.has_point(Iso.cell_to_screen(cell, width)), "corner %d in bounds" % cell)


static func art_lookup() -> void:
	check(Art.texture("cannon") != null, "cannon has a hero master")
	check(Art.texture("boss") != null, "the boss kind aliases to Chonkinator")
	check(Art.texture("no_such_kind") == null, "an unknown kind has no texture")
	for kind: String in EconomyData.PRICES:
		check(Sheets.still(kind, 64) != null, "%s must have a shop picture" % kind)


static func sound_manifest() -> void:
	var sfx := Sfx.new()
	sfx._load_manifest()
	check(sfx.sounds_for("shot", "cannon").has("cannon_fire"), "a cannon shot plays cannon_fire")
	check(not sfx.sounds_for("shot", "cannon").has("sling_fire"), "a cannon shot skips sling_fire")
	check(sfx.sounds_for("wave_ended").has("wave_end"), "wave_ended has a sound")
	sfx.free()


## Every layer in art/export/layers.json points at a file that exists.
static func layers_exist() -> void:
	var path := ProjectSettings.globalize_path("res://art/export/layers.json")
	check(FileAccess.file_exists(path), "layers.json exists")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(parsed is Array, "layers.json is a list")
	if not parsed is Array:
		return
	var rows: Array = parsed
	for row: Dictionary in rows:
		var file: String = row.path
		check(FileAccess.file_exists(ProjectSettings.globalize_path(file)), "%s exists" % file)


## Every sheet in art/export/manifest.json has its @2x file on disk, since the game loads them
## from there.
static func sheets_exist() -> void:
	var path := "res://art/export/manifest.json"
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(parsed is Array, "manifest.json is a list")
	if not parsed is Array:
		return
	var rows: Array = parsed
	for row: Dictionary in rows:
		var template: String = row.path
		var file := "res://" + template.replace("{scale}", "2")
		check(FileAccess.file_exists(file), "%s exists" % file)


static func visitor_art() -> void:
	Sheets._ensure()
	for kind in Sheets.MOTION:
		var key := "%s/%s" % [kind, Sheets.MOTION[kind]]
		check(Sheets._entries.has(key), "motion is in the manifest: " + key)
	var path := "res://art/vacuum@2x.png"
	check(Sheets.ResPath.frame_path(path, 6) == "res://art/vacuum@2x.frame6.png", "frame path")
	var crawler := EnemyState.new()
	crawler.kind = "crawler"
	var crawl := BoardView._enemy_pose(crawler, crawler.kind)
	var sheet := Sheets.find(crawler.kind, crawl)
	check(sheet != null and sheet.figure.x > 0, "the crawler has a measured walking frame")
	check(sheet == Sheets.find(crawler.kind, crawl), "walking frames are cached")
	check(Sheets._stills.has("crawler@96"), "the visitor portrait shares the first decode")
	crawler.settled_drain_at = 40
	check(BoardView._enemy_pose(crawler, crawler.kind) == "settled", "settled pose at the bed")
	var boss := BossState.new()
	boss.kind = "boss"
	boss.occupying = true
	check(BoardView._enemy_pose(boss, "chonkinator") == "occupy", "Chonkinator sits at the bed")
	boss.chase_left = 5
	check(BoardView._enemy_pose(boss, "chonkinator") == "chase_red_dot", "laser chase")
	boss.kind = "vacuum"
	boss.stage = "charging"
	boss.hp = 5
	check(BoardView._enemy_pose(boss, boss.kind) == "charging_roar", "Vacuum charge")
	boss.hp = 0
	check(BoardView._enemy_pose(boss, boss.kind) == "depleted", "Vacuum out of stamina")
	boss.stage = "cord_exposed"
	check(BoardView._enemy_pose(boss, boss.kind) == "cord_exposed", "cord takes precedence")


static func crowd_counts() -> void:
	var visitors: Array[EnemyState] = []
	for i in 11:
		var visitor := EnemyState.new()
		visitor.cell = 0 if i < 8 else 1
		visitors.append(visitor)
	check(BoardView._crowds(visitors).is_empty(), "small waves keep individual sprites")
	var boss := BossState.new()
	boss.cell = 1
	visitors.append(boss)
	check(BoardView._crowds(visitors) == {0: 8}, "a boss never joins a stack")
	var view := BoardView.new()
	var session := Session.new(Run.new(1, Run.V1_RULES))
	view.bind(session)
	var cell := session.view().floors[0].entries[0]
	var spawn := Event.new("enemy_spawned", {"id": 0, "cell": cell, "hp": 1})
	view.on_events([spawn, spawn])
	check(view._puffs.size() == 1, "simultaneous arrivals share a landing puff")
	view._clock = BoardView.LANDING_SECONDS
	view.on_events([spawn])
	check(view._puffs.size() == 2, "the next burst of arrivals gets a fresh landing puff")
	view.free()


static func rug_aim() -> void:
	var game := Run.new(1, Run.V1_RULES)
	game.s.floors[0] = Layout.floor_from("t1_diamond")
	game.s.inventory[EconomyData.RUG] = 1
	var session := Session.new(game)
	var board := BoardView.new()
	board.bind(session)
	board.placing = EconomyData.RUG
	var before := session.state_hash()
	# The first junction has an incoming lane on its left and a pad on its right.
	var junction := board.current_floor().entries[0] + 3
	var width := board.current_floor().width
	check(board.aim_rug(junction), "the first rug tap previews a legal tile")
	check(board.rug_default == "left", "the default arrow pushes back toward the entrance")
	var turns := {junction - 1: "left", junction - width: "up", junction + width: "down"}
	check(board.rug_targets == turns, "aim along every adjoining lane and never at a pad")
	board.placing = ""
	check(board.rug_cell == -1 and board.rug_targets.is_empty(), "dropping a rug cancels aim")
	check(session.state_hash() == before, "previewing a rug spends no items")
	board.free()


## Every shop kind has a card with more than its name, and weapons quote their real reach.
static func item_cards() -> void:
	for kind: String in ["cannon", "sling", "ballista", "mine", "kitchen", "cardboard", "wall"]:
		var text := ItemCard.describe(kind)
		check(text.contains("\n"), "%s: the item card says nothing beyond the name" % kind)
	check(ItemCard.describe("cannon").contains("3 tiles"), "the cannon card quotes its reach")
	for kind: String in ["power", "slow", "tamago", "ebi_nigiri", "platform", "mine"]:
		check(ItemCard.describe(kind).split("\n").size() >= 2, "%s has no card text" % kind)
	check(ItemCard.describe("power").contains("+5"), "the power card quotes its damage")
	check(ItemCard.describe("mine").contains("19 damage"), "mine includes its level-one bonus")
	for boss: String in ["great_dustball", "squirrel_kingpin", "moth_queen", "roomba"]:
		check(ItemCard.challenge(boss).contains("extra fish"), "challenge shows the reward")
	# Every placeable element has a card, whatever its traits (a trap's effect varies by kind).
	for kind: String in EconomyData.ELEMENTS:
		check(ItemCard.describe(kind).contains("\n"), "%s: the item card says nothing" % kind)


static func combat_items() -> void:
	var session := Session.new(Scenario.at_wave(10, Run.V1_RULES))
	var s := session.view()
	s.consumables.power = 4
	s.consumables.comfort = 1
	s.consumables.laser_pointer = 1
	check(str(session.submit({"op": "start_wave"}).error).is_empty(), "start the timed item test")
	var hud := Hud.new()
	hud.bind(session)
	var order := hud._wave_items.duplicate()
	check(
		Hud._battle_item_priority(true, true)[0] == EconomyData.LASER_POINTER,
		"the phone shelf puts the laser first"
	)
	check(order.has("comfort"), "the comfort slot stays visible at full comfort")
	check(_button(hud, "use Comfort (1 held)") == null, "full comfort cannot be refilled")
	var power := _button(hud, "use Power (4 held)")
	check(power != null, "Power is inspectable")
	if power != null:
		power.pressed.emit()
		var close := _button(hud, "Close")
		check(close != null and s.consumables.power == 4, "reading a power spends nothing")
		if close != null:
			close.pressed.emit()
		check(not is_instance_valid(hud.inspector.inspection), "Close dismisses the card")
		power.pressed.emit()
		var confirm := _button(hud, "Use")
		check(confirm != null, "the card offers an explicit Use action")
		if confirm != null:
			confirm.pressed.emit()
		check(s.consumables.power == 3, "confirming spends exactly one charge")
	for i in 2:
		hud.send({"op": "use", "kind": "power"})
	check(ItemCard.time_left(s, "power") == "×3 13s", "Power shows stacks and game seconds")
	check(not ItemCard.refresh_power(s), "a new buff does not ask for a refresh")
	check(
		str(session.submit({"op": "step_ticks", "count": 220}).error).is_empty(), "tick down Power"
	)
	hud._refresh_clocks(s)
	check(ItemCard.refresh_power(s), "Power warns before all stacks expire")
	check(hud._clocks.has("power") and hud._clocks["power"].text == "×3 2s", "live Power timer")
	s.comfort -= 1
	check(hud._shown_key != hud._action_key(s), "a hit refreshes the available items")
	hud._rebuild()
	check(_button(hud, "use Comfort (1 held)") != null, "a hit enables Comfort")
	hud.send({"op": "use", "kind": "power"})
	check(s.consumables.power == 0 and order == hud._wave_items, "empty tiles keep their slots")
	check(ItemCard.time_left(s, "power") == "×3 13s", "a single use refreshes all stacks")
	check(str(session.submit({"op": "step_ticks", "count": 261}).error).is_empty(), "expire Power")
	hud._refresh_clocks(s)
	check(hud._clocks.has("power") and not hud._clocks["power"].visible, "expired timer hides")
	hud._rebuild()
	var laser := _button(hud, "use Laser Pointer (1 held)")
	check(laser != null, "Laser Pointer is actionable while Chonkinator is on the board")
	if laser != null:
		laser.pressed.emit()
		var confirm := _button(hud, "Use")
		check(confirm != null and not confirm.disabled, "Laser Pointer has an enabled Use action")
		if confirm != null and not confirm.disabled:
			confirm.pressed.emit()
		check(s.consumables.laser_pointer == 0, "Laser Pointer spends one charge")
		check(s.combat.boss.chase_left > 0, "Chonkinator starts chasing the dot")
	hud.free()


## Selecting a placed item prices its upgrade from the sim's quote without a script error.
static func upgrade_prices() -> void:
	var slot := "user://hud_test_%d.json" % Time.get_ticks_usec()
	var opened := Session.open(slot, 1, Run.V1_RULES)
	check(opened.session != null, "a session opens for the HUD price test")
	if opened.session == null:
		return
	var session: Session = opened.session
	var cell: int = session.view().floors[0].buildable[0]
	var placed := session.submit({"op": "place", "kind": "cannon", "cell": cell})
	var placed_error: String = placed.error
	check(placed_error.is_empty(), "the cannon is placed: %s" % placed_error)
	var quotes := session.upgrade_quotes()
	check(not quotes.is_empty(), "a placed cannon has an upgrade quote")
	for quote: Dictionary in quotes:
		var text := Hud._cost(quote)
		check(
			text.contains("fish") and text.contains("scrap"), "the upgrade price reads: %s" % text
		)
	DirAccess.remove_absolute(Session.absolute(slot))


## Every HUD button has a tooltip: between waves (with a placed item selected) and in combat.
static func button_tooltips() -> void:
	var slot := "user://hud_tips_%d.json" % Time.get_ticks_usec()
	var opened := Session.open(slot, 1, Run.V1_RULES)
	if opened.session == null:
		check(false, "a session opens for the tooltip test")
		return
	var session: Session = opened.session
	var floor := session.view().floors[0]
	session.submit({"op": "place", "kind": "cannon", "cell": floor.buildable.back()})
	var hud := Hud.new()
	hud.bind(session)
	var placed: ElementState = floor.elements.back()
	hud.select_element(placed)
	_check_tooltips(hud, "between waves")
	hud.select_element(null)
	session.submit({"op": "start_wave"})
	hud._rebuild()
	_check_tooltips(hud, "in combat")
	hud.free()
	DirAccess.remove_absolute(Session.absolute(slot))


## A selected toy gate shows Open gate while closed and Close gate while open, and the button
## sends the toggle.
static func gate_button() -> void:
	var slot := "user://hud_gate_%d.json" % Time.get_ticks_usec()
	var opened := Session.open(slot, 1, Run.V1_RULES)
	if opened.session == null:
		check(false, "a session opens for the gate test")
		return
	var session: Session = opened.session
	session.run.s.inventory[EconomyData.GATE] = 1
	var floor := session.view().floors[0]
	var placed := false
	for cell: int in floor.buildable:
		if not placed:
			var reply := session.submit({"op": "place", "kind": EconomyData.GATE, "cell": cell})
			var error: String = reply.error
			placed = error.is_empty()
	check(placed, "a toy gate is placed for the gate test")
	if not placed:
		DirAccess.remove_absolute(Session.absolute(slot))
		return
	var gate: ElementState = floor.elements.back()
	var hud := Hud.new()
	hud.bind(session)
	hud.select_element(gate)
	var button := _button(hud, "Open gate")
	check(button != null and not button.disabled, "a closed gate offers Open gate")
	if button != null:
		button.pressed.emit()
		var now: ElementState = session.view().floors[0].elements.back()
		check(now.open, "Open gate opens the gate")
		check(_button(hud, "Close gate") != null, "an open gate offers Close gate")
	hud.free()
	DirAccess.remove_absolute(Session.absolute(slot))


## Every shop offer has a Reserve button; pressing one sets it aside and shows a Claim button,
## which pays for it. Both explain themselves.
static func reserve_and_claim_buttons() -> void:
	var slot := "user://hud_reserve_%d.json" % Time.get_ticks_usec()
	var opened := Session.open(slot, 1, Run.V1_RULES)
	if opened.session == null:
		check(false, "a session opens for the reserve test")
		return
	var session: Session = opened.session
	var hud := Hud.new()
	hud.bind(session)
	var offer: String = session.view().shop[0]
	var name := Hud._name(offer)
	var reserve := _button(hud, "Reserve")
	check(reserve != null and not reserve.disabled, "a shop offer has a Reserve button")
	check(reserve == null or reserve.tooltip_text.contains(name), "Reserve says what it sets aside")
	check(_button(hud, "Claim " + name) == null, "nothing is claimable before a reservation")
	if reserve != null:
		var fish: int = session.view().fish
		reserve.pressed.emit()
		check(session.view().reserved == [offer], "Reserve sets the offer aside")
		check(session.view().fish == fish, "Reserve costs no fish")
		var claim := _button(hud, "Claim " + name)
		check(claim != null and not claim.disabled, "a reserved offer has a Claim button")
		if claim != null:
			check(not claim.tooltip_text.strip_edges().is_empty(), "Claim has a tooltip")
			claim.pressed.emit()
			check(session.view().fish == fish, "inspection does not spend fish")
			var confirm := _button(hud, "Claim · %d fish" % session.view().ruleset.price(offer))
			check(confirm != null, "claim inspection shows the cost")
			if confirm != null:
				confirm.pressed.emit()
			check(session.view().reserved.is_empty(), "Claim takes it off the reserved list")
			check(session.view().fish < fish, "Claim pays the price")
	_check_tooltips(hud, "after reserving")
	hud.free()
	DirAccess.remove_absolute(Session.absolute(slot))


## Looking through even a large crew must never strip another post or journal a command.
static func assign_buttons() -> void:
	var game := Run.new(1, Run.V1_RULES)
	game.s.inventory["sling"] = 1
	for kind: String in ["cannon", "sling"]:
		for action: Dictionary in game.actions():
			if action.op == "place" and action.kind == kind:
				game.apply(action)
				break
	var floor := game.s.floors[0]
	var post := floor.elements[-2]
	var other := floor.elements[-1]
	while game.s.kittens.size() < 1199:
		Run.Economy._recruit(game.s)
	game.s.kittens[1198].xp = 72
	game.s.kittens[1197].injured_until = game.s.tick + 1
	other.kitten = 5
	other.manual = true
	var hud := Hud.new()
	hud.bind(Session.new(game))
	hud.select_element(post)
	var crew := _button(hud, "Crew: #%d" % post.kitten)
	check(crew != null, "selecting a crewed defender offers Crew")
	if crew == null:
		hud.free()
		return
	var before := game.state_hash()
	var edits := game.journal.size()
	crew.pressed.emit()
	var picker := hud.crew
	var top := picker._list.get_child(0) as Button
	var best: int = top.get_meta("kitten")
	check(best == 1198, "highest XP free kitten appears first")
	check(picker._list.get_child_count() == picker.PAGE, "one page of kittens is drawn")
	_button(picker, "Next").pressed.emit()
	picker._filter("1197")
	check(not picker._list.get_child(0) is Button, "an injured kitten cannot be picked")
	picker._filter("5")
	var busy := picker._list.get_child(0) as Button
	check(busy.text.contains("Move from"), "taking crew from another post is explicit")
	hud.cancel()
	check(not picker.visible and game.state_hash() == before, "browsing keeps both posts intact")
	crew.pressed.emit()
	picker._filter("1198")
	var target := picker._list.get_child(0) as Button
	target.pressed.emit()
	check(post.kitten == 1198 and other.kitten == 5, "direct assignment leaves other crew alone")
	check(game.journal.size() == edits + 1 and not picker.visible, "only the final choice is saved")
	_button(hud, "Crew: #1198").pressed.emit()
	_button(picker, "Leave empty").pressed.emit()
	check(post.kitten == -1 and post.manual, "Leave empty clears the selected post")
	_check_tooltips(hud, "with a weapon selected")
	hud.free()


## When the run ends, new run is the last button on the panel, below the speeds and apart from
## the shop's reroll.
static func new_run_placement() -> void:
	var slot := "user://hud_newrun_%d.json" % Time.get_ticks_usec()
	var opened := Session.open(slot, 1, Run.V1_RULES)
	if opened.session == null:
		check(false, "a session opens for the new run test")
		return
	var session: Session = opened.session
	var hud := Hud.new()
	hud.bind(session)
	check(_button(hud, "new run") == null, "no new run button mid-run")
	session.run.s.phase = "FAILURE"
	hud._rebuild()
	var texts: Array[String] = []
	for node in hud._panel.find_children("*", "Button", true, false):
		var button := node as Button
		if button != null and not _discarded(button):
			texts.append(button.text)
	check(texts.has("new run"), "a lost run offers new run")
	var last: String = texts.back()
	check(last == "new run", "new run is the last button, not beside reroll")
	hud.free()
	DirAccess.remove_absolute(Session.absolute(slot))


## The counter says where the boss is while it is counted but not drawn on the newest floor.
static func enemies_left_counter() -> void:
	var combat := CombatState.new()
	var boss := BossState.new()
	boss.floor = -1
	combat.bosses.append(boss)
	var waiting := WaveCounters.enemies_left_text(combat, 1, 0)
	check(waiting.begins_with("Enemies left: 1"), "the count stays first: %s" % waiting)
	check(waiting.contains("on its way in"), "a boss not yet in is said to be coming: %s" % waiting)
	boss.floor = 0
	var below := WaveCounters.enemies_left_text(combat, 1, 0)
	check(below.contains("older floor"), "a boss on an older floor is said so: %s" % below)
	boss.floor = 1
	var shown := WaveCounters.enemies_left_text(combat, 1, 2)
	check(shown == "Enemies left: 3", "a boss on the board needs no note: %s" % shown)
	boss.floor = -1
	combat.enemies.append(EnemyState.new())
	var mixed := WaveCounters.enemies_left_text(combat, 1, 0)
	check(mixed == "Enemies left: 2", "a drawn enemy needs no note: %s" % mixed)
	for key: String in ["", ".arriving", ".below"]:
		var ro := Presentation.text("view_tip.enemies_left" + key, "ro", {"count": 4})
		var en := Presentation.text("view_tip.enemies_left" + key, "en", {"count": 4})
		check(
			ro != en and not ro.contains("view_tip"), "ro copy for enemies_left%s: %s" % [key, ro]
		)


## The Nap Spot caption stays during a wave; the entrance names do not.
static func nap_spot_caption() -> void:
	check(BoardView.caption_shown("COMBAT", true), "the Nap Spot caption shows in combat")
	check(not BoardView.caption_shown("COMBAT", false), "the entrance caption hides in combat")
	check(BoardView.caption_shown("CONCLAVE", false), "captions show while building")


## A stack that runs out leaves a greyed x0 row, so the rows below keep their place.
static func storage_rows_keep_place() -> void:
	var slot := "user://hud_storage_%d.json" % Time.get_ticks_usec()
	var opened := Session.open(slot, 1, Run.V1_RULES)
	if opened.session == null:
		check(false, "a session opens for the storage test")
		return
	var session: Session = opened.session
	session.run.s.inventory.clear()
	session.run.s.inventory["cannon"] = 1
	session.run.s.inventory["sling"] = 2
	var hud := Hud.new()
	hud.bind(session)
	var before := _storage_labels(hud)
	check(before.size() == 2, "two storage rows to begin with: %s" % [before])
	session.run.s.inventory.erase("cannon")
	hud._rebuild()
	var after := _storage_labels(hud)
	check(after == before, "rows stay in place when a stack runs out: %s vs %s" % [after, before])
	var spent: Button = _storage_button(hud, "Cannon")
	check(spent != null and spent.disabled, "the used-up row is greyed: %s" % [spent])
	session.run.s.inventory["cannon"] = 1
	hud._rebuild()
	var back: Button = _storage_button(hud, "Cannon")
	check(back != null and not back.disabled, "a restocked row is live again")
	hud.free()
	DirAccess.remove_absolute(Session.absolute(slot))


## A weapon on a floor below the newest gets a tile in the Pack up pop-up that sends the command.
static func pack_up_button() -> void:
	var game := Scenario.at_wave(6, Run.V1_RULES)
	var floor_state := game.s.floors[0]
	var cannon := ElementState.new(game.s.next_element_id, "cannon", floor_state.buildable[0], -1)
	game.s.next_element_id += 1
	floor_state.elements.append(cannon)
	game.s.stock.scrap = 5
	var stored_before: int = game.s.inventory.get("cannon", 0)
	var session := Session.new(Scenario.reseat(game))
	var hud := Hud.new()
	hud.bind(session)
	check(_button(hud, "Pack up") != null, "the hotbar has a Pack up tile")
	hud.open_tab("pack")
	var button: Button = null
	for node in hud.find_children("*", "Button", true, false):
		var found := node as Button
		if found != null and not _discarded(found) and _label(found).begins_with("Pack up "):
			button = found
	check(button != null, "a dormant cannon has a Pack up tile")
	if button != null:
		check(not button.disabled, "the Pack up tile is live")
		var text := _label(button)
		check(text.contains("1 scrap"), "the tile names its scrap price: %s" % text)
		button.pressed.emit()
		var stored: int = session.view().inventory.get("cannon", 0)
		var scrap: int = session.view().stock.scrap
		check(stored == stored_before + 1, "pressing Pack up stores the cannon")
		check(scrap == 4, "pressing Pack up spends the scrap")
	hud.free()


static func pack_up_pages() -> void:
	var game := Scenario.at_wave(21, Run.V1_RULES)
	var s := game.s
	s.stock.scrap = 20
	for index in range(4):
		var floor := s.floors[index]
		for pad: int in floor.pads.slice(0, 4):
			floor.elements.append(ElementState.new(s.next_element_id, "cannon", pad, -1))
			s.next_element_id += 1
	var hud := Hud.new()
	hud.bind(Session.new(Scenario.reseat(game)))
	hud.open_tab("pack")
	var more := _button(hud, "›")
	check(more != null and not more.disabled, "a long pack list has another page")
	if more != null:
		more.pressed.emit()
		var last := _button(hud, "›")
		check(
			hud._pack_page == 1 and last != null and last.disabled, "pack list stops on last page"
		)
		var tile := _button(hud, "Pack up Cannon (floor 1, 1 scrap)")
		check(tile != null, "floor 1 remains reachable on the last page")
	hud.shown_floor = 0
	hud.view = "floor"
	var older := game.s.floors[0].elements[-1]
	hud.select_element(older)
	var crew := _button(hud, "Crew: none")
	if crew != null:
		crew.pressed.emit()
		hud.crew._filter("0")
		var first := hud.crew._list.get_child(0) as Button
		first.pressed.emit()
	check(older.manual and older.kitten == 0, "edit a post on the floor being viewed")
	var direct := _button(hud, "Pack up · 1 scrap")
	if direct != null:
		direct.pressed.emit()
	check(
		hud.selected == null and not game.s.floors[0].elements.has(older),
		"pack a specific post from its floor and close the selection"
	)
	hud.free()


## Whether the button, or a row holding it, has been queued for deletion by a rebuild.
static func _discarded(node: Node) -> bool:
	var up := node
	while up != null:
		if up.is_queued_for_deletion():
			return true
		up = up.get_parent()
	return false


static func _storage_button(hud: Node, text: String) -> Button:
	for node in hud.find_children("*", "Button", true, false):
		var button := node as Button
		if (
			button != null
			and not _discarded(button)
			and str(button.get_meta("label", "")).trim_prefix("> ") == text
		):
			return button
	return null


## The storage rows' names, in order: the item rows that follow the "In storage:" caption.
static func _storage_labels(hud: Node) -> Array[String]:
	var names: Array[String] = []
	for kind: String in ["cannon", "sling"]:
		var label := kind.capitalize()
		if _storage_button(hud, label) != null:
			names.append(label)
	return names


static func first_wave_guide() -> void:
	var game := Run.new(1, Run.V1_RULES)
	var before := game.state_hash()
	var hud := Hud.new()
	hud.bind(Session.new(game))
	hud.start_guide()
	hud.send({"op": "start_wave"})
	check(game.state_hash() == before, "the guide prevents a start with no defender")
	var skip := _button(hud, "Skip")
	check(skip != null, "the opening lesson can be skipped")
	if skip != null:
		skip.pressed.emit()
	check(hud.tab == "shop" and not hud.coaching, "skipping restores normal controls")
	hud.start_guide()
	hud.open_tab("shop")
	check(hud.coaching, "opening Shop keeps the guide active")
	hud.start_guide()
	var pick := _button(hud, "Pick Cannon")
	if pick != null:
		pick.pressed.emit()
	check(hud.picked == "cannon", "the lesson selects a real inventory item")
	check(game.state_hash() == before, "guidance never spends fish or places a defender")
	hud.send({"op": "place", "kind": "cannon", "cell": 83})
	check(Hud.FirstWave.defense(game.s).x == 1, "the placed Cannon has a kitten on duty")
	hud.send({"op": "start_wave"})
	check(game.s.phase == "COMBAT" and hud.tab == "shop", "the first wave starts with a crew")
	for wave: int in [2, 3, 4, 5, 6, 7]:
		var state := Scenario.at_wave(wave, Run.V1_RULES).s
		check(Scout.can_guide(state) == (wave <= 6), "guide covers the first descent")
		var hint := Hud.FirstWave.planning(state, "", "shop", 0)
		check(hint.is_empty() == (wave > 6), "wave %d planning guidance" % wave)
	hud.free()


static func scout_report() -> void:
	var distant := Layout.floor_from("t3_gen_f")
	check(Scout.cannon_pads(distant).is_empty(), "rooms with distant pads have no gold rings")
	var nearby := Scout.cannon_pads(Layout.floor_from("t2_gen_a"))
	check(nearby.size() == 2, "the preview counts pads at the limit of Cannon range")
	var game := Scenario.at_wave(4, Run.V1_RULES)
	var floor := game.s.floors[-1]
	floor.elements.clear()
	var post := ElementState.new(1, "sling", floor.goal - 2, 0)
	floor.elements.append(post)
	check(Scout.bed_guards(floor) == 1, "a crewed sling at maximum range protects the bed")
	check(Scout.bed_guards(floor, true) == 1, "a crewed sling in range protects against flyers")
	post.kind = "cannon"
	check(Scout.bed_guards(floor, true) == 0, "a cannon cannot guard against flyers")
	game.s.consumables["salmon_nigiri"] = 1
	check(Scout.report(Session.new(game)).contains("salmon nigiri"), "a held counter to flyers")
	post.kind = "sling"
	post.kitten = -1
	check(Scout.bed_guards(floor) == 0, "an empty sling does not protect the bed")
	check(Scout.bed_advice(game.s).contains("Crew the Sling"), "a nearby empty post needs a crew")
	post.kitten = 0
	post.cell -= 1
	check(Scout.bed_guards(floor) == 0, "a sling three steps away does not protect the bed")
	game = Scenario.at_wave(4, Run.V1_RULES)
	for level in 3:
		game.s.lookout = level
		game = Scenario.reseat(game)
		var report := Scout.report(Session.new(game))
		var marker: String = ["Wave budget", "Around", "×"][level]
		check(report.contains(marker), "scouting level %d" % level)
		if level == 0:
			check(not report.contains("Wind-up mouse"), "general advice keeps the wave hidden")
	for wave: int in [8, 9, 10]:
		var prep := Scout.chonkinator_prep(Scenario.at_wave(wave, Run.V1_RULES).s)
		check(prep.contains("Chonkinator"), "wave %d warns of Chonkinator" % wave)
		check(prep.length() <= 72, "the wave %d warning fits the phone HUD" % wave)
	for wave: int in [10, 25]:
		var boss := Session.new(Scenario.at_wave(wave, Run.V1_RULES))
		var counter := "Laser Pointer" if wave == 10 else "Unplug"
		check(Scout.report(boss).contains(counter), "boss briefing names " + counter)
		var stamina: int = boss.run.preview.get("stamina", 0)
		check(stamina > 0, "boss bar starts at planned stamina")


static func wave_notes() -> void:
	var notes := WaveNotes.new()
	var arrival := Event.new("enemy_arrived", {"kind": "moth", "comfort": 95, "id": 1, "lost": 5})
	var end := Event.new(
		"wave_ended", {"wave": 5, "kills": 12, "leaks": 1, "boss": "", "produced": {}}
	)
	notes.on_events([arrival])
	check(notes.details.is_empty(), "the debrief waits for the wave to end")
	notes.on_events([end])
	check(notes.details == "1 × Dust moth", "only actual arrivals appear in the debrief")
	notes.on_events(
		[Event.new("wave_ended", {"wave": 6, "kills": 3, "leaks": 0, "boss": "", "produced": {}})]
	)
	check(notes.details.is_empty(), "the next wave cannot inherit arrivals")
	notes.free()


static func tower_and_targets() -> void:
	var game := Scenario.at_wave(1, Run.V1_RULES)
	var session := Session.new(game)
	var tower := Tower.new()
	tower.bind(session)
	check(tower.storeys() == 5 and tower._from_top(0) == 0, "start at the top of five floors")
	tower._pick(3)
	tower.fit(Rect2(0, 0, 1280, 700), false)
	check(not tower.reached(3) and tower._caption.text.contains("wave 15"), "floor 4 unlock")
	tower._pick(0)
	check(tower.shown_index() == 0 and tower.reached(0), "the opening floor is accessible")
	game.s.final_wave = 500
	tower._pick(99)
	tower.fit(Rect2(0, 0, 430, 592), true)
	check(tower.page_start() == 95 and tower._next.disabled, "floor 100 on last page")
	tower._previous.pressed.emit()
	check(tower.shown_index() == 94 and tower.page_start() == 90, "go up five floors")
	tower.free()
	var board := BoardView.new()
	board.bind(session)
	var floor := board.current_floor()
	var cell := floor.width * 4 + 4
	floor.elements.clear()
	floor.elements.append(ElementState.new(1, "cannon", cell, 0))
	var head := Iso.cell_to_screen(cell, floor.width) - Vector2(0, 110)
	var behind := Iso.screen_to_cell(head, floor.width, floor.height)
	check(behind != cell and board.tapped_cell(head, floor) == cell, "tap a kitten above its pad")
	board.placing = "sling"
	check(board.tapped_cell(head, floor) == behind, "placement uses the tile under the pointer")
	board.free()


static func unplug_button() -> void:
	var game := Scenario.at_wave(25, Run.V1_RULES)
	game.apply({"op": "start_wave"})
	var session := Session.new(game)
	var hud := Hud.new()
	hud.bind(session)
	var board := BoardView.new()
	board.bind(session)
	check(not board.cord_available(), "no plug target during approach")
	check(_button(hud, "unplug") == null, "no unplug button during approach")
	game.s.combat.boss.stage = "cord_exposed"
	game.s.combat.boss.hp = 0
	check(board.cord_available(), "a tap can unplug the exposed cord")
	board.floor_index = 0
	check(not board.cord_available(), "the plug stays on the live floor")
	board.floor_index = -1
	session.submit({"op": "pause"})
	check(not board.cord_available(), "the plug ignores a paused game")
	session.submit({"op": "resume"})
	board.free()
	check(hud._shown_key != hud._action_key(game.s), "exposing the cord refreshes the HUD")
	hud._rebuild()
	var button := _button(hud, "unplug")
	check(button != null, "an exposed cord has an unplug button")
	if button != null:
		var pause := _button(hud, "pause")
		check(
			pause != null and pause.get_parent() == button.get_parent(),
			"Unplug shares the Pause row"
		)
		button.pressed.emit()
		check(session.phase() == "VICTORY", "unplug wins the finale")
	hud.free()


static func _button(hud: Node, text: String) -> Button:
	for node in hud.find_children("*", "Button", true, false):
		var button := node as Button
		if button != null and _label(button) == text and not _discarded(button):
			return button
	return null


## What tests and agents find a button by: its "label" meta (a tile has no text), else its text.
static func _label(button: Button) -> String:
	return str(button.get_meta("label", button.text))


static func _check_tooltips(hud: Node, when: String) -> void:
	var buttons := hud.find_children("*", "Button", true, false)
	check(not buttons.is_empty(), "the HUD shows buttons %s" % when)
	for node in buttons:
		var button := node as Button
		if button != null and not button.is_queued_for_deletion():
			check(
				not button.tooltip_text.strip_edges().is_empty(),
				"'%s' has a tooltip %s" % [button.text, when]
			)


## A weapon aims at the closest of eight directions; a sheet with only SE and NE (and their
## mirrors) answers the other directions with the nearest of those.
static func eight_way_facing() -> void:
	var expected := {
		Vector2(1, 0): "E",
		Vector2(1, 1): "SE",
		Vector2(0, 1): "S",
		Vector2(-1, 1): "SW",
		Vector2(-1, 0): "W",
		Vector2(-1, -1): "NW",
		Vector2(0, -1): "N",
		Vector2(1, -1): "NE",
	}
	for move: Vector2 in expected:
		var want: String = expected[move]
		check(BoardView._facing_8(move) == want, "%s should face %s" % [move, want])
	var sheet := Sheets.Sheet.new()
	sheet.dirs = PackedStringArray(["SE", "NE"])
	var north: Dictionary = Sheets._nearest(sheet, "N")
	var north_row: int = north.row
	check(north_row == 1, "north uses the NE row")
	var south_west: Dictionary = Sheets._nearest(sheet, "SW")
	var sw_row: int = south_west.row
	var sw_flip: bool = south_west.flip
	check(sw_row == 0 and sw_flip, "SW mirrors the SE row")


## A trap across a lane takes the still that spans it: SE on a lane along x, NE on one along y.
static func lane_facing() -> void:
	var width := 5
	var lanes: Array[int] = []
	for x in range(width):
		lanes.append(2 * width + x)
	for y: int in [0, 1, 3, 4]:
		lanes.append(y * width + 2)
	check(Iso.lane_facing(lanes, 2 * width + 1, width) == "SE", "a lane along x draws SE")
	check(Iso.lane_facing(lanes, 1 * width + 2, width) == "NE", "a lane along y draws NE")
	check(Iso.lane_facing(lanes, 2 * width + 2, width) == "SE", "a junction ties to SE")
	check(Iso.lane_facing(lanes, 0 * width + 2, width) == "NE", "the end of a column draws NE")
	var wrapped: Array[int] = [4, 5]
	check(Iso.lane_facing(wrapped, 5, width) == "SE", "the row edge does not wrap to NE")


## The on-screen log reads as prose: item names, no ids, cells, ticks or JSON, and no negative
## cell for a station slot; codes without a line stay out.
static func player_log_lines() -> void:
	var events: Array[Event] = [
		Event.new(
			"boss_destroyed",
			{"kind": "infirmary", "cell": -3, "id": 7, "floor": 1, "floor_number": 2}
		),
		Event.new(
			"boss_destroyed", {"kind": "mine", "cell": 43, "id": 8, "floor": 1, "floor_number": 2}
		),
		Event.new(
			"placed",
			{"kind": "spring_paw", "floor_number": 1, "cell": 12, "id": 9, "level": 1, "floor": 0}
		),
		Event.new("shop_stocked", {"wave": 3, "offers": ["spring_paw", "gate"]}),
		Event.new("kitten_injured", {"kitten": 4, "duration": 300, "until": 900, "weapon_id": 2}),
		Event.new("comfort_low", {"comfort": 40, "threshold": 50, "item": "treat", "stock": 2}),
		Event.new("wave_ended", {"wave": 3, "kills": 26, "leaks": 0, "boss": "", "produced": {}}),
	]
	for event in events:
		event.tick = 1234
		for language: String in ["en", "ro"]:
			var line := PlayerLog.event_line(event, language)
			check(not line.is_empty(), "%s has a %s log line" % [event.code, language])
			for internal: String in ["_", "{", "}", "1234", "-3", "ID", "index", '"op"']:
				check(
					not line.contains(internal),
					"%s %s line has no %s: %s" % [event.code, language, internal, line]
				)
	check(
		PlayerLog.event_line(events[0], "en") == "Chonkinator destroyed the infirmary on floor 2.",
		"boss destruction names the item and floor: %s" % PlayerLog.event_line(events[0], "en")
	)
	check(
		PlayerLog.event_line(events[1], "en").contains("went off"),
		"a mine that goes off is not a victim"
	)
	check(
		PlayerLog.event_line(events[3], "en").contains(Presentation.text_item("spring_paw", "en")),
		"shop offers use item names"
	)
	check(
		PlayerLog.event_line(Event.new("enemy_moved", {"id": 1, "cell": 2}), "en").is_empty(),
		"per-tick detail is not in the player log"
	)
	check(
		PlayerLog.event_line(Event.new("phase", {"phase": "PREPARATION"}), "en").is_empty(),
		"phase changes are not in the player log"
	)
