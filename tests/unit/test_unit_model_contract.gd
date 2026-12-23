extends TestCase
## Model contract (TASK-036): every model file in src/presentation/models/ x every faction in
## data/factions/. Numbers are printed per model and faction. Specific behaviour of the registry
## (facing, camo, hit reset) is in test_unit_models.gd.

const MODELS_DIR := "res://src/presentation/models/"
const FACTIONS_DIR := "res://data/factions/"
## Kind of each current model (one entry per real unit id).
const KINDS := {
	&"homar_k": &"rocket_artillery",
	&"bm27_uragan": &"rocket_artillery",
	&"m1a2_sepv3": &"tank",
	&"t72b3": &"tank",
	&"rosomak": &"ifv",
	&"btr_82a": &"ifv",
	&"bmp_3": &"ifv",
	&"k9_thunder": &"sp_artillery",
	&"2s19_msta_s": &"sp_artillery",
	&"pl_mech_infantry": &"squad",
	&"ru_motor_rifle": &"squad",
}
## Known violations of the current models (measured numbers, reported in TASK-036). The
## thresholds below stay as specified; a waiver is dropped from here when the model is fixed
## (the test fails if a waived check no longer fails). Empty since TASK-039b removed the generic
## models; kept for future models that land with a known violation.
const WAIVERS := {}
## Limits in real metres (the models are drawn at real size, TASK-268): the longest real vehicle
## with its gun forward (K9 / 2S19 ~12 m) and the widest one.
const MAX_LENGTH_M := 13.0
const MAX_WIDTH_M := 4.0
const MAX_TRIANGLES_VEHICLE := 40000
const MAX_TRIANGLES_SQUAD := 40000
const MAX_BODY_MESH_INSTANCES := 24
## Cold build (empty mesh cache) of one model, in ms: the real cost of detail is GDScript mesh
## generation when a unit type first appears, not the GPU (ADR 0010).
const MAX_BUILD_MSEC := 500.0
const GROUND_TOLERANCE_M := 0.05
const CENTRE_TOLERANCE_M := 0.5
const Gear := preload("res://src/presentation/models/parts/tracked_running_gear.gd")
const Frame := preload("res://src/presentation/models/parts/vehicle_frame.gd")


func _model_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for file in DirAccess.get_files_at(MODELS_DIR):
		if file.get_extension() == "gd" and file != "model_parts.gd":
			ids.append(StringName(file.get_basename()))
	ids.sort()
	return ids


func _factions() -> Array[FactionDefinition]:
	var result: Array[FactionDefinition] = []
	var files := Array(DirAccess.get_files_at(FACTIONS_DIR))
	files.sort()
	for file: String in files:
		if file.get_extension() == "tres":
			result.append(load(FACTIONS_DIR + file) as FactionDefinition)
	return result


func _triangles(node: Node) -> int:
	var count := 0
	for instance in _all_meshes(node):
		count += instance.mesh.get_faces().size() / 3
	return count


## MeshInstance3D nodes that are not below a Wheel* or Soldier* pivot.
func _body_mesh_instances(node: Node) -> int:
	var count := 0
	for child in node.get_children():
		var pivot := String(child.name)
		if pivot.begins_with("Wheel") or pivot.begins_with("Soldier"):
			continue
		if child is MeshInstance3D:
			count += 1
		count += _body_mesh_instances(child)
	return count


func _first_camo(node: Node) -> ShaderMaterial:
	for instance in _all_meshes(node):
		if instance.material_override is ShaderMaterial:
			return instance.material_override
	return null


func test_model_files_exist_for_current_units() -> void:
	var ids := _model_ids()
	for id in KINDS:
		assert_true(id in ids, "missing model file for %s" % id)
	for id in ids:
		assert_true(KINDS.has(id), "model %s has no kind in KINDS (add it to this test)" % id)
	assert_true(_factions().size() >= 2)


func test_every_model_meets_the_contract_for_every_faction() -> void:
	for id in _model_ids():
		assert_true(UnitModels.has_model(id))
		var kind: StringName = KINDS.get(id, &"")
		for faction in _factions():
			var label := "%s/%s" % [id, faction.id]
			var root := UnitModels.build(id, 0, faction)
			var model := root.get_node("Model")
			var box := _bounds(root, Transform3D.IDENTITY)
			var parts := _parts_model(id, faction)
			var triangles := _triangles(parts)
			var body_meshes := _body_mesh_instances(parts.get_node("Model"))
			print(
				(
					(
						"[model] %s: triangles=%d mesh_instances=%d body_mesh_instances=%d"
						+ " size=%.3fx%.3fx%.3f min_y=%.4f centre=(%.3f, %.3f)"
					)
					% [
						label,
						triangles,
						_all_meshes(parts).size(),
						body_meshes,
						box.size.x,
						box.size.z,
						box.size.y,
						box.position.y,
						box.get_center().x,
						box.get_center().z,
					]
				)
			)
			var max_triangles := MAX_TRIANGLES_SQUAD if kind == &"squad" else MAX_TRIANGLES_VEHICLE
			var violated: Array[String] = []
			var m := MapScale.metres_per_unit
			if absf(box.position.y) * m > GROUND_TOLERANCE_M:
				violated.append("ground")
			if absf(box.get_center().x) * m > CENTRE_TOLERANCE_M:
				violated.append("centre_x")
			if absf(box.get_center().z) * m > CENTRE_TOLERANCE_M:
				violated.append("centre_z")
			if box.size.x * m > MAX_LENGTH_M:
				violated.append("length")
			if box.size.z * m > MAX_WIDTH_M:
				violated.append("width")
			if triangles > max_triangles:
				violated.append("triangles")
			if body_meshes > MAX_BODY_MESH_INSTANCES:
				violated.append("body_meshes")
			if UnitModels.label_height(id) < box.end.y:
				violated.append("label")
			# Render rules (UnitRenderRules, ADR 0023): materials that stay in the opaque pass and
			# need no full-screen pass, and the triangles drawn in the battle view.
			var render := UnitRenderRules.violations(root)
			print(
				(
					"[model] %s: far_triangles=%d (max %d) render_violations=%s"
					% [
						label,
						UnitRenderRules.far_triangles(root),
						UnitRenderRules.MAX_FAR_TRIANGLES,
						render
					]
				)
			)
			if not render.is_empty():
				violated.append("render")
			# Draw calls (TASK-232): at rest (in `render` above), with the turret aimed, and with
			# every pivot posed at once (a volley's deploy step, a walking squad; looser ceiling).
			var aimed := _aimed_draws(root)
			var posed := _posed_draws(root)
			print(
				(
					(
						"[model] %s: draws rest=%d aimed=%d (max %d) all_posed=%d (max %d; parts %d)"
						+ " instance_uniforms=%d (max %d; parts %d)"
					)
					% [
						label,
						UnitRenderRules.draws(root),
						aimed,
						UnitRenderRules.MAX_DRAWS,
						posed,
						UnitRenderRules.MAX_DRAWS_POSED,
						UnitRenderRules.draws(parts),
						UnitRenderRules.instance_uniforms(root),
						UnitRenderRules.MAX_INSTANCE_UNIFORMS,
						UnitRenderRules.instance_uniforms(parts),
					]
				)
			)
			if aimed > UnitRenderRules.MAX_DRAWS:
				violated.append("draws_aimed")
			if posed > UnitRenderRules.MAX_DRAWS_POSED:
				violated.append("draws_posed")
			_check_waivers(id, label, violated)
			root.free()
			parts.free()


## The model as built from its parts, without ModelMerge (ADR 0010 budgets count the model's
## geometry, the kneeling soldiers' hidden Stand included).
func _parts_model(id: StringName, faction: FactionDefinition) -> Node3D:
	ModelParts.merging = false
	var parts := UnitModels.build(id, 0, faction)
	ModelParts.merging = true
	return parts


## Draws with the turret turned and the gun raised (a tank after it fired); posed back to rest.
func _aimed_draws(root: Node3D) -> int:
	UnitModels.pose_turret(root, 0.8, 0.1)
	var drawn := UnitRenderRules.draws(root)
	UnitModels.pose_turret(root, 0.0, 0.0)
	return drawn


## Draws with every pivot away from rest: turret, recoil, launcher, deployables, walking squad.
func _posed_draws(root: Node3D) -> int:
	UnitModels.pose_turret(root, 0.8, 0.1)
	UnitModels.pose_recoil(root, 0.5)
	UnitModels.pose_launcher(root, 0.5, 0.5)
	UnitModels.pose_deployables(root, 1.0)
	UnitModels.pose_infantry(root, 0.3, 1.0, true)
	var drawn := UnitRenderRules.draws(root)
	UnitModels.pose_turret(root, 0.0, 0.0)
	UnitModels.pose_recoil(root, 0.0)
	UnitModels.pose_launcher(root, 0.0, 0.0)
	UnitModels.pose_deployables(root, 0.0)
	UnitModels.pose_infantry(root, 0.0, 0.0, false)
	return drawn


func _check_waivers(id: StringName, label: String, violated: Array[String]) -> void:
	var waived: Array = WAIVERS.get(id, [])
	for key in violated:
		assert_true(key in waived, "%s violates the contract check '%s'" % [label, key])
	for key: String in waived:
		assert_true(key in violated, "%s: waiver '%s' is obsolete, remove it" % [label, key])
	if not violated.is_empty():
		print("[model] %s waived violations: %s" % [label, violated])


func test_same_faction_shares_meshes_other_faction_other_camo() -> void:
	var factions := _factions()
	for id in _model_ids():
		var a := UnitModels.build(id, 0, factions[0])
		var b := UnitModels.build(id, 1, factions[0])
		var c := UnitModels.build(id, 0, factions[1])
		var meshes_a := _all_meshes(a)
		var meshes_b := _all_meshes(b)
		assert_eq(meshes_a.size(), meshes_b.size())
		for i in meshes_a.size():
			assert_true(meshes_a[i].mesh == meshes_b[i].mesh, "%s mesh %d not shared" % [id, i])
			assert_true(meshes_a[i] != meshes_b[i], "%s: instances must be separate nodes" % id)
		var camo_a := _first_camo(a)
		assert_true(camo_a != null and camo_a == _first_camo(b), "%s: camo shared" % id)
		assert_true(camo_a != _first_camo(c), "%s: factions need different camo" % id)
		a.free()
		b.free()
		c.free()


func test_cached_copies_have_independent_node_trees() -> void:
	var faction := _faction(0)
	var a := UnitModels.build(&"pl_mech_infantry", 0, faction)
	var b := UnitModels.build(&"pl_mech_infantry", 0, faction)
	UnitModels.pose_infantry(a, 0.0, 0.0, true)
	assert_true((a.get_node("Model/Soldier1/Rig/Stand") as Node3D).visible)
	assert_false((b.get_node("Model/Soldier1/Rig/Stand") as Node3D).visible)
	var c := UnitModels.build(&"m1a2_sepv3", 0, faction)
	var d := UnitModels.build(&"m1a2_sepv3", 0, faction)
	UnitModels.pose_tank(c, 2.0, 1.0, Vector2.ZERO)
	assert_true((c.get_node("Model/Wheel0") as Node3D).rotation.z != 0.0)
	assert_eq((d.get_node("Model/Wheel0") as Node3D).rotation.z, 0.0)
	var part := _first_mesh(d.get_node("Model/Turret"))
	assert_true(part.get_instance_shader_parameter(&"wear_seed") != null)
	for node: Node in [a, b, c, d]:
		node.free()


func test_model_cache_builds_once_per_key() -> void:
	var calls := [0]
	var builder := func() -> Node3D:
		calls[0] += 1
		return Node3D.new()
	var first := ModelParts.cached("test_key_once", builder)
	var second := ModelParts.cached("test_key_once", builder)
	assert_eq(calls[0], 1)
	assert_true(first != second)
	first.free()
	second.free()


## The label anchor height belongs to the model file, so a model job sets it within its scope.
func test_every_model_declares_its_label_height() -> void:
	for id in _model_ids():
		var script := load(UnitModels.MODEL_PATH % id) as GDScript
		var height: Variant = script.get_script_constant_map().get(&"LABEL_HEIGHT")
		assert_true(height is float and height > 0.0, "%s declares LABEL_HEIGHT > 0" % id)
		assert_eq(UnitModels.label_height(id), height, "%s label height" % id)


func test_missing_model_file_uses_the_default_label_height() -> void:
	assert_eq(UnitModels.label_height(&"no_such_unit"), UnitModels.DEFAULT_LABEL_HEIGHT)


func test_missing_model_file_builds_magenta_placeholder() -> void:
	assert_false(UnitModels.has_model(&"no_such_unit"))
	var model := UnitModels.build(&"no_such_unit", 0, _faction(0))
	var instance := _first_mesh(model)
	assert_true(instance != null)
	assert_eq((instance.material_override as StandardMaterial3D).albedo_color, Color.MAGENTA)
	model.free()


## Abrams: 7 road wheels per side + idlers + sprockets = Wheel0..17.
func test_m1a2_sepv3_gun_pivots_and_all_wheels_spin() -> void:
	_assert_tank_pivots(&"m1a2_sepv3", &"poland", 18)


## T-72B3: 6 road wheels per side + idlers + sprockets = Wheel0..15, a vehicle like the Abrams.
func test_t72b3_gun_pivots_and_all_wheels_spin() -> void:
	assert_true(UnitModels.is_vehicle(load("res://data/units/t72b3.tres")))
	_assert_tank_pivots(&"t72b3", &"russia", 16)


## A level Turret/Gun with a Muzzle at the barrel end, and exactly `wheel_count` Wheel* pivots
## that all spin in UnitModels.pose_tank.
func _assert_tank_pivots(id: StringName, faction_id: StringName, wheel_count: int) -> void:
	var model := UnitModels.build(id, 0, FactionRegistry.get_faction(faction_id))
	var m := model.get_node("Model")
	var gun := m.get_node("Turret/Gun") as Node3D
	assert_true(gun.basis.is_equal_approx(Basis.IDENTITY), "%s: gun is level when built" % id)
	assert_true(
		(gun.get_node("Muzzle") as Node3D).position.x > 0.3, "%s: muzzle at the barrel end" % id
	)
	UnitModels.pose_tank(m, 2.0, 0.0, Vector2.ZERO)
	for i in wheel_count:
		var wheel := m.get_node_or_null("Wheel%d" % i) as Node3D
		assert_true(wheel != null, "%s: Wheel%d exists" % [id, i])
		if wheel != null:
			assert_true(wheel.rotation.z != 0.0, "%s: Wheel%d spins" % [id, i])
	assert_true(m.get_node_or_null("Wheel%d" % wheel_count) == null, "%s: no extra wheels" % id)
	model.free()


## TASK-031: the running gear is a shared part; other parameters build without code changes.
func test_tracked_running_gear_builds_from_other_parameters() -> void:
	var spec := Gear.Spec.new()
	spec.key = "test_gear"
	spec.road_wheel_x = [1.0, 1.8, 2.6, 3.4, 4.2, 5.0] as Array[float]
	spec.return_roller_x = [1.5, 3.0, 4.5] as Array[float]
	spec.skirt_panels = 0
	var root := Node3D.new()
	var materials := {}
	for key: StringName in [&"body", &"dark", &"steel", &"rubber", &"track", &"accent"]:
		materials[key] = StandardMaterial3D.new()
	var next := Gear.build(root, Frame.new(0.09, 3.3), spec, materials, 2)
	assert_eq(next, 18)
	assert_true(root.get_node_or_null("Wheel2") != null)
	assert_true(root.get_node_or_null("Wheel17") != null)
	assert_true(root.get_node_or_null("Wheel18") == null)
	root.free()


## The rear skirt rake and the rubber edge strip are opt-in: off by default, other tanks unchanged.
func test_skirt_rear_rake_and_edge_are_opt_in() -> void:
	var spec := Gear.Spec.new()
	var last := spec.skirt_panels - 1
	var flat := Gear._skirt_bottom(spec, last)
	assert_eq(flat.size(), 2, "default last panel has a straight bottom edge")
	assert_true(is_equal_approx(flat[1].y, spec.skirt_h0), "default rear end stays level")
	var plain := _gear_child_count(spec)
	spec.skirt_rear_rake = 0.95
	spec.skirt_rear_rise = 0.45
	var raked := Gear._skirt_bottom(spec, last)
	assert_eq(raked.size(), 3, "raked last panel adds a corner")
	assert_true(is_equal_approx(raked[2].y, spec.skirt_h0 + 0.45), "rear end rises")
	assert_eq(Gear._skirt_bottom(spec, 0).size(), 3, "first panel keeps only its front rake")
	spec.skirt_edge = 0.07
	assert_eq(_gear_child_count(spec), plain + 1, "edge strip is one extra mesh")


func _gear_child_count(spec: Gear.Spec) -> int:
	var root := Node3D.new()
	var materials := {}
	for key: StringName in [&"body", &"dark", &"steel", &"rubber", &"track", &"accent"]:
		materials[key] = StandardMaterial3D.new()
	Gear.build(root, Frame.new(0.09, 3.3), spec, materials, 0)
	var count := root.get_child_count()
	root.free()
	return count


func _bounds(node: Node3D, to_root: Transform3D) -> AABB:
	var result := AABB()
	var has := false
	for child in node.get_children():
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


func _all_meshes(node: Node, into: Array[MeshInstance3D] = []) -> Array[MeshInstance3D]:
	for child in node.get_children():
		if child is MeshInstance3D:
			into.append(child)
		_all_meshes(child, into)
	return into


func _first_mesh(node: Node) -> MeshInstance3D:
	var meshes := _all_meshes(node)
	return meshes[0] if not meshes.is_empty() else null


func _faction(owner_id: int) -> FactionDefinition:
	return FactionRegistry.get_faction(FactionRegistry.DEFAULT_IDS[owner_id])


## TASK-232: a model at rest is one merged mesh that casts its own shadow; a turned turret is drawn
## by its own mesh (its shadow turns with it) and its parts vanish from the hull's mesh; back at
## rest it folds in again.
func test_merged_model_detaches_a_turned_turret_and_folds_it_back() -> void:
	var root := UnitModels.build(&"m1a2_sepv3", 0, _faction(0))
	var hull := root.get_node("Model/Merged") as MeshInstance3D
	var turret := root.get_node("Model/Turret/Merged") as MeshInstance3D
	assert_true(hull.visible and not turret.visible)
	assert_eq(hull.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	assert_eq(UnitRenderRules.draws(root), 2)
	UnitModels.pose_turret(root, 0.8, 0.0)
	assert_true(turret.visible)
	var detached: float = hull.get_instance_shader_parameter(&"detached")
	assert_true(int(detached) != 0, "turret parts collapse in the hull mesh")
	assert_eq(UnitRenderRules.draws(root), 4)
	UnitModels.pose_turret(root, 0.0, 0.0)
	assert_false(turret.visible)
	assert_eq(int(hull.get_instance_shader_parameter(&"detached")), 0)
	root.free()


## Wheels spin in the shader (one angle for all of them), legs swing with their rig.
func test_merged_wheels_spin_and_walking_soldiers_detach() -> void:
	var tank := UnitModels.build(&"m1a2_sepv3", 0, _faction(0))
	UnitModels.pose_tank(tank, 2.0, 0.0, Vector2.ZERO)
	var hull := tank.get_node("Model/Merged") as MeshInstance3D
	var spin: Vector3 = hull.get_instance_shader_parameter(&"spin")
	var wheel := tank.get_node("Model/Wheel0") as Node3D
	assert_true(spin.x != 0.0 and is_equal_approx(spin.x, wheel.rotation.z))
	tank.free()
	var squad := UnitModels.build(&"pl_mech_infantry", 0, _faction(0))
	assert_eq(UnitRenderRules.draws(squad), 2)
	UnitModels.pose_infantry(squad, 0.3, 1.0, true)
	var rig := squad.get_node("Model/Soldier0/Rig/Merged") as MeshInstance3D
	assert_true(rig.visible, "a walking soldier is drawn by its own mesh")
	var legs: Vector3 = rig.get_instance_shader_parameter(&"spin")
	assert_true(legs.y != 0.0 and is_equal_approx(legs.y, -legs.z))
	UnitModels.pose_infantry(squad, 0.0, 0.0, false)
	assert_false(rig.visible)
	assert_eq(UnitRenderRules.draws(squad), 2)
	squad.free()


func test_every_model_builds_cold_within_the_time_budget() -> void:
	var faction: FactionDefinition = _factions()[0]
	for id in _model_ids():
		var script: GDScript = load(MODELS_DIR + String(id) + ".gd")
		ModelParts.clear_mesh_cache()
		var start := Time.get_ticks_usec()
		var model: Node3D = script.build(faction)
		var msec := (Time.get_ticks_usec() - start) / 1000.0
		print("[model] %s: cold build %.1f ms" % [id, msec])
		model.free()
		assert_true(
			msec <= MAX_BUILD_MSEC, "%s builds in %.1f ms (max %.0f)" % [id, msec, MAX_BUILD_MSEC]
		)
