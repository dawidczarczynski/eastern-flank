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
	var ok := field.setup(grid, null, _flat, null, area, ORIGIN, manager)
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
	var plan := field.plan_part(Vector2i(-1, -1), 0, 1)
	assert_true(plan[0] != null, "the street grid has roads in chunk (-1, -1)")
	var chunk := Vector2i(7, 7)
	field.build_chunk(chunk, [plan])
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
	assert_true(ChunkManager.box_in_frustum(Rect2(-4.0, -4.0, 8.0, 8.0), ground, planes))
	assert_false(ChunkManager.box_in_frustum(Rect2(-4.0, 40.0, 8.0, 8.0), ground, planes))
	assert_false(ChunkManager.box_in_frustum(Rect2(300.0, -4.0, 8.0, 8.0), ground, planes))
	assert_true(ChunkManager.box_in_frustum(Rect2(300.0, -4.0, 8.0, 8.0), ground, []))


func test_no_layer_without_real_roads() -> void:
	var field := RoadRibbonField.new()
	var grid := Fixtures.plains_grid(2)
	assert_false(field.setup(grid, null, _flat, null, Rect2(0, 0, 8, 8), Vector2.ZERO, null))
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
	var radius := manager.start_radius(RoadRibbonField.LAYER)
	assert_true(radius > 6.0, "start reach + the start margin")
	for chunk in first:
		assert_true(layer.distance_to(chunk, target) <= radius, "%s within the radius" % chunk)
	assert_eq(manager.queued_count(RoadRibbonField.LAYER, radius), 0, "the start radius is done")
	manager.loading = false
	manager.finish_all()
	assert_true(manager.live_chunks(RoadRibbonField.LAYER).size() > first.size(), "the rest after")
	manager.clear()
	field.free()


func test_the_start_radius_and_camera_are_data_and_close() -> void:
	var rings := ChunkRings.load_default()
	assert_true(rings.start_radius(RoadRibbonField.LAYER, 60.0) > 0.0, "road start radius in data")
	assert_eq(
		rings.start_radius(&"terrain", 30.0),
		30.0 + MapScale.to_units(rings.start_margin_m),
		"the terrain builds its start view (TASK-275n)"
	)
	assert_true(CameraRig.START_DISTANCE < CameraRig.DEFAULT_DISTANCE)
	assert_true(
		CameraRig.START_DISTANCE > TerrainNear.ENABLE_DISTANCE,
		"the near terrain is not built behind the loading screen"
	)


func test_a_freed_chunk_fades_out_before_it_goes_and_fades_back_in_if_built_again() -> void:
	var made := _setup(12.0)
	var manager: ChunkManager = made[0]
	var field: RoadRibbonField = made[1]
	var plan := field.plan_part(Vector2i(-1, -1), 0, 1)
	var chunk := Vector2i(7, 7)
	field.build_chunk(chunk, [plan])
	field.advance_fades(1.0)
	assert_eq(field.fade_of(chunk), 1.0, "faded in")
	var node: MeshInstance3D = field.chunk_nodes()[0]
	field.free_chunk(chunk)
	assert_true(is_instance_valid(node) and not node.is_queued_for_deletion(), "still drawn")
	assert_eq(node.transparency, 0.0, "no jump when freed")
	var last := 1.0
	var elapsed := 0.0
	while field.fade_of(chunk) > 0.0 and elapsed < 2.0:
		field.advance_fades(1.0 / 60.0)
		elapsed += 1.0 / 60.0
		assert_true(field.fade_of(chunk) <= last, "monotonic")
		last = field.fade_of(chunk)
	assert_true(elapsed <= 1.0, "faded out after %.2f s" % elapsed)
	assert_true(node.is_queued_for_deletion(), "then freed")
	assert_eq(field.fade_of(chunk), -1.0)
	# Freed and built again halfway through the fade-out: the same node fades back in.
	field.build_chunk(chunk, [plan])
	field.advance_fades(1.0)
	var again: MeshInstance3D = field.chunk_nodes()[0]
	field.free_chunk(chunk)
	field.advance_fades(RoadRibbonField.FADE_SECONDS * 0.5)
	var half := field.fade_of(chunk)
	field.build_chunk(chunk, [plan])
	assert_eq(field.chunk_nodes().size(), 1, "no second copy")
	assert_eq(field.chunk_nodes()[0], again, "the fading node is kept")
	assert_true(
		absf(field.fade_of(chunk) - half) < 1e-6,
		"from where it was: %f %f" % [field.fade_of(chunk), half]
	)
	field.advance_fades(1.0)
	assert_eq(again.transparency, 0.0)
	manager.clear()
	field.free()


## At the farthest zoom and the flattest tilt the camera never sees a road chunk beyond the
## layer's build ring (before TASK-275b every road of the cut always existed).
func test_no_chunk_in_view_at_the_farthest_zoom_lies_beyond_the_build_ring() -> void:
	var rings := ChunkRings.load_default()
	var build := MapScale.to_units(float(rings.reach_m[RoadRibbonField.LAYER])) * rings.build_factor
	var target := Vector3(0.0, 0.0, 0.0)
	var size := RoadRibbonField.CHUNK_UNITS
	var seen := 0
	for yaw: float in [0.0, PI / 5.0, PI / 2.0]:
		var offset := CameraMath.camera_offset(
			yaw, CameraMath.MAX_DISTANCE, 0.0, -CameraMath.PITCH_OFFSET_LIMIT
		)
		var transform := Transform3D(Basis(), target + offset).looking_at(target)
		# A wide 21:9 window, the battle camera's fov and far plane.
		var projection := Projection.create_perspective(40.0, 21.0 / 9.0, 0.1, 220.0)
		var planes: Array[Plane] = []
		for k in 6:
			planes.append(transform * projection.get_projection_plane(k))
		for x in range(-16, 16):
			for z in range(-16, 16):
				var rect := Rect2(Vector2(x, z) * size, Vector2.ONE * size)
				if not ChunkManager.box_in_frustum(rect, Vector2(-1.0, 1.0), planes):
					continue
				seen += 1
				var near := Vector2.ZERO.clamp(rect.position, rect.end)
				assert_true(
					near.length() <= build,
					"chunk %s seen at %.1f > %.1f" % [Vector2i(x, z), near.length(), build]
				)
	assert_true(seen > 10, "%d chunks in view" % seen)


## TASK-275m: the road chunk grid is 8 units, and every road point lies in exactly one chunk.
func test_road_chunks_are_eight_units_and_hold_every_road_point_once() -> void:
	var made := _setup(40.0)
	var manager: ChunkManager = made[0]
	var field: RoadRibbonField = made[1]
	var layer := manager.layer(RoadRibbonField.LAYER)
	assert_eq(layer.chunk_size, 8.0)
	assert_true(layer.own_batch, "planned in a batch of its own")
	var roads := Threads._street_grid().roads()
	for p in roads.run_points:
		var at := p / MapScale.metres_per_unit
		var chunk := layer.chunk_at(at.x, at.y)
		var owners := 0
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var rect := layer.chunk_rect(chunk + Vector2i(dx, dz))
				# Half-open squares: a point on a border belongs to the chunk east / south of it.
				if (
					at.x >= rect.position.x
					and at.x < rect.end.x
					and at.y >= rect.position.y
					and at.y < rect.end.y
				):
					owners += 1
		assert_eq(owners, 1, "road point %s in one chunk" % at)
	manager.clear()
	field.free()


## TASK-275m: the start radius is measured to a road chunk's nearest point: a chunk whose nearest
## point lies within start_reach_m + the start margin (and touches the start view) is built behind
## the loading screen, a farther one is not.
func test_the_road_start_radius_is_measured_to_the_chunk_nearest_point() -> void:
	var made := _setup(40.0, 6.0)
	var manager: ChunkManager = made[0]
	var field: RoadRibbonField = made[1]
	var layer := manager.layer(RoadRibbonField.LAYER)
	var target := Vector2(4.0, 4.0)
	manager.update(target)
	manager.loading = true
	manager.finish_all()
	var radius := 6.0 + MapScale.to_units(ChunkRings.new().start_margin_m)
	assert_eq(manager.start_radius(RoadRibbonField.LAYER), radius)
	var inside := 0
	for x in range(-6, 6):
		for z in range(-6, 6):
			var chunk := Vector2i(x, z)
			var distance := layer.distance_to(chunk, target)
			if distance > radius:
				assert_false(manager.is_live(RoadRibbonField.LAYER, chunk), "%s is out" % chunk)
			else:
				inside += 1
				assert_true(manager.is_live(RoadRibbonField.LAYER, chunk), "%s is in" % chunk)
	assert_true(inside > 0)
	manager.clear()
	field.free()
