class_name Locomotion
extends RefCounted
## Pure math for unit locomotion (TASK-025): marching bob and leg swing of infantry, wheel spin and
## hull rocking / slope tilt of tanks. Everything is a function of the move's animation time or
## travelled distance – nothing advances from frame delta. Feel constants, not balance.

const ENVELOPE_RAMP := 0.25
const STEPS_PER_UNIT := 1.5
## Hip height of a soldier (soldier-local units, 0.94 m at 0.1 per metre).
const HIP_HEIGHT := 0.094
const LEG_SWING := 0.45
const WHEEL_RADIANS_PER_UNIT := 5.0
const HULL_PITCH := 0.012
const HULL_PITCH_FREQ := 0.9
const HULL_ROLL := 0.008
const HULL_ROLL_FREQ := 0.55
const HULL_ROLL_OFFSET := 1.3
const TILT_LIMIT := 0.35
const HALF_LENGTH := 0.45
const HALF_WIDTH := 0.26


## XZ length travelled along the polyline at `elapsed`, clamped to the total length.
static func travelled(
	points: PackedVector3Array, elapsed: float, seconds_per_tile := MoveAnimation.SECONDS_PER_TILE
) -> float:
	if points.size() < 2:
		return 0.0
	var total := 0.0
	var remaining := maxf(0.0, elapsed)
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var length := Vector2(b.x - a.x, b.z - a.z).length()
		if remaining >= seconds_per_tile:
			total += length
			remaining -= seconds_per_tile
		else:
			total += length * remaining / seconds_per_tile
			break
	return total


## Fade in / out factor 0..1: motion ramps up over the first and down over the last `ramp`.
static func envelope(elapsed: float, duration: float, ramp := ENVELOPE_RAMP) -> float:
	if duration <= 0.0:
		return 0.0
	return clampf(minf(elapsed, duration - elapsed) / ramp, 0.0, 1.0)


static func step_phase(i: int) -> float:
	return TerrainNoise.hash(i, 11.0, 4.0)


static func _steps(distance: float, phase: float) -> float:
	return distance * STEPS_PER_UNIT + phase


## Vertical offset of a soldier's body (soldier-local units, never positive), without envelope:
## the hips sink exactly as far as the swung legs shorten (HIP_HEIGHT * (1 - cos swing)), so the
## feet stay on the ground; zero where the legs pass each other.
static func step_bob(distance: float, phase: float) -> float:
	return -HIP_HEIGHT * (1.0 - cos(leg_swing(distance, phase)))


## Swing of the left leg (radians about the soldier's Z axis, + = foot forward), without envelope;
## the right leg swings the opposite way. Zero where the bob is highest (legs pass each other).
static func leg_swing(distance: float, phase: float) -> float:
	return LEG_SWING * cos(PI * _steps(distance, phase))


static func wheel_angle(distance: float) -> float:
	return -distance * WHEEL_RADIANS_PER_UNIT


## Hull rocking: x = pitch (rotation.z), y = roll (rotation.x), without envelope.
static func hull_bob(distance: float) -> Vector2:
	return Vector2(
		HULL_PITCH * sin(TAU * HULL_PITCH_FREQ * distance),
		HULL_ROLL * sin(TAU * HULL_ROLL_FREQ * distance + HULL_ROLL_OFFSET)
	)


## Height a vehicle leaning by `tilt` (`slope_tilt`) stands at, its wheels or tracks reaching
## `half_length` and `half_width` from `center`: where the largest gap or sinking under its middle,
## its ends and its sides is smallest. On a slope the lean follows, that is the slope itself; on a
## bank steeper than TILT_LIMIT the hull hangs with its low end and digs in with its high end by the
## same amount.
static func stand_height(
	ground_height: Callable,
	center: Vector3,
	yaw: float,
	half_length: float,
	half_width: float,
	tilt := Vector2.ZERO
) -> float:
	var middle: float = ground_height.call(center.x, center.z)
	if half_length <= 0.0:
		return middle
	var forward := Vector2(cos(yaw), -sin(yaw)) * half_length
	var right := Vector2(sin(yaw), cos(yaw)) * half_width
	var pitch := tan(tilt.x) * half_length
	var roll := tan(tilt.y) * half_width
	var low := middle
	var high := middle
	for end: Array in [[forward, pitch], [-forward, -pitch], [right, -roll], [-right, roll]]:
		var at := Vector2(center.x, center.z) + (end[0] as Vector2)
		var rest: float = float(ground_height.call(at.x, at.y)) - float(end[1])
		low = minf(low, rest)
		high = maxf(high, rest)
	return (low + high) * 0.5


## Terrain tilt under a hull at `center` facing `yaw`: x = pitch (nose up > 0), y = roll
## (right side down > 0). `ground_height` is a Callable (x, z) -> float.
static func slope_tilt(
	ground_height: Callable,
	center: Vector3,
	yaw: float,
	half_length := HALF_LENGTH,
	half_width := HALF_WIDTH
) -> Vector2:
	if not ground_height.is_valid():
		return Vector2.ZERO
	var forward := Vector3(cos(yaw), 0.0, -sin(yaw))
	var right := Vector3(sin(yaw), 0.0, cos(yaw))
	var front := center + forward * half_length
	var back := center - forward * half_length
	var r := center + right * half_width
	var l := center - right * half_width
	var h_front: float = ground_height.call(front.x, front.z)
	var h_back: float = ground_height.call(back.x, back.z)
	var h_right: float = ground_height.call(r.x, r.z)
	var h_left: float = ground_height.call(l.x, l.z)
	return Vector2(
		clampf(atan2(h_front - h_back, 2.0 * half_length), -TILT_LIMIT, TILT_LIMIT),
		clampf(atan2(h_left - h_right, 2.0 * half_width), -TILT_LIMIT, TILT_LIMIT)
	)
