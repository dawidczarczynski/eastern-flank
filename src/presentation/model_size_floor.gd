class_name ModelSizeFloor
extends RefCounted
## Screen-size floor of unit models (ADR 0040, human 2026-12-05): close up a model is 1:1,
## farther away it grows so that its longest side never projects below MIN_PIXELS, up to MAX_BOOST
## times its real size; beyond that (the overview) it shrinks again and the marker carries the unit.
## UnitView and WreckView scale their model pivot by boost() every frame.

## Smallest on-screen length (px) of a model's longest side while the boost is below MAX_BOOST.
const MIN_PIXELS := 24.0
## Largest growth over the real size.
const MAX_BOOST := 8.0


## Growth factor of a model whose longest side is `length` world units, seen from `distance`
## world units by a camera with vertical field of view `fov_degrees` on a viewport `viewport_height`
## px tall: 1 while it projects at least MIN_PIXELS, else MIN_PIXELS / projected, at most MAX_BOOST.
static func boost(
	length: float, distance: float, fov_degrees: float, viewport_height: float
) -> float:
	if length <= 0.0 or distance <= 0.0 or viewport_height <= 0.0:
		return 1.0
	var pixels_per_unit := viewport_height / (2.0 * distance * tan(deg_to_rad(fov_degrees) * 0.5))
	var projected := length * pixels_per_unit
	if projected >= MIN_PIXELS:
		return 1.0
	return minf(MIN_PIXELS / projected, MAX_BOOST)


## Longest horizontal side of a model box (world units in its pivot's parent space at scale 1).
static func length_of(box: AABB) -> float:
	return maxf(box.size.x, box.size.z)


## boost() for `camera` looking at a model standing at `at`; 1 without a camera.
static func boost_for(camera: Camera3D, at: Vector3, length: float) -> float:
	if camera == null:
		return 1.0
	var height := camera.get_viewport().get_visible_rect().size.y
	return boost(length, camera.global_position.distance_to(at), camera.fov, height)
