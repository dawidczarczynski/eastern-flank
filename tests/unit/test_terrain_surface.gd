extends TestCase

const Fixtures := preload("res://tests/fixtures.gd")
const EPSILON := 1e-6


func _generate(map_seed: int) -> HexGrid:
	return Fixtures.mixed_map(map_seed)


func _near(actual: float, expected: float, message := "") -> void:
	assert_true(
		absf(actual - expected) < EPSILON, "expected %f, got %f. %s" % [expected, actual, message]
	)


func test_height_at_tile_center_equals_elevation() -> void:
	var grid := _generate(12345)
	var surface := TerrainSurface.new(grid)
	for c in grid.coords():
		var center := Hex.to_world(c, Hex.SIZE)
		_near(surface.height_at(center.x, center.z), grid.elevation(c), str(c))


func test_hand_made_grid_uses_tile_elevation() -> void:
	var grid := Fixtures.plains_grid(2)
	var surface := TerrainSurface.new(grid)
	assert_eq(surface.height_at(0.0, 0.0), 0.2)
	assert_eq(surface.ground_height(100.0, 100.0), TerrainSurface.WATER_SURFACE)


func test_water_tile_is_below_the_water_surface() -> void:
	var grid := Fixtures.plains_grid(2)
	var c := Vector2i(1, 0)
	grid.set_terrain(c, Terrain.Type.WATER)
	var surface := TerrainSurface.new(grid)
	var p := Hex.to_world(c, 1.0)
	assert_eq(surface.height_at(p.x, p.z), -0.3)
	assert_eq(surface.ground_height(p.x, p.z), TerrainSurface.WATER_SURFACE)


func _assert_hit_near(hit: Variant, expected: Vector3, tolerance: float) -> void:
	assert_true(hit is Vector3, "expected a hit, got %s" % [hit])
	if hit is Vector3:
		var p: Vector3 = hit
		assert_true(p.distance_to(expected) < tolerance, "expected %s, got %s" % [expected, p])


func test_raycast_straight_down_hits_the_ground() -> void:
	var surface := TerrainSurface.new(Fixtures.plains_grid(3))
	var hit: Variant = surface.raycast(Vector3(0.0, 10.0, 0.0), Vector3.DOWN)
	_assert_hit_near(hit, Vector3(0.0, 0.2, 0.0), 0.01)


func test_raycast_diagonal_hits_the_ground_at_the_right_x() -> void:
	var surface := TerrainSurface.new(Fixtures.plains_grid(3))
	var hit: Variant = surface.raycast(
		Vector3(-5.0, 5.2, 0.0), Vector3(1.0, -1.0, 0.0).normalized()
	)
	assert_true(hit is Vector3, "expected a hit")
	if hit is Vector3:
		var p: Vector3 = hit
		assert_true(absf(p.x) < 0.01, "x = %f" % p.x)
		assert_true(absf(p.y - 0.2) < 0.01, "y = %f" % p.y)


func test_raycast_hits_a_hill() -> void:
	var grid := _generate(6)
	grid.authored_elevation = true  # a continuous surface, as on the real maps
	var surface := TerrainSurface.new(grid)
	var top := grid.coords()[0]
	for c in grid.coords():
		if grid.elevation(c) > grid.elevation(top):
			top = c
	assert_true(grid.elevation(top) > 1.0, "expected a high tile, got %f" % grid.elevation(top))
	var center := Hex.to_world(top, Hex.SIZE)
	var straight: Variant = surface.raycast(center + Vector3.UP * 10.0, Vector3.DOWN)
	_assert_hit_on_surface(surface, straight)
	if straight is Vector3:
		var p: Vector3 = straight
		assert_true(absf(p.y - grid.elevation(top)) < 0.01, "y = %f" % p.y)
	var oblique: Variant = surface.raycast(
		center + Vector3(-6.0, 8.0, 5.0), Vector3(6.0, -8.0, -5.0)
	)
	_assert_hit_on_surface(surface, oblique)


func _assert_hit_on_surface(surface: TerrainSurface, hit: Variant) -> void:
	assert_true(hit is Vector3, "expected a hit")
	if hit is Vector3:
		var p: Vector3 = hit
		var ground := surface.ground_height(p.x, p.z)
		assert_true(absf(p.y - ground) < 0.01, "hit y %f, ground %f" % [p.y, ground])


func test_raycast_works_with_an_unnormalized_direction() -> void:
	var surface := TerrainSurface.new(Fixtures.plains_grid(3))
	var hit: Variant = surface.raycast(Vector3(-5.0, 5.2, 0.0), Vector3(3.0, -3.0, 0.0))
	_assert_hit_near(hit, Vector3(0.0, 0.2, 0.0), 0.01)


func test_raycast_up_or_horizontal_returns_null() -> void:
	var surface := TerrainSurface.new(Fixtures.plains_grid(3))
	assert_eq(surface.raycast(Vector3(0.0, 10.0, 0.0), Vector3.UP), null)
	assert_eq(surface.raycast(Vector3(0.0, 10.0, 0.0), Vector3.RIGHT), null)


func test_raycast_off_the_map_hits_the_water_surface() -> void:
	var surface := TerrainSurface.new(Fixtures.plains_grid(3))
	var hit: Variant = surface.raycast(Vector3(40.0, 10.0, 40.0), Vector3(0.3, -1.0, 0.2))
	assert_true(hit is Vector3, "expected a hit")
	if hit is Vector3:
		var p: Vector3 = hit
		assert_true(absf(p.y - TerrainSurface.WATER_SURFACE) < 0.01, "y = %f" % p.y)
		assert_true(p.x > 40.0 and p.z > 40.0, "hit %s" % p)


func test_raycast_from_below_the_start_height_starts_at_the_origin() -> void:
	var surface := TerrainSurface.new(Fixtures.plains_grid(3))
	var hit: Variant = surface.raycast(Vector3(0.0, 1.0, 0.0), Vector3.DOWN)
	_assert_hit_near(hit, Vector3(0.0, 0.2, 0.0), 0.01)


## prime() only fills the lazy per-tile cache (for worker threads): no height changes.
func test_prime_changes_no_height() -> void:
	var grid := _generate(4242)
	var plain := TerrainSurface.new(grid)
	var primed := TerrainSurface.new(grid)
	primed.prime()
	for c in grid.coords():
		var w := Hex.to_world(c, Hex.SIZE)
		assert_eq(primed.height_at(w.x + 0.2, w.z - 0.1), plain.height_at(w.x + 0.2, w.z - 0.1))


## prime() fills the shared neighbour offsets, so threads querying an authored-elevation surface
## afterwards only read.
func test_prime_fills_neighbour_offsets_and_threaded_queries_match() -> void:
	var grid := Fixtures.plains_grid(4)
	grid.authored_elevation = true
	var surface := TerrainSurface.new(grid)
	TerrainSurface._neighbour_offsets.clear()
	surface.prime()
	assert_eq(TerrainSurface._neighbour_offsets.size(), 6)
	var coords := grid.coords()
	var expected: Array[float] = []
	for c in coords:
		var w := Hex.to_world(c, Hex.SIZE)
		expected.append(surface.height_at(w.x + 0.3, w.z + 0.2))
	var results: Array[Array] = [[], [], [], []]
	var threads: Array[Thread] = []
	for i in 4:
		var t := Thread.new()
		t.start(
			func() -> void:
				for c in coords:
					var w := Hex.to_world(c, Hex.SIZE)
					results[i].append(surface.height_at(w.x + 0.3, w.z + 0.2))
		)
		threads.append(t)
	for t in threads:
		t.wait_to_finish()
	for r in results:
		assert_eq(r, expected)


## TASK-275q: `ground_height` over real water takes the height and the dryness from one pass (and
## the dry raster): bit for bit the surface height capped by the water surface and the water level,
## on and off the map; a map without water keeps its tile surface.
func test_ground_height_over_water_is_the_height_and_the_level() -> void:
	var grid := Fixtures.plains_grid(3)
	grid.authored_elevation = true
	for c in grid.coords():
		grid.set_elevation(c, 0.2 + 0.1 * Hex.to_world(c, 1.0).x)
	var plain := TerrainSurface.new(grid)
	var surface := TerrainSurface.new(grid)
	surface.water = Fixtures.lake_and_rivers_water(100.0)
	surface.prime()
	var slow := Fixtures.lake_and_rivers_water(100.0)
	slow._dry_dims = Vector2i.ZERO
	var wet := 0
	for j in 41:
		for i in 41:
			var x := -8.0 + i * 0.4 + 0.011
			var z := -8.0 + j * 0.4 + 0.017
			var on := grid.has_tile(Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE))
			var height := slow.height_at(x, z) if on else plain.base_height_at(x, z)
			var level := slow.water_level_at(x, z)
			var ground := maxf(height, TerrainSurface.WATER_SURFACE)
			ground = ground if is_nan(level) else maxf(ground, level)
			wet += 0 if is_nan(level) else 1
			assert_eq(surface.height_at(x, z), height, "height at %f, %f" % [x, z])
			assert_eq(surface.ground_height(x, z), ground, "ground at %f, %f" % [x, z])
			assert_eq(
				plain.ground_height(x, z),
				maxf(plain.height_at(x, z), TerrainSurface.WATER_SURFACE),
				"no water at %f, %f" % [x, z]
			)
	assert_true(wet > 20, "%d wet points" % wet)
