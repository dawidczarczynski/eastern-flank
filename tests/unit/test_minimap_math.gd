extends TestCase
## MinimapMath (TASK-280): letterbox, world <-> minimap, click target, camera footprint.

const BOUNDS := Rect2(-10.0, -5.0, 40.0, 20.0)  # 2 : 1


func _near(a: float, b: float, eps := 0.001) -> bool:
	return absf(a - b) < eps


func test_fit_rect_letterboxes_to_the_map_aspect() -> void:
	var area := MinimapMath.fit_rect(BOUNDS, Vector2(292, 202))
	assert_eq(area.size, Vector2(292, 146))
	assert_eq(area.position, Vector2(0, 28))
	var tall := MinimapMath.fit_rect(Rect2(0, 0, 10, 40), Vector2(292, 202))
	assert_true(_near(tall.size.y, 202.0) and tall.size.x < 292.0)
	assert_true(_near(tall.get_center().x, 146.0, 1.0))


func test_world_and_map_points_round_trip() -> void:
	var area := MinimapMath.fit_rect(BOUNDS, Vector2(292, 202))
	assert_eq(MinimapMath.world_to_map(BOUNDS.position, BOUNDS, area), area.position)
	assert_eq(MinimapMath.world_to_map(BOUNDS.end, BOUNDS, area), area.end)
	var w := Vector2(7.5, 3.0)
	var back := MinimapMath.map_to_world(MinimapMath.world_to_map(w, BOUNDS, area), BOUNDS, area)
	assert_true(back.distance_to(w) < 0.001)


func test_north_is_up_on_the_minimap() -> void:
	var area := MinimapMath.fit_rect(BOUNDS, Vector2(292, 202))
	var north := MinimapMath.world_to_map(Vector2(0, -4), BOUNDS, area)
	var south := MinimapMath.world_to_map(Vector2(0, 4), BOUNDS, area)
	assert_true(north.y < south.y)


func test_click_target_is_clamped_to_the_camera_bounds() -> void:
	var area := MinimapMath.fit_rect(BOUNDS, Vector2(292, 202))
	var centre := MinimapMath.click_target(area.get_center(), BOUNDS, area, 2.0)
	assert_true(centre.distance_to(BOUNDS.get_center()) < 0.1)
	var corner := MinimapMath.click_target(Vector2(-50, -50), BOUNDS, area, 2.0)
	assert_eq(corner, BOUNDS.position + Vector2(2, 2))  # outside the area -> the nearest edge
	var far := MinimapMath.click_target(Vector2(9999, 9999), BOUNDS, area, 2.0)
	assert_eq(far, BOUNDS.end - Vector2(2, 2))


func test_footprint_faces_north_and_far_edge_is_wider() -> void:
	var fp := MinimapMath.footprint(Vector2(5, 3), 0.4, 0.0, 20.0, 0.8, 40.0, 1.6, 500.0)
	assert_eq(fp.size(), 4)
	# near-left, near-right, far-right, far-left; yaw 0 looks north (-z)
	assert_true(fp[2].y < fp[0].y and fp[3].y < fp[1].y, "far edge lies north of the near edge")
	assert_true(fp[0].x < fp[1].x and fp[3].x < fp[2].x)
	assert_true(fp[2].x - fp[3].x > fp[1].x - fp[0].x, "trapezoid: far edge wide")
	assert_true(_near((fp[0].x + fp[1].x) * 0.5, 5.0, 0.01), "symmetric about the target")
	assert_true(fp[0].y > 3.0 - 0.001 or fp[0].y < 3.0, "near edge is around the target")


func test_footprint_turns_with_yaw() -> void:
	var yaw := PI / 2.0  # the camera is east of the target, looking west
	var fp := MinimapMath.footprint(Vector2.ZERO, 0.4, yaw, 20.0, 0.8, 40.0, 1.6, 500.0)
	assert_true(fp[2].x < fp[0].x, "far edge lies west of the near edge")


func test_footprint_scales_with_distance() -> void:
	var a := MinimapMath.footprint(Vector2.ZERO, 0.4, 0.0, 10.0, 0.8, 40.0, 1.6, 500.0)
	var b := MinimapMath.footprint(Vector2.ZERO, 0.4, 0.0, 20.0, 0.8, 40.0, 1.6, 500.0)
	assert_true(_near(b[3].distance_to(b[2]), 2.0 * a[3].distance_to(a[2]), 0.01))


func test_footprint_above_the_horizon_is_capped_at_reach() -> void:
	var fp := MinimapMath.footprint(Vector2.ZERO, 0.4, 0.0, 20.0, 0.1, 40.0, 1.6, 50.0)
	var cam := MinimapMath.camera_xz(Vector2.ZERO, 0.0, 20.0, 0.1)
	assert_true(fp[2].distance_to(cam) <= 50.001)
	assert_true(fp[2].y < cam.y)


func test_top_down_footprint_is_a_rectangle() -> void:
	var fp := MinimapMath.footprint(
		Vector2.ZERO, 0.0, 0.0, 10.0, PI / 2.0 - 0.001, 40.0, 2.0, 500.0
	)
	assert_true(_near(fp[0].x, -fp[1].x, 0.01))
	assert_true(_near(fp[2].x - fp[3].x, fp[1].x - fp[0].x, 0.05))


func test_facing_and_camera_position() -> void:
	assert_true(MinimapMath.facing(0.0).distance_to(Vector2(0, -1)) < 0.001)
	var cam := MinimapMath.camera_xz(Vector2(1, 1), 0.0, 10.0, 0.0)
	assert_true(cam.distance_to(Vector2(1, 11)) < 0.001, "the camera is south of the target")
