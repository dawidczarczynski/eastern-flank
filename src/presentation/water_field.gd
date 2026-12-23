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
## Rows of the river plane / the level raster per worker block (TASK-275a).
const BAND_ROWS := 128
const LEVEL_BAND_ROWS := 32
## Pool threads `prepare` stamps on: the rest stay free for the build's other jobs (a group task
## waits until every thread it asked for is free; TASK-275a).
const PREPARE_THREADS := 2

## The field of the last WaterTerrain asked for, with its textures (the ground and the lake
## meshes read the same one).
static var _shared_for: WaterTerrain
static var _shared: WaterField
## [river R8, lake R8, levels RF, mouths RGBA8].
static var _shared_textures: Array[ImageTexture] = []
## The field `prepare` is stamping (TASK-275a): its WaterTerrain and the _start job ({}: none).
static var _pending_for: WaterTerrain
static var _pending: Dictionary = {}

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
	if not _pending.is_empty() and water != _pending_for:
		_finish(_pending)  # a stale prepare for another water: join its group task, drop the field
	if _shared_for != water or _shared == null:
		var started := Time.get_ticks_usec()
		if water == _pending_for:
			_shared = _finish(_pending)
		else:
			_shared = build(water.network, water.area, TEXEL_M, true)
		LoadTimeline.span("water_field", started, Time.get_ticks_usec())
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


## The field of `net` over `rect_m` (metres). `threads` (TASK-275a): the reaches are stamped in
## bands of rows on the WorkerThreadPool – the same planes as one pass, since every texel sees the
## same segments in the same order.
static func build(
	net: WaterNetwork, area_m: Rect2, texel := TEXEL_M, threads := false
) -> WaterField:
	return _finish(_start(net, area_m, texel, -1 if threads else 0))


## Starts stamping the field of `water` on PREPARE_THREADS worker threads (TASK-275a: MapView.build
## calls it before the ribbon index, which keeps the main thread busy meanwhile); `shared(water)`
## joins it. Nothing when that field is already shared or being made. `clip_m` (metres, optional;
## TASK-226b): the field covers only this part of the water's area (the drawn map and ring of a
## water built over the ring, whose area reaches farther). The lakes and the mouths are stamped on
## two more workers meanwhile (TASK-226b: on the main thread they cost ~1.4 s with the ring's
## lakes).
static func prepare(water: WaterTerrain, clip_m := Rect2()) -> void:
	if water == null or water == _pending_for or (water == _shared_for and _shared != null):
		return
	if not _pending.is_empty():
		_finish(_pending)  # an older one: its group task must be joined; its field is discarded
	_pending_for = water
	var area := water.area.intersection(clip_m) if clip_m.has_area() else water.area
	_pending = _start(water.network, area, TEXEL_M, PREPARE_THREADS, true)


## The reach bands of a field over `area_m` queued on `threads` pool threads (-1: all, 0: run them
## here now): {"field", "net", "parts", "rivers" (river band count), "task" (-1: done)}, with
## `side_jobs` also "lakes" and "mouths" (WorkerJobs of _lake_planes and _stamp_mouths).
static func _start(
	net: WaterNetwork, area_m: Rect2, texel: float, threads: int, side_jobs := false
) -> Dictionary:
	var field := WaterField.new()
	field.texel_m = texel
	field.rect_m = area_m
	field.size = Vector2i(ceili(area_m.size.x / texel), ceili(area_m.size.y / texel))
	field.level_size = Vector2i(
		ceili(area_m.size.x / LEVEL_TEXEL_M), ceili(area_m.size.y / LEVEL_TEXEL_M)
	)
	var seg := _segments(net, area_m)
	var rivers := ceili(float(field.size.y) / BAND_ROWS)
	var count := rivers + ceili(float(field.level_size.y) / LEVEL_BAND_ROWS)
	var parts := []
	parts.resize(count)
	var work := func(k: int) -> void:
		if k < rivers:
			parts[k] = field._river_band(seg, k * BAND_ROWS)
		else:
			parts[k] = field._level_band(seg, (k - rivers) * LEVEL_BAND_ROWS)
	var task := -1
	var job := {"field": field, "net": net, "parts": parts, "rivers": rivers}
	if threads != 0 and side_jobs:
		# Each writes only its own plane (`lake`, `mouths`) and reads the network.
		job["lakes"] = WorkerJob.start(
			func() -> PackedByteArray: return field._lake_planes(net), true, "Water field lakes"
		)
		job["mouths"] = WorkerJob.start(
			func() -> bool:
				field._stamp_mouths(net)
				return true,
			true,
			"Water field mouths"
		)
	if threads == 0:
		for k in count:
			work.call(k)
	else:
		task = WorkerThreadPool.add_group_task(
			LoadJobs.wrap_group(work, count, "Water field"), count, threads, true, "Water field"
		)
	job["task"] = task
	return job


## Joins the bands of `job` (from _start), then adds the lakes and the mouths (main thread, or
## joins their side jobs).
static func _finish(job: Dictionary) -> WaterField:
	if job["task"] >= 0:
		WorkerThreadPool.wait_for_group_task_completion(job["task"])
	var field: WaterField = job["field"]
	var parts: Array = job["parts"]
	for k in parts.size():
		if k < job["rivers"]:
			field.river.append_array(parts[k])
		else:
			field.levels.append_array(parts[k][0])
			field._level_dist.append_array(parts[k][1])
	if job.has("lakes"):
		field._merge_areas(job["net"], (job["lakes"] as WorkerJob).result())
		(job["mouths"] as WorkerJob).result()
	else:
		field._stamp_lakes(job["net"])
		field._stamp_mouths(job["net"])
	if is_same(job, _pending):
		_pending = {}
		_pending_for = null
	return field


## Every plan segment of the reaches, in stamping order (reach by reach, along each): "a", "b"
## (PackedVector2Array, metres), "hw_a", "hw_b" (stamped half widths), "half" (the level half
## width), "level_a", "level_b" (PackedFloat32Array).
static func _segments(net: WaterNetwork, area_m: Rect2) -> Dictionary:
	var a := PackedVector2Array()
	var b := PackedVector2Array()
	var hw_a := PackedFloat32Array()
	var hw_b := PackedFloat32Array()
	var half := PackedFloat32Array()
	var level_a := PackedFloat32Array()
	var level_b := PackedFloat32Array()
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
			a.append(pts[i])
			b.append(pts[i + 1])
			hw_a.append(_stamp_half(widths[i] * 0.5))
			hw_b.append(_stamp_half(widths[i + 1] * 0.5))
			half.append(widths[i] * 0.5)
			level_a.append(surface[i])
			level_b.append(surface[i + 1])
	return {
		"a": a,
		"b": b,
		"hw_a": hw_a,
		"hw_b": hw_b,
		"half": half,
		"level_a": level_a,
		"level_b": level_b,
	}


## The river plane's rows `y0` .. y0 + BAND_ROWS - 1 (clipped to the field) with every segment of
## `seg` stamped: a texel keeps the smallest code of the distance to a segment's edge (signed,
## negative inside); pure, safe on a worker.
func _river_band(seg: Dictionary, y0: int) -> PackedByteArray:
	var y1 := mini(y0 + BAND_ROWS, size.y) - 1
	var band := PackedByteArray()
	band.resize((y1 - y0 + 1) * size.x)
	band.fill(FAR)
	var a_list: PackedVector2Array = seg["a"]
	var b_list: PackedVector2Array = seg["b"]
	var hw_a_list: PackedFloat32Array = seg["hw_a"]
	var hw_b_list: PackedFloat32Array = seg["hw_b"]
	for s in a_list.size():
		var a := a_list[s]
		var b := b_list[s]
		var hw_a := hw_a_list[s]
		var hw_b := hw_b_list[s]
		var grow := maxf(hw_a, hw_b) + OUT_M
		var r := _range(
			Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(grow, grow),
			Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(grow, grow)
		)
		var ab := b - a
		var len2 := maxf(ab.length_squared(), 1e-6)
		for y in range(maxi(r.y, y0), mini(r.w, y1) + 1):
			for x in range(r.x, r.z + 1):
				var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
				var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
				var d := p.distance_to(a + ab * t) - lerpf(hw_a, hw_b, t)
				var code := encode(d)
				var at := (y - y0) * size.x + x
				if code < band[at]:
					band[at] = code
	return band


## The level raster's rows `y0` .. y0 + LEVEL_BAND_ROWS - 1 with every segment of `seg` stamped
## within the half width + LEVEL_OUT_M: [levels, nearest distances] – a texel keeps the level of the
## nearest segment (the first of equals); pure, safe on a worker.
func _level_band(seg: Dictionary, y0: int) -> Array:
	var y1 := mini(y0 + LEVEL_BAND_ROWS, level_size.y) - 1
	var count := (y1 - y0 + 1) * level_size.x
	var band := PackedFloat32Array()
	band.resize(count)
	band.fill(NO_LEVEL)
	var dist := PackedFloat32Array()
	dist.resize(count)
	dist.fill(INF)
	var a_list: PackedVector2Array = seg["a"]
	var b_list: PackedVector2Array = seg["b"]
	var half_list: PackedFloat32Array = seg["half"]
	var level_a_list: PackedFloat32Array = seg["level_a"]
	var level_b_list: PackedFloat32Array = seg["level_b"]
	for s in a_list.size():
		var a := a_list[s]
		var b := b_list[s]
		var half := half_list[s]
		var grow := half + LEVEL_OUT_M
		var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(grow, grow) - rect_m.position
		var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(grow, grow) - rect_m.position
		var x0 := maxi(floori(lo.x / LEVEL_TEXEL_M), 0)
		var x1 := mini(ceili(hi.x / LEVEL_TEXEL_M), level_size.x - 1)
		var from := maxi(maxi(floori(lo.y / LEVEL_TEXEL_M), 0), y0)
		var to := mini(mini(ceili(hi.y / LEVEL_TEXEL_M), level_size.y - 1), y1)
		var ab := b - a
		var len2 := maxf(ab.length_squared(), 1e-6)
		for y in range(from, to + 1):
			for x in range(x0, x1 + 1):
				var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * LEVEL_TEXEL_M
				var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
				var d := p.distance_to(a + ab * t)
				if d > half + LEVEL_OUT_M:
					continue
				var at := (y - y0) * level_size.x + x
				if d < dist[at]:
					dist[at] = d
					band[at] = lerpf(level_a_list[s], level_b_list[s], t)
	return [band, dist]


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


## Stamps the shores of every lake of `net` into the `lake` plane: first the inside of every
## outline (even-odd over the rings of a body, so islands stay land) as code 0 with whole-span image
## fills, then the distance to every shore edge within OUT_M on both sides, signed by that mask.
func _stamp_lakes(net: WaterNetwork) -> void:
	_merge_areas(net, _lake_planes(net))


## The lake plane of `net` (`lake`, the still water) and, returned, the plane of its river areas
## (_stamp_lakes' first half; it reads and writes only `lake`, so a worker may run it beside the
## reach bands, TASK-226b).
func _lake_planes(net: WaterNetwork) -> PackedByteArray:
	# The river areas of the data (a wide river drawn as a polygon) are river water as a whole:
	# their ground is the river's bed even where the reach's line runs off their middle, so the
	# ground paints their water (no bare bed beside the reach's strip).
	_stamp_bodies(net, WaterGeometry.PolygonKind.RIVER)
	var areas := lake
	_stamp_bodies(net, WaterGeometry.PolygonKind.STILL)
	return areas


## The river areas' plane `areas` (from _lake_planes) merged into the river plane.
func _merge_areas(net: WaterNetwork, areas: PackedByteArray) -> void:
	# Only the texels a river area stamped (its box) can be below FAR: the rest is left alone
	# (the whole raster took 1.2 s at Suwalki 47:45; TASK-275a).
	for body in net.bodies:
		if body.kind != WaterGeometry.PolygonKind.RIVER:
			continue
		var r := _range(
			body.box.position - Vector2.ONE * (OUT_M + texel_m),
			body.box.end + Vector2.ONE * (OUT_M + texel_m)
		)
		for y in range(r.y, r.w + 1):
			for i in range(y * size.x + r.x, y * size.x + r.z + 1):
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
