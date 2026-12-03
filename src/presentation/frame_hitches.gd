class_name FrameHitches
extends RefCounted
## Hitch bookkeeping of one view of the frame suite (TASK-239, tools/perf_suite.gd). Every frame of
## the whole view (settle + sampled) feeds the worst frame and the number of frames over the
## threshold; avg and max cover only the sampled frames after the settle frames (history stays
## comparable). `compiles` is the rise of the summed PIPELINE_COMPILATIONS_* monitors.

var _threshold_usec: int
var _settle: int
var _sample: int
var _frames := 0
var _worst_usec := 0
var _hitches := 0
var _sample_total_usec := 0
var _sample_worst_usec := 0
var _sample_count := 0
var _counter_at_begin := 0
var _compiles := 0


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


## Starts a view; `counter` is the counter sum before anything of the view was built.
func begin(counter: int) -> void:
	_frames = 0
	_worst_usec = 0
	_hitches = 0
	_sample_total_usec = 0
	_sample_worst_usec = 0
	_sample_count = 0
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


## Ends the view with the counter sum now; returns (and keeps) the compiles of the view.
func finish(counter: int) -> int:
	_compiles = maxi(counter - _counter_at_begin, 0)
	return _compiles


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


func sample_count() -> int:
	return _sample_count
