class_name MoveAnimation
extends RefCounted
## Pure math for animating a unit along a path of world points (TASK-022): position along the
## polyline, facing of a segment and smooth turning. No nodes – tested headless. "Path time" is the
## time along the polyline at a vehicle's cruise speed, the same on every segment whatever its
## length (TASK-210).

## Real cruise speeds (TASK-362): vehicles across country and infantry on foot, km/h.
const VEHICLE_KMH := 40.0
const WALK_KMH := 6.0
## Cruise speed of a vehicle in world units per second; path time is counted at this speed.
const SPEED := VEHICLE_KMH / 3.6 / MapScale.DEFAULT_METRES_PER_UNIT
## Infantry covers this share of a vehicle's way in the same time.
const WALK_PACE := WALK_KMH / VEHICLE_KMH
## Default turn rate: fraction of the remaining angle closed per second (`min(1, dt * rate)`).
const TURN_RATE := 6.0
## Seconds from standstill to cruise speed, and to brake at the end of a move.
const ACCEL_TIME := 0.5
const HEAVY_ACCEL_TIME := 5.0
const WHEELED_ACCEL_TIME := 4.0
## Wheeled vehicles steer along the path: the heading looks this far (path seconds) ahead and
## behind, and a wrong initial heading is steered out over WHEELED_STEER_IN seconds.
const WHEELED_LOOK := 0.8
const WHEELED_STEER_IN := 3.0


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


## Path time of the whole polyline: its length at SPEED. The ramps come on top (run_time).
static func duration(points: PackedVector3Array) -> float:
	return length_of(points) / SPEED


## World units along the polyline at `path_time_value`, within its length.
static func travelled(points: PackedVector3Array, path_time_value: float) -> float:
	var total := duration(points)
	return length_of(points) * clampf(path_time_value / total, 0.0, 1.0) if total > 0.0 else 0.0


## Seconds a run of `cruise_seconds` (its length at cruise speed) takes from standstill to
## standstill with ramps of `accel_time`. A short run never reaches cruise speed.
static func run_time(cruise_seconds: float, accel_time: float) -> float:
	if cruise_seconds <= 0.0:
		return 0.0
	if cruise_seconds >= accel_time:
		return cruise_seconds + accel_time
	return 2.0 * sqrt(cruise_seconds * accel_time)


## How much of `cruise_seconds` is covered `elapsed` seconds into that run: speed up evenly, cruise,
## brake. Never faster than the cruise speed; 0 at the start, all of it at run_time().
static func run_progress(elapsed: float, cruise_seconds: float, accel_time: float) -> float:
	var total := run_time(cruise_seconds, accel_time)
	var t := clampf(elapsed, 0.0, total)
	if total <= 0.0 or accel_time <= 0.0:
		return t
	var ramp := minf(accel_time, total / 2.0)
	if t <= ramp:
		return t * t / (2.0 * accel_time)
	if t > total - ramp:
		return cruise_seconds - (total - t) * (total - t) / (2.0 * accel_time)
	return t - ramp / 2.0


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
