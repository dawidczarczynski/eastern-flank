extends TestCase
## The lazy buildings source of a HexGrid (TASK-195a): a theatre cut gathers its buildings with
## RegionBuildings.cut(layer, region, Scenario.WATER_MARGIN_M) on the first ask, the imported
## Suwalki map from the theatre layer that holds it, the generated map has none.


func test_a_set_source_is_called_once_on_the_first_ask() -> void:
	var grid := HexGrid.new()
	assert_true(grid.buildings() == null, "no source: none")
	assert_false(grid.may_have_buildings())
	var calls := [0]
	var made := BuildingGeometry.new()
	grid.set_buildings_source(
		func() -> BuildingGeometry:
			calls[0] += 1
			return made
	)
	assert_true(grid.may_have_buildings(), "a source may have buildings")
	assert_eq(calls[0], 0, "lazy")
	assert_eq(grid.buildings(), made)
	assert_eq(grid.buildings(), made)
	assert_eq(calls[0], 1, "called once")
	grid.set_buildings(null)
	assert_true(grid.buildings() == null, "set replaces the source")


func test_a_hand_made_grid_has_no_buildings() -> void:
	var grid := HexGrid.new()
	grid.set_terrain(Vector2i.ZERO, Terrain.Type.PLAINS)
	assert_true(grid.buildings() == null)
	assert_false(grid.may_have_buildings())


func test_a_theatre_cut_gathers_the_cut_with_the_water_margin() -> void:
	var setup := Scenario.contact_battle_setup(1)
	var state := Scenario.from_setup(setup)
	var layer := TacticalLayer.find(setup.map_id)
	var buildings := state.map.grid().buildings()
	var expected := RegionBuildings.cut(layer, setup.map_region, Scenario.WATER_MARGIN_M)
	assert_true(buildings.count() > 5000, "%d buildings around Suwalki" % buildings.count())
	assert_eq(buildings.ids, expected.ids)
	assert_eq(buildings.points, expected.points)


## The imported Suwalki map takes the buildings of the theatre layer in its own frame: the urban
## tiles hold far more buildings per tile than the rest.
func test_the_imported_suwalki_map_takes_the_theatre_buildings_in_its_frame() -> void:
	var map := ImportedMap.find(Scenario.SUWALKI_MAP_ID)
	var grid := map.to_grid()
	var buildings := grid.buildings()
	assert_true(buildings != null)
	assert_true(buildings.count() > 500, "%d buildings" % buildings.count())
	var m := map.metres_per_world_unit()
	var on := {}
	for i in buildings.count():
		var p := buildings.anchor(i) / m
		var c := Hex.from_world(Vector3(p.x, 0.0, p.y), 1.0)
		if grid.has_tile(c):
			var t := grid.get_terrain(c)
			on[t] = int(on.get(t, 0)) + 1
	var tiles := {}
	for c in grid.coords():
		var t := grid.get_terrain(c)
		tiles[t] = int(tiles.get(t, 0)) + 1
	var urban: float = float(on.get(Terrain.Type.URBAN, 0)) / int(tiles[Terrain.Type.URBAN])
	var plains: float = float(on.get(Terrain.Type.PLAINS, 0)) / int(tiles[Terrain.Type.PLAINS])
	assert_true(urban > 4.0 * plains, "per tile: urban %.1f, plains %.1f" % [urban, plains])
