class_name StaffMapCameraMath
extends RefCounted
## Pure maths of the staff map camera (TASK-093a, tilted in TASK-125): zoom limits, the clamp to
## the map, cursor-centred zoom, pitch and the ray / projection of the tilted orthographic camera.
##
## 2D state as in v0: `position` (world pixels = hex units * unit, the ground point at the screen
## centre) and `zoom` (screen pixels per world pixel **at the screen centre**). The camera is a
## **perspective** one (ADR 0058), pitched about the east axis only (no yaw, north stays up): what
## is farther is smaller. Its distance follows the zoom (`eye_distance`), so the maths below does
## not depend on the zoom beyond the scale. 3D world: hex units, x east, y up, z south
## (Hex.to_world with size 1); the target lies on y = 0.

const ZOOM_STEP := 1.2
## Largest zoom: the shorter side of the window shows this many hex rows (row pitch 1.5).
const MAX_ZOOM_HEXES := 10.0
const KEY_PAN_SPEED := 900.0  # screen pixels per second
const EDGE_MARGIN := 6.0  # screen edge pan zone, pixels
## Pitch in degrees from straight down.
const PITCH_MIN := 0.0
const PITCH_MAX := 58.0
const PITCH_DEFAULT := 52.0
## Vertical field of view, degrees.
const FOV := 34.0
const PITCH_WHEEL_STEP := 5.0  # degrees per Ctrl + wheel notch
const PITCH_KEY_SPEED := 60.0  # degrees per second while Q / E is held
## Near and far plane as shares of the eye distance.
const NEAR_SHARE := 0.1
const FAR_SHARE := 8.0
## Screen px the HUD covers: Vector4(top, bottom, left, right). Top = turn bar + escalation chip.
const TOP_INSET := 92.0
const EASE_MARGIN := 40.0  # px between an eased-in counter and the clear zone edge
const EASE_SECONDS := 0.28


## Smallest zoom: the whole `map` fits into the viewport (pass ground_viewport when tilted).
static func min_zoom(map: Rect2, viewport: Vector2) -> float:
	return minf(viewport.x / maxf(map.size.x, 1.0), viewport.y / maxf(map.size.y, 1.0))


## Largest zoom: about MAX_ZOOM_HEXES hexes along the shorter side; never below `min_zoom`.
static func max_zoom(viewport: Vector2, hex_unit: float, smallest: float) -> float:
	var rows_px := MAX_ZOOM_HEXES * 1.5 * hex_unit
	return maxf(minf(viewport.x, viewport.y) / rows_px, smallest)


## The part of the viewport no bar or docked window covers. `insets` = (top, bottom, left, right).
static func clear_rect(viewport: Vector2, insets: Vector4) -> Rect2:
	var origin := Vector2(insets.z, insets.x)
	return Rect2(origin, viewport - origin - Vector2(insets.w, insets.y))


## Insets for the ground plane (same space as ground_viewport): where the edges of the clear zone
## meet the ground at that pitch. The upper edge sees farther than the lower one.
static func ground_insets(insets: Vector4, viewport: Vector2, pitch: float) -> Vector4:
	var half := ground_viewport(viewport, pitch).y * 0.5
	var top := ground_offset(insets.x - viewport.y * 0.5, viewport.y, pitch)
	var bottom := ground_offset(viewport.y * 0.5 - insets.y, viewport.y, pitch)
	return Vector4(half + top, half - bottom, insets.z, insets.w)


## How far south of the target the ground lies that is `y` px under the screen centre, in screen
## pixels of the centre's scale.
static func ground_offset(y: float, viewport_height: float, pitch: float) -> float:
	var eye := viewport_height * 0.5 / tan(deg_to_rad(FOV * 0.5))
	var angle := deg_to_rad(pitch)
	return y * eye / (eye * cos(angle) + y * sin(angle))


## `position` moved so that the clear zone (the viewport minus `insets`, same space as `viewport`)
## stays inside `map`: the theatre edge can reach the clear-zone edge, so no unit stays under a
## bar. Where the map is smaller than the clear zone it is centred in it (horizontally: centred on
## the screen when it fits the screen width, windows then overlay it). `dock_right` (TASK-174a) is
## the part of the right inset that belongs to the tabbed dock: it shrinks the "screen" the theatre
## is centred in, so a narrow theatre sits in the free area beside the dock.
static func clamp_position(
	position: Vector2,
	zoom: float,
	map: Rect2,
	viewport: Vector2,
	insets := Vector4(),
	dock_right := 0.0
) -> Vector2:
	var clear := clear_rect(viewport, insets)
	var from := clear.position - viewport * 0.5  # clear-zone corners relative to the centre
	var to := clear.end - viewport * 0.5
	var result := position
	for axis in 2:
		if axis == 0 and map.size.x * zoom <= viewport.x - dock_right:
			# The theatre is no wider than the screen: keep it centred on the screen, so a window
			# docking left / right does not shove the whole map sideways (it just covers it). The
			# tabbed dock resizes the screen: centred in what is left of it.
			result.x = map.get_center().x + dock_right * 0.5 / zoom
			continue
		var low := map.position[axis] - from[axis] / zoom
		var high := map.end[axis] - to[axis] / zoom
		result[axis] = (
			(map.position[axis] + map.end[axis] - (from[axis] + to[axis]) / zoom) * 0.5
			if low > high
			else clampf(position[axis], low, high)
		)
	return result


## True when the formation panel docks on the left: the counter is on the right half and the
## left dock is free; otherwise it stays on the right dock.
static func panel_on_left(counter_x: float, viewport_width: float, left_free: bool) -> bool:
	return left_free and counter_x > viewport_width * 0.5


## Screen shift that brings `point` into `clear` (shrunk by `margin`) by the shortest way; zero
## when it is already inside.
static func ease_shift(point: Vector2, clear: Rect2, margin: float) -> Vector2:
	var inner := clear.grow(-margin)
	if not inner.has_area():
		return Vector2.ZERO
	return point.clamp(inner.position, inner.end) - point


## New camera position that keeps the ground point under `cursor` fixed when the zoom changes from
## `old_zoom` to `new_zoom`; `unit` = world pixels per hex unit.
static func zoom_about(
	position: Vector2,
	old_zoom: float,
	new_zoom: float,
	cursor: Vector2,
	viewport: Vector2,
	unit: float,
	pitch: float
) -> Vector2:
	var before := plane_point(cursor, viewport, Vector3.ZERO, old_zoom * unit, pitch)
	var after := plane_point(cursor, viewport, Vector3.ZERO, new_zoom * unit, pitch)
	return position + (before - after) * unit


## Camera displacement (world pixels) that brings the ground point under `from` to `to` (screen
## points): dragging holds the ground.
static func grab_delta(
	from: Vector2, to: Vector2, viewport: Vector2, zoom: float, unit: float, pitch: float
) -> Vector2:
	var held := plane_point(from, viewport, Vector3.ZERO, zoom * unit, pitch)
	var there := plane_point(to, viewport, Vector3.ZERO, zoom * unit, pitch)
	return (held - there) * unit


## Zoom after `notches` wheel notches (positive = in), kept in [smallest, largest].
static func zoom_by(zoom: float, notches: float, smallest: float, largest: float) -> float:
	return clampf(zoom * pow(ZOOM_STEP, notches), smallest, largest)


static func clamp_pitch(degrees: float) -> float:
	return clampf(degrees, PITCH_MIN, PITCH_MAX)


## V: flat when tilted, back to `tilt` (the last tilt, default PITCH_DEFAULT) when flat.
static func toggle_pitch(current: float, tilt: float) -> float:
	if current > 0.5:
		return PITCH_MIN
	return clamp_pitch(tilt if tilt > 0.5 else PITCH_DEFAULT)


## The viewport as seen on the ground plane at the centre's scale: the screen height covers
## 1 / cos(pitch) as much ground. Feed it to min_zoom / clamp_position.
static func ground_viewport(viewport: Vector2, pitch: float) -> Vector2:
	return Vector2(viewport.x, viewport.y / cos(deg_to_rad(pitch)))


## World-pixel displacement of the camera for `relative` screen pixels at the screen centre (key
## panning, the sliding dock; a drag uses grab_delta).
static func drag_delta(relative: Vector2, zoom: float, pitch: float) -> Vector2:
	return -Vector2(relative.x, relative.y / cos(deg_to_rad(pitch))) / zoom


## Distance of the eye from the target at which the screen centre shows `scale` px per hex unit.
static func eye_distance(viewport: Vector2, scale: float) -> float:
	return viewport.y / (2.0 * scale * tan(deg_to_rad(FOV * 0.5)))


## Camera orientation: rotated about the east axis, looking north-down; pitch 0 = straight down.
static func camera_basis(pitch: float) -> Basis:
	return Basis(Vector3.RIGHT, -deg_to_rad(90.0 - pitch))


## Camera transform for a ground `target` (hex units, y = 0) seen from `eye` hex units away.
static func camera_transform(target: Vector3, pitch: float, eye: float) -> Transform3D:
	var basis := camera_basis(pitch)
	return Transform3D(basis, target + basis.z * eye)


## World ray through screen point `cursor`: {"origin": Vector3, "direction": Vector3}. `scale` =
## screen pixels per hex unit at the centre (zoom * unit), `target` the ground point there.
static func screen_ray(
	cursor: Vector2, viewport: Vector2, target: Vector3, scale: float, pitch: float
) -> Dictionary:
	var basis := camera_basis(pitch)
	var eye := eye_distance(viewport, scale)
	var offset := (cursor - viewport * 0.5) / scale
	var direction := basis.x * offset.x - basis.y * offset.y - basis.z * eye
	return {"origin": target + basis.z * eye, "direction": direction.normalized()}


## Where the ray through `cursor` meets the ground plane y = 0 (hex units, x / z).
static func plane_point(
	cursor: Vector2, viewport: Vector2, target: Vector3, scale: float, pitch: float
) -> Vector2:
	var ray := screen_ray(cursor, viewport, target, scale, pitch)
	var origin: Vector3 = ray["origin"]
	var direction: Vector3 = ray["direction"]
	var t := -origin.y / direction.y
	var hit := origin + direction * t
	return Vector2(hit.x, hit.z)


## Screen position of a world point (inverse of screen_ray). For many points of one view make a
## StaffMapProjector.
static func project(
	point: Vector3, viewport: Vector2, target: Vector3, scale: float, pitch: float
) -> Vector2:
	return StaffMapProjector.new(viewport, target, scale, pitch).project(point)


## How large things at `point` are drawn compared with the screen centre (1 = the same, less =
## farther away).
static func nearness(
	point: Vector3, viewport: Vector2, target: Vector3, scale: float, pitch: float
) -> float:
	return StaffMapProjector.new(viewport, target, scale, pitch).nearness(point)


## Zoom level 0 / 1 / 2 for `px_per_km` with `thresholds` (Z1, Z2 starts) and ±`hysteresis`
## (fraction): the level only changes once the value is past the threshold by that margin.
static func zoom_level(
	px_per_km: float, current: int, thresholds: Vector2, hysteresis: float
) -> int:
	var level := clampi(current, 0, 2)
	while level < 2 and px_per_km > thresholds[level] * (1.0 + hysteresis):
		level += 1
	while level > 0 and px_per_km < thresholds[level - 1] * (1.0 - hysteresis):
		level -= 1
	return level
