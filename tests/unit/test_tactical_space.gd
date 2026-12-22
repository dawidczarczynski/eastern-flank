extends TestCase
## TacticalSpace (TASK-205, ADR 0029): continuous positions in metres on the battle map – the
## 1 cm snap, distance, compass facing and the conversion to / from TerrainSurface's world frame.

const Fixtures := preload("res://tests/fixtures.gd")
const EPSILON := 1e-4


func _near(actual: float, expected: float, message := "", epsilon := EPSILON) -> void:
	assert_true(absf(actual - expected) <= epsilon, "%s: %f != %f" % [message, actual, expected])


func test_default_scale_is_the_250_m_hex() -> void:
	_near(TacticalSpace.DEFAULT_METRES_PER_UNIT, 250.0 / Hex.SQRT3, "metres per unit")


func test_snap_rounds_to_the_nearest_centimetre() -> void:
	var p := TacticalSpace.snap(Vector2(12.344, -7.006))
	_near(p.x, 12.34, "x rounds down", 1e-5)
	_near(p.y, -7.01, "y rounds away from zero", 1e-5)
	# 0.125 and -0.375 are exact in float32: halves round away from zero.
	var q := TacticalSpace.snap(Vector2(0.125, -0.375))
	_near(q.x, 0.13, "half a centimetre rounds up", 1e-6)
	_near(q.y, -0.38, "negative half rounds away from zero", 1e-6)


func test_snap_is_idempotent() -> void:
	var values: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(1234.5678, -987.6543),
		Vector2(-0.015, 0.025),
		Vector2(7000.123456, 4300.987654),
		Vector2(-12345.6789, 23456.7891),
		Vector2(99999.999, -99999.995),
	]
	for v in values:
		var once := TacticalSpace.snap(v)
		assert_eq(TacticalSpace.snap(once), once, "snap twice == snap once for %s" % v)


func test_snap_is_deterministic() -> void:
	var v := Vector2(321.98765, -45.67891)
	assert_eq(TacticalSpace.snap(v), TacticalSpace.snap(Vector2(321.98765, -45.67891)))


func test_distance_is_euclidean_metres() -> void:
	_near(TacticalSpace.distance(Vector2(0, 0), Vector2(3, 4)), 5.0, "3-4-5")
	_near(TacticalSpace.distance(Vector2(10, 10), Vector2(10, 10)), 0.0, "same point")


func test_facing_is_a_compass_bearing() -> void:
	var o := Vector2(100, 100)
	# Metre frame: x east, y south.
	_near(TacticalSpace.facing_of(o, o + Vector2(0, -50)), 0.0, "north")
	_near(TacticalSpace.facing_of(o, o + Vector2(50, 0)), PI / 2.0, "east")
	_near(TacticalSpace.facing_of(o, o + Vector2(0, 50)), PI, "south")
	_near(TacticalSpace.facing_of(o, o + Vector2(-50, 0)), 1.5 * PI, "west")
	_near(TacticalSpace.facing_of(o, o), 0.0, "same point faces north")


func test_facing_is_in_zero_to_tau() -> void:
	for k in 64:
		var a := TAU * k / 64.0 + 0.01
		var f := TacticalSpace.facing_of(Vector2.ZERO, Vector2(sin(a), -cos(a)) * 30.0)
		assert_true(f >= 0.0 and f < TAU, "facing %f in [0, TAU)" % f)


func test_facing_vector_is_the_inverse_of_facing_of() -> void:
	for k in 16:
		var f := TAU * k / 16.0
		var v := TacticalSpace.facing_vector(f)
		_near(v.length(), 1.0, "unit vector")
		_near(TacticalSpace.facing_of(Vector2.ZERO, v * 25.0), f, "round trip %d" % k, 1e-4)


func test_world_round_trip() -> void:
	var m := TacticalSpace.DEFAULT_METRES_PER_UNIT
	var p := TacticalSpace.snap(Vector2(1234.56, 789.01))
	var w := TacticalSpace.to_world(p, m)
	_near(w.x, p.x / m, "x in world units")
	_near(w.z, p.y / m, "z in world units (south)")
	_near(w.y, 0.0, "flat without a surface")
	assert_eq(TacticalSpace.from_world(w, m), p, "from_world inverts to_world")


func test_from_world_snaps() -> void:
	var p := TacticalSpace.from_world(Vector3(1.23456789, 5.0, -2.3456789), 100.0)
	assert_eq(p, TacticalSpace.snap(p), "already on the cm grid")


func test_to_world_takes_the_ground_height_of_the_surface() -> void:
	var grid := Fixtures.mixed_map()
	var surface := TerrainSurface.new(grid)
	var m := TacticalSpace.DEFAULT_METRES_PER_UNIT
	for c: Vector2i in [Vector2i(0, 0), Vector2i(3, 2), Vector2i(-1, 4)]:
		var centre := Hex.to_world(c, Hex.SIZE)
		var w := TacticalSpace.to_world(Vector2(centre.x, centre.z) * m, m, surface)
		_near(w.y, surface.ground_height(centre.x, centre.z), "ground height at %s" % c)
		_near(w.x, centre.x, "x of %s" % c)
		_near(w.z, centre.z, "z of %s" % c)
