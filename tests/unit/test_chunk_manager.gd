# gdlint: disable=max-public-methods
extends TestCase
## ChunkManager (TASK-072b): rings, hysteresis, the layer interface, threaded planning, budget.

const SIZE := 8.0
const AREA := Rect2(-200.0, -200.0, 400.0, 400.0)


## A stub layer that records what the manager asks of it; its plan is a pure function of the chunk.
class Stub:
	extends RefCounted
	var live := {}
	var built := 0
	var freed := 0
	var plans := {}
	var delay_usec := 0

	func plan(chunk: Vector2i) -> Variant:
		var values := PackedInt32Array()
		for i in 64:
			values.append((chunk.x * 73856093) ^ (chunk.y * 19349663) ^ i)
		return values

	func build(chunk: Vector2i, plan_value: Variant) -> void:
		if delay_usec > 0:
			OS.delay_usec(delay_usec)
		live[chunk] = true
		plans[chunk] = plan_value
		built += 1

	func free_chunk(chunk: Vector2i) -> void:
		live.erase(chunk)
		freed += 1


func _rings(reach_units: float) -> ChunkRings:
	var rings := ChunkRings.new()
	rings.reach_m = {&"stub": reach_units * MapScale.metres_per_unit}
	return rings


func _manager(stub: Stub, reach_units := 20.0, threads := false, low := false) -> ChunkManager:
	var manager := ChunkManager.new(_rings(reach_units), low)
	manager.threads = threads
	manager.register(ChunkLayer.new(&"stub", SIZE, AREA, stub.build, stub.free_chunk, stub.plan))
	return manager


func _expected(layer: ChunkLayer, target: Vector2, radius: float) -> Dictionary:
	var result := {}
	var first := layer.chunk_at(target.x - radius - SIZE, target.y - radius - SIZE)
	var last := layer.chunk_at(target.x + radius + SIZE, target.y + radius + SIZE)
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			var chunk := Vector2i(x, z)
			if (
				layer.distance_to(chunk, target) <= radius
				and layer.chunk_rect(chunk).intersects(AREA)
			):
				result[chunk] = true
	return result


func test_moving_the_camera_builds_the_build_ring_and_frees_beyond_the_free_ring() -> void:
	var stub := Stub.new()
	var manager := _manager(stub)
	var layer := manager.layer(&"stub")
	var rings := _rings(20.0)
	var build := rings.build_radius(&"stub")
	var free := rings.free_radius(&"stub")
	manager.update(Vector2.ZERO)
	manager.finish_all()
	assert_eq(stub.live.keys().size(), _expected(layer, Vector2.ZERO, build).size())
	for chunk: Vector2i in _expected(layer, Vector2.ZERO, build):
		assert_true(stub.live.has(chunk), "built %s" % chunk)
	var target := Vector2(70.0, -10.0)
	manager.update(target)
	manager.finish_all()
	for chunk: Vector2i in stub.live:
		assert_true(
			layer.distance_to(chunk, target) <= free, "kept within the free ring %s" % chunk
		)
	for chunk: Vector2i in _expected(layer, target, build):
		assert_true(stub.live.has(chunk), "built around the new target %s" % chunk)
	assert_true(stub.freed > 0, "chunks behind the camera were freed")
	assert_eq(manager.live_chunks(&"stub").size(), stub.live.size())


func test_chunks_outside_the_layer_area_are_never_built() -> void:
	var stub := Stub.new()
	var manager := _manager(stub)
	manager.update(Vector2(AREA.end.x + 10.0, 0.0))
	manager.finish_all()
	for chunk: Vector2i in stub.live:
		assert_true(manager.layer(&"stub").chunk_rect(chunk).intersects(AREA), "%s" % chunk)


func test_oscillating_around_the_ring_border_builds_and_frees_nothing_after_the_first_pass(
) -> void:
	var stub := Stub.new()
	var manager := _manager(stub)
	var radius := _rings(20.0).build_radius(&"stub")
	var low := Vector2(-0.1 * radius, 0.0)
	var high := Vector2(0.1 * radius, 0.0)
	for target in [low, high]:
		manager.update(target)
		manager.finish_all()
	var built := stub.built
	var freed := stub.freed
	for i in 10:
		for target in [low, high]:
			manager.update(target)
			manager.finish_all()
	assert_eq(stub.built - built, 0, "no rebuilds")
	assert_eq(stub.freed - freed, 0, "no frees")


func test_a_stub_layer_gets_its_plan_in_build_and_is_freed_through_the_interface() -> void:
	var stub := Stub.new()
	var manager := _manager(stub)
	manager.update(Vector2.ZERO)
	manager.finish_all()
	for chunk: Vector2i in stub.plans:
		assert_eq(stub.plans[chunk], stub.plan(chunk))
	var count := stub.live.size()
	manager.clear()
	assert_eq(stub.freed, count, "clear frees every live chunk")
	assert_eq(stub.live.size(), 0)


func test_a_second_layer_is_added_without_touching_the_first() -> void:
	var stub := Stub.new()
	var other := Stub.new()
	var rings := _rings(20.0)
	rings.reach_m[&"other"] = 5.0 * MapScale.metres_per_unit
	var manager := ChunkManager.new(rings)
	manager.threads = false
	manager.register(ChunkLayer.new(&"stub", SIZE, AREA, stub.build, stub.free_chunk, stub.plan))
	manager.register(ChunkLayer.new(&"other", 4.0, AREA, other.build, other.free_chunk))
	manager.update(Vector2.ZERO)
	manager.finish_all()
	assert_true(other.live.size() > 0)
	assert_true(other.live.size() < 20, "its own, smaller ring: %d" % other.live.size())
	for chunk: Vector2i in other.plans:
		assert_eq(other.plans[chunk], null, "no planner: null plan")
	assert_eq(stub.live.size(), _expected(manager.layer(&"stub"), Vector2.ZERO, 30.0).size())


func test_threaded_plans_equal_single_thread_plans() -> void:
	var single := Stub.new()
	var threaded := Stub.new()
	var a := _manager(single, 20.0, false)
	var b := _manager(threaded, 20.0, true)
	for manager: ChunkManager in [a, b]:
		manager.update(Vector2(3.0, 5.0))
		manager.finish_all()
	assert_eq(threaded.live.size(), single.live.size())
	for chunk: Vector2i in single.plans:
		assert_eq(threaded.plans.get(chunk), single.plans[chunk], "%s" % chunk)


func test_threaded_process_carries_the_queue_over_until_settled() -> void:
	var stub := Stub.new()
	var manager := _manager(stub, 20.0, true)
	manager.update(Vector2.ZERO)
	assert_false(manager.is_settled())
	var frames := 0
	while not manager.is_settled() and frames < 10000:
		manager.process()
		frames += 1
	assert_true(manager.is_settled())
	assert_eq(stub.live.size(), _expected(manager.layer(&"stub"), Vector2.ZERO, 30.0).size())


func test_finishing_stays_within_the_frame_budget() -> void:
	var stub := Stub.new()
	stub.delay_usec = 1500
	var manager := _manager(stub)
	manager.budget_usec = 4000
	manager.update(Vector2.ZERO)
	var total := _expected(manager.layer(&"stub"), Vector2.ZERO, 30.0).size()
	var frames := 0
	while not manager.is_settled() and frames < 1000:
		var before := stub.built
		manager.process()
		frames += 1
		# The first chunk of a frame always runs; then only while the measured cost of a build
		# still fits the budget (wall-clock asserts would flake on a loaded machine).
		assert_true(stub.built - before >= 1, "progress every frame")
		assert_true(stub.built - before <= 2, "at most 2 builds of 1.5 ms in 4 ms")
	assert_eq(stub.built, total, "the queue carried over until everything was built")
	assert_true(frames >= total / 2, "spread over frames: %d" % frames)


func test_low_quality_has_smaller_rings_and_the_same_behaviour() -> void:
	var high := Stub.new()
	var low := Stub.new()
	var a := _manager(high)
	var b := _manager(low, 20.0, false, true)
	for manager: ChunkManager in [a, b]:
		manager.update(Vector2.ZERO)
		manager.finish_all()
	assert_true(low.live.size() < high.live.size(), "%d < %d" % [low.live.size(), high.live.size()])
	var rings := _rings(20.0)
	var expected := _expected(b.layer(&"stub"), Vector2.ZERO, rings.build_radius(&"stub", true))
	assert_eq(low.live.size(), expected.size())
	var radius := rings.build_radius(&"stub", true)
	for target in [Vector2(-0.1 * radius, 0.0), Vector2(0.1 * radius, 0.0)]:
		b.update(target)
		b.finish_all()
	var built := low.built
	for target in [Vector2(-0.1 * radius, 0.0), Vector2(0.1 * radius, 0.0)]:
		b.update(target)
		b.finish_all()
	assert_eq(low.built, built, "hysteresis on LOW too")


func test_invalidate_rebuilds_the_chunks_it_touches() -> void:
	var stub := Stub.new()
	var manager := _manager(stub)
	manager.update(Vector2.ZERO)
	manager.finish_all()
	var built := stub.built
	manager.invalidate(&"stub", Rect2(-1.0, -1.0, 2.0, 2.0))
	manager.finish_all()
	assert_eq(stub.built - built, 4, "the four chunks around the origin")
	assert_eq(stub.live.size(), _expected(manager.layer(&"stub"), Vector2.ZERO, 30.0).size())


func test_ring_radii_come_from_the_data_in_metres() -> void:
	var rings := ChunkRings.load_default()
	assert_true(rings != null)
	for layer: StringName in [&"terrain", &"trees", &"marks"]:
		assert_true(rings.reach(layer) > 0.0, "%s has a reach" % layer)
		assert_eq(rings.free_radius(layer), rings.build_radius(layer) * 1.2)
		assert_eq(rings.build_radius(layer), rings.reach(layer) * 1.5)
		assert_true(rings.build_radius(layer, true) < rings.build_radius(layer))
	var reach := rings.reach(&"terrain")
	MapScale.metres_per_unit = MapScale.DEFAULT_METRES_PER_UNIT * 2.0
	assert_true(is_equal_approx(rings.reach(&"terrain"), reach * 0.5), "metres, not units")
	MapScale.reset()


func test_a_camera_jump_frees_the_old_ring_over_several_frames() -> void:
	var stub := Stub.new()
	var manager := _manager(stub)
	manager.update(Vector2.ZERO)
	manager.finish_all()
	var count := stub.live.size()
	manager.budget_usec = 0
	manager.update(Vector2(150.0, 150.0))
	manager.process()
	assert_true(
		stub.freed < count, "not all %d freed in one zero-budget frame: %d" % [count, stub.freed]
	)
	manager.finish_all()
	assert_eq(stub.freed, count, "all freed once settled")


## TASK-134: the near terrain layer only exists while the camera is close.
func test_a_disabled_layer_frees_its_chunks_and_builds_nothing_until_enabled() -> void:
	var stub := Stub.new()
	var manager := _manager(stub)
	manager.update(Vector2.ZERO)
	manager.finish_all()
	var count := stub.live.size()
	assert_true(count > 0)
	manager.set_enabled(&"stub", false)
	assert_eq(manager.build_radius(&"stub"), 0.0)
	manager.update(Vector2.ZERO)
	manager.finish_all()
	assert_eq(stub.live.size(), 0, "every chunk freed, the one under the target too")
	manager.update(Vector2(30.0, 0.0))
	manager.finish_all()
	assert_eq(stub.live.size(), 0, "nothing built while disabled")
	manager.set_enabled(&"stub", true)
	manager.update(Vector2(30.0, 0.0))
	manager.finish_all()
	assert_eq(
		stub.live.size(),
		(
			_expected(
				manager.layer(&"stub"), Vector2(30.0, 0.0), _rings(20.0).build_radius(&"stub")
			)
			. size()
		)
	)


## A small ring is rescanned after a quarter of its build radius, not after RESCAN_DISTANCE.
func test_a_small_ring_is_rescanned_after_a_quarter_of_its_build_radius() -> void:
	var stub := Stub.new()
	var manager := ChunkManager.new(_rings(2.0))
	manager.threads = false
	manager.register(ChunkLayer.new(&"stub", 1.0, AREA, stub.build, stub.free_chunk, stub.plan))
	var build := manager.build_radius(&"stub")
	assert_true(build * 0.25 < ChunkManager.RESCAN_DISTANCE)
	manager.update(Vector2.ZERO)
	manager.finish_all()
	var target := Vector2(build * 0.3, 0.0)
	manager.update(target)
	manager.finish_all()
	var layer := manager.layer(&"stub")
	for chunk: Vector2i in _expected(layer, target, build):
		assert_true(stub.live.has(chunk), "built around the moved target %s" % chunk)


## TASK-189: an instant layer (one cheap node per chunk, no worker plan) is built by the scan
## itself: after a camera jump its whole build ring exists before the first process().
func test_an_instant_layer_builds_its_ring_in_the_update_that_finds_it() -> void:
	var stub := Stub.new()
	var manager := ChunkManager.new(_rings(20.0))
	manager.threads = true
	manager.budget_usec = 0
	var layer := ChunkLayer.new(&"stub", SIZE, AREA, stub.build, stub.free_chunk)
	layer.instant = true
	manager.register(layer)
	manager.update(Vector2.ZERO)
	var expected := _expected(layer, Vector2.ZERO, manager.build_radius(&"stub"))
	assert_eq(stub.live.size(), expected.size(), "the whole ring, no frame later")
	assert_true(stub.plans.values().all(func(p: Variant) -> bool: return p == null), "no plan")
	var target := Vector2(150.0, 150.0)
	manager.update(target)
	expected = _expected(layer, target, manager.build_radius(&"stub"))
	for chunk: Vector2i in expected:
		assert_true(stub.live.has(chunk), "%s built at once after the jump" % chunk)
	manager.finish_all()
	assert_eq(stub.live.size(), expected.size(), "the old ring freed as usual")
	assert_true(manager.is_settled())


## TASK-189: a layer of a higher priority is planned before any job of a lower one.
func test_a_higher_priority_layer_is_planned_first() -> void:
	var near := Stub.new()
	var first := Stub.new()
	var rings := ChunkRings.new()
	rings.reach_m = {
		&"near": 20.0 * MapScale.metres_per_unit, &"first": 20.0 * MapScale.metres_per_unit
	}
	var manager := ChunkManager.new(rings)
	manager.threads = false
	manager.budget_usec = 0
	manager.register(ChunkLayer.new(&"near", SIZE, AREA, near.build, near.free_chunk, near.plan))
	var layer := ChunkLayer.new(&"first", SIZE, AREA, first.build, first.free_chunk, first.plan)
	layer.priority = 1
	manager.register(layer)
	manager.update(Vector2.ZERO)
	var total := _expected(layer, Vector2.ZERO, manager.build_radius(&"first")).size()
	while first.live.size() < total:
		manager.process()
		assert_eq(near.live.size(), 0, "nothing of the lower priority before the higher is done")
	manager.finish_all()
	assert_true(near.live.size() > 0)


## TASK-189: instant builds stay within their budget per scan / process(), nearest first.
func test_instant_builds_are_budgeted_nearest_first() -> void:
	var stub := Stub.new()
	stub.delay_usec = 1500
	var manager := ChunkManager.new(_rings(40.0))
	manager.instant_budget_usec = 3000
	var layer := ChunkLayer.new(&"stub", SIZE, AREA, stub.build, stub.free_chunk)
	layer.instant = true
	manager.register(layer)
	manager.update(Vector2.ZERO)
	var total := _expected(layer, Vector2.ZERO, manager.build_radius(&"stub")).size()
	assert_true(
		stub.live.size() >= 1 and stub.live.size() <= 3, "%d in the scan" % stub.live.size()
	)
	assert_true(stub.live.has(Vector2i(0, 0)) or stub.live.has(Vector2i(-1, -1)), "nearest first")
	assert_false(manager.is_settled())
	var frames := 0
	while stub.live.size() < total and frames < 1000:
		var before := stub.live.size()
		manager.process()
		assert_true(stub.live.size() - before <= 3, "within the budget")
		frames += 1
	assert_eq(stub.live.size(), total)
	assert_true(manager.is_settled())


func test_loading_mode_plans_the_whole_queue_in_one_batch_and_builds_the_same_chunks() -> void:
	var stub := Stub.new()
	var manager := _manager(stub)
	manager.loading = true
	manager.update(Vector2.ZERO)
	var wanted := _expected(
		manager.layer(&"stub"), Vector2.ZERO, _rings(20.0).build_radius(&"stub")
	)
	assert_true(wanted.size() > ChunkManager.BATCH_SIZE, "more jobs than a play batch holds")
	var frames := 0
	while not manager.is_settled() and frames < 2000:
		manager.process()
		frames += 1
	assert_true(manager.is_settled(), "settled through process()")
	assert_eq(stub.live.keys().size(), wanted.size())


## A sliced layer (TASK-195a, ChunkLayer.parts): each part is its own worker job, build_chunk gets
## the part plans in part order, threaded or not.
func test_a_sliced_layer_plans_its_parts_as_jobs_and_builds_them_in_order() -> void:
	for threaded in [false, true]:
		var built := {}
		var calls := [0]
		var lock := Mutex.new()
		var layer := ChunkLayer.new(
			&"stub",
			SIZE,
			AREA,
			func(chunk: Vector2i, plan_value: Variant) -> void: built[chunk] = plan_value,
			func(chunk: Vector2i) -> void: built.erase(chunk)
		)
		layer.parts = func(chunk: Vector2i) -> int: return 1 + absi(chunk.x) % 3
		layer.plan_part = func(chunk: Vector2i, part: int, count: int) -> Variant:
			lock.lock()
			calls[0] += 1
			lock.unlock()
			return Vector3i(chunk.x, part, count)
		var manager := ChunkManager.new(_rings(20.0))
		manager.threads = threaded
		manager.register(layer)
		manager.update(Vector2.ZERO)
		manager.finish_all()
		assert_true(built.size() > 10, "%d chunks" % built.size())
		var parts := 0
		for chunk: Vector2i in built:
			var plan: Array = built[chunk]
			var count := 1 + absi(chunk.x) % 3
			assert_eq(plan.size(), count, "parts of %s" % chunk)
			for k in count:
				assert_eq(plan[k], Vector3i(chunk.x, k, count))
			parts += count
		assert_eq(calls[0], parts, "one plan_part call per part (threaded %s)" % threaded)


## A sliced layer with `assemble` (TASK-195a: the merged tile mesh off the main thread): the worker
## that plans a chunk's last part assembles all part plans in part order, once per chunk;
## build_chunk gets the assembled value, threaded or not.
func test_a_sliced_layer_assembles_its_parts_once_on_a_worker() -> void:
	for threaded in [false, true]:
		var built := {}
		var assembled := [0]
		var lock := Mutex.new()
		var layer := ChunkLayer.new(
			&"stub",
			SIZE,
			AREA,
			func(chunk: Vector2i, plan_value: Variant) -> void: built[chunk] = plan_value,
			func(chunk: Vector2i) -> void: built.erase(chunk)
		)
		layer.parts = func(chunk: Vector2i) -> int: return 1 + absi(chunk.y) % 4
		layer.plan_part = func(chunk: Vector2i, part: int, _count: int) -> Variant:
			return chunk.x * 100 + part
		layer.assemble = func(chunk: Vector2i, parts: Array) -> Variant:
			lock.lock()
			assembled[0] += 1
			lock.unlock()
			return {"chunk": chunk, "parts": parts}
		var manager := ChunkManager.new(_rings(20.0))
		manager.threads = threaded
		manager.register(layer)
		manager.update(Vector2.ZERO)
		manager.finish_all()
		assert_true(built.size() > 10, "%d chunks" % built.size())
		assert_eq(assembled[0], built.size(), "one assembly per chunk (threaded %s)" % threaded)
		for chunk: Vector2i in built:
			var plan: Dictionary = built[chunk]
			assert_eq(plan["chunk"], chunk)
			var expected := []
			for k in 1 + absi(chunk.y) % 4:
				expected.append(chunk.x * 100 + k)
			assert_eq(plan["parts"], expected, "parts of %s in order" % chunk)


## A camera at `eye` looking at the origin (a 30° perspective out to 400 units): its frustum
## planes, as Camera3D.get_frustum gives them.
static func _frustum(eye: Vector3) -> Array[Plane]:
	var transform := Transform3D(Basis(), eye).looking_at(Vector3.ZERO)
	var projection := Projection.create_perspective(30.0, 16.0 / 9.0, 0.1, 400.0)
	var planes: Array[Plane] = []
	for k in 6:
		planes.append(transform * projection.get_projection_plane(k))
	return planes


## A manager whose stub layer has the start rule `rule` (metres, VIEW or FULL) and a start margin
## of one unit, seen by a camera south of the origin looking north.
func _start_manager(stub: Stub, rule: Variant) -> ChunkManager:
	var rings := _rings(20.0)
	rings.start_reach_m = {&"stub": rule}
	rings.start_margin_m = MapScale.metres_per_unit
	var manager := ChunkManager.new(rings)
	manager.threads = false
	manager.register(ChunkLayer.new(&"stub", SIZE, AREA, stub.build, stub.free_chunk, stub.plan))
	manager.set_start_view(_frustum(Vector3(0.0, 6.0, 30.0)), Vector2(-1.0, 1.0))
	return manager


## The chunks of `layer` within `radius` of `target` whose rectangle touches `planes` over
## heights -1 .. 1.
func _expected_view(
	layer: ChunkLayer, target: Vector2, radius: float, planes: Array[Plane]
) -> Dictionary:
	var result := {}
	var heights := Vector2(-1.0, 1.0)
	for chunk: Vector2i in _expected(layer, target, radius):
		if ChunkManager.box_in_frustum(layer.chunk_rect(chunk), heights, planes):
			result[chunk] = true
	return result


func test_a_view_layer_builds_its_start_view_without_the_build_factor_and_the_rest_in_play(
) -> void:
	var stub := Stub.new()
	var manager := _start_manager(stub, ChunkRings.VIEW)
	var layer := manager.layer(&"stub")
	manager.update(Vector2.ZERO)
	manager.loading = true
	manager.finish_all()
	var wanted := _expected_view(layer, Vector2.ZERO, 21.0, _frustum(Vector3(0, 6, 30)))
	assert_eq(stub.live, wanted, "start view: frustum within reach 20 + margin 1")
	assert_eq(manager.start_radius(&"stub"), 21.0)
	var ring := _expected(layer, Vector2.ZERO, 30.0)
	assert_true(ring.size() > wanted.size() + 10, "the build ring (x 1.5) is much more")
	var behind := false
	for chunk: Vector2i in _expected(layer, Vector2.ZERO, 21.0):
		behind = behind or not wanted.has(chunk)
	assert_true(behind, "chunks within the radius but out of view wait")
	manager.loading = false
	manager.finish_all()
	assert_eq(stub.live, ring, "in play the whole build ring, build factor 1.5")


func test_a_metres_rule_caps_the_start_radius_below_the_draw_reach() -> void:
	var stub := Stub.new()
	var manager := _start_manager(stub, 6.0 * MapScale.metres_per_unit)
	var layer := manager.layer(&"stub")
	manager.update(Vector2.ZERO)
	manager.loading = true
	manager.finish_all()
	assert_eq(manager.start_radius(&"stub"), 7.0, "min(20, 6) + margin 1")
	assert_eq(stub.live, _expected_view(layer, Vector2.ZERO, 7.0, _frustum(Vector3(0, 6, 30))))


func test_a_full_layer_builds_its_whole_ring_behind_the_loading_screen() -> void:
	var stub := Stub.new()
	var manager := _start_manager(stub, ChunkRings.FULL)
	manager.update(Vector2.ZERO)
	manager.loading = true
	manager.finish_all()
	assert_eq(manager.start_radius(&"stub"), 0.0)
	assert_eq(stub.live, _expected(manager.layer(&"stub"), Vector2.ZERO, 30.0), "as before")


func test_without_limit_start_every_layer_builds_its_whole_ring_behind_the_loading_screen() -> void:
	# LOAD_FULL (the screenshot / perf / readme tools): the first frame has every whole ring.
	var stub := Stub.new()
	var manager := _start_manager(stub, ChunkRings.VIEW)
	manager.limit_start = false
	manager.update(Vector2.ZERO)
	manager.loading = true
	manager.finish_all()
	assert_eq(stub.live, _expected(manager.layer(&"stub"), Vector2.ZERO, 30.0))


func test_a_start_view_chunk_is_measured_to_its_nearest_point() -> void:
	var stub := Stub.new()
	var manager := _start_manager(stub, 6.0 * MapScale.metres_per_unit)
	manager.set_start_view([] as Array[Plane])
	var layer := manager.layer(&"stub")
	manager.update(Vector2(1.0, 1.0))
	manager.loading = true
	manager.finish_all()
	# Chunk (0, 0) is 0..8: (1, 1) lies inside it; chunk (1, 0) starts 7 units east (nearest point
	# x = 8): within 7; chunk (2, 0) starts at x = 16: 15 units away, out.
	assert_true(stub.live.has(Vector2i(0, 0)))
	assert_true(stub.live.has(Vector2i(1, 0)), "nearest point 7 units away: in")
	assert_false(stub.live.has(Vector2i(2, 0)), "nearest point 15 units away: out")
	assert_true(layer.distance_to(Vector2i(1, 0), Vector2(1.0, 1.0)) <= 7.0)


## A stub whose plans take `plan_usec` on the worker.
class SlowStub:
	extends Stub
	var plan_usec := 0

	func plan(chunk: Vector2i) -> Variant:
		OS.delay_usec(plan_usec)
		return super.plan(chunk)


func test_an_own_batch_layer_never_holds_back_the_shared_lane() -> void:
	# The road ribbons (TASK-275m): seconds per chunk plan in a batch of their own; the trees, grid
	# and furniture after the first frame do not queue behind them.
	var fast := Stub.new()
	var slow := SlowStub.new()
	slow.plan_usec = 30000
	var rings := ChunkRings.new()
	rings.reach_m = {
		&"fast": 20.0 * MapScale.metres_per_unit, &"slow": 20.0 * MapScale.metres_per_unit
	}
	var manager := ChunkManager.new(rings)
	manager.threads = true
	manager.register(ChunkLayer.new(&"fast", SIZE, AREA, fast.build, fast.free_chunk, fast.plan))
	var slow_layer := ChunkLayer.new(&"slow", SIZE, AREA, slow.build, slow.free_chunk, slow.plan)
	slow_layer.own_batch = true
	slow_layer.priority = 1  # even ahead of the shared lane in the order
	manager.register(slow_layer)
	manager.update(Vector2.ZERO)
	var started := Time.get_ticks_msec()
	while manager.queued_count(&"fast") > 0 and Time.get_ticks_msec() - started < 10000:
		manager.process()
		OS.delay_usec(2000)
	assert_eq(manager.queued_count(&"fast"), 0, "the fast ring is complete")
	assert_true(Time.get_ticks_msec() - started < 10000, "within 10 s")
	assert_true(manager.queued_count(&"slow") > 0, "while the slow layer is still planning")
	assert_true(manager.shared_settled(), "everything but the own-batch layer is built")
	manager.clear()


func test_after_a_pan_the_unbuilt_chunk_nearest_the_target_is_built_first() -> void:
	var stub := OrderStub.new()
	var manager := ChunkManager.new(_rings(20.0))
	manager.threads = false
	manager.budget_usec = 1
	manager.register(ChunkLayer.new(&"stub", SIZE, AREA, stub.build, stub.free_chunk, stub.plan))
	manager.update(Vector2.ZERO)
	manager.finish_all()
	stub.order.clear()
	var target := Vector2(37.0, -5.0)
	manager.update(target)
	var layer := manager.layer(&"stub")
	var unbuilt := _expected(layer, target, 30.0)
	for chunk: Vector2i in stub.live:
		unbuilt.erase(chunk)
	var nearest := INF
	for chunk: Vector2i in unbuilt:
		nearest = minf(nearest, layer.distance_to(chunk, target))
	for frame in 3:
		manager.process()
	assert_eq(stub.order.size(), 3, "one chunk a frame on this budget")
	var last := 0.0
	for chunk in stub.order:
		var distance := layer.distance_to(chunk, target)
		assert_true(distance >= last, "nearest first")
		last = distance
	assert_eq(layer.distance_to(stub.order[0], target), nearest, "the nearest unbuilt one first")
	manager.clear()


## A stub that records its build order.
class OrderStub:
	extends Stub
	var order: Array[Vector2i] = []

	func build(chunk: Vector2i, plan_value: Variant) -> void:
		super.build(chunk, plan_value)
		order.append(chunk)


func test_in_play_the_own_batch_lane_plans_one_job_a_batch_and_the_shared_lane_gives_way() -> void:
	# A road chunk plans for seconds: with no plan cost known yet a full batch of 24 would keep
	# wait() / clear() blocked for all of them; and the two lanes together keep the spared cores.
	var slow := SlowStub.new()
	slow.plan_usec = 20000
	var rings := ChunkRings.new()
	rings.reach_m = {&"slow": 20.0 * MapScale.metres_per_unit}
	var manager := ChunkManager.new(rings)
	manager.threads = true
	var layer := ChunkLayer.new(&"slow", SIZE, AREA, slow.build, slow.free_chunk, slow.plan)
	layer.own_batch = true
	manager.register(layer)
	var cores := OS.get_processor_count()
	assert_eq(manager.play_workers(0), maxi(1, cores - ChunkManager.PLAY_THREADS_SPARED))
	manager.update(Vector2.ZERO)
	manager.process()
	assert_eq(manager.batch_size(1), ChunkManager.OWN_BATCH_PLAY_THREADS, "one job a thread")
	assert_eq(
		manager.play_workers(0),
		maxi(1, cores - ChunkManager.PLAY_THREADS_SPARED - ChunkManager.OWN_BATCH_PLAY_THREADS),
		"the shared lane gives the road lane's thread back while it plans"
	)
	manager.clear()


func test_a_still_camera_plans_the_rings_at_high_priority_and_the_own_lane_waits() -> void:
	# TASK-275n: after the loading screen the terrain and building rings stream in the shared lane;
	# while the camera stands still it plans at high pool priority (every play worker) and the far
	# road chunks wait for it; a moving camera keeps it at low priority beside the road lane.
	var fast := SlowStub.new()
	fast.plan_usec = 50000
	var slow := SlowStub.new()
	slow.plan_usec = 20000
	var rings := ChunkRings.new()
	rings.reach_m = {
		&"fast": 20.0 * MapScale.metres_per_unit, &"slow": 20.0 * MapScale.metres_per_unit
	}
	var manager := ChunkManager.new(rings)
	manager.threads = true
	manager.register(ChunkLayer.new(&"fast", SIZE, AREA, fast.build, fast.free_chunk, fast.plan))
	var slow_layer := ChunkLayer.new(&"slow", SIZE, AREA, slow.build, slow.free_chunk, slow.plan)
	slow_layer.own_batch = true
	manager.register(slow_layer)
	# Moving: low priority, both lanes side by side.
	manager.update(Vector2.ZERO)
	manager.process()
	assert_true(manager.batch_size(0) > 0 and manager.batch_size(1) > 0, "both lanes plan")
	assert_false(manager.batch_high(0), "the shared lane at low priority while moving")
	manager.clear()
	# Still: the shared lane at high priority, the own lane waits until it is idle.
	manager.camera_still = true
	manager.update(Vector2(1.0, 0.0))
	manager.process()
	assert_true(manager.batch_size(0) > 0, "the shared lane plans")
	assert_true(manager.batch_high(0), "at high priority")
	assert_eq(manager.batch_size(1), 0, "the own lane waits")
	# The camera moves while that batch runs: the own lane still waits for it to end.
	manager.camera_still = false
	manager.process()
	assert_eq(manager.batch_size(1), 0, "no road job beside a running high-priority batch")
	manager.camera_still = true
	var started := Time.get_ticks_msec()
	while manager.queued_count(&"fast") > 0 and Time.get_ticks_msec() - started < 10000:
		manager.process()
		assert_true(
			manager.queued_count(&"fast") == 0 or manager.batch_size(1) == 0,
			"no road job while the shared ring fills"
		)
		OS.delay_usec(1000)
	assert_eq(manager.queued_count(&"fast"), 0)
	manager.process()
	manager.process()
	assert_eq(manager.batch_size(1), ChunkManager.OWN_BATCH_PLAY_THREADS, "then the own lane plans")
	# Behind the loading screen the lanes plan side by side on every core, still or not.
	manager.clear()
	manager.update(Vector2(2.0, 0.0))
	manager.loading = true
	manager.process()
	assert_true(manager.batch_size(0) > 0 and manager.batch_size(1) > 0, "both lanes while loading")
	manager.clear()


func test_a_start_radius_beyond_the_build_ring_is_clamped_to_it() -> void:
	var stub := Stub.new()
	var rings := _rings(2.0)
	rings.start_reach_m = {&"stub": ChunkRings.VIEW}
	rings.start_margin_m = 2.0 * MapScale.metres_per_unit
	var manager := ChunkManager.new(rings)
	manager.register(ChunkLayer.new(&"stub", SIZE, AREA, stub.build, stub.free_chunk, stub.plan))
	assert_eq(manager.start_radius(&"stub"), 3.0, "reach 2 + margin 2 > build ring 3")


func test_the_start_view_of_a_real_camera_selects_the_chunks_at_its_target() -> void:
	var camera := Camera3D.new()  # outside a world: the test runner's root has none
	camera.look_at_from_position(Vector3(0.0, 6.0, 30.0), Vector3.ZERO)
	camera.fov = 30.0
	var stub := Stub.new()
	var manager := _start_manager(stub, ChunkRings.VIEW)
	var layer := manager.layer(&"stub")
	manager.set_start_view(ChunkManager.frustum_of(camera), Vector2(-1.0, 1.0))
	assert_true(manager.has_start_view())
	manager.update(Vector2.ZERO)
	manager.loading = true
	manager.finish_all()
	var seen := _expected_view(layer, Vector2.ZERO, 21.0, ChunkManager.frustum_of(camera))
	var radius := _expected(layer, Vector2.ZERO, 21.0)
	assert_eq(stub.live, seen)
	for chunk: Vector2i in [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1)]:
		assert_true(stub.live.has(chunk), "%s at the camera target" % chunk)
	assert_true(seen.size() < radius.size(), "the frustum leaves chunks of the radius out")
	# No camera: the start view is cleared, no stale planes – the whole radius counts as seen.
	manager.clear()
	manager.set_start_view([] as Array[Plane])
	assert_false(manager.has_start_view())
	manager.update(Vector2.ZERO)
	manager.finish_all()
	assert_eq(stub.live, radius)
	manager.clear()
	camera.free()


func test_progress_counts_built_planned_and_total_per_layer() -> void:
	var stub := Stub.new()
	var manager := _manager(stub)
	manager.update(Vector2.ZERO)
	var before: Dictionary = manager.progress()[&"stub"]
	assert_eq(before["built"], 0)
	assert_eq(before["planned"], 0)
	assert_true(int(before["total"]) > 0)
	manager.finish_all()
	var after: Dictionary = manager.progress()[&"stub"]
	assert_eq(after["built"], before["total"])
	assert_eq(after["planned"], after["built"])
	assert_eq(after["total"], after["built"])
	assert_true(float(after["build_ms"]) >= 0.0)


func test_threaded_plans_report_into_an_active_load_job_registry() -> void:
	var jobs := LoadJobs.start()
	var stub := Stub.new()
	var manager := _manager(stub, 20.0, true)
	manager.update(Vector2.ZERO)
	manager.finish_all()
	LoadJobs.stop(jobs)
	var done := 0
	for row in jobs.rows():
		done += int(row["done"])
	assert_eq(done, manager.progress()[&"stub"]["built"])
	assert_eq(jobs.running(), 0)
	assert_eq(jobs.queued(), 0)


## TASK-329: a layer whose callables hold the layer itself (NearHeightCache wraps them so) lives on
## after its manager unless the manager lets go of them.
func test_release_forgets_layers_whose_callables_hold_them() -> void:
	for threads: bool in [false, true]:
		var stub := Stub.new()
		var manager := _manager(stub, 20.0, threads)
		var held := _wrap_layer(manager)
		manager.update(Vector2.ZERO)
		manager.finish_all()
		manager.update(Vector2(60.0, 0.0))
		manager.release()
		assert_true(held.get_ref() == null, "the layer is gone (threads %s)" % threads)
		assert_eq(stub.freed, 0, "no chunk is freed one by one")
		assert_eq(manager.layers().size(), 0)


## Wraps the build callable of the stub layer in a lambda that holds the layer; returns a weak
## reference to it (in a function of its own: no local or temporary of the test holds it).
func _wrap_layer(manager: ChunkManager) -> WeakRef:
	var layer := manager.layer(&"stub")
	var build := layer.build_chunk
	layer.build_chunk = func(chunk: Vector2i, plan: Variant) -> void:
		if layer.id == &"stub":
			build.call(chunk, plan)
	return weakref(layer)
