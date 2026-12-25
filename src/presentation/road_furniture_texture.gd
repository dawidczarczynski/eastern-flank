class_name RoadFurnitureTexture
extends RefCounted
## The stretches of one chunk and kind as the float texture road_furniture.gdshader reads
## (TASK-218a):
## per stretch HEADER_TEXELS texels, then the road vertices of all stretches. Texels (RGBA32F):
##   0: first vertex (in the vertex block), vertex count, first instance, instance count
##   1: s_first (m), step (m), offset from the centreline (m), jitter (m)
##   2: param (sign id mask / half carriageway width m), road id, cell of item 0, lift (m)
##   3: side (+1 left, -1 right), 0, 0, 0
## and a vertex is (x, z, distance along the road in metres, ground height), x, z and the height in
## world units. The road is cut every `vertex_step_m` so the height between vertices is the
## ground's. CPU work here is per stretch and per vertex of its road, not per item.

const WIDTH := 256
const HEADER_TEXELS := 4


## {"data": PackedFloat32Array (RGBA texels), "height": rows, "slices": count, "instances": total,
## "bounds": AABB in world units} for the slices of `kind` in `slices`; empty "instances" = none.
## `ground` = Callable(Vector2 world units) -> float (world units); `earthworks`: beside a raised
## road the items stand on its embankment (TASK-301; null: none).
static func pack(
	slices: Array[Dictionary],
	kind: int,
	rules: RoadFurnitureRules,
	mpu: float,
	ground: Callable,
	earthworks: RoadEarthworks = null
) -> Dictionary:
	var headers := PackedFloat32Array()
	var verts := PackedFloat32Array()
	var count := 0
	var instances := 0
	var box_lo := Vector3(INF, INF, INF)
	var box_hi := Vector3(-INF, -INF, -INF)
	var vertex_count := 0
	for slice in slices:
		if slice["kind"] != kind:
			continue
		var line := _dense(slice["verts"], rules.vertex_step_m, mpu, ground)
		if earthworks != null and not slice.get("free", false):
			for k in line.size():
				var height := earthworks.height_at(
					slice["run"], line[k].z, slice["side"], slice["offset_m"]
				)
				if height > RoadElevation.NONE:
					line[k].w = height / mpu
		for v in line:
			verts.append_array(PackedFloat32Array([v.x, v.y, v.z, v.w]))
			box_lo = box_lo.min(Vector3(v.x, v.w, v.y))
			box_hi = box_hi.max(Vector3(v.x, v.w, v.y))
		var param := float(slice["param"])
		if kind == RoadFurnitureRules.Kind.ZEBRA:
			param = float(slice["half_m"])
		headers.append_array(
			PackedFloat32Array([vertex_count, line.size(), instances, slice["count"]])
		)
		headers.append_array(
			PackedFloat32Array(
				[slice["s_first"], slice["step"], slice["offset_m"], slice["jitter_m"]]
			)
		)
		headers.append_array(
			PackedFloat32Array([param, slice["run"], slice["cell0"], slice["lift_m"]])
		)
		headers.append_array(PackedFloat32Array([slice["side"], 0.0, 0.0, 0.0]))
		vertex_count += line.size()
		instances += int(slice["count"])
		count += 1
	if count == 0:
		return {
			"data": PackedFloat32Array(), "height": 0, "slices": 0, "instances": 0, "bounds": AABB()
		}
	var data := headers
	data.append_array(verts)
	var texels := data.size() / 4
	var rows := ceili(float(texels) / WIDTH)
	data.resize(rows * WIDTH * 4)
	var pad := 12.0 / mpu
	return {
		"data": data,
		"height": rows,
		"slices": count,
		"instances": instances,
		"bounds": AABB(box_lo - Vector3(pad, pad, pad), box_hi - box_lo + Vector3.ONE * pad * 2.0),
	}


## The texture of a pack() result.
static func image_of(packed: Dictionary) -> Image:
	var data: PackedFloat32Array = packed["data"]
	return Image.create_from_data(
		WIDTH, packed["height"], false, Image.FORMAT_RGBAF, data.to_byte_array()
	)


## The road vertices (x, z, s in metres; ScatterPolyline.packed) resampled at most `step_m` apart as
## vec4 (x, z in world units, s in metres, ground height).
static func _dense(
	line: PackedVector4Array, step_m: float, mpu: float, ground: Callable
) -> PackedVector4Array:
	var result := PackedVector4Array()
	for k in line.size():
		var a := line[k]
		var pieces := 1
		if k < line.size() - 1:
			pieces = maxi(1, ceili((line[k + 1].z - a.z) / maxf(step_m, 0.5)))
		for j in pieces if k < line.size() - 1 else 1:
			var t := float(j) / pieces
			var b := line[k + 1] if k < line.size() - 1 else a
			var x := lerpf(a.x, b.x, t)
			var z := lerpf(a.y, b.y, t)
			var s := lerpf(a.z, b.z, t)
			var p := Vector2(x, z) / mpu
			result.append(Vector4(p.x, p.y, s, ground.call(p) if ground.is_valid() else 0.0))
	return result
