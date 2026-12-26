extends TestCase

const THRESHOLD := 25.0


func _hitches() -> FrameHitches:
	return FrameHitches.new(THRESHOLD, 40, 150)


func _run(frames: Dictionary) -> FrameHitches:
	## 190 frames of 10 ms, with the given {frame number: usec} replaced.
	var h := _hitches()
	h.begin(0)
	for frame in range(1, 191):
		h.add_frame(int(frames.get(frame, 10000)))
	return h


func test_a_settle_frame_counts_for_the_whole_view_but_not_for_avg_and_max() -> void:
	var h := _run({3: 60000})
	assert_eq(h.hitch_ms(), 60.0)
	assert_eq(h.hitches(), 1)
	assert_eq(h.max_ms(), 10.0)
	assert_eq(h.avg_ms(), 10.0)
	assert_eq(h.sample_count(), 150)


func test_a_sampled_frame_counts_for_both() -> void:
	var h := _run({41: 30000, 190: 12000})
	assert_eq(h.hitch_ms(), 30.0)
	assert_eq(h.hitches(), 1)
	assert_eq(h.max_ms(), 30.0)
	assert_true(absf(h.avg_ms() - (148 * 10.0 + 30.0 + 12.0) / 150.0) < 0.0001)


func test_p95_is_the_nearest_rank_of_the_sampled_frames() -> void:
	assert_eq(_hitches().p95_ms(), 0.0, "no frames")
	assert_eq(_run({3: 60000, 50: 20000}).p95_ms(), 10.0, "one slow frame is no p95")
	var slow := {}
	for frame in range(100, 108):  # 8 of 150 are more than 5 %
		slow[frame] = 20000
	assert_eq(_run(slow).p95_ms(), 20.0)


func test_frames_after_the_window_are_ignored() -> void:
	var h := _run({})
	h.add_frame(90000)
	assert_eq(h.hitch_ms(), 10.0)
	assert_eq(h.sample_count(), 150)


func test_a_hitch_is_strictly_over_the_threshold() -> void:
	var h := _run({1: 25000, 2: 25100})
	assert_eq(h.hitches(), 1)
	assert_eq(h.hitch_ms(), 25.1)


func test_compiles_are_the_rise_of_the_counter_never_negative() -> void:
	var h := _hitches()
	h.begin(4)
	assert_eq(h.finish(7), 3)
	assert_eq(h.compiles(), 3)
	h.begin(9)
	assert_eq(h.finish(5), 0)


func test_begin_resets_the_view() -> void:
	var h := _run({3: 60000})
	h.begin(0)
	assert_eq(h.hitches(), 0)
	assert_eq(h.hitch_ms(), 0.0)
	assert_eq(h.sample_count(), 0)


func test_counter_sum_reads_without_error() -> void:
	assert_true(FrameHitches.counter_sum() >= 0)


func test_compile_kinds_are_the_rise_of_each_counter() -> void:
	var h := _hitches()
	h.begin(10, PackedInt32Array([1, 2, 3, 4, 5]))
	h.finish(19, PackedInt32Array([1, 2, 3, 10, 8]))
	assert_eq(h.compile_kinds(), PackedInt32Array([0, 0, 0, 6, 3]))
	assert_eq(h.kinds_text(), "0/0/0/6/3")


func test_compile_kinds_are_n_a_when_not_given() -> void:
	var h := _hitches()
	h.begin(0)
	h.finish(2)
	assert_true(h.compile_kinds().is_empty())
	assert_eq(h.kinds_text(), "n/a")


func test_counter_kinds_has_one_value_per_kind() -> void:
	assert_eq(FrameHitches.counter_kinds().size(), FrameHitches.KINDS.size())
