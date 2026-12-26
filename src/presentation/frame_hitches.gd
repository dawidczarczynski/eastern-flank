class_name FrameHitches
extends RefCounted
## Hitch bookkeeping of one view of the frame suite (TASK-239, tools/perf_suite.gd). Every frame of
## the whole view (settle + sampled) feeds the worst frame and the number of frames over the
## threshold; avg and max cover only the sampled frames after the settle frames (history stays
## comparable). `compiles` is the rise of the summed PIPELINE_COMPILATIONS_* monitors;
## `compile_kinds` the rise of each one (canvas / mesh / surface / draw / specialization, TASK-240:
## in Godot 4.4+ mainly DRAW blocks a frame, SPECIALIZATION compiles in the background).

## The monitors in the order of `compile_kinds()` / `kinds_text()`.
const KINDS: Array[Performance.Monitor] = [
	Performance.PIPELINE_COMPILATIONS_CANVAS,
	Performance.PIPELINE_COMPILATIONS_MESH,
	Performance.PIPELINE_COMPILATIONS_SURFACE,
	Performance.PIPELINE_COMPILATIONS_DRAW,
	Performance.PIPELINE_COMPILATIONS_SPECIALIZATION,
]

var _threshold_usec: int
var _settle: int
var _sample: int
var _frames := 0
var _worst_usec := 0
var _hitches := 0
var _sample_total_usec := 0
var _sample_worst_usec := 0
var _sample_count := 0
var _samples := PackedInt64Array()
var _counter_at_begin := 0
var _compiles := 0
var _kinds_at_begin := PackedInt32Array()
var _kinds := PackedInt32Array()


func _init(threshold_ms: float, settle_frames: int, sample_frames: int) -> void:
	_threshold_usec = roundi(threshold_ms * 1000.0)
	_settle = settle_frames
	_sample = sample_frames


## Sum of the pipeline compilation counters of the renderer (canvas, mesh, surface, draw,
## specialization) since the process started.
static func counter_sum() -> int:
	return (
		int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS))
		+ int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH))
		+ int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE))
		+ int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))
		+ int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION))
	)


## The pipeline compilation counters of the renderer since the process started, one per KINDS.
static func counter_kinds() -> PackedInt32Array:
	var kinds := PackedInt32Array()
	for monitor in KINDS:
		kinds.append(int(Performance.get_monitor(monitor)))
	return kinds


## Starts a view; `counter` is the counter sum before anything of the view was built, `kinds`
## the counters per kind then (counter_kinds(); empty = the kinds are not reported).
func begin(counter: int, kinds := PackedInt32Array()) -> void:
	_kinds_at_begin = kinds
	_kinds = PackedInt32Array()
	_frames = 0
	_worst_usec = 0
	_hitches = 0
	_sample_total_usec = 0
	_sample_worst_usec = 0
	_sample_count = 0
	_samples.clear()
	_compiles = 0
	_counter_at_begin = counter


## One frame of `usec` microseconds; frames beyond settle + sample are ignored.
func add_frame(usec: int) -> void:
	if _frames >= _settle + _sample:
		return
	_frames += 1
	_worst_usec = maxi(_worst_usec, usec)
	if usec > _threshold_usec:
		_hitches += 1
	if _frames > _settle:
		_sample_total_usec += usec
		_sample_worst_usec = maxi(_sample_worst_usec, usec)
		_sample_count += 1
		_samples.append(usec)


## Ends the view with the counter sum now; returns (and keeps) the compiles of the view.
## `kinds` = the counters per kind now (left out = the kinds are not reported).
func finish(counter: int, kinds := PackedInt32Array()) -> int:
	_compiles = maxi(counter - _counter_at_begin, 0)
	_kinds = PackedInt32Array()
	if kinds.size() == KINDS.size() and _kinds_at_begin.size() == KINDS.size():
		for i in KINDS.size():
			_kinds.append(maxi(kinds[i] - _kinds_at_begin[i], 0))
	return _compiles


## The compiles of the view per kind (KINDS order); empty when they were not reported.
func compile_kinds() -> PackedInt32Array:
	return _kinds


## The kinds as one SUITE_ROW field "canvas/mesh/surface/draw/specialization", "n/a" when unknown.
func kinds_text() -> String:
	if _kinds.is_empty():
		return "n/a"
	var parts := PackedStringArray()
	for value in _kinds:
		parts.append(str(value))
	return "/".join(parts)


func hitch_ms() -> float:
	return _worst_usec / 1000.0


func hitches() -> int:
	return _hitches


func compiles() -> int:
	return _compiles


func max_ms() -> float:
	return _sample_worst_usec / 1000.0


func avg_ms() -> float:
	return _sample_total_usec / 1000.0 / maxi(_sample_count, 1)


## The frame time 95 % of the sampled frames stay under (nearest rank).
func p95_ms() -> float:
	if _samples.is_empty():
		return 0.0
	var sorted := _samples.duplicate()
	sorted.sort()
	return sorted[ceili(sorted.size() * 0.95) - 1] / 1000.0


func sample_count() -> int:
	return _sample_count
