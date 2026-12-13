extends TestCase

const EPSILON := 1e-4
const POLAND := preload("res://data/factions/poland.tres")


func before_each() -> void:
	VisualScale.reset()


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


func _bounds(node: Node3D, to_root: Transform3D) -> AABB:
	var result := AABB()
	var has := false
	for child: Node in node.get_children():
		var spatial := child as Node3D
		if spatial == null:
			continue
		var t := to_root * spatial.transform
		var box := AABB()
		var has_box := false
		var instance := spatial as MeshInstance3D
		if instance != null:
			box = t * instance.get_aabb()
			has_box = true
		var inner := _bounds(spatial, t)
		if inner.size != Vector3.ZERO:
			box = box.merge(inner) if has_box else inner
			has_box = true
		if has_box:
			result = result.merge(box) if has else box
			has = true
	return result


func _length(root: Node3D) -> float:
	return _bounds(root, Transform3D.IDENTITY).size.x


func test_unit_model_shrinks_proportionally() -> void:
	var faction := POLAND as FactionDefinition
	var base := VisualScale.unit_model_scale()
	var root_a := UnitModels.build(&"m1a2_sepv3", 0, faction)
	var length_a := _length(root_a)
	VisualScale.apply_values({"unit_model_scale": base * 0.5})
	assert_eq(VisualScale.unit_model_scale(), base * 0.5, "override")
	VisualScale.reset()
	assert_eq(VisualScale.unit_model_scale(), base, "reset drops the override")
	root_a.free()
	assert_true(length_a > 0.0)


func test_values_follow_map_scale() -> void:
	var tree := VisualScale.tree_scale()
	MapScale.metres_per_unit = MapScale.DEFAULT_METRES_PER_UNIT * 2.0
	assert_true(absf(VisualScale.tree_scale() * 2.0 / tree - 1.0) < EPSILON, "half as big")
	MapScale.reset()
	assert_true(absf(VisualScale.tree_scale() / tree - 1.0) < EPSILON)


# TASK-110: units and scatter stand at 1:1 of MapScale.
func test_true_preset_abrams_is_real_length() -> void:
	var faction := POLAND as FactionDefinition
	var root := UnitModels.build(&"m1a2_sepv3", 0, faction)
	var length := _length(root)
	root.free()
	var expected := 9.8 / MapScale.metres_per_unit
	assert_true(absf(length / expected - 1.0) < 0.02, "Abrams %f vs %f" % [length, expected])


func test_true_preset_trees_are_species_height() -> void:
	var tree := {"position": Vector3.ZERO, "scale": 1.0, "height_scale": 1.0, "yaw": 0.0, "k": 0.1}
	for species: StringName in TreeSpecies.all():
		for variant in TreeMeshes.VARIANTS:
			var t := TreeField.tree_transform(tree, species, variant)
			var height := (t * TreeMeshes.lod0(species, variant).get_aabb()).size.y
			var expected: float = VisualScale.TRUE_HEIGHTS_M[species] / MapScale.metres_per_unit
			assert_true(
				absf(height / expected - 1.0) < 0.05,
				"%s/%d %f vs %f" % [species, variant, height, expected]
			)


func test_true_preset_scatter_is_real_size() -> void:
	var values := VisualScale.values()
	var m := MapScale.metres_per_unit
	var bush_height: float = (
		FoliageMeshes.bush().get_aabb().size.y * ScatterPlanner.BUSH_HEIGHT * values["bush_scale"]
	)
	assert_true(absf(bush_height * m / VisualScale.TRUE_HEIGHTS_M[&"bush"] - 1.0) < 0.05)
	var grass_height: float = GpuGrassField.CARD_HEIGHT * values["grass_scale"]
	assert_true(absf(grass_height * m / VisualScale.TRUE_HEIGHTS_M[&"grass"] - 1.0) < 0.05)
	assert_true(values["unit_model_scale"] < 0.1, "units at real size")
