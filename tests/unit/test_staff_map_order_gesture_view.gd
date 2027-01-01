# gdlint: disable=max-public-methods
extends TestCase
## The order gesture wired into the staff map (TASK-153 stage 1): click-click ordering, the
## no-orders-left refusal, the note at the target, the attack look, the simulation left untouched.

const Fixtures := preload("res://tests/fixtures.gd")

static var _map: StaffMap
static var _previous_locale: String


func before_all() -> void:
	_previous_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_map = StaffMap.new()
	_map.auto_build = false
	(Engine.get_main_loop() as SceneTree).root.add_child(_map)
	assert_true(_map.build_now(), "staff map builds")


func after_all() -> void:
	_map.free()
	_map = null
	TranslationServer.set_locale(_previous_locale)


func after_each() -> void:
	for formation in _map.simulation().state.formations:
		formation.order = null
	_map.simulation().state.orders_issued = 0
	_map.simulation().state.ordered_this_turn.clear()
	_map.select_formation(&"")
	_map.set_viewer(_map.simulation().state.current_player)
	_map.order_gesture().tick(1.0)


func _own() -> Formation:
	for formation in _map.simulation().state.formations:
		if formation.owner_id == _map.simulation().state.current_player:
			return formation
	return null


func _far_hex(formation: Formation, distance := 3) -> Vector2i:
	var state := _map.simulation().state
	for c: Vector2i in state.grid.coords():
		if _map.counters().counter_at(_map.hex_screen_position(c)) != &"":
			continue  # a symbol stands over it and would take the click
		if Hex.distance(c, formation.coord) == distance and state.formation_at(c) == null:
			if not OperationalRoutes.plan(state, formation, c, false).is_empty():
				return c
	return StaffMapRoutePreview.OFF


func _click_hex(c: Vector2i) -> void:
	_map.click_at(_map.hex_screen_position(c))


func test_selecting_an_own_formation_arms_the_gesture() -> void:
	var formation := _own()
	_map._sync_gesture()
	assert_eq(_map.order_gesture().state(), StaffMapOrderGesture.State.IDLE)
	_map.select_formation(formation.id)
	_map._sync_gesture()
	assert_eq(_map.order_gesture().state(), StaffMapOrderGesture.State.ARMED)
	assert_eq(_map.order_gesture().formation_id(), formation.id)


func test_a_second_click_on_the_armed_counter_disarms() -> void:
	var formation := _own()
	_map.select_formation(formation.id)
	_map.click_at(_frame_centre(formation.id))
	assert_eq(_map.selected_formation(), &"")
	assert_eq(_map.order_gesture().state(), StaffMapOrderGesture.State.IDLE)


func test_right_click_on_a_hex_opens_the_ring_without_disarming() -> void:
	var formation := _own()
	var target := _far_hex(formation)
	_map.select_formation(formation.id)
	assert_true(_map.right_click_at(_map.hex_screen_position(target)), "the ring opens")
	assert_true(_map.order_ring().is_open())
	assert_eq(_map.selected_formation(), formation.id, "the formation stays selected")
	_map.order_ring().close()


func test_click_click_issues_the_order_and_settles_back_to_idle() -> void:
	var formation := _own()
	var target := _far_hex(formation)
	_map.select_formation(formation.id)
	_click_hex(target)
	assert_eq(formation.order.destination, target)
	assert_eq(_map.order_gesture().state(), StaffMapOrderGesture.State.COMMITTED)
	assert_true(_map.orders().has_fresh(), "the new line settles from full opacity")
	_map.order_gesture().tick(StaffMapOrderGesture.SETTLE_SEC + 0.01)
	assert_eq(_map.order_gesture().state(), StaffMapOrderGesture.State.IDLE)


func test_aiming_and_arming_leave_the_simulation_untouched() -> void:
	var formation := _own()
	var before := _map.simulation().state.snapshot()
	var history := _map.simulation().history.size()
	_map.select_formation(formation.id)
	_map.order_gesture().hover(_far_hex(formation), {"valid": true}, 3)
	_map.order_gesture().cancel()
	assert_eq(_map.simulation().state.snapshot(), before)
	assert_eq(_map.simulation().history.size(), history)


func test_no_orders_left_refuses_the_click_without_a_command() -> void:
	var formation := _own()
	var state := _map.simulation().state
	state.orders_issued = state.orders_per_turn(formation.owner_id)
	assert_eq(state.orders_left(), 0)
	_map.select_formation(formation.id)
	var history := _map.simulation().history.size()
	_click_hex(_far_hex(formation))
	assert_eq(_map.simulation().history.size(), history, "no command was sent")
	assert_true(formation.order == null)
	assert_eq(_map.selected_formation(), formation.id, "still armed")


func test_note_at_the_target_names_why_no_order_is_possible() -> void:
	var formation := _own()
	var state := _map.simulation().state
	var target := _far_hex(formation)
	var preview := StaffMapRoute.preview_in_posture(state, formation, target, &"march")
	assert_eq(StaffMapRoutePreview.note_of(state, formation, preview), "")
	state.orders_issued = state.orders_per_turn(formation.owner_id)
	assert_eq(
		StaffMapRoutePreview.note_of(state, formation, preview),
		StaffMapOrderRingModel.reason_text(StaffMapOrderGesture.REASON_NO_ORDERS)
	)


func test_verdicts_of_a_route() -> void:
	var formation := _own()
	var state := _map.simulation().state
	var target := _far_hex(formation)
	var good := StaffMapRoute.preview_in_posture(state, formation, target, &"march")
	assert_true(StaffMapRoutePreview.verdict_of(state, formation, good)["valid"])
	var own_hex := StaffMapRoute.preview_in_posture(state, formation, formation.coord, &"march")
	assert_false(StaffMapRoutePreview.verdict_of(state, formation, own_hex)["valid"])


func test_the_style_says_attack_planned_and_defend() -> void:
	var attack := StaffMapRoute.style(&"advance", false, true)
	assert_true(attack["attack"])
	assert_true(attack["planned"])
	var issued := StaffMapRoute.style(&"defend", true)
	assert_false(issued["attack"])
	assert_false(issued["planned"])
	assert_true(issued["defend_arc"])


func test_ribbon_is_dashed_and_flows_only_when_asked() -> void:
	var ribbon := StaffMapRouteRibbon.new()
	assert_false(ribbon.is_flowing())
	ribbon.set_flowing(true)
	assert_true(ribbon.is_flowing())
	ribbon.set_flowing(false)
	assert_false(ribbon.is_flowing())
	assert_true(ribbon.line_parameter(&"dash_on_px") > 0.0)
	ribbon.free()


func test_line_mesh_carries_the_length_along_the_line_in_uv_y() -> void:
	var line := PackedVector3Array([Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(2, 0, 3)])
	var mesh := StaffMapLines.polylines_mesh([line])
	var uvs: PackedVector2Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var lengths := []
	for uv in uvs:
		if not lengths.has(uv.y):
			lengths.append(uv.y)
	lengths.sort()
	assert_eq(lengths, [0.0, 2.0, 5.0])


func test_simplify_drops_the_wobble_and_keeps_the_end_points() -> void:
	var points := PackedVector2Array(
		[Vector2(0, 0), Vector2(2, 0.2), Vector2(4, -0.2), Vector2(6, 0), Vector2(6, 4)]
	)
	var out := StaffMapRoute.simplify(points, StaffMapRoute.SIMPLIFY_TOLERANCE)
	assert_eq(out, PackedVector2Array([Vector2(0, 0), Vector2(6, 0), Vector2(6, 4)]))


# --- stage 2: arrival time, alternative line, conflict mark, stub ---


func _aim(formation: Formation, hex: Vector2i) -> StaffMapRoutePreview:
	_map.select_formation(formation.id)
	var route := _map.route_preview()
	route.set_hex(hex)
	route.rebuild()
	return route


func test_aiming_shows_the_arrival_time_at_the_target() -> void:
	var formation := _own()
	_aim(formation, _far_hex(formation))
	assert_true(_map.route_marks().time_rects().size() > 0)


func _mate(formation: Formation) -> Formation:
	for other in _map.simulation().state.formations:
		if other != formation and other.owner_id == formation.owner_id:
			return other
	return null


func test_an_invalid_target_shows_no_arrival_time() -> void:
	var formation := _own()
	var mate := _mate(formation)
	assert_true(mate != null)
	_aim(formation, mate.coord)
	assert_true(_map.route_marks().is_unreachable(), "an occupied own hex is no target")
	assert_eq(_map.route_marks().time_rects().size(), 0)


func test_the_conflict_mark_shows_when_another_own_order_ends_there() -> void:
	var formation := _own()
	var target := _far_hex(formation)
	var mate := _mate(formation)
	mate.order = FormationOrder.new(target)
	var route := _aim(formation, target)
	assert_eq(route.extras()["conflict"]["formation_id"], mate.id)
	assert_true(_map.route_marks().extras_of().has("conflict"))
	mate.order = null
	route = _aim(formation, target)
	assert_false(route.extras().has("conflict"), "no mark once the other order is gone")


func test_aiming_leaves_the_state_identical_with_all_extras() -> void:
	var formation := _own()
	var before := _map.simulation().state.snapshot()
	_aim(formation, _far_hex(formation))
	assert_eq(_map.simulation().state.snapshot(), before)


func test_the_alternative_plan_is_made_once_per_debounced_rebuild() -> void:
	var formation := _own()
	var route := _aim(formation, _far_hex(formation))
	var plans := route.alt_plans_made()
	for i in 5:
		route.set_hex(_far_hex(formation, 2 + i % 2))
	assert_eq(route.alt_plans_made(), plans, "hovering alone plans nothing")
	route.rebuild()
	assert_eq(route.alt_plans_made(), plans + 1)


func test_clicking_a_head_edits_the_order_for_free() -> void:
	var formation := _own()
	var first := _far_hex(formation)
	assert_true(first != StaffMapRoutePreview.OFF, "a reachable hex")
	_map.select_formation(formation.id)
	_click_hex(first)
	_map.order_gesture().tick(1.0)
	var state := _map.simulation().state
	var left := state.orders_left()
	var heads := _map.orders().heads_on_screen()
	assert_true(heads.has(formation.id), "the issued order has a head")
	_map.click_at(heads[formation.id])
	assert_eq(_map.order_gesture().state(), StaffMapOrderGesture.State.EDITING)
	assert_eq(_map.order_gesture().edited_from(), formation.id)
	assert_eq(formation.order.destination, first, "the old order stays until replaced")
	var second := _far_hex(formation, 2)
	if second != StaffMapRoutePreview.OFF and second != first:
		_click_hex(second)
		assert_eq(formation.order.destination, second)
		assert_eq(state.orders_left(), left, "re-aiming this turn's order is free")


func test_esc_while_editing_keeps_the_order() -> void:
	var formation := _own()
	var first := _far_hex(formation)
	_map.select_formation(formation.id)
	_click_hex(first)
	_map.order_gesture().tick(1.0)
	_map.click_at(_map.orders().heads_on_screen()[formation.id])
	assert_true(_map._cancel_gesture(), "no hex aimed: Esc ends the editing")
	assert_eq(_map.order_gesture().state(), StaffMapOrderGesture.State.IDLE)
	assert_eq(formation.order.destination, first)


## Where the symbol of a formation is drawn and clicked (it floats over its place).
func _frame_centre(id: StringName) -> Vector2:
	var symbol := _map.counters().counter(id)
	return symbol.position + symbol.frame_rect().get_center()
