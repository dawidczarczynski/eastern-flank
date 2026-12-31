extends TestCase

const Fixtures := preload("res://tests/fixtures.gd")

var state: GameState
var markers: ObjectiveMarkers


func before_each() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(3), 2, 1)
	var no_conditions: Array[VictoryCondition] = []
	state.set_objectives(
		Fixtures.objectives(8, [Vector2i(1, 0), Vector2i(-1, 1)], [1, -1], no_conditions)
	)
	markers = ObjectiveMarkers.new()
	markers.build(state, 1.0, func(_x: float, _z: float) -> float: return 0.0)


func after_each() -> void:
	markers.free()


func test_one_marker_per_objective_in_its_owner_colour() -> void:
	assert_eq(markers.get_child_count(), 2)
	assert_eq(markers.color_of(0), UiPalette.faction_color(state, 1))
	assert_eq(markers.color_of(1), UiPalette.NEUTRAL_FACTION)
	assert_eq(markers.color_of(2), Color(0, 0, 0, 0))


func test_the_ring_is_a_circle_of_the_capture_radius_round_the_point() -> void:
	var units_per_metre := 1.0 / state.map.metres_per_unit
	var centre := state.objectives.points[0] * units_per_metre
	var outer := state.objectives.radius_m * units_per_metre
	var ring := markers.get_child(0).get_node("Ring") as MeshInstance3D
	var vertices: PackedVector3Array = ring.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	assert_true(vertices.size() >= ObjectiveMarkers.RING_MIN_SEGMENTS * 6)
	var lo := INF
	var hi := 0.0
	for v in vertices:
		var d := Vector2(v.x, v.z).distance_to(centre)
		lo = minf(lo, d)
		hi = maxf(hi, d)
	assert_true(absf(hi - outer) < 0.001, "outer edge at %f, radius %f" % [hi, outer])
	assert_true(absf(lo - (outer - ObjectiveMarkers.RING_WIDTH)) < 0.001, "inner edge %f" % lo)


func test_the_ring_scales_with_the_view_and_lies_on_the_ground() -> void:
	var slope := func(x: float, z: float) -> float: return 0.3 * x - 0.1 * z
	markers.free()
	markers = ObjectiveMarkers.new()
	markers.build(state, 2.0, slope)
	var per_metre := 2.0 / Hex.SIZE / state.map.metres_per_unit
	var centre := state.objectives.points[0] * per_metre
	var ring := markers.get_child(0).get_node("Ring") as MeshInstance3D
	var outer := 0.0
	for v: Vector3 in ring.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		outer = maxf(outer, Vector2(v.x, v.z).distance_to(centre))
		var over: float = v.y - (slope.call(v.x, v.z) as float)
		assert_true(over > 0.0 and over < 0.1, "%f over the ground" % over)
	assert_true(absf(outer - state.objectives.radius_m * per_metre) < 0.001)


func test_capture_recolours_the_zone() -> void:
	var event := {
		"type": &"objective_captured",
		"index": 1,
		"position": Fixtures.at(Vector2i(-1, 1)),
		"player": 0,
		"previous_owner": -1,
	}
	markers.on_captured(state, event)
	assert_eq(markers.color_of(1), UiPalette.faction_color(state, 0))
	assert_eq(markers.color_of(0), UiPalette.faction_color(state, 1))


func test_debug_result_states_are_ended() -> void:
	var setup := Scenario.suwalki_battle_setup(7)
	var hexes: Array[Vector2i] = [Vector2i(6, 2), Vector2i(4, 7)]
	var conditions: Array[VictoryCondition] = [
		Fixtures.condition(VictoryCondition.Kind.TAKE_HEXES, 0, hexes),
		Fixtures.condition(VictoryCondition.Kind.HOLD_HEXES, 1, hexes),
		Fixtures.condition(VictoryCondition.Kind.ELIMINATE, -1),
	]
	setup.objectives = Fixtures.objectives(8, hexes, [1, 1] as Array[int], conditions)
	var draw := DebugResult.ended_state("suwalki_battle", 7, "draw", setup)
	assert_true(draw.is_over())
	assert_eq(HudModel.result_banner(draw, 0), "DRAW")
	assert_eq(draw.turn, 8)
	var victory := DebugResult.ended_state("suwalki_battle", 7, "victory")
	var losses := DebugResult.fight(victory, 7)
	var model := BattleSummaryModel.build(victory, losses, 0)
	assert_eq(model["outcome"], "Victory")
	assert_true(losses.total(1) >= 0 and model["reason"] != "")
