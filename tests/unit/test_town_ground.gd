extends TestCase
## The town ground of a layer (TASK-274a, ADR 0048): the packed data of a chunk, the reader for a
## cut and for an imported map, and the committed Suwalki layer.

const FOLDER := "user://test_town_merge/"
const SAMPLE := "res://tests/fixtures/maps/sample_layer/"
## tools/import_map_town.py `pack_areas` of `test_the_importers_bytes_fill_the_arrays`'s two areas
## (tools/test_import_map.py packs the same: TownPackTest).
const AREAS := (
	"VEdBMYQAAAB42mNiYGBgBmIuIGZgYYAARghmFOcAM5mgaligNAzUAnHz////QewXUIkHf/7/TyGgRgKo5gSQ"
	+ "BqmbA5QDAAU2Fig="
)
const RASTER := (
	"VEdaMQEAAAD/////AQAAAAEAAAAoAAAAeNrtxrENACAIALAQIf7/sYthJy4O7dQd9WoVAAAA8Lm8OkMH4bdR" + "CA=="
)
const SUWALKI_CUT := Rect2i(680, 678, 40, 30)


## The importer's raster format; `blocks`: block -> [class of every cell, zone of every cell].
static func raster(blocks: Dictionary) -> PackedByteArray:
	var segments := {}
	for block: Vector2i in blocks:
		var segment := TownData.segment_of(block)
		if not segments.has(segment):
			segments[segment] = []
		segments[segment].append(block)
	var index := PackedByteArray()
	var bodies := PackedByteArray()
	for segment: Vector2i in segments:
		var body := PackedByteArray()
		var classes := PackedByteArray()
		var zones := PackedByteArray()
		for block: Vector2i in segments[segment]:
			body.append(block.x - 8 * segment.x)
			body.append(block.y - 8 * segment.y)
			var plane := PackedByteArray()
			plane.resize(TownData.CLASS_BYTES)
			plane.fill(blocks[block][0])
			plane[1] = 8  # the second cell of the first row
			classes.append_array(plane)
			plane.resize(TownData.ZONE_BYTES)
			plane.fill(blocks[block][1])
			zones.append_array(plane)
		body.append_array(classes)
		body.append_array(zones)
		var packed := body.compress(FileAccess.COMPRESSION_DEFLATE)
		var entry := PackedByteArray()
		entry.resize(16)
		entry.encode_s32(0, segment.x)
		entry.encode_s32(4, segment.y)
		entry.encode_u32(8, segments[segment].size())
		entry.encode_u32(12, packed.size())
		index.append_array(entry)
		bodies.append_array(packed)
	var out := TownData.RASTER_MAGIC.to_ascii_buffer()
	out.resize(8)
	out.encode_u32(4, segments.size())
	out.append_array(index)
	out.append_array(bodies)
	return out


static func _town(blocks: Dictionary) -> TownData:
	var out := TownData.new()
	out.grid_origin = Vector2(-133, -148)
	out.raster = raster(blocks)
	return out


func _layer(by_chunk: Dictionary) -> TacticalLayer:
	var grid := HexGrid.new()
	for r in 16:
		for c in 32:
			grid.set_terrain(MapTiles.offset_to_axial(c, r), Terrain.Type.PLAINS)
	var layer := TacticalLayer.from_grid(grid, 32, 16, 250.0, 0.0, 0.0, 16)
	for key: Vector2i in by_chunk:
		var chunk := TacticalChunk.new()
		chunk.town = by_chunk[key]
		layer.add_cover_chunk(key, chunk)
	return layer


func test_the_shipped_rules_are_sound() -> void:
	var rules := TownGroundRules.shipped()
	assert_eq(rules.problem(), "")
	assert_eq(rules.area_kind("amenity=parking"), 1)
	assert_eq(rules.area_kind("landuse=forest"), 0)
	assert_eq(int(rules.area_classes[rules.area_kind("leisure=park")]), TownGroundRules.Ground.LAWN)


func test_the_importers_bytes_fill_the_arrays() -> void:
	var town := TownData.new()
	town.areas = Marshalls.base64_to_raw(AREAS)
	town.raster = Marshalls.base64_to_raw(RASTER)
	assert_eq(town.check_all(), "")
	assert_eq(town.area_ids, PackedInt64Array([1024, (1 << 40) + 256]))
	assert_eq(town.area_kinds, PackedByteArray([1, 23]))
	assert_eq(town.area_surfaces, PackedByteArray([8, 0]))
	assert_eq(town.area_ring_counts, PackedInt32Array([1, 2]))
	assert_eq(town.area_ring_sizes, PackedInt32Array([3, 4, 3]))
	assert_eq(town.area_points[1], Vector2(0, 12.5))
	assert_eq(town.area_points[9], Vector2(30, 20))
	assert_eq(town.blocks(), [Vector2i(-1, 9)] as Array[Vector2i])
	assert_eq(int(town.block_classes(Vector2i(-1, 9))[65]), 3)
	assert_eq(int(town.block_zones(Vector2i(-1, 9))[8]), 5)


func test_a_block_is_read_from_its_segment() -> void:
	var town := _town({Vector2i(3, 2): [5, 7], Vector2i(9, 2): [1, 1]})
	assert_eq(town.problem(), "")
	assert_eq(town.block_classes(Vector2i(3, 2)).size(), TownData.CLASS_BYTES)
	assert_eq(int(town.block_classes(Vector2i(9, 2))[0]), 1)
	assert_eq(int(town.block_zones(Vector2i(3, 2))[63]), 7)
	assert_true(town.block_classes(Vector2i(4, 2)).is_empty())
	assert_true(town.block_zones(Vector2i(40, 2)).is_empty())
	assert_eq(town.blocks_in(Rect2i(0, 0, 8, 8)), [Vector2i(3, 2)] as Array[Vector2i])


func test_broken_bytes_give_a_problem_and_no_ground() -> void:
	var whole := raster({Vector2i(0, 0): [5, 4]})
	var chunk := TacticalChunk.new()
	for size: int in [3, 10, 30, whole.size() - 1]:
		var town := TownData.new()
		town.raster = whole.slice(0, size)
		chunk.town = town
		assert_eq(chunk.problem(), "town: packed town ground does not decode", "%d bytes" % size)
		assert_true(town.blocks().is_empty())
		assert_false(
			TownGround.cut(_layer({Vector2i.ZERO: town}), Rect2i(0, 0, 8, 8), 0.0).has_data()
		)
	var bad := whole.duplicate()
	bad.fill(0)
	for k in 24:
		bad[k] = whole[k]
	var town := TownData.new()
	town.raster = bad
	assert_true(town.block_classes(Vector2i.ZERO).is_empty())
	assert_true(town.problem().contains("segment"), town.problem())
	town = TownData.new()
	town.areas = Marshalls.base64_to_raw(AREAS).slice(0, 40)
	assert_true(town.check_all() != "")
	assert_eq(town.area_count(), 0)


func test_loading_a_chunk_decodes_nothing() -> void:
	var town := _town({Vector2i(0, 0): [5, 4]})
	var chunk := TacticalChunk.new()
	chunk.town = town
	assert_eq(chunk.problem(), "")
	assert_true(town._bodies.is_empty(), "the index is enough to check it")
	town.block_classes(Vector2i.ZERO)
	assert_eq(town._bodies.size(), 1)


func test_the_first_read_is_safe_from_several_threads() -> void:
	var blocks := {}
	for i in 24:
		blocks[Vector2i(i * 3, i)] = [1 + i % 7, 1 + i % 8]
	var town := _town(blocks)
	town.areas = Marshalls.base64_to_raw(AREAS)
	var wrong := [0]
	var mutex := Mutex.new()
	var read := func(_i: int) -> void:
		var bad := 0 if town.area_count() == 2 else 1
		for block: Vector2i in blocks:
			var classes := town.block_classes(block)
			if classes.size() != TownData.CLASS_BYTES or classes[0] != blocks[block][0]:
				bad += 1
		mutex.lock()
		wrong[0] += bad
		mutex.unlock()
	var group := WorkerThreadPool.add_group_task(read, 16, 8, true)
	WorkerThreadPool.wait_for_group_task_completion(group)
	assert_eq(wrong[0], 0)


func test_a_cut_reads_both_sides_of_a_chunk_border() -> void:
	# Chunk (1, 0) starts at 3875 m; block 16 starts at -133 + 4096 = 3963 m.
	var layer := _layer(
		{
			Vector2i(0, 0): _town({Vector2i(15, 1): [5, 4]}),
			Vector2i(1, 0): _town({Vector2i(16, 1): [1, 1]}),
		}
	)
	var region := Rect2i(12, 2, 8, 6)
	var made := TownGround.cut(layer, region, 100.0)
	assert_eq(made.blocks(), [Vector2i(15, 1), Vector2i(16, 1)] as Array[Vector2i])
	var world := Hex.to_world(MapTiles.offset_to_axial(12, 2), Hex.SIZE)
	var corner := Vector2(world.x, world.z) * layer.metres_per_world_unit()
	var edge := Vector2(3963.0, 200.0) - corner
	assert_eq(made.ground_at(edge - Vector2(1, 0)), TownGroundRules.Ground.LAWN)
	assert_eq(made.zone_at(edge - Vector2(1, 0)), TownGroundRules.Zone.DETACHED_HOUSES)
	assert_eq(made.ground_at(edge + Vector2(1, 0)), TownGroundRules.Ground.SETTS)
	assert_eq(made.zone_at(edge + Vector2(1, 0)), TownGroundRules.Zone.OLD_TOWN)
	var first := Vector2(3963.0, 108.0) - corner
	assert_true(made.block_rect(Vector2i(16, 1)).position.distance_to(first) < 0.01)
	assert_eq(made.ground_at(first + Vector2(5, 1)), TownGroundRules.Ground.TRODDEN, "second cell")
	assert_eq(made.ground_at(first + Vector2(3, 1)), TownGroundRules.Ground.SETTS)
	assert_eq(made.ground_at(edge + Vector2(600, 0)), TownGroundRules.Ground.NONE)
	assert_eq(made.zone_at(edge + Vector2(600, 0)), TownGroundRules.Zone.NONE)


func test_maps_without_data_have_no_town_ground() -> void:
	for made: TownGround in [
		TownGround.cut(null, Rect2i(0, 0, 8, 8), 0.0),
		TownGround.cut(_layer({}), Rect2i(0, 0, 8, 8), 100.0),
		TownGround.cut(_layer({}), Rect2i(0, 1, 8, 8), 100.0),
		TownGround.for_imported(null, 100.0),
	]:
		assert_false(made.has_data())
		assert_eq(made.ground_at(Vector2(100, 100)), TownGroundRules.Ground.NONE)
		assert_eq(made.zone_at(Vector2(100, 100)), TownGroundRules.Zone.NONE)
		assert_true(made.areas().is_empty() and made.settlements().is_empty())


func test_areas_cycle_paths_and_settlements_of_a_cut() -> void:
	var town := _town({Vector2i(0, 0): [5, 4]})
	town.areas = Marshalls.base64_to_raw(AREAS)
	town.cycle_way_ids = PackedInt64Array([7, 9])
	town.settlement_kinds = PackedByteArray([1, 3])
	town.settlement_centres = PackedVector2Array([Vector2(500, 400), Vector2(3000, 3000)])
	town.settlement_hectares = PackedFloat32Array([4.5, 200])
	var other := _town({})
	other.areas = town.areas
	var layer := _layer({Vector2i(0, 0): town, Vector2i(1, 0): other})
	var region := Rect2i(1, 0, 15, 8)
	var made := TownGround.cut(layer, region, 150.0)
	var found := made.areas()
	assert_eq(found.size(), 2, "a polygon of two chunks once")
	assert_eq(found[0].id, 1024)
	assert_eq(found[1].rings.size(), 2)
	assert_true(
		found[0].rings[0][1].distance_to(Vector2(-250.0, 12.5)) < 0.01, "in the cut's frame"
	)
	assert_eq(made.cycle_ways(), {7: true, 9: true})
	assert_eq(made.settlements().size(), 1)
	assert_eq(int(made.settlements()[0]["kind"]), TownData.Settlement.VILLAGE)
	assert_true((made.settlements()[0]["centre"] as Vector2).distance_to(Vector2(250, 400)) < 0.01)


func test_town_files_go_into_the_binary_chunks_and_change_nothing_else() -> void:
	var tool: GDScript = load("res://tools/layer_to_res_main.gd")
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var text := load(SAMPLE + "chunk_1_0.tres") as TacticalChunk
	assert_eq(ResourceSaver.save(text, FOLDER + "chunk_1_0.res"), OK)
	assert_eq(ResourceSaver.save(_town({Vector2i(0, 0): [5, 4]}), FOLDER + "town_1_0.tres"), OK)
	assert_eq(tool.merge_town(FOLDER), 1)
	assert_eq(DirAccess.get_files_at(FOLDER), PackedStringArray(["chunk_1_0.res"]))
	var back := (
		ResourceLoader.load(FOLDER + "chunk_1_0.res", "", ResourceLoader.CACHE_MODE_IGNORE)
		as TacticalChunk
	)
	assert_eq(int(back.town.block_classes(Vector2i.ZERO)[0]), 5)
	back.town = null
	assert_true(tool.same(text, back))
	var broken := _town({Vector2i(0, 0): [5, 4]})
	broken.raster = broken.raster.slice(0, 30)
	assert_eq(ResourceSaver.save(broken, FOLDER + "town_1_0.tres"), OK)
	assert_eq(tool.merge_town(FOLDER), -1)
	for file: String in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER + file)
	DirAccess.remove_absolute(FOLDER)


func test_the_shipped_layer_has_the_town_of_suwalki() -> void:
	var made := TownGround.cut(TacticalLayer.find(&"suwalki_tactical"), SUWALKI_CUT, 0.0)
	assert_true(made.has_data())
	var zones := {}
	for block in made.blocks():
		for zone in made.block_zones(block):
			zones[zone] = zones.get(zone, 0) + 1
	for zone in range(TownGroundRules.Zone.OLD_TOWN, TownGroundRules.Zone.VILLAGE):
		assert_true(zones.get(zone, 0) > 20, "zone %d: %d cells" % [zone, zones.get(zone, 0)])
	assert_false(made.areas().is_empty())
	assert_false(made.cycle_ways().is_empty())
	var kinds := made.settlements().map(func(s: Dictionary) -> int: return s["kind"])
	assert_true(kinds.has(TownData.Settlement.CITY) or kinds.has(TownData.Settlement.TOWN))


func test_the_battle_map_reads_the_same_ground_as_a_cut_of_the_layer() -> void:
	var map := ImportedMap.find(&"suwalki")
	var made := TownGround.for_imported(map, 200.0)
	assert_true(made.has_data(), "the villages of the Suwalki map")
	var home := RegionBuildings.home_of(map)
	var layer: TacticalLayer = home["layer"]
	var region: Rect2i = home["region"]
	var cut := TownGround.cut(layer, region, 200.0)
	var corner := layer.offset_to_projected(region.position)
	# Map frame -> cut frame: the same projected metres.
	var shift := Vector2(map.origin_easting - corner.x, corner.y - map.origin_northing)
	var compared := 0
	for block in made.blocks():
		for k in 16:
			# Cell centres: both frames round a point on a cell's edge their own way.
			@warning_ignore("integer_division")
			var cell := Vector2(k % 4, k / 4) * 60.0 + Vector2(2, 2)
			var point := made.block_rect(block).position + cell
			assert_eq(made.ground_at(point), cut.ground_at(point + shift))
			assert_eq(made.zone_at(point), cut.zone_at(point + shift))
			compared += 1
	assert_true(compared > 100, "%d points" % compared)
