class_name FeatureRibbons
extends RefCounted
## Builds the road / river ribbon meshes of a map (TASK-108) from FeatureRibbonPlanner's flat
## triangles (smooth chained centrelines): one MeshInstance3D per kind (one draw call each),
## draped on the drawn terrain mesh.
##
## The terrain mesh is piecewise linear with creases every 0.25 units, so a flat ribbon triangle
## draped only at its corners can dip under a convex crest between them. Each corner is lifted
## (`drape_lifted`) by twice the largest height the terrain rises above the triangle at its edge
## midpoints and centroid (for one crease along an edge the midpoint sees at least half of the
## worst dip), the largest of all triangles sharing that corner (the mesh is indexed, so shared
## corners stay together).

const ROAD_SHADER := preload("res://assets/shaders/road.gdshader")
const RIVER_SHADER := preload("res://assets/shaders/river.gdshader")
## Ripple normal map size (texels) of the river shader.
const RIVER_NORMAL_SIZE := 256
## Downstream speed of the river's ripples, metres per second (GraphicsQuality `river_flow`).
const RIVER_FLOW_SPEED_M := 0.4
## Draw order: the river (transparent) below the road ribbon.
const RIVER_RENDER_PRIORITY := -1

## Milliseconds of the last `add_to` per step (TASK-266 load-time breakdown): "sites",
## "road_plan", "road_drape", "road_mesh" (real roads), "roads", "rivers", "water", "bridges";
## and "road_points".
static var stats: Dictionary = {}


## Adds the road and river ribbons and the bridges of `grid` to `parent` (nothing on maps without
## links); `quality` is GraphicsQuality.features (river_flow, shadows).
## `crest` false: `drape` already gives the exact drawn ground (MapView._ribbon_drape), so the
## corners are only lifted by `FeatureRibbonPlanner.lift` (no crest lift for the coarse mesh).
## `water` (TASK-223e): the map's real water; its rivers are drawn by WaterSurfaces, so no river
## ribbon (the hex-line river and its painted water edge) is made, the WaterSurfaces are added
## and the bridges come from the
## water data and the roads that cross it (WaterBridges). Returns the bridge sites (the road
## furniture keeps clear of the decks, TASK-218a).
## TASK-266: `road_drape` (default `drape`) drapes the real-road ribbon, whose millions of points
## MapView lays on the near mesh's lattice (LatticeDrape) instead of querying each one; `threads`
## builds that ribbon and the bridge sites in blocks on the WorkerThreadPool (the same result).
## TASK-275b: `chunked` – the real-road ribbon is a chunk layer (RoadRibbonField, MapView), so no
## whole-cut `Roads` node is made here. TASK-275h: with real water as well (`bridges_per_chunk`)
## neither the bridge sites nor the `Bridges` node are made here – RoadRibbonField builds the
## decks per chunk from a BridgeSiteLookup – and the returned list is empty.
static func add_to(
	parent: Node3D,
	grid: HexGrid,
	drape: Callable,
	ground: ShaderMaterial,
	quality: Dictionary,
	crest := true,
	water: WaterTerrain = null,
	road_drape := Callable(),
	threads := false,
	chunked := false
) -> Array[Dictionary]:
	stats = {}
	var started := Time.get_ticks_usec()
	var per_chunk := bridges_per_chunk(grid, water, chunked)
	var sites: Array[Dictionary] = []
	if water == null:
		sites = FeatureRibbonPlanner.bridges(grid)
	elif not per_chunk:
		sites = WaterBridges.sites(grid, water, threads)
	started = _lap("sites", started)
	for kind: FeatureRibbonPlanner.Kind in FeatureRibbonPlanner.Kind.values():
		if water != null and kind == FeatureRibbonPlanner.Kind.RIVER:
			continue
		if kind == FeatureRibbonPlanner.Kind.RAIL or kind == FeatureRibbonPlanner.Kind.EARTHWORK:
			continue  # Railways and RoadStructures draw them
		var ribbon: MeshInstance3D = null
		if kind == FeatureRibbonPlanner.Kind.ROAD and RoadRibbons.active(grid):
			if not chunked:  # chunked: RoadRibbonField streams the roads per chunk
				var data := real_road_arrays(
					grid, road_drape if road_drape.is_valid() else drape, sites, threads
				)
				ribbon = _real_roads_node(data, ground)
		else:
			ribbon = build(grid, kind, drape, ground, quality.get("river_flow", true), crest, sites)
		if ribbon != null:
			parent.add_child(ribbon)
		started = _lap("roads" if kind == FeatureRibbonPlanner.Kind.ROAD else "rivers", started)
	if water != null:
		parent.add_child(WaterSurfaces.build(water, quality))
		started = _lap("water", started)
	var bridges := Bridges.build(sites, drape, quality.get("shadows", true))
	if bridges != null:
		parent.add_child(bridges)
	_lap("bridges", started)
	return sites


## Whether the bridges of `grid` come per road ribbon chunk (TASK-275h): real water, real roads
## and the chunked road ribbon.
static func bridges_per_chunk(grid: HexGrid, water: WaterTerrain, chunked: bool) -> bool:
	return chunked and water != null and RoadRibbons.active(grid)


## RoadRibbons.mesh of `grid` (`threads`: in blocks on the WorkerThreadPool) with its points draped
## by `drape` and each vertex's class lift added, as "vertices" (absent without points); the
## plan and drape times in `stats`.
static func real_road_arrays(
	grid: HexGrid, drape: Callable, bridge_sites: Array[Dictionary], threads := false
) -> Dictionary:
	var started := Time.get_ticks_usec()
	var data := RoadRibbons.mesh(grid, bridge_sites, threads)
	var points: PackedVector2Array = data["points"]
	started = _lap("road_plan", started)
	stats["road_points"] = points.size()
	if points.is_empty():
		return data
	var vertices: PackedVector3Array = drape.call(points, 0.0)
	var lifts: PackedFloat32Array = data["lift"]
	for i in vertices.size():
		vertices[i].y += lifts[i]
	data["vertices"] = vertices
	_lap("road_drape", started)
	return data


## Records the milliseconds since `started` under `key` in `stats`; returns now.
## Also a stage of the active LoadTimeline (TASK-275a), except "roads": its real-road steps
## ("road_plan", "road_drape", "road_mesh") are recorded on their own.
static func _lap(key: String, started: int) -> int:
	var now := Time.get_ticks_usec()
	stats[key] = (now - started) / 1000.0
	if key != "roads":
		LoadTimeline.span(key, started, now)
	return now


## The ribbon of `kind` as one flat mesh; `drape` is Callable(points: PackedVector2Array,
## lift: float) -> PackedVector3Array (MapView._drape, the terrain mesh height). Null when the
## grid has no links of `kind`.
static func build(
	grid: HexGrid,
	kind: FeatureRibbonPlanner.Kind,
	drape: Callable,
	ground: ShaderMaterial = null,
	river_flow := true,
	crest := true,
	bridge_sites: Array[Dictionary] = []
) -> MeshInstance3D:
	if kind == FeatureRibbonPlanner.Kind.ROAD and RoadRibbons.active(grid):
		return _build_real_roads(grid, drape, ground, bridge_sites)
	var indexed := FeatureRibbonPlanner.mesh(grid, kind)
	var points: PackedVector2Array = indexed["points"]
	if points.is_empty():
		return null
	var indices: PackedInt32Array = indexed["indices"]
	var lift := FeatureRibbonPlanner.lift(kind)
	var vertices: PackedVector3Array = (
		drape_lifted(points, indices, lift, drape) if crest else drape.call(points, lift)
	)
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	# Across value in UV.y, UV.x the river's flow coordinate (metres from the upstream end),
	# widening direction in CUSTOM0.xy (road and river shaders).
	var across: PackedFloat32Array = indexed["across"]
	var dirs: PackedVector2Array = indexed["across_dirs"]
	var uvs := PackedVector2Array()
	var custom := PackedFloat32Array()
	uvs.resize(across.size())
	custom.resize(across.size() * 2)
	var is_river := kind == FeatureRibbonPlanner.Kind.RIVER
	var along: PackedFloat32Array = indexed.get("along", PackedFloat32Array())
	for i in across.size():
		uvs[i] = Vector2(along[i] if is_river else 0.0, across[i])
		custom[2 * i] = dirs[i].x
		custom[2 * i + 1] = dirs[i].y
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	if is_river:
		# The water edge's across value in COLOR.r, the end fade in COLOR.g; tangents along +x
		# for the normal map.
		var colors := PackedColorArray()
		var tangents := PackedFloat32Array()
		var edge: PackedFloat32Array = indexed["water_edge"]
		var fade: PackedFloat32Array = indexed["fade"]
		colors.resize(across.size())
		tangents.resize(across.size() * 4)
		for i in across.size():
			colors[i] = Color(edge[i], fade[i], 0.0, 1.0)
			tangents[4 * i] = 1.0
			tangents[4 * i + 3] = 1.0
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	var format := Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	if kind == FeatureRibbonPlanner.Kind.ROAD and ground != null:
		mesh.surface_set_material(0, road_material(ground))
	elif is_river and ground != null:
		mesh.surface_set_material(0, river_material(ground, river_flow))
	else:
		mesh.surface_set_material(0, material(kind))
	var instance := MeshInstance3D.new()
	instance.name = "Roads" if kind == FeatureRibbonPlanner.Kind.ROAD else "Rivers"
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


## The road ribbon of a map with real road polylines (RoadRibbons): the same
## one `Roads` node and material approach, with the extra per-vertex data in UV / CUSTOM0 /
## CUSTOM1 and the per-class lift added to the drape.
static func _build_real_roads(
	grid: HexGrid, drape: Callable, ground: ShaderMaterial, bridge_sites: Array[Dictionary]
) -> MeshInstance3D:
	return _real_roads_node(real_road_arrays(grid, drape, bridge_sites), ground)


## The `Roads` node of RoadRibbons.mesh arrays `data` with their draped "vertices".
static func _real_roads_node(data: Dictionary, ground: ShaderMaterial) -> MeshInstance3D:
	if not data.has("vertices"):
		return null
	var started := Time.get_ticks_usec()
	var instance := MeshInstance3D.new()
	instance.name = "Roads"
	instance.mesh = real_road_mesh(
		data,
		real_road_material(ground) if ground != null else material(FeatureRibbonPlanner.Kind.ROAD)
	)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lap("road_mesh", started)
	return instance


## The ArrayMesh of RoadRibbons.mesh arrays `data` with their draped "vertices" (any thread: the
## road ribbon chunks build theirs on a worker, TASK-275b).
static func real_road_mesh(data: Dictionary, road_material: Material) -> ArrayMesh:
	var vertices: PackedVector3Array = data["vertices"]
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = data["indices"]
	arrays[Mesh.ARRAY_TEX_UV] = data["uv"]
	arrays[Mesh.ARRAY_CUSTOM0] = data["custom0"]
	arrays[Mesh.ARRAY_CUSTOM1] = data["custom1"]
	var format := (
		(Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	mesh.surface_set_material(0, road_material)
	return mesh


## The tables of the town paving (TASK-274b, TownPavingRules): the ground texture layers of the
## sidewalk surfaces, tinted to their mean colours. `ground`: the terrain material (its size).
static func _set_paving(result: ShaderMaterial, ground: ShaderMaterial) -> void:
	var rules := TownPavingRules.shipped()
	var averages := TerrainGround.average_colors(ground)
	var layers := PackedFloat32Array()
	var tints := PackedVector3Array()
	var kerbs := PackedVector3Array()
	for k in TownPavingRules.Walk.size():
		var layer := TerrainTextures.FOLDERS.find(rules.walk_layers[k])
		var mean := averages[layer] if layer < averages.size() else Color(0.2, 0.2, 0.2)
		layers.append(layer)
		tints.append(_over(rules.walk_colours[k], mean))
		var kerb := rules.kerb_colours[k].srgb_to_linear()
		kerbs.append(Vector3(kerb.r, kerb.g, kerb.b))
	result.set_shader_parameter(&"walk_layer", layers)
	result.set_shader_parameter(&"walk_repeat_m", rules.walk_repeat_m)
	result.set_shader_parameter(&"walk_tint", tints)
	result.set_shader_parameter(&"kerb_colour", kerbs)
	result.set_shader_parameter(&"cycle_symbol_m", rules.cycle_symbol_m)
	for entry: Array in [
		[&"cycle_path_colour", rules.cycle_path_colour],
		[&"town_gravel_colour", rules.gravel_colour]
	]:
		var c := (entry[1] as Color).srgb_to_linear()
		result.set_shader_parameter(entry[0], Vector3(c.r, c.g, c.b))
	result.set_shader_parameter(&"kerb_m", rules.kerb_m)
	result.set_shader_parameter(&"street_bay_m", rules.bay_length_m)
	result.set_shader_parameter(&"parking_bay_m", rules.parking_bay_m.x)
	result.set_shader_parameter(&"bay_line_m", rules.bay_line_m)


## The linear factor from the texture mean `mean` to the colour `wanted` (sRGB).
static func _over(wanted: Color, mean: Color) -> Vector3:
	var c := wanted.srgb_to_linear()
	return Vector3(c.r / maxf(mean.r, 1e-4), c.g / maxf(mean.g, 1e-4), c.b / maxf(mean.b, 1e-4))


## The road shader in its real-road mode (RoadRibbons data): ground textures as `road_material`,
## surface colours, marking and rut numbers from data/visuals/road_styles.tres.
static func real_road_material(ground: ShaderMaterial) -> ShaderMaterial:
	var result := road_material(ground)
	var styles := RoadRibbons.styles()
	result.set_shader_parameter(&"real_roads", true)
	result.set_shader_parameter(&"units_per_m", MapScale.to_units(1.0))
	var colours := PackedVector3Array()
	for surface in 4:
		var c := styles.surface_colour(surface)
		colours.append(Vector3(c.r, c.g, c.b))
	result.set_shader_parameter(&"surface_colour", colours)
	result.set_shader_parameter(&"dash_m", styles.dash_m)
	result.set_shader_parameter(&"gap_m", styles.gap_m)
	result.set_shader_parameter(&"rut_offset", styles.rut_offset)
	result.set_shader_parameter(&"grassy_centre_m", styles.grassy_centre_m)
	_set_paving(result, ground)
	var asphalt := RoadAsphalt.texture()
	if asphalt != null:
		result.set_shader_parameter(&"asphalt_on", true)
		result.set_shader_parameter(&"asphalt_albedo", asphalt)
		result.set_shader_parameter(&"asphalt_roughness", RoadAsphalt.roughness_texture())
		result.set_shader_parameter(&"asphalt_repeat", MapScale.to_units(RoadAsphalt.REPEAT_M))
		var mean := RoadAsphalt.mean_linear()
		result.set_shader_parameter(&"asphalt_mean", Vector3(mean.r, mean.g, mean.b))
		result.set_shader_parameter(&"asphalt_fade", TerrainGround.SCALE_FADE)
	return result


## The flat mesh (`points`, triangle `indices`) draped by `drape` at `lift`, every point raised
## by its crest lift.
static func drape_lifted(
	points: PackedVector2Array, indices: PackedInt32Array, lift: float, drape: Callable
) -> PackedVector3Array:
	var ground: PackedVector3Array = drape.call(points, 0.0)
	var count := indices.size() / 3
	# Probes per triangle: the three edge midpoints and the centroid.
	var probes := PackedVector2Array()
	probes.resize(count * 4)
	for t in count:
		var a := points[indices[3 * t]]
		var b := points[indices[3 * t + 1]]
		var c := points[indices[3 * t + 2]]
		probes[4 * t] = (a + b) * 0.5
		probes[4 * t + 1] = (b + c) * 0.5
		probes[4 * t + 2] = (c + a) * 0.5
		probes[4 * t + 3] = (a + b + c) / 3.0
	var heights: PackedVector3Array = drape.call(probes, 0.0)
	var extra := PackedFloat32Array()
	extra.resize(points.size())
	for t in count:
		var ia := indices[3 * t]
		var ib := indices[3 * t + 1]
		var ic := indices[3 * t + 2]
		var ha := ground[ia].y
		var hb := ground[ib].y
		var hc := ground[ic].y
		var dip := maxf(
			maxf(heights[4 * t].y - (ha + hb) * 0.5, heights[4 * t + 1].y - (hb + hc) * 0.5),
			maxf(
				heights[4 * t + 2].y - (hc + ha) * 0.5, heights[4 * t + 3].y - (ha + hb + hc) / 3.0
			)
		)
		var lift_t := 2.0 * maxf(dip, 0.0)
		extra[ia] = maxf(extra[ia], lift_t)
		extra[ib] = maxf(extra[ib], lift_t)
		extra[ic] = maxf(extra[ic], lift_t)
	var result := PackedVector3Array()
	result.resize(points.size())
	for i in points.size():
		result[i] = ground[i] + Vector3(0.0, lift + extra[i], 0.0)
	return result


## The road shader fed with the ground textures, repeats and tints of the terrain material
## `ground` (TerrainGround.material), at the current MapScale.
static func road_material(ground: ShaderMaterial) -> ShaderMaterial:
	BuildingGround.ensure_globals()
	var result := ShaderMaterial.new()
	result.shader = SceneGround.shader_of(ROAD_SHADER)
	if LookPreset.water_sky().has("color"):  # a mood's; read only while the ground is wet
		result.set_shader_parameter(&"wet_sky", LookPreset.water_sky()["color"])
	for key: StringName in [&"albedo_height", &"layer_tint"]:
		result.set_shader_parameter(key, ground.get_shader_parameter(key))
	# One sample per pixel, no distance cross-fade: the ground's far pattern (TASK-134), which
	# reads at every zoom of a 14 m road.
	result.set_shader_parameter(&"layer_repeat", ground.get_shader_parameter(&"layer_repeat_far"))
	result.set_shader_parameter(
		&"half_width", FeatureRibbonPlanner.width(FeatureRibbonPlanner.Kind.ROAD) / 2.0
	)
	result.set_shader_parameter(&"carriageway", FeatureRibbonPlanner.carriageway_across())
	return result


## The river shader fed with the ground textures of `ground` (the mud layer of the banks) and the
## water normal map; `flow` off (GraphicsQuality `river_flow`): static ripples.
static func river_material(ground: ShaderMaterial, flow: bool) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = RIVER_SHADER
	result.render_priority = RIVER_RENDER_PRIORITY
	for key: StringName in [&"albedo_height", &"layer_tint"]:
		result.set_shader_parameter(key, ground.get_shader_parameter(key))
	result.set_shader_parameter(&"layer_repeat", ground.get_shader_parameter(&"layer_repeat_far"))
	result.set_shader_parameter(&"normal_map", WaterPlane.normal_texture(RIVER_NORMAL_SIZE))
	result.set_shader_parameter(&"units_per_m", MapScale.to_units(1.0))
	result.set_shader_parameter(&"bank_m", FeatureRibbonPlanner.RIVER_BANK_M)
	result.set_shader_parameter(&"bank_k", FeatureRibbonPlanner.BANK_PER_WATER)
	result.set_shader_parameter(&"flow_speed", RIVER_FLOW_SPEED_M if flow else 0.0)
	return result


## Fallback matt grey-brown road (no ground material); blue-grey river with a slight specular.
static func material(kind: FeatureRibbonPlanner.Kind) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.cull_mode = BaseMaterial3D.CULL_DISABLED
	result.roughness = 1.0
	result.albedo_color = FeatureRibbonPlanner.ROAD_COLOR
	if kind == FeatureRibbonPlanner.Kind.RIVER:
		result.albedo_color = FeatureRibbonPlanner.RIVER_COLOR
		result.roughness = FeatureRibbonPlanner.RIVER_ROUGHNESS
		result.metallic_specular = FeatureRibbonPlanner.RIVER_SPECULAR
	return result
