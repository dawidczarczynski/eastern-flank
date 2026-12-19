class_name WorkerBlocks
extends RefCounted
## Runs `count` independent pieces of pure CPU work on the WorkerThreadPool and returns their
## results in order (TASK-266: the road ribbon's runs and patches, LatticeDrape's passes). Without
## `threads` (or for one piece) they run one after the other on the calling thread: the same
## results either way. `work(b)` must only read data that is safe to read from several threads.


static func run(count: int, work: Callable, threads := true, description := "Blocks") -> Array:
	var results := []
	results.resize(count)
	var fill := func(b: int) -> void: results[b] = work.call(b)
	if threads and count > 1:
		var id := WorkerThreadPool.add_group_task(
			LoadJobs.wrap_group(fill, count, description), count, -1, true, description
		)
		WorkerThreadPool.wait_for_group_task_completion(id)
	else:
		for b in count:
			fill.call(b)
	return results
