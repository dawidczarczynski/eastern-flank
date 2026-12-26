class_name ScatterCull
extends RefCounted
## Frustum rejection of the compute-compacted scatter layers (TASK-236, ADR 0036 decision 6;
## GPU_SCATTER_PATTERNS §7): an item is kept when its bounding sphere, swept along the sun's light
## by the length of its own shadow, touches the camera frustum. An item outside the picture whose
## shadow falls into it is kept, so shadows do not pop when the camera turns.
##
## The GDScript reference of `scatter_in_view` (assets/shaders/scatter_compute.gdshaderinc); the
## tests check both against each other's text and against a real Camera3D. Pure, thread-safe.

## The sweep never gets longer than this many times the item's height (a sun near the horizon).
const MIN_SIN_ELEVATION := 0.05


## The frustum planes of `camera` as vec4 (normal pointing out of the frustum, distance): a point p
## is inside when dot(normal, p) - d <= 0 for every plane (Godot's Plane convention).
static func planes_of(camera: Camera3D) -> PackedVector4Array:
	var planes := camera.get_frustum()
	if planes.size() == 6:
		return pack_planes(planes)
	# No viewport (headless): the perspective of the camera's own fov, 16:9.
	return planes_from(camera.global_transform, camera.fov, 16.0 / 9.0, camera.near, camera.far)


## The frustum planes of a perspective camera at `transform` (vertical `fov` in degrees, `aspect`
## = width / height, `near` / `far` distances) in world space, as planes_of.
static func planes_from(
	transform: Transform3D, fov: float, aspect: float, near: float, far: float
) -> PackedVector4Array:
	var projection := Projection.create_perspective(fov, aspect, near, far)
	var planes: Array[Plane] = []
	for k in 6:
		planes.append(transform * projection.get_projection_plane(k))
	return pack_planes(planes)


static func pack_planes(planes: Array[Plane]) -> PackedVector4Array:
	var result := PackedVector4Array()
	for p in planes:
		result.append(Vector4(p.normal.x, p.normal.y, p.normal.z, p.d))
	return result


## `planes` (planes_of) widened so that they also keep what a lake shows: an item up to `rise` over
## the water is seen where its mirror image, as far under it, is in the picture (WaterMirror).
## The image lies at most 2 x `rise` lower, so only planes that face up move out.
static func with_mirror(planes: PackedVector4Array, rise: float) -> PackedVector4Array:
	var result := planes.duplicate()
	for k in result.size():
		result[k].w += 2.0 * rise * maxf(result[k].y, 0.0)
	return result


## The shadow sweep per unit of item height: the direction the light travels (away from the sun,
## `toward_sun` the unit vector towards it) over the sine of the sun's elevation. An item `h` tall
## casts its shadow at most `h` x this from any of its points.
static func shadow_per_height(toward_sun: Vector3) -> Vector3:
	var sun := toward_sun.normalized()
	return -sun / maxf(sun.y, MIN_SIN_ELEVATION)


## Whether an item whose bounding sphere is (`centre`, `radius`) and whose shadow reaches `sweep`
## further (the light's direction times the shadow's length) touches the frustum `planes`
## (planes_of). The sphere swept along the segment is outside a plane when even its nearest point
## along the sweep is: distance + min(0, dot(normal, sweep)) > radius. An empty plane list keeps
## everything. Twin of scatter_in_view.
static func in_view(
	centre: Vector3, radius: float, sweep: Vector3, planes: PackedVector4Array
) -> bool:
	for p in planes:
		var normal := Vector3(p.x, p.y, p.z)
		var distance := normal.dot(centre) - p.w
		if distance + minf(0.0, normal.dot(sweep)) > radius:
			return false
	return true


## The bounding sphere of an upright item standing at `base`, `height` tall and `half_width` wide
## (x: centre, y: radius as Vector4.w): centre half way up.
static func sphere(base: Vector3, height: float, half_width: float) -> Vector4:
	var half := height * 0.5
	return Vector4(base.x, base.y + half, base.z, sqrt(half * half + half_width * half_width))
