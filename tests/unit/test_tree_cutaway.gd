extends TestCase
## TASK-365: the trees in front of a unit in a forest step aside (TreeCutaway).

const INCLUDE := "res://assets/shaders/tree_cutaway.gdshaderinc"
const SHADERS: Array[String] = [
	"res://assets/shaders/foliage_body.gdshaderinc",
	"res://assets/shaders/tree_impostor.gdshader",
	"res://assets/shaders/forest_impostor.gdshader",
	"res://assets/shaders/tree_line_impostor.gdshader",
	"res://assets/shaders/shrub_impostor_body.gdshaderinc",
]
const TREE_M := 25.0


func after_each() -> void:
	MapScale.reset()


static func _m(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z) / MapScale.metres_per_unit


func assert_almost_eq(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(absf(actual - expected) <= tolerance, "%s: %s != %s" % [message, actual, expected])


## Camera 100 m south of a unit at the origin and 30 m up; a plant at (x, z) metres.
static func _gone(x: float, z: float, height_m := TREE_M) -> float:
	return TreeCutaway.gone_for(
		Vector3.ZERO, _m(x, 0.0, z), MapScale.to_units(height_m), _m(0.0, 30.0, 100.0)
	)


func test_a_tree_in_the_line_of_sight_is_gone() -> void:
	assert_eq(_gone(0.0, 20.0), 1.0)
	assert_eq(_gone(8.0, 20.0), 1.0, "beside the middle of the gap")
	assert_eq(_gone(0.0, -2.0), 1.0, "its crown hangs over the unit")


func test_trees_that_hide_nothing_stay() -> void:
	assert_eq(_gone(0.0, -15.0), 0.0, "behind the unit")
	assert_eq(_gone(30.0, 20.0), 0.0, "at the side")
	assert_eq(_gone(0.0, 95.0), 0.0, "under the line of sight, near the camera")
	assert_eq(_gone(0.0, 40.0, 3.0), 0.0, "a shrub under the line of sight")


func test_only_close_up() -> void:
	assert_eq(TreeCutaway.zoom_strength(MapScale.to_units(100.0)), 1.0)
	assert_eq(TreeCutaway.zoom_strength(MapScale.to_units(500.0)), 0.0)
	var places: Dictionary[int, Vector3] = {1: Vector3.ZERO}
	assert_eq(TreeCutaway.chosen(places, Vector2.ZERO, MapScale.to_units(500.0), {}).size(), 0)


func test_the_nearest_units_are_opened_and_keep_their_place() -> void:
	var places: Dictionary[int, Vector3] = {9: _m(2000.0, 0.0, 0.0)}
	for id in range(1, 6):
		places[id] = _m(10.0 * id, 0.0, 0.0)
	places[5] = _m(55.0, 0.0, 0.0)
	var distance := MapScale.to_units(200.0)
	assert_eq(TreeCutaway.chosen(places, Vector2.ZERO, distance, {}), [1, 2, 3, 4] as Array[int])
	var kept := TreeCutaway.chosen(places, Vector2.ZERO, distance, {5: 1.0, 3: 1.0, 2: 1.0, 1: 1.0})
	assert_eq(kept, [1, 2, 3, 4] as Array[int], "5 is more than a fifth farther")
	places[5] = _m(44.0, 0.0, 0.0)
	kept = TreeCutaway.chosen(places, Vector2.ZERO, distance, {5: 1.0, 3: 1.0, 2: 1.0, 1: 1.0})
	assert_true(kept.has(5) and not kept.has(4), "%s" % [kept])


func test_fades_in_and_out() -> void:
	var cutaway := TreeCutaway.new()
	var places: Dictionary[int, Vector3] = {1: Vector3.ZERO}
	var none: Dictionary[int, Vector3] = {}
	var distance := MapScale.to_units(100.0)
	var tree := _m(0.0, 0.0, 20.0)
	var height := MapScale.to_units(TREE_M)
	var cam := _m(0.0, 30.0, 100.0)
	var half := TreeCutaway.FADE_SECONDS / 2.0
	cutaway.update(places, Vector2.ZERO, distance, half)
	assert_almost_eq(cutaway.gone(tree, height, cam), 0.5, 0.001)
	cutaway.update(places, Vector2.ZERO, distance, half)
	assert_almost_eq(cutaway.gone(tree, height, cam), 1.0, 0.001)
	cutaway.update(none, Vector2.ZERO, distance, half)
	assert_almost_eq(cutaway.gone(tree, height, cam), 0.5, 0.001, "the unit left: back again")
	assert_true(RenderingServer.frame_pre_draw.is_connected(cutaway._move_grain))
	cutaway.update(none, Vector2.ZERO, distance, half * 1.01)
	assert_true(not cutaway.is_active())
	assert_true(
		not RenderingServer.frame_pre_draw.is_connected(cutaway._move_grain), "no work left"
	)


func test_the_shaders_use_it_and_the_globals_are_off_in_the_project() -> void:
	for path in SHADERS:
		var text := FileAccess.get_file_as_string(path)
		assert_true(text.contains("tree_cutaway("), path)
		assert_true(text.contains("tree_cutaway_hides("), path)
	var foliage := FileAccess.get_file_as_string(SHADERS[0])
	assert_true(foliage.contains("TREE_CUTAWAY_STUMP"), "hidden trees leave stumps")
	var include := FileAccess.get_file_as_string(INCLUDE)
	for key: StringName in TreeCutaway.GLOBALS + [TreeCutaway.SHAPE]:
		var entry: Dictionary = ProjectSettings.get_setting("shader_globals/%s" % key, {})
		assert_eq(entry.get("type", ""), "vec4", key)
		assert_eq(entry.get("value"), Vector4.ZERO, key)
		assert_true(include.contains("global uniform vec4 %s;" % key), key)
	var grain: Dictionary = ProjectSettings.get_setting("shader_globals/%s" % TreeCutaway.GRAIN, {})
	assert_eq(grain.get("type", ""), "float")
	assert_true(include.contains("global uniform float %s;" % TreeCutaway.GRAIN))


## TIME in the cutaway of the fragment shaders cost 20 to 110 draws a view with no unit open.
func test_the_dissolve_does_not_use_time() -> void:
	for path in SHADERS + [INCLUDE]:
		for line in FileAccess.get_file_as_string(path).split("\n"):
			if line.contains("tree_cutaway") and not line.strip_edges().begins_with("//"):
				assert_true(not line.contains("TIME"), "%s: %s" % [path, line])
