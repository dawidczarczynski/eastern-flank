extends Node
## Run by tests/integration/test_hud_layout_frames.gd through tests/run_probe.gd in a process of its
## own: containers are only laid out while frames run, which the test runner does not do. Shows the
## full screens and the journal window several times at several sizes, prints one line "BAD ..." per
## fault and "DONE" at the end.

const Fixtures := preload("res://tests/fixtures.gd")
const SIZES: Array[Vector2] = [Vector2(1920, 1080), Vector2(1280, 720)]

var _state: OperationalState
var _setup: BattleSetup


func _ready() -> void:
	_run()


func _run() -> void:
	await get_tree().process_frame
	_state = Operation.build(&"suwalki_gap", 7)
	Fixtures.theatre_contact(_state)
	_setup = _state.pending_battles[0]
	for size in SIZES:
		for percent: int in [100, 150]:
			HudSize.choose(percent)
			await _screens(size, percent)
			await _journal(size, percent)
	print("DONE")
	queue_free()


func _screens(size: Vector2, percent: int) -> void:
	var result := StaffMapContacts.draw_result(_setup)
	result.winner = _setup.attacker
	result.reason = &"objective_taken"
	result.companies[0].strength_end = 0
	result.settle(_setup)
	var ids := ContactBattle.formation_ids(_setup)
	var attacker := _state.get_formation(ids[0])
	var defender := _state.get_formation(ids[1])
	var at := defender.coord
	var show_result := func(s: StaffMapBattleResult) -> void:
		s.present(StaffMapBattleResultModel.build(_state, _setup, result, [], 0))
	var begins := StaffMapContactModel.build(_state, _setup, attacker, defender, at, 0)
	var queue := StaffMapContactModel.queue([at, at] as Array[Vector2i])
	var show_begins := func(s: StaffMapBattleBegins) -> void: s.present(begins, queue, true)
	var shown := {
		StaffMapBattleResult.new(): show_result,
		StaffMapBattleBegins.new(): show_begins,
		StaffMapEndNotice.new(): _show_end,
	}
	for screen: HudScreen in shown:
		var frame := _frame(size)
		frame.add_child(screen)
		screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var first := 0.0
		for time in 3:
			(shown[screen] as Callable).call(screen)
			await _frames(3)
			_check_screen(screen, "%s %s %d %% time %d" % [screen.name, size, percent, time])
			if time == 0:
				first = screen.body.size.y
			elif absf(first - screen.body.size.y) > 1.0:
				print("BAD %s: %f high, first %f" % [screen.name, screen.body.size.y, first])
			screen.hide()
			await _frames(1)
		frame.free()


func _show_end(screen: StaffMapEndNotice) -> void:
	var ended := {"winner": 0, "reason": &"round_limit"}
	var lines: Array[String] = ["The round limit was reached.", "Turns: 30. Battles: 3."]
	screen.present_result("Victory", lines, StaffMapEndModel.table_rows(_state, ended, 0), false)


func _check_screen(screen: HudScreen, what: String) -> void:
	var wanted := screen.body.get_combined_minimum_size().y
	var scroll := screen.scroll()
	if absf(scroll.size.y - minf(wanted, screen.room())) > 1.0:
		print("BAD %s: scroll %f, words %f" % [what, scroll.size.y, wanted])
	if absf(screen.body.size.y - wanted) > 1.0:
		print("BAD %s: body %f, words %f" % [what, screen.body.size.y, wanted])
	if wanted > 900.0 * HudSize.factor():
		print("BAD %s: words %f high" % [what, wanted])
	if screen.footer.position.y + screen.footer.size.y > screen.size.y:
		print("BAD %s: the buttons leave the window" % what)
	if screen.footer.position.y < scroll.position.y + scroll.size.y:
		print("BAD %s: the buttons cover the words" % what)


func _journal(size: Vector2, percent: int) -> void:
	_state.journal.entries.clear()
	for i in 60:
		var entry := OperationalJournal.Entry.new()
		entry.turn = 1
		entry.category = &"move"
		entry.kind = &"order_completed"
		entry.coord = _state.formations[0].coord
		entry.has_coord = true
		_state.journal.entries.append(entry)
	var frame := _frame(size)
	var window := StaffMapJournalWindow.new()
	frame.add_child(window)
	window.hide()
	for time in 2:
		window.show_journal(_state, 0)
		window.show()
		window.dock(size.x)
		await _frames(3)
		_check_window(window, size, "journal %s %d %% time %d" % [size, percent, time])
		window.chip(&"battle").text = "Battles, with words that need another row"
		await _frames(3)
		_check_window(window, size, "journal wrapped %s %d %% time %d" % [size, percent, time])
		window.close()
	frame.free()


func _check_window(window: StaffMapJournalWindow, size: Vector2, what: String) -> void:
	var end := window.position.y + window.size.y
	if end > size.y - HudSize.px(HudRibbon.HEIGHT):
		print("BAD %s: ends at %f, over the ribbon" % [what, end])
	if window.scroll().size.y < 100.0:
		print("BAD %s: no lines" % what)


func _frame(size: Vector2) -> Control:
	var frame := Control.new()
	add_child(frame)
	frame.size = size
	return frame


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
