class_name WaterSurfaces
extends RefCounted
## The water meshes of a map with real water (TASK-223e, ADR 0034 decision 4): one flat surface
## per river reach at the reach's own surface profile (flat across, falling along; Catmull-Rom
## smoothed through the data points) and one per lake at its level, so the ground defines the
## shoreline. The global WaterPlane stays for the sea. Shader: water_surface.gdshader.
## Planning is pure (`reach_plan`, `reach_arrays`, `lake_arrays`); `build` makes the nodes.

const SHADER := preload("res://assets/shaders/water_surface.gdshader")
const NORMAL_SIZE := 256
## Downstream speed of the ripples, metres per second (GraphicsQuality `river_flow`).
const FLOW_SPEED_M := 0.4
## A source's first metres fade in: this many half widths (at least MIN_FADE_M).
const FADE_HALF_WIDTHS := 3.0
const MIN_FADE_M := 12.0
const NODE := "WaterSurfaces"
## Draw order: below the roads, above the terrain.
const RENDER_PRIORITY := -1


## The container node: "Reaches" and "Lakes" meshes (either may be missing).
static func build(water: WaterTerrain, quality: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = NODE
	if water == null:
		return root
	var settings := WaterBankSettings.shipped()
	var flow: bool = quality.get("river_flow", true)
	var reaches := reach_arrays(water, settings)
	if not reaches.is_empty():
		root.add_child(_instance("Reaches", reaches, water, settings, false, flow))
	var lakes := lake_arrays(water, settings)
	if not lakes.is_empty():
		root.add_child(_instance("Lakes", lakes, water, settings, true, flow))
	return root


## The smoothed centre line of `reach`: {points: PackedVector2Array, width, surface and along:
## PackedFloat32Array, all in metres}. Positions
## pass through every data point (Catmull-Rom), width and surface are linear between them so the
## surface never rises downstream.
static func reach_plan(reach: WaterNetwork.Reach, settings: WaterBankSettings) -> Dictionary:
	var pts := PackedVector2Array()
	var widths := PackedFloat32Array()
	var levels := PackedFloat32Array()
	var n := reach.points.size()
	for i in n - 1:
		var p0 := reach.points[maxi(i - 1, 0)]
		var p1 := reach.points[i]
		var p2 := reach.points[i + 1]
		var p3 := reach.points[mini(i + 2, n - 1)]
		var steps := clampi(
			ceili(p1.distance_to(p2) / settings.smooth_step_m), 1, settings.smooth_max
		)
		for k in steps:
			var t := float(k) / steps
			pts.append(catmull_rom(p0, p1, p2, p3, t))
			widths.append(lerpf(reach.width[i], reach.width[i + 1], t))
			levels.append(lerpf(reach.surface[i], reach.surface[i + 1], t))
	pts.append(reach.points[n - 1])
	widths.append(reach.width[n - 1])
	levels.append(reach.surface[n - 1])
	var along := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		along.append(along[i - 1] + pts[i].distance_to(pts[i - 1]))
	return {"points": pts, "width": widths, "surface": levels, "along": along}


## Uniform Catmull-Rom point between `p1` and `p2` (t 0..1).
static func catmull_rom(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return (
		0.5
		* (
			2.0 * p1
			+ (p2 - p0) * t
			+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
			+ (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3
		)
	)


## Mesh arrays (ArrayMesh surface arrays with CUSTOM0 as 4 floats) of all reaches, empty without.
static func reach_arrays(water: WaterTerrain, settings: WaterBankSettings) -> Array:
	var net := water.network
	var mpu := water.metres_per_unit
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var tangents := PackedFloat32Array()
	var custom := PackedFloat32Array()
	var indices := PackedInt32Array()
	for r in net.reaches.size():
		var reach := net.reaches[r]
		var plan := reach_plan(reach, settings)
		var pts: PackedVector2Array = plan["points"]
		var widths: PackedFloat32Array = plan["width"]
		var levels: PackedFloat32Array = plan["surface"]
		var along: PackedFloat32Array = plan["along"]
		var fade_start := not _starts_at_junction(net, r)
		var base := vertices.size()
		for i in pts.size():
			var hw := widths[i] * 0.5
			var reach_m := hw + settings.mesh_margin_m + settings.mesh_margin_share * hw
			var across := reach_m / hw
			var normal := WaterGeom.vertex_normal(pts, i)
			var y := water.to_world_y(levels[i])
			var fade := 1.0
			if fade_start:
				fade = clampf(along[i] / maxf(MIN_FADE_M, FADE_HALF_WIDTHS * hw), 0.0, 1.0)
			for side in 2:
				var sign := 1.0 if side == 0 else -1.0
				var p := (pts[i] + normal * sign * reach_m) / mpu
				vertices.append(Vector3(p.x, y, p.y))
				normals.append(Vector3.UP)
				uvs.append(Vector2(along[i], sign * across))
				tangents.append_array([1.0, 0.0, 0.0, 1.0])
				custom.append_array([normal.x * sign, normal.y * sign, hw, fade])
		for i in pts.size() - 1:
			var a := base + 2 * i
			indices.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
	if vertices.is_empty():
		return []
	return _arrays(vertices, normals, indices, uvs, tangents, custom)


## Mesh arrays of all lakes and ponds (one flat polygon each at its level, grown past the shore),
## empty without. Islands are left to the ground (it stands above the level).
static func lake_arrays(water: WaterTerrain, settings: WaterBankSettings) -> Array:
	var net := water.network
	var mpu := water.metres_per_unit
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for body in net.bodies:
		if body.kind != WaterGeometry.PolygonKind.STILL:
			continue
		var y := water.to_world_y(body.level)
		for ring in grown_rings(body.rings[0], settings.lake_margin_m):
			var tris := Geometry2D.triangulate_polygon(ring)
			if tris.is_empty():
				continue
			var base := vertices.size()
			for p in ring:
				var q := p / mpu
				vertices.append(Vector3(q.x, y, q.y))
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
	var custom := PackedFloat32Array()
	custom.resize(vertices.size() * 4)
	custom.fill(1.0)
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


static func _starts_at_junction(net: WaterNetwork, reach_index: int) -> bool:
	for j in net.junctions:
		if j.reach == reach_index and j.at_start:
			return true
	return false


static func _arrays(
	vertices: PackedVector3Array,
	normals: PackedVector3Array,
	indices: PackedInt32Array,
	uvs: PackedVector2Array,
	tangents: PackedFloat32Array,
	custom: PackedFloat32Array
) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


static func _instance(
	node_name: String,
	arrays: Array,
	water: WaterTerrain,
	settings: WaterBankSettings,
	lake: bool,
	flow: bool
) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	var format := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	mesh.surface_set_material(0, material(water, settings, lake, flow))
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


## The shader material of the reach (`lake` false) or lake meshes.
static func material(
	water: WaterTerrain, settings: WaterBankSettings, lake: bool, flow: bool
) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = SHADER
	result.render_priority = RENDER_PRIORITY
	result.set_shader_parameter(&"lake", lake)
	result.set_shader_parameter(&"normal_map", WaterPlane.normal_texture(NORMAL_SIZE))
	result.set_shader_parameter(&"units_per_m", 1.0 / water.metres_per_unit)
	result.set_shader_parameter(&"y_per_m", water.vertical.x)
	result.set_shader_parameter(&"detail_share", settings.detail_share)
	result.set_shader_parameter(&"flow_speed", FLOW_SPEED_M if flow else 0.0)
	return result
