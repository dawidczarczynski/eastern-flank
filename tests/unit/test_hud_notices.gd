extends TestCase
## Scene tests for the battle's notices (TASK-080, 346d): who moves, result banner, toast, targeting
## bar and loading screen. Timers are plain countdowns driven by advance(), so no scene tree is
## needed.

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
	_hud.show_toast("TARGET OUT OF RANGE")
	assert_true(toast.visible)
	assert_eq(toast.message(), _t("TARGET OUT OF RANGE"))
	toast.advance(2.0)
	_hud.show_toast("CANNOT REACH THAT POINT")  # restarts the countdown
	assert_eq(toast.remaining(), Toast.SECONDS)
	assert_eq(toast.message(), _t("CANNOT REACH THAT POINT"))
	toast.advance(2.0)
	assert_true(toast.visible)
	toast.advance(1.0)
	assert_false(toast.visible)
	assert_eq(toast.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(Toast.SECONDS, 2.8)


func test_targeting_bar_shows_hides_and_ignores_the_mouse() -> void:
	var bar := _hud.find_child("TargetingBar", true, false) as TargetingBar
	assert_false(bar.visible)
	_hud.show_targeting("BLIND FIRE", "Tank #2", "Pick a hex")
	assert_true(bar.visible)
	assert_eq(bar.title_text(), "BLIND FIRE")
	assert_eq(bar.unit_text(), "TANK #2")
	assert_eq(bar.instruction_text(), "Pick a hex")
	_hud.hide_targeting()
	assert_false(bar.visible)
	for node in [
		bar, bar.find_child("TitleBlock", true, false), bar.find_child("Hatch", true, false)
	]:
		assert_eq((node as Control).mouse_filter, Control.MOUSE_FILTER_IGNORE)


func test_notice_strings_have_polish_translations() -> void:
	TranslationServer.set_locale("pl")
	for key in [
		"TARGET OUT OF RANGE",
		"CANNOT REACH THAT POINT",
		"NO COMMAND POINTS LEFT THIS TURN",
		"CONFIRM",
		"CANCEL",
	]:
		assert_true(_t(key) != key, key)
	TranslationServer.set_locale("en")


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


func test_reject_toasts_match_command_reasons() -> void:
	var toasts: Dictionary = load("res://src/presentation/battle_controller.gd").REJECT_TOASTS
	for reason: String in toasts:
		var found := false
		for path in [
			"commands/attack_command",
			"commands/move_unit_command",
			"commands/fire_support_command",
			"movement",
		]:
			var source := FileAccess.get_file_as_string("res://src/core/%s.gd" % path)
			found = (
				found
				or source.contains('return "%s"' % reason)
				or source.contains('problem = "%s"' % reason)
				or source.contains('else "%s"' % reason)
			)
		assert_true(found, "no command returns the reason '%s'" % reason)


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
