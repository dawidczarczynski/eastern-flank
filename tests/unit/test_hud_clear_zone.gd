extends TestCase
## HUD clear zone maths (TASK-150): insets, pan clamp, panel side, ease shift.

const MAP := Rect2(0, 0, 2000, 1000)
const VIEW := Vector2(1000, 500)

const INSETS := Vector4(100, 50, 40, 20)  # top, bottom, left, right


func test_clear_rect_is_the_viewport_minus_the_insets() -> void:
	assert_eq(StaffMapCameraMath.clear_rect(VIEW, INSETS), Rect2(40, 100, 940, 350))


func test_clamp_lets_the_theatre_edge_reach_the_clear_zone_edge() -> void:
	# zoom 1: the clear zone's top-left corner may reach the map's top-left corner
	var p := StaffMapCameraMath.clamp_position(Vector2(-500, -500), 1.0, MAP, VIEW, INSETS)
	assert_eq(p + Vector2(40, 100) - VIEW * 0.5, Vector2.ZERO)
	# and the bottom-right corner of the clear zone the map's bottom-right corner
	p = StaffMapCameraMath.clamp_position(Vector2(9000, 9000), 1.0, MAP, VIEW, INSETS)
	assert_eq(p + Vector2(980, 450) - VIEW * 0.5, MAP.end)


func test_clamp_without_insets_is_unchanged() -> void:
	var a := StaffMapCameraMath.clamp_position(Vector2(-500, 5000), 1.0, MAP, VIEW)
	assert_eq(a, StaffMapCameraMath.clamp_position(Vector2(-500, 5000), 1.0, MAP, VIEW, Vector4()))


func test_clamp_centres_the_clear_zone_vertically_when_the_map_is_smaller() -> void:
	var p := StaffMapCameraMath.clamp_position(Vector2(10, 10), 0.25, MAP, VIEW, INSETS)
	var centre_y := 275.0  # centre of the clear zone on screen
	assert_eq(p.y + (centre_y - VIEW.y * 0.5) / 0.25, MAP.get_center().y)


func test_a_map_narrower_than_the_screen_stays_centred_whatever_docks() -> void:
	var docked := Vector4(100, 50, 400, 0)
	var a := StaffMapCameraMath.clamp_position(Vector2(10, 10), 0.25, MAP, VIEW, docked)
	var b := StaffMapCameraMath.clamp_position(Vector2(10, 10), 0.25, MAP, VIEW, INSETS)
	assert_eq(a.x, MAP.get_center().x)
	assert_eq(b.x, MAP.get_center().x)


func test_ground_insets_are_the_screen_ones_when_flat_and_stretch_with_the_pitch() -> void:
	var flat := StaffMapCameraMath.ground_insets(INSETS, VIEW, 0.0)
	assert_true(flat.is_equal_approx(INSETS), str(flat))
	var g := StaffMapCameraMath.ground_insets(INSETS, VIEW, 50.0)
	# The ground at the lower edge is nearer than the flat share says, so its inset is larger.
	assert_true(g.y > INSETS.y / cos(deg_to_rad(50.0)), str(g))
	assert_eq(Vector2(g.z, g.w), Vector2(40, 20))


func test_panel_docks_opposite_the_counter() -> void:
	assert_true(StaffMapCameraMath.panel_on_left(1000.0, 1440.0, true))  # counter right of centre
	assert_false(StaffMapCameraMath.panel_on_left(400.0, 1440.0, true))
	assert_false(StaffMapCameraMath.panel_on_left(1000.0, 1440.0, false))  # left dock busy
	assert_false(StaffMapCameraMath.panel_on_left(720.0, 1440.0, true))  # exactly centre


func test_ease_shift_is_zero_inside_and_minimal_outside() -> void:
	var clear := Rect2(0, 100, 1000, 400)
	assert_eq(StaffMapCameraMath.ease_shift(Vector2(500, 300), clear, 40.0), Vector2.ZERO)
	assert_eq(StaffMapCameraMath.ease_shift(Vector2(500, 80), clear, 40.0), Vector2(0, 60))
	assert_eq(StaffMapCameraMath.ease_shift(Vector2(990, 520), clear, 40.0), Vector2(-30, -60))


func test_a_narrow_map_is_centred_in_the_area_beside_the_dock() -> void:
	var view := Vector2(1440, 900)
	var map := Rect2(0, 0, 1000, 800)
	var insets := Vector4(92, 76, 0, 420)
	var p := StaffMapCameraMath.clamp_position(Vector2(9, 9), 1.0, map, view, insets, 420.0)
	# the map centre lands in the middle of the free 1020 px
	assert_eq((map.get_center().x - p.x) + view.x * 0.5, 510.0)
	var closed := StaffMapCameraMath.clamp_position(Vector2(9, 9), 1.0, map, view)
	assert_eq((map.get_center().x - closed.x) + view.x * 0.5, 720.0)


func test_eastmost_target_reaches_the_free_area_with_the_dock_inset() -> void:
	var view := Vector2(1440, 900)
	var map := Rect2(0, 0, 4000, 2000)
	var insets := Vector4(92, 76, 0, StaffMapRightDock.WIDTH)
	var p := StaffMapCameraMath.clamp_position(Vector2(9000, 1000), 1.0, map, view, insets, 420.0)
	var east_x := map.end.x - 10.0  # a target 10 px inside the east edge
	var screen_x := (east_x - p.x) + view.x * 0.5
	assert_true(screen_x <= StaffMapCameraMath.clear_rect(view, insets).end.x)
	# without the inset the same target stays under the dock
	var q := StaffMapCameraMath.clamp_position(Vector2(9000, 1000), 1.0, map, view, Vector4())
	assert_true((east_x - q.x) + view.x * 0.5 > 1020.0)
