class_name DeploymentMarks
extends Control
## Screen-space marks of a unit being placed (TASK-210, HUD v4 colours TASK-346f): the footprint
## ring with its facing wedge under the ghost (each one of a platoon, TASK-359), ice where the unit
## may stand and red, dashed with a cross, where it may not; for a unit moved again the faded ring
## it came from and the dashed line between them. Points are metres, put on the ground and projected
## by the owner's callables.

const RING_PX := 2.0
const LINE_PX := 2.0
const DASH_PX := 7.0
const GAP_PX := 6.0
const RING_POINTS := 48
const FILL_ALPHA := 0.18
const BAD_FILL_ALPHA := 0.16
const FROM_ALPHA := 0.45
## The wedge: half its width at the ring (radians) and its tip outside the ring (share of the
## radius).
const WEDGE_HALF := 0.22
const WEDGE_TIP := 1.28

var _place: Callable  # (Vector2 metres) -> Vector3
var _project: Callable  # (Vector3) -> Vector2, INF behind the camera
var _shown := false
var _to: Array[Vector2] = []
var _radii: Array[float] = []
var _facing := 0.0
var _from := Vector2.ZERO
var _from_facing := 0.0
var _ok := true
var _has_from := false


func _init() -> void:
	name = "DeploymentMarks"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(place: Callable, project: Callable) -> void:
	_place = place
	_project = project


## The unit's circle of `radius` metres at `to`; `ok` = it may stand there. `from`: where a placed
## unit stood (null for one not placed yet, which has no place to show).
func show_ghost(
	from: Variant, from_facing: float, to: Vector2, facing: float, radius: float, ok: bool
) -> void:
	_has_from = from != null
	_from = from if _has_from else to
	_from_facing = from_facing
	_to = [to]
	_facing = facing
	_radii = [radius]
	_ok = ok
	_shown = true
	queue_redraw()


## The circles of a platoon; it shows no place it came from.
func show_platoon(places: Array[Vector2], facing: float, radii: Array[float], ok: bool) -> void:
	_has_from = false
	_to = places
	_facing = facing
	_radii = radii
	_ok = ok
	_shown = true
	queue_redraw()


func clear() -> void:
	_shown = false
	queue_redraw()


func is_shown() -> bool:
	return _shown


## Whether the place the unit came from is drawn too (only for a unit placed before).
func shows_from() -> bool:
	return _shown and _has_from


func _draw() -> void:
	if not _shown:
		return
	if _has_from and _from.distance_to(_to[0]) > 1.0:
		_draw_ring(_from, _radii[0], _from_facing, true, HudColors.ICE, FROM_ALPHA)
		var a := _screen(_from)
		var b := _screen(_to[0])
		if a.is_finite() and b.is_finite():
			draw_dashed_line(a, b, HudColors.ICE, LINE_PX, DASH_PX, true, true)
	for i in _to.size():
		var ink := HudColors.ICE if _ok else HudColors.RUSSIA
		_draw_ring(_to[i], _radii[i], _facing, _ok, ink, 1.0)


func _draw_ring(
	centre: Vector2, radius: float, facing: float, ok: bool, colour: Color, alpha: float
) -> void:
	var ring := PackedVector2Array()
	for i in RING_POINTS:
		var p := _screen(centre + Vector2.from_angle(TAU * i / RING_POINTS) * radius)
		if not p.is_finite():
			return
		ring.append(p)
	var line := Color(colour, alpha)
	if not Geometry2D.triangulate_polygon(ring).is_empty():
		draw_colored_polygon(ring, Color(colour, (FILL_ALPHA if ok else BAD_FILL_ALPHA) * alpha))
	ring.append(ring[0])
	if ok:
		draw_polyline(ring, line, RING_PX, true)
	else:
		for i in range(0, RING_POINTS, 2):
			draw_line(ring[i], ring[i + 1], line, RING_PX, true)
		for side: float in [1.0, -1.0]:
			var arm := Vector2(0.6, 0.6 * side) * radius
			draw_line(_screen(centre - arm), _screen(centre + arm), line, RING_PX, true)
	var ahead := TacticalSpace.facing_vector(facing)
	var wedge := PackedVector2Array(
		[
			_screen(centre + ahead * radius * WEDGE_TIP),
			_screen(centre + ahead.rotated(WEDGE_HALF) * radius),
			_screen(centre + ahead.rotated(-WEDGE_HALF) * radius),
		]
	)
	if wedge[0].is_finite() and not Geometry2D.triangulate_polygon(wedge).is_empty():
		draw_colored_polygon(wedge, line)


func _screen(p: Vector2) -> Vector2:
	return _project.call(_place.call(p))
