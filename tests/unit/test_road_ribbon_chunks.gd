extends TestCase
## The real-road ribbon planned per cell (TASK-275b, RoadRibbonChunks): the cells together are the
## whole-cut RoadRibbons.mesh triangle for triangle (none twice, none missing), shared cross
## sections are bit-identical, a junction's patches belong to its node's cell, and a cell's plan
## depends on the cell alone.

const Threads := preload("res://tests/unit/test_road_ribbons_threads.gd")
const Fixtures := preload("res://tests/fixtures.gd")
const ORIGIN := Vector2(-0.37, -0.61)

static var _grid: HexGrid
static var _sites: Array[Dictionary] = []
static var _chunks: RoadRibbonChunks
static var _whole: Dictionary


func before_all() -> void:
	_grid = _street_grid_with_bridge()
	_sites = [{"position": Vector2(700.0, 30.0) / MapScale.metres_per_unit, "span_m": 24.0}]
	_chunks = RoadRibbonChunks.new(_grid, _sites)
	_whole = RoadRibbons.mesh(_grid, _sites)


func after_all() -> void:
	_grid = null
	_chunks = null
	_whole = {}


func after_each() -> void:
	MapScale.reset()


## The street grid of test_road_ribbons_threads plus a bridge run, a 2-point run and a 1-point run.
static func _street_grid_with_bridge() -> HexGrid:
	var grid := Threads._street_grid()
	var roads := grid.roads()
	var extra: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(560.0, 30.0), Vector2(840.0, 30.0)]),
		PackedVector2Array([Vector2(-200.0, 400.0), Vector2(-120.0, 470.0)]),
		PackedVector2Array([Vector2(-300.0, -300.0)]),
	]
	var flags: Array[int] = [RoadGeometry.FLAG_BRIDGE, 0, 0]
	var copy := RoadGeometry.new()
	for i in roads.run_count():
		_add_run(copy, roads.run_polyline(i), roads.run_classes[i], roads.run_flags[i])
	for k in extra.size():
		_add_run(copy, extra[k], 3, flags[k])
	grid.set_roads(copy)
	return grid


static func _add_run(roads: RoadGeometry, pts: PackedVector2Array, klass: int, flags: int) -> void:
	roads.run_way_ids.append(roads.run_count() + 1)
	roads.run_starts.append(roads.run_points.size())
	roads.run_sizes.append(pts.size())
	roads.run_classes.append(klass)
	roads.run_surfaces.append(roads.run_count() % 3)
	roads.run_widths.append(0.0)
	roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
	roads.run_flags.append(flags)
	roads.run_layers.append(0)
	roads.run_points.append_array(pts)


## The cells of `size` (world units) that cover the roads of `grid`.
static func _cells(grid: HexGrid, size: float, origin := ORIGIN) -> Array[Vector2i]:
	var box := Rect2()
	var first := true
	for p in grid.roads().run_points:
		var at := p / MapScale.metres_per_unit
		box = Rect2(at, Vector2.ZERO) if first else box.expand(at)
		first = false
	box = box.grow(1.0)
	var lo := Vector2i(((box.position - origin) / size).floor())
	var hi := Vector2i(((box.end - origin) / size).floor())
	var cells: Array[Vector2i] = []
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			cells.append(Vector2i(x, z))
	return cells


## One key per vertex: its position and every attribute, bit for bit.
static func _vertex(data: Dictionary, i: int) -> PackedByteArray:
	var points: PackedVector2Array = data["points"]
	var uv: PackedVector2Array = data["uv"]
	var custom0: PackedFloat32Array = data["custom0"]
	var custom1: PackedFloat32Array = data["custom1"]
	var lift: PackedFloat32Array = data["lift"]
	var values := PackedFloat32Array([points[i].x, points[i].y, uv[i].x, uv[i].y, lift[i]])
	values.append_array(custom0.slice(4 * i, 4 * i + 4))
	values.append_array(custom1.slice(4 * i, 4 * i + 4))
	return values.to_byte_array()


## Triangle (its three vertex keys in index order) -> how often it occurs.
static func _triangles(data: Dictionary, into: Dictionary = {}) -> Dictionary:
	var indices: PackedInt32Array = data["indices"]
	for t in indices.size() / 3:
		var key := PackedByteArray()
		for c in 3:
			key.append_array(_vertex(data, indices[3 * t + c]))
		into[key] = int(into.get(key, 0)) + 1
	return into


static func _area(data: Dictionary) -> float:
	var points: PackedVector2Array = data["points"]
	var indices: PackedInt32Array = data["indices"]
	var total := 0.0
	for t in indices.size() / 3:
		var a := points[indices[3 * t]]
		total += absf((points[indices[3 * t + 1]] - a).cross(points[indices[3 * t + 2]] - a)) * 0.5
	return total


func test_the_cells_together_are_the_whole_cut_mesh() -> void:
	var whole := _triangles(_whole)
	assert_true(whole.size() > 10000, "%d triangles" % whole.size())
	for size: float in [2.0, 4.0]:
		var union := {}
		var cells := 0
		for cell in _cells(_grid, size):
			var data := _chunks.plan(ORIGIN, size, cell)
			if (data["indices"] as PackedInt32Array).size() > 0:
				cells += 1
			_triangles(data, union)
		assert_true(cells > 4, "the roads span %d cells of %.0f" % [cells, size])
		var missing := 0
		var extra := 0
		for key: PackedByteArray in whole:
			if int(union.get(key, 0)) != int(whole[key]):
				missing += 1
		for key: PackedByteArray in union:
			if int(union[key]) != int(whole.get(key, 0)):
				extra += 1
		assert_eq(missing, 0, "cells %.0f: whole-cut triangles not drawn once" % size)
		assert_eq(extra, 0, "cells %.0f: triangles not in the whole cut" % size)


func test_a_cross_section_on_a_cell_border_is_bit_identical_on_both_sides() -> void:
	var mpu := MapScale.metres_per_unit
	var grid := Fixtures.plains_grid(4)
	var roads := RoadGeometry.new()
	_add_run(roads, PackedVector2Array([Vector2(-300.0, 20.0), Vector2(300.0, 40.0)]), 3, 0)
	grid.set_roads(roads)
	var chunks := RoadRibbonChunks.new(grid)
	var west := chunks.plan(Vector2.ZERO, 4.0, Vector2i(-1, 0))
	var east := chunks.plan(Vector2.ZERO, 4.0, Vector2i(0, 0))
	var west_keys := {}
	var west_uv: PackedVector2Array = west["uv"]
	for i in west_uv.size():
		west_keys[_vertex(west, i)] = true
	var shared := 0
	var east_uv: PackedVector2Array = east["uv"]
	var east_points: PackedVector2Array = east["points"]
	var max_west := 0.0
	for p in west["points"] as PackedVector2Array:
		max_west = maxf(max_west, p.x)
	for i in east_uv.size():
		if east_points[i].x <= max_west + 1e-6:
			shared += 1
			assert_true(west_keys.has(_vertex(east, i)), "east vertex %d is the west one" % i)
	assert_eq(shared, 4, "one shared cross section of four vertices")
	var whole := RoadRibbons.mesh(grid)
	assert_true(absf(_area(west) + _area(east) - _area(whole)) < 1e-9 * mpu, "no gap, no overlap")


func test_a_junction_is_drawn_whole_by_its_node_cell() -> void:
	# A crossing of four diagonal arms, its node just inside cell (0, 0) at a corner of four cells.
	var mpu := MapScale.metres_per_unit
	var node := Vector2(0.5, 0.5)
	var grid := Fixtures.plains_grid(4)
	var roads := RoadGeometry.new()
	for dir: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]:
		_add_run(roads, PackedVector2Array([node, node + dir.normalized() * 200.0]), 3, 0)
	grid.set_roads(roads)
	var chunks := RoadRibbonChunks.new(grid)
	var whole := RoadRibbons.mesh(grid)
	var whole_patches := _patch_triangles(whole)
	assert_true(whole_patches > 0, "the crossing has a patch")
	var union := {}
	for x in range(-2, 2):
		for z in range(-2, 2):
			var cell := Vector2i(x, z)
			var data := chunks.plan(Vector2.ZERO, 1.0, cell)
			var patches := _patch_triangles(data)
			if cell == Vector2i.ZERO:
				assert_eq(patches, whole_patches, "the node's cell holds every patch triangle")
			else:
				assert_eq(patches, 0, "cell %s holds no patch" % cell)
			if cell in [Vector2i(-1, -1), Vector2i(-1, 0), Vector2i(0, -1)]:
				assert_true((data["indices"] as PackedInt32Array).size() > 0, "arm in %s" % cell)
			_triangles(data, union)
	# Arm cuts as in the whole cut: every triangle once.
	assert_eq(union, _triangles(whole))
	assert_true(mpu > 0.0)


static func _patch_triangles(data: Dictionary) -> int:
	var indices: PackedInt32Array = data["indices"]
	var custom1: PackedFloat32Array = data["custom1"]
	var count := 0
	for t in indices.size() / 3:
		if custom1[4 * indices[3 * t] + 3] == 1.0:
			count += 1
	return count


func test_a_cell_plan_depends_on_the_cell_alone() -> void:
	var cells := _cells(_grid, 4.0)
	var alone := {}
	for cell in cells:
		alone[cell] = _chunks.plan(ORIGIN, 4.0, cell)
	var reversed := cells.duplicate()
	reversed.reverse()
	var pooled := WorkerBlocks.run(
		reversed.size(),
		func(k: int) -> Dictionary: return _chunks.plan(ORIGIN, 4.0, reversed[k]),
		true
	)
	for k in reversed.size():
		var mine: Dictionary = pooled[k]
		for key: String in alone[reversed[k]]:
			assert_eq(mine[key], alone[reversed[k]][key], "%s %s" % [reversed[k], key])


func test_an_empty_cell_and_short_runs() -> void:
	var data := _chunks.plan(ORIGIN, 1.0, Vector2i(400, 400))
	for key: String in data:
		assert_eq((data[key] as Variant).size(), 0, "empty cell: no %s" % key)
	# The 1-point run draws nothing, the 2-point run is a strip (in the whole cut and the cells).
	var mpu := MapScale.metres_per_unit
	var short := _chunks.plan(
		Vector2.ZERO, 4.0, Vector2i((Vector2(-160.0, 435.0) / mpu / 4.0).floor())
	)
	assert_true((short["indices"] as PackedInt32Array).size() >= 6, "the 2-point run is drawn")
	var lone := _chunks.plan(Vector2.ZERO, 1.0, Vector2i((Vector2(-300.0, -300.0) / mpu).floor()))
	assert_eq((lone["indices"] as PackedInt32Array).size(), 0, "a 1-point run draws nothing")


func test_a_run_on_a_cell_border_line_is_drawn_by_one_cell() -> void:
	var mpu := MapScale.metres_per_unit
	var grid := Fixtures.plains_grid(4)
	var roads := RoadGeometry.new()
	# Along z = 0, the border between cell rows -1 and 0.
	_add_run(roads, PackedVector2Array([Vector2(10.0, 0.0), Vector2(250.0, 0.0)]), 3, 0)
	grid.set_roads(roads)
	var chunks := RoadRibbonChunks.new(grid)
	var north := chunks.plan(Vector2.ZERO, 4.0, Vector2i(0, -1))
	var south := chunks.plan(Vector2.ZERO, 4.0, Vector2i(0, 0))
	assert_eq((north["indices"] as PackedInt32Array).size(), 0, "nothing in the row above")
	assert_eq(_triangles(south), _triangles(RoadRibbons.mesh(grid)))
	assert_true(mpu > 0.0)


func test_bridge_runs_are_cut_at_the_decks_as_in_the_whole_cut() -> void:
	# The bridge run of the fixture crosses the site at x = 700 m: no section within the deck.
	var mpu := MapScale.metres_per_unit
	var cell := Vector2i(((Vector2(700.0, 30.0) / mpu - ORIGIN) / 2.0).floor())
	var data := _chunks.plan(ORIGIN, 2.0, cell)
	var uv: PackedVector2Array = data["uv"]
	var points: PackedVector2Array = data["points"]
	var custom1: PackedFloat32Array = data["custom1"]
	for i in points.size():
		var p := points[i] * mpu
		if absf(p.y - 30.0) < 1.0 and custom1[4 * i + 3] == 0.0 and absf(uv[i].y) < 4.0:
			assert_true(absf(p.x - 700.0) >= 11.9, "a bridge section under the deck at %s" % p)


## TASK-275m: the road chunks are 8 units; the ribbon of the four 8-unit chunks of a 16-unit chunk
## is the 16-unit chunk's triangle for triangle (within 0.05 m: here bit for bit), with a junction
## lying on two of the 8-unit borders – no gap, no doubled ribbon.
func test_eight_unit_chunks_draw_the_sixteen_unit_ribbon_at_borders_and_junctions() -> void:
	var mpu := MapScale.metres_per_unit
	# The crossing at (19, 19) x 60 m lies exactly on the inner borders of the 16-unit chunk (0, 0).
	var node := Vector2(19.0, 19.0) * Threads.GAP_M / mpu
	var origin := node - Vector2.ONE * RoadRibbonField.CHUNK_UNITS
	assert_eq(RoadRibbonField.CHUNK_UNITS, 8.0)
	var big := _triangles(_chunks.plan(origin, 16.0, Vector2i.ZERO))
	var small := {}
	var drawn := 0
	for cell: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		var data := _chunks.plan(origin, 8.0, cell)
		if (data["indices"] as PackedInt32Array).size() > 0:
			drawn += 1
		_triangles(data, small)
	assert_eq(drawn, 4, "the street grid crosses every 8-unit chunk")
	assert_true(big.size() > 1000, "%d triangles" % big.size())
	assert_eq(small, big, "8-unit chunks = the 16-unit chunk, triangle for triangle")
