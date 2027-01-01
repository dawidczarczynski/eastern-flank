extends TestCase
## The ground, streets, plants and paths of the battle look (TASK-317c): SceneLook, SceneGround,
## SceneTrees, SceneTreeMeshes. LOW has none of them. What grows where: test_scene_places.gd.

const Green := preload("res://tests/unit/test_town_green.gd")
const Paving := preload("res://tests/unit/test_town_paving.gd")
const Trees := preload("res://tests/unit/test_town_trees.gd")
const Mantle := preload("res://tests/unit/test_forest_mantle.gd")
const GROUND := TownGroundRules.Ground
const LUMA := Vector3(0.2126, 0.7152, 0.0722)
const SEED := 20240518


func after_each() -> void:
	SceneGround.apply(null)
	SceneTrees.use(false)
	TownGreenRules.use(null)
	LookPreset.set_mood({})
	Paving._alive.clear()
	VisualScale.reset()
	MapScale.reset()


static func scene() -> TownGreenRules:
	return SceneLook.shipped().town_green


static func luma(c: Color) -> float:
	return Vector3(c.r, c.g, c.b).dot(LUMA)


func test_every_level_but_low_has_the_scene_look() -> void:
	for level: int in GraphicsQuality.Level.values():
		var features := GraphicsQuality.features(level)
		var wanted := level != GraphicsQuality.Level.LOW
		assert_eq(features.get("scene_look", false), wanted, "level %d" % level)


func test_the_globals_are_registered_and_off_before_a_battle() -> void:
	for key: StringName in SceneGround.values_of(SceneLook.shipped()):
		var entry: Dictionary = ProjectSettings.get_setting("shader_globals/%s" % key, {})
		assert_eq(entry.get("type", ""), "float" if key == SceneGround.LEAF else "vec4", key)
	var tone: Dictionary = ProjectSettings.get_setting("shader_globals/scene_ground_tone")
	assert_eq((tone["value"] as Vector4).w, 0.0)
	var street: Dictionary = ProjectSettings.get_setting("shader_globals/scene_street")
	assert_eq(street["value"], Vector4(1, 1, 0, 0))
	var off := SceneGround.values_of(null)
	assert_eq((off[SceneGround.TONE] as Vector4).w, 0.0)
	assert_eq(off[SceneGround.STREET], street["value"])
	var leaf: Dictionary = ProjectSettings.get_setting("shader_globals/scene_leaf_specular")
	assert_eq(leaf["value"], 0.5, "the engine's default")
	assert_eq(off[SceneGround.LEAF], 0.5)


func test_the_moods_light_the_units() -> void:
	MapScale.apply_map_id(&"suwalki_tactical")
	var off := SceneGround.unit_values(null)
	for key: StringName in off:
		var entry: Dictionary = ProjectSettings.get_setting("shader_globals/%s" % key, {})
		assert_eq(entry.get("type", ""), "vec4", key)
	assert_eq((off[SceneGround.UNIT_LIGHT] as Vector4).x, 0.0)
	for mood_name in BattleMood.NAMES:
		var mood := BattleMood.load_named(mood_name)
		assert_eq(mood.problem(), "", mood_name)
		var values := SceneGround.unit_values(mood)
		var reach: Vector4 = values[SceneGround.UNIT_REACH]
		assert_true(is_equal_approx(reach.x * MapScale.metres_per_unit, mood.unit_light_from_m))
		assert_true(is_equal_approx(reach.y * MapScale.metres_per_unit, mood.unit_light_full_m))
		var light: Vector4 = values[SceneGround.UNIT_LIGHT]
		assert_true(is_equal_approx(light.x, mood.unit_light), mood_name)
	MapScale.reset()


## The crop cards' vertex shader pays even for a branch it does not take: the battle look has its
## own build.
func test_only_the_battle_look_compiles_the_ground_colours_into_the_crops() -> void:
	var shader := CropFarBand.SHADER
	assert_false(_reads_the_ground_colours(shader))
	assert_eq(SceneGround.shader_of(shader), shader, "LOW's own")
	SceneGround.apply(SceneLook.shipped())
	var variant := SceneGround.shader_of(shader)
	assert_true(variant != shader)
	assert_eq(SceneGround.shader_of(shader), variant, "made once")
	assert_true(variant.code.begins_with(SceneGround.DEFINE + "shader_type spatial;"))
	# By name, not against the shipped list: test_look_study patches an include of this process.
	var names := variant.get_shader_uniform_list().map(
		func(u: Dictionary) -> String: return u["name"]
	)
	assert_true(names.has("crop_far_card") and names.has("card"), "it compiles")
	SceneGround.apply(null)
	assert_eq(SceneGround.shader_of(shader), shader, "LOW after the battle look")


## Whether the crop card code of `shader` asks for the ground colours without a define.
func _reads_the_ground_colours(shader: Shader) -> bool:
	assert_true(shader.code.contains("crop_card.gdshaderinc"))
	var text := FileAccess.get_file_as_string("res://assets/shaders/crop_card.gdshaderinc")
	var depth := 0
	for line in text.split("\n"):
		if line.begins_with("#ifdef SCENE_LOOK"):
			depth += 1
		elif line.begins_with("#endif") and depth > 0:
			depth -= 1
		elif depth == 0 and line.contains("scene_"):
			return true
	return false


func test_bright_yellow_ground_turns_dark_and_green_or_brown() -> void:
	var look := SceneLook.shipped()
	var straw := Color(0.42, 0.33, 0.13)
	var toned := look.ground_tone(straw)
	assert_true(luma(toned) < 0.4 * luma(straw), "%f" % luma(toned))
	assert_true(toned.r / toned.b < straw.r / straw.b, "less yellow")
	var dark := Color(0.05, 0.07, 0.03)
	var kept := luma(look.ground_tone(dark)) / luma(dark)
	assert_true(kept > luma(toned) / luma(straw), "dark ground is darkened less")
	var grey := look.ground_tone(Color(0.2, 0.2, 0.2))
	assert_true(is_equal_approx(grey.r, grey.b), "grey stays grey")


func test_the_species_of_the_towns_are_pinned() -> void:
	var table := scene()
	assert_eq(table.problem(), "")
	# Cumulative birch, oak (oak and lime), alder (alder and aspen), spruce; the rest is pine.
	var shares := {
		TownGreenRules.Habitat.ESTATE: Vector4(0.35, 0.9, 1.0, 1.0),
		TownGreenRules.Habitat.PARK: Vector4(0.2, 0.75, 0.85, 0.95),
		TownGreenRules.Habitat.GARDEN: Vector4(0.15, 0.85, 0.9, 1.0),
	}
	for habitat: int in shares:
		assert_true(table.tree_shares_by_habitat[habitat].is_equal_approx(shares[habitat]))
	assert_true(SceneTreeMeshes.VARIANT_SHAPES.has(&"oak2"), "the lime")
	assert_true(SceneTreeMeshes.VARIANT_SHAPES.has(&"alder2"), "the aspen")
	var kinds := table.scrub_kinds_by_habitat[TownGreenRules.Habitat.WASTE]
	assert_true(kinds.x < kinds.y and kinds.y < kinds.z, "low bushes, hazel and willow")


func test_no_town_tree_stands_on_a_house_a_street_or_paving() -> void:
	var houses := Green.hamlet(Rect2(20, 20, 90, 200))
	var street := Paving.street(2)
	var green := Green.green_of(
		Paving.Town.new().fill(Rect2(0, 0, 250, 250), 4), [street], houses, scene()
	)
	var rules := Trees.rules_of(green)
	var trees := Trees.trees_in(rules, Rect2(0, 0, 250, 250))
	assert_true(trees.size() > 100, "%d trees" % trees.size())
	for tree in trees:
		var at: Vector3 = tree["position"]
		var p := Vector2(at.x, at.z) * MapScale.metres_per_unit
		for house: Rect2 in houses:
			assert_false(house.grow(2.0).has_point(p), "%s in a house" % p)
		assert_true(absf(p.y - 128.0) > 4.0 or p.x < 6.0 or p.x > 250.0, "%s on the street" % p)


func test_the_scene_table_is_active_only_while_it_is_used() -> void:
	assert_eq(TownGreenRules.active(), TownGreenRules.shipped())
	TownGreenRules.use(scene())
	assert_eq(TownGreenRules.active(), scene())
	TownGreenRules.use(null)
	assert_eq(TownGreenRules.active(), TownGreenRules.shipped())
	assert_eq(TownGreenRules.shipped().lawn_scrub, 0.0, "LOW: no shrubs on lawns")
	assert_false(TownLawn.wanted(TownGreenRules.shipped()), "LOW: no tufts")


func test_the_forest_edge_has_an_uneven_top_and_shrubs_before_it() -> void:
	LookPreset.set_mood(SceneLook.shipped().look())
	var fill := Mantle._fill()
	var heights := PackedFloat32Array()
	var mean := 0.0
	for j in range(2, 150):
		for i in range(2, 150):
			var tree := fill.cell_tree(Vector2i(i, j))
			if tree.is_empty():
				continue
			var depth := (
				(Mantle.EDGE_X - (tree["position"] as Vector3).x) * MapScale.metres_per_unit
			)
			if depth < 30.0:
				heights.append(tree["height_scale"])
				mean += heights[heights.size() - 1]
	mean /= heights.size()
	var spread := 0.0
	for h in heights:
		spread += (h - mean) * (h - mean)
	spread = sqrt(spread / heights.size()) / mean
	assert_true(heights.size() > 100 and spread >= 0.15, "%.3f of %d" % [spread, heights.size()])
	assert_true(float(LookPreset.vegetation()["shrub_edge_k"]) >= 2.0)
	LookPreset.set_mood({})
	assert_eq(float(LookPreset.vegetation()["shrub_edge_k"]), 1.0, "LOW as before")


func test_the_trees_are_deterministic_within_budget_and_scale() -> void:
	SceneTrees.use(true)
	for species: StringName in SceneTreeMeshes.SHAPES:
		var a := TreeMeshes.build(species, 1).surface_get_arrays(0)
		var b := TreeMeshes.build(species, 1).surface_get_arrays(0)
		assert_eq(a[Mesh.ARRAY_VERTEX], b[Mesh.ARRAY_VERTEX], species)
		var triangles := (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		assert_true(triangles <= 1400, "%s: %d triangles" % [species, triangles])
		var shape: Dictionary = SceneTreeMeshes.SHAPES[species]
		# The trunk of a 24 m tree is at most 1.1 m thick.
		var thick := float(shape["trunk"][0]) * 2.0 / float(shape["h"]) * 24.0
		assert_true(
			thick <= 1.1 or species in SceneTreeMeshes.LITTER_FREE, "%s %.2f m" % [species, thick]
		)


func test_dead_leaves_lie_under_the_crown_out_to_its_edge() -> void:
	SceneTrees.use(true)
	var arrays := TreeMeshes.build(&"oak", 0).surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var reach: float = SceneTreeMeshes.SHAPES[&"oak"]["reach"]
	var far := 0.0
	var count := 0
	for k in points.size():
		if absf(colours[k].b - SceneTreeMeshes.LITTER_MARK) < 0.01:
			count += 1
			assert_true(points[k].y < 0.002, "on the ground")
			far = maxf(far, Vector2(points[k].x, points[k].z).length())
	assert_eq(count, SceneTreeMeshes.LITTER_CARDS * 4)
	assert_true(far > reach * 0.95 and far <= reach * 1.25, "%.3f of %.3f" % [far, reach])


func test_lighter_meshes_cast_the_trees_shadows() -> void:
	SceneTrees.use(true)
	for species: StringName in [&"oak", &"spruce"]:
		var full := TreeMeshes.lod0(species, 1)
		var near := TreeMeshes.shade(species, 1, true)
		var lite := TreeMeshes.lite(species, 0)
		var far := TreeMeshes.shade(species, 0, false)
		var cards := func(mesh: ArrayMesh) -> int:
			var leaves := TreeMeshes.part_arrays(mesh, TreeMeshes.PART_LEAVES)
			return (leaves[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 6
		assert_true(cards.call(near) * 2 < cards.call(full), "%s near" % species)
		assert_true(cards.call(far) * 3 < cards.call(lite), "%s far" % species)
		for c: Color in near.surface_get_arrays(0)[Mesh.ARRAY_COLOR]:
			assert_true(absf(c.b - SceneTreeMeshes.LITTER_MARK) > 0.01, "litter casts no shadow")
		assert_true(absf(near.get_aabb().end.y / full.get_aabb().end.y - 1.0) < 0.1)
		assert_true(absf(far.get_aabb().end.y / lite.get_aabb().end.y - 1.0) < 0.1)
	SceneTrees.use(false)


func test_the_two_tree_sets_do_not_mix() -> void:
	var before := TreeMeshes.lod0(&"oak", 0).surface_get_arrays(0)
	SceneTrees.use(true)
	var rich := TreeMeshes.lod0(&"oak", 0).surface_get_arrays(0)
	assert_true(before[Mesh.ARRAY_VERTEX] != rich[Mesh.ARRAY_VERTEX])
	SceneTrees.use(false)
	var after := TreeMeshes.lod0(&"oak", 0).surface_get_arrays(0)
	assert_eq(before[Mesh.ARRAY_VERTEX], after[Mesh.ARRAY_VERTEX], "the shipped trees again")


func test_distant_leaf_cards_keep_their_cover() -> void:
	var image := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	image.fill(Color(1, 1, 1, 0))
	for y in 64:
		for x in 64:
			if (x / 3 + y / 3) % 3 == 0:
				image.set_pixel(x, y, Color(1, 1, 1, 1))
	var mips := SceneTrees.with_mipmaps(image)
	assert_true(mips.has_mipmaps())
	var wanted := SceneTrees._share(SceneTrees._alphas(image), 1.0)
	var small := mips.duplicate() as Image
	small.clear_mipmaps()
	var data := mips.get_data()
	var at := mips.get_mipmap_offset(2)
	var level := Image.create_from_data(
		16, 16, false, Image.FORMAT_RGBA8, data.slice(at, at + 16 * 16 * 4)
	)
	var kept := SceneTrees._share(SceneTrees._alphas(level), 1.0)
	assert_true(absf(kept - wanted) < 0.12, "%.2f of %.2f" % [kept, wanted])


## TASK-350: field parcels stay apart in brightness and hue; the ground beside them is as before.
func test_fields_keep_their_crops_apart() -> void:
	var look := SceneLook.shipped()
	var catalog := CropCatalog.load_default()
	var wheat := catalog.get_kind(&"wheat").colour.srgb_to_linear()
	var rape := catalog.get_kind(&"rape").colour.srgb_to_linear()
	var town := luma(look.ground_tone(rape)) / luma(look.ground_tone(wheat))
	var field := luma(look.ground_tone(rape, 1.0)) / luma(look.ground_tone(wheat, 1.0))
	assert_true(town < 1.2 and field > 1.3, "rape / wheat %.2f -> %.2f" % [town, field])
	assert_true(look.ground_tone(wheat, 0.0).is_equal_approx(look.ground_tone(wheat)))
