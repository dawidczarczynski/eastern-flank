extends TestCase
## TASK-204: RingSurface continues an authored map's surface past its edge (no raised step of
## border hexes), BackdropHeights' `true` noise is 0 at the border, BackdropMesh's ring raster and
## sectors, BackdropTypes keeps the border-tile fallback beyond the raster.

const Fixtures := preload("res://tests/fixtures.gd")


func assert_almost_eq(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= tolerance,
		"%s: %f, expected %f (± %f)" % [message, actual, expected, tolerance]
	)


## Radius-3 authored map tilted east-west, its off-map tiles from a DEM that keeps the tilt.
static func _tilted() -> HexGrid:
	var grid := Fixtures.plains_grid(3)
	grid.authored_elevation = true
	for c in grid.coords():
		grid.set_elevation(c, 1.0 + 0.1 * Hex.to_world(c, 1.0).x)
	return grid


static func _dem(grid: HexGrid) -> Dictionary:
	var virtual := RingSurface.edge_clamp(grid, Rect2(-8.0, -8.0, 16.0, 16.0))
	for c: Vector2i in virtual:
		virtual[c] = 1.0 + 0.1 * Hex.to_world(c, 1.0).x
	return virtual


func test_corner_weights_sum_to_one_and_reproduce_centres() -> void:
	for p: Vector2 in [Vector2(0.1, 0.2), Vector2(3.7, -2.2), Vector2(-5.5, 4.1)]:
		var corners := RingSurface.corners(p.x, p.y)
		var total := float(corners[3]) + float(corners[4]) + float(corners[5])
		assert_almost_eq(total, 1.0, 1e-6, "weights at %s" % p)
		# The weighted centres give the point back (linear barycentric).
		var back := Vector2.ZERO
		for k in 3:
			var w := Hex.to_world(corners[k], 1.0)
			back += Vector2(w.x, w.z) * float(corners[k + 3])
		assert_true(back.distance_to(p) < 1e-4, "point %s back %s" % [p, back])


func test_edge_clamp_copies_the_nearest_map_tile() -> void:
	var grid := _tilted()
	var virtual := RingSurface.edge_clamp(grid, Rect2(-6.0, -6.0, 12.0, 12.0))
	assert_false(virtual.is_empty())
	for c: Vector2i in virtual:
		assert_false(grid.has_tile(c), "only off-map tiles")
		assert_almost_eq(
			virtual[c], grid.elevation(RingSurface.nearest_tile(grid, c)), 1e-6, "tile %s" % c
		)


func test_interior_is_the_maps_own_surface() -> void:
	var grid := _tilted()
	var ring := RingSurface.new(grid, _dem(grid))
	var own := TerrainSurface.new(grid)
	for c: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 1)]:
		var w := Hex.to_world(c, 1.0)
		for offset: Vector2 in [Vector2.ZERO, Vector2(0.3, 0.2), Vector2(-0.4, 0.1)]:
			var p := Vector2(w.x, w.z) + offset
			assert_eq(ring.height_at(p.x, p.y), own.height_at(p.x, p.y), "interior %s" % p)


func test_no_step_at_the_map_edge() -> void:
	var grid := _tilted()
	var ring := RingSurface.new(grid, _dem(grid))
	var own := TerrainSurface.new(grid)
	# The east edge of tile (3, 0) (a border tile): the old surface drops to 0 there.
	var w := Hex.to_world(Vector2i(3, 0), 1.0)
	var edge := w.x + Hex.SQRT3 * 0.5
	var inside := ring.height_at(edge - 0.01, w.z)
	var outside := ring.height_at(edge + 0.01, w.z)
	assert_true(absf(inside - outside) < 0.01, "step %.3f" % (inside - outside))
	assert_true(absf(own.height_at(edge - 0.01, w.z) - own.height_at(edge + 0.01, w.z)) > 1.0)
	# Off the map: the DEM field (here the tilt) instead of 0.
	assert_almost_eq(ring.height_at(edge + 2.0, w.z), 1.0 + 0.1 * (edge + 2.0), 1e-3)


func test_surface_is_continuous_along_the_whole_border() -> void:
	var grid := _tilted()
	var ring := RingSurface.new(grid, _dem(grid))
	var worst := 0.0
	for k in 720:
		var angle := TAU * k / 720.0
		# Walk outwards and compare neighbouring samples: no jump anywhere.
		var prev := NAN
		for step in 60:
			var r := 4.0 + step * 0.05
			var h := ring.height_at(cos(angle) * r, sin(angle) * r)
			if not is_nan(prev):
				worst = maxf(worst, absf(h - prev))
			prev = h
	assert_true(worst < 0.02, "largest jump %.4f per 0.05" % worst)


func test_is_real_only_with_real_corners() -> void:
	var grid := _tilted()
	var dem := _dem(grid)
	var real := {}
	for c: Vector2i in dem:
		if Hex.to_world(c, 1.0).x > 0.0:
			real[c] = true
	var ring := RingSurface.new(grid, dem, real)
	assert_true(ring.is_real(0.0, 0.0), "map interior")
	assert_true(ring.is_real(7.5, 0.0), "east: real DEM")
	assert_false(ring.is_real(-7.5, 0.0), "west: edge clamp")


func test_true_noise_is_zero_at_the_border_and_small_within_five_units() -> void:
	var worst := 0.0
	for k in 400:
		var x := -30.0 + k * 0.37
		var z := 11.0 - k * 0.21
		assert_eq(BackdropHeights.true_noise(0.0, x, z), 0.0)
		assert_eq(BackdropHeights.true_noise(BackdropHeights.TRUE_NOISE_FROM, x, z), 0.0)
		worst = maxf(worst, absf(BackdropHeights.true_noise(5.0, x, z)))
	assert_true(worst <= 0.3, "noise within 5 units %.3f" % worst)


## A small BackdropMesh with a ring height function: the border keeps the border heights, every
## other ring vertex the function's value, mesh_height_at follows the drawn triangles.
func test_ring_raster_and_sectors() -> void:
	var rect := Rect2(0.0, 0.0, 4.0, 3.0)
	var border := func(i: int, j: int) -> float: return 0.5 + 0.01 * i + 0.02 * j
	var ring := func(x: float, z: float, _d: float) -> float: return 0.25 * x - 0.1 * z
	var mesh := BackdropMesh.new(rect, Vector2i(16, 12), border, 2.0, 1.0, ring)
	assert_almost_eq(mesh.mesh_height_at(-1.5, 1.0), 0.25 * -1.5 - 0.1, 1e-5, "ring vertex")
	assert_almost_eq(mesh.mesh_height_at(-1.25, 1.25), 0.25 * -1.25 - 0.125, 1e-5, "in a cell")
	assert_almost_eq(mesh.mesh_height_at(0.0, 1.0), 0.5 + 0.02 * 4, 1e-5, "border vertex")
	var rects := mesh.sector_rects()
	assert_eq(rects.size(), 8)
	var area := 0.0
	for r in rects:
		area += r.get_area()
	assert_almost_eq(area, mesh.outer_rect().get_area() - rect.get_area(), 1e-3)
	var vertex := func(
		_x: float, _z: float, _h: float, _n: float, _d: float, _a: int, _b: int
	) -> PackedFloat32Array:
		var v := PackedFloat32Array()
		v.resize(TerrainSplat.LAYER_COUNT + 2)
		v[0] = 1.0
		return v
	var add := func(m: ArrayMesh, arrays: Array, _w: PackedFloat32Array) -> void:
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var whole := mesh.build_mesh(vertex, add)
	var parts := mesh.build_sector_meshes(vertex, add)
	assert_eq(parts.size(), 8)
	var triangles := 0
	for part in parts:
		triangles += (part.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
		var box := part.get_aabb()
		assert_true(box.size.x < mesh.outer_rect().size.x or box.size.z < mesh.outer_rect().size.y)
	assert_eq(triangles, (whole.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size())


## Beyond the land-cover raster the ring copies the border tiles exactly as before TASK-204.
func test_types_fall_back_to_the_border_copy_beyond_the_raster() -> void:
	var grid := Fixtures.plains_grid(2)
	grid.set_terrain(Vector2i(2, 0), Terrain.Type.FOREST)
	var cells := PackedByteArray()
	cells.resize(4)
	cells.fill(LandCover.Kind.FOREST)
	var look := CoverLook.make(LandCover.from_cells(cells, 2, 2, Vector2(-0.5, -0.5), 1.0))
	var types := BackdropTypes.new(grid, 1.0, Vector2(-6.0, -6.0), Vector2(0.25, 0.25), look)
	var continuous := BackdropTypes.new(grid, 1.0, Vector2(-6.0, -6.0), Vector2(0.25, 0.25), look)
	continuous.continuous = true
	assert_eq(types.shares_at(-9.0, 0.0, 0, 12), types.border_shares(0, 12), "outside: border")
	assert_eq(types.shares_at(0.2, 0.2, 0, 12), {Terrain.Type.FOREST: 1.0}, "inside: raster")
	# The fade of the balanced ring is unchanged; the continuous one keeps the map's look.
	var faded := types.backdrop_vertex(-9.0, 0.0, 0.4, 1.0, 0.5, 0, 12)
	var layers := TerrainSplat.LAYER_COUNT
	var t := TerrainNoise.smooth(0.0, MapView.BACKDROP_FADE, 0.5)
	assert_almost_eq(faded[layers], lerpf(MapView.OFF_MAP_VALUE, MapView.BACKDROP_VALUE, t), 1e-6)
	var kept := continuous.backdrop_vertex(-9.0, 0.0, 0.4, 1.0, 0.5, 0, 12)
	assert_eq(kept[layers], MapView.TRUE_BACKDROP_VALUE)
	assert_eq(kept[layers + 1], MapView.TRUE_BACKDROP_SATURATION)
