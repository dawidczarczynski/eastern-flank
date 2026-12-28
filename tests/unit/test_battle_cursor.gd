extends TestCase
## BattleCursor (TASK-210): the ray to the ground, the ground to a snapped metre point, the unit
## under the cursor and the yaw of a facing.

const Fixtures := preload("res://tests/fixtures.gd")

var state: GameState


func before_each() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(10), 2, 1)


func test_a_ground_hit_becomes_a_snapped_metre_point() -> void:
	var p := Vector2(312.34, -87.65)
	for hex_size: float in [Hex.SIZE, 2.0 * Hex.SIZE]:
		var world := BattleCursor.world_of(state, p, hex_size)
		var back: Variant = BattleCursor.point_at(state, world + Vector3(0, 3, 0), hex_size)
		assert_eq(back, p)
		assert_eq(TacticalSpace.snap(back), back)


func test_no_point_without_a_hit_or_off_the_map() -> void:
	assert_true(BattleCursor.point_at(state, null, Hex.SIZE) == null)
	assert_true(BattleCursor.point_at(state, Vector3(1000, 0, 0), Hex.SIZE) == null)


func test_the_ray_stops_at_the_first_hill_and_on_the_drawn_ground() -> void:
	var coarse := func(x: float, _z: float) -> float: return 1.0 if x > 4.0 and x < 6.0 else 0.0
	var origin := Vector3(0, 5, 0)
	var hit: Vector3 = BattleCursor.ground_hit(origin, Vector3(1.0, -0.9, 0), coarse)
	_near(hit.x, 4.0 / 0.9, 0.01, "on the hill, not behind it")
	var fine := func(x: float, _z: float) -> float: return 0.1 + 0.02 * x
	var down := Vector3(1.0, -2.0, 0)
	var on_fine: Vector3 = BattleCursor.ground_hit(
		origin, down, func(_x: float, _z: float) -> float: return 0.0, fine
	)
	_near(on_fine.y, 0.1 + 0.02 * on_fine.x, 0.001)
	_near(on_fine.y, 5.0 - 2.0 * on_fine.x, 0.001, "still on the ray")
	assert_true(BattleCursor.ground_hit(origin, Vector3(1, 0.1, 0), coarse) == null)


func test_the_box_of_a_model_is_hit_where_it_stands_and_turned() -> void:
	var box := AABB(Vector3(-2, 0, -0.5), Vector3(4, 1, 1))  # long along X
	var from := Vector3(10, 5, 0)
	var down := Vector3.DOWN
	var here := Transform3D(Basis(), Vector3(10, 0, 0))
	_near(BattleCursor.ray_box(from, down, box, here), 4.0, 0.001)
	assert_eq(BattleCursor.ray_box(from + Vector3(0, 0, 1.5), down, box, here), INF)
	var turned := Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(10, 0, 0))
	_near(BattleCursor.ray_box(from + Vector3(0, 0, 1.5), down, box, turned), 4.0, 0.001)
	var scaled := Transform3D(Basis().scaled(Vector3.ONE * 2.0), Vector3(10, 0, 0))
	_near(BattleCursor.ray_box(from, down, box, scaled), 3.0, 0.001)
	assert_eq(BattleCursor.ray_box(from, Vector3.UP, box, here), INF)


func test_the_nearest_of_two_close_units_is_picked() -> void:
	var a := state.add_unit(0, Fixtures.infantry(), Vector2(0, 0))
	var b := state.add_unit(0, Fixtures.infantry(), Vector2(0, 0))
	b.position = Vector2(state.min_distance(a, b), 0)
	var middle := b.position.x / 2.0
	assert_eq(BattleCursor.footprint_unit(state, Vector2(middle - state.radius_of(a), 0)), a)
	assert_eq(BattleCursor.footprint_unit(state, b.position), b)
	b.position = Vector2(state.radius_of(a), 0)  # overlapping circles: the nearer middle
	assert_eq(BattleCursor.footprint_unit(state, Vector2(b.position.x * 0.4, 0)), a)
	assert_eq(BattleCursor.footprint_unit(state, Vector2(b.position.x * 0.6, 0)), b)


func test_no_unit_outside_the_footprints_and_only_of_the_side_asked_for() -> void:
	var enemy := state.add_unit(1, Fixtures.infantry(), Vector2(0, 0))
	var edge := Vector2(0, state.radius_of(enemy))
	assert_eq(BattleCursor.footprint_unit(state, edge), enemy)
	assert_true(BattleCursor.footprint_unit(state, edge + Vector2(0, 1)) == null)
	assert_true(BattleCursor.footprint_unit(state, edge, 0) == null)


func test_a_facing_turns_the_model_that_way() -> void:
	for bearing: float in [0.0, PI / 2.0, PI, 4.0]:
		var ahead := TacticalSpace.facing_vector(bearing)
		var model := Vector3.RIGHT.rotated(Vector3.UP, BattleCursor.yaw_of(bearing))
		_near(model.x, ahead.x, 0.0001)
		_near(model.z, ahead.y, 0.0001)


func _near(actual: float, expected: float, tolerance: float, note := "") -> void:
	assert_true(absf(actual - expected) <= tolerance, "%f, not %f %s" % [actual, expected, note])
