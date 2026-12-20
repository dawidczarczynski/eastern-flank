extends TestCase
## Bridge sites per chunk (TASK-275h, BridgeSiteLookup): the cells of any grid together hold
## exactly the whole-cut WaterBridges.sites (same positions, directions, spans), a site lies in one
## cell only, the merge across a cell border keeps the whole-cut site, a cell's sites do not depend
## on the query order or the thread, and the consumers – the road cut at decks (RoadRibbonChunks),
## the decks per chunk (RoadRibbonField `Bridges_<x>_<z>`) and the road furniture – give the
## whole-cut result with them.

const Fixtures := preload("res://tests/fixtures.gd")
const Chunks := preload("res://tests/unit/test_road_ribbon_chunks.gd")
const GAP_M := 120.0
const SIDE := 8
const ORIGIN := Vector2(-0.37, -0.61)

static var _grid: HexGrid
static var _water: WaterTerrain
static var _whole: Array[Dictionary] = []


func before_all() -> void:
	_grid = _streets()
	_water = _river_and_lake()
	_whole = WaterBridges.sites(_grid, _water)


func after_all() -> void:
	_grid = null
	_water = null
	_whole = []


func after_each() -> void:
	MapScale.reset()


## A street grid (SIDE x SIDE crossings, GAP_M apart, gentle kinks) whose runs crossing the river
## carry FLAG_BRIDGE (so the deck cuts them), plus a road along the river that weaves across it
## (shallow crossings close together: the merge).
static func _streets() -> HexGrid:
	var roads := RoadGeometry.new()
	for line in SIDE:
		for k in SIDE - 1:
			for across in 2:
				var a := Vector2(k * GAP_M, line * GAP_M)
				var b := Vector2((k + 1) * GAP_M, line * GAP_M)
				var mid := (a + b) * 0.5 + Vector2(0.0, 3.0 * sin(roads.run_count()))
				var pts := PackedVector2Array([a, mid, b])
				if across == 1:
					for i in pts.size():
						pts[i] = Vector2(pts[i].y, pts[i].x)
				var flags := RoadGeometry.FLAG_BRIDGE if _crosses_river(pts) else 0
				_add_run(roads, pts, 1 + roads.run_count() % 4, flags)
	var weave := PackedVector2Array()
	for i in 30:
		var x := 60.0 + i * 20.0
		weave.append(Vector2(x, _river_z(x) + 14.0 * sin(i * 1.3)))
	_add_run(roads, weave, 4, 0)
	var grid := Fixtures.plains_grid(2)
	grid.set_roads(roads)
	return grid


static func _add_run(roads: RoadGeometry, pts: PackedVector2Array, klass: int, flags: int) -> void:
	roads.run_way_ids.append(roads.run_count() + 1)
	roads.run_starts.append(0)
	roads.run_sizes.append(pts.size())
	roads.run_classes.append(klass)
	roads.run_surfaces.append(roads.run_count() % 3)
	roads.run_widths.append(0.0)
	roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
	roads.run_flags.append(flags)
	roads.run_layers.append(0)
	roads.run_points.append_array(pts)


## The river's centre line: a meander across the grid.
static func _river_z(x: float) -> float:
	return 420.0 + 70.0 * sin(x / 90.0)


static func _crosses_river(pts: PackedVector2Array) -> bool:
	var above := false
	var below := false
	for p in pts:
		above = above or p.y < _river_z(p.x)
		below = below or p.y > _river_z(p.x)
	return above and below


## The meandering river, a lake on the grid's far corner with a river through it, and one data
## bridge (OSM) on the meander.
static func _river_and_lake() -> WaterTerrain:
	var water := WaterGeometry.new()
	var river := PackedVector2Array()
	for i in 101:
		var x := -200.0 + i * 15.0
		river.append(Vector2(x, _river_z(x)))
	_add_reach(water, river, 14.0)
	var through := PackedVector2Array()
	for i in 61:
		through.append(Vector2(600.0 + i * 1.0, 500.0 + i * 15.0))
	_add_reach(water, through, 8.0)
	water.polygon_ids.append(1)
	water.polygon_kinds.append(WaterGeometry.PolygonKind.STILL)
	water.polygon_levels.append(95.0)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(1)
	var ring := PackedVector2Array(
		[Vector2(560, 760), Vector2(560, 900), Vector2(720, 900), Vector2(720, 760)]
	)
	water.ring_sizes.append(ring.size())
	water.ring_points.append_array(ring)
	water.bridge_way_ids.append(99)
	water.bridge_kinds.append(0)
	water.bridge_positions.append(Vector2(240.0, _river_z(240.0)))
	water.bridge_lengths.append(26.0)
	var settings := WaterTerrainSettings.shipped()
	var field := RenderHeightfield.from_dem(
		func(p: Vector2) -> float: return 100.0 + p.x * 0.002,
		Rect2(-600.0, -600.0, 2400.0, 2400.0),
		settings
	)
	var mpu := MapScale.metres_per_unit
	return WaterTerrain.from_field(field, water, mpu, Vector2(1.0 / mpu, 0.0), settings)


static func _add_reach(water: WaterGeometry, points: PackedVector2Array, width: float) -> void:
	water.reach_ids.append(water.reach_count() + 1)
	water.reach_starts.append(0)
	water.reach_sizes.append(points.size())
	water.reach_classes.append(WaterGeometry.ReachClass.RIVER)
	water.reach_flags.append(0)
	water.reach_names.append("")
	for p in points:
		water.reach_points.append(p)
		water.reach_widths.append(width)
		water.reach_width_sources.append(WaterGeometry.WidthSource.TAG)


## One key per site: every field bit for bit.
static func _key(site: Dictionary) -> String:
	var keys: Array = site.keys()
	keys.sort()
	var parts := PackedStringArray()
	for k: String in keys:
		parts.append("%s=%s" % [k, var_to_bytes(site[k]).hex_encode()])
	return ";".join(parts)


static func _multiset(sites: Array[Dictionary], into: Dictionary = {}) -> Dictionary:
	for site in sites:
		var key := _key(site)
		into[key] = int(into.get(key, 0)) + 1
	return into


## The cells of side `size` (origin ORIGIN) covering every site and road of the fixture.
static func _cells(size: float, origin := ORIGIN) -> Array[Vector2i]:
	var box := Rect2(Vector2(-300.0, -300.0) / MapScale.metres_per_unit, Vector2.ZERO)
	box = box.expand(Vector2(1300.0, 1300.0) / MapScale.metres_per_unit)
	var lo := Vector2i(((box.position - origin) / size).floor())
	var hi := Vector2i(((box.end - origin) / size).floor())
	var cells: Array[Vector2i] = []
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			cells.append(Vector2i(x, z))
	return cells


## A road chunk grid origin whose borders x = 500 m and z = 430 m cut the fixture: the meander
## crosses chunk borders.
static func _deck_origin() -> Vector2:
	return (
		Vector2(500.0, 430.0) / MapScale.metres_per_unit - Vector2.ONE * RoadRibbonField.CHUNK_UNITS
	)


static func _rect(cell: Vector2i, size: float) -> Rect2:
	return Rect2(ORIGIN + Vector2(cell) * size, Vector2.ONE * size)


func test_the_cells_together_hold_exactly_the_whole_cut_sites() -> void:
	assert_true(_whole.size() >= 12, "%d sites" % _whole.size())
	var whole := _multiset(_whole)
	for size: float in [0.7, 2.0, 8.0]:
		var lookup := BridgeSiteLookup.of_water(_grid, _water)
		var union := {}
		for cell in _cells(size):
			_multiset(lookup.sites_in(_rect(cell, size)), union)
		assert_eq(union, whole, "cells of %.1f units" % size)


func test_the_merge_drops_crossings_like_the_whole_cut() -> void:
	# The weaving road crosses the meander several times within a deck length: the whole cut keeps
	# fewer sites than crossings, and the lookup keeps the same ones.
	var lookup := BridgeSiteLookup.of_water(_grid, _water)
	var candidates := 0
	for tile: Vector2i in FeatureRibbonPlanner.clearance_index(_grid)[
		FeatureRibbonPlanner.Kind.ROAD
	]:
		candidates += lookup._candidates_of(tile).size()
	assert_true(candidates > _whole.size(), "%d crossings, %d sites" % [candidates, _whole.size()])
	assert_eq(_multiset(lookup.all_sites()), _multiset(_whole))


func test_a_site_on_a_cell_border_belongs_to_one_cell() -> void:
	var lookup := BridgeSiteLookup.of_water(_grid, _water)
	var site: Dictionary = _whole[_whole.size() / 2]
	var at: Vector2 = site["position"]
	var right := lookup.sites_in(Rect2(at, Vector2(1.0, 1.0)))
	var left := lookup.sites_in(Rect2(at - Vector2(1.0, 0.0), Vector2(1.0, 1.0)))
	var above := lookup.sites_in(Rect2(at - Vector2(0.0, 1.0), Vector2(1.0, 1.0)))
	assert_true(_multiset(right).has(_key(site)), "the cell starting at the point holds it")
	assert_false(_multiset(left).has(_key(site)), "the cell ending at it does not")
	assert_false(_multiset(above).has(_key(site)), "nor the one above")


func test_two_crossings_closer_than_the_merge_across_a_border_give_one_site() -> void:
	var roads := RoadGeometry.new()
	_add_run(roads, PackedVector2Array([Vector2(300, 200), Vector2(300, 700)]), 3, 0)
	_add_run(roads, PackedVector2Array([Vector2(306, 200), Vector2(306, 700)]), 3, 0)
	var grid := Fixtures.plains_grid(2)
	grid.set_roads(roads)
	var whole := WaterBridges.sites(grid, _water)
	var near: Array[Dictionary] = []
	for site in whole:
		if absf((site["position"] as Vector2).x * MapScale.metres_per_unit - 303.0) < 10.0:
			near.append(site)
	assert_eq(near.size(), 1, "the whole cut merges the two crossings")
	var border := 303.0 / MapScale.metres_per_unit
	for lookup_first in [true, false]:
		var lookup := BridgeSiteLookup.of_water(grid, _water)
		var west := Rect2(Vector2(border - 4.0, -4.0), Vector2(4.0, 12.0))
		var east := Rect2(Vector2(border, -4.0), Vector2(4.0, 12.0))
		var a := lookup.sites_in(west if lookup_first else east)
		var b := lookup.sites_in(east if lookup_first else west)
		var union := _multiset(a)
		_multiset(b, union)
		assert_eq(union, _multiset(whole), "one site, the whole cut's")


func test_a_cells_sites_do_not_depend_on_order_or_threads() -> void:
	var size := 1.5
	var cells := _cells(size)
	var forward := BridgeSiteLookup.of_water(_grid, _water)
	var expected := {}
	for cell in cells:
		expected[cell] = _multiset(forward.sites_in(_rect(cell, size)))
	var backward := BridgeSiteLookup.of_water(_grid, _water)
	var reversed := cells.duplicate()
	reversed.reverse()
	for cell: Vector2i in reversed:
		assert_eq(_multiset(backward.sites_in(_rect(cell, size))), expected[cell], "%s" % cell)
	var pooled := BridgeSiteLookup.of_water(_grid, _water)
	var got := []
	got.resize(cells.size())
	var job := func(i: int) -> void: got[i] = pooled.sites_in(_rect(cells[i], size))
	var task := WorkerThreadPool.add_group_task(job, cells.size(), 4, true, "test")
	WorkerThreadPool.wait_for_group_task_completion(task)
	for i in cells.size():
		var sites: Array[Dictionary] = []
		sites.assign(got[i])
		assert_eq(_multiset(sites), expected[cells[i]], "threaded %s" % cells[i])


func test_no_water_keeps_the_whole_cut_path_and_an_empty_cell_has_no_sites() -> void:
	assert_false(FeatureRibbons.bridges_per_chunk(_grid, null, true), "hex bridges stay whole")
	assert_false(FeatureRibbons.bridges_per_chunk(_grid, _water, false), "not chunked")
	assert_true(FeatureRibbons.bridges_per_chunk(_grid, _water, true))
	var given: Array[Dictionary] = [{"position": Vector2(1.0, 1.0), "span_m": 20.0}]
	var fixed := BridgeSiteLookup.fixed(given)
	assert_false(fixed.per_chunk())
	assert_eq(fixed.sites_in(Rect2(0, 0, 2, 2)), given)
	assert_eq(fixed.sites_in(Rect2(2, 0, 2, 2)).size(), 0)
	var lookup := BridgeSiteLookup.of_water(_grid, _water)
	assert_eq(lookup.sites_in(Rect2(-40.0, -40.0, 8.0, 8.0)).size(), 0, "no road, no water")
	var bare := Fixtures.plains_grid(2)
	assert_eq(BridgeSiteLookup.of_water(bare, _water).sites_in(Rect2(-9, -9, 30, 30)).size(), 1)


func test_road_cells_with_lookup_sites_are_the_whole_cut_mesh() -> void:
	var lookup := BridgeSiteLookup.of_water(_grid, _water)
	var chunks := RoadRibbonChunks.new(_grid, [], false, lookup)
	var whole := RoadRibbons.mesh(_grid, _whole)
	var plain := RoadRibbons.mesh(_grid, [])
	assert_true(
		(
			(whole["indices"] as PackedInt32Array).size()
			!= (plain["indices"] as PackedInt32Array).size()
		),
		"the decks cut the bridge runs"
	)
	var expected := Chunks._triangles(whole)
	var union := {}
	for cell in _cells(2.0):
		Chunks._triangles(chunks.plan(ORIGIN, 2.0, cell), union)
	assert_eq(union, expected)


func test_chunk_decks_are_the_whole_cut_bridges_mesh() -> void:
	var drape := func(points: PackedVector2Array, lift: float) -> PackedVector3Array:
		var out := PackedVector3Array()
		for p in points:
			out.append(Vector3(p.x, 0.01 * p.x + 0.02 * p.y + lift, p.y))
		return out
	var field := RoadRibbonField.new()
	var lookup := BridgeSiteLookup.of_water(_grid, _water)
	var flat := func(points: PackedVector2Array) -> PackedVector3Array:
		return drape.call(points, 0.0)
	var area := Rect2(-24.0, -24.0, 48.0, 48.0)
	var origin := _deck_origin()
	assert_true(field.setup(_grid, lookup, flat, null, area, origin, null, false, drape))
	var whole_node := Bridges.build(_whole, drape)
	var expected := _deck_triangles(whole_node.mesh as ArrayMesh)
	whole_node.free()
	var union := {}
	var with_decks := 0
	for cell in _cells(RoadRibbonField.CHUNK_UNITS, origin):
		var plan := field.plan_part(cell, 0, 4)
		var decks: ArrayMesh = plan[1]
		assert_eq(decks == null, field.chunk_sites(cell).is_empty(), "decks only with sites")
		if decks != null:
			with_decks += 1
			_deck_triangles(decks, union)
		assert_true(field.plan_part(cell, 1, 4)[1] == null, "only the first part has decks")
	assert_true(with_decks >= 2, "%d chunks with decks" % with_decks)
	assert_eq(union, expected)
	field.free()


static func _deck_triangles(mesh: ArrayMesh, into: Dictionary = {}) -> Dictionary:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for t in vertices.size() / 3:
		var values := PackedVector3Array()
		for c in 3:
			values.append(vertices[3 * t + c])
			values.append(normals[3 * t + c])
		var key := var_to_bytes(values)
		into[key] = int(into.get(key, 0)) + 1
	return into


func test_unloading_a_chunk_frees_its_bridges_node() -> void:
	var rings := ChunkRings.new()
	rings.build_factor = 1.0
	rings.reach_m = {RoadRibbonField.LAYER: 30.0 * MapScale.metres_per_unit}
	var manager := ChunkManager.new(rings)
	manager.threads = false
	var field := RoadRibbonField.new()
	var drape := func(points: PackedVector2Array, lift: float) -> PackedVector3Array:
		return OverlayGeometry.drape_with(
			points, func(_x: float, _z: float) -> float: return 0.0, lift
		)
	var flat := func(points: PackedVector2Array) -> PackedVector3Array:
		return drape.call(points, 0.0)
	var lookup := BridgeSiteLookup.of_water(_grid, _water)
	var area := Rect2(-24.0, -24.0, 48.0, 48.0)
	assert_true(field.setup(_grid, lookup, flat, null, area, _deck_origin(), manager, false, drape))
	manager.register(field.chunk_layer())
	manager.update(Vector2(500.0, 430.0) / MapScale.metres_per_unit)
	manager.finish_all()
	var decks := field.bridge_nodes()
	assert_true(decks.size() >= 2, "%d Bridges nodes" % decks.size())
	var names := {}
	for node in decks:
		assert_true(String(node.name).begins_with("Bridges_"), node.name)
		names[node.name] = true
	assert_eq(names.size(), decks.size(), "one Bridges node per chunk")
	manager.update(Vector2(400.0, 400.0))
	manager.finish_all()
	assert_eq(field.bridge_nodes().size(), 0, "the far chunks are freed")
	for node in decks:
		assert_true(not is_instance_valid(node) or node.is_queued_for_deletion(), "freed")
	manager.clear()
	field.free()


func test_road_furniture_with_lookup_sites_is_the_whole_cut_furniture() -> void:
	var rules := RoadFurnitureRules.load_default()
	var runs := RoadFurnitureRuns.runs_of(_grid)
	var whole := RoadFurniturePlanner.new(
		rules, runs, {}, 7, RoadFurnitureField.metre_sites(_whole)
	)
	var lookup := BridgeSiteLookup.of_water(_grid, _water)
	# Asked before any road chunk was planned: the lookup plans the sites itself.
	var chunked := RoadFurniturePlanner.new(rules, runs, {}, 7)
	chunked.bridge_source = func(area_m: Rect2) -> Array[Dictionary]:
		var mpu := MapScale.metres_per_unit
		return RoadFurnitureField.metre_sites(
			lookup.sites_near(Rect2(area_m.position / mpu, area_m.size / mpu))
		)
	var side := RoadFurnitureField.CHUNK_UNITS * MapScale.metres_per_unit
	var gaps := 0
	for x in range(-1, ceili(1000.0 / side)):
		for z in range(-1, ceili(1000.0 / side)):
			var rect := Rect2(Vector2(x, z) * side, Vector2.ONE * side)
			var expected := whole.plan_rect(rect)
			assert_eq(chunked.plan_rect(rect), expected, "chunk %d, %d" % [x, z])
			gaps += expected.size()
	assert_true(gaps > 0, "the street grid has furniture")
	var without := RoadFurniturePlanner.new(rules, runs, {}, 7)
	var differs := false
	for site in _whole:
		var at: Vector2 = (site["position"] as Vector2) * MapScale.metres_per_unit
		var rect := Rect2(at - Vector2.ONE * side * 0.5, Vector2.ONE * side)
		differs = differs or without.plan_rect(rect) != whole.plan_rect(rect)
	assert_true(differs, "the decks change the furniture near them")
