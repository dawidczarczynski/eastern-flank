class_name BackdropHeights
extends RefCounted
## Helpers of the non-playable scenery ring around the map (TASK-052, TASK-204): the nearest
## border point and the noise MapBackdrop.ring_height adds where the ring has no real DEM
## (RingSurface.is_real). Pure and map-independent.

## Noise spatial frequency and seed.
const NOISE_FREQUENCY := 0.09
const NOISE_SEED := 137.0
## The noise is at most TRUE_NOISE_AMPLITUDE, 0 within TRUE_NOISE_FROM of the border and full at
## TRUE_NOISE_TO, added to the continued surface.
const TRUE_NOISE_AMPLITUDE := 0.45
const TRUE_NOISE_FROM := 2.0
const TRUE_NOISE_TO := 9.0


## The ring noise at (x, z), `distance` outside the playable mesh (see TRUE_NOISE_*).
static func true_noise(distance: float, x: float, z: float) -> float:
	var fade := TerrainNoise.smooth(TRUE_NOISE_FROM, TRUE_NOISE_TO, distance)
	if fade <= 0.0:
		return 0.0
	var noise := (
		(TerrainNoise.fbm(x * NOISE_FREQUENCY, z * NOISE_FREQUENCY, NOISE_SEED, 3) - 0.5) * 2.0
	)
	return noise * TRUE_NOISE_AMPLITUDE * fade


## The point of `inner` closest to (x, z) (the point itself when inside).
static func nearest_border_point(inner: Rect2, x: float, z: float) -> Vector2:
	return Vector2(
		clampf(x, inner.position.x, inner.end.x), clampf(z, inner.position.y, inner.end.y)
	)
