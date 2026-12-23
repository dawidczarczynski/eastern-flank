extends TestCase
## TASK-226b on the Suwalki battle map: the view draws the water of the map and its ring
## (WaterTerrain.for_ring, TASK-226a). The ring ground (RingSurface with `use_ring_water`) is the
## water's terrain off the map, so the ring and the water agree at the border; rivers that cross
## the border are stamped into the water field past it with no width jump; off-map lakes get a
## surface at their level over a bed carved below it; LOW and generated maps keep the old view.

const Fixtures := preload("res://tests/fixtures.gd")

## Border agreement of the ring ground and the water's terrain (drawn units).
const BORDER_EPS := 0.01
const WIDTH_RATIO := 1.1
## How far past the border (metres) a crossing river must still be stamped as water.
const PAST_BORDER_M := 600.0

## [grid, ring, water, surface, playable rect in metres], built once per run.
static var _case: Array = []


func before_all() -> void:
	if not _case.is_empty():
		return
	var map := ImportedMap.find(&"suwalki")
	var grid := map.to_grid()
	var mpu := map.metres_per_world_unit()
	MapScale.metres_per_unit = mpu
	var ring := grid.ring()
	var water := WaterTerrain.for_ring(grid, ring, mpu)
	var outer := MapRing.playable_rect(grid, 1.0).grow(
		MapView.EXTENT + MapView.BACKDROP_WIDTH + 1.0
	)
	var surface := RingSurface.of_map(grid, outer, null, ring)
	surface.prime()
	surface.water = water
	surface.use_ring_water()
	_case = [grid, ring, water, surface, MapRing.playable_rect(grid, mpu)]


func after_all() -> void:
	MapScale.reset()


func _water() -> WaterTerrain:
	return _case[2]


func _surface() -> RingSurface:
	return _case[3]


## The points (world units) where a reach of the network crosses the playable rect.
func _crossings() -> Array[Vector2]:
	var rect: Rect2 = _case[4]
	var mpu := _water().metres_per_unit
	var result: Array[Vector2] = []
	for reach in _water().network.reaches:
		for k in reach.points.size() - 1:
			if rect.has_point(reach.points[k]) != rect.has_point(reach.points[k + 1]):
				result.append((reach.points[k] + reach.points[k + 1]) * 0.5 / mpu)
	return result


func test_the_ring_surface_reads_the_rings_dem() -> void:
	var grid: HexGrid = _case[0]
	var ring: MapRing = _case[1]
	var vertical := WaterTerrain.vertical_of(grid, _water().metres_per_unit)
	var checked := 0
	for c: Vector2i in ring.heights:
		if checked >= 200:
			break
		checked += 1
		var expected: float = ring.heights[c] * vertical.x + vertical.y
		assert_true(absf(_surface().tile_elevation(c) - expected) < 1e-6, str(c))
	assert_eq(checked, 200)


## Along the whole border (both sides of it) and at every river crossing the drawn ring ground is
## the water's terrain, and the surface has no step across the border.
func test_ring_ground_and_water_agree_at_the_border() -> void:
	var world: Rect2 = MapRing.playable_rect(_case[0], 1.0)
	var points: Array[Vector2] = []
	var n := 400
	for k in n:
		var t := (k + 0.5) / n
		var x := lerpf(world.position.x, world.end.x, t)
		var z := lerpf(world.position.y, world.end.y, t)
		points.append_array(
			[
				Vector2(x, world.position.y),
				Vector2(x, world.end.y),
				Vector2(world.position.x, z),
				Vector2(world.end.x, z)
			]
		)
	var crossings := _crossings()
	assert_true(crossings.size() > 0, "a river crosses the border")
	points.append_array(crossings)
	var worst := 0.0
	var worst_step := 0.0
	for p in points:
		for d: Vector2 in [Vector2.ZERO, Vector2(0.02, 0.0), Vector2(0.0, 0.02)]:
			for side: float in [-1.0, 1.0]:
				var q := p + d * side
				worst = maxf(
					worst, absf(_surface().height_at(q.x, q.y) - _water().height_at(q.x, q.y))
				)
				worst = maxf(
					worst,
					absf(
						(
							_surface().drawn_height_at(q.x, q.y, 0.25)
							- _water().drawn_height_at(q.x, q.y, 0.25)
						)
					)
				)
		var out := _outwards(p, world)
		var step := absf(
			(
				_surface().height_at(p.x + out.x * 0.01, p.y + out.y * 0.01)
				- _surface().height_at(p.x - out.x * 0.01, p.y - out.y * 0.01)
			)
		)
		worst_step = maxf(worst_step, step)
	assert_true(worst <= BORDER_EPS, "ring ground vs water terrain: worst %.4f" % worst)
	assert_true(worst_step <= 0.05, "step across the border: worst %.4f" % worst_step)


static func _outwards(p: Vector2, world: Rect2) -> Vector2:
	var d := [
		absf(p.x - world.position.x),
		absf(p.x - world.end.x),
		absf(p.y - world.position.y),
		absf(p.y - world.end.y)
	]
	var best := 0
	for k in 4:
		if d[k] < d[best]:
			best = k
	return [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][best]


## The batched drawn heights equal the single calls on and off the map (the ring mesh and the
## near mesh use the batch).
func test_drawn_heights_batch_equals_single_calls() -> void:
	var world: Rect2 = MapRing.playable_rect(_case[0], 1.0).grow(8.0)
	var xs := PackedFloat64Array()
	var zs := PackedFloat64Array()
	for j in 23:
		for i in 31:
			xs.append(lerpf(world.position.x, world.end.x, (i + 0.37) / 31.0))
			zs.append(lerpf(world.position.y, world.end.y, (j + 0.61) / 23.0))
	var batch := _surface().drawn_heights_at(xs, zs, 0.5)
	for k in xs.size():
		assert_eq(batch[k], _surface().drawn_height_at(xs[k], zs[k], 0.5), "%d" % k)


## Every river crossing the border is water in the drawn field past it (as far as its run goes,
## at most PAST_BORDER_M), and its drawn width changes by at most WIDTH_RATIO across the border.
func test_crossing_rivers_are_drawn_past_the_border_without_a_width_jump() -> void:
	var rect: Rect2 = _case[4]
	var net := _water().network
	var field := WaterField.build(net, _water().area, WaterField.TEXEL_M)
	var settings := WaterBankSettings.shipped()
	var crossings := 0
	for r in net.reaches.size():
		var reach := net.reaches[r]
		var plan := WaterSurfaces.reach_plan(
			reach,
			settings,
			WaterSurfaces.tapers_start(net, r, _water().area),
			WaterSurfaces.ends_dead(net, r, _water().area)
		)
		var pts: PackedVector2Array = plan["points"]
		var widths: PackedFloat32Array = plan["width"]
		var along: PackedFloat32Array = plan["along"]
		for k in pts.size() - 1:
			if rect.has_point(pts[k]) == rect.has_point(pts[k + 1]):
				continue
			crossings += 1
			var at := along[k]
			var before := _width_at(along, widths, at - 50.0)
			var after := _width_at(along, widths, at + 50.0)
			assert_true(
				maxf(before, after) / minf(before, after) <= WIDTH_RATIO,
				"reach %d: widths %.1f / %.1f across the border" % [reach.id, before, after]
			)
			# Every plan vertex beyond the border up to PAST_BORDER_M is inside the river.
			var outward := 1 if not rect.has_point(pts[k + 1]) else -1
			var i := k + 1 if outward > 0 else k
			var stamped := 0
			while i >= 0 and i < pts.size() and absf(along[i] - at) <= PAST_BORDER_M:
				if not rect.has_point(pts[i]) and widths[i] >= 1.0:
					var d := field.distance_at(pts[i], 0)
					assert_true(d < 0.0, "reach %d at %s: %.2f m" % [reach.id, pts[i], d])
					stamped += 1
				i += outward
			assert_true(stamped > 0, "reach %d is stamped past the border" % reach.id)
	assert_true(crossings > 0, "a river crosses the border")


static func _width_at(along: PackedFloat32Array, widths: PackedFloat32Array, s: float) -> float:
	var at := clampf(s, 0.0, along[along.size() - 1])
	for k in along.size() - 1:
		if at <= along[k + 1]:
			return lerpf(widths[k], widths[k + 1], inverse_lerp(along[k], along[k + 1], at))
	return widths[widths.size() - 1]


## Every off-map lake has a water surface at its level, and the drawn ring ground inside its
## outline lies at or below that level, its bed below it.
func test_off_map_lakes_are_water_at_their_level_over_a_carved_bed() -> void:
	var rect: Rect2 = _case[4]
	var mpu := _water().metres_per_unit
	var lakes := WaterSurfaces.lake_arrays(_water(), WaterBankSettings.shipped())
	var vertices: PackedVector3Array = lakes[Mesh.ARRAY_VERTEX]
	var off_map := 0
	for body in _water().network.bodies:
		if body.kind != WaterGeometry.PolygonKind.STILL or body.box.intersects(rect, true):
			continue
		off_map += 1
		var outline: PackedVector2Array = body.rings[0]
		var y := _water().to_world_y(body.level)
		var box := Rect2(body.box.position / mpu, body.box.size / mpu)
		var meshed := false
		for v in vertices:
			if absf(v.y - y) < 1e-4 and box.grow(0.5).has_point(Vector2(v.x, v.z)):
				meshed = true
				break
		assert_true(meshed, "lake %d has a surface at its level" % body.id)
		var inside := 0
		var deepest := INF
		for j in 9:
			for i in 9:
				var p := (
					body.box.position + body.box.size * Vector2((i + 0.5) / 9.0, (j + 0.5) / 9.0)
				)
				if not Geometry2D.is_point_in_polygon(p, outline):
					continue
				var hole := false
				for h in range(1, body.rings.size()):
					hole = hole or Geometry2D.is_point_in_polygon(p, body.rings[h])
				if hole:
					continue
				inside += 1
				var ground := _water().to_metres(_surface().height_at(p.x / mpu, p.y / mpu))
				assert_true(
					ground <= body.level + 0.01,
					"lake %d: ground %.2f above its level %.2f" % [body.id, ground, body.level]
				)
				deepest = minf(deepest, ground)
		if inside > 0:
			assert_true(deepest < body.level - 0.1, "lake %d: bed below its level" % body.id)
	assert_true(off_map > 0, "the ring holds off-map lakes")


## LOW and maps without a theatre layer keep the map's own water (the old view).
func test_low_quality_and_generated_maps_keep_the_old_water() -> void:
	var view := MapView.new()
	view.quality = GraphicsQuality.features(GraphicsQuality.Level.LOW)
	assert_false(view._wants_ring_water(_case[0]), "LOW")
	view.quality = GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	assert_true(view._wants_ring_water(_case[0]), "HIGH on Suwalki")
	var generated: HexGrid = Fixtures.plains_grid(3)
	assert_false(view._wants_ring_water(generated), "a generated map has no ring")
	view.free()


## The reeds' shore field with the ring water (its clip, MapView: the map's hexes) keeps every
## lake of the map's own water (an imported map keeps the polygons touching it), so the map's reeds
## are unchanged, and leaves out the ring's lakes beyond it.
func test_the_shore_field_clip_keeps_the_maps_own_lakes() -> void:
	var grid: HexGrid = _case[0]
	var mpu := _water().metres_per_unit
	var clip: Rect2 = _case[4]
	var own := WaterTerrain.for_grid(grid, mpu)
	var kept := 0
	for body in own.network.bodies:
		if body.kind == WaterGeometry.PolygonKind.STILL:
			assert_true(body.box.intersects(clip, true), "map lake %d" % body.id)
	var left_out := 0
	for body in _water().network.bodies:
		if body.kind != WaterGeometry.PolygonKind.STILL:
			continue
		if body.box.intersects(clip, true):
			kept += 1
		else:
			left_out += 1
	assert_true(left_out > 0, "the ring's lakes beyond the clip are left out")
	var own_lakes := 0
	for body in own.network.bodies:
		own_lakes += 1 if body.kind == WaterGeometry.PolygonKind.STILL else 0
	assert_eq(kept, own_lakes, "the same lakes as the map's own water")
