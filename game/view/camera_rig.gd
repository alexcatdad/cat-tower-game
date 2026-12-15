extends Node2D
## Parallax layers, camera sway and the simulated dolly zoom (docs/VISUAL_CATALOG.md,
## "Performance targets"). Layers move by whole transforms, never by redrawing.

## Depth factors from the spec: background, furniture, rear frame, active layer, foreground.
const FACTORS: Array[float] = [0.1, 0.3, 0.8, 1.0, 1.2]
const SWAY_DEGREES := 1.4
const SWAY_SECONDS := 9.0
const DOLLY := 0.012

var _arrival: Tween
var _center := Vector2.ZERO
var _zoom := 0.0
var layers: Array[Node2D] = []
## The point of the active layer the camera looks at, in active-layer coordinates.
## Moves the screen point the focus sits on, e.g. to leave room for a side panel.
var center_shift := Vector2.ZERO
var focus := Vector2.ZERO
## The scale that fits the board on screen.
var base_zoom := 1.0
## Player pan in active-layer pixels and zoom multiplier; reset when the view is refitted.
var pan := Vector2.ZERO
var zoom_factor := 1.0
const MAX_ZOOM := 3.0
## The smallest zoom multiplier: 0.6 on a desktop, 1.0 on a phone (never smaller than the fit).
var min_zoom := 0.6
## The zoom a refit or Home returns to: a phone starts closer so the sprites are big enough to read.
var home_zoom := 1.0
## How far the view may be panned from the board's centre, in active-layer pixels, so the board
## can never be dragged out of sight. Infinite until the board's size is known.
var pan_limit := Vector2(INF, INF)
## Set while the player is aiming (an item is picked): the sway and dolly ease out so the board
## holds still under the pointer, and ease back in afterwards.
var steady := false
const STEADY_SECONDS := 0.25
var _motion := 1.0
var _time := 0.0


func _init() -> void:
	for factor in FACTORS:
		var layer := Node2D.new()
		layer.name = "Layer%d" % int(factor * 10.0)
		add_child(layer)
		layers.append(layer)


## The layer for a depth slot: 0 background, 1 furniture, 2 rear frame, 3 active, 4 foreground.
func layer(slot: int) -> Node2D:
	return layers[slot]


func arrive(offset: float) -> void:
	if _arrival != null:
		_arrival.kill()
	position.y = offset
	_arrival = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_arrival.tween_property(self, "position:y", 0.0, 0.55 if offset > 100 else 0.27)


func _process(delta: float) -> void:
	_time += delta
	_motion = move_toward(_motion, 0.0 if steady else 1.0, delta / STEADY_SECONDS)
	var size := get_viewport_rect().size
	# Ease framing changes while keeping player pan and aim in board space.
	var target := size * 0.5 + center_shift
	var weight := 1.0 if _zoom == 0.0 or steady else 1.0 - exp(-16.0 * delta)
	_center = _center.lerp(target, weight)
	_zoom = lerpf(_zoom, base_zoom, weight)
	var phase := _time * TAU / SWAY_SECONDS
	var sway := sin(phase) * _motion
	# The dolly: the camera creeps in and out, deeper layers scale less (more parallax).
	var dolly := 1.0 + DOLLY * sin(phase * 0.5) * _motion
	for i in range(layers.size()):
		var factor := FACTORS[i]
		var layer_node := layers[i]
		var zoom := _zoom * zoom_factor * (1.0 + (dolly - 1.0) * factor)
		layer_node.scale = Vector2.ONE * zoom
		layer_node.rotation = deg_to_rad(SWAY_DEGREES * sway) * 0.2 * factor
		layer_node.position = _center - (focus + pan) * zoom * factor


## Zooms about the screen centre by a multiplier, within limits.
func zoom_by(multiplier: float) -> void:
	zoom_factor = clampf(zoom_factor * multiplier, min_zoom, MAX_ZOOM)
	pan = pan.clamp(-pan_limit, pan_limit)


## Pans by a screen-space drag.
func pan_by(screen_delta: Vector2) -> void:
	pan -= screen_delta / maxf(base_zoom * zoom_factor, 0.01)
	pan = pan.clamp(-pan_limit, pan_limit)


func reset_view() -> void:
	pan = Vector2.ZERO
	zoom_factor = home_zoom
