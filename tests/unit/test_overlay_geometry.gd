extends TestCase

const Fixtures := preload("res://tests/fixtures.gd")
const TOL := 0.001


func test_circle_ring_lies_between_its_radii() -> void:
	var c := Vector2(0.5, 1.0)
	var points := OverlayGeometry.circle_ring(c, 0.86, 0.92, 30)
	assert_eq(points.size(), 180)
	for p in points:
		var r := p.distance_to(c)
		assert_true(absf(r - 0.86) < TOL or absf(r - 0.92) < TOL, "radius %f" % r)


func test_drape_puts_points_on_the_surface_plus_lift() -> void:
	var surface := TerrainSurface.new(Fixtures.plains_grid(2))
	var flat := OverlayGeometry.circle_ring(Vector2.ZERO, 0.4, 0.9, 12)
	var draped := OverlayGeometry.drape(flat, surface, 0.03)
	assert_eq(draped.size(), flat.size())
	for v in draped:
		assert_true(absf(v.y - 0.23) < TOL, "y %f" % v.y)


func test_drape_with_uses_the_given_height_function() -> void:
	var flat := PackedVector2Array([Vector2(1, 2), Vector2(-3, 0.5)])
	var draped := OverlayGeometry.drape_with(
		flat, func(x: float, z: float) -> float: return x + z, 0.05
	)
	assert_eq(draped.size(), 2)
	assert_true(draped[0].distance_to(Vector3(1, 3.05, 2)) < TOL, "got %s" % draped[0])
	assert_true(draped[1].distance_to(Vector3(-3, -2.45, 0.5)) < TOL, "got %s" % draped[1])


## The road ribbons of a town cut have millions of points: drape_threaded splits them into blocks on
## worker threads and gives exactly what drape_with gives, in order (a partial last block too).
func test_drape_threaded_equals_drape_with() -> void:
	var flat := PackedVector2Array()
	for i in OverlayGeometry.DRAPE_BLOCK * 2 + 37:
		flat.append(Vector2(i * 0.37, sin(i * 0.11) * 20.0))
	var height := func(x: float, z: float) -> float: return sin(x) * 3.0 + z * 0.25
	var expected := OverlayGeometry.drape_with(flat, height, 0.05)
	assert_eq(OverlayGeometry.drape_threaded(flat, height, 0.05), expected)
	assert_eq(OverlayGeometry.drape_threaded(PackedVector2Array(), height, 0.05).size(), 0)
