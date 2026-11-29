extends TestCase
## The water distance field read by the ground shader (TASK-223e playtest fix): rivers the coarse
## terrain mesh buries are drawn by the ground itself, so no river is hidden at any camera distance.

const SAMPLE_M := 12.0
## The ground counts as hiding the water when it stands this far above the surface, metres.
const HIDES_M := 0.3

static var _water: WaterTerrain
static var _field: WaterField
static var _lattice: TerrainLattice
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


func after_all() -> void:
	_water = null
	_field = null
	_lattice = null


## Every sample (reach, point in metres, surface y) of the reaches on the playable map.
func _on_map_samples() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rect := _lattice.rect()
	var mpu := _water.metres_per_unit
	var settings := WaterBankSettings.shipped()
	for r in _water.network.reaches.size():
		var plan := WaterSurfaces.reach_plan(_water.network.reaches[r], settings)
		var pts: PackedVector2Array = plan["points"]
		var levels: PackedFloat32Array = plan["surface"]
		var along: PackedFloat32Array = plan["along"]
		var next := 0.0
		for i in pts.size():
			if along[i] < next:
				continue
			next = along[i] + SAMPLE_M
			var world := pts[i] / mpu
			if rect.has_point(world):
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
	assert_true(_field.distance_at(_water.area.position + Vector2(10, 10), 1) > 7.0)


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
			"water field: %d samples, mesh buries %.1f %% of the reach, hidden after: %.1f %%; "
			+ (
				"build %.0f ms, %.1f MB"
				% [
					samples.size(),
					100.0 * buried / samples.size(),
					100.0 * hidden / samples.size(),
					build_ms,
					_field.data.size() / 1048576.0
				]
			)
		)
	)
	assert_true(buried > 0, "the coarse mesh does bury part of the reach")
	assert_eq(hidden, 0, "no on-map reach is hidden")
