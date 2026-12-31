extends TestCase
## Politics overview (TASK-119b): the pure model (ladder table, footer, countries as seen by a
## viewer) and the window with the levels. The event log is the journal (test_operational_journal).

const Decisions := preload("res://tests/unit/test_political_decisions.gd")


func _state() -> OperationalState:
	return Decisions._setup()


func _country(rows: Array[Dictionary], id: StringName) -> Dictionary:
	for row in rows:
		if row["id"] == id:
			return row
	return {}


func test_ladder_has_one_row_per_level_and_one_current() -> void:
	var state := _state()
	var rows := StaffMapOverviewModel.ladder_rows(state)
	assert_eq(rows.size(), state.ladder.levels.size())
	var current := rows.filter(func(r: Dictionary) -> bool: return r["current"])
	assert_eq(current.size(), 1)
	assert_eq(current[0]["level"], state.escalation_level)
	assert_eq(
		String(rows[rows.size() - 1]["roe"]), String(TranslationServer.translate("ESC_ROE_NONE"))
	)
	assert_true(rows[rows.size() - 1]["nuclear"])
	assert_eq(rows[state.ladder.sanctuary_open_level]["event"], tr("ESC_MARK_SANCTUARY"))
	assert_eq(rows[state.ladder.allies_join_level]["event"], tr("ESC_MARK_ALLIES"))


func test_footer_counts_per_side_with_net_floor() -> void:
	var state := _state()
	state.escalation_caused = [3, 0]
	state.escalation_deescalated = [1, 2]
	var rows := StaffMapOverviewModel.footer(state)
	assert_eq(rows[0]["net"], 2)
	assert_eq(rows[1]["net"], 0)
	assert_eq(rows[0]["caused"], 3)


func test_countries_seen_from_both_sides() -> void:
	var state := _state()
	CountryRules.set_stance(state, &"lithuania", CountryState.ALIGNED, 0, &"debug", -1)
	var nato := _country(StaffMapOverviewModel.country_rows(state, 0), &"lithuania")
	var russia := _country(StaffMapOverviewModel.country_rows(state, 1), &"lithuania")
	assert_eq(nato["stance"], &"allied")
	assert_true(nato["open"])
	assert_eq(russia["stance"], &"hostile")
	assert_false(russia["open"])
	assert_eq(StaffMapOverviewModel.country_rows(state, 0).size(), state.countries.size())


func test_belligerent_is_own_or_enemy() -> void:
	var state := _state()
	CountryRules.set_stance(state, &"lithuania", CountryState.BELLIGERENT, 0, &"debug", -1)
	assert_eq(
		_country(StaffMapOverviewModel.country_rows(state, 0), &"lithuania")["stance"], &"own"
	)
	var seen := _country(StaffMapOverviewModel.country_rows(state, 1), &"lithuania")
	assert_eq(seen["stance"], &"enemy")


func test_building_the_model_does_not_change_the_state() -> void:
	var state := _state()
	OperationalSimulation.new(state).execute(EscalateCommand.new())
	var before := state.snapshot()
	for viewer in 2:
		StaffMapOverviewModel.country_rows(state, viewer)
		StaffMapCountryStates.build(state, viewer)
	StaffMapOverviewModel.ladder_rows(state)
	StaffMapOverviewModel.footer(state)
	assert_eq(state.snapshot(), before)


func test_level_six_and_zero_build() -> void:
	var state := _state()
	for level in [0, state.ladder.top()]:
		state.escalation_level = level
		var rows := StaffMapOverviewModel.ladder_rows(state)
		assert_true(rows[level]["current"])


func test_the_levels_window_counts_the_steps_and_tells_only_the_own_army() -> void:
	var state := Operation.build(&"suwalki_gap", 7)
	state.escalation_caused = [3, 0]
	state.escalation_deescalated = [1, 2]
	var window := StaffMapLevelsWindow.new()
	for side in 2:  # other numbers for each side
		state.fielded_strength[side] = CollapseRules.present_strength(state, side) * (side + 2)
	for viewer in 2:
		window.show_state(state, viewer)
		var texts := window.texts()
		assert_true(texts.has("Levels raised: 3, taken back: 1"), str(texts))
		var own := StaffMapEscalation.collapse_strip(state, viewer)
		var armies := texts.filter(func(t: String) -> bool: return t.contains("strength"))
		assert_eq(armies, [own["text"], own["limits"]], "nothing about the enemy's army")
	window.free()
