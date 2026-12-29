extends TestCase
## UnitMark (TASK-211): the footprint circle under a unit and its place in UnitView.

const Fixtures := preload("res://tests/fixtures.gd")

var _hud: Control
var _view: UnitView


func assert_almost_eq(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= tolerance, "%s: %s is not %s" % [message, actual, expected]
	)


func before_each() -> void:
	_hud = Control.new()
	var state := Fixtures.battle(Fixtures.plains_grid(3), 2, 1)
	var unit := state.add_unit(0, Fixtures.generic_tank(), Fixtures.at(Vector2i(1, 0)))
	_view = UnitView.new()
	_view.footprint_radius = 0.5
	_view.setup(
		unit,
		state.faction_of(0),
		Vector3(1.5, 0.0, -0.75),
		_hud,
		func(x: float, _z: float) -> float: return x * 0.1
	)


func after_each() -> void:
	_view.free()
	_hud.free()


func test_the_mark_lies_on_the_ground_round_the_unit() -> void:
	var vertices: PackedVector3Array = (_view.mark().mesh as ArrayMesh).surface_get_arrays(0)[
		Mesh.ARRAY_VERTEX
	]
	var low := vertices[0]
	var high := vertices[0]
	for v in vertices:
		low = low.min(v)
		high = high.max(v)
		assert_almost_eq(v.y, v.x * 0.1 + UnitMark.LIFT, 1e-4)
	assert_almost_eq(high.x - low.x, 2.0 * 0.5 * UnitMark.EXTENT, 1e-4)
	assert_almost_eq((high.x + low.x) * 0.5, 1.5, 1e-4)


func test_selected_is_stronger_and_done_is_fainter() -> void:
	var mark := _view.mark()
	var normal := mark.line_colour().a
	_view.set_done(true)
	assert_true(mark.line_colour().a < normal, "done")
	_view.set_selected(true)
	assert_true(mark.line_colour().a > normal, "selected")
	assert_true(mark.line_width() > UnitMark.RING_PX)


func test_hover_fills_the_circle_more() -> void:
	var mark := _view.mark()
	var before := mark.fill_colour().a
	_view.set_hovered(true)
	assert_true(mark.fill_colour().a > before)


func test_a_company_model_has_no_mark() -> void:
	_view.hide_markers()
	assert_false(_view.mark().visible)
	_view.set_selected(true)
	assert_false(_view.mark().visible)
