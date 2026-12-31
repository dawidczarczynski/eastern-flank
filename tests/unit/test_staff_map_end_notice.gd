extends TestCase
## The end of the campaign on the staff map (TASK-346k): the score, putting it aside and bringing it
## back, viewer and language; after a nuclear attack only the way to the menu.

static var _map: StaffMap
static var _previous_locale: String
var _now := 0


func before_all() -> void:
	_previous_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")


func after_all() -> void:
	TranslationServer.set_locale(_previous_locale)


func before_each() -> void:
	_map = StaffMap.new()
	_map.auto_build = false
	_map.viewer_player = 0
	(Engine.get_main_loop() as SceneTree).root.add_child(_map)
	assert_true(_map.build_now(), "staff map builds")
	_end().clock = _later


func after_each() -> void:
	_map.free()
	_map = null


## A clock that is a second later whenever it is read.
func _later() -> int:
	_now += 1000
	return _now


func _end() -> StaffMapEndNotice:
	return _map.escalation_hud().end_notice()


func _emit(events: Array[Dictionary]) -> void:
	for event in events:
		_map.simulation().event_emitted.emit(event)


func _press(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	_map._unhandled_input(event)


func test_scored_end_can_be_left_for_the_map_and_reopened() -> void:
	var state := _map.simulation().state
	_emit(OperationVictory.end(state, 0, &"round_limit", -1))
	var notice := _end()
	assert_true(notice.visible)
	assert_eq(notice.title_text(), "Victory")
	assert_true(notice.table_cell_texts().has("You"))
	assert_false(_map.hud().visible, "nothing of the map's HUD stays over it")
	_map.set_viewer(1)
	assert_eq(notice.title_text(), "Defeat", "the other side reads its own result")
	TranslationServer.set_locale("pl")
	_map.refresh_texts()
	assert_eq(notice.title_text(), "Porażka")
	TranslationServer.set_locale("en")
	_map.refresh_texts()
	_press(KEY_ESCAPE)
	assert_false(notice.visible, "Esc: look at the map")
	assert_true(_map.hud().visible)
	var line := _map.escalation_hud().over_notice()
	assert_true(line.visible)
	assert_eq(line.message(), "The war is over. Defeat.")
	_press(KEY_ENTER)
	assert_true(notice.visible, "Enter brings the result back")
	assert_false(line.visible)
	notice.press_aside()
	line.button.pressed.emit()
	assert_true(notice.visible, "and so does the button")


func test_the_nuclear_end_has_only_the_way_to_the_menu() -> void:
	_emit(EscalationRules.nuclear_use(_map.simulation().state, 1))
	var notice := _end()
	assert_true(notice.visible)
	assert_false(notice.aside.visible)
	var asked := [0]
	_map.escalation_hud().menu_requested.disconnect(
		_map.escalation_hud().menu_requested.get_connections()[0]["callable"]
	)
	_map.escalation_hud().menu_requested.connect(func() -> void: asked[0] += 1)
	notice.press_menu()
	assert_eq(asked[0], 0, "the words are not there yet")
	_press(KEY_ESCAPE)
	assert_true(notice.visible, "Esc does not close it")
	notice.seek(StaffMapEndNotice.FRAME_AT + StaffMapEndNotice.FRAME_FADE)
	notice.press_menu()
	assert_eq(asked[0], 1)
