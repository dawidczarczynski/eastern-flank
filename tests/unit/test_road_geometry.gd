# gdlint: disable=max-public-methods
extends TestCase
## Real road geometry (TASK-202): the RoadGeometry sub-resource of ImportedMap / TacticalChunk as
## the importer writes it, the cut of a TacticalLayer (RegionRoads) and the RoadStyles lookups.
## tests/fixtures/maps/sample_map.tres and sample_layer/ are made by tools/test_import_map.py
## --make-fixtures from SYNTHETIC OSM data.

const SAMPLE_MAP := "res://tests/fixtures/maps/sample_map.tres"
const LAYER_FOLDER := "res://tests/fixtures/maps/sample_layer/"
## Two runs packed by tools/import_map_roads.py pack_runs (its test_pack_round_trips_every_field).
const PACKED_TWO_RUNS := (
	"UkdaMWIAAAB42mNiYGBgBWIRqZn7ZKBsEGCH0sxAzARmXXBgYDhgz8zGyMAIVMXM8YVJmmHVv///n/998h8kz"
	+ "wjEab9e/LcD0rGs4mA9/4EAAHRCFF0="
)

var _styles: RoadStyles


func before_each() -> void:
	_styles = RoadStyles.load_default()


func test_a_packed_block_unpacks_into_the_run_arrays() -> void:
	var roads := RoadGeometry.new()
	roads.packed = Marshalls.base64_to_raw(PACKED_TWO_RUNS)
	assert_eq(roads.problem(), "")
	assert_eq(roads.run_way_ids, PackedInt64Array([123456789012, 5]))
	assert_eq(roads.run_starts, PackedInt32Array([7, 0]))
	assert_eq(roads.run_sizes, PackedInt32Array([3, 2]))
	assert_eq(roads.run_classes, PackedInt32Array([3, 6]))
	assert_eq(roads.run_surfaces, PackedInt32Array([1, 0]))
	assert_eq(roads.run_widths, PackedFloat32Array([6.5, 1.5]))
	assert_eq(roads.run_width_sources, PackedByteArray([1, 0]))
	assert_eq(roads.run_flags, PackedInt32Array([5, 0]))
	assert_eq(roads.run_layers, PackedInt32Array([-2, 3]))
	var expected := PackedVector2Array(
		[
			Vector2(177022.8, -150876.2),
			Vector2(176988.6, -150870.0),
			Vector2(-12.3, 0.1),
			Vector2(0.0, 0.0),
			Vector2(0.1, -0.1),
		]
	)
	assert_eq(roads.run_points, expected, "the same floats as the text arrays")


func test_a_broken_packed_block_leaves_no_runs() -> void:
	var roads := RoadGeometry.new()
	var bytes := Marshalls.base64_to_raw(PACKED_TWO_RUNS)
	roads.packed = bytes.slice(0, 20)
	assert_false(roads.has_data())
	assert_eq(roads.problem(), "")


func test_a_packed_block_is_the_only_thing_saved_and_loads_back_equal() -> void:
	var roads := RoadGeometry.new()
	roads.packed = Marshalls.base64_to_raw(PACKED_TWO_RUNS)
	for info: Dictionary in roads.get_property_list():
		if StringName(info["name"]) in RoadGeometry.PACKED_FIELDS:
			assert_eq(info["usage"] & PROPERTY_USAGE_STORAGE, 0, "%s not saved" % info["name"])
	var path := "user://test_packed_roads.res"
	assert_eq(ResourceSaver.save(roads, path), OK)
	var back := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as RoadGeometry
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	assert_eq(back.run_points, roads.run_points)
	assert_eq(back.run_classes, roads.run_classes)
	assert_eq(back.run_layers, roads.run_layers)


func test_unpacked_runs_are_saved_as_arrays() -> void:
	var roads := RoadGeometry.new()
	roads.run_points = PackedVector2Array([Vector2(1.0, 2.0)])
	for info: Dictionary in roads.get_property_list():
		if info["name"] == "run_points":
			assert_true(info["usage"] & PROPERTY_USAGE_STORAGE != 0)


func test_the_sample_map_loads_with_consistent_arrays() -> void:
	var map := load(SAMPLE_MAP) as ImportedMap
	assert_eq(map.problem(), "")
	assert_true(map.roads != null and map.roads.has_data())
	assert_eq(map.roads.problem(), "")
	assert_eq(map.roads.run_count(), 2)
	assert_eq(map.roads.run_way_ids[0], 9)
	assert_eq(map.roads.run_classes[0], 3)
	assert_eq(map.roads.run_classes[1], 5)
	assert_eq(map.roads.run_polyline(1).size(), 2)
	assert_eq(map.roads.run_style(0), 3)
	assert_eq(map.roads.merged_way(9), map.roads.run_polyline(0))


func test_a_map_without_roads_has_none_and_still_has_its_hex_links() -> void:
	var map := (load(SAMPLE_MAP) as ImportedMap).duplicate() as ImportedMap
	map.roads = null
	assert_eq(map.problem(), "")
	var grid := map.to_grid()
	var linked := 0
	for c in grid.coords():
		if grid.road_links(c) != 0:
			linked += 1
	assert_true(linked > 0)


func test_a_broken_roads_resource_is_a_map_problem() -> void:
	var map := (load(SAMPLE_MAP) as ImportedMap).duplicate() as ImportedMap
	var broken := RoadGeometry.new()
	broken.run_sizes = PackedInt32Array([2])
	map.roads = broken
	assert_true(map.problem().contains("road"))


func test_run_width_reads_the_data_for_class_defaults() -> void:
	var roads := RoadGeometry.new()
	roads.run_way_ids = PackedInt64Array([1, 2, 3])
	roads.run_starts = PackedInt32Array([0, 0, 0])
	roads.run_sizes = PackedInt32Array([2, 2, 2])
	roads.run_classes = PackedInt32Array([2, 2, 1])
	roads.run_surfaces = PackedInt32Array([0, 1, 0])
	roads.run_widths = PackedFloat32Array([99.0, 11.0, 7.5])
	roads.run_width_sources = PackedByteArray([0, RoadGeometry.WidthSource.TAG, 0])
	roads.run_flags = PackedInt32Array([0, RoadGeometry.FLAG_BRIDGE, RoadGeometry.FLAG_ONEWAY])
	roads.run_layers = PackedInt32Array([0, 1, 0])
	roads.run_points = PackedVector2Array(
		[
			Vector2(0, 0),
			Vector2(10, 0),
			Vector2(0, 5),
			Vector2(10, 5),
			Vector2(0, 9),
			Vector2(10, 9)
		]
	)
	assert_eq(roads.problem(), "")
	assert_eq(roads.run_width_m(0, _styles), 8.5, "class default: from the data, not the file")
	assert_eq(roads.run_width_m(1, _styles), 11.0, "tag width")
	assert_eq(roads.run_width_m(2, _styles), 7.5, "motorway carriageway")
	assert_true(roads.run_has_flag(1, RoadGeometry.FLAG_BRIDGE))
	assert_false(roads.run_has_flag(0, RoadGeometry.FLAG_BRIDGE))
	assert_true(roads.run_has_flag(2, RoadGeometry.FLAG_ONEWAY))
	assert_eq(roads.run_polyline(2), PackedVector2Array([Vector2(0, 9), Vector2(10, 9)]))
	assert_eq(_styles.surface(roads.run_style(1)), RoadStyles.SURFACE_ASPHALT)


func test_two_loads_are_identical() -> void:
	var a := (load(SAMPLE_MAP) as ImportedMap).roads
	var b := ResourceLoader.load(SAMPLE_MAP, "", ResourceLoader.CACHE_MODE_IGNORE) as ImportedMap
	assert_eq(a.run_points, b.roads.run_points)
	assert_eq(a.run_way_ids, b.roads.run_way_ids)


func test_the_committed_layer_chunks_carry_roads_with_start_indices() -> void:
	var layer := TacticalLayer.from_folder(LAYER_FOLDER)
	assert_true(layer != null)
	var found := 0
	for key in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1)]:
		var roads := layer.roads_chunk(key)
		if roads != null:
			assert_eq(roads.problem(), "")
			found += roads.run_count()
	assert_true(found > 0)
	assert_true(layer.roads_chunk(Vector2i(50, 50)) == null)


func _tile_x(layer: TacticalLayer, column: int, row: int) -> Vector2:
	var world := Hex.to_world(MapTiles.offset_to_axial(column, row), Hex.SIZE)
	return Vector2(world.x, world.z) * layer.metres_per_world_unit()


## A 12 x 12 layer in chunks of 8 with way 7 along row 4 over tiles 2..9: chunk (0, 0) holds the
## vertices 0..5 (tiles 2..7), chunk (1, 0) the vertices 5..7 (tiles 7..9).
func _layer_with_a_way() -> TacticalLayer:
	var grid := HexGrid.new()
	for r in 12:
		for c in 12:
			grid.set_terrain(MapTiles.offset_to_axial(c, r), Terrain.Type.PLAINS)
	var layer := TacticalLayer.from_grid(grid, 12, 12, 250.0, 0.0, 0.0, 8)
	var points: Array[Vector2] = []
	for c in range(2, 10):
		points.append(_tile_x(layer, c, 4))
	layer.add_cover_chunk(Vector2i(0, 0), _chunk(points.slice(0, 6), 0))
	layer.add_cover_chunk(Vector2i(1, 0), _chunk(points.slice(5, 8), 5))
	return layer


func _chunk(points: Array, start: int) -> TacticalChunk:
	var chunk := TacticalChunk.new()
	var roads := RoadGeometry.new()
	roads.run_way_ids = PackedInt64Array([7])
	roads.run_starts = PackedInt32Array([start])
	roads.run_sizes = PackedInt32Array([points.size()])
	roads.run_classes = PackedInt32Array([5])
	roads.run_surfaces = PackedInt32Array([3])
	roads.run_widths = PackedFloat32Array([3.0])
	roads.run_width_sources = PackedByteArray([0])
	roads.run_flags = PackedInt32Array([0])
	roads.run_layers = PackedInt32Array([0])
	roads.run_points = PackedVector2Array(points)
	chunk.roads = roads
	return chunk


func test_a_cut_gives_the_roads_in_the_cuts_frame() -> void:
	var layer := _layer_with_a_way()
	var region := Rect2i(2, 0, 6, 8)
	var corner := _tile_x(layer, 2, 0)
	var cut := RegionRoads.cut(layer, region, 0.0)
	assert_eq(cut.problem(), "")
	assert_eq(cut.run_count(), 1)
	assert_eq(cut.run_way_ids[0], 7)
	assert_eq(cut.run_starts[0], 0)
	var line := cut.run_polyline(0)
	assert_eq(line.size(), 6, "tiles 2..7")
	assert_true(line[0].distance_to(_tile_x(layer, 2, 4) - corner) < 0.001)
	assert_true(line[5].distance_to(_tile_x(layer, 7, 4) - corner) < 0.001)
	assert_eq(cut.run_classes[0], 5)
	assert_eq(cut.run_surfaces[0], 3)


func test_neighbouring_chunk_runs_merge_into_one_way() -> void:
	var layer := _layer_with_a_way()
	var cut := RegionRoads.cut(layer, Rect2i(0, 0, 12, 12), 100.0)
	assert_eq(cut.run_count(), 1, "one run rebuilt from two chunks")
	assert_eq(cut.run_polyline(0).size(), 8)
	assert_eq(cut.run_starts[0], 0)


func test_a_way_that_leaves_the_cut_and_comes_back_becomes_two_runs() -> void:
	var layer := _layer_with_a_way()
	var roads := layer.roads_chunk(Vector2i(0, 0))
	# Move vertex 3 (tile 5) far away from the cut: the way leaves and re-enters.
	var points: PackedVector2Array = roads.run_points
	points[3] = points[3] + Vector2(0.0, 100000.0)
	roads.run_points = points
	var cut := RegionRoads.cut(layer, Rect2i(0, 0, 12, 12), 100.0)
	assert_eq(cut.run_count(), 2)
	assert_eq(cut.run_starts[0], 0)
	assert_eq(cut.run_starts[1], 4)


func test_a_layer_without_roads_cuts_to_nothing() -> void:
	var grid := HexGrid.new()
	for r in 12:
		for c in 12:
			grid.set_terrain(MapTiles.offset_to_axial(c, r), Terrain.Type.PLAINS)
	var layer := TacticalLayer.from_grid(grid, 12, 12, 250.0, 0.0, 0.0, 8)
	assert_false(RegionRoads.cut(layer, Rect2i(0, 0, 12, 12), 100.0).has_data())
	assert_false(RegionRoads.cut(null, Rect2i(0, 0, 12, 12), 100.0).has_data())


func test_the_cut_is_deterministic() -> void:
	var layer := _layer_with_a_way()
	var a := RegionRoads.cut(layer, Rect2i(2, 0, 6, 8), 50.0)
	var b := RegionRoads.cut(layer, Rect2i(2, 0, 6, 8), 50.0)
	assert_eq(a.run_points, b.run_points)
	assert_eq(a.run_starts, b.run_starts)


func test_default_style_is_five_metre_gravel() -> void:
	assert_eq(_styles.width_m(0), 5.0)
	assert_eq(_styles.surface(0), RoadStyles.SURFACE_GRAVEL)
	assert_eq(_styles.verge_m(0), 0.0)
	assert_eq(_styles.marking(0), RoadClassStyle.Marking.NONE)
	assert_false(_styles.has_ruts(0))
	assert_eq(_styles.width_m(RoadStyles.make_style(14, 0)), 5.0, "unknown class id: default")


func test_class_widths_surfaces_and_verges() -> void:
	var widths := [7.5, 8.5, 5.0, 4.5, 3.0, 1.5]
	for i in 6:
		assert_eq(_styles.width_m(RoadStyles.make_style(i + 1, 0)), widths[i])
	assert_eq(_styles.surface(RoadStyles.make_style(2, 0)), RoadStyles.SURFACE_ASPHALT)
	assert_eq(_styles.surface(RoadStyles.make_style(5, 0)), RoadStyles.SURFACE_GRAVEL)
	assert_eq(_styles.surface(RoadStyles.make_style(6, 0)), RoadStyles.SURFACE_DIRT)
	assert_eq(
		_styles.surface(RoadStyles.make_style(5, RoadStyles.SURFACE_ASPHALT)),
		RoadStyles.SURFACE_ASPHALT,
		"the tag overrides the class default"
	)
	for class_id in [1, 2, 3, 4]:
		assert_eq(_styles.verge_m(RoadStyles.make_style(class_id, 0)), 1.5)
	assert_eq(_styles.verge_m(RoadStyles.make_style(5, 0)), 1.0)
	assert_eq(_styles.verge_m(RoadStyles.make_style(6, 0)), 1.0)


func test_markings() -> void:
	assert_eq(_styles.marking(RoadStyles.make_style(1, 0)), RoadClassStyle.Marking.EDGE_LINES)
	assert_eq(_styles.marking(RoadStyles.make_style(2, 0)), RoadClassStyle.Marking.SOLID)
	assert_eq(_styles.marking(RoadStyles.make_style(3, 0)), RoadClassStyle.Marking.DASHED)
	for class_id in [0, 4, 5, 6]:
		assert_eq(_styles.marking(RoadStyles.make_style(class_id, 0)), RoadClassStyle.Marking.NONE)
	assert_eq(_styles.dash_m, 3.0)
	assert_eq(_styles.gap_m, 6.0)


func test_ruts_and_the_grassy_centre_hash() -> void:
	var dirt := RoadStyles.make_style(5, RoadStyles.SURFACE_DIRT)
	assert_true(_styles.has_ruts(dirt))
	assert_false(_styles.has_ruts(RoadStyles.make_style(5, 0)))
	assert_false(_styles.has_ruts(RoadStyles.make_style(1, RoadStyles.SURFACE_DIRT)))
	assert_eq(_styles.rut_offset, 0.3)
	var grassy := 0
	var total := 0
	for way in range(1000, 1040):
		for stretch in 40:
			var along := (stretch + 0.5) * RoadStyles.GRASSY_STRETCH_M
			var h := RoadStyles.grassy_hash(way, stretch)
			assert_true(h >= 0.0 and h < 1.0)
			assert_eq(h, RoadStyles.grassy_hash(way, stretch))
			assert_eq(_styles.has_grassy_centre(dirt, way, along), h < 0.4)
			assert_false(_styles.has_grassy_centre(RoadStyles.make_style(5, 0), way, along))
			total += 1
			if h < 0.4:
				grassy += 1
	var share := float(grassy) / float(total)
	assert_true(share > 0.3 and share < 0.5, "about 40 %% of stretches, got %f" % share)


func test_run_polylines_follow_runs_appended_after_a_read() -> void:
	var roads := RoadGeometry.new()
	roads.run_sizes = PackedInt32Array([2, 3])
	roads.run_points = PackedVector2Array(
		[Vector2(0, 0), Vector2(1, 0), Vector2(5, 5), Vector2(6, 5), Vector2(7, 5)]
	)
	assert_eq(
		roads.run_polyline(1), PackedVector2Array([Vector2(5, 5), Vector2(6, 5), Vector2(7, 5)])
	)
	roads.run_sizes.append(2)
	roads.run_points.append_array(PackedVector2Array([Vector2(9, 9), Vector2(9, 8)]))
	assert_eq(roads.run_polyline(2), PackedVector2Array([Vector2(9, 9), Vector2(9, 8)]))
	roads.run_sizes = PackedInt32Array([1, 4, 2])
	assert_eq(
		roads.run_polyline(1),
		PackedVector2Array([Vector2(1, 0), Vector2(5, 5), Vector2(6, 5), Vector2(7, 5)])
	)


## A city cut has ~36 000 runs (Vilnius): reading every run once must be linear, not quadratic
## (it took 30 s when each read summed the sizes before it).
func test_reading_every_run_of_a_city_is_fast() -> void:
	var roads := RoadGeometry.new()
	var runs := 40000
	roads.run_sizes.resize(runs)
	roads.run_sizes.fill(4)
	roads.run_points.resize(runs * 4)
	var started := Time.get_ticks_msec()
	for i in runs:
		roads.run_polyline(i)
	var elapsed := Time.get_ticks_msec() - started
	assert_true(elapsed < 500, "reading %d runs took %d ms" % [runs, elapsed])
