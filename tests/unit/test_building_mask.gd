extends TestCase
## The building footprint mask (TASK-195b, BuildingMask): the bits of the footprints + 1 m on the
## near (0.5 m) and far (2 m, dilated) levels, the reference every placing layer reads, its shader
## twin, the windows that follow the camera and their frame budget, on synthetic buildings and on
## the densest village of the Suwalki battle map.

const Fixtures := preload("res://tests/fixtures.gd")

static var _grid: HexGrid
static var _footprints: BuildingFootprints
static var _mask: BuildingMask
static var _village := Rect2()


func before_all() -> void:
	_grid = ImportedMap.find(Scenario.SUWALKI_MAP_ID).to_grid()
	_footprints = BuildingFootprints.new(_grid.buildings())
	_mask = BuildingMask.new(_footprints, 1.0)
	_village = Fixtures.suwalki_village_m()


func after_all() -> void:
	_grid = null
	_footprints = null
	_mask = null


static func _of(buildings: Array) -> BuildingMask:
	return BuildingMask.new(BuildingFootprints.new(Fixtures.building_geometry(buildings)), 1.0)


## The span merge packs a clipped cell index into MERGE_SHIFT bits: every tile must fit.
func test_every_tile_fits_the_span_merge_key() -> void:
	for cells: int in BuildingMask.TILE_CELLS:
		assert_true(cells <= 1 << BuildingMask.MERGE_SHIFT, "tile of %d cells" % cells)


func test_a_box_is_blocked_with_its_margin_and_free_beyond_2_m() -> void:
	var mask := _of([[Fixtures.rect_ring(Vector2(0.0, 0.0), Vector2(10.0, 8.0))]])
	assert_true(mask.blocked(5.0, 4.0), "centre")
	for d: float in [0.0, 0.5, 0.9, 1.0]:
		assert_true(mask.blocked(-d, 4.0), "%.1f m west" % d)
		assert_true(mask.blocked(10.0 + d, 4.0), "%.1f m east" % d)
		assert_true(mask.blocked(5.0, -d), "%.1f m north" % d)
		assert_true(mask.blocked(5.0, 8.0 + d), "%.1f m south" % d)
		var diagonal := d / sqrt(2.0)
		assert_true(mask.blocked(10.0 + diagonal, 8.0 + diagonal), "%.1f m off the corner" % d)
	for d: float in [2.0, 2.5, 4.0]:
		assert_false(mask.blocked(-d, 4.0), "%.1f m west" % d)
		assert_false(mask.blocked(10.0 + d, 4.0), "%.1f m east" % d)
	# Negative tiles and the far level.
	var far := _of([[Fixtures.rect_ring(Vector2(-300.0, -20.0), Vector2(-290.0, -12.0))]])
	assert_true(far.blocked(-299.0, -13.0))
	assert_true(far.level_blocked(BuildingMask.Level.FAR, Vector2(-301.0, -16.0)))
	assert_false(far.blocked(-310.0, -16.0))


func test_a_courtyard_is_free_inside_its_hole_and_a_point_is_a_disc() -> void:
	var outer := Fixtures.rect_ring(Vector2(0.0, 0.0), Vector2(40.0, 40.0))
	var hole := Fixtures.rect_ring(Vector2(10.0, 10.0), Vector2(30.0, 30.0), true)
	var mask := _of([[outer, hole], Vector2(100.0, 100.0)])
	assert_false(mask.blocked(20.0, 20.0), "hole centre")
	assert_false(mask.blocked(12.5, 20.0), "2.5 m inside the hole")
	assert_true(mask.blocked(10.9, 20.0), "0.9 m inside the hole")
	assert_true(mask.blocked(5.0, 20.0), "the wing")
	assert_true(mask.blocked(104.9, 100.0), "the disc of an untagged point (4 m) + 0.9 m")
	assert_false(mask.blocked(107.0, 100.0))
	assert_false(mask.level_blocked(BuildingMask.Level.FAR, Vector2(20.0, 20.0)), "far: hole")


## Every 0.5 m cell: its bit equals the definition (its centre within MARGIN_M + half a diagonal of
## a footprint, signed_distance), away from exact ties; the far level covers the near one.
func test_the_raster_is_the_cell_centre_definition() -> void:
	var tile := BuildingMask.tile_of(_village.get_center())
	var cell := BuildingMask.CELL_M[0]
	var reach := BuildingMask.reach_m(0)
	var checked := 0
	var blocked := 0
	for j in range(0, BuildingMask.TILE_CELLS[0], 3):
		for i in range(0, BuildingMask.TILE_CELLS[0], 3):
			var p := (
				Vector2(tile) * BuildingMask.TILE_M + (Vector2(i, j) + Vector2.ONE * 0.5) * cell
			)
			var d := _footprints.signed_distance(p, reach + 1.0)
			if absf(d - reach) < 0.001:
				continue
			var bit := _mask.level_blocked(BuildingMask.Level.NEAR, p)
			assert_eq(bit, d <= reach, "cell centre %s, %.3f m" % [p, d])
			if bit:
				blocked += 1
				assert_true(_mask.level_blocked(BuildingMask.Level.FAR, p), "far covers %s" % p)
			checked += 1
	assert_true(blocked > 500, "%d of %d cells blocked" % [blocked, checked])


## 50 buildings of the village on a 0.25 m grid: blocked within footprint + 1.0 m, free beyond
## footprint + 2.0 m (the far level beyond + 2 m + 2 cells may stay blocked).
func test_fifty_village_buildings_on_a_quarter_metre_grid() -> void:
	var found := _footprints.in_rect(_village, 0.0)
	assert_true(found.size() >= 50, "%d buildings" % found.size())
	var inside := 0
	var outside := 0
	for n in 50:
		var i := found[n]
		var box := _footprints.bounds(i).grow(2.5)
		var x := box.position.x
		while x <= box.end.x:
			var z := box.position.y
			while z <= box.end.y:
				var p := Vector2(x, z)
				var d := _footprints.signed_distance(p, 2.5)
				if d <= 1.0:
					assert_true(_mask.blocked(x, z), "%s at %.2f m" % [p, d])
					inside += 1
				elif d > 2.0:
					assert_false(_mask.blocked(x, z), "%s at %.2f m" % [p, d])
					outside += 1
				z += 0.25
			x += 0.25
	assert_true(inside > 10000 and outside > 10000, "%d / %d points" % [inside, outside])


func test_the_shader_include_is_the_reference_text() -> void:
	var include := FileAccess.get_file_as_string(BuildingMask.INCLUDE)
	assert_true(include.contains(BuildingMask.SHADER_FUNCTIONS), "the include is the reference")
	for level in 2:
		var name := "NEAR" if level == 0 else "FAR"
		assert_true(
			include.contains(
				"const int BUILDING_MASK_%s_TILES = %d;" % [name, BuildingMask.WINDOW_TILES[level]]
			)
		)
		assert_true(
			include.contains(
				"const int BUILDING_MASK_%s_CELLS = %d;" % [name, BuildingMask.TILE_CELLS[level]]
			)
		)
		assert_true(include.contains("global uniform sampler2D %s" % BuildingMask.MAPS[level]))
		assert_true(include.contains("global uniform vec4 %s;" % BuildingMask.RECTS[level]))
		# The tiles' blocks fill whole texel rows, the presence row holds every tile, and the
		# texture stays within the GPU's 16384 texels.
		var k := BuildingMask.WINDOW_TILES[level]
		var size := BuildingMask.window_size(level)
		assert_eq((k * k * BuildingMask.tile_bytes(level)) % BuildingMask.WIDTH, 0)
		assert_true(k * k <= BuildingMask.WIDTH and size.y <= 16384, str(size))
	assert_true(include.contains("const int BUILDING_MASK_WIDTH = %d;" % BuildingMask.WIDTH))


## The windows (headless here, as MapView builds them with a RenderingDevice) answer as the
## reference: NEAR around the camera, FAR beyond it, nothing beyond FAR; tiles arrive from workers.
func test_the_windows_answer_as_the_reference() -> void:
	BuildingMask.register_off()
	var mask := BuildingMask.new(_footprints, 1.0)
	mask.start_window()
	var camera := _village.get_center()
	mask.update(camera)
	mask.wait()
	# One window is composed a frame: two frames show both.
	mask.update(camera)
	mask.update(camera)
	var near_hits := 0
	var far_hits := 0
	for i in _footprints.in_rect(_village, 0.0):
		var a := _footprints.anchor(i)
		for offset in [Vector2.ZERO, Vector2(0.7, 0.0), Vector2(0.0, -1.3), Vector2(3.0, 3.0)]:
			var p: Vector2 = a + offset
			assert_eq(
				mask.window_bit(BuildingMask.Level.NEAR, p.x, p.y), int(mask.blocked(p.x, p.y))
			)
			assert_eq(mask.window_blocked(p.x, p.y), mask.blocked(p.x, p.y))
			near_hits += int(mask.blocked(p.x, p.y))
	# Beyond the near window (>= 384 m) the far level answers.
	for i in _footprints.in_rect(
		Rect2(camera + Vector2(600.0, -1300.0), Vector2(600.0, 2600.0)), 0.0
	):
		var a := _footprints.anchor(i)
		assert_eq(mask.window_bit(BuildingMask.Level.NEAR, a.x, a.y), -1)
		assert_eq(mask.window_blocked(a.x, a.y), mask.level_blocked(BuildingMask.Level.FAR, a))
		far_hits += int(mask.window_blocked(a.x, a.y))
	assert_true(near_hits > 40, "%d near" % near_hits)
	assert_true(far_hits > 0, "%d far" % far_hits)
	assert_false(mask.window_blocked(camera.x + 5000.0, camera.y), "beyond the far window")
	mask.stop()
	assert_false(mask.window_blocked(_footprints.anchor(0).x, _footprints.anchor(0).y))


## Thread safety: 4 threads asking the same points as one thread get the same answers.
func test_four_threads_equal_the_sequential_answers() -> void:
	var mask := BuildingMask.new(_footprints, 1.0)
	var points := PackedVector2Array()
	for k in 4000:
		points.append(
			(
				_village.position
				+ _village.size * Vector2(fmod(k * 0.6180339, 1.0), fmod(k * 0.7548777, 1.0))
			)
		)
	var ask := func() -> PackedByteArray:
		var out := PackedByteArray()
		for p in points:
			out.append(int(mask.blocked(p.x, p.y)))
		return out
	var threads: Array[Thread] = []
	for t in 4:
		var thread := Thread.new()
		thread.start(ask)
		threads.append(thread)
	var answers: Array = []
	for thread in threads:
		answers.append(thread.wait_to_finish())
	var expected: PackedByteArray = ask.call()
	for answer: PackedByteArray in answers:
		assert_eq(answer, expected)


## The frame budget (timing test): a camera panning 3 km over the map at 40 m a frame, the tiles
## rasterised by workers meanwhile; no update costs the main thread more than 1 ms. Prints the
## rasterising cost of the densest tiles.
func test_window_updates_stay_within_1_ms_a_frame() -> void:
	BuildingMask.register_off()
	var mask := BuildingMask.new(_footprints, 1.0)
	var start := Time.get_ticks_usec()
	mask.raster(BuildingMask.Level.NEAR, BuildingMask.tile_of(_village.get_center()))
	var near_ms := (Time.get_ticks_usec() - start) / 1000.0
	start = Time.get_ticks_usec()
	mask.raster(BuildingMask.Level.FAR, BuildingMask.tile_of(_village.get_center()))
	var far_ms := (Time.get_ticks_usec() - start) / 1000.0
	mask.start_window()
	var worst := 0
	var composed := 0
	var from := _village.get_center() - Vector2(1500.0, 0.0)
	for frame in 75:
		mask.update(from + Vector2(40.0 * frame, 0.0))
		worst = maxi(worst, mask.last_update_usec)
		composed += 1
		OS.delay_msec(2)
	mask.wait()
	mask.update(from)
	worst = maxi(worst, mask.last_update_usec)
	print(
		(
			"  village tile raster: near %.1f ms, far %.1f ms; worst window update %.3f ms; tiles %s"
			% [near_ms, far_ms, worst / 1000.0, mask.tile_counts()]
		)
	)
	mask.stop()
	assert_true(worst <= 1000, "worst update %.3f ms" % (worst / 1000.0))


## TASK-275f: the raster (each edge tested on the rows its capsule reaches, each row's spans
## merged before painting) is bit-identical to the reference it replaced (every edge tested on
## every row of its footprint, every span painted) – on synthetic shapes (rotated boxes, an L, a
## courtyard, near-horizontal and vertical edges, a 40-gon, buildings across tile borders, points)
## and on the village's tiles, both levels.
func test_the_raster_equals_the_every_edge_every_row_reference() -> void:
	var shapes: Array = [
		[Fixtures.rect_ring(Vector2(3.3, 4.1), Vector2(17.9, 12.25))],
		[
			Fixtures.rect_ring(Vector2(30.0, 30.0), Vector2(70.0, 70.0)),
			Fixtures.rect_ring(Vector2(40.0, 40.0), Vector2(60.0, 60.0), true)
		],
		[
			PackedVector2Array(
				[
					Vector2(100.0, 10.0),
					Vector2(100.0, 40.0),
					Vector2(130.0, 40.0),
					Vector2(130.0, 31.0),
					Vector2(109.0, 31.0),
					Vector2(109.0, 10.0)
				]
			)
		],
		[
			PackedVector2Array(
				[
					Vector2(150.0, 20.0),
					Vector2(151.0, 50.0000001),
					Vector2(190.0, 50.0),
					Vector2(189.5, 19.9999)
				]
			)
		],
		[_polygon(Vector2(220.0, 60.0), 17.3, 40, 0.3)],
		[_polygon(Vector2(255.0, 255.0), 9.0, 5, 0.1)],
		[Fixtures.rect_ring(Vector2(-6.0, 250.0), Vector2(5.0, 262.5))],
		[_polygon(Vector2(256.0, 120.0), 12.0, 4, 0.7)],
		Vector2(100.0, 100.0),
		Vector2(255.5, 1.0),
	]
	var mask := _of(shapes)
	var checked := 0
	for level in 2:
		for tz in range(-1, 2):
			for tx in range(-1, 2):
				var tile := Vector2i(tx, tz)
				var bits := mask.raster(level, tile)
				assert_eq(
					_md5(bits), _md5(_reference_raster(mask, level, tile)), "%d %s" % [level, tile]
				)
				checked += int(not bits.is_empty())
	assert_true(checked >= 6, "%d non-empty tiles" % checked)
	var centre := BuildingMask.tile_of(_village.get_center())
	for level in 2:
		for tile: Vector2i in [centre, centre + Vector2i(1, 0)]:
			var bits := _mask.raster(level, tile)
			assert_false(bits.is_empty() and level == 0 and tile == centre, "village bits")
			var reference := _reference_raster(_mask, level, tile)
			assert_eq(_md5(bits), _md5(reference), "village %d %s" % [level, tile])


static func _md5(bytes: PackedByteArray) -> String:
	return "%d:%s" % [bytes.size(), bytes.hex_encode().md5_text()]


## A `count`-gon of radius `r` around `c`, turned by `turn` radians, counter-clockwise.
static func _polygon(c: Vector2, r: float, count: int, turn: float) -> PackedVector2Array:
	var ring := PackedVector2Array()
	for k in count:
		ring.append(c + Vector2.from_angle(turn - k * TAU / count) * r)
	return ring


## BuildingMask.raster as it was before TASK-275f.
static func _reference_raster(mask: BuildingMask, level: int, tile: Vector2i) -> PackedByteArray:
	var cell := BuildingMask.CELL_M[level]
	var n := BuildingMask.TILE_CELLS[level]
	var apron := BuildingMask.DILATE[level]
	var reach := BuildingMask.reach_m(level)
	var x0 := tile.x * BuildingMask.TILE_M
	var z0 := tile.y * BuildingMask.TILE_M
	var area := Rect2(
		x0 - apron * cell, z0 - apron * cell, (n + 2 * apron) * cell, (n + 2 * apron) * cell
	)
	var footprints := mask.footprints
	var found := footprints.candidates(area.grow(reach))
	if found.is_empty():
		return PackedByteArray()
	var rows: Array[PackedInt32Array] = []
	rows.resize(n + 2 * apron)
	for r in rows.size():
		rows[r] = PackedInt32Array()
	for i in found:
		if footprints.is_point(i):
			BuildingMask._disc_rows(
				rows,
				footprints.anchor(i) - Vector2(x0, z0),
				footprints.point_radius_m(i) + reach,
				cell,
				-apron,
				n - 1 + apron
			)
		else:
			_reference_rows(
				rows, footprints.rings(i), Vector2(x0, z0), reach, cell, -apron, n - 1 + apron
			)
	var bytes := PackedByteArray()
	@warning_ignore("integer_division")
	var row_bytes := n / 8
	bytes.resize(row_bytes * n)
	var any := false
	for j in n:
		for dj in range(-apron, apron + 1):
			var spans := rows[j + dj + apron]
			for k in range(0, spans.size(), 2):
				if spans[k + 1] + apron < 0 or spans[k] - apron > n - 1:
					continue
				var a := clampi(spans[k] - apron, 0, n - 1)
				var b := clampi(spans[k + 1] + apron, 0, n - 1)
				BuildingMask._paint(bytes, j * row_bytes, a, b)
				any = true
	return bytes if any else PackedByteArray()


## BuildingMask._polygon_rows as it was before TASK-275f: every edge on every row.
static func _reference_rows(
	rows: Array[PackedInt32Array],
	rings: Array[PackedVector2Array],
	origin: Vector2,
	reach: float,
	cell: float,
	lo_cell: int,
	hi_cell: int
) -> void:
	var ax := PackedFloat32Array()
	var az := PackedFloat32Array()
	var bx := PackedFloat32Array()
	var bz := PackedFloat32Array()
	var top := INF
	var bottom := -INF
	for ring in rings:
		var m := ring.size()
		for k in m:
			var a := ring[k] - origin
			var b := ring[(k + 1) % m] - origin
			ax.append(a.x)
			az.append(a.y)
			bx.append(b.x)
			bz.append(b.y)
			top = minf(top, a.y)
			bottom = maxf(bottom, a.y)
	var j0 := maxi(ceili((top - reach) / cell - 0.5), lo_cell)
	var j1 := mini(floori((bottom + reach) / cell - 0.5), hi_cell)
	var r2 := reach * reach
	var xs := PackedFloat32Array()
	for j in range(j0, j1 + 1):
		var zc := (j + 0.5) * cell
		var spans := rows[j - lo_cell]
		xs.clear()
		for e in ax.size():
			var x_a := ax[e]
			var z_a := az[e]
			var x_b := bx[e]
			var z_b := bz[e]
			if (z_a <= zc) != (z_b <= zc):
				xs.append(x_a + (zc - z_a) * (x_b - x_a) / (z_b - z_a))
			var lo := INF
			var hi := -INF
			var dz := zc - z_a
			if dz * dz <= r2:
				var h := sqrt(r2 - dz * dz)
				lo = x_a - h
				hi = x_a + h
			dz = zc - z_b
			if dz * dz <= r2:
				var h := sqrt(r2 - dz * dz)
				lo = minf(lo, x_b - h)
				hi = maxf(hi, x_b + h)
			var dx := x_b - x_a
			var dzz := z_b - z_a
			var l2 := dx * dx + dzz * dzz
			if l2 > 0.0:
				var s_lo := -INF
				var s_hi := INF
				var w := (zc - z_a) * dzz
				if dx != 0.0:
					var t0 := x_a - w / dx
					var t1 := x_a + (l2 - w) / dx
					s_lo = minf(t0, t1)
					s_hi = maxf(t0, t1)
				elif w < 0.0 or w > l2:
					s_lo = INF
				var cross := dx * (zc - z_a)
				var band := reach * sqrt(l2)
				if dzz != 0.0:
					var u0 := x_a + (cross - band) / dzz
					var u1 := x_a + (cross + band) / dzz
					s_lo = maxf(s_lo, minf(u0, u1))
					s_hi = minf(s_hi, maxf(u0, u1))
				elif absf(cross) > band:
					s_lo = INF
				if s_lo <= s_hi:
					lo = minf(lo, s_lo)
					hi = maxf(hi, s_hi)
			if lo <= hi:
				BuildingMask._push(spans, lo, hi, cell, lo_cell, hi_cell)
		if xs.size() >= 2:
			xs.sort()
			for k in range(0, xs.size() - 1, 2):
				BuildingMask._push(spans, xs[k], xs[k + 1], cell, lo_cell, hi_cell)
