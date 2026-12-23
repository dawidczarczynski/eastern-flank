extends TestCase
## TacticalLineOfSight (TASK-207, ADR 0029 decision 4): line of sight as a ray between two metre
## points over TacticalMap ground and obstacle heights, smoke as circles. At hex centres it
## agrees with LineOfSight apart from the documented differences.

const Fixtures := preload("res://tests/fixtures.gd")
const SAMPLE_PATH := "res://tests/fixtures/maps/sample_map.tres"
const EYE := LineOfSight.EYE_HEIGHT_M
var no_smoke := PackedVector3Array()

var grid: HexGrid
var map: TacticalMap


## An all-plains map of radius 6 with every tile at 0 m.
func before_each() -> void:
	grid = Fixtures.plains_grid(6)
	for c in grid.coords():
		grid.set_elevation(c, 0.0)
	map = TacticalMap.from_grid(grid)


func _place(c: Vector2i, terrain: Terrain.Type, metres: float) -> void:
	grid.set_terrain(c, terrain)
	grid.set_elevation(c, metres / LineOfSight.ELEVATION_METRES)
	map = TacticalMap.from_grid(grid)


func _sees(a: Vector2i, b: Vector2i, smoke := PackedVector3Array()) -> bool:
	return TacticalLineOfSight.visible(map, map.hex_centre(a), map.hex_centre(b), EYE, EYE, smoke)


func test_open_plains_are_visible() -> void:
	assert_true(_sees(Vector2i(0, 0), Vector2i(4, 0)))
	assert_true(_sees(Vector2i(-3, 0), Vector2i(3, -3)))


func test_forest_and_buildings_between_block() -> void:
	_place(Vector2i(2, 0), Terrain.Type.FOREST, 0.0)
	assert_false(_sees(Vector2i(0, 0), Vector2i(4, 0)), "forest")
	_place(Vector2i(2, 0), Terrain.Type.URBAN, 0.0)
	assert_false(_sees(Vector2i(0, 0), Vector2i(4, 0)), "urban")


func test_obstacle_at_either_end_does_not_block() -> void:
	_place(Vector2i(0, 0), Terrain.Type.FOREST, 0.0)
	_place(Vector2i(4, 0), Terrain.Type.FOREST, 0.0)
	assert_true(_sees(Vector2i(0, 0), Vector2i(4, 0)))
	assert_true(_sees(Vector2i(4, 0), Vector2i(0, 0)))


func test_a_hill_between_blocks_and_a_high_eye_sees_over_forest() -> void:
	_place(Vector2i(2, 0), Terrain.Type.HILLS, 50.0)
	assert_false(_sees(Vector2i(0, 0), Vector2i(4, 0)), "hill")
	_place(Vector2i(2, 0), Terrain.Type.FOREST, 0.0)
	var a := map.hex_centre(Vector2i(0, 0))
	var b := map.hex_centre(Vector2i(4, 0))
	assert_false(TacticalLineOfSight.visible(map, a, b, EYE, EYE, no_smoke), "2 m eye")
	assert_true(TacticalLineOfSight.visible(map, a, b, 30.0, 30.0, no_smoke), "30 m eye")


func test_adjacent_points_always_see_each_other() -> void:
	_place(Vector2i(1, 0), Terrain.Type.HILLS, 500.0)
	assert_true(_sees(Vector2i(0, 0), Vector2i(1, 0)))


func test_forest_of_the_land_cover_raster_blocks_inside_a_plains_hex() -> void:
	# 25 m cells over the whole map, all open except a 50 m wide forest belt across x = 500 m.
	var cell_m := 25.0
	var columns := 160
	var origin_m := Vector2(-2000.0, -2000.0)
	var cells := PackedByteArray()
	cells.resize(columns * columns)
	cells.fill(LandCover.Kind.OPEN)
	for j in columns:
		for i in columns:
			var x := origin_m.x + i * cell_m
			if x >= 480.0 and x <= 520.0:
				cells[j * columns + i] = LandCover.Kind.FOREST
	var unit := TacticalSpace.DEFAULT_METRES_PER_UNIT
	var cover := LandCover.from_cells(cells, columns, columns, origin_m / unit, cell_m / unit)
	map = TacticalMap.from_grid(grid, cover)
	assert_eq(map.terrain_at(Vector2(500.0, 0.0)), Terrain.Type.PLAINS, "the hex is plains")
	var no := Vector2(0.0, 0.0)
	assert_false(TacticalLineOfSight.visible(map, no, Vector2(1000.0, 0.0), EYE, EYE, no_smoke))
	assert_true(TacticalLineOfSight.visible(map, no, Vector2(0.0, 1000.0), EYE, EYE, no_smoke))


func test_a_smoke_circle_across_the_ray_blocks() -> void:
	var a := Vector2(0.0, 0.0)
	var b := Vector2(1000.0, 0.0)
	var across := PackedVector3Array([Vector3(500.0, 40.0, 60.0)])
	var beside := PackedVector3Array([Vector3(500.0, 80.0, 60.0)])
	assert_false(TacticalLineOfSight.visible(map, a, b, EYE, EYE, across), "through")
	assert_true(TacticalLineOfSight.visible(map, a, b, EYE, EYE, beside), "beside")
	assert_true(TacticalLineOfSight.visible(map, a, b, 500.0, 500.0, beside), "high eye beside")
	assert_false(TacticalLineOfSight.visible(map, a, b, 500.0, 500.0, across), "smoke has no top")


func test_a_unit_inside_smoke_sees_and_is_seen() -> void:
	var a := Vector2(0.0, 0.0)
	var b := Vector2(1000.0, 0.0)
	var on_a := PackedVector3Array([Vector3(30.0, 0.0, 100.0)])
	var on_b := PackedVector3Array([Vector3(990.0, 0.0, 100.0)])
	assert_true(TacticalLineOfSight.visible(map, a, b, EYE, EYE, on_a))
	assert_true(TacticalLineOfSight.visible(map, a, b, EYE, EYE, on_b))
	assert_true(TacticalLineOfSight.visible(map, b, a, EYE, EYE, on_a))


## Swapping the ends (with their heights) never changes the answer, also where the ray runs along
## hex edges and float rounding picks the hex of a sample.
func test_sight_is_symmetric() -> void:
	_scatter_obstacles()
	var coords := grid.coords()
	for i in range(0, coords.size(), 3):  # every third source, for speed
		for j in coords.size():
			if i == j or Hex.distance(coords[i], coords[j]) > 5:
				continue
			var a := map.hex_centre(coords[i])
			var b := map.hex_centre(coords[j])
			assert_eq(
				TacticalLineOfSight.visible(map, a, b, 2.0, 5.0, no_smoke),
				TacticalLineOfSight.visible(map, b, a, 5.0, 2.0, no_smoke),
				"%s <-> %s" % [coords[i], coords[j]]
			)


## A 30 m eye looking down 1500 m at a 2 m target on flat ground: a 20 m wood in the hex next to
## the high end is below the sight line (at least 23 m there), the same wood next to the low end
## is above it (at most 11.3 m). Seen from the low end the answers are the same.
func test_a_sloped_ray_clears_a_wood_near_its_high_end_only() -> void:
	var high := Vector2i(0, 0)
	var low := Vector2i(6, 0)
	for near_high: bool in [true, false]:
		before_each()
		_place(Vector2i(1, 0) if near_high else Vector2i(5, 0), Terrain.Type.FOREST, 0.0)
		var a := map.hex_centre(high)
		var b := map.hex_centre(low)
		var label := "wood near the %s end" % ("high" if near_high else "low")
		assert_eq(
			TacticalLineOfSight.visible(map, a, b, 30.0, 2.0, no_smoke), near_high, label + ", down"
		)
		assert_eq(
			TacticalLineOfSight.visible(map, b, a, 2.0, 30.0, no_smoke), near_high, label + ", up"
		)
		assert_eq(
			TacticalLineOfSight.visible(map, a, b, 2.0, 30.0, no_smoke),
			not near_high,
			label + ", heights swapped"
		)


## A wood one 16 m raster cell wide blocks wherever it lies between the cleared ends: the samples
## are never further apart than a cell.
func test_a_one_cell_belt_never_slips_between_the_samples() -> void:
	var cell_m := 16.0
	var columns := 63
	var unit := TacticalSpace.DEFAULT_METRES_PER_UNIT
	for belt in range(10, 53):  # cells from 152 m to 840 m
		var cells := PackedByteArray()
		cells.resize(columns)
		cells.fill(LandCover.Kind.OPEN)
		cells[belt] = LandCover.Kind.FOREST
		# One row: points north and south of it read the same column.
		var cover := LandCover.from_cells(cells, columns, 1, Vector2.ZERO, cell_m / unit)
		map = TacticalMap.from_grid(grid, cover)
		assert_false(
			TacticalLineOfSight.visible(
				map, Vector2.ZERO, Vector2(1000.0, 0.0), EYE, EYE, no_smoke
			),
			"belt at %.0f m" % (belt * cell_m)
		)


## A ray along the edge of a smoke hex is tangent to its circle and passes, whichever hex pair,
## side and direction; a circle 5 cm bigger blocks it.
func test_a_ray_tangent_to_smoke_passes() -> void:
	var radius := float(OrderRules.definition(OrderRules.SMOKE).radius_m)
	# [step along a hex edge, the two hexes sharing that edge]
	var cases: Array[Array] = [
		[Vector2i(1, 1), Vector2i(1, 0), Vector2i(0, 1)],
		[Vector2i(1, -2), Vector2i(0, -1), Vector2i(1, -1)],
		[Vector2i(-2, 1), Vector2i(-1, 0), Vector2i(-1, 1)],
	]
	for c in grid.coords():
		for case in cases:
			var a := map.hex_centre(c)
			var b := map.hex_centre(c + case[0])
			for side: Vector2i in [case[1], case[2]]:
				var centre := map.hex_centre(c + side)
				var tangent := PackedVector3Array([Vector3(centre.x, centre.y, radius)])
				var bigger := PackedVector3Array([Vector3(centre.x, centre.y, radius + 0.05)])
				var label := "%s + %s, smoke %s" % [c, case[0], side]
				assert_true(TacticalLineOfSight.visible(map, a, b, EYE, EYE, tangent), label)
				assert_true(TacticalLineOfSight.visible(map, b, a, EYE, EYE, tangent), label)
				assert_false(TacticalLineOfSight.visible(map, a, b, EYE, EYE, bigger), label)
				assert_false(TacticalLineOfSight.visible(map, b, a, EYE, EYE, bigger), label)


## An end on the rim (within the 1 cm tolerance) is not inside the smoke, 5 cm deeper it is.
func test_an_end_on_the_rim_of_smoke_is_outside_it() -> void:
	var a := Vector2(0.0, 0.0)
	var b := Vector2(1000.0, 0.0)
	var on_rim := PackedVector3Array([Vector3(100.0, 0.0, 100.005)])
	var inside := PackedVector3Array([Vector3(100.0, 0.0, 100.05)])
	assert_false(TacticalLineOfSight.visible(map, a, b, EYE, EYE, on_rim))
	assert_false(TacticalLineOfSight.visible(map, b, a, EYE, EYE, on_rim))
	assert_true(TacticalLineOfSight.visible(map, a, b, EYE, EYE, inside))
	assert_true(TacticalLineOfSight.visible(map, b, a, EYE, EYE, inside))


## After prime() the metre surface is fixed: queries only read it (grid edits need a new map).
func test_prime_builds_the_metre_ground_ahead() -> void:
	var c := Vector2i(1, 0)
	map.prime()
	grid.set_elevation(c, 0.1)
	assert_eq(map.ground_m_at(map.hex_centre(c)), 0.0)


func test_smoke_hexes_become_circles() -> void:
	var smoke: Array[Dictionary] = [{"coord": Vector2i(2, 0), "owner": 0}]
	var circles := TacticalLineOfSight.smoke_circles(map, smoke)
	assert_eq(circles.size(), 1)
	var centre := map.hex_centre(Vector2i(2, 0))
	assert_true(Vector2(circles[0].x, circles[0].y).distance_to(centre) < 1e-3, "centre")
	assert_eq(circles[0].z, float(OrderRules.definition(OrderRules.SMOKE).radius_m))
	assert_false(_sees(Vector2i(0, 0), Vector2i(4, 0), circles))
	assert_true(_sees(Vector2i(0, 0), Vector2i(0, 4), circles))


## Ground in metres: HexGrid.elevation_m where known, else elevation x ELEVATION_METRES, blended
## between hex centres like TerrainSurface on authored maps.
func test_ground_metres_at_hex_centres() -> void:
	var mixed := Fixtures.mixed_map()
	var m := TacticalMap.from_grid(mixed)
	for c in mixed.coords():
		var g := m.ground_m_at(m.hex_centre(c))
		assert_true(absf(g - LineOfSight.ground_m(mixed, c)) < 1e-3, "ground %s" % c)
	var sample := load(SAMPLE_PATH) as ImportedMap
	var s := TacticalMap.from_imported(sample)
	for c in s.grid().coords():
		var g := s.ground_m_at(s.hex_centre(c))
		assert_true(absf(g - LineOfSight.ground_m(s.grid(), c)) < 1e-2, "sample ground %s" % c)


## Every pair of hex centres of the map within `max_hexes` whose first hex is every
## `source_step`-th of the grid's coords (to keep the test fast): [agreements, pairs, list of
## disagreeing pairs].
func _compare(tmap: TacticalMap, max_hexes: int, source_step := 3) -> Array:
	var g := tmap.grid()
	var coords := g.coords()
	var same := 0
	var total := 0
	var differ: Array[Array] = []
	for i in range(0, coords.size(), source_step):
		for j in coords.size():
			var a := coords[i]
			var b := coords[j]
			if i == j or Hex.distance(a, b) > max_hexes:
				continue
			total += 1
			var hex := LineOfSight.visible(g, a, b)
			var ray := TacticalLineOfSight.visible(
				tmap, tmap.hex_centre(a), tmap.hex_centre(b), EYE, EYE, no_smoke
			)
			if hex == ray:
				same += 1
			else:
				differ.append([a, b, hex, ray])
	return [same, total, differ]


## Whether the ray between the hex centres of a and b crosses a hex off Hex.line(a, b) that
## would block it by LineOfSight's own rule (ground + obstacle above the sight line there):
## the documented difference "the ray sees the real path, not the hex line".
func _crosses_an_off_line_blocker(tmap: TacticalMap, a: Vector2i, b: Vector2i) -> bool:
	var g := tmap.grid()
	# LineOfSight traces from the end with the lower (y, x).
	var line := Hex.line(a, b) if (a.y < b.y or (a.y == b.y and a.x < b.x)) else Hex.line(b, a)
	var pa := tmap.hex_centre(a)
	var pb := tmap.hex_centre(b)
	var start := LineOfSight.ground_m(g, a) + EYE
	var end := LineOfSight.ground_m(g, b) + EYE
	# Every 4 m, and the ray's own samples (a corner clip can be shorter than that).
	var ts := PackedFloat64Array()
	for steps in [
		ceili(pa.distance_to(pb) / 4.0),
		ceili(pa.distance_to(pb) / TacticalLineOfSight.SAMPLE_STEP_M)
	]:
		for k in range(1, steps):
			ts.append(float(k) / steps)
	# A point within 0.5 m of a hex counts as in it: the ray can pass exactly through a hex
	# corner, where the cover raster and hex_at may round to different hexes.
	var nudges: Array[Vector2] = [
		Vector2.ZERO, Vector2(0.5, 0.0), Vector2(-0.5, 0.0), Vector2(0.0, 0.5), Vector2(0.0, -0.5)
	]
	for t in ts:
		for nudge in nudges:
			var c := tmap.hex_at(pa.lerp(pb, t) + nudge)
			if line.has(c) or not g.has_tile(c):
				continue
			if LineOfSight.ground_m(g, c) + LineOfSight.obstacle_m(g, c) > lerpf(start, end, t):
				return true
	return false


## Whether a and b lie on one of the six directions between the hex axes ((1, 1), (1, -2), ...:
## two of the cube differences equal): the straight line runs along hex edges there and Hex.line
## breaks the tie to one side, so a blocking hex on the hex line may only be touched by the ray.
func _edge_tie(a: Vector2i, b: Vector2i) -> bool:
	var dq := b.x - a.x
	var dr := b.y - a.y
	var ds := -dq - dr
	return dq == dr or dr == ds or dq == ds


## Flat ground with ~20 % forest and town hexes (seeded).
func _scatter_obstacles() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for c in grid.coords():
		var roll := rng.randi_range(0, 9)
		if roll == 0:
			grid.set_terrain(c, Terrain.Type.FOREST)
		elif roll == 1:
			grid.set_terrain(c, Terrain.Type.URBAN)
	map = TacticalMap.from_grid(grid)


## Flat ground with forests and towns: the sight line is level, so the ray and the hex line
## differ only where the ray passes through a blocking hex beside the hex line (blocked by the
## ray only) or runs along hex edges (Hex.line tie; blocked by the hex rule only).
func test_flat_map_agrees_with_line_of_sight_except_documented_cases() -> void:
	_scatter_obstacles()
	var result := _compare(map, 5)
	for d: Array in result[2]:
		var off_line: bool = d[2] and _crosses_an_off_line_blocker(map, d[0], d[1])
		assert_true(off_line or _edge_tie(d[0], d[1]), "%s -> %s: hex %s, ray %s" % d)
	assert_true(result[0] * 100 >= result[1] * 95, "agreement %d / %d" % [result[0], result[1]])


## Fixtures.mixed_map (flat tiles with 200 m - 1 km steps between them) and the imported sample
## map (blended real heights, 16 m land cover): at hex centres the ray agrees with LineOfSight on
## most pairs. On flat-per-tile ground the ray sees past the hex rule only on edge ties; it is
## blocked more often (beside the hex line, and inside a line hex where the sight height is lower
## than at the hex's one sample).
func test_fixture_maps_mostly_agree_with_line_of_sight() -> void:
	var cases: Array[TacticalMap] = [
		TacticalMap.from_grid(Fixtures.mixed_map()),
		TacticalMap.from_imported(load(SAMPLE_PATH) as ImportedMap),
	]
	for tmap in cases:
		var result := _compare(tmap, 4)
		for d: Array in result[2]:
			if not tmap.grid().authored_elevation:
				assert_true(d[2] or _edge_tie(d[0], d[1]), "%s -> %s: hex %s, ray %s" % d)
		assert_true(result[0] * 10 >= result[1] * 9, "agreement %d / %d" % [result[0], result[1]])
