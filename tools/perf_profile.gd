extends RefCounted
## Frame cost breakdown of the battle scene (tools/perf.sh): after the baseline it switches one
## part of the picture off at a time (a node group, an effect, a viewport setting), times the
## frame without it and restores it. "Saves" in the printed table is what that part costs.
## Driven one frame at a time by tools/screenshot.gd (SCREENSHOT_PROFILE=1), vsync off and uncapped.
## The parts overlap (hidden trees also cast no shadows), so the rows do not add up to the frame.

const SETTLE_FRAMES := 24  # frames ignored after a switch (LOD fades, shadow atlas, pipelines)
const SAMPLE_FRAMES := 80

var _root: Window
var _battle: Node
var _cases: Array[Dictionary] = []
var _index := -1  # -1 = baseline
var _frame := 0
var _last_usec := 0
var _wall_usec := 0
var _gpu_ms := 0.0
var _cpu_ms := 0.0
var _undo: Array[Callable] = []
var _results: Array[Dictionary] = []
var _only := PackedStringArray()


## `only`: comma-separated parts of case names to run (empty or "1" = every case).
func _init(root: Window, battle: Node, only: String = "") -> void:
	_root = root
	_battle = battle
	_only = PackedStringArray() if only in ["", "1"] else only.to_lower().split(",", false)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	_add_hide("grass", ["Grass"])
	_add_hide("trees (map + backdrop)", ["Trees"])
	_add_hide("rocks", ["Rocks"])
	_add_hide("backdrop ground", ["Backdrop"])
	_add_hide("forest shell", ["ForestShell"])
	_add_hide("ring shell", ["RingShell"])
	_add_hide("forest field (impostors + full)", ["Forest"])
	_add_hide("water", ["Water"])
	_cases.append({"name": "water mirror", "apply": _water_mirror_off})
	# TASK-195a: the real buildings (all three LOD layers; layer off vs on).
	_add_hide("buildings", ["Buildings"])
	# The GPU-placed layers (chunk nodes named <prefix>_<x>_<y>), TASK-230. The riparian belt has no
	# node of its own: it only shapes the shrub and tree masks, so it is part of the shrub rows.
	_add_hide_prefixed("shrubs (GPU near + impostors)", ["ShrubsNear_", "ShrubImpostors_"])
	# The two shrub LODs alone (TASK-236: the near meshes are compute-compacted on a GPU).
	_add_hide_prefixed("shrub near meshes", ["ShrubsNear_"])
	_add_hide_prefixed("shrub impostors", ["ShrubImpostors_"])
	_add_hide_prefixed("grass (GPU near + far)", ["Grass_", "GrassFar_"])
	# The near grass core and the standing crops alone (TASK-249: their 60 m ring).
	_add_hide_prefixed("grass core", ["Grass_"])
	_add_hide_prefixed("crop plants", ["Crops_"])
	_add_hide_prefixed("crop far band", ["CropsFar_"])
	_add_hide_prefixed("reeds (lake reeds + impostors)", ["LakeReeds_", "ReedImpostors_"])
	_add_hide_prefixed("near reeds", ["LakeReeds_"])
	_add_hide_prefixed("far reeds", ["ReedImpostors_"])
	# The tree-line impostors (TASK-253b; their near trees are in the forest full-tree lists).
	_add_hide_prefixed("tree line impostors", ["TreeLineImpostors"])
	_add_hide_prefixed("area tree impostors", ["AreaTreeImpostors"])
	_add_hide_prefixed("town places", ["TownPlaces_"])
	_add_hide_prefixed("town weeds", ["TownPlaces_herb", "TownPlaces_flower"])
	_add_hide_prefixed("railways", ["Tracks_", "RailBridges_", "RailBanks_"])
	_add_hide("wrecks + smoke + fire", ["Wrecks"])
	_add_hide("ground marks (decals)", ["GroundMarks"])
	_cases.append({"name": "unit labels", "apply": _hide_unit_labels})
	_add_hide("terrain", ["Terrain", "TerrainFar"])
	_add_hide("near terrain", ["TerrainNear"])
	_cases.append({"name": "near terrain shadows", "apply": _shadows_off.bind("TerrainNear")})
	_add_hide("units", ["Units"])
	_add_hide("HUD", ["HUD"])
	# The GPU-placed full forest trees (TASK-221): the nodes of ForestField's full layer.
	_cases.append({"name": "forest full trees", "apply": _hide_forest_full})
	_cases.append({"name": "forest full tree shadows", "apply": _forest_full_shadows_off})
	_cases.append({"name": "all shadows (sun)", "apply": _sun_shadows_off})
	_cases.append({"name": "tree shadows", "apply": _shadows_off.bind("Trees")})
	_cases.append({"name": "unit shadows", "apply": _shadows_off.bind("Units")})
	_cases.append({"name": "building shadows", "apply": _shadows_off.bind("Buildings")})
	_cases.append({"name": "terrain shadow casting", "apply": _shadows_off.bind("Terrain")})
	# Shadow casters of the real-scale layers (TASK-234): the forest impostors, the canopy shell
	# (playable and ring) and the GPU shrubs (near meshes, impostors) and grass.
	_cases.append(
		{
			"name": "forest impostor shadows",
			"apply": _shadows_off_prefixed.bind(["ForestImpostors_"])
		}
	)
	_cases.append(
		{
			"name": "canopy shell shadows",
			"apply": _shadows_off_prefixed.bind(["ForestShell", "RingShell"])
		}
	)
	_cases.append({"name": "shrub shadows", "apply": _shadows_off.bind("Shrubs")})
	_cases.append(
		{"name": "near shrub shadows", "apply": _shadows_off_prefixed.bind(["ShrubsNear"])}
	)
	_cases.append(
		{"name": "shrub impostor shadows", "apply": _shadows_off_prefixed.bind(["ShrubImpostors"])}
	)
	_cases.append({"name": "grass shadows", "apply": _shadows_off.bind("Grass")})
	for property: String in ["ssao_enabled", "ssil_enabled", "glow_enabled", "fog_enabled"]:
		_cases.append(
			{"name": property.trim_suffix("_enabled"), "apply": _environment_off.bind(property)}
		)
	_cases.append({"name": "MSAA 4x -> off", "apply": _msaa_off})
	_cases.append({"name": "(3D at half resolution)", "apply": _half_resolution})
	# The switches of the PERFORMANCE level one by one and together (TASK-343).
	var light := {
		"two shadow cascades": _two_cascades,
		"shadow filter low": _shadow_filter_low,
		"shadow atlas 2048": _shadow_atlas_half,
		"ssao at half size": _ssao_half,
		"ssao and ssil off": _occlusion_off,
		"air shafts": _air_shafts_off,
		"fsr2 at 0.59": _scale.bind(0.59),
		"fsr2 at 0.5": _scale.bind(0.5),
	}
	for key: String in light:
		_cases.append({"name": "lighter: " + key, "apply": light[key]})
	_cases.append({"name": "lighter: all at 0.59", "apply": _lighter_all})
	_cases.append({"name": "(3D hidden: HUD + fixed cost)", "apply": _hide_3d})
	if not _only.is_empty():
		_cases = _cases.filter(_is_wanted)


## Advances the profile by one rendered frame; true once the table has been printed.
func step() -> bool:
	var now := Time.get_ticks_usec()
	_frame += 1
	if _frame > SETTLE_FRAMES + 1:
		var rid := _root.get_viewport_rid()
		_wall_usec += now - _last_usec
		_gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		_cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(rid)
	_last_usec = now
	if _frame < SETTLE_FRAMES + 1 + SAMPLE_FRAMES:
		return false
	(
		_results
		. append(
			{
				"name": "baseline" if _index < 0 else String(_cases[_index]["name"]),
				"frame_ms": _wall_usec / 1000.0 / SAMPLE_FRAMES,
				"gpu_ms": _gpu_ms / SAMPLE_FRAMES,
				"cpu_ms": _cpu_ms / SAMPLE_FRAMES,
				"draws": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
				"tris": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			}
		)
	)
	for undo in _undo:
		undo.call()
	_undo.clear()
	_index += 1
	_frame = 0
	_wall_usec = 0
	_gpu_ms = 0.0
	_cpu_ms = 0.0
	if _index >= _cases.size():
		_print_table()
		return true
	(_cases[_index]["apply"] as Callable).call()
	return false


func _is_wanted(case: Dictionary) -> bool:
	var case_name := String(case["name"]).to_lower()
	for part in _only:
		if case_name.contains(part.strip_edges()):
			return true
	return false


func _add_hide(case_name: String, node_names: Array[String]) -> void:
	_cases.append({"name": case_name, "apply": _hide.bind(node_names)})


## Hides every node whose name starts with one of `prefixes` (the chunk nodes of a GPU layer).
func _add_hide_prefixed(case_name: String, prefixes: Array[String]) -> void:
	_cases.append({"name": case_name, "apply": _hide_prefixed.bind(prefixes)})


func _hide_prefixed(prefixes: Array[String]) -> void:
	for node: Node in _battle.find_children("*", "", true, false):
		var node_name := String(node.name)
		for prefix in prefixes:
			if node_name.begins_with(prefix) and bool(node.get("visible")):
				node.set("visible", false)
				_undo.append(node.set.bind("visible", true))
				break


## The unit markers (UnitLabel, HUD controls named after the unit) – a Control per unit.
func _hide_unit_labels() -> void:
	var root := _battle.find_child("Root", true, false)
	if root == null:
		return
	for node: Node in root.find_children("*", "Control", true, false):
		if node.get_script() != null and node.get_script().get_global_name() == &"UnitLabel":
			if bool(node.get("visible")):
				node.set("visible", false)
				_undo.append(node.set.bind("visible", true))


func _hide(node_names: Array[String]) -> void:
	for node_name in node_names:
		var node := _battle.find_child(node_name, true, false)
		if node == null or not bool(node.get("visible")):
			continue
		node.set("visible", false)
		_undo.append(node.set.bind("visible", true))


## The planar mirror of the lakes (WaterMirror) stands still: its picture is not drawn again.
func _water_mirror_off() -> void:
	var mirror := _battle.find_child(WaterMirror.NODE, true, false)
	if mirror == null or mirror.get_child_count() == 0:
		return
	var picture := mirror.get_child(0) as SubViewport
	_undo.append(mirror.set_process.bind(true))
	_undo.append(picture.set.bind("render_target_update_mode", picture.render_target_update_mode))
	mirror.set_process(false)
	picture.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _forest_full_nodes() -> Array[Node]:
	var forest := _battle.find_child("Forest", true, false)
	var result: Array[Node] = []
	if forest != null:
		for child in forest.get_children():
			if String(child.name).begins_with("ForestFull_"):
				result.append(child)
	return result


func _hide_forest_full() -> void:
	for node in _forest_full_nodes():
		if bool(node.get("visible")):
			node.set("visible", false)
			_undo.append(node.set.bind("visible", true))


func _forest_full_shadows_off() -> void:
	for node in _forest_full_nodes():
		var geometry := node as GeometryInstance3D
		if (
			geometry != null
			and geometry.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		):
			# The shadow meshes (TASK-342): without shadows they are not drawn at all.
			if geometry.visible:
				geometry.visible = false
				_undo.append(geometry.set.bind("visible", true))
		elif (
			geometry != null
			and geometry.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		):
			_undo.append(geometry.set.bind("cast_shadow", geometry.cast_shadow))
			geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Shadow casting off on every geometry whose name starts with one of `prefixes`.
func _shadows_off_prefixed(prefixes: Array) -> void:
	for node in _battle.find_children("*", "GeometryInstance3D", true, false):
		var geometry := node as GeometryInstance3D
		if geometry.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		for prefix: String in prefixes:
			if String(geometry.name).begins_with(prefix):
				_undo.append(geometry.set.bind("cast_shadow", geometry.cast_shadow))
				geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				break


func _shadows_off(node_name: String) -> void:
	var parent := _battle.find_child(node_name, true, false)
	if parent == null:
		return
	var nodes: Array[Node] = parent.find_children("*", "GeometryInstance3D", true, false)
	nodes.append(parent)
	for node in nodes:
		var geometry := node as GeometryInstance3D
		if (
			geometry == null
			or geometry.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		):
			continue
		_undo.append(geometry.set.bind("cast_shadow", geometry.cast_shadow))
		geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _sun_shadows_off() -> void:
	var sun := _battle.find_child("Sun", true, false) as DirectionalLight3D
	if sun == null or not sun.shadow_enabled:
		return
	sun.shadow_enabled = false
	_undo.append(sun.set.bind("shadow_enabled", true))


func _environment_off(property: String) -> void:
	var holder := _battle.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if holder == null or holder.environment == null or not bool(holder.environment.get(property)):
		return
	holder.environment.set(property, false)
	_undo.append(holder.environment.set.bind(property, true))


func _msaa_off() -> void:
	_undo.append(_root.set.bind("msaa_3d", _root.msaa_3d))
	_root.msaa_3d = Viewport.MSAA_DISABLED


func _half_resolution() -> void:
	_undo.append(_root.set.bind("scaling_3d_scale", _root.scaling_3d_scale))
	_root.scaling_3d_scale = 0.5


func _scale(scale: float) -> void:
	_undo.append(_root.set.bind("scaling_3d_scale", _root.scaling_3d_scale))
	_root.scaling_3d_scale = scale


func _two_cascades() -> void:
	var sun := _battle.find_child("Sun", true, false) as DirectionalLight3D
	if sun == null:
		return
	for property: String in ["directional_shadow_mode", "directional_shadow_split_1"]:
		_undo.append(sun.set.bind(property, sun.get(property)))
	_undo.append(ShadowCasterRules.apply.bind(sun, _battle.get("quality")))
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = _battle.get("quality")["shadow_near_split_true"]
	ShadowCasterRules.apply(sun, _battle.get("quality"))


func _shadow_filter_low() -> void:
	var now: int = GraphicsQuality.renderer_state()["shadow_filter"]
	_undo.append(RenderingServer.directional_soft_shadow_filter_set_quality.bind(now))
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_LOW
	)


func _shadow_atlas_half() -> void:
	_undo.append(RenderingServer.directional_shadow_atlas_set_size.bind(4096, true))
	RenderingServer.directional_shadow_atlas_set_size(2048, true)


func _ssao_half() -> void:
	_undo.append(_ssao.bind(false))
	_ssao(true)


func _ssao(half: bool) -> void:
	RenderingServer.environment_set_ssao_quality(
		GraphicsQuality.renderer_state()["ssao"], half, 0.5, 2, 50.0, 300.0
	)


func _occlusion_off() -> void:
	_environment_off("ssao_enabled")
	_environment_off("ssil_enabled")


func _air_shafts_off() -> void:
	_environment_off("volumetric_fog_enabled")


func _lighter_all() -> void:
	_two_cascades()
	_shadow_filter_low()
	_occlusion_off()
	_air_shafts_off()
	_scale(0.59)


func _hide_3d() -> void:
	_undo.append(_root.set.bind("disable_3d", _root.disable_3d))
	_root.disable_3d = true


func _print_table() -> void:
	var base := _results[0]
	print("Frame cost breakdown (%d frames each, vsync off):" % SAMPLE_FRAMES)
	print(
		(
			"  %-32s %8.2f ms  GPU %6.2f  CPU %5.2f  %5d draws  %5d k tris"
			% [
				"baseline",
				base["frame_ms"],
				base["gpu_ms"],
				base["cpu_ms"],
				base["draws"],
				int(base["tris"]) / 1000,
			]
		)
	)
	var rows := _results.slice(1)
	rows.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return a["frame_ms"] < b["frame_ms"]
	)
	for row in rows:
		print(
			(
				"  without %-24s %8.2f ms  saves %6.2f ms  %5d draws  %5d k tris"
				% [
					row["name"],
					row["frame_ms"],
					float(base["frame_ms"]) - float(row["frame_ms"]),
					int(base["draws"]) - int(row["draws"]),
					(int(base["tris"]) - int(row["tris"])) / 1000,
				]
			)
		)
