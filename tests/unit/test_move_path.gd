extends TestCase
## TASK-022, TASK-208: `unit_moved` carries the path the unit walked, in metres from where it stood
## to where it stopped, and its cost is what the unit pays.

const Fixtures := preload("res://tests/fixtures.gd")
const Tiles := preload("res://tests/battle_tiles.gd")

var sim: GameSimulation
var unit: Unit


func before_each() -> void:
	var state := Fixtures.battle(Fixtures.plains_grid(2), 2, 1)
	unit = state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(0, 0)))
	sim = GameSimulation.new(state)


func test_straight_move_path() -> void:
	var event := _move(Vector2i(2, 0))
	_assert_straight(event, Vector2i(2, 0))


func test_path_avoids_forest() -> void:
	sim.state.map.grid().set_terrain(Vector2i(1, 0), Terrain.Type.FOREST)
	var event := _move(Vector2i(1, 1))
	assert_false(_tiles(event).has(Vector2i(1, 0)), "round the forest")
	assert_eq(_tiles(event).back(), Vector2i(1, 1))


func test_path_is_computed_before_state_changes() -> void:
	# The unit's own origin is occupied in the state; the path must still be found.
	var event := _move(Vector2i(1, 0))
	_assert_straight(event, Vector2i(1, 0))


func test_path_properties_for_every_move() -> void:
	for target: Vector2i in [Vector2i(1, 1), Vector2i(2, 0), Vector2i(-2, 1), Vector2i(0, -2)]:
		before_each()
		sim.state.map.grid().set_terrain(Vector2i(1, 0), Terrain.Type.FOREST)
		sim.state.map.grid().set_terrain(Vector2i(0, 1), Terrain.Type.HILLS)
		var other := sim.state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(1, -1)))
		var before := unit.move_budget_left
		var event := _move(target)
		var path: PackedVector2Array = event["path"]
		assert_true(path.size() >= 2, "empty path to %s" % target)
		assert_eq(path[0], event["from"])
		assert_eq(path[-1], Fixtures.at(target))
		assert_eq(event["stopped_at"], unit.position)
		var clearance := float(sim.state.min_distance(unit, other)) - 8.0 * sqrt(2.0)
		for i in range(1, path.size()):
			var near := Geometry2D.get_closest_point_to_segment(
				other.position, path[i - 1], path[i]
			)
			assert_true(near.distance_to(other.position) >= clearance - 0.1, "through a unit")
		var straight := path[0].distance_to(path[-1]) * NavGrid.COST_PER_M
		var paid := before - unit.move_budget_left
		assert_true(paid >= straight * 0.99, "never cheaper than the line to %s" % target)
		assert_true(paid <= Fixtures.budget(3), "within the budget to %s" % target)


func _move(target: Vector2i) -> Dictionary:
	var events: Array[Dictionary] = []
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))
	assert_true(
		sim.execute(MoveUnitCommand.new(unit.id, Fixtures.at(target))), "move to %s" % target
	)
	assert_eq(events.size(), 1)
	return events[0] if not events.is_empty() else {}


func _tiles(event: Dictionary) -> Array[Vector2i]:
	return Tiles.tiles_along(sim.state, event["path"])


## The path runs from the origin to `target`'s centre and strays less than half a navigation cell
## from the line between them.
func _assert_straight(event: Dictionary, target: Vector2i) -> void:
	var path: PackedVector2Array = event["path"]
	assert_eq(path[0], Vector2.ZERO)
	assert_eq(path[-1], Fixtures.at(target))
	for p in path:
		var near := Geometry2D.get_closest_point_to_segment(p, path[0], path[-1])
		assert_true(p.distance_to(near) <= 4.0, "%s off the line" % p)
