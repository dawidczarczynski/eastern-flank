class_name WorkSplit
extends RefCounted
## How a long pure build runs its independent parts (TASK-303): here one after the other on the
## calling thread; the view passes WorkerCrew, which shares them between worker threads. The core
## stays free of threads: a build only promises that `work.call(k)` reads shared data and writes
## nothing but its own part `k`, so the result is the same whoever runs the parts.


## Calls `work` (Callable(k: int)) once for every k in 0 .. count - 1; returns when all are done.
func run(work: Callable, count: int) -> void:
	for k in count:
		work.call(k)


## `run` over the rows 0 .. `rows` - 1 in bands of `band` rows: the results of `work`
## (Callable(from: int, to: int) -> Variant, rows from .. to - 1), in order.
func bands(work: Callable, rows: int, band: int) -> Array:
	var count := ceili(float(rows) / band)
	var parts := []
	parts.resize(count)
	run(func(k: int) -> void: parts[k] = work.call(k * band, mini((k + 1) * band, rows)), count)
	return parts
