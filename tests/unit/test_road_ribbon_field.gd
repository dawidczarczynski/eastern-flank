extends TestCase
## The road ribbon chunk layer (TASK-275b, RoadRibbonField): background chunks fade in, chunks
## built at once do not, only the start view's chunks within the start radius come first behind
## the loading screen, far chunks are freed, and a map without real roads gets no layer.

const Chunks := preload("res://tests/unit/test_road_ribbon_chunks.gd")
const Threads := preload("res://tests/unit/test_road_ribbons_threads.gd")
const Fixtures := preload("res://tests/fixtures.gd")
## The chunk grid origin: the street grid (0 .. 9.6 units) spans four chunks.
const ORIGIN := Vector2(5.0, 5.0)


func after_each() -> void:
	MapScale.reset()


static func _flat(points: PackedVector2Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in points:
		out.append(Vector3(p.x, 0.0, p.y))
	return out


## A manager whose road ring builds `reach` world units around the target, with the field of the
## street grid registered.
static func _setup(reach: float, start_reach := 0.0) -> Array:
	var rings := ChunkRings.new()
	rings.build_factor = 1.0
	rings.reach_m = {RoadRibbonField.LAYER: reach * MapScale.metres_per_unit}
	if start_reach > 0.0:
		rings.start_reach_m = {RoadRibbonField.LAYER: start_reach * MapScale.metres_per_unit}
	var manager := ChunkManager.new(rings)
	manager.threads = false
	var field := RoadRibbonField.new()
	var grid := Threads._street_grid()
	var area := Rect2(-40.0, -40.0, 80.0, 80.0)
	var ok := field.setup(grid, [], _flat, null, area, ORIGIN, Callable(), manager)
	if ok:
		manager.register(field.chunk_layer())
	return [manager, field]


func test_a_background_chunk_fades_in_and_a_loaded_one_does_not() -> void:
	var made := _setup(12.0)
	var manager: ChunkManager = made[0]
	var field: RoadRibbonField = made[1]
	manager.loading = true
	manager.update(Vector2(4.0, 4.0))
	manager.process()
	manager.finish_all()
	var loaded := field.chunk_nodes()
	assert_true(loaded.size() > 0, "chunks built behind the loading screen")
	for node in loaded:
		assert_eq(node.transparency, 0.0, "%s appears at once" % node.name)
	manager.loading = false
	# A chunk built in play starts invisible and fades in monotonically within a second.
	var mesh := field.plan_part(Vector2i(-1, -1), 0, 1)
	assert_true(mesh != null, "the street grid has roads in chunk (-1, -1)")
	var chunk := Vector2i(7, 7)
	field.build_chunk(chunk, [mesh])
	assert_eq(field.fade_of(chunk), 0.0, "starts invisible")
	var last := 0.0
	var elapsed := 0.0
	while field.fade_of(chunk) < 1.0 and elapsed < 2.0:
		field.advance_fades(1.0 / 60.0)
		elapsed += 1.0 / 60.0
		assert_true(field.fade_of(chunk) >= last, "monotonic")
		last = field.fade_of(chunk)
	assert_true(elapsed <= 1.0, "faded in after %.2f s" % elapsed)
	field.free_chunk(chunk)
	manager.clear()
	field.free()


func test_the_loading_filter_builds_the_start_view_first_and_the_rest_after() -> void:
	var made := _setup(40.0)
	var manager: ChunkManager = made[0]
	var field: RoadRibbonField = made[1]
	var layer := manager.layer(RoadRibbonField.LAYER)
	layer.loading_filter = func(chunk: Vector2i) -> bool: return chunk.x >= 0
	manager.update(Vector2(4.0, 4.0))  # scanned before loading starts, as BattleController does
	manager.loading = true
	manager.finish_all()
	var first := manager.live_chunks(RoadRibbonField.LAYER)
	assert_true(not first.is_empty())
	for chunk in first:
		assert_true(chunk.x >= 0, "only the start view behind the loading screen: %s" % chunk)
	manager.loading = false
	manager.finish_all()
	var all := manager.live_chunks(RoadRibbonField.LAYER)
	assert_true(all.size() > first.size(), "the rest is built once loading ends")
	for chunk in first:
		assert_true(chunk in all)
	manager.clear()
	field.free()


func test_far_chunks_are_freed_and_come_back() -> void:
	var made := _setup(8.0)
	var manager: ChunkManager = made[0]
	var field: RoadRibbonField = made[1]
	manager.update(Vector2(4.0, 4.0))
	manager.finish_all()
	var before := field.chunk_nodes().size()
	assert_true(before > 0)
	manager.update(Vector2(24.0, 4.0))
	manager.finish_all()
	assert_true(field.chunk_nodes().size() < before, "chunks beyond the free ring are freed")
	manager.update(Vector2(4.0, 4.0))
	manager.finish_all()
	assert_eq(field.chunk_nodes().size(), before, "the same chunks again")
	manager.clear()
	field.free()


func test_the_start_view_test_uses_the_camera_frustum() -> void:
	var transform := Transform3D(Basis(), Vector3(0.0, 10.0, 10.0)).looking_at(Vector3.ZERO)
	var projection := Projection.create_perspective(40.0, 16.0 / 9.0, 0.1, 220.0)
	var planes: Array[Plane] = []
	for k in 6:
		planes.append(transform * projection.get_projection_plane(k))
	var ground := Vector2(-0.5, 0.5)
	assert_true(RoadRibbonField.box_in_frustum(Rect2(-4.0, -4.0, 8.0, 8.0), ground, planes))
	assert_false(RoadRibbonField.box_in_frustum(Rect2(-4.0, 40.0, 8.0, 8.0), ground, planes))
	assert_false(RoadRibbonField.box_in_frustum(Rect2(300.0, -4.0, 8.0, 8.0), ground, planes))
	assert_true(RoadRibbonField.box_in_frustum(Rect2(300.0, -4.0, 8.0, 8.0), ground, []))


func test_no_layer_without_real_roads() -> void:
	var field := RoadRibbonField.new()
	var grid := Fixtures.plains_grid(2)
	assert_false(
		field.setup(grid, [], _flat, null, Rect2(0, 0, 8, 8), Vector2.ZERO, Callable(), null)
	)
	field.free()


func test_behind_the_loading_screen_only_the_start_radius_is_built() -> void:
	var made := _setup(40.0, 6.0)
	var manager: ChunkManager = made[0]
	var field: RoadRibbonField = made[1]
	var layer := manager.layer(RoadRibbonField.LAYER)
	var target := Vector2(4.0, 4.0)
	manager.update(target)
	manager.loading = true
	manager.finish_all()
	var first := manager.live_chunks(RoadRibbonField.LAYER)
	assert_true(not first.is_empty())
	for chunk in first:
		assert_true(layer.distance_to(chunk, target) <= 6.0, "%s within the start radius" % chunk)
	assert_eq(manager.queued_count(RoadRibbonField.LAYER, 6.0), 0, "the start radius is complete")
	manager.loading = false
	manager.finish_all()
	assert_true(manager.live_chunks(RoadRibbonField.LAYER).size() > first.size(), "the rest after")
	manager.clear()
	field.free()


func test_the_start_radius_and_camera_are_data_and_close() -> void:
	var rings := ChunkRings.load_default()
	assert_true(rings.start_radius(RoadRibbonField.LAYER) > 0.0, "road start radius in the data")
	assert_true(rings.start_radius(&"terrain") == 0.0, "other layers have none")
	assert_true(CameraRig.START_DISTANCE < CameraRig.DEFAULT_DISTANCE)
	assert_true(
		CameraRig.START_DISTANCE > TerrainNear.ENABLE_DISTANCE,
		"the near terrain is not built behind the loading screen"
	)
