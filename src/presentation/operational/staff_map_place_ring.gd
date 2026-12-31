class_name StaffMapPlaceRing
extends Control
## The white ring on the places a window at the left speaks about (TASK-148b, HUD v4: TASK-346k): a
## journal line or a goal that was clicked, joined with the window by a dotted line. It stays while
## the line is chosen and follows the camera.

const RADIUS := 26.0
const WIDTH := 2.0
const SHADE := Color(0.02, 0.08, 0.15, 0.6)
const DOT := 2.0
const DOT_GAP := 5.0

var _hexes: Array[Vector2i] = []
var _points: Array[Vector2] = []
var _window := Rect2()


func _init() -> void:
	name = "PlaceRing"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()
	HudSize.track(self)


func apply_hud_size() -> void:
	queue_redraw()


func show_at(hexes: Array[Vector2i]) -> void:
	_hexes = hexes.duplicate()
	_points.clear()
	visible = not _hexes.is_empty()


func clear() -> void:
	show_at([])


func is_active() -> bool:
	return not _hexes.is_empty()


func hexes() -> Array[Vector2i]:
	return _hexes


## Per frame while active: `screen_of` maps a hex to a screen point, `window` is the place of the
## window the ring belongs to.
func follow(screen_of: Callable, window: Rect2) -> void:
	if not is_active():
		return
	var points: Array[Vector2] = []
	for hex in _hexes:
		points.append(screen_of.call(hex))
	if points != _points or window != _window:
		_points = points
		_window = window
		queue_redraw()


func _draw() -> void:
	var radius := HudSize.px(RADIUS)
	var width := HudSize.px(WIDTH)
	for point in _points:
		draw_arc(point, radius, 0.0, TAU, 48, SHADE, width * 2.5, true)
		draw_arc(point, radius, 0.0, TAU, 48, Color.WHITE, width, true)
	if not _points.is_empty() and _window.has_area():
		_draw_dots(line_start(_points[0], _window), _points[0], radius)


## Where the dotted line to `point` leaves the window: level with the point, or at the nearest end
## of the window's right edge.
static func line_start(point: Vector2, window: Rect2) -> Vector2:
	return Vector2(window.end.x, clampf(point.y, window.position.y, window.end.y))


func _draw_dots(from: Vector2, to: Vector2, radius: float) -> void:
	if to.x <= from.x:
		return
	var way := to - from
	var step := way.normalized() * HudSize.px(DOT + DOT_GAP)
	var dot := Vector2(HudSize.px(DOT), HudSize.px(1.0))
	for i in range(1, floori((way.length() - radius) / step.length()) + 1):
		draw_rect(Rect2(from + step * i, dot), Color(1, 1, 1, 0.6))
