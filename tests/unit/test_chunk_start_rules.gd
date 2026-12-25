extends TestCase
## The start rules of the chunk layers (TASK-275m, ChunkRings.start_reach_m): every layer that
## registers with the battle's chunk manager has a row – what it builds behind the loading screen –
## and the rows are the ones the tasks fixed (TASK-275n: terrain and buildings too, by the view).

const Fixtures := preload("res://tests/fixtures.gd")

## Every layer id the battle registers with MapView's chunk manager (the camera-centred GPU
## vegetation has a manager of its own that never loads behind the loading screen).
const BATTLE_LAYERS: Array[StringName] = [
	&"terrain",
	TerrainNear.LAYER,
	BuildingField.NEAR_LAYER,
	BuildingField.MID_LAYER,
	BuildingField.FAR_LAYER,
	&"trees",
	ForestField.IMPOSTOR_LAYER,
	&"grid",
	RoadFurnitureField.LAYER,
	RoadJunctionProps.LAYER,
	RoadRibbonField.LAYER,
	Railways.LAYER,
	&"marks",
	TownFenceField.LAYER,
	TownFenceField.SUPPLY_LAYER,
]


func after_each() -> void:
	MapScale.reset()


func test_every_battle_layer_has_a_start_rule() -> void:
	var rings := ChunkRings.load_default()
	for id in BATTLE_LAYERS:
		assert_true(rings.has_start_rule(id), "chunk_rings.tres: no start_reach_m row for %s" % id)
	# The layers a built map view really registers (a missing constant above fails here).
	var view := Fixtures.map_view(Fixtures.plains_grid(1))
	var marks := GroundMarksView.new()
	view.chunks().register(marks.chunk_layer(Rect2(0, 0, 8, 8)))
	assert_true(view.chunks().layers().size() >= 3)
	for layer in view.chunks().layers():
		assert_true(layer.id in BATTLE_LAYERS, "%s is not in BATTLE_LAYERS" % layer.id)
		assert_true(rings.has_start_rule(layer.id), "no start rule for %s" % layer.id)
	# The real path (BattleController._prebuild_chunks): the camera gives the start view,
	# none clears it.
	var camera := Camera3D.new()  # outside a world: the test runner's root has none
	var c := view.center()
	camera.look_at_from_position(c + Vector3(0.0, 4.0, 12.0), c)
	view.set_start_view(camera)
	assert_true(view.chunks().has_start_view(), "the camera's frustum")
	view.set_start_view(null)
	assert_false(view.chunks().has_start_view(), "no camera: no stale planes")
	camera.free()
	view.chunks().clear()
	marks.free()
	view.free()


func test_every_layer_but_the_roads_builds_only_its_start_view() -> void:
	var rings := ChunkRings.load_default()
	for id: StringName in [
		&"terrain",
		TerrainNear.LAYER,
		BuildingField.NEAR_LAYER,
		BuildingField.MID_LAYER,
		BuildingField.FAR_LAYER,
		&"trees",
		ForestField.IMPOSTOR_LAYER,
		&"grid",
		RoadFurnitureField.LAYER,
		RoadJunctionProps.LAYER,
		Railways.LAYER,
		&"marks",
		TownFenceField.LAYER,
		TownFenceField.SUPPLY_LAYER
	]:
		assert_true(rings.start_limited(id), "%s builds only its start view (TASK-275n)" % id)
		assert_eq(rings.start_reach_m[id], ChunkRings.VIEW)
	var road_m := float(rings.start_reach_m[RoadRibbonField.LAYER])
	assert_eq(road_m, 1000.0, "the road start radius (TASK-275b decision 9)")
	assert_eq(rings.start_margin_m, 300.0)
	var reach := MapScale.to_units(8500.0)
	assert_eq(rings.start_radius(RoadRibbonField.LAYER, reach), MapScale.to_units(1000.0 + 300.0))
	assert_eq(rings.start_radius(&"trees", 10.0), 10.0 + MapScale.to_units(300.0), "reach + margin")


func test_the_terrain_macro_wait_is_deferred_unless_load_full() -> void:
	assert_eq(BattleController.TERRAIN_MACRO_GATE, LoadTimeline.Gate.DEFERRABLE)
	assert_true(BattleController.defers_terrain_macro(false), "after the loading screen")
	assert_false(BattleController.defers_terrain_macro(true), "LOAD_FULL waits for it")
