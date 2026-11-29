class_name WaterField
extends RefCounted
## Distance field of the real water (TASK-223e playtest fix, ADR 0034 decision 4), read by the
## terrain ground shader. A river of 3 m is far narrower than the terrain mesh (36 m far, 4.5 m
## near) and the coarse ground stands above it on most of its length, so the reach mesh alone is
## buried.
## The shader draws the water colour where this field says "inside a reach" and a dark wet band
## along every shore (reaches and lakes), whatever the mesh resolves.
##
## RG8 image, one texel = `texel_m` metres, covering `rect_m` (network frame, metres):
##  R = signed distance to the nearest reach edge (negative inside), G = unsigned distance to the
##  nearest lake shore (either side).
##  code = 127.5 + d / RANGE_M * 127.5, 255 = "far outside" (no feature within the stamp radius).
## Built from the WaterNetwork alone (pure; `build` costs a few hundred ms on Suwalki and may run on
## a worker thread).

const TEXEL_M := 2.0
const RANGE_M := 8.0
## Stamp radius past a shore, metres (the wet band is far thinner).
const OUT_M := 4.0
## A reach narrower than this is stamped at this half width (just over half a texel: a line of
## that half width survives the bilinear read wherever it falls between texels), staying a line.
## Narrower still (a tapering end, TASK-223j) is stamped as it is and fades out.
const MIN_HALF_WIDTH_M := 1.1
const TAPER_BELOW_M := 0.9
const FAR := 255

var rect_m := Rect2()
var texel_m := TEXEL_M
var size := Vector2i.ZERO
var data := PackedByteArray()


## The field of `net` over `rect_m` (metres).
static func build(net: WaterNetwork, area_m: Rect2, texel := TEXEL_M) -> WaterField:
	var field := WaterField.new()
	field.texel_m = texel
	field.rect_m = area_m
	field.size = Vector2i(ceili(area_m.size.x / texel), ceili(area_m.size.y / texel))
	field.data.resize(field.size.x * field.size.y * 2)
	field.data.fill(FAR)
	var settings := WaterBankSettings.shipped()
	for r in net.reaches.size():
		var reach := net.reaches[r]
		var plan := WaterSurfaces.reach_plan(
			reach,
			settings,
			WaterSurfaces.tapers_start(net, r, area_m),
			WaterSurfaces.ends_dead(net, r, area_m)
		)
		var pts: PackedVector2Array = plan["points"]
		var widths: PackedFloat32Array = plan["width"]
		for i in pts.size() - 1:
			field._stamp_reach(
				pts[i], pts[i + 1], _stamp_half(widths[i] * 0.5), _stamp_half(widths[i + 1] * 0.5)
			)
	for body in net.bodies:
		if body.kind != WaterGeometry.PolygonKind.STILL:
			continue
		for ring in body.rings:
			field._stamp_ring(ring)
	return field


## Half width a plan vertex of half width `half_m` is stamped at.
static func _stamp_half(half_m: float) -> float:
	if half_m < TAPER_BELOW_M:
		return half_m
	if half_m >= MIN_HALF_WIDTH_M:
		return half_m
	return lerpf(
		half_m, MIN_HALF_WIDTH_M, (half_m - TAPER_BELOW_M) / (MIN_HALF_WIDTH_M - TAPER_BELOW_M)
	)


static func encode(d: float) -> int:
	return clampi(roundi(127.5 + d / RANGE_M * 127.5), 0, FAR)


static func decode(code: int) -> float:
	return (code - 127.5) / 127.5 * RANGE_M


func image() -> Image:
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_RG8, data)


## Distance (metres; reaches signed, negative inside; lake shores unsigned) of channel `channel` at
## `p` (metres), bilinear like the GPU. RANGE_M for "far".
func distance_at(p: Vector2, channel: int) -> float:
	var f := (p - rect_m.position) / texel_m - Vector2(0.5, 0.5)
	var x0 := floori(f.x)
	var y0 := floori(f.y)
	var u := f.x - x0
	var v := f.y - y0
	var top := lerpf(_code(x0, y0, channel), _code(x0 + 1, y0, channel), u)
	var bottom := lerpf(_code(x0, y0 + 1, channel), _code(x0 + 1, y0 + 1, channel), u)
	return decode_float(lerpf(top, bottom, v))


static func decode_float(code: float) -> float:
	return (code - 127.5) / 127.5 * RANGE_M


func _code(x: int, y: int, channel: int) -> int:
	x = clampi(x, 0, size.x - 1)
	y = clampi(y, 0, size.y - 1)
	return data[(y * size.x + x) * 2 + channel]


## Texel range of the box `lo`..`hi` (metres) clipped to the image: (x0, y0, x1, y1) inclusive.
func _range(lo: Vector2, hi: Vector2) -> Vector4i:
	var a := (lo - rect_m.position) / texel_m
	var b := (hi - rect_m.position) / texel_m
	return Vector4i(
		maxi(floori(a.x), 0),
		maxi(floori(a.y), 0),
		mini(ceili(b.x), size.x - 1),
		mini(ceili(b.y), size.y - 1)
	)


func _stamp_reach(a: Vector2, b: Vector2, hw_a: float, hw_b: float) -> void:
	var grow := maxf(hw_a, hw_b) + OUT_M
	var r := _range(
		Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(grow, grow),
		Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(grow, grow)
	)
	var ab := b - a
	var len2 := maxf(ab.length_squared(), 1e-6)
	for y in range(r.y, r.w + 1):
		for x in range(r.x, r.z + 1):
			var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
			var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			var d := p.distance_to(a + ab * t) - lerpf(hw_a, hw_b, t)
			var code := encode(d)
			var at := (y * size.x + x) * 2
			if code < data[at]:
				data[at] = code


## Stamps the unsigned distance to the shore `ring` (either side: the wet band is drawn on both
## sides of a lake shore, a continuous field with no inside / outside sentinel).
func _stamp_ring(ring: PackedVector2Array) -> void:
	var n := ring.size()
	for i in n:
		var a := ring[i]
		var b := ring[(i + 1) % n]
		var ab := b - a
		var len2 := ab.length_squared()
		if len2 < 1e-6:
			continue
		var r := _range(
			Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(OUT_M, OUT_M),
			Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(OUT_M, OUT_M)
		)
		for y in range(r.y, r.w + 1):
			for x in range(r.x, r.z + 1):
				var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
				var q := a + ab * clampf((p - a).dot(ab) / len2, 0.0, 1.0)
				var code := encode(p.distance_to(q))
				var at := (y * size.x + x) * 2 + 1
				if code < data[at]:
					data[at] = code
