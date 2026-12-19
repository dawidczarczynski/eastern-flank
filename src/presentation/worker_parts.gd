class_name WorkerParts
extends RefCounted
## `count` independent pieces of pure CPU work started on the WorkerThreadPool without waiting
## (TASK-275e: the map build overlaps them with its main-thread stages); `results()` joins them
## and returns their results in part order. Each part is a task of its own, not a group task: a
## group completes only when every thread it asked for ran, so one long job elsewhere on the pool
## would hold it, while single tasks are done by whichever threads are free. Without `threads`
## the parts run at once in `start`, one after the other: the same results either way. `work(n)`
## must only read data that is safe to read from several threads (the planners' rule).
## `finish(results)`, when given, runs once on the thread that completes the last part (the
## results in part order, so it does not depend on which one that is); `final()` returns it.

## Test hook: when not 0, unthreaded parts run in an order shuffled by this seed (as if the
## workers had finished them in any order); the results stay in part order.
static var shuffle_seed := 0

var _ids := PackedInt64Array()
var _results: Array = []
var _description := ""
## [start, end] usec ticks of every part (a worker stage of the load timeline).
var _spans: Array = []
var _joined := false
var _final: Variant = null


static func start(
	count: int, work: Callable, threads := true, description := "Parts", finish := Callable()
) -> WorkerParts:
	var parts := WorkerParts.new()
	parts._description = description
	parts._results.resize(count)
	parts._spans.resize(count)
	var results := parts._results
	var spans := parts._spans
	var left: Array[int] = [count]
	var mutex := Mutex.new()
	var one := func(n: int) -> void:
		var started := Time.get_ticks_usec()
		results[n] = work.call(n)
		mutex.lock()
		left[0] -= 1
		var last := left[0] == 0
		mutex.unlock()
		if last and finish.is_valid():
			parts._final = finish.call(results)
		spans[n] = [started, Time.get_ticks_usec()]
	if threads and count > 0:
		for n in count:
			var run := one.bind(n)
			parts._ids.append(
				WorkerThreadPool.add_task(LoadJobs.wrap(run, description), true, description)
			)
	else:
		var order := range(count)
		if shuffle_seed != 0:
			var rng := RandomNumberGenerator.new()
			rng.seed = shuffle_seed
			for i in range(count - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var swap: int = order[i]
				order[i] = order[j]
				order[j] = swap
		for n: int in order:
			LoadJobs.wrap(one.bind(n), description).call()
	if count == 0 and finish.is_valid():
		parts._final = finish.call(results)
	return parts


## Whether every part has finished (joining them then does not block).
func done() -> bool:
	for id in _ids:
		if not WorkerThreadPool.is_task_completed(id):
			return false
	return true


## Waits for every part (the first call) and returns their results in part order.
func results() -> Array:
	if not _joined:
		_joined = true
		for id in _ids:
			WorkerThreadPool.wait_for_task_completion(id)
		_ids = PackedInt64Array()
		var first := 0
		var last := 0
		var busy := 0
		for span: Variant in _spans:
			if span is Array:
				var s: Array = span
				first = s[0] if first == 0 else mini(first, s[0])
				last = maxi(last, s[1])
				busy += int(s[1]) - int(s[0])
		if busy > 0:
			LoadTimeline.span(_description, first, last, LoadTimeline.Lane.WORKER)
	return _results


## Waits for every part (results()) and returns what `finish` made (null without one).
func final() -> Variant:
	results()
	return _final
