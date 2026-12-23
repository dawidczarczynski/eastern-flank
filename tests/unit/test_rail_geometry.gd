extends TestCase
## The real railway lines as data (TASK-305): the packed form of the importer, the cut of a layer
## and their way into the grid.

## tools/test_import_map.py (RailLinesTest.test_pack_round_trip...) packs the same two runs.
const PACKED := (
	"TEdaMVgAAAB42mNiYGBgBWJGEAEDjAwMzFAmEwOEzcjOxMjJwML+" + "AsgxZITIbf3///86IG0MpM9C1XNBMQDwgwnE"
)
const FOLDER := "user://test_rail_merge/"
const SAMPLE := "res://tests/fixtures/maps/sample_layer/"


## `runs`: [id, start, points, class, tracks, flags].
static func rails(runs: Array) -> RailGeometry:
	var out := RailGeometry.new()
	for run: Array in runs:
		var points := PackedVector2Array(run[2])
		out.run_ids.append(run[0])
		out.run_starts.append(run[1])
		out.run_sizes.append(points.size())
		out.run_classes.append(run[3])
		out.run_tracks.append(run[4])
		out.run_flags.append(run[5])
		out.run_layers.append(0)
		out.run_points.append_array(points)
	return out


static func _packed() -> RailGeometry:
	var out := RailGeometry.new()
	out.packed = Marshalls.base64_to_raw(PACKED)
	return out


func test_the_importers_bytes_fill_the_arrays() -> void:
	var made := _packed()
	assert_eq(made.problem(), "")
	assert_eq(made.run_ids, PackedInt64Array([1281, 1 << 40]))
	assert_eq(made.run_starts, PackedInt32Array([3, 0]))
	assert_eq(made.run_sizes, PackedInt32Array([2, 3]))
	assert_eq(made.run_classes, PackedByteArray([1, 7]))
	assert_eq(made.run_tracks, PackedByteArray([2, 1]))
	assert_eq(made.run_flags, PackedByteArray([9, 0]))
	assert_eq(made.run_layers, PackedInt32Array([-1, 2]))
	var points := [Vector2(100, -20.5), Vector2(130.5, 0), Vector2(0, 0), Vector2(-7.5, 1)]
	points.append(Vector2(9.9, 2))
	assert_eq(made.run_points, PackedVector2Array(points))


func test_broken_bytes_give_no_lines() -> void:
	var data := Marshalls.base64_to_raw(PACKED)
	var made := RailGeometry.new()
	made.packed = data.slice(0, 40)
	assert_false(made.has_data())
	data[0] = 0
	made.packed = data
	assert_false(made.has_data())
	made.run_sizes.append(2)
	assert_true(made.problem() != "")


func _layer(by_chunk: Dictionary) -> TacticalLayer:
	var grid := HexGrid.new()
	for r in 16:
		for c in 32:
			grid.set_terrain(MapTiles.offset_to_axial(c, r), Terrain.Type.PLAINS)
	var layer := TacticalLayer.from_grid(grid, 32, 16, 250.0, 0.0, 0.0, 16)
	for key: Vector2i in by_chunk:
		var chunk := TacticalChunk.new()
		chunk.rails = by_chunk[key]
		layer.add_cover_chunk(key, chunk)
	return layer


func test_a_cut_joins_the_chunks_and_ends_at_its_edge() -> void:
	# One line of three vertices, 6.5 km between two of them; each chunk has the segments it touches.
	var line := [Vector2(-500, 1000), Vector2(500, 1000), Vector2(7000, 1000)]
	var layer := _layer(
		{
			Vector2i(0, 0): rails([[9, 0, line, 1, 2, 0]]),
			Vector2i(1, 0): rails([[9, 1, line.slice(1), 1, 2, 0]]),
		}
	)
	var region := Rect2i(12, 2, 8, 6)
	var made := RegionRails.cut(layer, region)
	assert_eq(made.problem(), "")
	assert_eq(made.run_count(), 1, "a segment two chunks store is one")
	assert_eq(made.run_ids[0], 9)
	assert_eq(int(made.run_tracks[0]), 2)
	var corner := Hex.to_world(MapTiles.offset_to_axial(12, 2), Hex.SIZE)
	var mpu := layer.metres_per_world_unit()
	assert_true(absf(made.run_points[0].y - (1000.0 - corner.z * mpu)) < 0.01)
	assert_true(absf(made.run_points[0].x - (-125.0 - RegionRails.MARGIN_M)) < 0.01)
	assert_true(absf(made.run_points[1].x - (8 * 250.0 + RegionRails.MARGIN_M)) < 0.01)
	assert_eq(RegionRails.cut(layer, Rect2i(12, 10, 8, 6)).run_count(), 0)
	assert_eq(RegionRails.cut(null, region).run_count(), 0)


func test_a_cut_keeps_the_runs_of_a_line_and_their_order() -> void:
	var layer := _layer(
		{
			Vector2i(0, 0):
			rails(
				[
					[9, 0, [Vector2(0, 0), Vector2(600, 0)], 1, 1, 0],
					[9, 1, [Vector2(600, 0), Vector2(640, 0)], 1, 1, RailGeometry.FLAG_BRIDGE],
					[9, 2, [Vector2(640, 0), Vector2(900, 0)], 1, 1, 0],
					[4, 0, [Vector2(0, 90), Vector2(900, 90)], 3, 1, 0],
				]
			)
		}
	)
	var made := RegionRails.cut(layer, Rect2i(0, 0, 12, 8))
	assert_eq(made.run_ids, PackedInt64Array([4, 9, 9, 9]))
	assert_eq(made.run_starts, PackedInt32Array([0, 0, 1, 2]))
	assert_eq(made.run_flags, PackedByteArray([0, 0, 1, 0]))


func test_the_grid_asks_its_source_once_and_notices_new_lines() -> void:
	var grid := HexGrid.new()
	assert_eq(grid.rails(), null)
	var version := grid.rail_version()
	var calls := [0]
	grid.set_rails_source(
		func() -> RailGeometry:
			calls[0] += 1
			return _packed()
	)
	assert_true(grid.rail_version() > version)
	assert_eq(grid.rails(), grid.rails())
	assert_eq(calls[0], 1)
	version = grid.rail_version()
	grid.set_rails(null)
	assert_true(grid.rail_version() > version)
	assert_eq(grid.rails(), null)


func test_rail_files_go_into_the_binary_chunks_and_change_nothing_else() -> void:
	var tool: GDScript = load("res://tools/layer_to_res_main.gd")
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var text := load(SAMPLE + "chunk_1_0.tres") as TacticalChunk
	assert_eq(ResourceSaver.save(text, FOLDER + "chunk_1_0.res"), OK)
	assert_eq(ResourceSaver.save(_packed(), FOLDER + "rails_1_0.tres"), OK)
	assert_eq(tool.merge_rails(FOLDER), 1)
	assert_eq(DirAccess.get_files_at(FOLDER), PackedStringArray(["chunk_1_0.res"]))
	var back := (
		ResourceLoader.load(FOLDER + "chunk_1_0.res", "", ResourceLoader.CACHE_MODE_IGNORE)
		as TacticalChunk
	)
	assert_eq(back.rails.run_points, _packed().run_points)
	back.rails = text.rails
	assert_true(tool.same(text, back))
	var bytes := FileAccess.get_file_as_bytes(FOLDER + "chunk_1_0.res")
	assert_eq(ResourceSaver.save(_packed(), FOLDER + "rails_1_0.tres"), OK)
	assert_eq(tool.merge_rails(FOLDER), 0, "the same lines again: the file stays")
	assert_eq(FileAccess.get_file_as_bytes(FOLDER + "chunk_1_0.res"), bytes)
	for file: String in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER + file)
	DirAccess.remove_absolute(FOLDER)


func test_the_shipped_layer_has_the_station_of_suwalki() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	var made := RegionRails.cut(layer, Rect2i(680, 678, 40, 30))
	assert_eq(made.problem(), "")
	assert_true(made.run_count() > 60, "%d runs" % made.run_count())
	assert_true(made.run_tracks.has(2))
	var again := RegionRails.cut(layer, Rect2i(680, 678, 40, 30))
	assert_eq(again.run_points, made.run_points)
