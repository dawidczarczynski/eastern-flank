class_name WorkerJob
extends RefCounted
## One piece of pure CPU work run on the WorkerThreadPool while the main thread does something
## else (the battle loading screen overlaps its independent builds this way). `result()` waits for
## it and returns what the Callable returned; without threads (tests) the work runs at once in
## `start`. The Callable must only read data that is safe to read from a worker (the planners'
## rule: no nodes, no scene tree, no shared caches without a lock).

var _id := -1
var _result: Variant = null
var _description := ""
## Worker start / end of the work (usec ticks): a worker stage of the load timeline (TASK-275a).
var _span: Array[int] = [0, 0]


## `high_priority` false (TASK-275e): a background job the caller needs only much later; the pool
## runs such jobs on its few low-priority threads, one after another, so they leave threads free
## for the work the main thread waits for.
static func start(
	work: Callable, threaded := true, description := "Load job", high_priority := true
) -> WorkerJob:
	var job := WorkerJob.new()
	job._description = description
	if threaded:
		var span := job._span
		var run := func() -> void:
			span[0] = Time.get_ticks_usec()
			job._result = work.call()
			span[1] = Time.get_ticks_usec()
		job._id = WorkerThreadPool.add_task(
			LoadJobs.wrap(run, description), high_priority, description
		)
	else:
		job._result = LoadJobs.wrap(work, description).call()
	return job


## Whether the work has finished (result() then does not block; TASK-275e: a caller that may
## yield frames polls this instead of blocking).
func done() -> bool:
	return _id < 0 or WorkerThreadPool.is_task_completed(_id)


## Waits for the work to finish (nothing when it already has) and drops the result: for a job whose
## result is no longer wanted (a task must be joined before its owner goes away).
func wait() -> void:
	if _id >= 0:
		WorkerThreadPool.wait_for_task_completion(_id)
		_id = -1
		LoadTimeline.span(_description, _span[0], _span[1], LoadTimeline.Lane.WORKER)


## Waits for the work (the first call) and returns its result.
func result() -> Variant:
	wait()
	return _result


## wait() and forgets the result.
func discard() -> void:
	wait()
	_result = null
