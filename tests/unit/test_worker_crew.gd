extends TestCase
## TASK-303: the WorkerCrew hands the parts of a build out one by one to pool helpers and to the
## thread that waits, so a busy pool delays nothing and every part runs exactly once.


## Fills every thread of the pool with jobs that wait for `gate`; returns their task ids.
func _block_pool(gate: Semaphore) -> PackedInt64Array:
	var ids := PackedInt64Array()
	for k in OS.get_processor_count() + 4:
		ids.append(WorkerThreadPool.add_task(func() -> void: gate.wait(), true, "Blocker"))
	return ids


func _release_pool(gate: Semaphore, ids: PackedInt64Array) -> void:
	for id in ids:
		gate.post()
	for id in ids:
		WorkerThreadPool.wait_for_task_completion(id)


func test_every_part_runs_once() -> void:
	var hits := PackedInt32Array()
	hits.resize(200)
	var shared: Array = [hits]
	var mutex := Mutex.new()
	var work := func(k: int) -> void:
		mutex.lock()
		shared[0][k] += 1
		mutex.unlock()
	WorkerCrew.spread(work, 200, "Parts")
	WorkerCrew.new("Parts").run(work, 200)
	var want := PackedInt32Array()
	want.resize(200)
	want.fill(2)
	assert_eq(shared[0], want)
	WorkerCrew.spread(work, 0, "Nothing")


func test_a_full_pool_does_not_hold_the_waiting_thread() -> void:
	var gate := Semaphore.new()
	var ids := _block_pool(gate)
	var made: Array[int] = [0]
	var batch := WorkerCrew.start(func(_k: int) -> void: made[0] += 1, 5, "Parts")
	assert_false(batch.done())
	assert_true(batch.help_one(), "this thread takes a part")
	batch.finish()
	assert_eq(made[0], 5, "all parts made here while every worker is busy")
	assert_true(batch.done())
	assert_false(batch.help_one(), "none left")
	batch.finish()  # a second join returns at once
	_release_pool(gate, ids)


## A helper that gets its thread after the owner joined and dropped the batch still finds it (and
## nothing left to do): the pool task holds the batch.
func test_a_late_helper_outlives_the_owner_of_its_batch() -> void:
	var gate := Semaphore.new()
	var ids := _block_pool(gate)
	var batch := WorkerCrew.start(func(_k: int) -> void: pass, 3, "Parts")
	batch.finish()
	var watch: WeakRef = weakref(batch)
	batch = null
	assert_true(watch.get_ref() != null, "held by the helpers still queued")
	_release_pool(gate, ids)
	var tries := 0
	while watch.get_ref() != null and tries < 2000:
		WorkerCrew.reap()
		OS.delay_usec(500)
		tries += 1
	assert_eq(watch.get_ref(), null, "freed once they had their turn")
	assert_eq(WorkerCrew._helpers.size(), 0, "and joined")


func test_join_all_leaves_no_helper_behind() -> void:
	for n in 10:
		WorkerCrew.spread(func(_k: int) -> void: OS.delay_usec(20), 20, "Parts")
	WorkerCrew.join_all()
	assert_eq(WorkerCrew._helpers.size(), 0)
	WorkerCrew.join_all()  # nothing left: returns at once
