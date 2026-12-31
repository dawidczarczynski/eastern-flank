extends TestCase
## The result of a battle on the staff map (TASK-346k): words per viewer, the moment without
## answers, long company lists.

const Fixtures := preload("res://tests/fixtures.gd")

static var _previous_locale: String

var _state: OperationalState
var _setup: BattleSetup


func before_all() -> void:
	_previous_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")


func after_all() -> void:
	TranslationServer.set_locale(_previous_locale)


func before_each() -> void:
	_state = Operation.build(&"suwalki_gap", 7)
	Fixtures.theatre_contact(_state)
	_setup = _state.pending_battles[0]


func _result(winner: int) -> BattleResult:
	var result := StaffMapContacts.draw_result(_setup)
	result.winner = winner
	result.reason = &"objective_taken"
	result.turns = 7
	for company in result.companies:
		if company.player != winner:
			company.strength_end = 0
			break
	result.settle(_setup)
	return result


func _model(viewer: int, winner := 1, events: Array = []) -> Dictionary:
	return StaffMapBattleResultModel.build(_state, _setup, _result(winner), events, viewer)


func test_outcome_and_order_of_the_sides_follow_the_viewer() -> void:
	assert_eq(_model(0)["outcome"], "Defeat")
	assert_eq(_model(1)["outcome"], "Victory")
	assert_eq(_model(1, -1)["outcome"], "Draw")
	assert_true(_model(0)["sides"][0]["nato"])
	assert_false(_model(1)["sides"][0]["nato"])
	assert_eq(_model(0)["line"], "Objective taken, turn 7")


func test_fates_without_and_with_the_events() -> void:
	var sides: Array = _model(0)["sides"]
	assert_eq(sides[0]["fate"], "Retreats")
	assert_eq(sides[1]["fate"], "Holds the field")
	assert_eq(sides[0]["readiness"], "")
	var ids := ContactBattle.formation_ids(_setup)
	var events: Array = [
		{
			"type": &"battle_consequences",
			"attacker_id": ids[0],
			"defender_id": ids[1],
			"losses": [1, 0],
			"strength": [[10, 9], [12, 12]],
			"readiness": [[100, 80], [100, 95]],
		},
		{
			"type": &"formation_retreated",
			"formation_id": ids[1],
			"to": Vector2i(2, 2),
			"blocked": false
		},
	]
	var own: Dictionary = _model(0, 1, events)["sides"][0]
	assert_true(own["fate"].begins_with("Retreats to HEX "), own["fate"])
	assert_eq(own["readiness"], "Readiness 80 %, was 100 %")
	events[1]["blocked"] = true
	assert_eq(_model(0, 1, events)["sides"][0]["fate"], "Retreat blocked")
	events[0]["strength"] = [[10, 0], [12, 12]]
	assert_eq(_model(0, 1, events)["sides"][0]["fate"], "Destroyed")


func test_a_lost_company_is_counted_and_listed() -> void:
	var own: Dictionary = _model(0)["sides"][0]
	var left := 0
	var total := 0
	for type: Dictionary in own["types"]:
		left += type["left"]
		total += type["total"]
	assert_eq(left, total - 1)
	assert_eq((own["companies"] as Array).size(), total)


func test_enter_closes_it_only_after_a_moment() -> void:
	var screen := StaffMapBattleResult.new()
	var now := [1000]
	screen.clock = func() -> int: return now[0]
	screen.present(_model(0))
	screen.answer()
	assert_true(screen.visible, "a double click on Resolve now does not close it unread")
	now[0] += HudScreen.DEAF_MSEC
	screen.answer()
	assert_false(screen.visible)
	screen.free()


func test_long_lists_scroll_and_the_button_stays_in_view() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var frame := Control.new()
	frame.size = Vector2(1280, 720)
	root.add_child(frame)
	var screen := StaffMapBattleResult.new()
	frame.add_child(screen)
	screen.size = frame.size
	for percent: int in [100, 150]:
		HudSize.choose(percent)
		screen.present(_model(0))
		assert_true(screen.footer.position.y + screen.footer.size.y <= 720.0, "at %d" % percent)
		assert_true(
			screen.scroll().position.y >= HudSize.px(screen.top_edge) - 1.0, "at %d" % percent
		)
	HudSize.choose(HudSize.DEFAULT)
	frame.free()
