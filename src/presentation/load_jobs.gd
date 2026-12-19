class_name LoadJobs
extends RefCounted
## What every thread runs right now during a load (TASK-276, the terrain viewer's live load log):
## Godot's WorkerThreadPool does not say what its threads do, so our own job sites report into
## this registry – `begin` / `end` around a job on the thread that runs it, `submit` when jobs are
## queued on the pool. The panel reads `rows()` / `queued()` / `running()` from the main thread.
## `active` is the registry being fed; it is null (the default: the game, the load-time tools) and
## then the job sites do nothing – no lock, no string formatting: they read `active` once and skip.
## A site keeps the registry it read when it queued its job, so `stop()` mid-load is safe.

## The registry being fed (null: off).
static var active: LoadJobs = null

var _mutex := Mutex.new()
var _clock: Callable
var _main_thread := -1
## Thread id -> {stack: Array[[description, start usec]], done: jobs finished, busy: usec of the
## finished outermost jobs, order: first seen}.
var _threads: Dictionary = {}
var _queued := 0
var _running := 0


## `clock` () -> int: microsecond ticks (default Time.get_ticks_usec); `main_thread`: the id shown
## as "main" (default OS.get_main_thread_id()).
func _init(clock := Callable(), main_thread := -1) -> void:
	_clock = clock if clock.is_valid() else Time.get_ticks_usec
	_main_thread = main_thread if main_thread >= 0 else OS.get_main_thread_id()


## A new registry that becomes `active`.
static func start() -> LoadJobs:
	active = LoadJobs.new()
	return active


## Turns the registry off (when `jobs` is the active one, or always without it).
static func stop(jobs: LoadJobs = null) -> void:
	if jobs == null or active == jobs:
		active = null


## `work` reported as one job named `description` (and counted as queued now) while a registry is
## active; `work` itself when none is (nothing else happens). For WorkerThreadPool.add_task.
## A GDScript error inside `work` skips end(): that job then shows as running for the rest of the
## load (devtools view only, accepted).
static func wrap(work: Callable, description: String) -> Callable:
	var jobs := active
	if jobs == null:
		return work
	jobs.submit(1)
	return func() -> Variant:
		jobs.begin(description)
		var result: Variant = work.call()
		jobs.end()
		return result


## `work(index)` reported as `count` jobs "<description> <index>/<count>" while a registry is
## active; `work` itself when none is. For WorkerThreadPool.add_group_task.
static func wrap_group(work: Callable, count: int, description: String) -> Callable:
	var jobs := active
	if jobs == null:
		return work
	jobs.submit(count)
	return func(index: int) -> void:
		jobs.begin("%s %d/%d" % [description, index + 1, count])
		work.call(index)
		jobs.end()


## `count` jobs were queued on the pool (they become running at their `begin`).
func submit(count := 1) -> void:
	_mutex.lock()
	_queued += count
	_mutex.unlock()


## The calling thread (or `thread`) starts a job; a job begun inside another one (a pool thread
## that runs a group task while it waits) is shown until it ends, then the outer one again.
## A begin without a matching submit is not taken from the queued count below 0.
func begin(description: String, thread := -1) -> void:
	var id := thread if thread >= 0 else OS.get_thread_caller_id()
	var now := _now()
	_mutex.lock()
	if not _threads.has(id):
		_threads[id] = {"stack": [], "done": 0, "busy": 0, "order": _threads.size()}
	(_threads[id]["stack"] as Array).append([description, now])
	_queued = maxi(0, _queued - 1)
	_running += 1
	_mutex.unlock()


## The calling thread's (or `thread`'s) innermost job ended; nothing when it runs none.
func end(thread := -1) -> void:
	var id := thread if thread >= 0 else OS.get_thread_caller_id()
	var now := _now()
	_mutex.lock()
	var row: Dictionary = _threads.get(id, {})
	var stack: Array = row.get("stack", [])
	if not stack.is_empty():
		var job: Array = stack.pop_back()
		row["done"] += 1
		if stack.is_empty():
			row["busy"] += now - int(job[1])
		_running = maxi(0, _running - 1)
	_mutex.unlock()


## One row per thread that ran a job, the main thread first, then the workers in the order they
## were first seen: {thread, label ("main" / "worker N"), job ("" = idle), elapsed_ms (of the
## running job), done (jobs finished), busy_ms (time in finished jobs, outermost only)}.
func rows() -> Array[Dictionary]:
	var now := _now()
	var out: Array[Dictionary] = []
	_mutex.lock()
	var ids := _threads.keys()
	ids.sort_custom(
		func(a: int, b: int) -> bool:
			if (a == _main_thread) != (b == _main_thread):
				return a == _main_thread
			return int(_threads[a]["order"]) < int(_threads[b]["order"])
	)
	var worker := 0
	for id: int in ids:
		var row: Dictionary = _threads[id]
		var stack: Array = row["stack"]
		var label := "main"
		if id != _main_thread:
			worker += 1
			label = "worker %d" % worker
		var job := ""
		var elapsed := 0.0
		if not stack.is_empty():
			var top: Array = stack.back()
			job = top[0]
			elapsed = (now - int(top[1])) / 1000.0
		(
			out
			. append(
				{
					"thread": id,
					"label": label,
					"job": job,
					"elapsed_ms": elapsed,
					"done": row["done"],
					"busy_ms": row["busy"] / 1000.0,
				}
			)
		)
	_mutex.unlock()
	return out


## Jobs queued on the pool and not yet begun.
func queued() -> int:
	_mutex.lock()
	var count := _queued
	_mutex.unlock()
	return count


## Jobs begun and not yet ended (nested ones counted).
func running() -> int:
	_mutex.lock()
	var count := _running
	_mutex.unlock()
	return count


func _now() -> int:
	return int(_clock.call())
