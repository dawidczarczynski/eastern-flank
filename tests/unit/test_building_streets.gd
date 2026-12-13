extends TestCase
## BuildingStreets (TASK-196b): the direction from a building to its nearest road.


func _roads(runs: Array) -> RoadGeometry:
	var roads := RoadGeometry.new()
	var sizes := PackedInt32Array()
	var points := PackedVector2Array()
	for run: PackedVector2Array in runs:
		sizes.append(run.size())
		points.append_array(run)
	roads.run_sizes = sizes
	roads.run_points = points
	return roads


func test_the_direction_points_to_the_nearest_road() -> void:
	var streets := (
		BuildingStreets
		. make(
			_roads(
				[
					PackedVector2Array([Vector2(-500, 0), Vector2(0, 0), Vector2(500, 0)]),
					PackedVector2Array([Vector2(100, -500), Vector2(100, 500)]),
				]
			)
		)
	)
	assert_true(streets.direction(Vector2(-30, 20)).is_equal_approx(Vector2(0, -1)), "north")
	assert_true(streets.direction(Vector2(-30, -20)).is_equal_approx(Vector2(0, 1)), "south")
	assert_true(streets.direction(Vector2(90, 30)).is_equal_approx(Vector2(1, 0)), "east road")
	assert_true(streets.direction(Vector2(130, 180)).is_equal_approx(Vector2(-1, 0)), "west")


func test_no_road_within_reach_gives_zero() -> void:
	var streets := BuildingStreets.make(
		_roads([PackedVector2Array([Vector2(0, 0), Vector2(1000, 0)])])
	)
	assert_eq(streets.direction(Vector2(10, BuildingStreets.REACH_M + 1.0)), Vector2.ZERO)
	assert_eq(streets.direction(Vector2(10, 0)), Vector2.ZERO, "on the road")
	assert_true(BuildingStreets.make(null).is_empty())
	assert_eq(BuildingStreets.make(null).direction(Vector2.ONE), Vector2.ZERO)
