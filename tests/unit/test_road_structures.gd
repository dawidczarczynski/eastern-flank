extends TestCase
## The raised roads of TASK-255 in the drawn ribbon and their structures: the road ribbon chunks
## carry the profile's heights on the raised runs (RoadRibbonChunks with a drape), the lower road's
## ribbon is unchanged, the structures (RoadStructures) stand on the ground with piers at most
## PIER_SPAN_M apart, a chunk gets at most two meshes, no junction patch at a grade-separated
## crossing, the plant clearance covers decks and embankment tops, determinism.

const Elevation := preload("res://tests/unit/test_road_elevation.gd")
const Fixtures := preload("res://tests/fixtures.gd")
## A chunk grid whose one cell holds the whole overpass fixture.
const CELL := 8.0
const ORIGIN := Vector2(-4.0, -4.0)


func after_each() -> void:
	MapScale.reset()


static func _grid(roads: RoadGeometry) -> HexGrid:
	var grid := Fixtures.plains_grid(2)
	grid.set_roads(roads)
	return grid


## The slope of the elevation fixture as a drape (world units in and out).
static func slope_drape(points: PackedVector2Array) -> PackedVector3Array:
	var mpu := MapScale.metres_per_unit
	var out := PackedVector3Array()
	for p in points:
		out.append(Vector3(p.x, (2.0 + 0.01 * p.x * mpu) / mpu, p.y))
	return out


static func valley_drape(points: PackedVector2Array) -> PackedVector3Array:
	var mpu := MapScale.metres_per_unit
	var metres := PackedVector2Array()
	for p in points:
		metres.append(p * mpu)
	var heights := Elevation.valley(metres)
	var out := PackedVector3Array()
	for k in points.size():
		out.append(Vector3(points[k].x, heights[k] / mpu, points[k].y))
	return out


static func _metres_ground(drape: Callable) -> Callable:
	return func(points: PackedVector2Array) -> PackedFloat32Array:
		var mpu := MapScale.metres_per_unit
		var units := PackedVector2Array()
		for p in points:
			units.append(p / mpu)
		var draped: PackedVector3Array = drape.call(units)
		var out := PackedFloat32Array()
		for v in draped:
			out.append(v.y * mpu)
		return out


## The ribbon vertices of a cell as the field drapes them (metres, Vector3 x, height, z).
static func _draped(data: Dictionary, drape: Callable) -> PackedVector3Array:
	var mpu := MapScale.metres_per_unit
	var points: PackedVector2Array = data["points"]
	var vertices: PackedVector3Array = drape.call(points)
	var raise: PackedFloat32Array = data["raise"]
	var out := PackedVector3Array()
	for i in vertices.size():
		var y := vertices[i].y
		if raise.size() == vertices.size():
			y = maxf(y, raise[i])
		out.append(Vector3(points[i].x * mpu, y * mpu, points[i].y * mpu))
	return out


func test_lower_road_ribbon_is_unchanged_and_never_raised() -> void:
	var grid := _grid(Elevation.overpass_roads())
	var flat := RoadRibbonChunks.new(grid)
	var raised := RoadRibbonChunks.new(grid, [], false, null, slope_drape)
	assert_true(raised.elevation() != null, "the fixture has a raised road")
	var before := flat.plan(ORIGIN, CELL, Vector2i.ZERO)
	var after := raised.plan(ORIGIN, CELL, Vector2i.ZERO)
	for key: String in ["points", "indices", "uv", "dirs", "custom0", "custom1", "lift"]:
		assert_eq(after[key], before[key], "%s byte-identical" % key)
	assert_true((before["raise"] as PackedFloat32Array).is_empty(), "nothing raised before")
	var raise: PackedFloat32Array = after["raise"]
	var points: PackedVector2Array = after["points"]
	assert_eq(raise.size(), points.size())
	var mpu := MapScale.metres_per_unit
	var expressway := 0
	for i in points.size():
		var p := points[i] * mpu
		if absf(p.y) < 12.0 and absf(p.x) > 60.0:
			expressway += 1
			assert_eq(raise[i], RoadRibbons.RAISE_NONE, "the class-1 road stays on the ground")
	assert_true(expressway > 100, "%d expressway vertices" % expressway)


func test_raised_ribbon_lies_on_the_profile() -> void:
	var grid := _grid(Elevation.overpass_roads())
	var chunks := RoadRibbonChunks.new(grid, [], false, null, slope_drape)
	var elevation := chunks.elevation()
	var data := chunks.plan(ORIGIN, CELL, Vector2i.ZERO)
	var draped := _draped(data, slope_drape)
	var mpu := MapScale.metres_per_unit
	var uv: PackedVector2Array = data["uv"]
	# The vertices of the north approach (x = 0, z 20 .. 300 m, on the carriageway).
	var prof := elevation.profile(Elevation.NORTH)
	var checked := 0
	for i in draped.size():
		var v := draped[i]
		if absf(v.x) > 3.0 or v.z < 25.0 or v.z > 290.0 or absf(uv[i].y) > 3.0:
			continue
		var expected := maxf(prof.height_at(v.z - 20.0), 2.0)
		assert_true(
			absf(v.y - expected) <= 0.1, "vertex at z %.1f: %.3f vs %.3f" % [v.z, v.y, expected]
		)
		checked += 1
	assert_true(checked > 50, "%d approach vertices checked" % checked)
	# On the deck: the deck top.
	var top := elevation.profile(Elevation.DECK).height[0]
	var on_deck := 0
	var raise: PackedFloat32Array = data["raise"]
	for i in draped.size():
		var v := draped[i]
		if absf(v.x) < 6.0 and absf(v.z) < 15.0 and raise[i] > RoadRibbons.RAISE_NONE:
			on_deck += 1
			assert_true(absf(v.y - top) <= 0.1, "deck vertex %.3f vs %.3f" % [v.y, top])
	assert_true(on_deck > 0)
	assert_true(mpu > 0.0)


func test_ramp_meets_the_terrain_without_a_step() -> void:
	var grid := _grid(Elevation.overpass_roads())
	var chunks := RoadRibbonChunks.new(grid, [], false, null, slope_drape)
	var data := chunks.plan(ORIGIN, CELL, Vector2i.ZERO)
	var draped := _draped(data, slope_drape)
	# Along the north approach's centre: consecutive heights never jump more than a grade step.
	var line := {}
	var uv: PackedVector2Array = data["uv"]
	for i in draped.size():
		var v := draped[i]
		if absf(v.x) < 4.0 and v.z > 25.0 and v.z < 300.0 and absf(uv[i].y) < 4.0:
			line[snappedf(v.z, 0.01)] = v.y
	var zs := line.keys()
	zs.sort()
	for k in range(1, zs.size()):
		var dz: float = zs[k] - zs[k - 1]
		var dy: float = absf(float(line[zs[k]]) - float(line[zs[k - 1]]))
		assert_true(
			dy <= RoadElevation.GRADE_OTHER * dz + 0.05, "step %.3f m over %.2f m" % [dy, dz]
		)


func test_structures_stand_on_the_ground_in_two_meshes() -> void:
	var grid := _grid(Elevation.overpass_roads())
	var chunks := RoadRibbonChunks.new(grid, [], false, null, slope_drape)
	var mpu := MapScale.metres_per_unit
	var rect := Rect2(ORIGIN * mpu, Vector2.ONE * CELL * mpu)
	var made := RoadStructures.build(
		chunks.elevation(),
		rect,
		_metres_ground(slope_drape),
		chunks.half_widths(),
		chunks.verges(),
		mpu
	)
	var concrete := RoadStructures.mesh(made["concrete"], RoadStructures.concrete_material())
	var bank := RoadStructures.mesh(made["bank"], RoadStructures.bank_material())
	assert_true(concrete != null and bank != null, "a deck and embankments")
	assert_eq(concrete.get_surface_count() + bank.get_surface_count(), 2, "two draws")
	# The 40 m deck needs one pier pair off the expressway at most; none on it.
	for spot: Array in RoadStructures.pier_spots(
		chunks.elevation(),
		chunks.elevation().profile(Elevation.DECK),
		chunks.half_widths(),
		chunks.verges()
	):
		var at: Vector2 = spot[0]
		assert_true(absf(at.y) > 10.0, "no pier on the lower road (%.1f)" % at.y)
	# The embankment feet lie at or under the ground.
	var vertices: PackedVector3Array = (made["bank"] as Array)[0]
	var ground := _metres_ground(slope_drape)
	var below := 0
	for v in vertices:
		var p := Vector2(v.x, v.z) * mpu
		var g: float = (ground.call(PackedVector2Array([p])) as PackedFloat32Array)[0]
		assert_true(
			v.y * mpu >= g - RoadEarthworks.FOOT_SINK_M - 0.01, "no vertex deep underground"
		)
		if v.y * mpu < g:
			below += 1
	assert_true(below > 0, "the feet reach into the ground")


func test_viaduct_piers_reach_the_ground_at_most_30_m_apart() -> void:
	var roads := RoadGeometry.new()
	Elevation.add_run(
		roads,
		PackedVector2Array([Vector2(500, -100), Vector2(500, 100)]),
		3,
		RoadGeometry.FLAG_BRIDGE,
		1
	)
	var grid := _grid(roads)
	var chunks := RoadRibbonChunks.new(grid, [], false, null, valley_drape)
	var elevation := chunks.elevation()
	var prof := elevation.profile(0)
	var spots := RoadStructures.pier_spots(elevation, prof, chunks.half_widths(), chunks.verges())
	assert_true(spots.size() >= 6, "%d pier pairs over 200 m" % spots.size())
	var last := -100.0
	for spot: Array in spots:
		var at: Vector2 = spot[0]
		assert_true(at.y - last <= RoadStructures.PIER_SPAN_M + 1e-3, "span %.1f" % (at.y - last))
		last = at.y
	assert_true(100.0 - last <= RoadStructures.PIER_SPAN_M + 1e-3)
	# The columns' feet: the lowest vertices of the concrete near each pier are on the ground.
	var mpu := MapScale.metres_per_unit
	var made := RoadStructures.build(
		elevation,
		Rect2(Vector2(400, -150), Vector2(200, 300)),
		_metres_ground(valley_drape),
		chunks.half_widths(),
		chunks.verges(),
		mpu
	)
	assert_true(int(made["piers"]) > 0)
	var vertices: PackedVector3Array = (made["concrete"] as Array)[0]
	var ground := _metres_ground(valley_drape)
	for spot: Array in spots:
		var at: Vector2 = spot[0]
		var centre: float = (ground.call(PackedVector2Array([at])) as PackedFloat32Array)[0]
		if float(spot[2]) - RoadElevation.DECK_M - centre < RoadStructures.PIER_MIN_M + 1.0:
			continue  # the deck rests near the ground here: no column
		var lowest := INF
		for v in vertices:
			if Vector2(v.x, v.z).distance_to(at / mpu) < 4.0 / mpu:
				lowest = minf(lowest, v.y * mpu)
		# The column's flat foot touches the ground at its lowest corner.
		var g := INF
		for v in vertices:
			var p := Vector2(v.x, v.z) * mpu
			if p.distance_to(at) < 4.0 and absf(v.y * mpu - lowest) < 1e-3:
				g = minf(g, (ground.call(PackedVector2Array([p])) as PackedFloat32Array)[0])
		assert_true(absf(lowest - g) <= 0.1, "pier foot %.2f vs ground %.2f" % [lowest, g])


func test_no_junction_patch_at_a_grade_separated_crossing() -> void:
	var grid := _grid(Elevation.overpass_roads())
	var joins := RoadRibbons.junctions(grid)
	for patch: Dictionary in joins["patches"]:
		var node: Vector2 = patch["node"]
		assert_true(node.distance_to(Vector2.ZERO) > 15.0, "no patch at the crossing")
	var cuts: Dictionary = joins["cuts"]
	assert_true(not cuts.has(Elevation.EXPRESSWAY), "the lower road is not cut")


func test_plant_clearance_covers_the_raised_roads() -> void:
	# The vegetation masks clear the road plan's lines (RoadRibbons.plan): every raised run is in
	# it with its whole ribbon width, so decks and embankment tops carry no plants.
	var grid := _grid(Elevation.overpass_roads())
	var plan := RoadRibbons.plan(grid)
	var lines: Array = plan["lines"]
	var halves: Array = plan["half_widths"]
	var mpu := MapScale.metres_per_unit
	var chunks := RoadRibbonChunks.new(grid, [], false, null, slope_drape)
	for run in chunks.elevation().raised_runs():
		var poly := grid.roads().run_polyline(run)
		var found := false
		for k in lines.size():
			var line: PackedVector2Array = lines[k]
			if (
				line[0].distance_to(poly[0] / mpu) < 1e-4
				and line[-1].distance_to(poly[-1] / mpu) < 1e-4
			):
				found = true
				var whole := chunks.half_widths()[run] + chunks.verges()[run]
				assert_true(
					absf((halves[k] as PackedFloat32Array)[0] * mpu - whole) < 1e-3,
					"run %d cleared over its whole width" % run
				)
		assert_true(found, "raised run %d in the clearance plan" % run)


func test_same_input_same_meshes_and_no_roads_no_structures() -> void:
	var grid := _grid(Elevation.overpass_roads())
	var a := RoadRibbonChunks.new(grid, [], false, null, slope_drape)
	var b := RoadRibbonChunks.new(grid, [], false, null, slope_drape)
	assert_eq(a.plan(ORIGIN, CELL, Vector2i.ZERO), b.plan(ORIGIN, CELL, Vector2i.ZERO))
	var mpu := MapScale.metres_per_unit
	var rect := Rect2(ORIGIN * mpu, Vector2.ONE * CELL * mpu)
	var ground := _metres_ground(slope_drape)
	assert_eq(
		RoadStructures.build(a.elevation(), rect, ground, a.half_widths(), a.verges(), mpu),
		RoadStructures.build(b.elevation(), rect, ground, b.half_widths(), b.verges(), mpu)
	)
	# The street grid (no bridge, no layer) gets no profile at all.
	var street := RoadRibbonChunks.new(
		preload("res://tests/unit/test_road_ribbons_threads.gd")._street_grid(),
		[],
		false,
		null,
		slope_drape
	)
	assert_true(street.elevation() == null)


func test_field_adds_the_structure_nodes() -> void:
	var manager := ChunkManager.new(ChunkRings.new())
	manager.threads = false
	var field := RoadRibbonField.new()
	var ok := field.setup(
		_grid(Elevation.overpass_roads()),
		null,
		slope_drape,
		null,
		Rect2(-40, -40, 80, 80),
		ORIGIN,
		manager
	)
	assert_true(ok)
	var plan := field.plan_part(Vector2i.ZERO, 0, 1)
	assert_true(plan[2] != null and plan[3] != null, "concrete and embankment meshes")
	field.build_chunk(Vector2i.ZERO, [plan])
	var names := []
	for node in field.chunk_nodes():
		names.append(String(node.name).get_slice("_", 0))
	assert_true("Overpasses" in names and "Embankments" in names, str(names))
	field.free()
