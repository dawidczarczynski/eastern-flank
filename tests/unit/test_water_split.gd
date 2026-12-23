extends TestCase
## TASK-303: the water terrain is shaped in independent parts (WorkSplit) that the view shares
## between threads. Whoever runs the parts, in whatever order, the result is the same bit for bit;
## the box index and the shore query equal the plain algorithms they replaced.

const TerrainTests := preload("res://tests/unit/test_water_terrain.gd")

static var _serial: WaterTerrain


## Runs the parts last to first (a completion order threads could give).
class Backwards:
	extends WorkSplit

	func run(work: Callable, count: int) -> void:
		for k in range(count - 1, -1, -1):
			work.call(k)


func before_all() -> void:
	_serial = _shape(null)


func after_all() -> void:
	_serial = null


## A rolling DEM (metres).
static func _hills(p: Vector2) -> float:
	return 100.0 + 6.0 * sin(p.x / 180.0) + 5.0 * cos(p.y / 140.0) + p.y * 0.004


## Two rivers, a lake off its ground (so the heightfield is pulled) and a second one beside it.
func _shape(split: WorkSplit) -> WaterTerrain:
	var base: TerrainTests = TerrainTests.new()
	var water := WaterGeometry.new()
	base._add_reach(water, TerrainTests._arc(500.0), 24.0)
	base._add_reach(water, TerrainTests._line(Vector2(-900, 700), Vector2(-100, -900), 60.0), 9.0)
	base._add_lake(water, TerrainTests._square(Vector2(-500, -500), 130.0), 112.0)
	base._add_lake(water, TerrainTests._square(Vector2(-200, -520), 60.0), 104.0)
	var settings := base._settings(60.0)
	var bounds := Rect2(-1000.0, -1000.0, 2000.0, 2000.0)
	var field := RenderHeightfield.from_dem(_hills, bounds, settings)
	return WaterTerrain.from_field(field, water, 1.0, Vector2(1.0, 0.0), settings, null, split)


## Everything the shaping makes, as bytes.
static func _bytes(t: WaterTerrain) -> PackedByteArray:
	return var_to_bytes(
		[
			t.heightfield._chunks,
			[t._seg, t._seg_start, t._seg_list, t._zone_start, t._zone_list],
			[t._edges, t._edge_start, t._edge_list, t._inside, t._area_levels],
			[t._dry_cells, t._carve_cells, t._fades, t._bands],
		]
	)


func test_the_water_terrain_is_the_same_whoever_runs_the_parts() -> void:
	assert_true(_serial.network.reaches.size() >= 2 and _serial.network.bodies.size() == 2)
	assert_true(_serial._fades[0] > _serial.settings.fade_m, "the first lake pulls the ground")
	var want := _bytes(_serial)
	assert_true(_bytes(_shape(Backwards.new())) == want, "parts last to first")
	assert_true(_bytes(_shape(WorkerCrew.new("Parts"))) == want, "parts on the worker pool")


func test_bands_cover_every_row_once_in_order() -> void:
	var rows := func(from: int, to: int) -> Array: return range(from, to)
	for split: WorkSplit in [WorkSplit.new(), Backwards.new(), WorkerCrew.new("Rows")]:
		var all: Array = []
		for part: Array in split.bands(rows, 23, 5):
			all.append_array(part)
		assert_eq(all, range(23))
		assert_eq(split.bands(rows, 0, 5), [])


func test_the_box_index_equals_registering_box_by_box() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 303
	var origin := Vector2(-40.0, 25.0)
	var dims := Vector2i(37, 61)
	var boxes: Array[Rect2] = []
	for k in 300:  # some reach past the grid, some lie off it
		var at := origin + Vector2(rng.randf_range(-40.0, 300.0), rng.randf_range(-40.0, 460.0))
		boxes.append(Rect2(at, Vector2(rng.randf_range(0.0, 50.0), rng.randf_range(0.0, 50.0))))
	var pairs := PackedInt32Array()
	for k in boxes.size():
		WaterCells.register(pairs, origin, dims, 7.0, boxes[k], k)
	var want := WaterCells.compress(pairs, dims.x * dims.y)
	var box_of := func(k: int) -> Rect2: return boxes[k]
	for split: WorkSplit in [WorkSplit.new(), Backwards.new(), WorkerCrew.new("Boxes")]:
		assert_eq(WaterCells.index_boxes(box_of, 300, origin, dims, 7.0, split), want)
	assert_eq(
		WaterCells.index_boxes(box_of, 0, origin, dims, 7.0, WorkSplit.new()),
		WaterCells.compress(PackedInt32Array(), dims.x * dims.y),
		"no boxes"
	)


func test_the_shore_query_equals_measuring_every_edge() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 303
	var two := 0
	for k in 4000:
		var p := Vector2(rng.randf_range(-720.0, -60.0), rng.randf_range(-720.0, -300.0))
		var cell := _serial._cell_index(p, _serial._shore_cell, _serial._shore_dims)
		var got := _serial._shore_distances_at(cell, p)
		assert_eq(got, _every_edge(_serial, cell, p), str(p))
		two += 1 if got.size() == 4 else 0
	assert_true(two > 50, "points near both lakes: %d" % two)


## `_shore_distances_at` before TASK-303: the signed distance of every edge of the cell.
static func _every_edge(t: WaterTerrain, cell: int, p: Vector2) -> PackedFloat64Array:
	var nearest := PackedFloat64Array()
	if cell < 0:
		return nearest
	for k in range(t._edge_start[cell], t._edge_start[cell + 1]):
		var e := t._edge_list[k]
		var r := t._edge_distance(e, p)
		var body := t._edges[e * WaterTerrain._EDGE + 4]
		var at := WaterTerrain._pair_of(nearest, body)
		if at < 0:
			nearest.append(body)
			nearest.append(r)
		elif absf(r) < absf(nearest[at + 1]):
			nearest[at + 1] = r
	var inner := t._inside[cell] - 1
	if inner >= 0 and WaterTerrain._pair_of(nearest, inner) < 0:
		nearest.append(inner)
		nearest.append(-t._band)
	return nearest


## The meshes' arrays made ahead on the pool are the ones `build` makes itself.
func test_prepared_water_meshes_equal_the_ones_built_at_once() -> void:
	var at_once := WaterSurfaces.build(_serial)
	WaterSurfaces.prepare(_serial, true)
	var prepared := WaterSurfaces.build(_serial)
	assert_eq(WaterSurfaces._prepared, [], "taken")
	assert_eq(prepared.get_child_count(), 2)
	for name: String in ["Reaches", "Lakes"]:
		var a := (at_once.get_node(name) as MeshInstance3D).mesh.surface_get_arrays(0)
		var b := (prepared.get_node(name) as MeshInstance3D).mesh.surface_get_arrays(0)
		assert_true(var_to_bytes(a) == var_to_bytes(b), name)
	at_once.free()
	prepared.free()
	# Prepared for another water: joined, not used.
	WaterSurfaces.prepare(_serial, true)
	var none := WaterSurfaces.build(null)
	assert_eq(none.get_child_count(), 0)
	none.free()
	WaterSurfaces.prepare(null, true)
	assert_eq(WaterSurfaces._prepared, [], "dropped")
