extends TestCase
## The lakes of the battle look (TASK-317e): SceneWater, WaterMirror, the reed belts and the
## globals. LOW has none of them. Jetties and stones: test_scene_shore.gd.

const REEDS := "res://assets/shaders/scene_reeds.gdshaderinc"


func after_each() -> void:
	SceneGround.apply(null)
	MapScale.reset()


func test_only_the_scene_look_has_the_lakes() -> void:
	assert_eq(SceneGround.water(), null, "LOW")
	SceneGround.apply(SceneLook.shipped())
	assert_true(SceneGround.water() != null, "the battle look")
	assert_eq(SceneGround.water().problem(), "")
	SceneGround.apply(null)
	assert_eq(SceneGround.water(), null, "LOW after the battle look")


func test_bad_water_data_is_named() -> void:
	var water := SceneWater.new()
	water.clear_m = Vector2(4.0, 2.0)
	assert_true(water.problem().contains("clear_m"))
	water = SceneWater.new()
	water.wet_m = Vector2(2.0, 1.0)
	assert_true(water.problem().contains("wet_m"))
	water = SceneWater.new()
	water.mirror_scale = 2.0
	assert_true(water.problem().contains("mirror_scale"))


func test_the_globals_are_registered_and_the_mirror_is_off() -> void:
	for key in ["mood_cloud_shift", "mood_camera", "scene_mirror_level"]:
		assert_true(ProjectSettings.has_setting("shader_globals/" + key), key)
	var level: Dictionary = ProjectSettings.get_setting("shader_globals/scene_mirror_level")
	assert_eq(float(level["value"]), WaterMirror.NO_LEVEL)


## What the mirrored camera sees of a point is what the eye sees of its mirror image, upside down.
func test_the_mirrored_camera_sees_the_mirror_image() -> void:
	var eye := Transform3D(Basis.from_euler(Vector3(-0.4, 0.7, 0.0)), Vector3(3.0, 5.0, 2.0))
	var level := 1.5
	var mirror := WaterMirror.mirrored(eye, level)
	assert_true(is_equal_approx(mirror.basis.determinant(), 1.0), "front faces stay front faces")
	for p: Vector3 in [Vector3(1, 2, -4), Vector3(-6, 1.7, -9), Vector3(0, 4, 0)]:
		var image := Vector3(p.x, 2.0 * level - p.y, p.z)
		var seen := mirror.affine_inverse() * p
		var wanted := eye.affine_inverse() * image
		assert_true(
			seen.is_equal_approx(wanted * Vector3(1.0, -1.0, 1.0)), "%s %s" % [seen, wanted]
		)


func test_the_mirror_takes_the_nearest_lake_in_view_and_keeps_it() -> void:
	var lakes: Array[AABB] = [
		AABB(Vector3(10, 0, 0), Vector3(2, 0, 2)), AABB(Vector3(-12, 0, 0), Vector3(2, 0, 2))
	]
	var all: Array[Plane] = []
	var camera := Vector3(1, 1, 1)
	assert_eq(WaterMirror.pick(lakes, camera, all, 50.0, -1), 0, "the nearest")
	assert_eq(WaterMirror.pick(lakes, Vector3(-1, 1, 1), all, 50.0, 0), 0, "kept while alike")
	assert_eq(WaterMirror.pick(lakes, Vector3(-9, 1, 1), all, 50.0, 0), 1, "much nearer")
	assert_eq(WaterMirror.pick(lakes, camera, all, 3.0, 0), -1, "too far")
	var left: Array[Plane] = [Plane(Vector3(1, 0, 0), 0.0)]  # what is at x > 0 is out of view
	assert_eq(WaterMirror.pick(lakes, camera, left, 50.0, -1), 1, "out of view")
	assert_eq(WaterMirror.pick(lakes, Vector3(0, -1, 0), all, 50.0, -1), -1, "under the water")


## A pond of 80 m 630 m away seen from 29 m up is a line: no mirror; the town lake from 400 m has
## one.
func test_a_lake_that_is_a_line_in_the_view_gets_no_mirror() -> void:
	var all: Array[Plane] = []
	var pond: Array[AABB] = [AABB(Vector3(628, 0, 0), Vector3(82, 0, 84))]
	var least := WaterMirror.LEAST_SEEN
	assert_eq(WaterMirror.pick(pond, Vector3(0, 29, 40), all, 900.0, -1, least), -1)
	assert_eq(WaterMirror.pick(pond, Vector3(0, 400, 40), all, 900.0, -1, least), 0)
	assert_eq(WaterMirror.pick(pond, Vector3(600, 29, 40), all, 900.0, -1, least), 0, "close by")


func test_the_sun_gets_its_layer_back() -> void:
	var battle := Node.new()
	var sun := DirectionalLight3D.new()
	battle.add_child(sun)
	var mirror := WaterMirror.new()
	mirror.take_suns(battle)
	assert_eq(sun.layers, WaterMirror.SUN_LAYER_MASK)
	mirror.return_suns()
	assert_eq(sun.layers, 1)
	mirror.free()
	battle.free()


## The portraits have a world of their own: their light is not the battle's.
func test_a_sun_of_another_world_is_left_alone() -> void:
	var battle := Node.new()
	var picture := SubViewport.new()
	picture.own_world_3d = true
	var lamp := DirectionalLight3D.new()
	picture.add_child(lamp)
	battle.add_child(picture)
	var mirror := WaterMirror.new()
	mirror.take_suns(battle)
	assert_eq(lamp.layers, 1)
	mirror.free()
	battle.free()


## The shipped look with the planar mirror switched on.
static func _mirrored_look() -> SceneLook:
	var look := SceneLook.shipped().duplicate() as SceneLook
	look.water = look.water.duplicate() as SceneWater
	look.water.mirror_scale = 0.33
	return look


## The mirror ships switched off (room in the sampler heap, ADR 0052): nothing of it is made.
func test_the_shipped_look_has_no_planar_mirror() -> void:
	SceneGround.apply(SceneLook.shipped())
	assert_eq(SceneGround.water().mirror_scale, 0.0)
	assert_eq(WaterMirror.seen_layers(), 0)


## Only what asks for it is mirrored, and only with the mirror on.
func test_what_the_lakes_show() -> void:
	assert_eq(WaterMirror.seen_layers(), 0, "LOW")
	SceneGround.apply(_mirrored_look())
	assert_eq(WaterMirror.seen_layers(), WaterMirror.SEEN_LAYER_MASK)


func test_no_mirror_without_a_big_enough_lake() -> void:
	var parent := Node3D.new()
	var water := WaterTerrain.new()
	water.network = WaterNetwork.new()
	assert_eq(WaterMirror.add_to(parent, water), null, "LOW")
	SceneGround.apply(_mirrored_look())
	assert_eq(WaterMirror.add_to(parent, null), null, "no water")
	assert_eq(WaterMirror.add_to(parent, water), null, "no lake")
	assert_eq(parent.get_child_count(), 0)
	parent.free()


## A tree over the top edge of the picture is seen upside down in the lake: the scatter keeps it.
func test_the_scatter_keeps_what_the_lake_shows() -> void:
	var eye := Transform3D(Basis.from_euler(Vector3(-0.5, 0.0, 0.0)), Vector3(0.0, 10.0, 0.0))
	var planes := ScatterCull.planes_from(eye, 40.0, 1.6, 0.05, 1000.0)
	var wider := ScatterCull.with_mirror(planes, 6.0)
	var missed := 0
	for x in range(-60, 61, 4):
		for z in range(5, 80, 3):
			var tree := Vector3(x, 5.0, -z)
			var image := Vector3(x, -5.0, -z)
			if ScatterCull.in_view(image, 0.1, Vector3.ZERO, planes):
				assert_true(ScatterCull.in_view(tree, 0.1, Vector3.ZERO, wider), "%s" % tree)
				missed += 0 if ScatterCull.in_view(tree, 0.1, Vector3.ZERO, planes) else 1
			if ScatterCull.in_view(tree, 0.1, Vector3.ZERO, planes):
				assert_true(ScatterCull.in_view(tree, 0.1, Vector3.ZERO, wider), "never fewer")
	assert_true(missed > 5, "%d trees the picture's own planes would drop" % missed)


func test_the_reed_belt() -> void:
	assert_eq(ShoreField.scene_reed_share(0.0, 0.05, 1.0, 1.0, 1.0), 0.0, "dry land")
	assert_eq(ShoreField.scene_reed_share(0.3, 0.3, 1.0, 1.0, 1.0), 0.0, "a steep shore")
	assert_eq(ShoreField.scene_reed_share(0.3, 0.05, -1.0, 1.0, 1.0), 0.0, "a bay without reeds")
	assert_eq(ShoreField.scene_reed_share(1.2, 0.05, 1.0, 1.0, 1.0), 0.0, "deep water")
	assert_true(ShoreField.scene_reed_share(0.1, 0.05, 1.0, 1.0, 0.0) > 0.9, "dense at the bank")
	var last := 1.0
	for depth in [0.1, 0.4, 0.7, 0.9, 1.1]:
		var share := ShoreField.scene_reed_share(depth, 0.05, 1.0, 1.0, 0.0)
		assert_true(share <= last, "thinner into the water at %f" % depth)
		last = share


## Where a bay ends and how a clump moves the belt's end.
func test_the_bays_and_clumps_of_the_reeds() -> void:
	assert_eq(ShoreField.scene_reed_share(0.1, 0.05, -0.45, 1.0, 1.0), 0.0, "still a bay")
	assert_true(ShoreField.scene_reed_share(0.1, 0.05, -0.2, 1.0, 1.0) > 0.0, "its edge")
	var full := ShoreField.scene_reed_share(0.4, 0.05, 0.05, 1.0, 0.0)
	assert_eq(ShoreField.scene_reed_share(0.4, 0.05, 1.0, 1.0, 0.0), full, "past the edge: whole")
	# A gap between clumps ends at 0.25 m of water, a clump at 1.15 m.
	assert_true(ShoreField.scene_reed_share(0.2, 0.05, 1.0, -1.0, 1.0) > 0.0)
	assert_eq(ShoreField.scene_reed_share(0.26, 0.05, 1.0, -1.0, 1.0), 0.0)
	assert_true(ShoreField.scene_reed_share(1.0, 0.05, 1.0, 1.0, 1.0) > 0.0)
	assert_eq(ShoreField.scene_reed_share(1.16, 0.05, 1.0, 1.0, 1.0), 0.0)


## The numbers of the two formulas, in order.
func test_the_reed_twins_have_the_same_formula() -> void:
	var shader := FileAccess.get_file_as_string(REEDS)
	var script := FileAccess.get_file_as_string("res://src/presentation/shore_field.gd")
	var in_shader := _steps(shader.substr(shader.find("float scene_reed_share(")))
	var in_script := _steps(script.substr(script.find("func scene_reed_share(")))
	assert_eq(in_shader.size(), 3)
	assert_eq(in_shader, in_script)


## The edges of the first three smoothsteps of `code`.
static func _steps(code: String) -> PackedStringArray:
	var out := PackedStringArray()
	for found in RegEx.create_from_string("smoothstep\\(([-0-9.]+, [-0-9.]+),").search_all(code):
		if out.size() < 3:
			out.append(found.get_string(1))
	return out


func test_the_reed_shader_has_the_same_numbers() -> void:
	var text := FileAccess.get_file_as_string(REEDS)
	var end := ShoreField.SCENE_REED_END_M
	assert_true(text.contains("SCENE_REED_END_M = vec2(%.2f, %.2f)" % [end.x, end.y]))
	assert_true(text.contains("SCENE_REED_SLOPE = %.3f;" % ShoreField.SCENE_REED_MAX_SLOPE))


func test_no_reeds_round_a_jetty() -> void:
	var field := ShoreField.new()
	field.size = Vector2i(20, 20)
	field.texel_m = 1.0
	field.rect_m = Rect2(0, 0, 20, 20)
	field.data.resize(800)
	field.data.fill(200)
	field.block_segments(PackedVector4Array([Vector4(5, 10, 15, 10)]), 3.0)
	assert_eq(field.data[(10 * 20 + 10) * 2], 0, "under the deck")
	assert_eq(field.data[(12 * 20 + 10) * 2], 0, "beside it")
	assert_eq(field.data[(15 * 20 + 10) * 2], 200, "farther off")
	assert_eq(field.data[(10 * 20 + 1) * 2], 200, "behind its start")


## The lake of LOW keeps its shader; the battle look has its own.
func test_high_keeps_its_lake_shader() -> void:
	var shipped := load("res://assets/shaders/terrain.gdshader") as Shader
	assert_eq(SceneGround.shader_of(shipped), shipped)
	var names := shipped.get_shader_uniform_list().map(
		func(u: Dictionary) -> String: return u["name"]
	)
	assert_false(names.has("scene_shore"), "no shore in LOW's ground")
	SceneGround.apply(SceneLook.shipped())
	var variant := SceneGround.shader_of(shipped)
	names = variant.get_shader_uniform_list().map(func(u: Dictionary) -> String: return u["name"])
	assert_true(names.has("scene_shore"), "the battle look's ground compiles with the shore")
