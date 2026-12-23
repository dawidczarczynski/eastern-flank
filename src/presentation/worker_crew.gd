class_name WorkerCrew
extends WorkSplit
## Runs the independent parts of a pure build on the WorkerThreadPool (TASK-303). The parts are
## handed out one by one: `helpers` pool tasks take them, and so does the thread that waits for the
## result, so a build never waits for a busy worker – a helper that gets a thread late finds
## nothing left to do. (A group task is done only once every thread it asked for has had its turn:
## behind the long jobs of a map build that is seconds after its last part.)
##
## A build in core takes a WorkSplit: `new(description)`. The view's own jobs use `spread` (waits)
## or `start` (polls). Any thread may call them; a pool task must be waited for once, so the helpers
## are kept and joined (`reap`) after they have ended: at the next batch, and at a build's end.

## Pool tasks beside the waiting thread: with it the target's four cores.
const HELPERS := 3

## Helper tasks not joined yet, and their lock.
static var _helpers := PackedInt64Array()
static var _lock := Mutex.new()

var _description := ""


## The parts of one build.
class Batch:
	extends RefCounted
	var _work: Callable
	var _count := 0
	var _next := 0
	var _left := 0
	var _mutex := Mutex.new()
	var _finished := Semaphore.new()

	func _init(work: Callable, count: int) -> void:
		_work = work
		_count = count
		_left = count

	## Runs the next part on this thread; false when none is left to take.
	func help_one() -> bool:
		_mutex.lock()
		var k := _next
		_next = mini(_next + 1, _count)
		_mutex.unlock()
		if k >= _count:
			return false
		_work.call(k)
		_mutex.lock()
		_left -= 1
		var last := _left == 0
		_mutex.unlock()
		if last:
			_finished.post()
		return true

	## Runs parts until none is left to take.
	func help() -> void:
		while help_one():
			pass

	## Whether every part is done.
	func done() -> bool:
		_mutex.lock()
		var left := _left
		_mutex.unlock()
		return left == 0

	## Helps, then waits for the parts other threads still work on.
	func finish() -> void:
		help()
		if _count > 0:
			_finished.wait()
			_finished.post()  # a second finish returns at once


func _init(description := "Parts") -> void:
	_description = description


func run(work: Callable, count: int) -> void:
	spread(work, count, _description)


## `work(k)` for every k in 0 .. `count` - 1 on the pool and the calling thread; returns when all
## are done.
static func spread(work: Callable, count: int, description: String) -> void:
	_queue(work, count, description, count - 1).finish()


## Queues `work(k)` for every k in 0 .. `count` - 1 on the pool; the caller polls `done` and may
## `help_one`, then calls `finish`.
static func start(work: Callable, count: int, description: String) -> Batch:
	return _queue(work, count, description, count)


static func _queue(work: Callable, count: int, description: String, helpers: int) -> Batch:
	reap()
	var batch := Batch.new(work, count)
	# A lambda, which holds the batch: `batch.help` alone would not, and a helper that gets its thread
	# after the owner dropped the batch would call into a freed object.
	var job := func() -> void: batch.help()
	_lock.lock()
	for k in mini(helpers, HELPERS):
		var help := LoadJobs.wrap(job, description)
		_helpers.append(WorkerThreadPool.add_task(help, true, description))
	_lock.unlock()
	return batch


## Joins the helpers that have ended (never waits).
static func reap() -> void:
	_lock.lock()
	var running := PackedInt64Array()
	for task in _helpers:
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
		else:
			running.append(task)
	_helpers = running
	_lock.unlock()


## Waits for every helper and joins it. MapView calls it when it goes away and the test runner
## before it quits: Godot crashes at exit on a pool task nobody waited for. Call it once the batches
## are finished; a helper then only has to get its thread.
static func join_all() -> void:
	_lock.lock()
	var left := _helpers
	_helpers = PackedInt64Array()
	_lock.unlock()
	for task in left:
		WorkerThreadPool.wait_for_task_completion(task)
