extends TestCase
## Real water geometry (TASK-223b): the WaterGeometry sub-resource of ImportedMap as the importer
## writes it. tests/fixtures/maps/sample_water_map.tres is made by
## tools/test_import_map.py --make-fixtures from SYNTHETIC OSM data: a river drawn as two ways with
## a riverbank along its west half, two more reaches and a ditch, a lake with an island, a pond,
## two bridges and two fords.

const WATER_MAP := "res://tests/fixtures/maps/sample_water_map.tres"
const PLAIN_MAP := "res://tests/fixtures/maps/sample_map.tres"


func _map() -> ImportedMap:
	return load(WATER_MAP) as ImportedMap


func test_the_sample_loads_with_consistent_arrays() -> void:
	var map := _map()
	assert_eq(map.problem(), "")
	assert_true(map.water != null)
	assert_true(map.water.has_data())
	assert_eq(map.water.problem(), "")
	assert_eq(map.water.reach_count(), 9)
	assert_eq(map.water.polygon_count(), 3)
	assert_eq(map.water.bridge_count(), 2)
	assert_eq(map.water.ford_count(), 2)


func test_a_map_without_water_has_none() -> void:
	var map := load(PLAIN_MAP) as ImportedMap
	assert_true(map.water == null)


func test_the_old_river_rows_are_still_readable() -> void:
	var map := _map()
	assert_eq(map.river_rows.size(), map.height)
	assert_eq(map.river_width_rows.size(), map.height)


func test_a_reach_runs_downstream_with_a_width_per_vertex() -> void:
	var water := _map().water
	var river := -1
	for i in water.reach_count():
		if water.reach_names[i] == "Test":
			river = i
	assert_true(river >= 0)
	var line := water.reach_polyline(river)
	assert_eq(line.size(), 4)
	assert_true(line[0].x < line[3].x, "drawn west to east")
	var widths := water.reach_run_widths(river)
	assert_eq(widths.size(), line.size())
	assert_eq(widths[3], 12.0)
	assert_eq(water.reach_run_width_sources(river)[0], WaterGeometry.WidthSource.POLYGON)
	assert_eq(water.reach_classes[river], WaterGeometry.ReachClass.RIVER)
	assert_eq(water.merged_reach(water.reach_ids[river]), line)


func test_a_lake_has_an_island_and_a_level() -> void:
	var water := _map().water
	var lake := -1
	for i in water.polygon_count():
		if water.polygon_ring_counts[i] == 2:
			lake = i
	assert_true(lake >= 0)
	var rings := water.polygon_rings(lake)
	assert_eq(rings.size(), 2)
	assert_eq(rings[0].size(), 4)
	assert_eq(water.polygon_levels[lake], 167.0)
	assert_eq(water.polygon_level_sources[lake], WaterGeometry.LevelSource.TAG)


func test_bridges_and_fords_carry_their_way() -> void:
	var water := _map().water
	assert_eq(water.bridge_way_ids[0], 41)
	assert_eq(water.bridge_kinds[1], WaterGeometry.BridgeKind.RAIL)
	assert_true(water.bridge_lengths[0] > 50.0)
	assert_true(water.ford_way_ids.has(51))
	assert_true(water.ford_way_ids.has(52))


func test_the_shipped_battle_map_has_real_water() -> void:
	var map := load("res://data/maps/suwalki.tres") as ImportedMap
	assert_true(map != null)
	assert_eq(map.problem(), "")
	assert_true(map.water != null and map.water.has_data())
	assert_eq(map.water.problem(), "")
	assert_true(map.water.reach_count() > 0)
	assert_true(map.water.polygon_count() > 0)


func test_a_shipped_layer_chunk_has_consistent_water() -> void:
	var chunk := load("res://data/maps/suwalki_tactical/chunk_5_5.tres") as TacticalChunk
	assert_true(chunk != null)
	assert_true(chunk.water != null)
	assert_eq(chunk.water.problem(), "")
