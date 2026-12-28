class_name MoveAnimation
extends RefCounted
## Pure math for animating a unit along a path of world points (TASK-022): position along the
## polyline, facing of a segment and smooth turning. No nodes – tested headless. "Path time" is the
## time along the polyline at cruise speed, the same on every segment whatever its length
## (TASK-210).

## Cruise speed in world units per second: one 250 m tile (Hex.SQRT3 units) per
## EventQueue.SECONDS_PER_TILE. A path shorter than a tile takes MIN_SECONDS (as EventQueue counts).
const MIN_SECONDS := EventQueue.SECONDS_PER_TILE
const SPEED := Hex.SQRT3 * Hex.SIZE / EventQueue.SECONDS_PER_TILE
## Default turn rate: fraction of the remaining angle closed per second (`min(1, dt * rate)`).
const TURN_RATE := 6.0
## Time to accelerate from standstill to cruise speed (and to brake at the end of a move).
const ACCEL_TIME := 0.32
## Tracked vehicles pull away sluggishly and brake slowly (see HeavyMove).
const HEAVY_ACCEL_TIME := 1.2
## Wheeled vehicles: a softer start than infantry and a wide, smooth turn (no stopping to turn).
const WHEELED_ACCEL_TIME := 0.6
## Wheeled vehicles steer along the path: the heading looks this far (path seconds) ahead and
## behind, and a wrong initial heading is steered out over WHEELED_STEER_IN seconds.
const WHEELED_LOOK := 0.35
const WHEELED_STEER_IN := 0.9


## Yaw that makes a model facing +X at yaw 0 look from `from` towards `to` (XZ only).
static func facing_yaw(from: Vector3, to: Vector3) -> float:
	return atan2(-(to.z - from.z), to.x - from.x)


## One frame of turning from `current` towards `target` along the shortest arc.
static func turn_towards(current: float, target: float, dt: float, rate := TURN_RATE) -> float:
	return current + wrap_angle(target - current) * minf(1.0, dt * rate)


## Wraps an angle to (-PI, PI].
static func wrap_angle(angle: float) -> float:
	var wrapped := fposmod(angle + PI, TAU) - PI
	return PI if wrapped == -PI else wrapped


## Length of the polyline on the ground plane, world units.
static func length_of(points: PackedVector3Array) -> float:
	var total := 0.0
	for i in points.size() - 1:
		total += _leg(points, i)
	return total


## Total animation time of the polyline at cruise speed; 0 without a length.
static func duration(points: PackedVector3Array) -> float:
	var length := length_of(points)
	return maxf(MIN_SECONDS, length / SPEED) if length > 0.0 else 0.0


## World units along the polyline at `path_time_value`, within its length.
static func travelled(points: PackedVector3Array, path_time_value: float) -> float:
	var total := duration(points)
	return length_of(points) * clampf(path_time_value / total, 0.0, 1.0) if total > 0.0 else 0.0


## Maps real animation time to path time (the time `sample()` expects) with a trapezoidal
## speed profile: accelerate over `accel_time`, cruise, brake over the last `accel_time`. Path
## time starts at 0 and reaches `duration` at `elapsed == duration`; the cruise speed rises so
## the total stays the same. A move shorter than two ramps never reaches cruise speed.
static func path_time(elapsed: float, duration: float, accel_time := ACCEL_TIME) -> float:
	if duration <= 0.0:
		return 0.0
	var t := clampf(elapsed, 0.0, duration)
	var ramp := minf(accel_time, duration / 2.0)
	if ramp <= 0.0:
		return t
	var cruise := duration / (duration - ramp)
	if t < ramp:
		return cruise * t * t / (2.0 * ramp)
	if t > duration - ramp:
		var left := duration - t
		return duration - cruise * left * left / (2.0 * ramp)
	return cruise * (t - ramp / 2.0)


## Index of the segment (`points[i] -> points[i + 1]`) being walked at `elapsed`, clamped to
## the last segment; 0 for fewer than two points.
static func segment_index(points: PackedVector3Array, elapsed: float) -> int:
	return floori(_locate(points, elapsed))


## End point of the segment being walked at `elapsed` (the point the unit should face).
## A single point returns that point; an empty array returns Vector3.ZERO.
static func segment_target(points: PackedVector3Array, elapsed: float) -> Vector3:
	if points.is_empty():
		return Vector3.ZERO
	if points.size() == 1:
		return points[0]
	return points[segment_index(points, elapsed) + 1]


## Position at `elapsed` seconds along the polyline, clamped to the first / last point: it passes
## through every corner. `y` is interpolated too; the view replaces it with the ground height.
static func sample(points: PackedVector3Array, elapsed: float) -> Vector3:
	if points.is_empty():
		return Vector3.ZERO
	if points.size() == 1:
		return points[0]
	if elapsed >= duration(points):
		return points[points.size() - 1]
	var at := _locate(points, elapsed)
	var i := floori(at)
	return points[i].lerp(points[i + 1], at - i)


## Heading of a steered (wheeled) vehicle at `path_time`: along the chord from a little behind to
## a little ahead on the path, so it follows bends without lagging. The chord stays between the path
## times `from` and `to` (the whole path) and shrinks towards them: a run starts and ends with
## exactly the heading of its first and last segment.
static func steered_yaw(
	points: PackedVector3Array, path_time_value: float, from := 0.0, to := INF
) -> float:
	var last := minf(to, duration(points))
	var t := clampf(path_time_value, from, last)
	var look := minf(WHEELED_LOOK, minf(t - from, last - t))
	var a := sample(points, t - look)
	var b := sample(points, t + look)
	if look < 0.01 or Vector2(b.x - a.x, b.z - a.z).length_squared() < 0.0001:
		# On a corner: the segment inside the run.
		var i := segment_index(points, t + (0.001 if t - from < last - t else -0.001))
		return facing_yaw(points[i], points[i + 1])
	return facing_yaw(a, b)


## Where the path is at `elapsed`: segment index + the share of it walked (< 1).
static func _locate(points: PackedVector3Array, elapsed: float) -> float:
	var left := travelled(points, elapsed)
	var last := -1
	for i in points.size() - 1:
		var leg := _leg(points, i)
		if leg <= 0.0:
			continue
		last = i
		if left < leg:
			return i + minf(left / leg, 0.999999)
		left -= leg
	return last + 0.999999 if last >= 0 else 0.0


static func _leg(points: PackedVector3Array, i: int) -> float:
	var a := points[i]
	var b := points[i + 1]
	return Vector2(b.x - a.x, b.z - a.z).length()
