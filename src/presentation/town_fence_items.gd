class_name TownFenceItems
extends RefCounted
## The GDScript twin of town_line.gdshaderinc, fence_vertex (town_fence.gdshaderinc) and the vertex
## stage of town_supply.gdshader (TASK-274f): where a vertex of an item of a TownFences stretch
## stands. Metres; the ground is Callable(Vector2 metres) -> metres (invalid: flat).

## Parts of the panel mesh (UV.x).
enum Part { PANEL, POST_FROM, POST_TO, CAP }

const FOOT_M := 0.4
const CAP_OVER_M := 0.05


## The point of `line` (ScatterPolyline.packed) `s` metres along, going straight on beyond its ends:
## x, z, and the direction there.
static func point(line: PackedVector4Array, s: float) -> Vector4:
	var last := line[line.size() - 1].z
	var on := clampf(s, line[0].z, last)
	var lo := 0
	var hi := line.size() - 2
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if line[mid].z <= on:
			lo = mid
		else:
			hi = mid - 1
	var a := line[lo]
	var b := line[lo + 1]
	var t := clampf((on - a.z) / maxf(b.z - a.z, 1.0e-4), 0.0, 1.0)
	var dir := Vector2(b.x - a.x, b.y - a.y).normalized()
	var p := Vector2(a.x, a.y).lerp(Vector2(b.x, b.y), t) + dir * (s - on)
	return Vector4(p.x, p.y, dir.x, dir.y)


## `packed` (RoadFurnitureTexture.pack) with the stretch of every instance behind it, four to a
## texel from texel "table" on: a vertex reads one texel instead of searching the headers.
static func with_table(packed: Dictionary) -> Dictionary:
	var slices: int = packed["slices"]
	if slices == 0:
		return packed
	var data: PackedFloat32Array = packed["data"]
	var out := packed.duplicate()
	var table := PackedFloat32Array()
	for n in slices:
		var first := table.size()
		table.resize(first + int(data[n * RoadFurnitureTexture.HEADER_TEXELS * 4 + 3]))
		for k in range(first, table.size()):
			table[k] = n
	out["table"] = floori(data.size() / 4.0)
	data.append_array(table)
	var row := RoadFurnitureTexture.WIDTH * 4
	out["height"] = ceili(float(data.size()) / row)
	data.resize(int(out["height"]) * row)
	out["data"] = data
	return out


## Metres along of item `k` of `slice`.
static func item_s(slice: Dictionary, k: int) -> float:
	return float(slice["s_first"]) + k * float(slice["step"])


## The vertex `v` (unit panel mesh) of `part` of panel `k` in `style`; INF where nothing is drawn.
static func panel_vertex(
	slice: Dictionary, k: int, style: TownFenceStyle, part: Part, v: Vector3, ground: Callable
) -> Vector3:
	var post := part == Part.POST_FROM or part == Part.POST_TO
	if (post and style.post_m.x <= 0.0) or (part == Part.CAP and style.cap_m <= 0.0):
		return Vector3.INF
	var step: float = slice["step"]
	var x := v.x * step
	var foot := style.bottom_m if part == Part.PANEL and style.bottom_m > 0.0 else -FOOT_M
	var top := style.height_m
	var deep := style.thickness_m
	if post:
		x = (-0.5 if part == Part.POST_FROM else 0.5) * step + v.x * style.post_m.x
		top = style.post_m.y
		deep = style.post_m.x
	elif part == Part.CAP:
		foot = style.height_m
		top = style.height_m + style.cap_m
		deep = style.thickness_m + 2.0 * CAP_OVER_M
	var at := point(slice["verts"], item_s(slice, k) + x)
	return _placed(at, 0.0, lerpf(foot, top, v.y), v.z * deep, ground)


## The vertex `v` (metres) of the supply mesh that takes `share` of the step, of item `k`.
static func supply_vertex(
	slice: Dictionary, k: int, v: Vector3, share: float, ground: Callable
) -> Vector3:
	var s := item_s(slice, k)
	var x := v.x + share * float(slice["step"])
	if int(slice["param"]) < TownFences.Supply.POLE_CONCRETE:
		return _placed(point(slice["verts"], s + x), 0.0, v.y, v.z, ground)
	return _placed(point(slice["verts"], s), x, v.y, v.z, ground)


static func _placed(at: Vector4, x: float, y: float, z: float, ground: Callable) -> Vector3:
	var p := Vector2(at.x, at.y)
	var foot: float = ground.call(p) if ground.is_valid() else 0.0
	p += Vector2(at.z, at.w) * x + Vector2(-at.w, at.z) * z
	return Vector3(p.x, foot + y, p.y)
