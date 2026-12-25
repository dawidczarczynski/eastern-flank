class_name TownWireMesh
extends RefCounted
## The wires of the village power lines as strips (TASK-274f): a CPU mesh per chunk, because a wire
## needs the ground at both of its poles. town_wires.gdshader widens it across the view; NORMAL is
## the wire's direction, UV.x its two edges, UV.y the metres to the next wire inwards (0: the outer
## pair, always drawn). Pure, any thread.

const EDGES: PackedVector2Array = [
	Vector2(-1, 0), Vector2(-1, 0), Vector2(1, 0), Vector2(-1, 0), Vector2(1, 0), Vector2(1, 0)
]


## The strips of `spans` (TownSupply.Span) in world units relative to `origin` (world units);
## `ground` = Callable(Vector2 world units) -> world units. null without a span.
static func build(
	spans: Array, rules: TownFenceRules, origin: Vector2, mpu: float, ground: Callable
) -> ArrayMesh:
	if spans.is_empty():
		return null
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var shift := Vector3(origin.x, 0.0, origin.y)
	for span: TownSupply.Span in spans:
		for wire in rules.wire_across_m.size():
			var apart := apart_of(wire, rules)
			var points := points_of(span, wire, rules, mpu, ground)
			for k in points.size() - 1:
				var a := points[k] - shift
				var b := points[k + 1] - shift
				# One direction per point, so that the pieces of a wire meet.
				var way_a := (points[k + 1] - points[maxi(k - 1, 0)]).normalized()
				var way_b := (points[mini(k + 2, points.size() - 1)] - points[k]).normalized()
				vertices.append_array([a, b, b, a, b, a])
				normals.append_array([way_a, way_b, way_b, way_a, way_b, way_a])
				for edge in EDGES:
					uvs.append(Vector2(edge.x, apart))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Metres from an inner wire to the nearest other one; 0 for the outermost on each side. From far
## away the inner ones run into their neighbours, so the shader leaves them out.
static func apart_of(wire: int, rules: TownFenceRules) -> float:
	var own := rules.wire_across_m[wire]
	var out := INF
	var outer := true
	for other in rules.wire_across_m.size():
		var across := rules.wire_across_m[other]
		if other != wire:
			out = minf(out, absf(across - own))
		if signf(across) == signf(own) and absf(across) > absf(own):
			outer = false
	return 0.0 if outer else out


## The points of wire `wire` of `span`, world units: a parabola between its insulators.
static func points_of(
	span: TownSupply.Span, wire: int, rules: TownFenceRules, mpu: float, ground: Callable
) -> PackedVector3Array:
	var across := rules.wire_across_m[wire]
	var a := span.a + TownFences.out_of(span.dir_a, 1) * across
	var b := span.b + TownFences.out_of(span.dir_b, 1) * across
	var up := rules.wire_height_m
	var from := Vector3(a.x / mpu, _height(span.a, mpu, ground) + up / mpu, a.y / mpu)
	var to := Vector3(b.x / mpu, _height(span.b, mpu, ground) + up / mpu, b.y / mpu)
	var out := PackedVector3Array()
	for k in rules.wire_segments + 1:
		var t := float(k) / rules.wire_segments
		var p := from.lerp(to, t)
		p.y -= 4.0 * t * (1.0 - t) * span.sag / mpu
		out.append(p)
	return out


static func _height(p: Vector2, mpu: float, ground: Callable) -> float:
	return float(ground.call(p / mpu)) if ground.is_valid() else 0.0
