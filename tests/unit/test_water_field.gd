extends TestCase
## The water distance field read by the ground shader (TASK-223e playtest fix): rivers the coarse
## terrain mesh buries are drawn by the ground itself, so no river is hidden at any camera distance.

const SAMPLE_M := 12.0
## The ground counts as hiding the water when it stands this far above the surface, metres.
const HIDES_M := 0.3

static var _water: WaterTerrain
static var _field: WaterField
static var _lattice: TerrainLattice
static var _near: TerrainNear
static var build_ms := 0.0


func before_all() -> void:
	var map := ImportedMap.find(&"suwalki")
	var grid := map.to_grid()
	MapScale.apply_map_id(&"suwalki")
	var surface := TerrainSurface.new(grid)
	surface.prime()
	_water = WaterTerrain.for_grid(grid, map.metres_per_world_unit())
	surface.water = _water
	var started := Time.get_ticks_usec()
	_field = WaterField.build(_water.network, _water.area)
	build_ms = (Time.get_ticks_usec() - started) / 1000.0
	var centers: Array[Vector3] = []
	for c in grid.coords():
		centers.append(Hex.to_world(c, 1.0))
	_lattice = TerrainLattice.new(CameraMath.map_bounds(centers, 1.0), surface)
	_near = TerrainNear.new(TerrainChunks.new(grid, 1.0, _lattice, null), surface)


func after_all() -> void:
	_water = null
	_field = null
	_lattice = null
	_near = null


## Every sample (reach, point in metres, surface y) of the reaches on the playable map.
func _on_map_samples() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rect := _lattice.rect()
	var mpu := _water.metres_per_unit
	var settings := WaterBankSettings.shipped()
	for r in _water.network.reaches.size():
		var plan := WaterSurfaces.reach_plan(
			_water.network.reaches[r],
			settings,
			WaterSurfaces.tapers_start(_water.network, r, _water.area),
			WaterSurfaces.ends_dead(_water.network, r, _water.area)
		)
		var widths: PackedFloat32Array = plan["width"]
		var pts: PackedVector2Array = plan["points"]
		var levels: PackedFloat32Array = plan["surface"]
		var along: PackedFloat32Array = plan["along"]
		var next := 0.0
		for i in pts.size():
			if along[i] < next:
				continue
			next = along[i] + SAMPLE_M
			var world := pts[i] / mpu
			# A tapering end (TASK-223j) fades out on purpose where it is narrower than a texel.
			if rect.has_point(world) and widths[i] * 0.5 >= WaterField.TAPER_BELOW_M:
				out.append({"reach": r, "p": pts[i], "y": _water.to_world_y(levels[i])})
	return out


func test_the_encoding_round_trips() -> void:
	for d in [-8.0, -1.5, 0.0, 0.6, 4.0, 8.0]:
		assert_true(absf(WaterField.decode(WaterField.encode(d)) - d) < 0.07, "d %f" % d)


func test_the_centre_of_every_reach_is_inside_the_field() -> void:
	for s in _on_map_samples():
		var d := _field.distance_at(s["p"], 0)
		assert_true(d < 0.0, "reach %d centre inside: %f" % [s["reach"], d])


func test_a_point_far_from_any_water_is_far() -> void:
	assert_true(_field.distance_at(_water.area.position + Vector2(10, 10), 0) > 7.0)
	# A lake channel is signed: the corner may lie inside a lake (-8) but is never near a shore.
	assert_true(absf(_field.distance_at(_water.area.position + Vector2(10, 10), 1)) > 7.0)


func test_lake_shores_have_a_zero_distance_line() -> void:
	var body: WaterNetwork.Body
	for b in _water.network.bodies:
		if (
			b.kind == WaterGeometry.PolygonKind.STILL
			and b.rings[0].size() > 10
			and _water.area.encloses(b.box)
		):
			body = b
			break
	assert_true(body != null)
	for i in 8:
		var p := body.rings[0][i * body.rings[0].size() / 8]
		assert_true(_field.distance_at(p, 1) < 1.2, "on the shore ring (texel resolution)")


func test_a_lake_distance_is_negative_inside_the_outline_and_positive_outside() -> void:
	var checked := 0
	for b in _water.network.bodies:
		if b.kind != WaterGeometry.PolygonKind.STILL or not _water.area.encloses(b.box):
			continue
		var ring := b.rings[0]
		for i in range(0, ring.size(), maxi(ring.size() / 6, 1)):
			var a := ring[i]
			var n := ring[(i + 1) % ring.size()] - ring[(i + ring.size() - 1) % ring.size()]
			if n.length() < 1.0:
				continue
			var normal := Vector2(-n.y, n.x).normalized()
			for sign in [-1.0, 1.0]:
				var q: Vector2 = a + normal * sign * 4.0
				var d := _field.distance_at(q, 1)
				var inside := WaterGeom.inside(q, b.rings)
				# Close to another shore the sign can differ: only clear-cut samples count.
				if absf(d) < 2.0:
					continue
				assert_eq(d < 0.0, inside, "sign of the lake distance at %s" % q)
				checked += 1
		if checked > 60:
			break
	assert_true(checked > 20, "samples checked: %d" % checked)


func test_no_river_is_hidden_by_the_drawn_ground() -> void:
	var samples := _on_map_samples()
	assert_true(samples.size() > 200, "enough on-map reach: %d" % samples.size())
	var mpu := _water.metres_per_unit
	var buried := 0
	var hidden := 0
	for s in samples:
		var p: Vector2 = s["p"]
		var ground := _lattice.mesh_height_at(p.x / mpu, p.y / mpu)
		if ground > s["y"] + HIDES_M * _water.vertical.x:
			buried += 1
			# Hidden unless the ground shader paints the river here.
			if _field.distance_at(p, 0) >= 0.0:
				hidden += 1
	print(
		(
			(
				"water field: %d samples, drawn ground over the water by more than %.1f m at "
				+ "%.1f %% of the reach, hidden after: %.1f %%; build %.0f ms, %.1f MB"
			)
			% [
				samples.size(),
				HIDES_M,
				100.0 * buried / samples.size(),
				100.0 * hidden / samples.size(),
				build_ms,
				(_field.river.size() + _field.lake.size()) / 1048576.0
			]
		)
	)
	assert_eq(hidden, 0, "no on-map reach is hidden")


func test_a_two_metre_ditch_is_not_widened_to_the_old_stamp() -> void:
	var net := WaterNetwork.new()
	var reach := WaterNetwork.Reach.new()
	reach.points = PackedVector2Array([Vector2(0, 0), Vector2(200, 0)])
	reach.along = PackedFloat32Array([0.0, 200.0])
	reach.width = PackedFloat32Array([2.0, 2.0])
	reach.surface = PackedFloat32Array([10.0, 10.0])
	net.reaches.append(reach)
	var field := WaterField.build(net, Rect2(-20, -20, 240, 40))
	assert_true(field.distance_at(Vector2(100, 0), 0) < 0.0, "the line is drawn")
	assert_true(field.distance_at(Vector2(100, 1.6), 0) > 0.0, "not 3 m wide: 1.6 m off is dry")


func test_a_dead_end_tapers_in_the_ground_paint() -> void:
	var net := WaterNetwork.new()
	var reach := WaterNetwork.Reach.new()
	reach.points = PackedVector2Array([Vector2(0, 0), Vector2(200, 0)])
	reach.along = PackedFloat32Array([0.0, 200.0])
	reach.width = PackedFloat32Array([2.0, 2.0])
	reach.surface = PackedFloat32Array([10.0, 10.0])
	net.reaches.append(reach)
	var field := WaterField.build(net, Rect2(-20, -20, 240, 40))
	assert_true(field.distance_at(Vector2(100, 0), 0) < 0.0, "inside mid reach")
	assert_true(field.distance_at(Vector2(199.5, 0), 0) > 0.0, "the tip has faded out, no cap")


## Water never climbs a bank (TASK-223e playtest 2): the ground paints the river where the field
## says "inside a reach", so the drawn near mesh must lie at the water level there (carved into
## the 4.5 m mesh, WaterTerrain.drawn_height_at); the 36 m lattice is not carved and the shader's
## tolerance grows with the pixel footprint there.
func test_the_drawn_ground_lies_at_the_water_where_the_river_is_painted() -> void:
	var samples := _on_map_samples()
	var mpu := _water.metres_per_unit
	var over_lattice := 0
	var over_near := 0
	var worst := 0.0
	for s in samples:
		var p: Vector2 = s["p"]
		var w := p / mpu
		if _field.distance_at(p, 0) >= 0.0:
			continue
		var rise_lattice: float = (_lattice.mesh_height_at(w.x, w.y) - s["y"]) / _water.vertical.x
		var rise_near: float = (_near.surface_height_at(w.x, w.y) - s["y"]) / _water.vertical.x
		worst = maxf(worst, maxf(rise_lattice, rise_near))
		over_lattice += 1 if rise_lattice > HIDES_M else 0
		over_near += 1 if rise_near > HIDES_M else 0
	# The far lattice is not carved: how much of the painted river the shader's distance-scaled
	# tolerance (0.3 m + 1 m per metre of pixel footprint) still draws, per footprint.
	var banks := WaterBankSettings.shipped()
	var shares := ""
	for px in [0.5, 1.0, 2.0, 4.0]:
		var hidden_px := 0
		var total := 0
		for s in samples:
			var w: Vector2 = s["p"] / mpu
			if _field.distance_at(s["p"], 0) >= 0.0:
				continue
			total += 1
			var rise: float = (_lattice.mesh_height_at(w.x, w.y) - s["y"]) / _water.vertical.x
			if rise > banks.ground_tol_m + banks.ground_tol_per_px_m * px:
				hidden_px += 1
		shares += " %.1f m px: %.1f %%" % [px, 100.0 * hidden_px / maxi(total, 1)]
	print("far lattice, river hidden by the tolerance rule at" + shares)
	print(
		(
			(
				"painted water above the level + %.1f m: lattice (not carved) %d, near %d of %d "
				+ "samples, worst %.2f m"
			)
			% [HIDES_M, over_lattice, over_near, samples.size(), worst]
		)
	)
	assert_eq(over_near, 0, "4.5 m near mesh")


## TASK-275a: the river areas are folded into the river plane only inside their boxes – exact,
## since a river area stamps nothing (FAR) outside its box. Without reaches the river plane is the
## river areas' plane alone.
func test_the_river_plane_takes_every_river_area_texel() -> void:
	var net := WaterNetwork.new()
	var area := Rect2(0.0, 0.0, 400.0, 300.0)
	for k in 2:
		var body := WaterNetwork.Body.new()
		body.kind = WaterGeometry.PolygonKind.RIVER if k == 0 else WaterGeometry.PolygonKind.STILL
		var centre := Vector2(120.0 + 180.0 * k, 150.0)
		var ring := PackedVector2Array()
		for corner in 7:
			ring.append(centre + Vector2.from_angle(TAU * corner / 7.0 + 0.3) * (40.0 + 9.0 * k))
		body.rings = [ring]
		body.box = Rect2(ring[0], Vector2.ZERO)
		for p in ring:
			body.box = body.box.expand(p)
		net.bodies.append(body)
	var field := WaterField.build(net, area)
	var probe := WaterField.new()
	probe.texel_m = field.texel_m
	probe.rect_m = area
	probe.size = field.size
	probe._stamp_bodies(net, WaterGeometry.PolygonKind.RIVER)
	assert_true(probe.lake.count(WaterField.FAR) < probe.lake.size(), "the river area stamps")
	assert_true(field.river == probe.lake, "the river plane is the river area plane")


## TASK-275a: the reaches stamped in bands of rows on worker threads give the one-pass field.
func test_a_threaded_build_is_the_one_pass_build() -> void:
	var threaded := WaterField.build(_water.network, _water.area, WaterField.TEXEL_M, true)
	assert_eq(threaded.size, _field.size)
	assert_true(threaded.river == _field.river, "river plane")
	assert_true(threaded.lake == _field.lake, "lake plane")
	assert_true(threaded.levels == _field.levels, "levels")
	assert_true(threaded.mouths == _field.mouths, "mouths")


## TASK-275a: the banded stamping is the former one-pass stamping (a reference copy of it here),
## on a window of the Suwalki map around the middle of its first reach.
func test_the_banded_reaches_are_the_one_pass_stamp() -> void:
	var reach := _water.network.reaches[0]
	var centre := reach.points[reach.points.size() / 2]
	var area := Rect2(centre - Vector2(300.0, 300.0), Vector2(600.0, 600.0))
	var field := WaterField.build(_water.network, area, WaterField.TEXEL_M, true)
	var want := PackedByteArray()
	want.resize(field.size.x * field.size.y)
	want.fill(WaterField.FAR)
	var levels := PackedFloat32Array()
	levels.resize(field.level_size.x * field.level_size.y)
	levels.fill(WaterField.NO_LEVEL)
	var dist := PackedFloat32Array()
	dist.resize(levels.size())
	dist.fill(INF)
	var seg := WaterField._segments(_water.network, area)
	var stamped := 0
	for s in (seg["a"] as PackedVector2Array).size():
		var a: Vector2 = seg["a"][s]
		var b: Vector2 = seg["b"][s]
		stamped += _old_stamp_reach(field, want, a, b, seg["hw_a"][s], seg["hw_b"][s])
		_old_stamp_level(
			field, levels, dist, a, b, seg["half"][s], seg["level_a"][s], seg["level_b"][s]
		)
	assert_true(stamped > 100, "the window holds water (%d texels)" % stamped)
	# The river areas fold into the river plane afterwards (the smaller code wins).
	var probe := WaterField.new()
	probe.texel_m = field.texel_m
	probe.rect_m = area
	probe.size = field.size
	probe._stamp_bodies(_water.network, WaterGeometry.PolygonKind.RIVER)
	for i in want.size():
		want[i] = mini(want[i], probe.lake[i])
	assert_true(field.river == want, "river plane")
	assert_true(field.levels == levels, "levels")


static func _old_stamp_reach(
	f: WaterField, river: PackedByteArray, a: Vector2, b: Vector2, hw_a: float, hw_b: float
) -> int:
	var grow := maxf(hw_a, hw_b) + WaterField.OUT_M
	var r := f._range(
		Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(grow, grow),
		Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(grow, grow)
	)
	var ab := b - a
	var len2 := maxf(ab.length_squared(), 1e-6)
	var count := 0
	for y in range(r.y, r.w + 1):
		for x in range(r.x, r.z + 1):
			var p := f.rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * f.texel_m
			var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			var d := p.distance_to(a + ab * t) - lerpf(hw_a, hw_b, t)
			var code := WaterField.encode(d)
			var at := y * f.size.x + x
			if code < river[at]:
				river[at] = code
				count += 1
	return count


static func _old_stamp_level(
	f: WaterField,
	levels: PackedFloat32Array,
	dist: PackedFloat32Array,
	a: Vector2,
	b: Vector2,
	half: float,
	level_a: float,
	level_b: float
) -> void:
	var step := WaterField.LEVEL_TEXEL_M
	var grow := half + WaterField.LEVEL_OUT_M
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(grow, grow) - f.rect_m.position
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(grow, grow) - f.rect_m.position
	var x0 := maxi(floori(lo.x / step), 0)
	var y0 := maxi(floori(lo.y / step), 0)
	var x1 := mini(ceili(hi.x / step), f.level_size.x - 1)
	var y1 := mini(ceili(hi.y / step), f.level_size.y - 1)
	var ab := b - a
	var len2 := maxf(ab.length_squared(), 1e-6)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var p := f.rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * step
			var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			if d > grow:
				continue
			var at := y * f.level_size.x + x
			if d < dist[at]:
				dist[at] = d
				levels[at] = lerpf(level_a, level_b, t)


## TASK-275a: the field stamped ahead on two worker threads (prepare, joined by shared) is the one
## build makes.
func test_a_prepared_field_is_the_built_one() -> void:
	WaterField.prepare(_water)
	var shared := WaterField.shared(_water)
	assert_eq(shared.size, _field.size)
	assert_true(shared.river == _field.river, "river plane")
	assert_true(shared.lake == _field.lake, "lake plane")
	assert_true(shared.levels == _field.levels, "levels")
	assert_true(shared.mouths == _field.mouths, "mouths")


func test_a_stale_prepare_for_another_water_is_joined_and_dropped() -> void:
	var other := WaterTerrain.new()
	other.network = _water.network
	other.area = _water.area
	WaterField.prepare(other)
	var shared := WaterField.shared(_water)
	assert_true(WaterField._pending.is_empty(), "the stale job is joined")
	assert_eq(WaterField._pending_for, null)
	assert_true(shared.river == _field.river, "river plane of the asked water")
