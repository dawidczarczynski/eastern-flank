extends TestCase

const SPECIES: Array[StringName] = [&"pine", &"spruce", &"birch", &"oak", &"alder"]


func _arrays(mesh: ArrayMesh, part: int) -> Array:
	return TreeMeshes.part_arrays(mesh, part)


func _cards(mesh: ArrayMesh) -> int:
	var indices: PackedInt32Array = _arrays(mesh, TreeMeshes.PART_LEAVES)[Mesh.ARRAY_INDEX]
	return indices.size() / 6


func test_at_least_three_variants() -> void:
	assert_true(TreeMeshes.VARIANTS >= 3)
	for species in SPECIES:
		assert_true(TreeMeshes.species().has(species), "species %s" % species)


func test_deterministic_and_variants_differ() -> void:
	for species in SPECIES:
		var verts: Array[PackedVector3Array] = []
		for variant in 3:
			var a: PackedVector3Array = _arrays(TreeMeshes.build(species, variant), 1)[
				Mesh.ARRAY_VERTEX
			]
			var b: PackedVector3Array = _arrays(TreeMeshes.build(species, variant), 1)[
				Mesh.ARRAY_VERTEX
			]
			assert_true(a == b, "%s %d deterministic" % [species, variant])
			verts.append(a)
		assert_true(verts[0] != verts[1], "%s 0 != 1" % species)
		assert_true(verts[1] != verts[2], "%s 1 != 2" % species)
		assert_true(verts[0] != verts[2], "%s 0 != 2" % species)


func test_one_surface_card_counts_and_sizes() -> void:
	for species in SPECIES:
		var conifer := TreeSpecies.is_conifer(species)
		for variant in 3:
			var mesh := TreeMeshes.lod0(species, variant)
			assert_eq(mesh.get_surface_count(), 1, "bark and leaves in one draw")
			var cards := _cards(mesh)
			var lo := 40 if conifer else 60
			var hi := 100 if conifer else 120
			assert_true(cards >= lo and cards <= hi, "%s %d cards %d" % [species, variant, cards])
			var verts: PackedVector3Array = _arrays(mesh, TreeMeshes.PART_LEAVES)[Mesh.ARRAY_VERTEX]
			assert_eq(verts.size(), cards * 4, "4 vertices per card")
			for c in cards:
				for edge: Vector3 in [
					verts[c * 4 + 1] - verts[c * 4], verts[c * 4 + 3] - verts[c * 4]
				]:
					var size := edge.length()
					if size < 0.04 - 1e-4 or size > 0.07 + 1e-4:
						_fail("%s %d card size %f" % [species, variant, size])
						return


func test_leaf_normals_point_out_of_the_crown_and_are_unit() -> void:
	for species in SPECIES:
		for variant in 3:
			var mesh := TreeMeshes.lod0(species, variant)
			var center: Vector3 = TreeMeshes.shape(species, variant)["crown_center"]
			var arrays := _arrays(mesh, TreeMeshes.PART_LEAVES)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var outward := 0
			for i in verts.size():
				if normals[i].dot(verts[i] - center) > 0.0:
					outward += 1
			assert_true(
				outward >= 0.95 * verts.size(),
				"%s %d outward %d/%d" % [species, variant, outward, verts.size()]
			)
			for s in 2:
				for n: Vector3 in _arrays(mesh, s)[Mesh.ARRAY_NORMAL]:
					if absf(n.length() - 1.0) > 1e-3:
						_fail("%s %d normal length %f" % [species, variant, n.length()])
						return


func test_trunk_is_closed_inside_the_crown_and_base_at_zero() -> void:
	for species in SPECIES:
		for variant in 3:
			var mesh := TreeMeshes.lod0(species, variant)
			var top: Vector3 = TreeMeshes.shape(species, variant)["trunk_top"]
			var bark: PackedVector3Array = _arrays(mesh, TreeMeshes.PART_BARK)[Mesh.ARRAY_VERTEX]
			var leaves: PackedVector3Array = _arrays(mesh, TreeMeshes.PART_LEAVES)[
				Mesh.ARRAY_VERTEX
			]
			var has_cap := false
			var min_y := INF
			for v in bark:
				min_y = minf(min_y, v.y)
				if v.is_equal_approx(top):
					has_cap = true
			assert_true(has_cap, "%s %d cap centre vertex" % [species, variant])
			assert_true(absf(min_y) <= 0.001, "%s %d base %f" % [species, variant, min_y])
			var leaf_lo := INF
			var leaf_hi := -INF
			for v in leaves:
				leaf_lo = minf(leaf_lo, v.y)
				leaf_hi = maxf(leaf_hi, v.y)
			assert_true(top.y < leaf_hi, "%s %d trunk below the crown top" % [species, variant])
			assert_true(top.y > leaf_lo, "%s %d trunk above the lowest card" % [species, variant])
			var height := mesh.get_aabb().size.y
			assert_true(
				height >= 0.2 and height <= 0.35, "%s %d height %f" % [species, variant, height]
			)


func test_vertex_colours() -> void:
	for species in SPECIES:
		for variant in 3:
			var mesh := TreeMeshes.lod0(species, variant)
			for s in 2:
				for c: Color in _arrays(mesh, s)[Mesh.ARRAY_COLOR]:
					var ok := (
						c.r >= 0.0
						and c.r <= 1.0
						and c.g >= 0.0
						and c.g < 1.0
						and c.b == (1.0 if s == TreeMeshes.PART_LEAVES else 0.0)
					)
					if not ok:
						_fail("%s %d part %d colour %s" % [species, variant, s, c])
						return


func test_triangle_budgets() -> void:
	for species in SPECIES:
		var total := 0
		for variant in 3:
			var tris := TreeMeshes.triangle_count(TreeMeshes.lod0(species, variant))
			assert_true(tris <= 400, "%s %d LOD0 %d" % [species, variant, tris])
			total += tris
		var average := total / 3.0
		var lod1 := TreeMeshes.triangle_count(TreeMeshes.lod1(species))
		assert_true(lod1 <= 250, "%s LOD1 %d" % [species, lod1])
		assert_true(lod1 <= 0.6 * average, "%s LOD1 %d vs LOD0 avg %f" % [species, lod1, average])
		print("  %s: LOD0 avg %.0f, LOD1 %d triangles" % [species, average, lod1])


## The lite mesh (TASK-248, the forest's middle distance): a coarser bark, every other leaf card
## (and the last) at LITE_CARD_SCALE x the size, so the leaf area and the crown's extent stay; the
## bark / leaf split is kept for part_arrays.
func test_lite_keeps_the_bark_and_half_the_cards_at_the_same_leaf_area() -> void:
	for species in TreeMeshes.species():
		for variant in TreeMeshes.VARIANTS:
			var full := TreeMeshes.lod0(species, variant)
			var lite := TreeMeshes.lite(species, variant)
			var bark := TreeMeshes.part_arrays(full, TreeMeshes.PART_BARK)
			var lite_bark := TreeMeshes.part_arrays(lite, TreeMeshes.PART_BARK)
			var bark_tris: int = (bark[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			var lite_bark_tris: int = (lite_bark[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			assert_true(lite_bark_tris < bark_tris, "%s %d bark" % [species, variant])
			# The same trunk height (the coarser trunk ends where the LOD0 one does).
			var top := 0.0
			var lite_top := 0.0
			for v: Vector3 in bark[Mesh.ARRAY_VERTEX]:
				top = maxf(top, v.y)
			for v: Vector3 in lite_bark[Mesh.ARRAY_VERTEX]:
				lite_top = maxf(lite_top, v.y)
			assert_true(is_equal_approx(top, lite_top), "%s %d trunk top" % [species, variant])
			var leaves := TreeMeshes.part_arrays(full, TreeMeshes.PART_LEAVES)
			var lite_leaves := TreeMeshes.part_arrays(lite, TreeMeshes.PART_LEAVES)
			var cards: int = (leaves[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 6
			var lite_cards: int = (lite_leaves[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 6
			var kept := (cards + TreeMeshes.LITE_CARD_STRIDE - 1) / TreeMeshes.LITE_CARD_STRIDE
			if (cards - 1) % TreeMeshes.LITE_CARD_STRIDE != 0:
				kept += 1
			assert_eq(lite_cards, kept, "%s %d cards" % [species, variant])
			var area := _leaf_area(leaves)
			var lite_area := _leaf_area(lite_leaves)
			assert_true(
				absf(lite_area / area - 1.0) < 0.12,
				"%s %d area %f" % [species, variant, lite_area / area]
			)
			var box := full.get_aabb()
			var lite_box := lite.get_aabb()
			assert_true(lite_box.size.y < box.size.y * 1.1, "%s %d height" % [species, variant])
			assert_true(lite_box.size.x < box.size.x * 1.2, "%s %d width" % [species, variant])
			print(
				(
					"  %s %d: LOD0 %d, lite %d triangles"
					% [
						species,
						variant,
						TreeMeshes.triangle_count(full),
						TreeMeshes.triangle_count(lite)
					]
				)
			)


static func _leaf_area(arrays: Array) -> float:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var total := 0.0
	for t in indices.size() / 3:
		var a := vertices[indices[t * 3]]
		var b := vertices[indices[t * 3 + 1]]
		var c := vertices[indices[t * 3 + 2]]
		total += (b - a).cross(c - a).length() * 0.5
	return total


func test_lod1_has_bark_and_crown_parts_in_one_surface() -> void:
	for species in SPECIES:
		var mesh := TreeMeshes.lod1(species)
		assert_eq(mesh.get_surface_count(), 1)
		for c: Color in _arrays(mesh, TreeMeshes.PART_BARK)[Mesh.ARRAY_COLOR]:
			assert_eq(c.b, 0.0)
			break
		for c: Color in _arrays(mesh, TreeMeshes.PART_LEAVES)[Mesh.ARRAY_COLOR]:
			assert_eq(c.b, 1.0)
			break


func test_lod2_is_a_coarser_lod1() -> void:
	for species in SPECIES:
		var lod1 := TreeMeshes.triangle_count(TreeMeshes.lod1(species))
		var lod2 := TreeMeshes.triangle_count(TreeMeshes.lod2(species))
		assert_true(lod2 < lod1, "%s LOD2 %d < LOD1 %d" % [species, lod2, lod1])
		assert_true(lod2 <= 70, "%s LOD2 %d" % [species, lod2])
		var a := TreeMeshes.lod1(species).get_aabb()
		var b := TreeMeshes.lod2(species).get_aabb()
		assert_true(absf(a.size.y - b.size.y) < 0.2 * a.size.y, "%s same height" % species)
	var first := TreeMeshes.lod2(&"oak")
	assert_true(first == TreeMeshes.lod2(&"oak"), "cached")


func test_meshes_are_cached() -> void:
	var first := TreeMeshes.lod0(&"oak", 1)
	assert_true(first == TreeMeshes.lod0(&"oak", 1))
	var simple := TreeMeshes.lod1(&"pine")
	assert_true(simple == TreeMeshes.lod1(&"pine"))


## Small bare twigs on the trunk below the crown (deciduous trees and pines; not spruce, scrub):
## bark triangles beyond the trunk and the main branches, all under the crown and near the trunk.
func test_trees_have_small_twigs_below_the_crown() -> void:
	for species: StringName in [&"pine", &"birch", &"oak", &"alder"]:
		for variant in TreeMeshes.VARIANTS:
			var mesh := TreeMeshes.lod0(species, variant)
			var bark := _arrays(mesh, TreeMeshes.PART_BARK)
			var shape := TreeMeshes.shape(species, variant)
			var low := 0.0
			var vertices: PackedVector3Array = bark[Mesh.ARRAY_VERTEX]
			var twig_tips := 0
			var crown_min: Vector3 = shape["crown_min"]
			for v in vertices:
				if v.y > 0.03 and v.y < crown_min.y and Vector2(v.x, v.z).length() > 0.012:
					twig_tips += 1
					low = maxf(low, Vector2(v.x, v.z).length())
			assert_true(twig_tips >= 8, "%s %d: %d twig vertices" % [species, variant, twig_tips])
			assert_true(low < 0.07, "%s %d: twigs stay slim (%f)" % [species, variant, low])
