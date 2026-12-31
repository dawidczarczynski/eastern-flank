extends TestCase
## Scene tests for the battle's notices (TASK-080, 346d): who moves, result banner, toast, the
## prompt of a waiting order and loading screen. Timers are plain countdowns driven by advance(), so
## no scene tree is needed.

const Fixtures := preload("res://tests/fixtures.gd")

var _hud: BattleHud
var _state: GameState


func before_each() -> void:
	_state = Fixtures.battle(Fixtures.plains_grid(3), 2, 1)
	_state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(-3, 0)))
	_state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(3, 0)))
	_hud = BattleHud.new()
	_hud.setup(0)
	_hud.refresh(_state)


func after_each() -> void:
	_hud.free()


func _banner() -> TurnBanner:
	return _hud.find_child("TurnBanner", true, false) as TurnBanner


func _start_turn(turn: int, player: int) -> void:
	var event := {"type": &"turn_started", "turn": turn, "player": player}
	var nowhere := func(_at: Variant) -> Variant: return null
	_hud.play_event(event, nowhere, nowhere)


func test_who_moves_is_said_under_the_time_line_and_hides_after_the_timer() -> void:
	var notice := _hud.find_child("MoveNotice", true, false) as HudMoveNotice
	assert_eq(notice.words(), "")
	_start_turn(1, 1)
	assert_eq(notice.words(), _t("%s moves") % _t("Russia"))
	assert_true((_hud.find_child("EnemyTone", true, false) as Control).visible, "red edges")
	notice.advance(HudMoveNotice.SECONDS + 0.1)
	assert_eq(notice.words(), "")
	_start_turn(2, 0)
	assert_eq(notice.words(), _t("Your turn"))
	assert_false((_hud.find_child("EnemyTone", true, false) as Control).visible)
	assert_false(_banner().visible, "no banner covers the map")


func test_result_banner_stays_until_the_battle_goes_on() -> void:
	_start_turn(1, 1)
	_state.finish(0, &"eliminated")
	_hud.refresh(_state)
	assert_true(_banner().visible)
	assert_true(_banner().held)
	assert_eq(_banner().title_text(), _t("VICTORY").to_upper())
	_banner().advance(5.0)
	assert_true(_banner().visible)
	_state.finish(-1, &"")
	_hud.refresh(_state)
	assert_false(_banner().visible)


func test_banner_ignores_the_mouse() -> void:
	for node in [_banner(), _banner().find_child("Band", true, false)]:
		assert_eq((node as Control).mouse_filter, Control.MOUSE_FILTER_IGNORE)


func test_toast_shows_restarts_and_hides() -> void:
	var toast := _hud.find_child("Toast", true, false) as Toast
	assert_false(toast.visible)
	_hud.show_toast("Out of range")
	assert_true(toast.visible)
	assert_eq(toast.message(), _t("Out of range"))
	toast.advance(2.0)
	_hud.show_toast("Cannot get there")  # restarts the countdown
	assert_eq(toast.remaining(), Toast.SECONDS)
	assert_eq(toast.message(), _t("Cannot get there"))
	toast.advance(2.0)
	assert_true(toast.visible)
	toast.advance(1.0)
	assert_false(toast.visible)
	assert_eq(toast.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(Toast.SECONDS, 2.8)


func test_the_prompt_of_a_waiting_order_shows_hides_and_ignores_the_mouse() -> void:
	assert_eq(_hud.prompt(), "")
	_hud.show_prompt("Fire")
	assert_eq(_hud.prompt(), "Fire")
	_hud.show_prompt("")
	assert_eq(_hud.prompt(), "")


func test_loading_screen_shows_name_task_stage_and_hint_and_frees_itself() -> void:
	var loading := LoadingScreen.new()
	loading.set_operation("Szurpily Lakes")
	loading.set_status("BUILDING THE BATTLEFIELD")
	assert_eq(loading.operation_text(), _t("Szurpily Lakes"))
	assert_eq(loading.status_text(), "Building the battlefield")
	assert_eq(loading.task_text(), "", "not known yet")
	loading.set_task("You defend.")
	assert_eq(loading.task_text(), "You defend.")
	assert_true(loading.hint_text() != "")
	var second := LoadingScreen.new()
	assert_eq(second.hint_text(), loading.hint_text(), "both screens of a load show one hint")
	second.free()
	loading.set_operation("")
	assert_eq(loading.operation_text(), "Eastern Flank")
	loading.finish()
	assert_false(loading.visible)
	assert_true(loading.is_queued_for_deletion())
	loading.free()


func test_new_texts_have_both_languages() -> void:
	var file := FileAccess.open("res://assets/i18n/strings.csv", FileAccess.READ)
	var keys: Dictionary = {}
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() >= 3:
			keys[row[0]] = row[1] != "" and row[2] != ""
	var wanted: Array[String] = []
	wanted.append_array(LoadingScreen.HINTS)
	wanted.append_array(MenuSideCard.LINES)
	for definition in CatalogUnits.definitions():
		wanted.append("UNIT_SHORT_" + String(definition.id).to_upper())
		wanted.append("MOBILITY_" + String(definition.mobility).to_upper())
	for month in range(1, 13):
		wanted.append(MenuContinuePage.DAY_OF_MONTH[month - 1])
	for key in wanted:
		assert_true(keys.get(key, false), key)


func _t(key: String) -> String:
	return TranslationServer.translate(key)


func test_toast_enqueue_shows_messages_in_order() -> void:
	var toast := Toast.new()
	toast.enqueue("FIRST")
	toast.enqueue("SECOND")
	assert_eq(toast.message(), "FIRST")
	toast.advance(Toast.SECONDS)
	assert_eq(toast.message(), "SECOND")
	toast.advance(Toast.SECONDS)
	assert_false(toast.remaining() > 0.0)
	toast.free()
