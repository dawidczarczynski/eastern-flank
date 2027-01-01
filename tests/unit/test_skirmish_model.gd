extends TestCase
## The choices of the Skirmish page (TASK-345d part B): lists, fallbacks, reasons, the settings
## file and the run handed to the battle. Settings and brigades live in temp places only.

const SETTINGS := "user://test_skirmish_model.cfg"
const BRIGADES := "user://test_skirmish_model_brigades"

var _previous_locale: String


func before_each() -> void:
	_previous_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_clear()


func after_each() -> void:
	_clear()
	TranslationServer.set_locale(_previous_locale)
	BattleOptions.take_pending_setup()
	BattleOptions.take_skirmish()
	BattleOptions.take_deployment_request()


func _clear() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	for saved in BrigadeStore.list_all(BRIGADES):
		BrigadeStore.delete(saved["path"])


func _model() -> SkirmishModel:
	return SkirmishModel.new(SETTINGS, BRIGADES)


func _save_brigade(ready_id: StringName, brigade_name: String) -> String:
	var brigade := ReadyBrigades.shipped().find(ready_id).brigade()
	var saved := BrigadeStore.save(BrigadeTemplate.create(brigade_name, brigade), BRIGADES)
	return saved["path"]


func _assert_defaults(model: SkirmishModel) -> void:
	assert_eq(model.side, &"poland")
	assert_eq(model.place, &"szurpily")
	assert_eq(model.mission, &"defend")
	assert_eq(model.limit, 350)
	assert_eq(model.enemy, SkirmishModel.ANY)
	assert_eq(model.own_entry()["name"], "Balanced")
	assert_eq(model.reason(), "")


func test_without_a_file_the_defaults_are_chosen() -> void:
	_assert_defaults(_model())


func test_unknown_values_fall_back_to_the_defaults() -> void:
	var stored := {
		"side": "narnia",
		"place": "moon",
		"mission": "flee",
		"limit": 500,
		"enemy": "nobody",
		"own": "",
		"own_path": "user://nowhere.json",
		"own_name": "Gone",
	}
	GameSettings.save_skirmish(stored, SETTINGS)
	_assert_defaults(_model())


func test_the_choices_survive_a_round_trip() -> void:
	var path := _save_brigade(&"ru_wave", "My wave")
	var model := _model()
	model.choose_side(&"russia")
	model.choose_place(&"kuznica")
	model.choose_mission(&"meet")
	model.choose_limit(250)
	model.choose_enemy(&"pl_balanced_250")
	assert_true(model.choose_saved(path))
	var next := _model()
	assert_eq(next.side, &"russia")
	assert_eq(next.place, &"kuznica")
	assert_eq(next.mission, &"meet")
	assert_eq(next.limit, 250)
	assert_eq(next.enemy, &"pl_balanced_250")
	assert_eq(next.own_entry()["name"], "My wave")


func test_a_saved_brigade_is_known_by_file_and_name() -> void:
	var path := _save_brigade(&"pl_steel_wall", "First")
	var model := _model()
	assert_true(model.choose_saved(path))
	BrigadeStore.delete(path)
	assert_eq(_save_brigade(&"pl_long_reach", "Second"), path, "the file number is used again")
	assert_eq(_model().own_entry()["name"], "Balanced", "another brigade in that file")


func test_the_enemy_list_follows_side_and_limit() -> void:
	var model := _model()
	var at_350 := model.enemy_choices().map(func(e: Dictionary) -> StringName: return e["ready"])
	assert_true(&"ru_balanced" in at_350 and not &"ru_balanced_250" in at_350)
	model.choose_enemy(&"ru_wave")
	model.choose_mission(&"attack")
	assert_eq(model.enemy, &"ru_wave", "kept while it is listed")
	model.choose_limit(250)
	assert_eq(model.enemy, SkirmishModel.ANY)
	model.choose_enemy(&"ru_wave_250")
	model.choose_side(&"russia")
	assert_eq(model.enemy, SkirmishModel.ANY)
	for entry in model.enemy_choices():
		assert_eq((entry["brigade"] as Brigade).faction, &"poland")


func test_a_saved_brigade_of_the_other_side_can_be_the_enemy() -> void:
	var path := _save_brigade(&"ru_wave", "My foe")
	_save_brigade(&"pl_balanced", "Mine")
	var model := _model()
	var names := model.enemy_choices().map(func(e: Dictionary) -> String: return e["name"])
	assert_true("My foe" in names and not "Mine" in names)
	assert_true(model.choose_saved(path, true))
	assert_eq(model.own_entry()["name"], "Balanced", "the own brigade stays")
	var next := _model()
	assert_eq(next.enemy_entry()["name"], "My foe", "remembered")
	var run := next.build_run(5)
	assert_eq(run.enemy_name, "My foe")
	assert_eq(run.enemy.faction, &"russia")
	assert_true(run.setup() != null)
	next.choose_enemy(SkirmishModel.ANY)
	assert_true(next.enemy_entry().is_empty())


func test_a_saved_enemy_over_the_limit_cannot_fight() -> void:
	var model := _model()
	model.choose_saved(_save_brigade(&"ru_balanced", "Heavy foe"), true)
	assert_eq(model.enemy_reason(), "")
	model.choose_limit(250)
	assert_eq(model.enemy_entry()["name"], "Heavy foe", "it stays chosen")
	assert_true(model.enemy_reason().ends_with("over the limit"))
	assert_eq(model.reason(), "", "the own one may fight")
	assert_true(model.build_run(1) == null)


func test_a_deleted_or_wrong_side_enemy_falls_back_to_any() -> void:
	var path := _save_brigade(&"ru_wave", "Gone")
	var model := _model()
	model.choose_saved(path, true)
	BrigadeStore.delete(path)
	assert_true(_model().enemy_entry().is_empty())
	path = _save_brigade(&"ru_wave", "Foe")
	model.choose_saved(path, true)
	model.choose_side(&"russia")
	assert_true(model.enemy_entry().is_empty())
	assert_eq(model.enemy_path, "")


func test_a_ready_made_brigade_keeps_its_name_across_limits_and_not_across_sides() -> void:
	var model := _model()
	model.choose_own(0)
	assert_eq(model.own_entry()["name"], "Steel Wall")
	model.choose_limit(250)
	assert_eq(model.own_ready, &"pl_steel_wall_250")
	model.choose_side(&"russia")
	assert_eq(model.own_ready, &"ru_balanced_250")


func test_a_brigade_over_the_limit_cannot_fight_and_says_why() -> void:
	var model := _model()
	model.choose_saved(_save_brigade(&"pl_balanced", "Heavy"))
	model.choose_limit(250)
	assert_eq(model.own_entry()["name"], "Heavy", "a saved brigade stays chosen")
	var brigade: Brigade = model.own_entry()["brigade"]
	var over := brigade.points() - 250
	assert_eq(model.reason(), "%d points over the limit" % over)
	assert_true(model.build_run(1) == null)


func test_every_reason_has_its_words() -> void:
	var rules := BrigadeRules.shipped()
	var empty := Brigade.create(&"poland")
	assert_eq(SkirmishModel.reason_of(empty, 350, rules), "The brigade is empty")
	var unknown := Brigade.create(&"poland")
	unknown.rows[0][0] = &"no_such_unit"
	assert_eq(
		SkirmishModel.reason_of(unknown, 350, rules),
		"This brigade has units that no longer exist or do not fit"
	)
	var tight := rules.duplicate() as BrigadeRules
	tight.unit_limit = 1
	var big := ReadyBrigades.shipped().find(&"pl_balanced").brigade()
	assert_eq(SkirmishModel.reason_of(big, 350, tight), "More than 1 units")


func test_a_run_carries_the_choices_into_the_battle_and_again() -> void:
	var model := _model()
	model.choose_mission(&"defend")
	var run := model.build_run(7)
	assert_eq(run.player(), 1, "the enemy attacks")
	assert_true(run.queue())
	assert_true(BattleOptions.take_deployment_request())
	assert_eq(BattleOptions.take_skirmish(), run)
	var setup := BattleOptions.take_pending_setup()
	assert_eq(setup.seed, 7)
	assert_eq(setup.missions[1].formation_name, "Poland: Balanced")
	assert_true(setup.missions[0].formation_name.begins_with("Russia: "))
	var again := run.again()
	assert_eq(again.seed_value, Skirmish.next_seed(7))
	assert_eq(again.enemy, run.enemy)
	assert_eq(model.build_run(7).enemy_name, run.enemy_name, "the draw follows the seed")


func test_the_briefing_names_both_goals() -> void:
	var model := _model()
	var texts := {
		&"attack": ["BRIEF_TAKE_BOTH", "Take both goals.", "Take both goals"],
		&"defend":
		[
			"Hold Goal 1 and Goal 2 until the end of turn %d",
			"Hold both goals until turn 12 ends.",
			"Hold both goals",
		],
		&"meet":
		[
			"Hold more goals than the enemy when turn %d ends.",
			"Hold more goals than the enemy when turn 12 ends.",
			"Hold more goals",
		],
	}
	for mission: StringName in texts:
		model.choose_mission(mission)
		var run := model.build_run(3)
		var setup := run.setup()
		var player := run.player()
		var line := tr(texts[mission][0])
		if "%d" in line:
			line = line % 12
		assert_true(line in BattleBriefing.mission_lines(setup, player), "%s: %s" % [mission, line])
		var state := Scenario.from_setup(setup)
		var task := BattleBriefing.loading_task(setup, state, player)
		assert_true(task.ends_with(texts[mission][1]), task)
		assert_true(texts[mission][2] in BattleBriefing.reminder(setup, player), mission)


func test_a_skirmish_is_not_recorded() -> void:
	var run := _model().build_run(3)
	var battle := BattleController.new()
	battle.setup = run.setup()
	battle.skirmish = run
	battle._save_match()  # without a simulation: it must return before reading one
	battle.free()


func test_the_result_screen_offers_the_skirmish_ways_on() -> void:
	var screen := BattleResultScreen.new(false)
	assert_false(screen.report.visible, "no Report to staff")
	assert_true(screen.fight_again.visible and screen.change_setup.visible)
	assert_true(screen.main_menu.visible)
	screen.free()


func test_a_limit_decided_by_goals_says_so() -> void:
	var model := _model()
	model.choose_mission(&"meet")
	var state := Scenario.from_setup(model.build_run(3).setup())
	state.turn = 12
	state.winner = 0
	state.end_reason = BattleRules.REASON_TURN_LIMIT
	var losses := BattleLosses.follow(GameSimulation.new(state))
	var won := BattleSummaryModel.build(state, losses, 0)
	assert_eq(won["reason"], "Time ran out on turn 12 and you held more goals.")
	var lost := BattleSummaryModel.build(state, losses, 1)
	assert_eq(lost["reason"], "Time ran out on turn 12 and the enemy held more goals.")
