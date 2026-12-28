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
	var types := BackdropTypes.new(
		TacticalMap.from_grid(grid), Vector2(-6.0, -6.0), Vector2(0.25, 0.25), look
	)
	assert_eq(types.shares_at(-9.0, 0.0, 0, 12), types.border_shares(0, 12), "outside: border")
	assert_eq(types.shares_at(0.2, 0.2, 0, 12), {Terrain.Type.FOREST: 1.0}, "inside: raster")
	# The ring keeps the map's look.
	var layers := TerrainSplat.LAYER_COUNT
	var kept := types.backdrop_vertex(-9.0, 0.0, 0.4, 1.0, 0.5, 0, 12)
	assert_eq(kept[layers], MapView.TRUE_BACKDROP_VALUE)
	assert_eq(kept[layers + 1], MapView.TRUE_BACKDROP_SATURATION)


## TASK-275q: over real water the ring's own hex is found once per query, interior tiles skip
## the corner weights and the DEM field is read without the `corners` Array; every value stays bit
## for bit what the code before (copied below, `_old_*`, on `corners`) gives, at interior, border
## and off-map points and at tile centres.
func test_ring_over_water_keeps_every_value() -> void:
	var grid := _tilted()
	var ring := RingSurface.new(grid, _dem(grid))
	ring.water = Fixtures.lake_and_rivers_water(100.0)
	ring.prime()
	var slow := Fixtures.lake_and_rivers_water(100.0)
	slow._dry_dims = Vector2i.ZERO
	var own := TerrainSurface.new(grid)
	var kinds := {"interior": 0, "border": 0, "off": 0}
	var pts := PackedVector2Array()
	for j in 61:
		for i in 61:
			pts.append(Vector2(-9.0 + i * 0.3 + 0.013, -9.0 + j * 0.3 + 0.007))
	for c in RingSurface.off_map_tiles(grid, Rect2(-8.0, -8.0, 16.0, 16.0)) + grid.coords():
		var w := Hex.to_world(c, Hex.SIZE)
		pts.append(Vector2(w.x, w.z))
	for p in pts:
		var x := p.x
		var z := p.y
		var c := Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE)
		var on := grid.has_tile(c)
		kinds["off" if not on else ("border" if ring._border.has(c) else "interior")] += 1
		var base := _old_base(ring, own, x, z)
		var height := _old_blend(ring, x, z, slow.height_at(x, z)) if on else base
		var drawn := _old_blend(ring, x, z, slow.drawn_height_at(x, z, 0.05)) if on else base
		var level := slow.water_level_at(x, z)
		var ground := maxf(height, TerrainSurface.WATER_SURFACE)
		ground = ground if is_nan(level) else maxf(ground, level)
		var at := "(%f, %f)" % [x, z]
		assert_eq(ring.dem_height(x, z), _old_dem(ring, x, z), "dem " + at)
		assert_eq(ring.edge_ramp(x, z), _old_ramp(ring, x, z), "ramp " + at)
		assert_eq(ring.base_height_at(x, z), base, "base " + at)
		assert_eq(ring.height_at(x, z), height, "height " + at)
		assert_eq(ring.drawn_height_at(x, z, 0.05), drawn, "drawn " + at)
		assert_eq(ring.ground_height(x, z), ground, "ground " + at)
	for k: String in kinds:
		assert_true(kinds[k] > 100, "%s points: %d" % [k, kinds[k]])


## The ring's `ground_height` read from several threads after `prime()` gives the main thread's
## values.
func test_ring_ground_height_is_the_same_on_threads() -> void:
	var grid := _tilted()
	var ring := RingSurface.new(grid, _dem(grid))
	ring.water = Fixtures.lake_and_rivers_water(100.0)
	ring.prime()
	var pts := PackedVector2Array()
	for j in 40:
		for i in 40:
			pts.append(Vector2(-9.0 + i * 0.45 + 0.011, -9.0 + j * 0.45 + 0.005))
	var expected := PackedFloat64Array()
	for p in pts:
		expected.append(ring.ground_height(p.x, p.y))
	var results: Array[PackedFloat64Array] = [
		PackedFloat64Array(), PackedFloat64Array(), PackedFloat64Array()
	]
	var threads: Array[Thread] = []
	for i in results.size():
		var thread := Thread.new()
		thread.start(
			func() -> void:
				var out := PackedFloat64Array()
				for p in pts:
					out.append(ring.ground_height(p.x, p.y))
				results[i] = out
		)
		threads.append(thread)
	for thread in threads:
		thread.wait_to_finish()
	for r in results:
		assert_eq(r, expected)


# The ring's queries before TASK-275q (git 1b02caa), on `corners`, as references.


static func _old_tile(ring: RingSurface, c: Vector2i) -> float:
	if ring._virtual.has(c):
		return ring._virtual[c]
	if not ring._grid.has_tile(c):
		return 0.0
	if ring._vertical.x != 0.0 and ring._grid.has_elevation_m(c):
		return ring._grid.elevation_m(c) * ring._vertical.x + ring._vertical.y
	return ring._grid.elevation(c)


static func _old_dem(ring: RingSurface, x: float, z: float) -> float:
	var corners := RingSurface.corners(x, z)
	var total := 0.0
	for k in 3:
		total += _old_tile(ring, corners[k]) * float(corners[k + 3])
	return total


static func _old_ramp(ring: RingSurface, x: float, z: float) -> float:
	var own := Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE)
	if not ring._grid.has_tile(own):
		return 1.0
	if not ring._border.has(own):
		return 0.0
	var corners := RingSurface.corners(x, z)
	var off := 0.0
	for k in range(1, 3):
		if not ring._grid.has_tile(corners[k]):
			off = maxf(off, corners[k + 3])
	var mine: float = corners[3]
	return 1.0 if mine <= off else off / mine


static func _old_blend(ring: RingSurface, x: float, z: float, h: float) -> float:
	var r := _old_ramp(ring, x, z)
	if r <= 0.0:
		return h
	if r >= 1.0:
		return _old_dem(ring, x, z)
	return lerpf(h, _old_dem(ring, x, z), TerrainSurface._smoothstep(r))


static func _old_base(ring: RingSurface, own: TerrainSurface, x: float, z: float) -> float:
	var r := _old_ramp(ring, x, z)
	if r >= 1.0:
		return _old_dem(ring, x, z)
	if r <= 0.0:
		return own.base_height_at(x, z)
	return lerpf(own.base_height_at(x, z), _old_dem(ring, x, z), TerrainSurface._smoothstep(r))


## TASK-275q: the triangle found from a point's angle is the first one `corners` accepts, also on
## and beside the triangles' sides and around the centre.
func test_the_triangle_from_the_angle_is_the_one_corners_picks() -> void:
	var pts := PackedVector2Array()
	for k in 720:
		var angle := TAU * k / 720.0
		for r: float in [0.0, 1e-9, 1e-4, 2e-3, 0.3, 0.8, 0.99]:
			pts.append(Vector2(cos(angle), sin(angle)) * r)
	for k in 6:
		var o := k * 5
		var a := Vector2(RingSurface._wedges[o], RingSurface._wedges[o + 1])
		var side := a.orthogonal().normalized()
		for e: float in [-1e-6, -1e-9, 0.0, 1e-9, 1e-6, 1e-4]:
			for r: float in [0.01, 0.5]:
				pts.append(a.normalized() * r + side * e)
	for p in pts:
		var corners := RingSurface.corners(p.x, p.y)
		var c: Vector2i = corners[0]
		var w := Hex.to_world(c, Hex.SIZE)
		var k := RingSurface._wedge(Vector2(p.x - w.x, p.y - w.z))
		assert_eq(c + Hex.DIRECTIONS[k], corners[1], "triangle at %s" % p)
		assert_eq(c + Hex.DIRECTIONS[(k + 1) % 6], corners[2], "triangle at %s" % p)


## TASK-278: `drawn_heights_at` equals one `drawn_height_at` per point at interior, border and
## off-map points, with and without water, for a near-mesh step and a coarse one (beyond the
## carve raster), in any order and batch size.
func test_drawn_heights_at_equals_single_calls_in_any_order() -> void:
	var grid := _tilted()
	var wet := RingSurface.new(grid, _dem(grid))
	wet.water = Fixtures.lake_and_rivers_water(100.0)
	wet.prime()
	var dry := RingSurface.new(grid, _dem(grid))
	dry.prime()
	var xs := PackedFloat64Array()
	var zs := PackedFloat64Array()
	var kinds := {"interior": 0, "border": 0, "off": 0}
	for j in 61:
		for i in 61:
			xs.append(-9.0 + i * 0.3 + 0.013)
			zs.append(-9.0 + j * 0.3 + 0.007)
	for c in RingSurface.off_map_tiles(grid, Rect2(-8.0, -8.0, 16.0, 16.0)) + grid.coords():
		var w := Hex.to_world(c, Hex.SIZE)
		xs.append(w.x)
		zs.append(w.z)
	for k in xs.size():
		var c := Hex.from_world(Vector3(xs[k], 0.0, zs[k]), Hex.SIZE)
		var kind := "interior" if not wet._border.has(c) else "border"
		kinds["off" if not grid.has_tile(c) else kind] += 1
	for k: String in kinds:
		assert_true(kinds[k] > 100, "%s points: %d" % [k, kinds[k]])
	var rng := RandomNumberGenerator.new()
	rng.seed = 2780
	var order := range(xs.size())
	for k in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var swap: int = order[k]
		order[k] = order[j]
		order[j] = swap
	for surface: RingSurface in [wet, dry]:
		for step: float in [0.05, 0.4]:
			var whole := surface.drawn_heights_at(xs, zs, step)
			for k in xs.size():
				var at := "(%f, %f) step %s" % [xs[k], zs[k], step]
				assert_eq(whole[k], surface.drawn_height_at(xs[k], zs[k], step), at)
			for size: int in [1, 5, 97]:
				var start := 0
				while start < order.size():
					var bx := PackedFloat64Array()
					var bz := PackedFloat64Array()
					for k in range(start, mini(start + size, order.size())):
						bx.append(xs[order[k]])
						bz.append(zs[order[k]])
					var part := surface.drawn_heights_at(bx, bz, step)
					for k in bx.size():
						assert_eq(part[k], whole[order[start + k]], "size %d" % size)
					start += size
