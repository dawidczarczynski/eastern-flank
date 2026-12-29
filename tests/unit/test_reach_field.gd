extends TestCase
## ReachField (TASK-211): the reach mask of the ground shader against the navigation area.

const Fixtures := preload("res://tests/fixtures.gd")

static var _area: NavArea


func assert_almost_eq(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= tolerance, "%s: %s is not %s" % [message, actual, expected]
	)


func before_all() -> void:
	var grid := Fixtures.plains_grid(4)
	grid.set_terrain(Vector2i(1, 0), Terrain.Type.WATER)
	var state := Fixtures.battle(grid, 2, 1)
	var unit := state.add_unit(0, Fixtures.generic_tank(), Fixtures.at(Vector2i.ZERO))
	_area = Movement.reachable(state, unit, MovementRules.shipped().budget_of(2))


func after_all() -> void:
	_area = null


func _centre(k: int) -> Vector2:
	var cell := Vector2i(k % _area.rect.size.x, k / _area.rect.size.x)
	return ReachField.origin_m(_area) + (Vector2(cell) + Vector2(0.5, 0.5)) * _area.cell_size_m


func test_deep_inside_is_covered_and_outside_is_not() -> void:
	assert_almost_eq(ReachField.coverage(_area, Vector2(-60.0, 0.0)), 1.0, 1e-4)
	assert_almost_eq(ReachField.coverage(_area, Vector2(5000.0, 0.0)), 0.0, 1e-4)


func test_unreachable_water_stays_open() -> void:
	assert_almost_eq(ReachField.coverage(_area, Fixtures.at(Vector2i(1, 0))), 0.0, 1e-4)


func test_no_ground_beyond_a_cell_is_claimed() -> void:
	var size := _area.rect.size
	var claimed := 0
	for k in range(0, _area.dist.size(), 3):
		var p := _centre(k)
		if _area.dist[k] == NavArea.UNREACHED and ReachField.coverage(_area, p) >= ReachField.EDGE:
			claimed += 1
	assert_true(size.x > 10)
	assert_true(claimed <= _area.cells.size() / 100, "%d cells claimed" % claimed)


func test_the_image_is_zero_exactly_on_reached_cells() -> void:
	var image := ReachField.image(_area)
	assert_eq(image.get_size(), _area.rect.size)
	var wrong := 0
	for k in range(0, _area.dist.size(), 5):
		var reached := image.get_pixel(k % _area.rect.size.x, k / _area.rect.size.x).r < 0.5
		if reached != (_area.dist[k] != NavArea.UNREACHED):
			wrong += 1
	assert_eq(wrong, 0)


func test_the_bounds_hold_every_boundary_point() -> void:
	var bounds := ReachField.bounds_m(_area)
	assert_false(_area.boundary.is_empty())
	for loop in _area.boundary:
		for p in loop:
			assert_true(bounds.has_point(p))
	assert_eq(ReachField.bounds_m(NavArea.new()), Rect2())
