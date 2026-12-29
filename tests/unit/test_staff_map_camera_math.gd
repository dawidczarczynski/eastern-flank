extends TestCase
## Staff map camera maths (TASK-093a).

const MAP := Rect2(0, 0, 2000, 1000)
const VIEW := Vector2(1000, 500)
const UNIT := 20.0


func test_min_zoom_fits_the_whole_map() -> void:
	assert_eq(StaffMapCameraMath.min_zoom(MAP, VIEW), 0.5)
	assert_eq(StaffMapCameraMath.min_zoom(MAP, Vector2(1000, 100)), 0.1)


func test_max_zoom_shows_about_ten_hexes_and_is_not_below_min() -> void:
	var z := StaffMapCameraMath.max_zoom(Vector2(1280, 720), 20.0, 0.38)
	assert_true(absf(z - 2.4) < 0.001)
	assert_eq(StaffMapCameraMath.max_zoom(Vector2(100, 100), 20.0, 5.0), 5.0)


func test_clamp_keeps_the_view_inside_the_map() -> void:
	var p := StaffMapCameraMath.clamp_position(Vector2(-500, 5000), 1.0, MAP, VIEW)
	assert_eq(p, Vector2(500, 750))
	p = StaffMapCameraMath.clamp_position(Vector2(5000, -5000), 1.0, MAP, VIEW)
	assert_eq(p, Vector2(1500, 250))


func test_clamp_centres_when_the_map_is_smaller_than_the_view() -> void:
	var p := StaffMapCameraMath.clamp_position(Vector2(10, 10), 0.25, MAP, VIEW)
	assert_eq(p, Vector2(1000, 500))


func test_zoom_by_is_clamped() -> void:
	assert_eq(StaffMapCameraMath.zoom_by(1.0, 100.0, 0.5, 2.0), 2.0)
	assert_eq(StaffMapCameraMath.zoom_by(1.0, -100.0, 0.5, 2.0), 0.5)
	assert_true(StaffMapCameraMath.zoom_by(1.0, 1.0, 0.5, 2.0) > 1.0)


# --- TASK-125, TASK-349: the tilted perspective camera ---


func test_pitch_zero_ground_viewport_and_cursor_are_the_screen() -> void:
	assert_eq(StaffMapCameraMath.ground_viewport(VIEW, 0.0), VIEW)
	assert_eq(StaffMapCameraMath.drag_delta(Vector2(10, -20), 2.0, 0.0), Vector2(-5, 10))


func test_pitch_zero_reproduces_the_v0_camera() -> void:
	# v0: the world pixel under the cursor is position + (cursor - viewport / 2) / zoom.
	var position := Vector2(700, 400)
	var zoom := 1.5
	var cursor := Vector2(800, 100)
	var expected := position + (cursor - VIEW * 0.5) / zoom
	var target := Vector3(position.x, 0.0, position.y) / UNIT
	var hit := StaffMapCameraMath.plane_point(cursor, VIEW, target, zoom * UNIT, 0.0)
	assert_true((hit * UNIT).distance_to(expected) < 0.001, str(hit * UNIT))
	# Same limits as v0 when flat.
	var ground := StaffMapCameraMath.ground_viewport(VIEW, 0.0)
	assert_eq(StaffMapCameraMath.min_zoom(MAP, ground), 0.5)


func test_tilt_foreshortens_the_ground_by_cos_pitch() -> void:
	var ground := StaffMapCameraMath.ground_viewport(VIEW, 60.0)
	assert_true(absf(ground.y - 1000.0) < 0.01)
	assert_true(absf(StaffMapCameraMath.min_zoom(MAP, ground) - 0.5) < 0.0001)
	assert_true(StaffMapCameraMath.min_zoom(Rect2(0, 0, 100, 1000), ground) > 0.49)
	var drag := StaffMapCameraMath.drag_delta(Vector2(0, 10), 1.0, 60.0)
	assert_true(absf(drag.y + 20.0) < 0.01)


func test_clamp_with_tilt_uses_the_ground_viewport() -> void:
	var ground := StaffMapCameraMath.ground_viewport(VIEW, 60.0)  # 1000 x 1000 ground pixels
	var p := StaffMapCameraMath.clamp_position(Vector2(-500, -500), 1.0, MAP, ground)
	assert_eq(p.x, 500.0)
	assert_true(absf(p.y - 500.0) < 0.01)  # the map's 1000 px depth fits exactly: centred


func test_plane_point_and_project_agree_at_every_pitch() -> void:
	var target := Vector3(30, 0, 20)
	for pitch in [0.0, 20.0, 35.0, 52.0, 58.0]:
		for cursor in [Vector2(0, 0), Vector2(1000, 500), Vector2(321, 77)]:
			var hit := StaffMapCameraMath.plane_point(cursor, VIEW, target, 40.0, pitch)
			var back := StaffMapCameraMath.project(
				Vector3(hit.x, 0.0, hit.y), VIEW, target, 40.0, pitch
			)
			assert_true(back.distance_to(cursor) < 0.01, "%s %s" % [pitch, cursor])
		var centre := StaffMapCameraMath.plane_point(VIEW * 0.5, VIEW, target, 40.0, pitch)
		assert_true(centre.distance_to(Vector2(30, 20)) < 0.001)


func test_camera_transform_matches_the_ray() -> void:
	var target := Vector3(5, 0, 7)
	var eye := StaffMapCameraMath.eye_distance(VIEW, 40.0)
	var xf := StaffMapCameraMath.camera_transform(target, 35.0, eye)
	var ray := StaffMapCameraMath.screen_ray(VIEW * 0.5, VIEW, target, 40.0, 35.0)
	assert_true(xf.origin.distance_to(ray["origin"]) < 0.001)
	var forward := -xf.basis.z
	assert_true(forward.distance_to(ray["direction"]) < 0.001)
	assert_true(forward.y < 0.0 and forward.z < 0.0, "looks down and north")
	assert_true(absf(xf.basis.x.dot(Vector3.RIGHT) - 1.0) < 0.0001, "no yaw")


func test_the_maths_is_what_the_engine_camera_shows() -> void:
	var eye := StaffMapCameraMath.eye_distance(VIEW, 40.0)
	var xf := StaffMapCameraMath.camera_transform(Vector3(30, 0, 20), 52.0, eye)
	var lens := Projection.create_perspective(
		StaffMapCameraMath.FOV, VIEW.x / VIEW.y, eye * 0.1, eye * 8.0
	)
	for point: Vector3 in [Vector3(30, 0, 20), Vector3(24, 1.5, 12), Vector3(33, 0.4, 24)]:
		var seen := xf.affine_inverse() * point
		var clip := lens * Vector4(seen.x, seen.y, seen.z, 1.0)
		var engine := VIEW * 0.5 + Vector2(clip.x, -clip.y) / clip.w * VIEW * 0.5
		var ours := StaffMapCameraMath.project(point, VIEW, Vector3(30, 0, 20), 40.0, 52.0)
		assert_true(ours.distance_to(engine) < 0.05, "%s: %s vs %s" % [point, ours, engine])


func test_what_is_farther_is_smaller() -> void:
	var target := Vector3(30, 0, 20)
	var near := StaffMapCameraMath.nearness(Vector3(30, 0, 24), VIEW, target, 40.0, 52.0)
	var middle := StaffMapCameraMath.nearness(target, VIEW, target, 40.0, 52.0)
	var far := StaffMapCameraMath.nearness(Vector3(30, 0, 10), VIEW, target, 40.0, 52.0)
	assert_true(absf(middle - 1.0) < 0.0001)
	assert_true(near > middle and far < middle, "%f %f %f" % [near, middle, far])


func test_a_point_behind_the_eye_stays_below_the_screen() -> void:
	var at := StaffMapCameraMath.project(Vector3(30, 0, 400), VIEW, Vector3(30, 0, 20), 40.0, 52.0)
	assert_true(at.is_finite() and at.y > VIEW.y)
	assert_true(at.length() < 11000.0, "small shapes there stay valid")


func test_cursor_centred_zoom_keeps_the_ground_point() -> void:
	var position := Vector2(700, 400)
	for pitch in [0.0, 35.0, 58.0]:
		for cursor in [Vector2(800, 100), Vector2(20, 480)]:
			var before := _ground(cursor, position, 1.0, pitch)
			var moved := StaffMapCameraMath.zoom_about(
				position, 1.0, 2.0, cursor, VIEW, UNIT, pitch
			)
			var after := _ground(cursor, moved, 2.0, pitch)
			assert_true(before.distance_to(after) < 0.001, "%s vs %s" % [before, after])


func test_dragging_holds_the_ground_under_the_cursor() -> void:
	var position := Vector2(700, 400)
	for pitch in [0.0, 52.0]:
		var from := Vector2(300, 60)
		var to := Vector2(420, 330)
		var delta := StaffMapCameraMath.grab_delta(from, to, VIEW, 1.5, UNIT, pitch)
		var held := _ground(from, position, 1.5, pitch)
		var there := _ground(to, position + delta, 1.5, pitch)
		assert_true(held.distance_to(there) < 0.001, "%s vs %s" % [held, there])


## Every edge of the theatre can be brought into the clear zone, none farther than its edge.
func test_the_north_and_south_edges_reach_the_clear_zone() -> void:
	var insets := Vector4(60, 90, 0, 0)
	for pitch in [0.0, 35.0, 58.0]:
		var ground := StaffMapCameraMath.ground_viewport(VIEW, pitch)
		var margins := StaffMapCameraMath.ground_insets(insets, VIEW, pitch)
		var zoom := 4.0
		var north := StaffMapCameraMath.clamp_position(
			Vector2(1000, -9999), zoom, MAP, ground, margins
		)
		var south := StaffMapCameraMath.clamp_position(
			Vector2(1000, 9999), zoom, MAP, ground, margins
		)
		var top := _ground(Vector2(500, insets.x), north, zoom, pitch).y * UNIT
		var bottom := _ground(Vector2(500, VIEW.y - insets.y), south, zoom, pitch).y * UNIT
		assert_true(absf(top - MAP.position.y) < 0.5, "pitch %s north %s" % [pitch, top])
		assert_true(absf(bottom - MAP.end.y) < 0.5, "pitch %s south %s" % [pitch, bottom])


static func _ground(cursor: Vector2, position: Vector2, zoom: float, pitch: float) -> Vector2:
	var target := Vector3(position.x, 0.0, position.y) / UNIT
	return StaffMapCameraMath.plane_point(cursor, VIEW, target, zoom * UNIT, pitch)


func test_pitch_clamp_and_toggle() -> void:
	assert_eq(StaffMapCameraMath.clamp_pitch(-10.0), 0.0)
	assert_eq(StaffMapCameraMath.clamp_pitch(80.0), StaffMapCameraMath.PITCH_MAX)
	assert_eq(StaffMapCameraMath.toggle_pitch(35.0, 35.0), 0.0)
	assert_eq(StaffMapCameraMath.toggle_pitch(0.0, 42.0), 42.0)
	assert_eq(StaffMapCameraMath.toggle_pitch(0.0, 0.0), StaffMapCameraMath.PITCH_DEFAULT)


func test_zoom_level_thresholds_with_hysteresis() -> void:
	var t := Vector2(5.0, 9.0)
	assert_eq(StaffMapCameraMath.zoom_level(3.0, 0, t, 0.1), 0)
	assert_eq(StaffMapCameraMath.zoom_level(5.2, 0, t, 0.1), 0, "inside the band: stays")
	assert_eq(StaffMapCameraMath.zoom_level(5.6, 0, t, 0.1), 1)
	assert_eq(StaffMapCameraMath.zoom_level(4.8, 1, t, 0.1), 1, "inside the band: stays")
	assert_eq(StaffMapCameraMath.zoom_level(4.4, 1, t, 0.1), 0)
	assert_eq(StaffMapCameraMath.zoom_level(20.0, 0, t, 0.1), 2)
	assert_eq(StaffMapCameraMath.zoom_level(1.0, 2, t, 0.1), 0)
