extends TestCase
## TASK-240b: the camera-pose warm-up of the map layers is a no-op without a GPU or outside the
## tree (no error, no node added, the camera and the map view untouched), its poses cover the
## suite's distances, and the chunk state text it compares is stable. What the poses compile is
## measured by the frame suite (`mid`, `town`, `overview` with 0 DRAW compiles).

var _free: Array[Node] = []


func after_each() -> void:
	for node in _free:
		if is_instance_valid(node):
			node.free()
	_free.clear()


func _rig() -> CameraRig:
	var rig := CameraRig.new()
	var camera := Camera3D.new()
	camera.name = "Camera3D"
	rig.add_child(camera)
	_free.append(rig)
	return rig


func test_begin_outside_the_tree_does_nothing() -> void:
	var rig := _rig()
	rig.set_view(Vector2(3.0, 4.0), 0.5, 13.0)
	var map := Node3D.new()
	_free.append(map)
	var warm := MapWarmUp.new()
	assert_false(warm.begin(rig, map), "begin outside the tree")
	assert_false(warm.is_running())
	assert_false(warm.step(), "no pose to draw")
	warm.end()
	assert_eq(warm.frames_drawn, 0)
	assert_eq(rig.target(), Vector2(3.0, 4.0))
	assert_true(is_equal_approx(rig.yaw(), 0.5), "yaw kept")
	assert_true(is_equal_approx(rig.distance(), 13.0), "distance kept")
	assert_eq(map.process_mode, Node.PROCESS_MODE_INHERIT, "the map view still processes")
	assert_eq(rig.get_child_count(), 1, "no node added to the rig")
	assert_eq(map.get_child_count(), 0, "no node added to the map view")


func test_null_arguments_do_nothing() -> void:
	var warm := MapWarmUp.new()
	assert_false(warm.begin(null, null))
	assert_false(warm.step())
	warm.end()
	assert_false(warm.is_running())


func test_poses_cover_far_and_close_views_both_ways() -> void:
	var poses := MapWarmUp.poses(0.25)
	assert_eq(poses.size(), 1 + (MapWarmUp.DISTANCES.size() - 1) * MapWarmUp.TURNS.size())
	assert_true(is_equal_approx(poses[0].x, 0.25), "the far pose looks the start way")
	assert_true(
		is_equal_approx(poses[0].y, CameraRig.DEFAULT_DISTANCE), "the overview distance first"
	)
	var distances := {}
	var headings := {}
	for pose in poses:
		distances[snappedf(pose.y, 0.01)] = true
		headings[snappedf(pose.x, 0.01)] = true
	for distance in [24.0, 1.2, 0.6]:
		assert_true(distances.has(snappedf(distance, 0.01)), "a pose at %s" % distance)
	assert_true(headings.has(snappedf(0.25 + PI, 0.01)), "the close poses also look back")


func test_chunk_state_is_stable_and_sees_a_change() -> void:
	var manager := ChunkManager.new()
	var managers: Array[ChunkManager] = [manager, null]
	var first := MapWarmUp.chunk_state(managers)
	assert_eq(MapWarmUp.chunk_state(managers), first, "the same state reads the same")
	manager.update(Vector2(5.0, 6.0))
	assert_true(MapWarmUp.chunk_state(managers) != first, "a moved target is a change")
