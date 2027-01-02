extends TestCase
## The battle's pause (TASK-346f): the panel, what leaving loses, the second click that leaves and
## the settings page inside the battle.

const SETTINGS := "user://test_battle_pause.cfg"

var _pause: BattlePause


func after_each() -> void:
	_pause.get_parent().remove_child(_pause)
	_pause.free()


func _make(campaign: bool, can_save := false) -> BattlePause:
	_pause = BattlePause.new(campaign, can_save, SETTINGS)
	(Engine.get_main_loop() as SceneTree).root.add_child(_pause)
	return _pause


func test_it_opens_and_closes_and_says_so() -> void:
	_make(false)
	var seen: Array[String] = []
	_pause.opened.connect(func() -> void: seen.append("opened"))
	_pause.closed.connect(func() -> void: seen.append("closed"))
	_pause.toggle()
	assert_true(_pause.is_open())
	_pause.resume.pressed.emit()
	assert_false(_pause.is_open())
	assert_eq(seen, ["opened", "closed"] as Array[String])
	assert_false(_pause.close_topmost(), "nothing to close")


func test_the_sentence_tells_what_leaving_really_loses() -> void:
	_make(true)
	_pause.open()
	assert_eq(_pause.shown_text(), _t(BattlePause.CAMPAIGN_LOSS))
	assert_false(_pause.save.visible)
	after_each()
	_make(false, true)
	_pause.open()
	assert_eq(
		_pause.shown_text(), "%s %s" % [_t(BattlePause.SINGLE_LOSS), _t(BattlePause.RECORD_NOTE)]
	)
	assert_true(_pause.save.visible)


func test_leaving_takes_two_clicks_and_esc_stays() -> void:
	_make(false)
	var left := [0]
	_pause.leave_confirmed.connect(func() -> void: left[0] += 1)
	_pause.open()
	_pause.leave.pressed.emit()
	assert_eq(left[0], 0)
	assert_true(_pause.is_asking() and not _pause.leave.visible)
	assert_true(_pause.close_topmost(), "Esc stays")
	assert_true(_pause.is_open() and not _pause.is_asking())
	_pause.leave.pressed.emit()
	_pause.leave_yes.pressed.emit()
	assert_eq(left[0], 1)


func test_settings_shows_only_what_counts_at_once_and_comes_back() -> void:
	_make(false)
	_pause.open()
	_pause.settings.pressed.emit()
	assert_true(_pause.is_in_settings())
	assert_true(_pause.page.choice(MenuSettingsPage.HUD_SIZE, 100) != null)
	assert_true(_pause.page.choice(MenuSettingsPage.FULL_SCREEN, true).button_pressed)
	assert_false(_pause.page._choices.has(MenuSettingsPage.QUALITY))
	assert_false(_pause.page._choices.has(MenuSettingsPage.LOCALE_NAME))
	assert_true(_pause.close_topmost())
	assert_false(_pause.is_in_settings())
	assert_true(_pause.is_open())


func _t(key: String) -> String:
	return String(TranslationServer.translate(key))
