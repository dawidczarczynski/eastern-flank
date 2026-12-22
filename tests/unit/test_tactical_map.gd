extends TestCase
## TacticalMap (TASK-205, ADR 0029): the battle map queried at any metre point. Built beside
## HexGrid; at hex centres it agrees with HexGrid / TerrainSurface / LandCover.

const Fixtures := preload("res://tests/fixtures.gd")
const SAMPLE_PATH := "res://tests/fixtures/maps/sample_map.tres"
const EPSILON := 1e-4
## Points well outside every test map.
const OFF_MAP: Array[Vector2] = [
	Vector2(-1.0e6, 0.0),
	Vector2(0.0, -1.0e6),
	Vector2(1.0e6, 1.0e6),
	Vector2(-50000.0, 50000.0),
]


func _near(actual: float, expected: float, message := "", epsilon := EPSILON) -> void:
	assert_true(absf(actual - expected) <= epsilon, "%s: %f != %f" % [message, actual, expected])


func _sample() -> ImportedMap:
	return load(SAMPLE_PATH) as ImportedMap


func _world(map: TacticalMap, p: Vector2) -> Vector2:
	return p / map.metres_per_unit


func test_from_grid_uses_the_default_scale() -> void:
	var map := TacticalMap.from_grid(Fixtures.mixed_map())
	_near(map.metres_per_unit, TacticalSpace.DEFAULT_METRES_PER_UNIT, "metres per unit")


func test_hex_centre_and_hex_at_agree() -> void:
	var grid := Fixtures.mixed_map()
	var map := TacticalMap.from_grid(grid)
	for c in grid.coords():
		var p := map.hex_centre(c)
		var w := Hex.to_world(c, Hex.SIZE)
		_near(p.x, w.x * map.metres_per_unit, "centre x %s" % c, 1e-2)
		_near(p.y, w.z * map.metres_per_unit, "centre y %s" % c, 1e-2)
		assert_eq(map.hex_at(p), c, "hex at centre of %s" % c)
		assert_true(map.in_bounds(p), "centre of %s in bounds" % c)


func test_mixed_map_agrees_at_hex_centres() -> void:
	var grid := Fixtures.mixed_map()
	var map := TacticalMap.from_grid(grid)
	var surface := TerrainSurface.new(grid)
	for c in grid.coords():
		var p := map.hex_centre(c)
		var w := Hex.to_world(c, Hex.SIZE)
		var t := grid.get_terrain(c)
		assert_eq(map.terrain_at(p), t, "terrain %s" % c)
		assert_eq(map.move_cost_at(p), grid.move_cost(c), "move cost %s" % c)
		assert_eq(map.passable_at(p), grid.move_cost(c) != Terrain.IMPASSABLE, "passable %s" % c)
		_near(map.height_at(p), surface.height_at(w.x, w.z), "height %s" % c)
		assert_eq(map.cover_at(p), LandCover.kind_of_terrain(t), "fallback cover %s" % c)
		assert_false(map.road_at(p), "no roads on %s" % c)
		assert_false(map.river_at(p), "no rivers on %s" % c)


func test_terrain_is_the_containing_hex_off_centre() -> void:
	var grid := Fixtures.mixed_map()
	var map := TacticalMap.from_grid(grid)
	var c := Vector2i(3, 2)
	var centre := map.hex_centre(c)
	# 100 m from the centre stays inside the 125 m inradius of a 250 m hex.
	for k in 6:
		var a := TAU * k / 6.0
		var p := centre + Vector2(cos(a), sin(a)) * 100.0
		assert_eq(map.hex_at(p), c, "hex at offset %d" % k)
		assert_eq(map.terrain_at(p), grid.get_terrain(c), "terrain at offset %d" % k)


func test_bounds_and_size_cover_every_hex() -> void:
	var grid := Fixtures.mixed_map(1, 12, 10)
	var map := TacticalMap.from_grid(grid)
	var m := map.metres_per_unit
	# Pointy-top: columns sqrt(3) apart, rows 1.5 apart (world units), odd rows shifted half a
	# column: 12.5 columns wide, 9 * 1.5 + 2 tall.
	_near(map.size_m.x, 12.5 * Hex.SQRT3 * m, "width", 1e-2)
	_near(map.size_m.y, (9 * 1.5 + 2.0) * m, "height", 1e-2)
	assert_eq(map.bounds_m.size, map.size_m, "size of the bounds")
	for c in grid.coords():
		assert_true(map.bounds_m.has_point(map.hex_centre(c)), "bounds hold %s" % c)


func test_imported_map_agrees_at_hex_centres() -> void:
	var imported := _sample()
	var grid := imported.to_grid()
	var cover := LandCover.from_imported(imported)
	var map := TacticalMap.from_imported(imported)
	var surface := TerrainSurface.new(grid)
	_near(map.metres_per_unit, imported.metres_per_world_unit(), "scale of the map")
	var roads := 0
	var rivers := 0
	for c in grid.coords():
		var p := map.hex_centre(c)
		var w := Hex.to_world(c, Hex.SIZE)
		assert_eq(map.terrain_at(p), grid.get_terrain(c), "terrain %s" % c)
		assert_eq(map.move_cost_at(p), grid.move_cost(c), "move cost %s" % c)
		_near(map.height_at(p), surface.height_at(w.x, w.z), "height %s" % c)
		_near(map.height_at(p), grid.elevation(c), "authored height at centre %s" % c)
		assert_eq(map.cover_at(p), cover.class_at(w.x, w.z), "raster cover %s" % c)
		assert_eq(map.road_at(p), grid.road_links(c) != 0, "road at centre %s" % c)
		assert_eq(map.river_at(p), grid.is_river(c), "river at centre %s" % c)
		roads += 1 if grid.road_links(c) != 0 else 0
		rivers += 1 if grid.is_river(c) else 0
	assert_true(roads > 0 and rivers > 0, "the sample map has roads and rivers")


func test_cover_follows_the_16_m_raster_inside_a_hex() -> void:
	var imported := _sample()
	var cover := LandCover.from_imported(imported)
	var map := TacticalMap.from_imported(imported)
	assert_true(cover.has_raster(), "sample map has a raster")
	var origin := map.hex_centre(Vector2i(2, 1))
	for i in range(-6, 7):
		for j in range(-6, 7):
			var p := origin + Vector2(i, j) * 8.0
			var w := _world(map, p)
			assert_eq(map.cover_at(p), cover.class_at(w.x, w.y), "cover at %s" % p)


func _link_dirs(mask: int) -> Array[int]:
	var dirs: Array[int] = []
	for d in 6:
		if mask & (1 << d) != 0:
			dirs.append(d)
	return dirs


## Point `along` (0..1) of the strip from the centre of `c` to the midpoint of its edge towards
## direction `d`, moved `side` metres to its left.
func _strip_point(map: TacticalMap, c: Vector2i, d: int, along: float, side: float) -> Vector2:
	var a := map.hex_centre(c)
	var b := (a + map.hex_centre(c + Hex.DIRECTIONS[d])) * 0.5
	var dir := (b - a).normalized()
	return a.lerp(b, along) + Vector2(dir.y, -dir.x) * side


func test_road_strips_have_the_data_width() -> void:
	var imported := _sample()
	var grid := imported.to_grid()
	var map := TacticalMap.from_imported(imported)
	var half := Terrain.features().road_half_width_m
	_near(half, 6.0, "road half width from features.tres")
	var checked := 0
	for c in grid.coords():
		for d in _link_dirs(grid.road_links(c)):
			for side in [half - 0.5, -(half - 0.5)]:
				var p := _strip_point(map, c, d, 0.5, side)
				assert_true(
					map.road_at(p), "road inside the strip %s dir %d side %f" % [c, d, side]
				)
			for side in [half + 0.5, -(half + 0.5)]:
				var p := _strip_point(map, c, d, 0.5, side)
				assert_false(map.road_at(p), "road outside the strip %s dir %d" % [c, d])
			# Near the edge midpoint, a point just across the edge in the neighbour is road too.
			if not grid.has_tile(c + Hex.DIRECTIONS[d]):
				checked += 1
				continue
			assert_true(map.road_at(_strip_point(map, c, d, 1.02, 0.0)), "across the edge %s" % c)
			checked += 1
	assert_true(checked > 0, "road links checked")


func test_river_strips_have_the_river_width() -> void:
	var imported := _sample()
	var grid := imported.to_grid()
	var map := TacticalMap.from_imported(imported)
	var checked := 0
	for c in grid.coords():
		var half := grid.river_width_m(c) * 0.5
		for d in _link_dirs(grid.river_links(c)):
			for side in [half - 0.5, -(half - 0.5)]:
				assert_true(map.river_at(_strip_point(map, c, d, 0.5, side)), "river in %s" % c)
			for side in [half + 0.5, -(half + 0.5)]:
				assert_false(map.river_at(_strip_point(map, c, d, 0.5, side)), "river out %s" % c)
			checked += 1
	assert_true(checked > 0, "river links checked")


func test_strip_with_a_hand_made_link() -> void:
	var grid := Fixtures.mixed_map()
	var a := Vector2i(3, 2)
	var b := a + Hex.DIRECTIONS[0]
	grid.set_road_links(a, 1 << 0)
	grid.set_road_links(b, 1 << 3)
	var map := TacticalMap.from_grid(grid)
	assert_true(map.road_at(map.hex_centre(a)), "road at a")
	assert_true(map.road_at(map.hex_centre(b)), "road at b")
	assert_true(map.road_at((map.hex_centre(a) + map.hex_centre(b)) * 0.5), "road at the edge")
	assert_false(map.road_at(_strip_point(map, a, 2, 0.5, 0.0)), "no road towards direction 2")
	# link_strips (TASK-206): one strip per link bit, centre to edge midpoint, road half width.
	var strips := map.link_strips(true)
	assert_eq(strips.size(), 2, "two link bits")
	var mid := (map.hex_centre(a) + map.hex_centre(b)) * 0.5
	assert_eq(strips[0][0], map.hex_centre(a), "strip of a starts at its centre")
	assert_true((strips[0][1] as Vector2).distance_to(mid) < 1e-3, "and ends at the edge")
	assert_eq(strips[0][2], Terrain.features().road_half_width_m, "road half width")
	assert_true(map.link_strips(false).is_empty(), "no rivers")


func test_every_query_is_defined_off_the_map() -> void:
	var maps: Array[TacticalMap] = [
		TacticalMap.from_grid(Fixtures.mixed_map()), TacticalMap.from_imported(_sample())
	]
	for map in maps:
		for p in OFF_MAP:
			assert_false(map.in_bounds(p), "out of bounds %s" % p)
			assert_eq(map.terrain_at(p), Terrain.Type.WATER, "terrain off map %s" % p)
			assert_eq(map.move_cost_at(p), Terrain.IMPASSABLE, "cost off map %s" % p)
			assert_false(map.passable_at(p), "impassable off map %s" % p)
			_near(map.height_at(p), 0.0, "height off map %s" % p)
			assert_eq(map.cover_at(p), LandCover.Kind.WATER, "cover off map %s" % p)
			assert_false(map.road_at(p), "no road off map %s" % p)
			assert_false(map.river_at(p), "no river off map %s" % p)


func test_empty_grid_is_all_off_map() -> void:
	var map := TacticalMap.from_grid(HexGrid.new())
	assert_eq(map.size_m, Vector2.ZERO, "no size")
	assert_false(map.in_bounds(Vector2.ZERO), "origin out")
	assert_eq(map.move_cost_at(Vector2.ZERO), Terrain.IMPASSABLE, "impassable")
