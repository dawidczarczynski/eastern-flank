class_name WaterField
extends RefCounted
## Distance field of the real water (TASK-223e playtest fixes, ADR 0034 decision 4), read by the
## terrain ground shader and by the lake meshes. A river of 3 m is far narrower than the terrain
## mesh (36 m far, 4.5 m near), the coarse ground stands above it on most of its length and a lake
## shore follows the facets of the mesh, so the ground draws water and shores from this field.
## The shader draws the river colour where the field says "inside a reach" (and the drawn ground
## lies at the river's level), the lake colour inside a lake outline, and a dark wet band along
## every shore, whatever the mesh resolves.
##
## Two R8 planes, one texel = `texel_m` metres, covering `rect_m` (network frame, metres):
##  `river` = signed distance to the nearest reach edge (negative inside),
##  `lake` = signed distance to the nearest lake shore (negative inside the outline, code 0 deep
##  inside).
##  code = 127.5 + d / RANGE_M * 127.5, 255 = "far outside" (no feature within the stamp radius).
## A third raster, `levels`, holds the surface of the nearest reach (metres, NO_LEVEL = far above
## everything where none is near) at LEVEL_TEXEL_M texels: the ground shader paints the river
## only where the drawn ground lies at that level.
## A fourth raster, `mouths` (RGBA8 at LEVEL_TEXEL_M, TASK-229), holds the mouths of the reaches
## at the lakes (WaterMouths): R = the lake's share of the water colour (0 at a funnel's tip, 1 at
## the shore) times G, G = 1 where a mouth decides the colour (premultiplied, so a bilinear read
## divides R by G), B = marsh strength round a mouth.
## Built from the WaterNetwork alone (pure; `build` costs about a second on Suwalki and may run on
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
## River surface raster: texel size, how far past the water edge a texel takes the level, and the
## value of a texel with none.
const LEVEL_TEXEL_M := 8.0
const LEVEL_OUT_M := 12.0
const NO_LEVEL := 1.0e6

## The field of the last WaterTerrain asked for, with its textures (the ground and the lake
## meshes read the same one).
static var _shared_for: WaterTerrain
static var _shared: WaterField
## [river R8, lake R8, levels RF, mouths RGBA8].
static var _shared_textures: Array[ImageTexture] = []

var rect_m := Rect2()
var texel_m := TEXEL_M
var size := Vector2i.ZERO
var river := PackedByteArray()
var lake := PackedByteArray()
var level_size := Vector2i.ZERO
var levels := PackedFloat32Array()
var mouths := PackedByteArray()
var _level_dist := PackedFloat32Array()


## The field of `water` (built once, shared by the ground and the water meshes); its textures are
## `shared_textures()`.
static func shared(water: WaterTerrain) -> WaterField:
	if _shared_for != water or _shared == null:
		_shared = build(water.network, water.area)
		_shared_for = water
		_shared_textures = [
			ImageTexture.create_from_image(_shared.river_image()),
			ImageTexture.create_from_image(_shared.lake_image()),
			ImageTexture.create_from_image(_shared.level_image()),
			ImageTexture.create_from_image(_shared.mouth_image()),
		]
	return _shared


static func shared_textures() -> Array[ImageTexture]:
	return _shared_textures


## The field of `net` over `rect_m` (metres).
static func build(net: WaterNetwork, area_m: Rect2, texel := TEXEL_M) -> WaterField:
	var field := WaterField.new()
	field.texel_m = texel
	field.rect_m = area_m
	field.size = Vector2i(ceili(area_m.size.x / texel), ceili(area_m.size.y / texel))
	field.river.resize(field.size.x * field.size.y)
	field.river.fill(FAR)
	field.level_size = Vector2i(
		ceili(area_m.size.x / LEVEL_TEXEL_M), ceili(area_m.size.y / LEVEL_TEXEL_M)
	)
	field.levels.resize(field.level_size.x * field.level_size.y)
	field.levels.fill(NO_LEVEL)
	field._level_dist.resize(field.levels.size())
	field._level_dist.fill(INF)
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
		var surface: PackedFloat32Array = plan["surface"]
		for i in pts.size() - 1:
			field._stamp_reach(
				pts[i], pts[i + 1], _stamp_half(widths[i] * 0.5), _stamp_half(widths[i + 1] * 0.5)
			)
			field._stamp_level(pts[i], pts[i + 1], widths[i] * 0.5, surface[i], surface[i + 1])
	field._stamp_lakes(net)
	field._stamp_mouths(net)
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


func river_image() -> Image:
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_R8, river)


func lake_image() -> Image:
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_R8, lake)


## The river levels as a float image (one channel, metres).
func level_image() -> Image:
	return Image.create_from_data(
		level_size.x, level_size.y, false, Image.FORMAT_RF, levels.to_byte_array()
	)


## The mouths as an RGBA8 image (see the class doc), at the level raster's size.
func mouth_image() -> Image:
	return Image.create_from_data(level_size.x, level_size.y, false, Image.FORMAT_RGBA8, mouths)


## Vector2(lake share of the water colour, weight 0..1 of the mouths there) and the marsh strength
## at `p` (metres), bilinear like the GPU: Vector3(share, weight, marsh).
func mouth_at(p: Vector2) -> Vector3:
	var f := (p - rect_m.position) / LEVEL_TEXEL_M - Vector2(0.5, 0.5)
	var x0 := floori(f.x)
	var y0 := floori(f.y)
	var u := f.x - x0
	var v := f.y - y0
	var sum := Vector3.ZERO
	for k in 4:
		var x := clampi(x0 + (k & 1), 0, level_size.x - 1)
		var y := clampi(y0 + (k >> 1), 0, level_size.y - 1)
		var w := (u if k & 1 else 1.0 - u) * (v if k >> 1 else 1.0 - v)
		var at := (y * level_size.x + x) * 4
		sum += Vector3(mouths[at], mouths[at + 1], mouths[at + 2]) / 255.0 * w
	var share := sum.x / sum.y if sum.y > 1e-4 else 0.0
	return Vector3(share, sum.y, sum.z)


## Surface (metres) of the nearest reach at `p` (metres), NO_LEVEL where none is within the stamp.
func level_at(p: Vector2) -> float:
	var f := (p - rect_m.position) / LEVEL_TEXEL_M
	var x := clampi(floori(f.x), 0, level_size.x - 1)
	var y := clampi(floori(f.y), 0, level_size.y - 1)
	return levels[y * level_size.x + x]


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
	return (river if channel == 0 else lake)[y * size.x + x]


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
			var at := y * size.x + x
			if code < river[at]:
				river[at] = code


## Stamps the surface of the segment a-b (levels `level_a`, `level_b`) into the level raster
## within `half` + LEVEL_OUT_M: a texel keeps the level of the nearest segment.
func _stamp_level(a: Vector2, b: Vector2, half: float, level_a: float, level_b: float) -> void:
	var grow := half + LEVEL_OUT_M
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(grow, grow) - rect_m.position
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(grow, grow) - rect_m.position
	var x0 := maxi(floori(lo.x / LEVEL_TEXEL_M), 0)
	var y0 := maxi(floori(lo.y / LEVEL_TEXEL_M), 0)
	var x1 := mini(ceili(hi.x / LEVEL_TEXEL_M), level_size.x - 1)
	var y1 := mini(ceili(hi.y / LEVEL_TEXEL_M), level_size.y - 1)
	var ab := b - a
	var len2 := maxf(ab.length_squared(), 1e-6)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * LEVEL_TEXEL_M
			var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			if d > half + LEVEL_OUT_M:
				continue
			var at := y * level_size.x + x
			if d < _level_dist[at]:
				_level_dist[at] = d
				levels[at] = lerpf(level_a, level_b, t)


## Stamps the shores of every lake of `net` into the `lake` plane: first the inside of every
## outline (even-odd over the rings of a body, so islands stay land) as code 0 with whole-span image
## fills, then the distance to every shore edge within OUT_M on both sides, signed by that mask.
func _stamp_lakes(net: WaterNetwork) -> void:
	# The river areas of the data (a wide river drawn as a polygon) are river water as a whole:
	# their ground is the river's bed even where the reach's line runs off their middle, so the
	# ground paints their water (no bare bed beside the reach's strip).
	_stamp_bodies(net, WaterGeometry.PolygonKind.RIVER)
	var areas := lake
	_stamp_bodies(net, WaterGeometry.PolygonKind.STILL)
	for i in river.size():
		if areas[i] < river[i]:
			river[i] = areas[i]


## Stamps the bodies of `kind` into the `lake` plane (see _stamp_lakes).
func _stamp_bodies(net: WaterNetwork, kind: int) -> void:
	var mask := Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	mask.fill(Color8(FAR, 0, 0))
	var inside := Color8(0, 0, 0)
	for body in net.bodies:
		if body.kind != kind:
			continue
		var box := body.box.grow(OUT_M + texel_m)
		var r := _range(box.position, box.end)
		if r.w < r.y:
			continue
		var rows: Array[PackedFloat32Array] = []
		rows.resize(r.w - r.y + 1)
		for ring in body.rings:
			for i in ring.size():
				_cross_rows(rows, r, ring[i], ring[(i + 1) % ring.size()])
		for y in rows.size():
			var xs := rows[y]
			if xs.size() < 2:
				continue
			xs.sort()
			for k in range(0, xs.size() - 1, 2):
				var x_from := maxi(ceili((xs[k] - rect_m.position.x) / texel_m - 0.5), 0)
				var x_to := mini(
					floori((xs[k + 1] - rect_m.position.x) / texel_m - 0.5), size.x - 1
				)
				if x_to >= x_from:
					mask.fill_rect(Rect2i(x_from, r.y + y, x_to - x_from + 1, 1), inside)
	lake = mask.get_data()
	for body in net.bodies:
		if body.kind != kind:
			continue
		for ring in body.rings:
			for i in ring.size():
				_stamp_edge(ring[i], ring[(i + 1) % ring.size()])


## Stamps the distance to the shore edge a-b into the lake plane within OUT_M: negative on a texel
## the fill marked inside, positive outside; the nearest edge wins.
func _stamp_edge(a: Vector2, b: Vector2) -> void:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 < 1e-6:
		return
	var reach := Vector2(OUT_M, OUT_M)
	var e := _range(
		Vector2(minf(a.x, b.x), minf(a.y, b.y)) - reach,
		Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + reach
	)
	for y in range(e.y, e.w + 1):
		for x in range(e.x, e.z + 1):
			var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
			var q := a + ab * clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			var d := p.distance_to(q)
			if d > OUT_M:
				continue
			var at := y * size.x + x
			var old := lake[at]
			if old < 128:  # inside: a nearer shore has the larger code
				var code := encode(-d)
				if code > old:
					lake[at] = code
			else:
				var code := encode(d)
				if code < old:
					lake[at] = code


## Appends to `rows` (one list per texel row from `r.y`) the x of the crossings of the edge a-b
## with the texel row centres.
func _cross_rows(rows: Array[PackedFloat32Array], r: Vector4i, a: Vector2, b: Vector2) -> void:
	if is_equal_approx(a.y, b.y):
		return
	var lo := minf(a.y, b.y)
	var hi := maxf(a.y, b.y)
	var y0 := maxi(ceili((lo - rect_m.position.y) / texel_m - 0.5), r.y)
	var y1 := mini(floori((hi - rect_m.position.y) / texel_m - 0.5), r.w)
	for y in range(y0, y1 + 1):
		var py := rect_m.position.y + (y + 0.5) * texel_m
		# Half open (lo, hi] so a vertex on a row centre counts once.
		if py <= lo or py > hi:
			continue
		var t := (py - a.y) / (b.y - a.y)
		var list := rows[y - r.y]
		list.append(a.x + t * (b.x - a.x))
		rows[y - r.y] = list


## Stamps the mouths of `net` (WaterMouths) into the mouth raster: round every mouth the marsh, and
## within the mouth's half width plus LEVEL_OUT_M of its funnel (from a little above the tip into
## the lake) the lake's share of the colour, from the nearest point of the reach (1 past the shore).
func _stamp_mouths(net: WaterNetwork) -> void:
	mouths.resize(level_size.x * level_size.y * 4)
	mouths.fill(0)
	var nearest := PackedFloat32Array()
	nearest.resize(level_size.x * level_size.y)
	nearest.fill(INF)
	for mouth in net.mouths:
		var reach := net.reaches[mouth.reach]
		var total := reach.length()
		var reach_m := mouth.mouth_half_m + LEVEL_OUT_M
		var outer := maxf(mouth.marsh_m * (1.0 + WaterMouths.MARSH_NOISE_SHARE), reach_m)
		var span := mouth.length_m + LEVEL_OUT_M + reach_m
		var lo := mouth.position.min(mouth.marsh_centre) - Vector2.ONE * (outer + span)
		var hi := mouth.position.max(mouth.marsh_centre) + Vector2.ONE * (outer + span)
		var x0 := maxi(floori((lo.x - rect_m.position.x) / LEVEL_TEXEL_M), 0)
		var y0 := maxi(floori((lo.y - rect_m.position.y) / LEVEL_TEXEL_M), 0)
		var x1 := mini(ceili((hi.x - rect_m.position.x) / LEVEL_TEXEL_M), level_size.x - 1)
		var y1 := mini(ceili((hi.y - rect_m.position.y) / LEVEL_TEXEL_M), level_size.y - 1)
		# The stretch of the reach that decides the colour: the funnel and a little above it.
		var from_shore := mouth.length_m + LEVEL_OUT_M * 2.0
		var a_lo := 0.0 if mouth.at_start else maxf(total - from_shore, 0.0)
		var a_hi := minf(from_shore, total) if mouth.at_start else total
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * LEVEL_TEXEL_M
				var at := y * level_size.x + x
				var marsh := WaterMouths.marsh_of(mouth, p)
				if marsh > 0.0:
					mouths[at * 4 + 2] = maxi(mouths[at * 4 + 2], roundi(marsh * 255.0))
				var past := (p - mouth.position).dot(mouth.direction)
				var near := _nearest_along(reach, p, a_lo, a_hi)
				var d: float = near.y
				var share := WaterMouths.lake_share(mouth, near.x, total)
				# Off the funnel's water (the lake beside it) the colour is the lake's: the share
				# rises to 1 across the funnel's edge, never a block of river colour in the lake.
				var off_shore := near.x if mouth.at_start else total - near.x
				if off_shore < mouth.length_m:
					var half := WaterMouths.funnel_half(mouth, 1.0 - off_shore / mouth.length_m)
					share = lerpf(share, 1.0, smoothstep(half * 0.6, half + LEVEL_TEXEL_M, d))
				if past > 0.0:
					d = minf(d, p.distance_to(mouth.position))
					share = 1.0
				if d > reach_m or d >= nearest[at]:
					continue
				nearest[at] = d
				mouths[at * 4] = roundi(share * 255.0)
				mouths[at * 4 + 1] = 255


## Vector2(along, distance) of the point of `reach` nearest to `p` between `a_lo` and `a_hi` metres
## along it.
static func _nearest_along(
	reach: WaterNetwork.Reach, p: Vector2, a_lo: float, a_hi: float
) -> Vector2:
	var best := Vector2(a_lo, INF)
	for i in reach.points.size() - 1:
		if reach.along[i + 1] < a_lo or reach.along[i] > a_hi:
			continue
		var a := reach.points[i]
		var b := reach.points[i + 1]
		var t := WaterGeom.project(p, a, b)
		var along := clampf(lerpf(reach.along[i], reach.along[i + 1], t), a_lo, a_hi)
		var q := WaterGeom.point_along(reach.points, reach.along, along)
		var d := p.distance_to(q)
		if d < best.y:
			best = Vector2(along, d)
	return best
