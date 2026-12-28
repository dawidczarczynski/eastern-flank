extends TestCase
## A unit view ends a move where the rules put the unit, with its heading (TASK-210).

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")


func test_a_move_ends_on_the_core_position_and_facing() -> void:
	for definition: UnitDefinition in [ABRAMS, SQUAD]:
		var state := Fixtures.battle(Fixtures.plains_grid(8), 2, 1)
		var unit := state.add_unit(0, definition, Fixtures.at(Vector2i(0, 0)))
		state.add_unit(1, SQUAD, Fixtures.at(Vector2i(6, 0)))
		var sim := GameSimulation.new(state)
		var paths: Array = []
		sim.event_emitted.connect(
			func(event: Dictionary) -> void:
				if event["type"] == &"unit_moved":
					paths.append(event["path"])
		)
		var world := Node3D.new()
		(Engine.get_main_loop() as SceneTree).root.add_child(world)
		var labels := Control.new()
		world.add_child(labels)
		var flat := func(_x: float, _z: float) -> float: return 0.0
		var view := UnitView.new()
		world.add_child(view)
		view.setup(unit, null, _world(state, unit.position), labels, flat)
		var target := unit.position + Vector2(-140, 90)
		assert_true(sim.execute(MoveUnitCommand.new(unit.id, target)))
		assert_eq(paths.size(), 1)
		var points := PackedVector3Array()
		for p: Vector2 in paths[0]:
			points.append(_world(state, p))
		view.move_along(points, flat)
		# The tween's own steps: headless tests run before the tree processes the view.
		view.call("_step_move", view.get("_move_duration"))
		view.call("_end_move")
		assert_true(view.position.distance_to(_world(state, unit.position)) < 0.001)
		var off := wrapf(view.facing_yaw() - BattleCursor.yaw_of(unit.facing), -PI, PI)
		assert_true(absf(off) < 0.01, "%s: %f rad off" % [definition.display_name, off])
		world.get_parent().remove_child(world)
		world.free()


func _world(state: GameState, p: Vector2) -> Vector3:
	return BattleCursor.world_of(state, p, Hex.SIZE)
