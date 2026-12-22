class_name MinimapMath
extends RefCounted
## Pure maths of the battle minimap (TASK-280, docs/design/hud_v3/README.md "09 Minimap with zoom
## strip"): the letterboxed map area, world <-> minimap points, the camera footprint (the screen
## corners cut with the ground plane) and a click turned into a camera target. No nodes, no
## drawing, so it is unit-testable. World points are Vector2(x, z); minimap points are pixels.


## The largest rectangle with the aspect of `bounds` that fits into a box of `box` pixels, centred
## in it (the map is letterboxed, north up).
static func fit_rect(bounds: Rect2, box: Vector2) -> Rect2:
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0 or box.x <= 0.0 or box.y <= 0.0:
		return Rect2(Vector2.ZERO, box)
	var scale_px := minf(box.x / bounds.size.x, box.y / bounds.size.y)
	var size := bounds.size * scale_px
	return Rect2(((box - size) * 0.5).round(), size.round())


## Pixels per world unit of a minimap `area` that shows `bounds`.
static func scale(bounds: Rect2, area: Rect2) -> float:
	return area.size.x / maxf(bounds.size.x, 0.0001)


## World point -> minimap pixel (not clamped).
static func world_to_map(world: Vector2, bounds: Rect2, area: Rect2) -> Vector2:
	return area.position + (world - bounds.position) * scale(bounds, area)


## Minimap pixel -> world point (not clamped).
static func map_to_world(point: Vector2, bounds: Rect2, area: Rect2) -> Vector2:
	return bounds.position + (point - area.position) / scale(bounds, area)


## Camera target for a click at `point` on the minimap: the point is held inside the map area, then
## the target is kept inside the camera bounds like CameraRig does (`margin` = CLAMP_MARGIN).
static func click_target(point: Vector2, bounds: Rect2, area: Rect2, margin: float) -> Vector2:
	var inside := Vector2(
		clampf(point.x, area.position.x, area.end.x), clampf(point.y, area.position.y, area.end.y)
	)
	return CameraMath.clamp_target(map_to_world(inside, bounds, area), bounds, margin)


## XZ position of the camera (the point on the ground under it).
static func camera_xz(target: Vector2, yaw: float, distance: float, pitch: float) -> Vector2:
	var offset := CameraMath.camera_offset_at_pitch(yaw, distance, pitch)
	return target + Vector2(offset.x, offset.z)


## The direction the camera looks along on the map (x east, y south): yaw 0 faces north (-z).
static func facing(yaw: float) -> Vector2:
	return Vector2(-sin(yaw), -cos(yaw))


## The four corners of the screen cut with the horizontal plane y = `plane_y`, in the order
## near-left, near-right, far-right, far-left (as seen from the camera). The camera looks at
## (target, `plane_y`) from `distance` at `pitch` and turn `yaw`, with a vertical field of view of
## `fov_degrees` and a screen of `aspect` (width / height). A corner whose ray misses the plane
## (above the horizon) or lands farther than `reach` from the camera is put at `reach` along its
## ray's ground direction.
static func footprint(
	target: Vector2,
	plane_y: float,
	yaw: float,
	distance: float,
	pitch: float,
	fov_degrees: float,
	aspect: float,
	reach: float
) -> PackedVector2Array:
	var look := Vector3(target.x, plane_y, target.y)
	var cam := look + CameraMath.camera_offset_at_pitch(yaw, distance, pitch)
	var forward := (look - cam).normalized()
	var right := forward.cross(Vector3.UP).normalized()
	var up := right.cross(forward)
	var half_h := tan(deg_to_rad(fov_degrees) * 0.5)
	var half_w := half_h * aspect
	var result := PackedVector2Array()
	for ndc: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var ray := (forward + right * (ndc.x * half_w) + up * (ndc.y * half_h)).normalized()
		result.append(_ground_hit(cam, ray, plane_y, reach))
	return result


static func _ground_hit(cam: Vector3, ray: Vector3, plane_y: float, reach: float) -> Vector2:
	var flat := Vector2(ray.x, ray.z)
	var cam_xz := Vector2(cam.x, cam.z)
	if ray.y >= -0.0001 or flat.length() < 0.0001:
		return cam_xz + flat.normalized() * reach
	var t := (plane_y - cam.y) / ray.y
	var hit := cam_xz + flat * t
	if cam_xz.distance_to(hit) > reach:
		return cam_xz + flat.normalized() * reach
	return hit
