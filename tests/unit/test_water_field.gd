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
