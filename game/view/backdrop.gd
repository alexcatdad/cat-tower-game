extends Node2D
## The room behind and in front of the tower, from art/export/layers.json: an opaque back wall,
## furniture and rug, light overlays and a foreground. One image pixel is one logical point and
## all layers share a top-left origin; the 1800x1200 screen frame sits inside each layer with a
## margin that the parallax shift moves within. Layers are plain sprites, so they cost a draw
## call each and never redraw.

const Session = preload("res://game/session.gd")
const ResPath = preload("res://game/view/res_path.gd")
const VillageScene = preload("res://game/view/village_scene.gd")

const LAYERS := "res://art/export/layers.json"
const SHIFT := 36.0
## The far layers are softened, so the board in front reads as the sharp subject.
const BLURRED: Array[String] = ["backdrop_wall", "backdrop_furniture"]
const BLUR_SHADER := """
shader_type canvas_item;
uniform float radius = 5.0;
void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE * radius;
	vec4 sum = texture(TEXTURE, UV) * 0.2;
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.785398;
		vec2 d = vec2(cos(a), sin(a));
		sum += texture(TEXTURE, UV + d * px) * 0.07;
		sum += texture(TEXTURE, UV + d * px * 2.0) * 0.0225;
	}
	COLOR = sum;
}
"""
static var _blur: Shader = null
const SWAY_SECONDS := 9.0
## Waves after which the room turns to evening.
const EVENING_FROM_WAVE := 13
## Layers that are only soft light, so they load at half size.
const HALF_SIZE: Array[String] = [
	"backdrop_light",
	"backdrop_day",
	"backdrop_evening",
	"backdrop_boss",
	"backdrop_victory",
	"backdrop_vacuum_extras"
]

## Whether this node draws the foreground (in front of the board) or the room behind it.
var front := false
## Which view's layers it draws: "floor" for the landscape room, "tower" for the portrait one.
var view := "floor"
var session: Session
var _layers: Dictionary[String, Sprite2D] = {}
var _meta: Dictionary[String, Dictionary] = {}
var _time := 0.0
## The window and rug align across both paintings.
var _pilot: Sprite2D
var _dusk: Sprite2D
## The player's pan, in screen pixels, which the layers follow by their parallax factor.
var pan_pixels := Vector2.ZERO


func _init(p_front: bool = false, p_view: String = "floor") -> void:
	front = p_front
	view = p_view


func bind(p_session: Session) -> void:
	session = p_session
	var path := ResPath.of(LAYERS)
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Array:
		return
	var rows: Array = parsed
	for row: Dictionary in rows:
		var kind: String = row.kind
		var file: String = row.file
		if kind != "backdrop":
			continue
		var row_view: String = row.get("view", "floor")
		if row_view != view:
			continue
		var is_front := file.ends_with("_foreground")
		if is_front != front:
			continue
		_meta[file] = row


## Loads a layer's image the first time it is shown. The soft overlays load at half size.
func _ensure(file: String) -> Sprite2D:
	if _layers.has(file):
		return _layers[file]
	var row := _meta[file]
	var template: String = row.path
	var image := ResPath.load_image(template)
	if image == null:
		return null
	var half := file in HALF_SIZE
	if half:
		image.resize(image.get_width() / 2, image.get_height() / 2, Image.INTERPOLATE_BILINEAR)
	var sprite := Sprite2D.new()
	sprite.texture = ImageTexture.create_from_image(image)
	sprite.centered = false
	sprite.set_meta("half", half)
	if file in BLURRED:
		if _blur == null:
			_blur = Shader.new()
			_blur.code = BLUR_SHADER
		var material := ShaderMaterial.new()
		material.shader = _blur
		sprite.material = material
	add_child(sprite)
	_layers[file] = sprite
	return sprite


func _process(delta: float) -> void:
	_time += delta
	if session == null or _meta.is_empty():
		return
	var viewport := get_viewport_rect().size
	var pilot_room := VillageScene.texture("room_backdrop")
	if pilot_room != null:
		_draw_pilot_room(pilot_room, viewport, delta)
		return
	var swaying := sin(_time * TAU / SWAY_SECONDS)
	var state := session.view()
	var boss_wave := state.combat != null and not state.combat.bosses.is_empty()
	for file in _meta:
		var wanted := true
		match file:
			"backdrop_day":
				wanted = state.wave < EVENING_FROM_WAVE
			"backdrop_evening":
				wanted = state.wave >= EVENING_FROM_WAVE
			"backdrop_boss":
				wanted = boss_wave
			"backdrop_victory":
				wanted = session.phase() == "VICTORY"
			"backdrop_vacuum_extras":
				wanted = boss_wave and state.wave >= 25
		var sprite: Sprite2D = _layers.get(file)
		if sprite == null and wanted:
			sprite = _ensure(file)
		if sprite == null:
			continue
		sprite.visible = wanted
		if not wanted:
			continue
		var row := _meta[file]
		var frame: Array = row.screen_frame_px
		var offset: Array = row.frame_offset_px
		var factor: float = row.parallax
		var frame_w: float = frame[0]
		var frame_h: float = frame[1]
		var offset_x: float = offset[0]
		var offset_y: float = offset[1]
		var frame_size := Vector2(frame_w, frame_h)
		var frame_offset := Vector2(offset_x, offset_y)
		var fit := maxf(viewport.x / frame_size.x, viewport.y / frame_size.y)
		var texel := 2.0 if sprite.get_meta("half") else 1.0
		sprite.scale = Vector2.ONE * fit * texel
		var shift := (Vector2(swaying * SHIFT, 0.0) - pan_pixels * 0.2) * factor
		var margin := frame_offset * fit
		shift = shift.clamp(-margin, margin)
		sprite.position = viewport * 0.5 - (frame_offset + frame_size * 0.5) * fit + shift


## Daylight gives way to lamplight as we descend.
func _draw_pilot_room(room: Texture2D, viewport: Vector2, delta: float) -> void:
	if front:
		return
	if _pilot == null:
		_pilot = Sprite2D.new()
		_pilot.texture = room
		_pilot.centered = false
		_pilot.show_behind_parent = true
		add_child(_pilot)
		_dusk = Sprite2D.new()
		_dusk.centered = false
		_dusk.modulate.a = 0.0
		_pilot.add_child(_dusk)
	var depth := session.view().floors.size() - 1
	var night := smoothstep(0, 4, depth)
	if night > 0.0 and _dusk.texture == null:
		_dusk.texture = VillageScene.texture("room_evening")
	_dusk.modulate.a = move_toward(_dusk.modulate.a, night, delta * 0.75)
	for layer: Sprite2D in _layers.values():
		layer.visible = false
	var fit := maxf(viewport.x / room.get_width(), viewport.y / room.get_height()) * 1.06
	var drawn := Vector2(room.get_width(), room.get_height()) * fit
	_pilot.scale = Vector2.ONE * fit
	var sway := sin(_time * TAU / SWAY_SECONDS) * 10.0
	var drift := Vector2(sway, 0.0) - (pan_pixels * 0.08).limit_length(18.0)
	var margin := (drawn - viewport) * 0.5
	if viewport.y > viewport.x:
		drift.x += margin.x * (0.82 if depth < 2 else -0.84)
	_pilot.position = -margin + drift.clamp(-margin, margin)
	queue_redraw()


## Tiny motes catch sunlight and lamp light behind the play surface.
func _draw() -> void:
	if _pilot == null:
		return
	var screen := get_viewport_rect().size
	for i in 38:
		var cycle := fposmod(_time * 0.048 + i * 0.61, 1.0)
		var x := fposmod(i * 0.382, 1.0) * screen.x + sin(_time * 0.6 + i) * 17.0
		var point := Vector2(x, cycle * screen.y)
		var glow := sin(cycle * PI) * (0.32 + sin(_time * 1.6 + i) * 0.18)
		draw_circle(point, 2.0 + i % 2, Color(1.0, 0.9, 0.61, glow), true, -1.0, true)
		draw_circle(point, 6.0, Color(1.0, 0.72, 0.37, glow * 0.25), true, -1.0, true)
