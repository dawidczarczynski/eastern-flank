extends TestCase
## The posture buttons in the ribbon (TASK-158): active posture, enabled flag, click meaning.

const M := preload("res://src/presentation/operational/staff_map_posture_switcher_model.gd")


func test_armed_posture_wins_over_the_formations_own() -> void:
	assert_eq(M.active_posture(&"defend", &""), &"defend")
	assert_eq(M.active_posture(&"defend", &"march"), &"march")


func test_enabled_only_for_own_on_the_viewers_turn_without_blockers() -> void:
	assert_true(M.enabled(true, true, false, false, false))
	assert_false(M.enabled(false, true, false, false, false))
	assert_false(M.enabled(true, false, false, false, false))
	assert_false(M.enabled(true, true, true, false, false))
	assert_false(M.enabled(true, true, false, true, false))
	assert_false(M.enabled(true, true, false, false, true))


func test_click_with_an_order_sets_the_posture_unless_it_is_the_same() -> void:
	assert_eq(M.click_action(true, &"march", &"", &"defend"), M.SET)
	assert_eq(M.click_action(true, &"march", &"", &"march"), M.NONE)


func test_click_without_an_order_arms_and_a_second_click_drops_it() -> void:
	assert_eq(M.click_action(false, &"march", &"", &"defend"), M.ARM)
	assert_eq(M.click_action(false, &"march", &"defend", &"defend"), M.DISARM)
	assert_eq(M.click_action(false, &"march", &"defend", &"advance"), M.ARM)
