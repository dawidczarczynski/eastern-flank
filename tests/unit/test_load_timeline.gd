extends TestCase
## LoadTimeline (TASK-275a): nested load stages, sums, ordering and the log line, on a fake clock.

var _now := 0


func _clock() -> int:
	return _now


func _timeline() -> LoadTimeline:
	_now = 1000000  # the origin is not 0: stage times are relative to it
	return LoadTimeline.new("Terrain 47, 45", _clock)


func _advance(ms: int) -> void:
	_now += ms * 1000


func test_stages_nest_and_keep_their_order() -> void:
	var t := _timeline()
	t.begin("map_build")
	_advance(10)
	t.begin("water")
	_advance(5)
	t.end("water")
	t.begin("ribbons")
	_advance(20)
	t.end("ribbons")
	_advance(3)
	t.end("map_build")
	t.begin("prebuild")
	_advance(7)
	t.end("prebuild")
	t.finish()
	var s := t.stages()
	assert_eq(
		s.map(func(d: Dictionary) -> String: return d["name"]),
		["map_build", "water", "ribbons", "prebuild"]
	)
	assert_eq(s.map(func(d: Dictionary) -> int: return d["parent"]), [-1, 0, 0, -1])
	assert_eq(s.map(func(d: Dictionary) -> int: return d["depth"]), [0, 1, 1, 0])
	assert_eq(s.map(func(d: Dictionary) -> float: return d["start_ms"]), [0.0, 10.0, 15.0, 38.0])
	assert_eq(s.map(func(d: Dictionary) -> float: return d["duration_ms"]), [38.0, 5.0, 20.0, 7.0])
	assert_eq(t.children(), PackedInt32Array([0, 3]))
	assert_eq(t.children(0), PackedInt32Array([1, 2]))
	assert_eq(t.marker, LoadTimeline.MARKER)


func test_sums_cover_the_load_and_name_the_rest() -> void:
	var t := _timeline()
	t.begin("map_build")
	t.begin("water")
	_advance(5)
	t.end("water")
	_advance(15)  # inside map_build, but in no child: its "(other)"
	t.end("map_build")
	_advance(30)  # in no stage at all
	t.begin("warm_up")
	_advance(50)
	t.end("warm_up")
	t.finish()
	assert_eq(t.total_ms(), 100.0)
	assert_eq(t.attributed_ms(), 70.0)
	assert_eq(t.unattributed_ms(), 30.0)
	assert_eq(t.attributed_ms(0), 5.0)
	assert_eq(t.unattributed_ms(0), 15.0)
	assert_true(t.block().contains("(other)"), t.block())
	assert_true(t.block().contains("(unattributed)"), t.block())


func test_worker_spans_are_shown_but_never_summed_into_main_time() -> void:
	var t := _timeline()
	t.begin("prebuild")
	var from := _now
	_advance(10)
	t.end("prebuild")
	# Four workers planned 40 ms of thread time while the main thread waited 10 ms.
	t.begin("chunks")
	t.end("chunks")
	t.record("terrain plans", from, from + 40000, LoadTimeline.Lane.WORKER)
	t.finish()
	assert_eq(t.attributed_ms(), 10.0)
	var worker: Dictionary = t.stages()[2]
	assert_eq(worker["lane"], LoadTimeline.Lane.WORKER)
	assert_eq(worker["duration_ms"], 40.0)
	assert_eq(worker["parent"], -1)
	assert_true(t.line().contains("terrain plans@0+40/w"), t.line())


func test_ending_an_outer_stage_closes_the_inner_ones() -> void:
	var t := _timeline()
	t.begin("outer")
	t.begin("inner")
	_advance(4)
	t.end("outer")
	assert_false(t.is_open("inner"))
	assert_false(t.is_open("outer"))
	t.begin("next")
	assert_eq(t.stages()[2]["parent"], -1)
	_advance(2)
	t.finish()
	assert_eq(t.stages()[1]["duration_ms"], 4.0)
	assert_eq(t.stages()[2]["duration_ms"], 2.0)  # finish closes what is still open


func test_deferrable_time_counts_the_outermost_deferrable_stage_once() -> void:
	var t := _timeline()
	t.begin("macro", LoadTimeline.Gate.DEFERRABLE)
	t.begin("bake", LoadTimeline.Gate.DEFERRABLE)
	_advance(8)
	t.end("macro")
	t.begin("map_build")
	t.begin("furniture", LoadTimeline.Gate.DEFERRABLE)
	_advance(2)
	t.end("map_build")
	t.finish()
	assert_eq(t.gate_ms(LoadTimeline.Gate.DEFERRABLE), 10.0)
	assert_eq(t.gate_ms(LoadTimeline.Gate.BLOCKING), 2.0)


func test_the_line_lists_every_stage_with_start_and_duration() -> void:
	var t := _timeline()
	_advance(1)
	t.begin("map_build")
	t.begin("water")
	_advance(2)
	t.end("water")
	t.end("map_build")
	t.begin("macro", LoadTimeline.Gate.DEFERRABLE)
	_advance(3)
	t.end("macro")
	t.finish()
	assert_eq(
		t.line(),
		(
			"Load timeline: Terrain 47, 45; scene built 0.01 s; attributed 83.3 %; deferrable"
			+ " 0.00 s; map_build@1+2{water@1+2} macro@3+3/d"
		)
	)


func test_the_static_helpers_need_an_active_timeline() -> void:
	LoadTimeline.active = null
	LoadTimeline.stage("ignored")  # no timeline: nothing happens, no error
	LoadTimeline.done("ignored")
	var t := LoadTimeline.start("x", _clock)
	assert_true(LoadTimeline.active == t)
	LoadTimeline.stage("a")
	LoadTimeline.span("b", _now, _now + 1000)
	LoadTimeline.done("a")
	t.finish()
	assert_true(LoadTimeline.active == null)
	assert_eq(t.stages().size(), 2)
	assert_eq(t.stages()[1]["parent"], 0)


## TASK-275m: the terrain macro wait runs after the loading screen; it is recorded after the
## marker and printed in its own line, never counted into the load.
func test_deferred_stages_after_the_marker_have_their_own_line() -> void:
	var t := _timeline()
	t.begin("chunk_prebuild")
	_advance(40)
	t.end("chunk_prebuild")
	t.finish()
	var line := t.line()
	var from := _now
	_advance(1400)
	t.record_after("terrain_macro", from, _now)
	assert_eq(t.line(), line, "the load line is unchanged")
	assert_eq(t.total_ms(), 40.0)
	assert_eq(t.stages().size(), 1)
	assert_eq(
		t.deferred_line(),
		"Load deferred: Terrain 47, 45; after scene built 0.04 s; terrain_macro@40+1400/d"
	)
