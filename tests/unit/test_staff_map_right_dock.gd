extends TestCase
## The right-hand dock model (TASK-174a): open / close and the inset. Only the journal is left in it
## (TASK-346h).


func test_open_shows_the_journal() -> void:
	var dock := StaffMapRightDock.new()
	assert_false(dock.is_open())
	dock.open(StaffMapRightDock.Tab.JOURNAL)
	assert_true(dock.is_open())
	assert_true(dock.is_tab_open(StaffMapRightDock.Tab.JOURNAL))


func test_close_closes_and_reports_whether_it_was_open() -> void:
	var dock := StaffMapRightDock.new()
	assert_false(dock.close())
	dock.open(StaffMapRightDock.Tab.JOURNAL)
	assert_true(dock.close())
	assert_false(dock.is_open())
	assert_false(dock.is_tab_open(StaffMapRightDock.Tab.JOURNAL))


func test_inset_is_420_open_and_0_closed() -> void:
	var dock := StaffMapRightDock.new()
	assert_eq(dock.inset(), 0.0)
	dock.open(StaffMapRightDock.Tab.JOURNAL)
	assert_eq(dock.inset(), 420.0)
	dock.close()
	assert_eq(dock.inset(), 0.0)
