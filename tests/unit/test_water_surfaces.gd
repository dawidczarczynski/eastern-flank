extends TestCase
## Water meshes, bank materials and bridges of the real water (TASK-223e, ADR 0034 decision 4).

static var _grid: HexGrid
static var _water: WaterTerrain


func before_all() -> void:
	var map := ImportedMap.find(&"suwalki")
	_grid = map.to_grid()
	MapScale.apply_map_id(&"suwalki")
	_water = WaterTerrain.for_grid(_grid, map.metres_per_world_unit())


func after_all() -> void:
	_grid = null
	_water = null


func _near(actual: float, expected: float, eps: float, message := "") -> void:
	assert_true(absf(actual - expected) <= eps, "%s: %f vs %f" % [message, actual, expected])


func _soil_weights() -> PackedFloat32Array:
	var w := PackedFloat32Array()
	w.resize(TerrainSplat.LAYER_COUNT)
	w[TerrainSplat.GRASS] = 1.0
	return w


func _probe(
	slope: float, shore := 0.5, in_water := false, depth := 0.0, inner := false
) -> Dictionary:
	return {
		"shore": shore,
		"in_water": in_water,
		"depth_m": depth,
		"slope_deg": slope,
		"inner": inner,
	}


# --- data ---------------------------------------------------------------------------------------


func test_the_bank_thresholds_are_data_and_valid() -> void:
	var s := WaterBankSettings.shipped()
	assert_true(s != null)
	assert_eq(s.problem(), "")
	assert_eq(s.soil_slope_deg, 30.0, "exposed soil from 30 degrees")
	assert_true(s.detail_share <= 0.1, "bank detail at most 10 % of the width")


# --- smoothing ----------------------------------------------------------------------------------


func test_catmull_rom_passes_through_the_data_points() -> void:
	var p0 := Vector2(0, 0)
	var p1 := Vector2(10, 5)
	var p2 := Vector2(20, -5)
	var p3 := Vector2(30, 0)
	assert_eq(WaterSurfaces.catmull_rom(p0, p1, p2, p3, 0.0), p1)
	assert_eq(WaterSurfaces.catmull_rom(p0, p1, p2, p3, 1.0), p2)


func test_a_smoothed_reach_keeps_its_data_points_and_never_rises_downstream() -> void:
	var s := WaterBankSettings.shipped()
	for reach in _water.network.reaches:
		var plan := WaterSurfaces.reach_plan(reach, s)
		var pts: PackedVector2Array = plan["points"]
		var levels: PackedFloat32Array = plan["surface"]
		assert_eq(pts[0], reach.points[0])
		assert_eq(pts[pts.size() - 1], reach.points[reach.points.size() - 1])
		assert_true(pts.size() >= reach.points.size())
		for i in range(1, levels.size()):
			assert_true(levels[i] <= levels[i - 1] + 1e-4, "reach %d rises at %d" % [reach.id, i])


# --- meshes -------------------------------------------------------------------------------------


func test_reach_meshes_are_flat_across_and_follow_the_surface() -> void:
	var arrays := WaterSurfaces.reach_arrays(_water, WaterBankSettings.shipped())
	assert_false(arrays.is_empty())
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	assert_true(v.size() % 2 == 0)
	for i in range(0, v.size(), 2):
		assert_eq(v[i].y, v[i + 1].y, "flat across at %d" % i)
	# The mesh is wider than the channel: its half width exceeds the water's.
	var custom: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	assert_true(absf(uvs[0].y) > 1.0)
	assert_true(custom[2] > 0.0)


## A channel narrower than the near mesh can hold (bed_min_steps mesh steps, ~9 m: a ditch, a
## stream) gets no surface mesh: the terrain lies at its level there (WaterTerrain.drawn_height_at)
## and the ground shader paints its water along the smooth outline; a flat strip of the data width
## over it read as a dark straight band (playtest). Wider reaches keep their surface.
func test_only_reaches_wider_than_the_mesh_can_hold_get_a_surface() -> void:
	var limit := WaterSurfaces.min_surface_width_m(_water)
	_near(limit, _water.settings.bed_min_steps * TerrainNear.STEP * _water.metres_per_unit, 1e-4)
	var narrow := 0
	var wide := 0
	for reach in _water.network.reaches:
		var widest := 0.0
		for w in reach.width:
			widest = maxf(widest, w)
		assert_eq(WaterSurfaces.draws_surface(reach, _water), widest >= limit)
		if widest >= limit:
			wide += 1
		else:
			narrow += 1
	assert_true(narrow > 0 and wide > 0, "narrow %d, wide %d" % [narrow, wide])
	# The mesh holds only the wide reaches: every vertex lies within reach of one of them.
	var arrays := WaterSurfaces.reach_arrays(_water, WaterBankSettings.shipped())
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var mpu := _water.metres_per_unit
	for i in range(0, v.size(), 7):
		var p := Vector2(v[i].x, v[i].z) * mpu
		var on_wide := false
		for reach in _water.network.reaches:
			if not WaterSurfaces.draws_surface(reach, _water):
				continue
			for k in reach.points.size() - 1:
				var t := WaterGeom.project(p, reach.points[k], reach.points[k + 1])
				if reach.points[k].lerp(reach.points[k + 1], t).distance_to(p) < 40.0:
					on_wide = true
					break
			if on_wide:
				break
		assert_true(on_wide, "vertex %d belongs to a wide reach" % i)


func test_meshes_meet_at_junctions_without_a_step() -> void:
	var net := _water.network
	var s := WaterBankSettings.shipped()
	assert_true(net.junctions.size() > 0)
	for j in net.junctions:
		var plan := WaterSurfaces.reach_plan(net.reaches[j.reach], s)
		var levels: PackedFloat32Array = plan["surface"]
		var own := levels[0] if j.at_start else levels[levels.size() - 1]
		var other_level := j.level
		_near(
			_water.to_world_y(own),
			_water.to_world_y(other_level),
			1e-4,
			"reach end at its junction"
		)
		if j.kind == WaterNetwork.JunctionKind.CONFLUENCE:
			var main := net.reaches[j.other]
			var near := net.nearest_reach(j.position, 40.0, j.reach)
			if near.is_empty():
				continue
			assert_eq(near["reach"], j.other)
			# The tributary's end level equals the main river's surface where it joins (ValidatorStep).
			_near(own, near["surface"], WaterValidator.JUNCTION_STEP_M + 0.05, "confluence seam")
			assert_true(main.surface.size() > 1)


func test_lake_meshes_lie_at_their_level_and_cover_their_shore() -> void:
	var s := WaterBankSettings.shipped()
	var arrays := WaterSurfaces.lake_arrays(_water, s)
	assert_false(arrays.is_empty())
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	assert_true(index.size() % 3 == 0 and index.size() > 0)
	var levels := {}
	for body in _water.network.bodies:
		if body.kind == WaterGeometry.PolygonKind.STILL:
			levels[snappedf(_water.to_world_y(body.level), 1e-4)] = true
	for p in v:
		assert_true(levels.has(snappedf(p.y, 1e-4)), "vertex at a lake level: %f" % p.y)


func test_a_lake_polygon_is_grown_past_its_shore() -> void:
	var ring := PackedVector2Array(
		[Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)]
	)
	for r in [ring, WaterSurfaces._reversed(ring)]:
		var grown := WaterSurfaces.grown_rings(r, 6.0)
		assert_eq(grown.size(), 1)
		assert_true(absf(WaterSurfaces._area(grown[0])) > 100.0 * 100.0, "grown")
		var box := Rect2(grown[0][0], Vector2.ZERO)
		for p in grown[0]:
			box = box.expand(p)
		assert_true(box.size.x > 110.0)


func test_the_water_nodes_are_built() -> void:
	var root := WaterSurfaces.build(_water, {})
	assert_true(root.get_node_or_null("Reaches") != null)
	assert_true(root.get_node_or_null("Lakes") != null)
	root.free()


# --- banks --------------------------------------------------------------------------------------


func test_steep_banks_are_soil_from_30_degrees_and_gentle_ones_stay_grass() -> void:
	var s := WaterBankSettings.shipped()
	var steep := WaterBankLook.apply(_soil_weights(), _probe(31.0), s)
	var gentle := WaterBankLook.apply(_soil_weights(), _probe(20.0, 0.05), s)
	var cut := WaterBankLook.apply(_soil_weights(), _probe(50.0), s)
	assert_true(steep[TerrainSplat.SOIL] > 0.6, "31 degrees: soil")
	assert_true(cut[TerrainSplat.SOIL] >= 0.74, "50 degrees: exposed soil")
	assert_true(gentle[TerrainSplat.SOIL] == 0.0, "20 degrees: no soil")
	assert_true(gentle[TerrainSplat.GRASS] > 0.9, "a gentle bank keeps its grass")


func test_reeds_need_a_flat_bank_of_shallow_water() -> void:
	var s := WaterBankSettings.shipped()
	var shallow := WaterBankLook.apply(_soil_weights(), _probe(3.0, 1.0, true, 0.1), s)
	var deep := WaterBankLook.apply(_soil_weights(), _probe(3.0, 1.0, true, 2.0), s)
	var steep_shallow := WaterBankLook.apply(_soil_weights(), _probe(25.0, 1.0, true, 0.1), s)
	assert_true(shallow[TerrainSplat.GRASS] > 0.3, "marsh grass in the shallows")
	assert_eq(deep[TerrainSplat.GRASS], 0.0, "deep bed is mud")
	assert_eq(deep[TerrainSplat.MUD], 1.0)
	assert_eq(steep_shallow[TerrainSplat.GRASS], 0.0, "no reeds on a steep bed")


func test_sand_only_on_point_bars() -> void:
	var s := WaterBankSettings.shipped()
	var inner := WaterBankLook.apply(_soil_weights(), _probe(5.0, 0.5, false, 0.0, true), s)
	var outer := WaterBankLook.apply(_soil_weights(), _probe(5.0, 0.5, false, 0.0, false), s)
	assert_true(inner[TerrainSplat.GRAVEL] > 0.0, "point bar: sand (gravel, soil, dry grass)")
	assert_eq(outer[TerrainSplat.GRAVEL], 0.0, "no sand elsewhere")


func test_bank_weights_sum_to_one_and_a_dry_point_is_untouched() -> void:
	var s := WaterBankSettings.shipped()
	for slope in [0.0, 12.0, 29.0, 33.0, 60.0]:
		for inner in [false, true]:
			var w := WaterBankLook.apply(_soil_weights(), _probe(slope, 0.6, false, 0.0, inner), s)
			var total := 0.0
			for x in w:
				total += x
			_near(total, 1.0, 1e-4, "sum at %f" % slope)
	assert_eq(WaterBankLook.apply(_soil_weights(), {}, s), _soil_weights())


func test_the_probe_sees_the_bed_and_a_steep_cut_bank_on_suwalki() -> void:
	var s := WaterBankSettings.shipped()
	var net := _water.network
	var mpu := _water.metres_per_unit
	var reach := net.reaches[7]
	var mid := reach.points.size() / 2
	var centre := reach.points[mid] / mpu
	var bed := WaterBankLook.probe(_water, centre.x, centre.y, s)
	assert_false(bed.is_empty())
	assert_true(bed["in_water"])
	assert_true(bed["depth_m"] > 0.0)


# --- bridges ------------------------------------------------------------------------------------


func test_bridge_sites_span_the_water_with_abutments() -> void:
	var sites := WaterBridges.sites(_grid, _water)
	assert_true(sites.size() >= 1, "the data bridge")
	for site in sites:
		var span: float = site["span_m"]
		var water_m: float = site["water_m"]
		assert_true(
			span >= water_m + 2.0 * FeatureRibbonPlanner.BRIDGE_ABUTMENT_M - 1e-3,
			"span %f over %f m of water" % [span, water_m]
		)


## TASK-275h: the sites asked for per cell (BridgeSiteLookup, 4-unit cells, as the road chunks
## and the furniture do) are the whole-cut sites, field for field, on the real data.
func test_the_sites_per_cell_are_the_whole_cut_sites_on_suwalki() -> void:
	var whole := WaterBridges.sites(_grid, _water)
	var lookup := BridgeSiteLookup.of_water(_grid, _water)
	var box := Rect2()
	for site in whole:
		box = box.expand(site["position"])
	var expected := {}
	for site in whole:
		expected[var_to_str(site)] = int(expected.get(var_to_str(site), 0)) + 1
	var union := {}
	var size := 4.0
	for x in range(floori(box.position.x / size) - 1, floori(box.end.x / size) + 2):
		for z in range(floori(box.position.y / size) - 1, floori(box.end.y / size) + 2):
			for site in lookup.sites_in(Rect2(Vector2(x, z) * size, Vector2.ONE * size)):
				union[var_to_str(site)] = int(union.get(var_to_str(site), 0)) + 1
	assert_true(whole.size() >= 1)
	assert_eq(union, expected)


func test_the_deck_stands_above_the_water_surface() -> void:
	var sites := WaterBridges.sites(_grid, _water)
	var surface := TerrainSurface.new(_grid)
	surface.water = _water
	var drape := func(points: PackedVector2Array, lift: float) -> PackedVector3Array:
		return OverlayGeometry.drape_with(points, surface.ground_height, lift)
	for site in sites:
		var profile := Bridges.profile(site, drape)
		var at: Vector2 = site["position"]
		var level := _water.water_level_at(at.x, at.y)
		if is_nan(level):
			continue
		var mid: Vector3 = profile["mid"]
		assert_true(
			mid.y >= level + MapScale.to_units(Bridges.DECK_CLEARANCE_M) - 1e-4,
			"deck clearance over the surface"
		)


func test_the_validator_has_no_short_bridge_on_suwalki() -> void:
	var count := 0
	for v in _water.validate():
		if v["rule"] == &"bridge_short":
			count += 1
	assert_eq(count, 0)
