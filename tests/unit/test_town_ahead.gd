extends TestCase
## The town's furniture and fences chosen before the camera gets there (TownAhead, TASK-315, 318).

const FenceTest := preload("res://tests/unit/test_town_fences.gd")
const AREA := Rect2(0, 0, 768, 512)
const SIDE := 128.0

var _source := FenceTest.new()


func before_each() -> void:
	_source.before_each()


func after_each() -> void:
	_source.after_each()


func _fences() -> TownFences:
	return _source._made(
		_source._town(TownGroundRules.Zone.DETACHED_HOUSES, 768.0),
		[_source._street(4, 600.0)],
		_source._houses(range(40, 560, 40))
	)


func _ahead(fences: TownFences) -> TownAhead:
	fences.town.keeps_standing = true
	return TownAhead.new(fences.town, fences.planner, fences, AREA, SIDE)


static func _plans(fences: TownFences) -> Array:
	var out := []
	for chunk in TownFenceIndex._cells(AREA, SIDE):
		var rect := Rect2(Vector2(chunk) * SIDE, Vector2.ONE * SIDE)
		out.append(fences.town.apply(fences.planner, rect))
		out.append(fences.stretches(rect))
		for span: TownSupply.Span in fences.spans_in(rect):
			out.append([span.a, span.b])
	return out


func test_the_plans_are_the_same_and_nothing_is_left_to_choose() -> void:
	var fences := _fences()
	var ahead := _ahead(fences)
	for n in 40:
		ahead.process(Vector2(300, 256), true, false)
	assert_true(ahead.is_done(), "every chunk done")
	var chosen := fences._cache.size()
	assert_true(chosen > 0, "fences chosen")
	var plans := _plans(fences)
	assert_eq(fences._cache.size(), chosen, "a chunk chooses nothing any more")
	assert_eq(var_to_str(plans), var_to_str(_plans(_fences())), "the same as without it")


func test_it_waits_while_the_layers_are_busy_and_takes_the_nearest_first() -> void:
	var fences := _fences()
	var ahead := _ahead(fences)
	for n in 5:
		ahead.process(Vector2(600, 200), false, false)
	assert_true(fences.town._cache.is_empty(), "busy: nothing done")
	for n in 2:
		ahead.process(Vector2(600, 200), true, false)
	var nearest := Rect2(4 * SIDE, SIDE, SIDE, SIDE)
	assert_true(fences.town.known_standing(nearest) != null, "the camera's chunk first")
	assert_true(
		fences.town.known_standing(Rect2(0, SIDE, SIDE, SIDE)) == null, "the far one not yet"
	)


func test_after_stop_no_job_runs() -> void:
	var fences := _fences()
	var ahead := _ahead(fences)
	ahead.process(Vector2.ZERO, true)
	ahead.stop()
	assert_true(ahead.is_done())
	var count := fences.town._cache.size()
	ahead.process(Vector2.ZERO, true, false)
	assert_eq(fences.town._cache.size(), count)
