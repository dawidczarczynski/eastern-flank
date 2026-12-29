extends TestCase
## CampaignSummary (TASK-346c): what the main menu shows of a save, written beside it.

const OPERATION := &"suwalki_gap"
const DIR := "user://test_campaign_summary"

static var _simulation: OperationalSimulation

var _path := CampaignSaver.path_for("slot", DIR)


func before_all() -> void:
	_simulation = OperationalSimulation.new(Operation.build(OPERATION, 1))
	Session.start_campaign(_simulation, OPERATION, 1)
	for i in 4:
		assert_true(_simulation.execute(EndOperationalTurnCommand.new()))


func after_all() -> void:
	Session.abandon()
	_simulation = null
	for path in [_path, CampaignSummary.path_for(_path)]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR))


func test_the_summary_comes_back_as_written() -> void:
	var state := _simulation.state
	var summary := CampaignSummary.of(state, 1)
	assert_eq(CampaignSaver.save(Session.record(1), _path, summary), OK)
	assert_eq(CampaignSaver.latest(DIR), _path, "the summary is not taken for a save")
	var read := CampaignSummary.read(_path)
	assert_true(read.complete)
	assert_eq(read.operation_id, OPERATION)
	assert_eq(read.side, 1)
	assert_eq(read.turn, state.turn)
	assert_eq(read.formations, summary.formations)
	assert_eq(read.formations.size(), state.formations.size())
	assert_eq(read.units, summary.units)
	assert_true(read.own_formations() > 0 and read.own_units() > read.own_formations())
	assert_true(read.saved_at > 0)


func test_a_save_without_a_summary_still_gives_turn_and_side() -> void:
	var state := _simulation.state
	CampaignSaver.save(Session.record(1), _path, CampaignSummary.of(state, 1))
	assert_eq(CampaignSaver.save(Session.record(0), _path), OK)
	assert_false(FileAccess.file_exists(CampaignSummary.path_for(_path)), "the old one is gone")
	var read := CampaignSummary.read(_path)
	assert_false(read.complete)
	assert_eq(read.turn, state.turn)
	assert_eq(read.side, 0)
	assert_true(read.formations.is_empty())


func test_damaged_files_give_null() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	for path in [_path, CampaignSummary.path_for(_path)]:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string("{broken")
		file.close()
	assert_eq(CampaignSummary.read(_path), null)


func test_the_continue_page_shows_the_save() -> void:
	TranslationServer.set_locale("en")
	var summary := CampaignSummary.of(_simulation.state, 0)
	summary.saved_at = 1000000000
	var backdrop := MenuBackdrop.new()
	backdrop.size = Vector2(1920, 1080)
	var page := MenuContinuePage.new(backdrop)
	page.show_save(summary)
	assert_eq(page.overlay.symbols().size(), summary.formations.size())
	assert_eq(page.ribbon.slots().size(), summary.units.size())
	assert_true(page._state.text.contains("Turn %d of 30" % summary.turn), page._state.text)
	assert_true(page._state.text.contains("You lead NATO."), page._state.text)
	assert_true(page._saved.text.contains("September"), page._saved.text)
	page.free()
	backdrop.free()
