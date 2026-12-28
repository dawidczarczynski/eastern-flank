class_name TacticalSpace
extends RefCounted
## Continuous positions on the battle map (TASK-205, ADR 0029): pure static helpers.
##
## The metre frame: a position is a Vector2 of metres east (x) and south (y) of the centre of
## tile (0, 0) – the frame ImportedMap.sample and WaterNetwork already use. World x / z of
## TerrainSurface are the same axes divided by the map's metres per world unit.
##
## Every position a rule stores goes through `snap` (1 cm grid), so comparisons and replays are
## exact. Facing is a compass bearing in radians: 0 = north (-y), clockwise, in [0, TAU).
## No randomness, no state.

## Metres of one world unit (Hex.SIZE) on the 250 m tactical hex: 250 / sqrt(3) ≈ 144.34 m.
## Same value as MapScale.DEFAULT_METRES_PER_UNIT (presentation) and
## ImportedMap.metres_per_world_unit() of a 250 m map.
const DEFAULT_METRES_PER_UNIT := 250.0 / Hex.SQRT3
## Positions are snapped to 1 / SNAP_PER_METRE metres.
const SNAP_PER_METRE := 100.0
## Tile pitch of the tactical map: centre-to-centre distance of two neighbouring 250 m hexes
## (sqrt(3) x DEFAULT_METRES_PER_UNIT x Hex.SIZE). The converter between the hex ranges of the
## balance data and their metre values (TASK-207, ADR 0029 decision 4).
const TILE_PITCH_M := UnitDefinition.HEX_METRES
## Largest stored coordinate (centimetres) from_cm_or_null accepts: 100 km, beyond every battle map
## and exact in a Vector2 to about 1 cm.
const _MAX_CM := 10_000_000


## Metres of a range of `hexes` tactical hexes (hexes x TILE_PITCH_M): the converter that fills
## the `*_m` range fields beside the hex ones (OrderDefinition.fill_metres_from_hexes).
static func hexes_to_m(hexes: int) -> int:
	return hexes * TILE_PITCH_M


## `p` rounded to the nearest centimetre (halves away from zero). Deterministic and idempotent.
static func snap(p: Vector2) -> Vector2:
	return Vector2(
		roundf(p.x * SNAP_PER_METRE) / SNAP_PER_METRE, roundf(p.y * SNAP_PER_METRE) / SNAP_PER_METRE
	)


## `p` as whole centimetres [x, y]: the form commands, setups and snapshots store.
static func to_cm(p: Vector2) -> Array[int]:
	return [roundi(p.x * SNAP_PER_METRE), roundi(p.y * SNAP_PER_METRE)]


## The (snapped) position of whole centimetres; from_cm(to_cm(p)) == snap(p).
static func from_cm(x_cm: int, y_cm: int) -> Vector2:
	return Vector2(x_cm / SNAP_PER_METRE, y_cm / SNAP_PER_METRE)


## The position of a stored [x_cm, y_cm] pair (ints, or the integral floats JSON gives); null for
## anything else.
static func from_cm_or_null(value: Variant) -> Variant:
	if not value is Array or value.size() != 2:
		return null
	var x: Variant = CommandCodec.to_int_or_null(value[0])
	var y: Variant = CommandCodec.to_int_or_null(value[1])
	if x == null or y == null or absi(x) > _MAX_CM or absi(y) > _MAX_CM:
		return null
	return from_cm(x, y)


## Euclidean distance in metres.
static func distance(a: Vector2, b: Vector2) -> float:
	return a.distance_to(b)


## Compass bearing (radians, 0 = north, clockwise, in [0, TAU)) from `from` towards `to`;
## 0 when the points are equal.
static func facing_of(from: Vector2, to: Vector2) -> float:
	var d := to - from
	if d.is_zero_approx():
		return 0.0
	var f := atan2(d.x, -d.y)
	if f < 0.0:
		f += TAU
	return 0.0 if f >= TAU else f


## Unit vector (metre frame) of the compass bearing `facing`.
static func facing_vector(facing: float) -> Vector2:
	return Vector2(sin(facing), -cos(facing))


## World point (TerrainSurface frame) of metre position `p_m` on a map of `metres_per_unit`;
## y is the surface's ground height there (0 without a surface).
static func to_world(
	p_m: Vector2, metres_per_unit: float, surface: TerrainSurface = null
) -> Vector3:
	var x := p_m.x / metres_per_unit
	var z := p_m.y / metres_per_unit
	var y := surface.ground_height(x, z) if surface != null else 0.0
	return Vector3(x, y, z)


## Snapped metre position of world point `w` (its height is ignored).
static func from_world(w: Vector3, metres_per_unit: float) -> Vector2:
	return snap(Vector2(w.x * metres_per_unit, w.z * metres_per_unit))
