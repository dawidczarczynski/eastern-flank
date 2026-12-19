extends TestCase
## LoadJobs (TASK-276): the per-thread job registry of the terrain viewer's load log, fed from fake
## threads on a fake clock; off by default, and then the job sites wrap nothing.

const MAIN := 1
const A := 101
const B := 202

var _now := 0


func _clock() -> int:
	return _now


func _jobs() -> LoadJobs:
	_now = 5000000
	return LoadJobs.new(_clock, MAIN)


func after_each() -> void:
	LoadJobs.stop()


func test_two_threads_show_their_running_jobs() -> void:
	var jobs := _jobs()
	jobs.submit(3)
	jobs.begin("plan terrain 1,2", A)
	_now += 4000
	jobs.begin("Drape 2/8", B)
	_now += 1000
	var rows := jobs.rows()
	assert_eq(rows.size(), 2)
	assert_eq(rows[0]["label"], "worker 1")
	assert_eq(rows[0]["job"], "plan terrain 1,2")
	assert_eq(rows[0]["elapsed_ms"], 5.0)
	assert_eq(rows[1]["label"], "worker 2")
	assert_eq(rows[1]["job"], "Drape 2/8")
	assert_eq(rows[1]["elapsed_ms"], 1.0)
	assert_eq(jobs.queued(), 1)
	assert_eq(jobs.running(), 2)


func test_ending_a_job_makes_the_row_idle() -> void:
	var jobs := _jobs()
	jobs.begin("plan buildings 3,4", A)
	jobs.begin("plan roads 0,0", B)
	_now += 2000
	jobs.end(A)
	var rows := jobs.rows()
	assert_eq(rows[0]["job"], "")
	assert_eq(rows[0]["done"], 1)
	assert_eq(rows[0]["busy_ms"], 2.0)
	assert_eq(rows[1]["job"], "plan roads 0,0")
	assert_eq(jobs.running(), 1)


func test_a_nested_job_shows_until_it_ends() -> void:
	var jobs := _jobs()
	jobs.begin("outer", A)
	jobs.begin("inner", A)
	assert_eq(jobs.rows()[0]["job"], "inner")
	jobs.end(A)
	assert_eq(jobs.rows()[0]["job"], "outer")
	jobs.end(A)
	assert_eq(jobs.rows()[0]["job"], "")
	jobs.end(A)  # nothing running: ignored
	assert_eq(jobs.running(), 0)


func test_the_main_thread_comes_first() -> void:
	var jobs := _jobs()
	jobs.begin("worker job", A)
	jobs.begin("main job", MAIN)
	var rows := jobs.rows()
	assert_eq(rows[0]["label"], "main")
	assert_eq(rows[1]["label"], "worker 1")


func test_off_by_default_the_wrappers_return_the_work_itself() -> void:
	assert_eq(LoadJobs.active, null)
	var work := func() -> int: return 7
	assert_eq(LoadJobs.wrap(work, "job"), work)
	var group := func(_i: int) -> void: pass
	assert_eq(LoadJobs.wrap_group(group, 4, "blocks"), group)


func test_when_active_the_wrappers_report_the_jobs() -> void:
	var jobs := LoadJobs.start()
	var wrapped := LoadJobs.wrap(func() -> int: return 7, "job")
	assert_eq(jobs.queued(), 1)
	assert_eq(wrapped.call(), 7)
	var group := LoadJobs.wrap_group(func(_i: int) -> void: pass, 2, "blocks")
	group.call(0)
	group.call(1)
	var rows := jobs.rows()
	assert_eq(rows.size(), 1)
	assert_eq(rows[0]["label"], "main")
	assert_eq(rows[0]["done"], 3)
	assert_eq(jobs.queued(), 0)
	assert_eq(jobs.running(), 0)


func test_worker_job_and_blocks_report_on_their_threads() -> void:
	var jobs := LoadJobs.start()
	var job := WorkerJob.start(func() -> int: return 3, true, "Load job")
	assert_eq(job.result(), 3)
	var sums := WorkerBlocks.run(4, func(b: int) -> int: return b * 2, true, "Blocks")
	assert_eq(sums, [0, 2, 4, 6])
	var done := 0
	for row in jobs.rows():
		done += int(row["done"])
		assert_eq(row["job"], "")
	assert_eq(done, 5)
	assert_eq(jobs.running(), 0)


func test_stop_only_turns_off_its_own_registry() -> void:
	var first := LoadJobs.start()
	var second := LoadJobs.start()
	LoadJobs.stop(first)
	assert_eq(LoadJobs.active, second)
	LoadJobs.stop(second)
	assert_eq(LoadJobs.active, null)
