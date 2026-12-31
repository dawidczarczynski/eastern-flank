extends TestCase
## The words of the "battle begins" screen (TASK-346k).

const Fixtures := preload("res://tests/fixtures.gd")
const AT := Vector2i(3, 4)

static var _previous_locale: String

var _state: OperationalState


func before_all() -> void:
	_previous_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")


func after_all() -> void:
	TranslationServer.set_locale(_previous_locale)


func before_each() -> void:
	_state = Operation.build(&"suwalki_gap", 7)
	Fixtures.theatre_contact(_state)


func _model(viewer: int) -> Dictionary:
	var setup := _state.pending_battles[0]
	var ids := ContactBattle.formation_ids(setup)
	return StaffMapContactModel.build(
		_state,
		setup,
		_state.get_formation(ids[0]),
		_state.get_formation(ids[1]),
		AT,
		viewer,
		func(_c: Vector2i) -> String: return "Suwałki"
	)


func test_own_side_comes_first_for_both_viewers() -> void:
	assert_true(_model(0)["sides"][0]["nato"])
	assert_false(_model(1)["sides"][0]["nato"])


func test_title_line_and_order_speak_to_the_viewer() -> void:
	var defender := _model(0)
	assert_true(defender["title"].ends_with(": Suwałki"), defender["title"])
	assert_true(defender["title"].begins_with("Defence"), defender["title"])
	assert_true(defender["line"].ends_with("You defend."), defender["line"])
	assert_true(defender["order"].begins_with("Enemy order: "), defender["order"])
	var attacker := _model(1)
	assert_true(attacker["line"].ends_with("You attack."), attacker["line"])
	assert_true(attacker["order"].begins_with("Your order: "), attacker["order"])


func test_caught_on_the_march() -> void:
	_state.pending_battles[0].missions[0].task = &"hold_out"
	var model := _model(0)
	assert_true(model["line"].ends_with("You are caught on the march."), model["line"])
	assert_true(model["sides"][0]["who"].ends_with("caught on the march"))


func test_the_enemy_shows_types_but_no_company_counts() -> void:
	var model := _model(0)
	var enemy: Dictionary = model["sides"][1]
	assert_false(enemy["types"].is_empty())
	for type: Dictionary in enemy["types"]:
		assert_eq([type["total"], type["left"]], [1, 1])
	assert_eq(enemy["units"], "")
	var own := 0
	for type: Dictionary in model["sides"][0]["types"]:
		own += type["total"]
	var companies := _state.pending_battles[0].companies
	assert_eq(
		own, companies.filter(func(c: BattleSetup.Company) -> bool: return c.player == 0).size()
	)
	assert_true(model["sides"][0]["units"].ends_with("units"), model["sides"][0]["units"])


func test_strength_and_odds_are_from_the_own_side() -> void:
	var setup := _state.pending_battles[0]
	var totals := Vector2i.ZERO  # attacker, defender
	for company in setup.companies:
		totals[0 if company.player == setup.attacker else 1] += company.strength
	assert_eq(
		_model(0)["odds"],
		(
			"Strength %d to %d, odds %s"
			% [totals.y, totals.x, StaffMapContactModel.odds_text(totals.y, totals.x)]
		)
	)
	assert_eq(StaffMapContactModel.odds_text(10, 14), "1 : 1.4")
	assert_eq(StaffMapContactModel.odds_text(0, 5), "–")


func test_reduced_fire_support_says_so() -> void:
	_state.pending_battles[0].conditions[0].fire_support = 0
	var own: Dictionary = _model(0)["sides"][0]
	assert_true(own["reduced"])
	assert_eq(own["support"], "Fire support none, reduced")


func test_a_national_formation_names_its_country() -> void:
	var ids := ContactBattle.formation_ids(_state.pending_battles[0])
	_state.get_formation(ids[0]).faction = &"belarus"
	assert_true(_model(0)["sides"][1]["who"].begins_with("Belarus, "))


func test_intent_text() -> void:
	var mission := BattleSetup.Mission.new()
	mission.intent_key = ContactRules.INTENT_MOVE
	mission.intent_args = [3, 4]
	assert_true(StaffMapContactModel.intent_text(mission).begins_with("Advance to hex "))
	assert_eq(StaffMapContactModel.intent_text(null), "")


func test_queue_words() -> void:
	var rows := StaffMapContactModel.queue([AT, Vector2i(5, 5), Vector2i(6, 6)])
	assert_eq(rows.map(func(r: Dictionary) -> String: return r["when"]), ["Now", "Next", "Later"])
	assert_true(rows[0]["place"].begins_with("HEX "), rows[0]["place"])
