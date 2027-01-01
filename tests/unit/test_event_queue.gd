extends TestCase

const TOLERANCE := 0.0001


func _queue_of(types: Array[StringName]) -> EventQueue:
	var queue := EventQueue.new()
	for type in types:
		queue.push({"type": type})
	return queue


func test_pop_returns_events_in_fifo_order_then_empty() -> void:
	var queue := _queue_of([&"unit_moved", &"unit_attacked", &"unit_died"])
	assert_eq(queue.size(), 3)
	assert_eq(queue.pop()["type"], &"unit_moved")
	assert_eq(queue.pop()["type"], &"unit_attacked")
	assert_eq(queue.pop()["type"], &"unit_died")
	assert_true(queue.is_empty())
	assert_eq(queue.pop(), {})


func test_pending_duration_sums_base_durations() -> void:
	var queue := _queue_of([&"unit_moved", &"unit_attacked", &"unit_died", &"turn_started"])
	var expected := EventQueue.ATTACK_DURATION + EventQueue.DEATH_DURATION  # a move has its own
	assert_true(
		absf(queue.pending_duration() - expected) < TOLERANCE, "got %f" % queue.pending_duration()
	)


func _queue_lasting(seconds: float, count: int) -> EventQueue:
	var queue := EventQueue.new()
	for i in count:
		queue.push(EventQueue.with_view_duration({"type": &"unit_moved"}, seconds / count))
	return queue


func test_burst_up_to_the_cap_plays_at_normal_speed() -> void:
	var queue := _queue_lasting(EventQueue.MAX_BURST_SECONDS, 8)
	assert_true(absf(queue.begin_burst() - 1.0) < TOLERANCE)


func test_burst_of_twice_the_cap_plays_at_double_speed() -> void:
	var queue := _queue_lasting(EventQueue.MAX_BURST_SECONDS * 2.0, 8)
	assert_true(absf(queue.begin_burst() - 2.0) < TOLERANCE)


func test_empty_queue_burst_speed_is_one() -> void:
	assert_eq(EventQueue.new().begin_burst(), 1.0)


func test_turn_events_have_no_duration() -> void:
	var queue := _queue_of([&"turn_ended", &"turn_started"])
	assert_eq(queue.pending_duration(), 0.0)
	assert_eq(queue.begin_burst(), 1.0)


func test_track_points_keep_the_corners_and_cut_long_legs() -> void:
	var path := PackedVector2Array([Vector2.ZERO, Vector2(400, 0), Vector2(400, 350)])
	assert_eq(
		EventQueue.track_points(path),
		PackedVector2Array(
			[Vector2.ZERO, Vector2(200, 0), Vector2(400, 0), Vector2(400, 175), Vector2(400, 350)]
		)
	)
	var short := PackedVector2Array([Vector2.ZERO, Vector2(30, 0)])
	assert_eq(EventQueue.track_points(short), short, "a short move is one step")
	var tile := PackedVector2Array([Vector2.ZERO, Vector2(250, 0)])
	assert_eq(EventQueue.track_points(tile), tile)
	var nowhere := PackedVector2Array([Vector2(7, 7), Vector2(7, 7)])
	assert_eq(EventQueue.track_points(nowhere).size(), 1)


func test_view_duration_annotation_overrides_base_duration() -> void:
	var event := {"type": &"unit_attacked", "attacker_id": 1}
	var annotated := EventQueue.with_view_duration(event, 1.5)
	assert_false(event.has(EventQueue.VIEW_DURATION_KEY), "original event must stay untouched")
	assert_true(absf(EventQueue.base_duration(annotated) - 1.5) < TOLERANCE)
	var queue := EventQueue.new()
	queue.push(annotated)
	queue.push({"type": &"unit_attacked"})
	assert_true(absf(queue.pending_duration() - 1.5 - EventQueue.ATTACK_DURATION) < TOLERANCE)


func test_long_volley_speeds_up_burst() -> void:
	var queue := EventQueue.new()
	for i in 4:
		var seconds := EventQueue.MAX_BURST_SECONDS / 2.0
		queue.push(EventQueue.with_view_duration({"type": &"unit_attacked"}, seconds))
	assert_true(absf(queue.begin_burst() - 2.0) < TOLERANCE)


func _volley(seconds: float) -> Dictionary:
	var event := EventQueue.with_view_duration({"type": &"unit_attacked"}, seconds)
	event[EventQueue.VIEW_FX_KEY] = EventQueue.FX_ROCKET_VOLLEY
	return event


func _one_tile_move() -> Dictionary:
	var path := PackedVector2Array([Vector2.ZERO, Vector2(0, 250)])
	return {"type": &"unit_moved", "path": path}


func test_volleys_and_moves_do_not_speed_up_the_burst() -> void:
	var queue := _queue_lasting(9.6, 12)
	queue.push(_volley(10.0))
	queue.push(_volley(10.0))
	for i in 12:
		queue.push(_one_tile_move())
	assert_true(absf(queue.burst_duration() - 9.6) < TOLERANCE, "%f" % queue.burst_duration())
	assert_true(absf(queue.begin_burst() - 1.2) < TOLERANCE, "%f" % queue.begin_burst())
	assert_true(absf(queue.pending_duration() - 29.6) < TOLERANCE, "volleys still pending")


func test_only_volleys_play_at_normal_speed() -> void:
	var queue := EventQueue.new()
	queue.push(_volley(10.0))
	queue.push(_volley(10.0))
	assert_true(absf(queue.begin_burst() - 1.0) < TOLERANCE)
	assert_true(absf(queue.pending_duration() - 20.0) < TOLERANCE)


func test_volley_playback_speed_is_capped() -> void:
	var volley := _volley(10.0)
	assert_true(absf(EventQueue.playback_speed(volley, 3.0) - 1.5) < TOLERANCE)
	assert_true(absf(EventQueue.playback_speed(volley, 1.0) - 1.0) < TOLERANCE)
	assert_true(absf(EventQueue.playback_speed(_one_tile_move(), 3.0) - 3.0) < TOLERANCE)


func test_few_volleys_keep_their_readable_speed() -> void:
	var queue := EventQueue.new()
	queue.push(_volley(7.0))
	queue.push(_volley(7.0))
	var volley_speed := queue.volley_speed()
	assert_true(absf(volley_speed - 1.0) < TOLERANCE, "%f" % volley_speed)
	assert_true(absf(EventQueue.playback_speed(_volley(7.0), 3.0, volley_speed) - 1.5) < TOLERANCE)


func test_many_volleys_together_take_at_most_their_limit() -> void:
	var queue := EventQueue.new()
	for i in 20:
		queue.push(_volley(7.0))
	var volley_speed := queue.volley_speed()
	var seconds := 0.0
	while not queue.is_empty():
		var event := queue.pop()
		seconds += (
			EventQueue.base_duration(event) / EventQueue.playback_speed(event, 1.0, volley_speed)
		)
	assert_true(absf(seconds - EventQueue.MAX_VOLLEYS_SECONDS) < TOLERANCE, "%f" % seconds)
	var move_speed := EventQueue.playback_speed(_one_tile_move(), 2.0, volley_speed)
	assert_true(absf(move_speed - 2.0) < TOLERANCE, "moves keep the burst speed")


func _move(id: int) -> Dictionary:
	return {"type": &"unit_moved", "unit_id": id}


func _shot(attacker: int, target: int) -> Dictionary:
	return {"type": &"unit_attacked", "attacker_id": attacker, "target_id": target}


## Starts what may start; the events that run then.
func _started(queue: EventQueue, running: Array[Dictionary]) -> Array[Dictionary]:
	while true:
		var event := queue.pop_ready(running)
		if event.is_empty():
			break
		running.append(event)
	return running


func test_units_move_side_by_side_and_each_keeps_its_order() -> void:
	var queue := EventQueue.new()
	for event in [_move(1), _shot(1, 9), _move(2), _move(1)]:
		queue.push(event)
	var running := _started(queue, [])
	assert_eq(running, [_move(1), _move(2)] as Array[Dictionary])
	running.erase(_move(1))
	assert_eq(_started(queue, running), [_move(2), _shot(1, 9)] as Array[Dictionary])
	running.erase(_shot(1, 9))
	assert_eq(_started(queue, running), [_move(2), _move(1)] as Array[Dictionary])


func test_shots_play_one_at_a_time_and_losses_after_their_shot() -> void:
	var queue := EventQueue.new()
	var death := {"type": &"unit_died", "unit_id": 9}
	for event in [_shot(1, 9), death, _shot(2, 8), _move(3)]:
		queue.push(event)
	var running := _started(queue, [])
	assert_eq(running, [_shot(1, 9), _move(3)] as Array[Dictionary])
	running.erase(_shot(1, 9))
	assert_eq(_started(queue, running), [_move(3), death] as Array[Dictionary])


func test_the_end_of_a_turn_waits_for_all_before_it_and_holds_all_after_it() -> void:
	var queue := EventQueue.new()
	var ended := {"type": &"turn_ended", "player": 0}
	for event in [_move(1), ended, _move(2)]:
		queue.push(event)
	assert_true(queue.has_barrier())
	assert_eq(_started(queue, []), [_move(1)] as Array[Dictionary])
	assert_eq(queue.pop_ready([]), ended)
	assert_eq(queue.pop_ready([ended]), {})
	assert_false(queue.has_barrier())
	assert_eq(queue.pop_ready([]), _move(2))


func test_command_points_hold_nothing_up_and_a_goal_waits_for_its_unit() -> void:
	var queue := EventQueue.new()
	var points := {"type": &"command_points_changed", "player": 0, "remaining": 2}
	var goal := {"type": &"objective_captured", "index": 0, EventQueue.VIEW_UNIT_KEY: 1}
	for event in [_move(1), points, goal, _move(2)]:
		queue.push(event)
	assert_false(queue.has_barrier())
	assert_eq(_started(queue, []), [_move(1), points, _move(2)] as Array[Dictionary])
	assert_eq(queue.pop_ready([]), goal)


func test_only_so_many_units_move_at_once() -> void:
	var queue := EventQueue.new()
	for id in EventQueue.MAX_MOVERS + 3:
		queue.push(_move(id))
	assert_eq(_started(queue, []).size(), EventQueue.MAX_MOVERS)
	assert_eq(queue.size(), 3)
