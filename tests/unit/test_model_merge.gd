extends TestCase
## Merged unit models (TASK-232, ADR 0037): ModelMerge keeps every pivot and anchor where the parts
## build has it, detaches what the pose code moves or hides, keeps its paints in step with their
## sources, falls back to separate parts beyond its limits and carries levels of detail; UnitView's
## hit flash / death fade reach the merged meshes through the paint shader, not an overlay pass.

const Fixtures := preload("res://tests/fixtures.gd")

const TANK := &"m1a2_sepv3"
const SQUAD := &"pl_mech_infantry"
const MLRS := &"homar_k"

var _nodes: Array[Node] = []


func after_each() -> void:
	for node in _nodes:
		if is_instance_valid(node):
			node.free()
	_nodes.clear()
	ModelParts.merging = true


func _faction() -> FactionDefinition:
	return FactionRegistry.get_faction(FactionRegistry.DEFAULT_IDS[0])


func _build(id: StringName, merged: bool) -> Node3D:
	ModelParts.merging = merged
	var root := UnitModels.build(id, 0, _faction())
	ModelParts.merging = true
	_nodes.append(root)
	return root


## Every pose the animations use at once (what applies to the model).
func _pose(root: Node3D) -> void:
	UnitModels.pose_turret(root, 0.8, 0.1)
	UnitModels.pose_recoil(root, 0.5)
	UnitModels.pose_launcher(root, 0.6, 0.5)
	UnitModels.pose_deployables(root, 1.0)
	UnitModels.pose_infantry(root, 0.3, 1.0, true)


## World transforms of every Node3D that is not a mesh (pivots, muzzles, anchors), by path.
func _anchors(root: Node3D, node: Node = null, into := {}) -> Dictionary:
	if node == null:
		node = root
	for child in node.get_children():
		var spatial := child as Node3D
		if spatial == null or spatial is MeshInstance3D:
			continue
		into[String(root.get_path_to(spatial))] = UnitModels.world_transform(spatial)
		_anchors(root, spatial, into)
	return into


func _merged_root(root: Node3D) -> MeshInstance3D:
	return root.get_node("Model/Merged") as MeshInstance3D


func _detached(instance: MeshInstance3D) -> int:
	var value: Variant = instance.get_instance_shader_parameter(&"detached")
	return int(value) if value != null else 0


## Muzzles (an MLRS pod's tube mouths) and every other anchor stand where the parts build has
## them, at rest and posed.
func test_anchors_and_muzzles_match_the_parts_build() -> void:
	for id: StringName in [TANK, SQUAD, MLRS]:
		var merged := _build(id, true)
		var parts := _build(id, false)
		for posed in [false, true]:
			if posed:
				_pose(merged)
				_pose(parts)
			var a := _anchors(merged)
			var b := _anchors(parts)
			var muzzles := 0
			for path: String in b:
				assert_true(a.has(path), "%s: %s kept" % [id, path])
				if not a.has(path):
					continue
				var ta: Transform3D = a[path]
				var tb: Transform3D = b[path]
				assert_true(
					ta.origin.distance_to(tb.origin) < 1e-4,
					"%s %s: %s at %s, parts %s" % [id, posed, path, ta.origin, tb.origin]
				)
				if path.contains("Muzzle") or path.contains("Mouth"):
					muzzles += 1
			assert_true(muzzles > 0, "%s has muzzles to compare" % id)


## Recoil and a raised launcher detach their pivots (drawn by their own meshes, collapsed in the
## root's); back at rest the model is one draw plus its shadow again.
func test_recoil_and_launcher_detach_and_fold_back() -> void:
	var tank := _build(TANK, true)
	UnitModels.pose_recoil(tank, 0.5)
	assert_true(_detached(_merged_root(tank)) != 0, "the recoiling barrel collapses in the hull")
	assert_true(UnitRenderRules.draws(tank) > 2)
	UnitModels.pose_recoil(tank, 0.0)
	assert_eq(UnitRenderRules.draws(tank), 2)
	assert_eq(_detached(_merged_root(tank)), 0)
	var mlrs := _build(MLRS, true)
	UnitModels.pose_launcher(mlrs, 0.6, 0.5)
	var launcher := mlrs.get_node("Model/Launcher/Merged") as MeshInstance3D
	assert_true(launcher.visible, "the turned launcher draws its own mesh")
	assert_true(_detached(_merged_root(mlrs)) != 0)
	UnitModels.pose_launcher(mlrs, 0.0, 0.0)
	assert_false(launcher.visible)
	assert_eq(UnitRenderRules.draws(mlrs), 2)


## Kneelers stand up when the squad moves: the hidden Kneel collapses in the root mesh, the Stand
## (hidden when built, never folded) shows its own mesh; standing still again folds back.
func test_kneel_and_stand_toggle() -> void:
	var squad := _build(SQUAD, true)
	var stand: Node3D = null
	for i in UnitModels.SQUAD_SIZE:
		stand = squad.get_node_or_null("Model/Soldier%d/Rig/Stand" % i) as Node3D
		if stand != null:
			break
	assert_true(stand != null, "the squad has a kneeling soldier")
	var stand_mesh := stand.get_node("Merged") as MeshInstance3D
	assert_false(stand.visible)
	UnitModels.pose_infantry(squad, 0.0, 0.0, true)
	assert_true(stand.visible and stand_mesh.visible)
	assert_true(_detached(_merged_root(squad)) != 0, "the kneeling figure collapses")
	UnitModels.pose_infantry(squad, 0.0, 0.0, false)
	assert_false(stand.visible)
	assert_eq(_detached(_merged_root(squad)), 0)
	assert_eq(UnitRenderRules.draws(squad), 2)


## Switching the fabric relief (ModelParts.set_fabric) reaches the merged paint rows.
func test_set_fabric_refreshes_the_paint_rows() -> void:
	var squad := _build(SQUAD, true)
	var material := _merged_root(squad).material_override as ShaderMaterial
	assert_true(ModelMerge.is_paint(material))
	ModelParts.set_fabric(true)
	var on := _fabric_sum(material)
	ModelParts.set_fabric(false)
	var off := _fabric_sum(material)
	ModelParts.set_fabric(true)
	assert_true(on > 0.0, "the uniforms carry fabric relief")
	assert_eq(off, 0.0)
	assert_eq(_fabric_sum(material), on)


func _fabric_sum(material: ShaderMaterial) -> float:
	var rows: PackedVector4Array = material.get_shader_parameter(&"paint")
	var total := 0.0
	for slot in ModelMerge.MAX_SLOTS:
		total += rows[slot * ModelMerge.PAINT_TEXELS + 9].z
	return total


## The merged meshes carry the parts' levels of detail.
func test_merged_meshes_have_levels_of_detail() -> void:
	for id: StringName in [TANK, SQUAD, MLRS]:
		var mesh := _merged_root(_build(id, true)).mesh
		assert_true(int(mesh.get_meta(MeshLods.META_LOD_COUNT, 0)) > 0, "%s has levels" % id)


## A synthetic model: `pivots` nested pivots (each one box), `paints` boxes of distinct plain
## paints on the root.
func _synthetic(pivots: int, paints: int) -> Node3D:
	var box := ArrayMesh.new()
	box.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
	var root := Node3D.new()
	_nodes.append(root)
	var shared := StandardMaterial3D.new()
	for i in paints:
		var part := MeshInstance3D.new()
		part.mesh = box
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color(float(i) / paints, 0.5, 0.2)
		part.material_override = paint
		root.add_child(part)
	var parent := root
	for i in pivots:
		var pivot := Node3D.new()
		pivot.name = "P%d" % i
		pivot.position = Vector3(0.1, 0.0, 0.0)
		parent.add_child(pivot)
		var part := MeshInstance3D.new()
		part.mesh = box
		part.material_override = shared
		pivot.add_child(part)
		parent = pivot
	return root


func _count(node: Node, merged: bool) -> int:
	var total := 0
	for child in node.get_children():
		var instance := child as MeshInstance3D
		if (
			instance != null
			and instance.visible
			and (instance.name == ModelMerge.MESH_NAME) == merged
		):
			total += 1
		total += _count(child, merged)
	return total


## Beyond MAX_SLOTS paints the extra parts stay separate; beyond MAX_BITS pivots the extra pivots
## keep their own mesh shown (never folded). Both still draw.
func test_beyond_the_limits_parts_stay_separate() -> void:
	var paints := _synthetic(0, ModelMerge.MAX_SLOTS + 2)
	ModelMerge.merge(paints)
	assert_eq(_count(paints, true), 1)
	assert_eq(_count(paints, false), 2, "two paints too many stay as parts")
	var deep := _synthetic(ModelMerge.MAX_BITS + 2, 1)
	ModelMerge.merge(deep)
	assert_eq(_count(deep, false), 0)
	assert_eq(_count(deep, true), 3, "root + the two pivots beyond MAX_BITS")
	ModelMerge.sync(deep)
	assert_eq(_count(deep, true), 3)


## Shared view setup (as test_gun_recoil): a UnitView in the tree, so its tweens can start.
func _view(unit_id: StringName, merged: bool) -> UnitView:
	ModelParts.merging = merged
	var definition: UnitDefinition = load("res://data/units/%s.tres" % unit_id)
	var unit := Unit.new(1, 0, definition, Fixtures.at(Vector2i.ZERO))
	var hud := Control.new()
	_nodes.append(hud)
	var view := UnitView.new()
	_nodes.append(view)
	view.setup(unit, _faction(), Vector3.ZERO, hud, Callable())
	ModelParts.merging = true
	(Engine.get_main_loop() as SceneTree).root.add_child(view)
	return view


func _meshes(node: Node, into: Array[MeshInstance3D] = []) -> Array[MeshInstance3D]:
	for child in node.get_children():
		if child is MeshInstance3D:
			into.append(child)
		_meshes(child, into)
	return into


## The hit flash on a merged model with its turret turned: no overlay pass (it would draw the
## turret's parts collapsed in the hull mesh), the flash comes from the paint's `overlay`; the
## separate parts of an unmerged model keep the overlay material.
func test_hit_flash_reaches_merged_meshes_without_an_overlay_pass() -> void:
	var view := _view(&"t72b3", true)
	UnitModels.pose_turret(view.model(), 0.8, 0.0)
	view.play_hit(3)
	view._set_flash_alpha(0.6)
	var merged := 0
	for instance in _meshes(view.model()):
		if not ModelMerge.is_paint(instance.material_override):
			continue
		merged += 1
		assert_true(instance.material_overlay == null, "%s has no overlay pass" % instance.name)
		var tint: Color = instance.get_instance_shader_parameter(&"overlay")
		assert_true(is_equal_approx(tint.a, 0.6), "%s flashes" % instance.get_path())
	assert_true(merged >= 2)
	view._reset_hit()
	var calm: Color = _merged_root(view.model().get_parent()).get_instance_shader_parameter(
		&"overlay"
	)
	assert_eq(calm.a, 0.0)
	var parts := _view(&"t72b3", false)
	parts.play_hit(3)
	var overlaid := 0
	for instance in _meshes(parts.model()):
		if instance.material_overlay != null:
			overlaid += 1
	assert_true(overlaid > 10, "the separate parts flash with the overlay material")
	parts._reset_hit()


## The death fade of a squad darkens the merged meshes through the paint.
func test_death_fade_reaches_merged_meshes() -> void:
	var view := _view(&"pl_mech_infantry", true)
	UnitModels.pose_infantry(view.model(), 0.3, 1.0, true)
	view.play_death()
	view._set_death_alpha(0.4)
	for instance in _meshes(view.model()):
		if ModelMerge.is_paint(instance.material_override):
			assert_true(instance.material_overlay == null)
			var tint: Color = instance.get_instance_shader_parameter(&"overlay")
			assert_true(is_equal_approx(tint.a, 0.4) and tint.r == 0.0)
