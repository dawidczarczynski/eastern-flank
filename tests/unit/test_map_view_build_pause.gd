extends TestCase
## MapView.build yields a frame after each stage when given a pause signal (TASK-277: the loading
## screen keeps drawing instead of freezing for the whole map build); without one it never
## suspends, and its _process does nothing while a build is suspended.

signal step

const Fixtures := preload("res://tests/fixtures.gd")


func test_without_a_pause_signal_the_build_returns_built() -> void:
	var view := MapView.new()
	view._ready()
	view.build(Fixtures.plains_grid(2))
	assert_false(view.is_building(), "a build without build_pause never suspends")
	assert_true(view.terrain() != null)
	view.free()


func test_short_stages_skip_the_pause() -> void:
	var view := MapView.new()
	view._ready()
	view.build_pause = step
	view.build_pause_usec = 3_600_000_000  # no stage of a small map takes an hour
	view.build(Fixtures.plains_grid(2))
	assert_false(view.is_building(), "no pause is due, so the build never suspends")
	view.free()


func test_with_a_pause_signal_the_build_suspends_after_each_stage_until_it_is_done() -> void:
	var view := MapView.new()
	view._ready()
	view.build_pause = step
	view.build_pause_usec = 0  # the test map's stages are short: pause after every one
	view.threads = false  # no worker joins: one pause per stage
	view.build(Fixtures.plains_grid(2))
	assert_true(view.is_building(), "the build waits for the pause signal after its first stage")
	view._process(0.016)  # a frame in between must not touch the half-built map
	var pauses := 0
	while view.is_building() and pauses < 100:
		step.emit()
		pauses += 1
	assert_false(view.is_building(), "the build finishes once every pause has passed")
	assert_true(pauses >= 15, "a pause after every stage (got %d)" % pauses)
	assert_true(view.terrain() != null)
	view.free()


## TASK-275e: with the workers on, the build also yields while it waits for them, but never sooner
## than build_pause_usec after the last frame: every resumed run (one emit) lasts that long.
func test_pauses_while_waiting_for_workers_stay_apart() -> void:
	var view := MapView.new()
	view._ready()
	view.build_pause = step
	view.build_pause_usec = 30_000
	view.build(Fixtures.plains_grid(2))
	var runs: Array[int] = []
	while view.is_building() and runs.size() < 1000:
		var started := Time.get_ticks_usec()
		step.emit()
		if view.is_building():
			runs.append(Time.get_ticks_usec() - started)
	assert_false(view.is_building(), "the build finished")
	for run in runs:
		assert_true(run >= 30_000, "a frame came %d us after the last one" % run)
	view.free()
