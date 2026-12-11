extends TestCase
## Real buildings (TASK-193, ADR 0043): BuildingGeometry (packed chunks), the tag tables
## (BuildingTags), TacticalChunk.buildings, RegionBuildings and TacticalLayer.buildings_in.
## tests/fixtures/maps/sample_building_layer/ is made by tools/test_import_map.py --make-fixtures
## from SYNTHETIC OSM buildings (fixture_building_elements): chunks of 16 hexes; a 10 x 8 m house
## (id 1001), a courtyard block (1002), a 4 m2 garage (1005), a building:part (1006), a chimney
## point (1007), a barn on the border of chunks (0, 0) and (1, 0) (1008), an unknown and an
## untagged building (1009, 1010) and a church in chunk (1, 0) (1011).

const LAYER_FOLDER := "res://tests/fixtures/maps/sample_building_layer/"
const OLD_LAYER := "res://tests/fixtures/maps/sample_layer/"
const KIND_FACTOR := 1024


static func _osm(id: int) -> int:
	@warning_ignore("integer_division")
	return id / KIND_FACTOR


func _index_of(buildings: BuildingGeometry, osm_id: int) -> int:
	for i in buildings.count():
		if _osm(buildings.ids[i]) == osm_id:
			return i
	return -1


func test_the_importer_s_packed_chunk_unpacks() -> void:
	var chunk := load(LAYER_FOLDER + "chunk_0_0.tres") as TacticalChunk
	assert_eq(chunk.problem(), "")
	var b := chunk.buildings
	assert_true(b != null)
	assert_eq(b.problem(), "")
	assert_eq(b.count(), 8)
	var tags := BuildingTags.shipped()
	var house := _index_of(b, 1001)
	assert_eq(b.ids[house], 1001 * KIND_FACTOR)
	assert_eq(int(b.types[house]), tags.type_id("house"))
	assert_eq(int(b.levels[house]), 2)
	assert_eq(b.heights_dm[house], 75)
	assert_eq(int(b.materials[house]), tags.material_id("brick"))
	assert_eq(int(b.roof_shapes[house]), tags.roof_shape_id("gabled"))
	assert_eq(b.roof_colours[house], 0xAA3322)
	assert_eq(b.outer_ring(house).size(), 4)
	assert_eq(b.anchor(house), Vector2(1010.0, 866.0))
	assert_true(absf(b.footprint_area(house) - 80.0) <= 0.5, str(b.footprint_area(house)))
	assert_true(BuildingGeometry._signed_area(b.outer_ring(house)) < 0.0, "counter-clockwise")
	var block := _index_of(b, 1002)
	assert_eq(b.ring_counts[block], 2, "the courtyard is kept")
	assert_true(BuildingGeometry._signed_area(b.rings(block)[1]) > 0.0, "the hole runs clockwise")
	assert_true(absf(b.footprint_area(block) - 800.0) <= 0.5, str(b.footprint_area(block)))
	var chimney := _index_of(b, 1007)
	assert_true(b.is_point(chimney))
	assert_eq(b.heights_dm[chimney], 400)
	assert_eq(int(b.types[chimney]), tags.type_id("chimney"))
	assert_true(b.is_part(_index_of(b, 1006)))
	for osm_id in [1009, 1010]:
		var i := _index_of(b, osm_id)
		assert_eq(int(b.types[i]), 0, "unknown or untagged")
		assert_eq(int(b.materials[i]) + int(b.roof_shapes[i]) + int(b.levels[i]), 0)


func test_footprints_are_on_the_decimetre_grid() -> void:
	var b := (load(LAYER_FOLDER + "chunk_0_0.tres") as TacticalChunk).buildings
	assert_true(b.points.size() > 30)
	for p in b.points:
		assert_eq(Vector2(roundi(p.x * 10.0) / 10.0, roundi(p.y * 10.0) / 10.0), p)


func test_pack_round_trip_is_exact_on_1000_random_rings() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 193
	var b := BuildingGeometry.new()
	var rings := 0
	while rings < 1000:
		var count := rng.randi_range(1, 3)
		b.ids.append(rng.randi() * 4096 + rng.randi_range(0, 1023))
		for column: String in ["types", "flags", "levels", "materials", "roof_shapes"]:
			var values: PackedByteArray = b.get(column)
			values.append(rng.randi_range(0, 255))
			b.set(column, values)
		b.roof_materials.append(rng.randi_range(0, 20))
		b.heights_dm.append(rng.randi_range(0, 65535))
		b.roof_colours.append(rng.randi_range(0, 0xFFFFFF))
		b.ring_counts.append(count)
		var centre := Vector2i(
			rng.randi_range(-3400000, 3400000), rng.randi_range(-3400000, 3400000)
		)
		for r in count:
			var size := rng.randi_range(1, 40)
			b.ring_sizes.append(size)
			for k in size:
				var p := (
					centre + Vector2i(rng.randi_range(-2000, 2000), rng.randi_range(-2000, 2000))
				)
				b.points.append(Vector2(p.x / 10.0, p.y / 10.0))
			rings += 1
	assert_eq(b.problem(), "")
	assert_eq(b.ring_sizes.size(), rings)
	assert_true(b.count() >= 300 and b.points.size() > 5000, "%d buildings" % b.count())
	var data := b.pack()
	assert_eq(data.slice(0, 4).get_string_from_ascii(), BuildingGeometry.PACK_MAGIC)
	var back := BuildingGeometry.new()
	back.packed = data
	for field: StringName in BuildingGeometry.PACKED_FIELDS:
		assert_eq(back.get(field), b.get(field), field)
	assert_eq(back.pack(), data, "deterministic")


func test_the_python_and_the_gdscript_packer_agree() -> void:
	var b := (load(LAYER_FOLDER + "chunk_1_0.tres") as TacticalChunk).buildings
	var copy := BuildingGeometry.new()
	for field: StringName in BuildingGeometry.PACKED_FIELDS:
		copy.set(field, b.get(field))
	var again := BuildingGeometry.new()
	again.packed = copy.pack()
	assert_eq(again.points, b.points)
	assert_eq(again.ids, b.ids)


func test_a_broken_packed_block_leaves_no_buildings() -> void:
	var b := (load(LAYER_FOLDER + "chunk_0_0.tres") as TacticalChunk).buildings
	var broken := BuildingGeometry.new()
	broken.packed = b.packed.slice(0, 20)
	assert_false(broken.has_data())
	assert_eq(broken.problem(), "packed buildings do not decode")
	var chunk := TacticalChunk.new()
	chunk.buildings = broken
	assert_eq(chunk.problem(), "buildings: packed buildings do not decode")
	broken.packed = b.packed
	assert_eq(broken.problem(), "")
	assert_true(broken.has_data())


func test_the_first_decode_is_safe_from_several_threads() -> void:
	var source := (load(LAYER_FOLDER + "chunk_0_0.tres") as TacticalChunk).buildings
	var expected := source.count()
	for attempt in 5:
		var b := BuildingGeometry.new()
		b.packed = source.packed
		var threads: Array[Thread] = []
		for t in 4:
			var thread := Thread.new()
			thread.start(_read_all.bind(b))
			threads.append(thread)
		for thread in threads:
			assert_eq(thread.wait_to_finish(), source.points.size())
		assert_eq(b.count(), expected)
		assert_eq(b.problem(), "")


func _read_all(b: BuildingGeometry) -> int:
	assert_false(b.outer_ring(0).is_empty())
	return b.points.size()


func test_old_chunks_load_without_buildings() -> void:
	var chunk := load(OLD_LAYER + "chunk_0_0.tres") as TacticalChunk
	assert_true(chunk.buildings == null)
	assert_eq(chunk.problem(), "")
	var layer := TacticalLayer.from_folder(OLD_LAYER)
	assert_true(layer.buildings_chunk(Vector2i(0, 0)) == null)
	assert_false(layer.buildings_in(Rect2i(0, 0, 36, 28)).has_data())


func test_mismatched_arrays_are_a_chunk_problem() -> void:
	var chunk := TacticalChunk.new()
	var b := BuildingGeometry.new()
	b.ids = PackedInt64Array([1, 2])
	b.types = PackedByteArray([0])
	chunk.buildings = b
	assert_true(chunk.problem().begins_with("buildings: "))
	var rings := BuildingGeometry.new()
	rings.ids = PackedInt64Array([1])
	for column: String in [
		"types", "flags", "levels", "materials", "roof_shapes", "roof_materials"
	]:
		rings.set(column, PackedByteArray([0]))
	rings.heights_dm = PackedInt32Array([0])
	rings.roof_colours = PackedInt32Array([0])
	rings.ring_counts = PackedInt32Array([1])
	rings.ring_sizes = PackedInt32Array([4])
	rings.points = PackedVector2Array([Vector2.ZERO, Vector2.ONE, Vector2.RIGHT])
	assert_true(rings.problem() != "", "4 ring vertices but 3 points")
	rings.points.append(Vector2.DOWN)
	assert_eq(rings.problem(), "")
	rings.pack()


func test_a_cut_matches_the_golden_fixture() -> void:
	var layer := TacticalLayer.from_folder(LAYER_FOLDER)
	var whole := RegionBuildings.cut(layer, Rect2i(0, 0, 36, 28), 0.0)
	assert_eq(whole.problem(), "")
	assert_eq(whole.count(), 9, "the barn once, nothing east of the layer")
	var area := 0.0
	for i in whole.count():
		area += whole.footprint_area(i)
	assert_true(absf(area - 1303.0) <= 0.5, str(area))
	assert_eq(_osm(whole.ids[0]), 1008, "chunk (0, 0) first, sorted by cell and position")
	assert_eq(whole.anchor(0), Vector2(3869.0, 437.0))
	assert_eq(int(whole.types[0]), BuildingTags.shipped().type_id("barn"))
	var church := _index_of(whole, 1011)
	assert_eq(int(whole.types[church]), BuildingTags.shipped().type_id("church"))
	assert_eq(int(whole.roof_shapes[church]), BuildingTags.shipped().roof_shape_id("gabled"))
	var ids := PackedInt64Array(whole.ids)
	ids.sort()
	var layer_ids := PackedInt64Array(layer.buildings_in(Rect2i(0, 0, 36, 28)).ids)
	layer_ids.sort()
	assert_eq(layer_ids, ids, "buildings_in gives the same set")


func test_a_cut_is_in_its_own_frame_and_keeps_only_what_it_touches() -> void:
	var layer := TacticalLayer.from_folder(LAYER_FOLDER)
	var region := Rect2i(12, 0, 8, 6)
	var cut := RegionBuildings.cut(layer, region, 0.0)
	var same := layer.buildings_in(region)
	assert_eq(cut.ids, same.ids)
	var ids: Array[int] = []
	for id in cut.ids:
		ids.append(_osm(id))
	assert_eq(
		ids, [1008], "only the barn on the chunk border lies in columns 12 .. 19, rows 0 .. 5"
	)
	var corner3 := Hex.to_world(MapGenerator.offset_to_axial(12, 0), TerrainField.HEX_SIZE)
	var corner := Vector2(corner3.x, corner3.z) * layer.metres_per_world_unit()
	assert_true(cut.anchor(0).distance_to(same.anchor(0) - corner) < 0.01)
	assert_eq(RegionBuildings.cut(layer, region, 0.0).points, cut.points, "deterministic")
	assert_false(RegionBuildings.cut(null, region, 0.0).has_data())


func test_the_border_building_is_in_both_chunks_and_returned_once() -> void:
	var layer := TacticalLayer.from_folder(LAYER_FOLDER)
	var left := layer.buildings_chunk(Vector2i(0, 0))
	var right := layer.buildings_chunk(Vector2i(1, 0))
	var a := _index_of(left, 1008)
	var b := _index_of(right, 1008)
	assert_true(a >= 0 and b >= 0)
	assert_eq(left.ids[a], right.ids[b])
	assert_eq(left.outer_ring(a), right.outer_ring(b))
	var both := layer.buildings_in(Rect2i(0, 0, 32, 16))
	var count := 0
	for id in both.ids:
		if _osm(id) == 1008:
			count += 1
	assert_eq(count, 1)


func test_a_binary_chunk_carries_only_the_packed_block_and_reads_back_equal() -> void:
	var text := load(LAYER_FOLDER + "chunk_0_0.tres") as TacticalChunk
	for info: Dictionary in text.buildings.get_property_list():
		if StringName(info["name"]) in BuildingGeometry.PACKED_FIELDS:
			assert_eq(info["usage"] & PROPERTY_USAGE_STORAGE, 0, "%s not saved" % info["name"])
	var path := "user://test_building_chunk.res"
	assert_eq(ResourceSaver.save(text, path), OK)
	var back := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as TacticalChunk
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	assert_true(load("res://tools/layer_to_res_main.gd").same(text, back))
	for field: StringName in BuildingGeometry.PACKED_FIELDS:
		assert_eq(back.buildings.get(field), text.buildings.get(field), field)


func test_the_tag_tables_are_well_formed_and_match_the_importer_s_ids() -> void:
	var tags := BuildingTags.shipped()
	assert_eq(tags.problem(), "")
	assert_eq(tags.type_id("house"), 1)
	assert_eq(tags.type_name(1), "house")
	assert_eq(tags.material_id("Timber"), tags.material_id("wood"), "aliases")
	assert_eq(tags.roof_shape_id("half-hipped"), tags.roof_shape_id("half_hipped"))
	assert_eq(tags.type_id("yes"), 0)
	assert_eq(tags.type_id("foobar"), 0)
	assert_eq(tags.type_name(0), "")
	assert_eq(tags.type_name(9999), "")


## A typical rural chunk of the Suwalki theatre: ~22 000 buildings (44 500 in the 0.5 degree tile
## around Suwalki, ~1 800 km2; a chunk is ~890 km2), 4 - 6 vertices each.
func test_a_chunk_s_buildings_load_and_decode_within_budget() -> void:
	var b := BuildingGeometry.new()
	var ids := PackedInt64Array()
	var zeros := PackedByteArray()
	var ints := PackedInt32Array()
	var counts := PackedInt32Array()
	var sizes := PackedInt32Array()
	var points := PackedVector2Array()
	for i in 22000:
		ids.append((100000000 + i * 7919) * 1024)
		zeros.append(i % 3)
		ints.append(0)
		counts.append(1)
		var size := 4 + i % 3
		sizes.append(size)
		var centre := Vector2i((i * 104729) % 320000, (i * 7907) % 277000)
		for k in size:
			points.append(Vector2((centre.x + k * 97) / 10.0, (centre.y + (k * k) * 53) / 10.0))
	b.ids = ids
	for field: String in ["types", "flags", "levels", "materials", "roof_shapes", "roof_materials"]:
		b.set(field, zeros)
	b.heights_dm = ints
	b.roof_colours = ints
	b.ring_counts = counts
	b.ring_sizes = sizes
	b.points = points
	var chunk := TacticalChunk.new()
	chunk.buildings = BuildingGeometry.new()
	chunk.buildings.packed = b.pack()
	var path := "user://test_building_chunk_timing.res"
	assert_eq(ResourceSaver.save(chunk, path), OK)
	var started := Time.get_ticks_usec()
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as TacticalChunk
	var load_ms := (Time.get_ticks_usec() - started) / 1000.0
	started = Time.get_ticks_usec()
	var count := loaded.buildings.count()
	var decode_ms := (Time.get_ticks_usec() - started) / 1000.0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	assert_eq(count, 22000)
	assert_eq(loaded.buildings.points, points)
	assert_true(load_ms <= 20.0, "loading the chunk's buildings took %.1f ms" % load_ms)
	assert_true(decode_ms <= 60.0, "decoding them on first read took %.1f ms" % decode_ms)
	print("  22000 buildings: load %.1f ms, decode on first read %.1f ms" % [load_ms, decode_ms])
