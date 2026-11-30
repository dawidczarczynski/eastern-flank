extends TestCase
## Reach fades of the water meshes (TASK-223e playtest fix): no fade-in at a chain continuation,
## a reach into a lake fades into its surface.

static var _water: WaterTerrain


func before_all() -> void:
	var map := ImportedMap.find(&"suwalki")
	var grid := map.to_grid()
	MapScale.apply_map_id(&"suwalki")
	_water = WaterTerrain.for_grid(grid, map.metres_per_world_unit())
	# Every reach gets a surface here: on Suwalki all sources and chain continuations are ditches,
	# which have none in the shipped look (WaterSurfaces.draws_surface); the fades are what is tested.
	var settings := _water.settings.duplicate() as WaterTerrainSettings
	settings.bed_min_steps = 0.0
	_water.settings = settings


func after_all() -> void:
	_water = null


## Fade factors (CUSTOM0.w) of the vertices of reach `index` in `arrays` (reach_arrays of `water`):
## the fade of every vertex pair of reach `index` in `arrays`, empty when the reach has no surface
## mesh (too narrow, WaterSurfaces.draws_surface).
func _fades(water: WaterTerrain, arrays: Array, index: int) -> PackedFloat32Array:
	var settings := WaterBankSettings.shipped()
	if not WaterSurfaces.draws_surface(water.network.reaches[index], water):
		return PackedFloat32Array()
	var first := 0
	for r in index:
		if WaterSurfaces.draws_surface(water.network.reaches[r], water):
			first += (
				2 * WaterSurfaces.reach_plan(water.network.reaches[r], settings)["points"].size()
			)
	var count: int = (
		2 * WaterSurfaces.reach_plan(water.network.reaches[index], settings)["points"].size()
	)
	var custom: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
	var out := PackedFloat32Array()
	for v in range(first, first + count, 2):
		out.append(custom[v * 4 + 3])
	return out


func _straight_reach(from: Vector2, to: Vector2, width := 4.0) -> WaterNetwork.Reach:
	var reach := WaterNetwork.Reach.new()
	reach.points = PackedVector2Array([from, to])
	reach.width = PackedFloat32Array([width, width])
	reach.surface = PackedFloat32Array([10.0, 10.0])
	reach.along = PackedFloat32Array([0.0, from.distance_to(to)])
	return reach


func _fixture_water(net: WaterNetwork) -> WaterTerrain:
	var water := WaterTerrain.new()
	water.network = net
	water.metres_per_unit = 1.0
	return water


func test_a_chain_continuation_does_not_fade_in() -> void:
	var net := _water.network
	var arrays := WaterSurfaces.reach_arrays(_water, WaterBankSettings.shipped())
	var found := 0
	for j in net.junctions:
		if j.kind != WaterNetwork.JunctionKind.CONFLUENCE:
			continue
		var next := net.reaches[j.other]
		if j.position.distance_to(next.points[0]) > WaterSurfaces.JOIN_M:
			continue
		assert_true(WaterSurfaces.starts_at_junction(net, j.other), "reach %d continues" % j.other)
		if not WaterSurfaces.draws_surface(next, _water):
			continue
		found += 1
		assert_eq(
			_fades(_water, arrays, j.other)[0], 1.0, "alpha 1 at the start of reach %d" % j.other
		)
	assert_true(found >= 1, "Suwalki has chain continuations")


func test_a_source_still_fades_in() -> void:
	var net := _water.network
	var arrays := WaterSurfaces.reach_arrays(_water, WaterBankSettings.shipped())
	var sources := 0
	for r in net.reaches.size():
		if (
			WaterSurfaces.starts_at_junction(net, r)
			or not WaterSurfaces.draws_surface(net.reaches[r], _water)
		):
			continue
		sources += 1
		assert_eq(_fades(_water, arrays, r)[0], 0.0, "source %d starts transparent" % r)
	assert_true(sources > 0)


func test_a_reach_that_ends_in_a_lake_fades_into_it() -> void:
	var net := WaterNetwork.new()
	net.reaches.append(_straight_reach(Vector2(0, 0), Vector2(100, 0)))
	var lake := WaterNetwork.Body.new()
	lake.kind = WaterGeometry.PolygonKind.STILL
	lake.level = 10.0
	lake.rings = [
		PackedVector2Array(
			[Vector2(100, -50), Vector2(200, -50), Vector2(200, 50), Vector2(100, 50)]
		)
	]
	net.bodies.append(lake)
	var junction := WaterNetwork.Junction.new()
	junction.kind = WaterNetwork.JunctionKind.INFLOW
	junction.reach = 0
	junction.other = 0
	junction.at_start = false
	junction.position = Vector2(100, 0)
	net.junctions.append(junction)
	assert_true(WaterSurfaces.ends_in_lake(net, 0))
	var water := _fixture_water(net)
	var fades := _fades(water, WaterSurfaces.reach_arrays(water, WaterBankSettings.shipped()), 0)
	# A source reach: transparent at the start, and again where it meets the lake.
	assert_eq(fades[0], 0.0)
	assert_eq(fades[fades.size() - 1], 0.0, "no strip drawn on the lake")
	var widths := WaterSurfaces.LAKE_FADE_WIDTHS * 4.0
	assert_eq(
		WaterSurfaces.fade_at(false, true, 100.0 - widths, 100.0, 2.0), 1.0, "opaque 2.5 widths out"
	)
	assert_true(WaterSurfaces.fade_at(false, true, 95.0, 100.0, 2.0) < 0.6, "fading near the end")
	# The same reach without the inflow ends dead: it fades out there too (TASK-223j).
	net.junctions.clear()
	var plain := _fades(water, WaterSurfaces.reach_arrays(water, WaterBankSettings.shipped()), 0)
	assert_eq(plain[plain.size() - 1], 0.0)
	assert_eq(plain[plain.size() / 2], 1.0)


func test_a_dead_end_tapers_and_fades_out() -> void:
	var reach := _straight_reach(Vector2(0, 0), Vector2(300, 0), 2.0)
	var net := WaterNetwork.new()
	net.reaches.append(reach)
	assert_true(WaterSurfaces.ends_dead(net, 0), "no junction at the end")
	var plan := WaterSurfaces.reach_plan(reach, WaterBankSettings.shipped(), false, true)
	var widths: PackedFloat32Array = plan["width"]
	assert_eq(widths[0], 2.0, "full width inside")
	assert_true(widths[widths.size() - 1] < 0.6, "the tip is a point, not a cap")
	var total := 300.0
	assert_eq(WaterSurfaces.fade_at(false, false, total, total, 1.0, true), 0.0)
	assert_eq(WaterSurfaces.fade_at(false, false, 100.0, total, 1.0, true), 1.0)
	assert_true(WaterSurfaces.fade_at(false, false, 296.0, total, 1.0, true) < 1.0)


func test_a_reach_that_continues_or_joins_is_not_a_dead_end() -> void:
	var net := _water.network
	for j in net.junctions:
		if not j.at_start:
			assert_false(WaterSurfaces.ends_dead(net, j.reach))
