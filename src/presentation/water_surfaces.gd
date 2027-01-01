class_name WaterSurfaces
extends RefCounted
## The water meshes of a map with real water (TASK-223e, ADR 0034 decision 4): one flat surface
## per river reach at the reach's own surface profile (flat across, falling along; Catmull-Rom
## smoothed through the data points) and one per lake at its level, so the ground defines the
## shoreline. A reach narrower than the near mesh can hold (ditches, streams: draws_surface) has
## no surface: the ground lies at its level and the terrain shader paints its water along the
## smooth outline. The global WaterPlane stays for the sea. Shader: water_surface.gdshader.
## Planning is pure (`reach_plan`, `reach_arrays`, `lake_arrays`); `build` makes the nodes.

const SHADER := preload("res://assets/shaders/water_surface.gdshader")
## The lakes of the battle look (TASK-317e, SceneWater).
const LAKE_SCENE_SHADER := "res://assets/shaders/water_lake_scene.gdshader"
## The rivers of the battle look (TASK-331): the lakes' water with ripples that run downstream.
const RIVER_SCENE_SHADER := "res://assets/shaders/water_river_scene.gdshader"
## Farthest a river area of the data reaches past a strip's edge (metres), the step it is walked in
## and the metres the strip runs on over the area's own edge.
const AREA_MOST_M := 40.0
const AREA_STEP_M := 0.5
const AREA_SPARE_M := 2.0
const NORMAL_SIZE := 256
## A source's first metres fade in: this many half widths (at least MIN_FADE_M).
const FADE_HALF_WIDTHS := 3.0
const MIN_FADE_M := 12.0
## A reach that ends in a lake fades out over its last this many widths (the lake mesh takes over).
const LAKE_FADE_WIDTHS := 2.5
## A reach start this close (metres) to a confluence continues the reach that ends there.
const JOIN_M := 15.0
## A source start or a dead end (no junction) tapers to this share of its width (TIP_SHARE) over
## its last TAPER_WIDTHS widths (at least TAPER_MIN_M) and fades out over the same stretch.
const TIP_SHARE := 0.2
const TAPER_WIDTHS := 3.0
const TAPER_MIN_M := 8.0
## A reach end this close (metres) to the edge of the water area is the area clipping the reach,
## not a dead end: no taper, no fade.
const EDGE_M := 12.0
## A reach strip at a mouth (TASK-229) fades out from this lake share of the colour to the shore.
const MOUTH_FADE_FROM := 0.35
const NODE := "WaterSurfaces"
## Draw order: below the roads, above the terrain.
const RENDER_PRIORITY := -1
## The lakes of the battle look are drawn before the rivers that run on over them.
const SCENE_LAKE_PRIORITY := -2

## The mesh arrays `prepare` started, for the next `build` of the same water: [water, WorkerParts].
static var _prepared: Array = []


## Starts making the mesh arrays of `water` on the worker pool (TASK-303: MapView calls it as soon
## as the water is shaped); the next `build` of it joins them. A start no build took is dropped.
static func prepare(water: WaterTerrain, threads: bool) -> void:
	_take_prepared()
	if water == null or not threads:
		return
	var settings := WaterBankSettings.shipped()
	var look := WaterLookSettings.shipped()
	var scene := SceneGround.water()
	var make := func(n: int) -> Array:
		return (
			_reaches_of(water, settings, look, scene)
			if n == 0
			else lake_arrays(water, settings, look)
		)
	_prepared = [water, WorkerParts.start(2, make, true, "Water meshes")]


## Joins and drops the arrays no `build` took (the view goes away mid-build).
static func discard_prepared() -> void:
	_take_prepared()


## Joins and forgets the prepared arrays: [water, [reach arrays, lake arrays]], empty without.
static func _take_prepared() -> Array:
	if _prepared.is_empty():
		return []
	var parts: WorkerParts = _prepared[1]
	var taken := [_prepared[0], parts.results()]
	_prepared = []
	return taken


## The container node: "Reaches" and "Lakes" meshes (either may be missing); `bind_field_of`
## completes the lakes' material.
static func build(water: WaterTerrain, quality: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = NODE
	if water == null:
		return root
	var settings := WaterBankSettings.shipped()
	var look := WaterLookSettings.shipped()
	var flow: bool = quality.get("river_flow", true)
	var taken := _take_prepared()
	var ready: Array = taken[1] if not taken.is_empty() and taken[0] == water else []
	var reaches: Array = (
		_reaches_of(water, settings, look, SceneGround.water()) if ready.is_empty() else ready[0]
	)
	if not reaches.is_empty():
		root.add_child(_instance("Reaches", reaches, water, settings, look, false, flow))
	var lakes: Array = lake_arrays(water, settings, look) if ready.is_empty() else ready[1]
	if not lakes.is_empty():
		root.add_child(_instance("Lakes", lakes, water, settings, look, true, flow))
	return root


## The reaches' arrays of the battle look (`scene`) or of LOW (null).
static func _reaches_of(
	water: WaterTerrain, settings: WaterBankSettings, look: WaterLookSettings, scene: SceneWater
) -> Array:
	if scene != null:
		return scene_reach_arrays(water, settings, look, scene)
	return reach_arrays(water, settings, look)


## The materials of the battle look's rivers and lakes under `parent`; empty on LOW.
static func _scene_materials(parent: Node3D) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	if SceneGround.water() == null:
		return out
	for child: String in ["/Reaches", "/Lakes"]:
		var node := parent.get_node_or_null(NodePath(NODE + child)) as MeshInstance3D
		if node != null:
			out.append(node.mesh.surface_get_material(0) as ShaderMaterial)
	return out


## Hands the water field (WaterField.shared, joined here) to the lake material under `parent`'s
## WaterSurfaces node: MapView calls it once the build is done (TASK-303: the field is stamped on a
## worker meanwhile). The lake mesh is clipped to the smooth outline of the field (the mesh is grown
## past the shore so that the terrain cuts it; the outline is the shore).
static func bind_field_of(parent: Node3D, water: WaterTerrain) -> void:
	if water != null and SceneGround.water() != null:
		_bind_scene_field(_scene_materials(parent), water)
		return
	var lakes := parent.get_node_or_null(NodePath(NODE + "/Lakes")) as MeshInstance3D
	if lakes == null or water == null:
		return
	var lake_material := lakes.mesh.surface_get_material(0) as ShaderMaterial
	var field := WaterField.shared(water)
	var mpu := water.metres_per_unit
	lake_material.set_shader_parameter(&"outline_field", WaterField.shared_textures()[1])
	lake_material.set_shader_parameter(
		&"outline_rect",
		Vector4(
			field.rect_m.position.x / mpu,
			field.rect_m.position.y / mpu,
			field.size.x * field.texel_m / mpu,
			field.size.y * field.texel_m / mpu
		)
	)
	lake_material.set_shader_parameter(&"outline_range", WaterField.RANGE_M)
	lake_material.set_shader_parameter(&"clip_to_outline", true)
	lake_material.set_shader_parameter(&"outline_on", true)
	lake_material.set_shader_parameter(&"mouth_field", WaterField.shared_textures()[3])
	lake_material.set_shader_parameter(
		&"mouth_rect",
		Vector4(
			field.rect_m.position.x / mpu,
			field.rect_m.position.y / mpu,
			field.level_size.x * WaterField.LEVEL_TEXEL_M / mpu,
			field.level_size.y * WaterField.LEVEL_TEXEL_M / mpu
		)
	)


## bind_field_of for the rivers and lakes of the battle look: both take both distances, so that they
## agree where they meet.
static func _bind_scene_field(materials: Array[ShaderMaterial], water: WaterTerrain) -> void:
	if materials.is_empty():
		return
	var field := WaterField.shared(water)
	var mpu := water.metres_per_unit
	var size := Vector2(field.size) * field.texel_m / mpu
	var from := field.rect_m.position / mpu
	for target in materials:
		target.set_shader_parameter(&"outline_field", WaterField.shared_textures()[1])
		target.set_shader_parameter(&"river_field", WaterField.shared_textures()[0])
		target.set_shader_parameter(&"outline_rect", Vector4(from.x, from.y, size.x, size.y))
		target.set_shader_parameter(&"outline_range", WaterField.RANGE_M)
		target.set_shader_parameter(&"outline_on", true)


## bind_forest for the WaterSurfaces node under `parent` and the stand mask of `fill` (the tree line
## the water mirrors near its shores; MapView calls it once the forest is set up).
static func bind_forest_of(parent: Node3D, fill: ForestFill, quality: Dictionary) -> void:
	if fill != null:
		var root := parent.get_node_or_null(NodePath(NODE)) as Node3D
		bind_forest(root, fill.mask_image(), fill.area, quality)


## Hands the forest stand mask to the water materials (the bank reflection, TASK-223i): `mask` is
## ForestFill.mask_image() over world rectangle `area` (units). Without a mask the reflection stays
## off (a sky-only look, also the LOW quality look).
static func bind_forest(root: Node3D, mask: Image, area: Rect2, quality: Dictionary = {}) -> void:
	if root == null or mask == null or not quality.get("water_reflections", true):
		return
	var texture := ImageTexture.create_from_image(mask)
	var rect := Vector4(area.position.x, area.position.y, area.end.x, area.end.y)
	for child in root.get_children():
		var mesh_instance := child as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		var shader_material := mesh_instance.mesh.surface_get_material(0) as ShaderMaterial
		if shader_material == null:
			continue
		shader_material.set_shader_parameter(&"forest_mask", texture)
		shader_material.set_shader_parameter(&"forest_area", rect)
		shader_material.set_shader_parameter(&"bank_reflection", true)
		shader_material.set_shader_parameter(&"forest_on", true)


## The centre line of `reach` for the meshes and the water field: {points: PackedVector2Array,
## width, surface and along: current: PackedFloat32Array, all in metres (current m/s)}. The line is
## already smooth (WaterSmoothing, applied once when the network is built) so it is taken as it is,
## the same line the terrain and the banks use; a long straight segment is only split (linearly)
## so the tapers and fades have vertices to act on.
static func reach_plan(
	reach: WaterNetwork.Reach, settings: WaterBankSettings, taper_start := false, taper_end := false
) -> Dictionary:
	var pts := PackedVector2Array()
	var widths := PackedFloat32Array()
	var levels := PackedFloat32Array()
	var currents := PackedFloat32Array()
	var has_current := reach.current.size() == reach.points.size()
	var n := reach.points.size()
	for i in n - 1:
		var steps := clampi(
			ceili(reach.points[i].distance_to(reach.points[i + 1]) / settings.smooth_step_m),
			1,
			settings.smooth_max
		)
		for k in steps:
			var t := float(k) / steps
			pts.append(reach.points[i].lerp(reach.points[i + 1], t))
			widths.append(lerpf(reach.width[i], reach.width[i + 1], t))
			levels.append(lerpf(reach.surface[i], reach.surface[i + 1], t))
			if has_current:
				currents.append(lerpf(reach.current[i], reach.current[i + 1], t))
	pts.append(reach.points[n - 1])
	widths.append(reach.width[n - 1])
	levels.append(reach.surface[n - 1])
	if has_current:
		currents.append(reach.current[n - 1])
	else:
		currents.resize(pts.size())
	var along := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		along.append(along[i - 1] + pts[i].distance_to(pts[i - 1]))
	if taper_start or taper_end:
		var total := along[along.size() - 1]
		for i in pts.size():
			widths[i] *= taper_at(taper_start, taper_end, along[i], total, widths[i])
	return {"points": pts, "width": widths, "surface": levels, "along": along, "current": currents}


## Catmull-Rom point between `p1` and `p2` (t 0..1), see WaterSmoothing.
static func catmull_rom(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	return WaterSmoothing.catmull_rom(p0, p1, p2, p3, t)


## Narrowest water (metres) that gets a surface mesh: the channel the near terrain mesh can hold
## (WaterTerrainSettings.bed_min_steps near mesh steps); a narrower one is carved flat at its level
## (WaterTerrain.drawn_height_at) and painted by the terrain shader.
static func min_surface_width_m(water: WaterTerrain) -> float:
	var settings := water.settings if water.settings != null else WaterTerrainSettings.shipped()
	return settings.bed_min_steps * TerrainNear.STEP * water.metres_per_unit


## True when `reach` is drawn as a surface mesh: somewhere at least min_surface_width_m wide.
static func draws_surface(reach: WaterNetwork.Reach, water: WaterTerrain) -> bool:
	var limit := min_surface_width_m(water)
	for w in reach.width:
		if w >= limit:
			return true
	return false


## Mesh arrays (ArrayMesh surface arrays with CUSTOM0 as 4 floats) of the reaches that get a
## surface (draws_surface), empty without.
static func reach_arrays(
	water: WaterTerrain, settings: WaterBankSettings, look: WaterLookSettings = null
) -> Array:
	if look == null:
		look = WaterLookSettings.shipped()
	var net := water.network
	var mpu := water.metres_per_unit
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var tangents := PackedFloat32Array()
	var custom := PackedFloat32Array()
	var flows := PackedVector2Array()
	var indices := PackedInt32Array()
	for r in net.reaches.size():
		var reach := net.reaches[r]
		if not draws_surface(reach, water):
			continue
		var fade_start := not starts_at_junction(net, r)
		var has_mouth := _has_mouth(net, r)
		var fade_end := ends_in_lake(net, r) and not has_mouth
		var dead_end := ends_dead(net, r, water.area)
		var plan := reach_plan(reach, settings, tapers_start(net, r, water.area), dead_end)
		var pts: PackedVector2Array = plan["points"]
		var widths: PackedFloat32Array = plan["width"]
		var levels: PackedFloat32Array = plan["surface"]
		var along: PackedFloat32Array = plan["along"]
		var currents: PackedFloat32Array = plan["current"]
		var total := along[along.size() - 1]
		var base := vertices.size()
		for i in pts.size():
			var hw := widths[i] * 0.5
			var reach_m := hw + settings.mesh_margin_m + settings.mesh_margin_share * hw
			var across := reach_m / hw
			var normal := WaterGeom.vertex_normal(pts, i)
			var y := water.to_world_y(levels[i])
			var fade := fade_at(fade_start, fade_end, along[i], total, hw, dead_end)
			# A mouth (TASK-229): the colour turns into the lake's along the funnel and the strip
			# fades out into the lake's own surface.
			var share := WaterMouths.reach_lake_share(net, r, along[i]) if has_mouth else 0.0
			fade *= mouth_fade(share)
			var ripple_speed := look.ripple_speed(currents[i])
			for side in 2:
				var sign := 1.0 if side == 0 else -1.0
				var p := (pts[i] + normal * sign * reach_m) / mpu
				vertices.append(Vector3(p.x, y, p.y))
				normals.append(Vector3.UP)
				uvs.append(Vector2(along[i], sign * across))
				tangents.append_array([1.0, 0.0, 0.0, 1.0])
				custom.append_array([normal.x * sign, normal.y * sign, hw, fade])
				flows.append(Vector2(ripple_speed, share))
		for i in pts.size() - 1:
			var a := base + 2 * i
			indices.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
	if vertices.is_empty():
		return []
	return _arrays(vertices, normals, indices, uvs, tangents, custom, flows)


## The reaches of the battle look (TASK-331), streams too narrow for a surface on LOW among them:
## arrays as reach_arrays with TANGENT = the direction downstream, UV2 = (ripple speed, the lake's
## share of the ripples) and COLOR.r = the share of a pond's colour. A reach runs on under the lake
## it meets and fades out inside a wider river it joins; sources and dead ends run out to a point.
## Where a river area of the data is wider than the reach the strip covers it (COLOR.g = 1): the
## shader takes the shore from the water field there.
static func scene_reach_arrays(
	water: WaterTerrain, settings: WaterBankSettings, look: WaterLookSettings, scene: SceneWater
) -> Array:
	var net := water.network
	var mpu := water.metres_per_unit
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var tangents := PackedFloat32Array()
	var custom := PackedFloat32Array()
	var flows := PackedVector2Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	var before := _flow_starts(net)
	for r in net.reaches.size():
		var plan := reach_plan(
			net.reaches[r],
			settings,
			tapers_start(net, r, water.area),
			ends_dead(net, r, water.area)
		)
		var from := _scene_end(net, look, scene, r, true)
		var to := _scene_end(net, look, scene, r, false)
		if from["lake"]:
			_run_on(plan, true, scene.river_overlap_m)
		if to["lake"]:
			_run_on(plan, false, scene.river_overlap_m)
		var pts: PackedVector2Array = plan["points"]
		var widths: PackedFloat32Array = plan["width"]
		var levels: PackedFloat32Array = plan["surface"]
		var along: PackedFloat32Array = plan["along"]
		var currents: PackedFloat32Array = plan["current"]
		var total := along[along.size() - 1]
		var source := not starts_at_junction(net, r)
		var dead_end := ends_dead(net, r, water.area)
		var base := vertices.size()
		var areas := _area_sides(net, pts, widths)
		for i in pts.size():
			var hw := widths[i] * 0.5
			var normal := WaterGeom.vertex_normal(pts, i)
			var down := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
			var y := water.to_world_y(levels[i])
			var fade := _join_fade(from, along[i]) * _join_fade(to, total - along[i])
			if source:
				fade *= clampf(along[i] / scene.river_tip_m, 0.0, 1.0)
			if dead_end:
				fade *= clampf((total - along[i]) / scene.river_tip_m, 0.0, 1.0)
			var near_from := _lake_share(from, along[i], scene)
			var near_to := _lake_share(to, total - along[i], scene)
			var pond := maxf(near_from * float(from["pond"]), near_to * float(to["pond"]))
			for side in 2:
				var sign := 1.0 if side == 0 else -1.0
				var beside := areas[2 * i + side]
				var reach_m := hw + settings.mesh_margin_m + settings.mesh_margin_share * hw
				reach_m = maxf(reach_m, hw + beside)
				var p := (pts[i] + normal * sign * reach_m) / mpu
				vertices.append(Vector3(p.x, y, p.y))
				normals.append(Vector3.UP)
				uvs.append(Vector2(before[r] + along[i], sign * reach_m / hw))
				tangents.append_array([down.x, 0.0, down.y, 1.0])
				custom.append_array([normal.x * sign, normal.y * sign, hw, fade])
				flows.append(Vector2(look.ripple_speed(currents[i]), maxf(near_from, near_to)))
				colours.append(Color(pond, 1.0 if beside > 0.0 else 0.0, 0.0))
		for i in pts.size() - 1:
			var a := base + 2 * i
			indices.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
	if vertices.is_empty():
		return []
	var arrays := _arrays(vertices, normals, indices, uvs, tangents, custom, flows)
	arrays[Mesh.ARRAY_COLOR] = colours
	return arrays


## Metres of flow before each reach's start: a reach that goes on where another one ends carries the
## ripples of that one on without a jump.
static func _flow_starts(net: WaterNetwork) -> PackedFloat32Array:
	var from := PackedInt32Array()
	from.resize(net.reaches.size())
	from.fill(-1)
	for j in net.junctions:
		if j.kind != WaterNetwork.JunctionKind.CONFLUENCE or j.at_start or j.other < 0:
			continue
		if j.position.distance_to(net.reaches[j.other].points[0]) <= JOIN_M and from[j.other] < 0:
			from[j.other] = j.reach
	var out := PackedFloat32Array()
	for r in net.reaches.size():
		var sum := 0.0
		var up := from[r]
		var steps := 0
		while up >= 0 and steps < net.reaches.size():
			sum += net.reaches[up].length()
			up = from[up]
			steps += 1
		out.append(sum)
	return out


## How far (metres) the river areas of the data reach past the edges of a strip, two entries a point
## (left, right as the vertices), 0 where the strip is the whole river. A point takes the largest of
## its neighbours too, so that the strip covers the area between two points.
static func _area_sides(
	net: WaterNetwork, pts: PackedVector2Array, widths: PackedFloat32Array
) -> PackedFloat32Array:
	var beside := PackedFloat32Array()
	for i in pts.size():
		var normal := WaterGeom.vertex_normal(pts, i)
		for side in 2:
			var out := normal * (1.0 if side == 0 else -1.0)
			beside.append(area_beyond(net, pts[i] + out * widths[i] * 0.5, out))
	var result := PackedFloat32Array()
	for k in beside.size():
		var most := beside[k]
		for step: int in [-4, -2, 2, 4]:
			if k + step >= 0 and k + step < beside.size():
				most = maxf(most, beside[k + step])
		result.append(most + AREA_SPARE_M if most > 0.0 else 0.0)
	return result


## How far (metres) the river area at `edge`, a point on a strip's edge, reaches on along `out`.
static func area_beyond(net: WaterNetwork, edge: Vector2, out: Vector2) -> float:
	var at := AREA_STEP_M
	while at < AREA_MOST_M and net.body_at(edge + out * at, false) >= 0:
		at += AREA_STEP_M
	return at - AREA_STEP_M


## What the start (`at_start`) or the end of reach `r` meets: {"lake": it is a still body's, "gap":
## metres to where the lake's own water begins (the tip of its bay), "pond": 1 for a pond, "join":
## metres over which it fades out inside another river, 0 without one}.
static func _scene_end(
	net: WaterNetwork, look: WaterLookSettings, scene: SceneWater, r: int, at_start: bool
) -> Dictionary:
	var out := {"lake": false, "gap": 0.0, "pond": 0.0, "join": 0.0}
	for j in net.junctions:
		if j.reach != r or j.at_start != at_start:
			continue
		if j.kind == WaterNetwork.JunctionKind.CONFLUENCE:
			var near := net.nearest_reach(j.position, JOIN_M, r)
			if near.is_empty():
				continue
			var other := net.reaches[int(near["reach"])]
			var at: Vector2 = near["point"]
			# A river that goes on in the next reach is one river: no fade at the joint.
			var ends := minf(
				at.distance_to(other.points[0]),
				at.distance_to(other.points[other.points.size() - 1])
			)
			if ends > float(near["width"]) * 0.5:
				out["join"] = scene.river_join_share * float(near["width"]) * 0.5
		elif j.other >= 0 and j.other < net.bodies.size():
			var body := net.bodies[j.other]
			if body.kind == WaterGeometry.PolygonKind.STILL:
				out["lake"] = true
				out["pond"] = 1.0 if look.is_pond(absf(_area(body.rings[0]))) else 0.0
	if out["lake"]:
		for mouth in net.mouths:
			if mouth.reach == r and mouth.at_start == at_start:
				out["gap"] = mouth.length_m
	return out


static func _join_fade(end: Dictionary, away: float) -> float:
	var over: float = end["join"]
	return 1.0 if over <= 0.0 else smoothstep(0.0, over, away)


## The lake's share of the ripples and of the pond's colour `away` metres from the end `end` of the
## mesh: whole from the tip of the lake's bay on, none river_mouth_m before it.
static func _lake_share(end: Dictionary, away: float, scene: SceneWater) -> float:
	if not end["lake"]:
		return 0.0
	return (
		1.0 - smoothstep(0.0, scene.river_mouth_m, away - scene.river_overlap_m - float(end["gap"]))
	)


## Lets the plan of a reach run on straight for `over` metres past its start or its end.
static func _run_on(plan: Dictionary, at_start: bool, over: float) -> void:
	var pts: PackedVector2Array = plan["points"]
	var at := 0 if at_start else pts.size() - 1
	var inner := pts[1] if at_start else pts[pts.size() - 2]
	var point := pts[at] + (pts[at] - inner).normalized() * over
	var to := 0 if at_start else pts.size()
	pts.insert(to, point)
	plan["points"] = pts
	for key: String in ["width", "surface", "current"]:
		var values: PackedFloat32Array = plan[key]
		values.insert(to, values[at])
		plan[key] = values
	var along: PackedFloat32Array = plan["along"]
	if at_start:
		for i in along.size():
			along[i] += over
		along.insert(0, 0.0)
	else:
		along.append(along[along.size() - 1] + over)
	plan["along"] = along


## Mesh arrays of all lakes and ponds (one flat polygon each at its level, grown past the shore),
## empty without. Islands are left to the ground (it stands above the level).
static func lake_arrays(
	water: WaterTerrain, settings: WaterBankSettings, look: WaterLookSettings = null
) -> Array:
	if look == null:
		look = WaterLookSettings.shipped()
	var net := water.network
	var mpu := water.metres_per_unit
	var vertices := PackedVector3Array()
	var custom := PackedFloat32Array()
	var indices := PackedInt32Array()
	for body in net.bodies:
		if body.kind != WaterGeometry.PolygonKind.STILL:
			continue
		var y := water.to_world_y(body.level)
		var pond := 1.0 if look.is_pond(absf(_area(body.rings[0]))) else 0.0
		for ring in grown_rings(body.rings[0], settings.lake_margin_m):
			var tris := Geometry2D.triangulate_polygon(ring)
			if tris.is_empty():
				continue
			var base := vertices.size()
			for p in ring:
				var q := p / mpu
				vertices.append(Vector3(q.x, y, q.y))
				custom.append_array([pond, 1.0, 1.0, 1.0])
			for t in tris:
				indices.append(base + t)
	if vertices.is_empty():
		return []
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	var uvs := PackedVector2Array()
	uvs.resize(vertices.size())
	var tangents := PackedFloat32Array()
	for i in vertices.size():
		tangents.append_array([1.0, 0.0, 0.0, 1.0])
	return _arrays(vertices, normals, indices, uvs, tangents, custom)


## `ring` grown outwards by `margin_m` (whatever its winding): the polygons the offset leaves.
static func grown_rings(ring: PackedVector2Array, margin_m: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if margin_m <= 0.0:
		out.append(ring)
		return out
	var area := absf(_area(ring))
	for candidate in [ring, _reversed(ring)]:
		var grown := Geometry2D.offset_polygon(candidate, margin_m, Geometry2D.JOIN_ROUND)
		var total := 0.0
		for g in grown:
			total += absf(_area(g))
		if not grown.is_empty() and total >= area:
			out.append_array(grown)
			return out
	out.append(ring)
	return out


static func _area(ring: PackedVector2Array) -> float:
	var total := 0.0
	for i in ring.size():
		total += ring[i].cross(ring[(i + 1) % ring.size()])
	return total * 0.5


static func _reversed(ring: PackedVector2Array) -> PackedVector2Array:
	var copy := ring.duplicate()
	copy.reverse()
	return copy


## True when reach `reach_index` starts where water already is: an outflow or side arm that leaves
## another reach, or the continuation of a reach that ends in a confluence at its start (the
## junction list holds the ending reach). Such a reach is not a source and does not fade in.
static func starts_at_junction(net: WaterNetwork, reach_index: int) -> bool:
	var start := net.reaches[reach_index].points[0]
	for j in net.junctions:
		if j.reach == reach_index and j.at_start:
			return true
		if (
			j.kind == WaterNetwork.JunctionKind.CONFLUENCE
			and j.other == reach_index
			and j.position.distance_to(start) <= JOIN_M
		):
			return true
	return false


## Opacity factor of a reach strip where the lake has `share` of its colour (a mouth, TASK-229):
## whole up to the funnel's middle, gone at the shore.
static func mouth_fade(share: float) -> float:
	return 1.0 - smoothstep(MOUTH_FADE_FROM, 1.0, share)


static func _has_mouth(net: WaterNetwork, reach_index: int) -> bool:
	for mouth in net.mouths:
		if mouth.reach == reach_index:
			return true
	return false


## True when reach `reach_index` ends in a lake or pond (an inflow junction of a still body).
static func ends_in_lake(net: WaterNetwork, reach_index: int) -> bool:
	for j in net.junctions:
		if (
			j.reach == reach_index
			and not j.at_start
			and j.kind == WaterNetwork.JunctionKind.INFLOW
			and j.other >= 0
			and j.other < net.bodies.size()
			and net.bodies[j.other].kind == WaterGeometry.PolygonKind.STILL
		):
			return true
	return false


## True when reach `reach_index` ends where no water is: no junction at its end (a dead end, such as
## a ditch that stops in a field).
static func ends_dead(net: WaterNetwork, reach_index: int, area := Rect2()) -> bool:
	for j in net.junctions:
		if j.reach == reach_index and not j.at_start:
			return false
	var reach := net.reaches[reach_index]
	return _small(reach) and not _near_edge(area, reach.points[reach.points.size() - 1])


## True when the start of reach `reach_index` is a true source (no water above it, not cut by the
## edge of `area`) of a stream or ditch: it tapers in.
static func tapers_start(net: WaterNetwork, reach_index: int, area := Rect2()) -> bool:
	var reach := net.reaches[reach_index]
	return (
		not starts_at_junction(net, reach_index)
		and _small(reach)
		and not _near_edge(area, reach.points[0])
	)


static func _small(reach: WaterNetwork.Reach) -> bool:
	return (
		reach.reach_class == WaterGeometry.ReachClass.STREAM
		or reach.reach_class == WaterGeometry.ReachClass.DITCH
	)


static func _near_edge(area: Rect2, p: Vector2) -> bool:
	return area.size != Vector2.ZERO and not area.grow(-EDGE_M).has_point(p)


## Width factor of a plan vertex `along` metres from the start of a reach of `total` metres and
## `width` metres wide: 1 inside, down to TIP_SHARE at a tapered end (smooth).
static func taper_at(start: bool, end: bool, along: float, total: float, width: float) -> float:
	var length := maxf(TAPER_MIN_M, TAPER_WIDTHS * width)
	var factor := 1.0
	if start:
		factor = minf(factor, lerpf(TIP_SHARE, 1.0, smoothstep(0.0, 1.0, along / length)))
	if end:
		factor = minf(factor, lerpf(TIP_SHARE, 1.0, smoothstep(0.0, 1.0, (total - along) / length)))
	return factor


## Opacity factor 0..1 of a reach vertex `along` metres from its start (`total` = reach length,
## `half_width` metres): a source fades in over its first metres, a reach into a lake out over
## its last LAKE_FADE_WIDTHS widths.
static func fade_at(
	source: bool, into_lake: bool, along: float, total: float, half_width: float, dead_end := false
) -> float:
	var fade := 1.0
	if source:
		fade = clampf(along / maxf(MIN_FADE_M, FADE_HALF_WIDTHS * half_width), 0.0, 1.0)
	if dead_end:
		fade *= clampf((total - along) / maxf(MIN_FADE_M, FADE_HALF_WIDTHS * half_width), 0.0, 1.0)
	if into_lake:
		fade *= clampf((total - along) / (LAKE_FADE_WIDTHS * 2.0 * half_width), 0.0, 1.0)
	return fade


static func _arrays(
	vertices: PackedVector3Array,
	normals: PackedVector3Array,
	indices: PackedInt32Array,
	uvs: PackedVector2Array,
	tangents: PackedFloat32Array,
	custom: PackedFloat32Array,
	uv2 := PackedVector2Array()
) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	if not uv2.is_empty():
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


static func _instance(
	node_name: String,
	arrays: Array,
	water: WaterTerrain,
	settings: WaterBankSettings,
	look: WaterLookSettings,
	lake: bool,
	flow: bool
) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	var format := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	mesh.surface_set_material(0, material(water, settings, lake, flow, look))
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


## The shader material of the reach (`lake` false) or lake meshes; the lakes' gets the water field
## later (`bind_field_of`).
static func material(
	water: WaterTerrain,
	settings: WaterBankSettings,
	lake: bool,
	flow: bool,
	look: WaterLookSettings = null
) -> ShaderMaterial:
	if look == null:
		look = WaterLookSettings.shipped()
	var scene := SceneGround.water()
	if scene != null:
		return _scene_material(water, scene, look, settings, lake, flow)
	var result := ShaderMaterial.new()
	result.shader = SHADER
	result.render_priority = RENDER_PRIORITY
	result.set_shader_parameter(&"lake", lake)
	result.set_shader_parameter(&"normal_map", WaterPlane.normal_texture(NORMAL_SIZE))
	result.set_shader_parameter(&"units_per_m", 1.0 / water.metres_per_unit)
	result.set_shader_parameter(&"y_per_m", water.vertical.x)
	result.set_shader_parameter(&"shallow_color", look.lake_shallow if lake else look.river_shallow)
	result.set_shader_parameter(&"deep_color", look.lake_deep if lake else look.river_deep)
	# The other water's colours: a mouth (TASK-229) blends the reach into the lake and back.
	result.set_shader_parameter(
		&"blend_shallow_color", look.river_shallow if lake else look.lake_shallow
	)
	result.set_shader_parameter(&"blend_deep_color", look.river_deep if lake else look.lake_deep)
	result.set_shader_parameter(&"pond_shallow_color", look.pond_shallow)
	result.set_shader_parameter(&"pond_deep_color", look.pond_deep)
	result.set_shader_parameter(&"deep_m", look.lake_deep_m)
	result.set_shader_parameter(&"river_deep_m", look.river_deep_m)
	result.set_shader_parameter(&"reach_sky_share", look.reach_sky_share)
	result.set_shader_parameter(&"reach_specular", look.reach_specular)
	result.set_shader_parameter(&"tree_color", look.tree_color)
	result.set_shader_parameter(&"tree_height_m", look.tree_height_m)
	result.set_shader_parameter(&"reflect_reach", look.reflect_reach)
	result.set_shader_parameter(&"reflect_strength", look.reflect_strength)
	var sky := LookPreset.water_sky()
	if not sky.is_empty():
		result.set_shader_parameter(&"sky_color", sky["color"])
		result.set_shader_parameter(&"sky_strength", sky["strength"])
	result.set_shader_parameter(&"detail_share", settings.detail_share)
	result.set_shader_parameter(&"flow_scale", 1.0 if flow else 0.0)
	result.set_shader_parameter(
		&"ground_tol", Vector2(settings.ground_tol_m, settings.ground_tol_per_px_m)
	)
	return result


## The material of the lakes (TASK-317e) or of the rivers (TASK-331) with the battle look: the same
## colours of `scene` and clouds of the mood; the rivers' has the numbers of the flow besides.
static func _scene_material(
	water: WaterTerrain,
	scene: SceneWater,
	look: WaterLookSettings,
	settings: WaterBankSettings,
	lake: bool,
	flow: bool
) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = load(LAKE_SCENE_SHADER if lake else RIVER_SCENE_SHADER)
	result.render_priority = SCENE_LAKE_PRIORITY if lake else RENDER_PRIORITY
	var mood := MoodAir.current()
	var values := MoodAir.cloud_values(mood) if mood != null else {}
	(
		values
		. merge(
			{
				"normal_map": WaterPlane.normal_texture(NORMAL_SIZE),
				"units_per_m": 1.0 / water.metres_per_unit,
				"deep_color": scene.deep_color,
				"shallow_color": scene.shallow_color,
				"pond_color": scene.pond_color,
				"clear_m": scene.clear_m,
				"river_clear_m": scene.river_clear_m,
				"river_tree_share": scene.river_tree_share,
				"mirror_base": scene.mirror_base,
				"mirror_power": scene.mirror_power,
				"sky_contrast": scene.sky_contrast,
				"cloud_mass_m": scene.cloud_mass_m,
				"ripple": Vector2(scene.ripple_calm, scene.ripple_wind),
				"gust_m": scene.gust_m,
				"lee_m": scene.lee_m,
				"sun_glint": scene.sun_glint,
				"wind_dir": Wind.DIRECTION.normalized(),
				"tree_color": look.tree_color,
				"tree_height_m": look.tree_height_m,
				"mirror_light":
				Vector3(scene.mirror_light.r, scene.mirror_light.g, scene.mirror_light.b),
				"scene_reed_color": scene.reed_floor_color,
				"scene_shore": shore_values(scene),
			}
		)
	)
	if not lake:
		(
			values
			. merge(
				{
					"y_per_m": water.vertical.x,
					"ground_tol": Vector2(settings.ground_tol_m, settings.ground_tol_per_px_m),
					"river_ripple": Vector2(scene.river_ripple_calm, scene.river_ripple_fast),
					"river_fast": scene.river_fast_mps,
					"calm_width_m": scene.river_calm_width_m,
					"calm_share": scene.river_calm_share,
					"flow_scale": 1.0 if flow else 0.0,
					"river_tree_back_m": scene.river_tree_back_m,
					"lake_over_m": scene.river_lake_fade_m,
					"river_open_m": scene.river_open_m,
					"river_bank": Vector2(scene.river_bank_m, scene.river_bank_share),
				}
			)
		)
	for key: String in values:
		result.set_shader_parameter(key, values[key])
	return result


## The uniform scene_shore of scene_shore.gdshaderinc: lakes and ground take the same.
static func shore_values(scene: SceneWater) -> Vector4:
	return Vector4(scene.round_m, scene.swing_m, scene.wet_m.x, scene.wet_m.y)


## The sky that far painted water mirrors with the battle look, which has no clouds of its own: the
## mean of the dark cloud masses and the bright gaps of `mood` that scene_water.gdshaderinc mirrors.
static func mean_sky(mood: BattleMood, scene: SceneWater) -> Color:
	if mood == null:
		return Color(0.4, 0.45, 0.45)
	var bright := mood.sky_mid.srgb_to_linear().lerp(
		mood.cloud_light.srgb_to_linear(), scene.paint_sky_light
	)
	var dark := mood.cloud_dark.srgb_to_linear() * scene.paint_sky_dark
	var sky := bright.lerp(dark, 0.5 * scene.sky_contrast) * mood.sky_energy
	return Color(sky.r, sky.g, sky.b).linear_to_srgb()


## Hands the parks of `green` (null: none) to the water of the battle look, which mirrors their
## trees; nothing on LOW.
static func bind_parks_of(parent: Node3D, green: TownGreenMap) -> void:
	if green == null:
		return
	for target in _scene_materials(parent):
		target.set_shader_parameter(&"town_places", green.textures()[&"town_places"])
		target.set_shader_parameter(&"town_origin", green.origin)
		target.set_shader_parameter(&"town_per_unit", green.per_unit)
		target.set_shader_parameter(&"town_park", TownGreenMap.PLACE.PARK)
		target.set_shader_parameter(&"parks_on", true)


## Hands the shores to the water of the battle look (the floor of the reed belts); nothing on LOW.
static func bind_shore_of(parent: Node3D, shore: ShoreField) -> void:
	var materials := _scene_materials(parent)
	if materials.is_empty() or shore == null or shore.stamped == 0:
		return
	var mpu := MapScale.metres_per_unit
	var map := shore.texture()
	var from := shore.rect_m.position / mpu
	var to := shore.rect_m.end / mpu
	for target in materials:
		target.set_shader_parameter(&"shore_map", map)
		target.set_shader_parameter(&"shore_rect", Vector4(from.x, from.y, to.x, to.y))
		target.set_shader_parameter(&"shore_texel", shore.texel_m / mpu)
		target.set_shader_parameter(&"scene_reed_belt", river_reeds(SceneGround.water()))
		target.set_shader_parameter(&"scene_reeds_on", true)


## The uniform scene_reed_belt of scene_reeds.gdshaderinc: water and reed cards take the same.
static func river_reeds(scene: SceneWater) -> Vector3:
	return Vector3(scene.river_reed_share, scene.river_reed_m.x, scene.river_reed_m.y)
