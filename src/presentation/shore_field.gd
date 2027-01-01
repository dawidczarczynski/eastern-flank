class_name ShoreField
extends RefCounted
## The shores of the lakes as a texture for the GPU-placed vegetation (TASK-223k, ADR 0033 / 0034):
## how deep the water is (or how far the land lies above it) in a band round every lake, read by
## the grass layer (reed belts standing in the shallows, water lilies) and the shrub layer (alder
## carr on flat wet shores). Built once from the WaterTerrain on a worker thread (pure, worker-safe;
## a few seconds' work for Suwalki is the price of a map-wide texture, not a per-chunk plan).
##
## RG8 image, one texel = `texel_m` metres, covering `rect_m` (metres, the network's frame):
##  R = water depth: 0 = no data (outside the band, built-up land, bridges), else
##      1 + (depth + DEPTH_RANGE_M) / (2 x DEPTH_RANGE_M) x 254 with depth = lake level - ground
##      (positive in the water, negative on land above it; the beds of the data are shallow: a
##      lake falls 6 % from the shoreline to 3 m),
##  G = enclosure of a water texel of lily depth: the share of 6 directions in which land lies
##      within ENCLOSURE_RANGE_M (a bay, the lee of a shore), 0..255.
## On the battle look (`add_rivers`, TASK-331) the image is RGBA8 and holds the shores of the rivers
## besides:  B = signed distance to the river's edge (0 = no data: far from it, ways, bridges,
## built-up
##      land, lakes; else 1 + (d + RIVER_RANGE_M) / (2 x RIVER_RANGE_M) x 254, < 0 in the water),
##  A = half width of the river there, RIVER_HALF_STEP_M a step (A means nothing where B is 0).
## The rules (reed density, lily chance, carr) are the static functions below; the includes
## grass_rules.gdshaderinc and shrub_rules.gdshaderinc hold their GLSL twins (constants are
## checked by tests).

const TEXEL_M := 4.0
## Band stamped round a lake's shoreline: on the land side (the carr reaches 30 m) and on the water
## side (a lily's 2 m depth lies 33 m out at the data's 6 % slope).
const LAND_BAND_M := 31.0
const WATER_BAND_M := 34.0
const DEPTH_RANGE_M := 4.0
const ENCLOSURE_DIRECTIONS := 6
const ENCLOSURE_RANGE_M := 30.0
const ENCLOSURE_STEP_M := 10.0

## Reeds stand in water 0 .. REED_DEPTH_MAX_M deep, densest between the peak depths, not on
## shores steeper than REED_MAX_SLOPE (tan 15 degrees), broken by a noise (gaps, bays).
const REED_DEPTH_MAX_M := 1.2
const REED_PEAK_FROM_M := 0.1
const REED_PEAK_TO_M := 0.9
const REED_MAX_SLOPE := 0.268
const REED_CHANCE := 1.0
const REED_GAP_WAVELENGTH_M := 35.0
## the battle look: water depth where a belt ends (least, most) and the steepest shore with reeds.
const SCENE_REED_END_M := Vector2(0.25, 1.15)
const SCENE_REED_MAX_SLOPE := 0.268
const REED_GAP_FROM := 0.3
const REED_GAP_TO := 0.45
## Bank reeds on land no more than this over a lake's level within its band (a mouth's marsh,
## TASK-229) count as lake reeds: the lake reed bands draw them, out to the far view.
const MARSH_REED_ABOVE_M := 1.0
## A reed's top stands this far above the water (metres, a roll between the two).
const REED_ABOVE_M := Vector2(1.3, 2.3)
## Lilies: leaf cards on the surface at depth LILY_DEPTH_FROM_M .. LILY_DEPTH_TO_M in sheltered
## spots (enclosure from .. to), in sparse patches.
const LILY_DEPTH_FROM_M := 0.5
const LILY_DEPTH_TO_M := 2.0
const LILY_SHELTER_FROM := 0.3
const LILY_SHELTER_TO := 0.6
const LILY_CHANCE := 0.25
## Lilies float this far above the water (metres).
const LILY_LIFT_M := 0.03
const LILY_PATCH_WAVELENGTH_M := 22.0
const LILY_PATCH_FROM := 0.55
const LILY_PATCH_TO := 0.75
## Alder carr: land no more than CARR_ABOVE_M over the water, flatter than CARR_MAX_SLOPE (tan 5
## degrees), within the land band (30 m) of a lake.
const CARR_ABOVE_M := 2.5
const CARR_MAX_SLOPE := 0.0875
const CARR_BAND_M := 30.0
## Keep-off disc round a data bridge beyond half its length (metres).
const BRIDGE_MARGIN_M := 3.0
## Water this close to built-up land (a village shore) carries no reeds or lilies (metres).
## Depth within this of the water line, or in a cell that crosses it, is always asked of the
## terrain, not interpolated (metres).
const INTERPOLATE_BELOW_M := 0.1
const BUILT_UP_CLEARANCE_M := 12.0
## Reeds and lilies keep this far (metres) past the edge of a reach's channel (TASK-229).
const CHANNEL_MARGIN_M := 0.5
## Rivers (add_rivers): range of the distance code, the land stamped beside the edge (more than the
## diagonal of a texel, so that a point on the bank has data all round), metres a step of the half
## width, and the land beside the edge on which reeds still stand.
const RIVER_RANGE_M := 8.0
const RIVER_OUT_M := 6.5
const RIVER_HALF_STEP_M := 0.1
const RIVER_REED_LAND_M := 0.6

var rect_m := Rect2()
var texel_m := TEXEL_M
var size := Vector2i.ZERO
var data := PackedByteArray()
## Texels that hold data (tests, logging).
var stamped := 0
## Drawn height per metre of the terrain (WaterTerrain.vertical.x): a reed's or a lily's height.
var y_per_m := 1.0
## Texel index -> Vector2i(distance code, half width code) along the rivers (battle look,
## add_rivers).
var rivers: Dictionary[int, Vector2i] = {}
var _texture: ImageTexture
## Indices of the texels the stamping visited (the later passes visit only those).
var _visited := PackedInt32Array()
## Build scratch: distance to the stamping segment (+ 1 mm, 0 = not visited) and the lake level.
var _dist := PackedFloat32Array()
var _level := PackedFloat32Array()


## The field of the lakes of `terrain` over their bounds (a field of size 1 x 1 without lakes).
## `cover` (optional) clears the texels of built-up land. `clip_m` (metres, optional; TASK-226b):
## only the lakes whose bounds touch it (the reeds and lilies stay on the map's lakes when the
## water also holds the ring's). Pure; worker-safe.
## `with_rivers` makes the rect hold the rivers as well (for `add_rivers`).
static func build(
	terrain: WaterTerrain,
	cover: LandCover = null,
	texel := TEXEL_M,
	clip_m := Rect2(),
	with_rivers := false
) -> ShoreField:
	var field := ShoreField.new()
	field.texel_m = texel
	field.y_per_m = terrain.vertical.x
	var net := terrain.network
	var lakes: Array[WaterNetwork.Body] = []
	var bounds := Rect2()
	for body in net.bodies:
		if body.kind != WaterGeometry.PolygonKind.STILL:
			continue
		if clip_m.has_area() and not body.box.intersects(clip_m, true):
			continue
		lakes.append(body)
		bounds = body.box if lakes.size() == 1 else bounds.merge(body.box)
	if with_rivers:
		for reach in net.reaches:
			for p in reach.points:
				if clip_m.has_area() and not clip_m.has_point(p):
					continue
				bounds = bounds.expand(p) if bounds.has_area() else Rect2(p, Vector2.ONE)
	if not bounds.has_area():
		field.rect_m = Rect2(Vector2.ZERO, Vector2.ONE * texel)
		field.size = Vector2i.ONE
		field.data.resize(2)
		return field
	var grow := maxf(LAND_BAND_M, WATER_BAND_M) + texel
	field.rect_m = bounds.grow(grow)
	field.size = Vector2i(ceili(field.rect_m.size.x / texel), ceili(field.rect_m.size.y / texel))
	field.data.resize(field.size.x * field.size.y * 2)
	field._dist.resize(field.size.x * field.size.y)
	field._level.resize(field.size.x * field.size.y)
	for body in lakes:
		for ring in body.rings:
			field._stamp_ring(body.level, ring)
	field._finish_texels(terrain, cover)
	field._block_bridges(net)
	field._block_channels(net)
	if cover != null:
		field._block_in_front_of_built_up(cover, terrain.metres_per_unit)
	field._fill_enclosure()
	return field


## Depth code of `depth` metres.
static func encode_depth(depth: float) -> int:
	return clampi(1 + roundi((depth + DEPTH_RANGE_M) / (2.0 * DEPTH_RANGE_M) * 254.0), 1, 255)


## Depth in metres of a depth code (> 0).
static func decode_depth(code: int) -> float:
	return (code - 1) / 254.0 * 2.0 * DEPTH_RANGE_M - DEPTH_RANGE_M


## Share 0..1 (0.0-1.0) of reed density at `depth_m` metres of water, on a shore of `slope` (rise
## over run) and a gap noise value 0..1: the depth band and the gaps; 0 on dry land, in deep water,
## on steep shores.
static func reed_density(depth_m: float, slope: float, gap_noise: float) -> float:
	if depth_m <= 0.0 or depth_m >= REED_DEPTH_MAX_M or slope > REED_MAX_SLOPE:
		return 0.0
	var band := (
		smoothstep(0.0, REED_PEAK_FROM_M, depth_m)
		* (1.0 - smoothstep(REED_PEAK_TO_M, REED_DEPTH_MAX_M, depth_m))
	)
	return band * smoothstep(REED_GAP_FROM, REED_GAP_TO, gap_noise)


## The reed belts of the battle look (TASK-317e): the twin of scene_reeds.gdshaderinc, for tests.
## Share 0..1 of the cells with a reed; the noises are -1..1: bays without reeds, clumps, single
## tufts.
static func scene_reed_share(
	depth_m: float, slope: float, bay: float, clump: float, fine: float
) -> float:
	if depth_m <= 0.0 or slope > SCENE_REED_MAX_SLOPE:
		return 0.0
	var end := lerpf(SCENE_REED_END_M.x, SCENE_REED_END_M.y, 0.5 + 0.5 * clump)
	end *= smoothstep(-0.45, 0.05, bay)
	var inside := 1.0 - smoothstep(0.45, 1.0, depth_m / maxf(end, 0.01))
	return inside * smoothstep(-0.9, 0.1, fine + 1.4 * inside - 0.4)


## The chance of a lily on a cell: depth band x shelter x patch noise x LILY_CHANCE.
static func lily_chance(depth_m: float, enclosure: float, patch_noise: float) -> float:
	if depth_m < LILY_DEPTH_FROM_M or depth_m > LILY_DEPTH_TO_M:
		return 0.0
	return (
		LILY_CHANCE
		* smoothstep(LILY_SHELTER_FROM, LILY_SHELTER_TO, enclosure)
		* smoothstep(LILY_PATCH_FROM, LILY_PATCH_TO, patch_noise)
	)


## Whether land `depth_m` (negative: above the water) with `slope` is alder carr ground.
static func is_carr(depth_m: float, slope: float) -> bool:
	return depth_m <= 0.0 and depth_m >= -CARR_ABOVE_M and slope <= CARR_MAX_SLOPE


## A reed's height in metres: its foot's water depth plus a roll (0..1) of REED_ABOVE_M.
static func reed_height_m(depth_m: float, roll: float) -> float:
	return depth_m + lerpf(REED_ABOVE_M.x, REED_ABOVE_M.y, roll)


## The depth code at texel (x, y), 0 outside the image or without data.
func code_at(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= size.x or y >= size.y:
		return 0
	return data[(y * size.x + x) * 2]


## The texel of `p` (metres).
func texel_of(p: Vector2) -> Vector2i:
	return Vector2i(((p - rect_m.position) / texel_m).floor())


## The field at `p` (metres), bilinear over the four texels round it like the shader: {"depth"
## (metres, positive in the water), "slope" (rise over run of the depth, the bilinear cell's
## gradient), "enclosure" (0..1)}, or {} when one of the four texels has no data (the band's edge,
## built-up land, bridges).
func sample(p: Vector2) -> Dictionary:
	var f := (p - rect_m.position) / texel_m - Vector2(0.5, 0.5)
	var x0 := floori(f.x)
	var y0 := floori(f.y)
	var u := f.x - x0
	var v := f.y - y0
	var c00 := code_at(x0, y0)
	var c10 := code_at(x0 + 1, y0)
	var c01 := code_at(x0, y0 + 1)
	var c11 := code_at(x0 + 1, y0 + 1)
	if c00 == 0 or c10 == 0 or c01 == 0 or c11 == 0:
		return {}
	var d00 := decode_depth(c00)
	var d10 := decode_depth(c10)
	var d01 := decode_depth(c01)
	var d11 := decode_depth(c11)
	var gx := lerpf(d10 - d00, d11 - d01, v) / texel_m
	var gz := lerpf(d01 - d00, d11 - d10, u) / texel_m
	var e00 := data[(y0 * size.x + x0) * 2 + 1]
	var e10 := data[(y0 * size.x + x0 + 1) * 2 + 1]
	var e01 := data[((y0 + 1) * size.x + x0) * 2 + 1]
	var e11 := data[((y0 + 1) * size.x + x0 + 1) * 2 + 1]
	return {
		"depth": lerpf(lerpf(d00, d10, u), lerpf(d01, d11, u), v),
		"slope": Vector2(gx, gz).length(),
		"enclosure": lerpf(lerpf(e00, e10, u), lerpf(e01, e11, u), v) / 255.0,
	}


## Whether any texel over `rect` (metres) is land within CARR_ABOVE_M of the water (the ground
## carr may stand on; the slope is not checked: an over-estimate for the chunk's model set).
func has_carr_ground(rect: Rect2) -> bool:
	if stamped == 0:
		return false
	var a := texel_of(rect.position)
	var b := texel_of(rect.end)
	var low := encode_depth(-CARR_ABOVE_M)
	var high := encode_depth(0.0)
	for y in range(maxi(a.y, 0), mini(b.y, size.y - 1) + 1):
		for x in range(maxi(a.x, 0), mini(b.x, size.x - 1) + 1):
			var code := data[(y * size.x + x) * 2]
			if code != 0 and code >= low and code <= high:
				return true
	return false


## Whether any texel over `rect` (metres) is water of reed depth (0 .. REED_DEPTH_MAX_M; the slope
## and the gaps are not checked: an over-estimate for the far reed band's chunks).
func has_reed_water(rect: Rect2) -> bool:
	if stamped == 0:
		return false
	var a := texel_of(rect.position)
	var b := texel_of(rect.end)
	var low := encode_depth(0.0)
	var high := encode_depth(REED_DEPTH_MAX_M)
	for y in range(maxi(a.y, 0), mini(b.y, size.y - 1) + 1):
		for x in range(maxi(a.x, 0), mini(b.x, size.x - 1) + 1):
			var code := data[(y * size.x + x) * 2]
			if code > low and code <= high:
				return true
			if not rivers.is_empty() and rivers.has(y * size.x + x):
				return true
	return false


## The image as a texture, made once: the plants and the water of the battle look read the same one.
## Main thread.
func texture() -> ImageTexture:
	if _texture == null:
		_texture = ImageTexture.create_from_image(image())
	return _texture


func image() -> Image:
	var out := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RG8, data)
	if rivers.is_empty():
		return out
	out.convert(Image.FORMAT_RGBA8)
	var bytes := out.get_data()
	for at in rivers:
		bytes[at * 4 + 2] = rivers[at].x
		bytes[at * 4 + 3] = rivers[at].y
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, bytes)


## Stamps the shores of the rivers of `net` (battle look, TASK-331), off the ways of `keep_off` by
## `margin_m`, off built-up banks (`built_up` of 9 places), and off the lakes: their texels near a
## river keep the distance alone (half width 0), which thins the lake's reeds there. Worker-safe.
func add_rivers(
	net: WaterNetwork,
	keep_off: ShoreKeepOff,
	margin_m: float,
	cover: LandCover,
	mpu: float,
	built_up := 5
) -> void:
	var nearest: Dictionary[int, float] = {}
	for reach in net.reaches:
		for i in reach.points.size() - 1:
			_stamp_river(reach, i, nearest)
	_stamp_river_areas(net, nearest)
	var around: Array[Vector2] = [Vector2.ZERO]
	for k in 8:
		around.append(Vector2.from_angle(k * TAU / 8.0) * BUILT_UP_CLEARANCE_M)
	for at: int in rivers.keys():
		var y := at / size.x
		var p := rect_m.position + (Vector2(at - y * size.x, y) + Vector2(0.5, 0.5)) * texel_m
		if net.body_at(p, true) >= 0:
			rivers[at] = Vector2i(rivers[at].x, 0)
			continue
		var off := keep_off != null and keep_off.blocked(p, margin_m)
		if not off and cover != null:
			var built := 0
			for step in around:
				var q := (p + step) / mpu
				built += int(cover.class_at(q.x, q.y) == LandCover.Kind.URBAN)
			off = built >= built_up
		if off:
			rivers.erase(at)
	stamped += rivers.size()


## Segment `i` of `reach`: a texel keeps the smallest distance to an edge.
func _stamp_river(reach: WaterNetwork.Reach, i: int, nearest: Dictionary[int, float]) -> void:
	var a := reach.points[i]
	var b := reach.points[i + 1]
	var ha := reach.width[i] * 0.5
	var hb := reach.width[i + 1] * 0.5
	var grow := Vector2.ONE * (maxf(ha, hb) + RIVER_OUT_M)
	var lo := texel_of(a.min(b) - grow)
	var hi := texel_of(a.max(b) + grow)
	for y in range(maxi(lo.y, 0), mini(hi.y, size.y - 1) + 1):
		for x in range(maxi(lo.x, 0), mini(hi.x, size.x - 1) + 1):
			var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
			var t := WaterGeom.project(p, a, b)
			var half := lerpf(ha, hb, t)
			var d := p.distance_to(a.lerp(b, t)) - half
			var at := y * size.x + x
			if d > RIVER_OUT_M or d >= nearest.get(at, INF):
				continue
			nearest[at] = d
			rivers[at] = Vector2i(river_code(d), clampi(roundi(half / RIVER_HALF_STEP_M), 0, 255))


## Where a river area of the data is wider than the reach, its bank is the river's: the distance to
## the strip and to the area, whichever is smaller (< 0 in the water).
func _stamp_river_areas(net: WaterNetwork, nearest: Dictionary[int, float]) -> void:
	var edges: Dictionary[int, float] = {}
	for body in net.bodies:
		if body.kind != WaterGeometry.PolygonKind.RIVER:
			continue
		for ring in body.rings:
			for i in ring.size():
				_stamp_area_edge(ring[i], ring[(i + 1) % ring.size()], edges)
	if edges.is_empty():
		return
	for at: int in edges.keys() + nearest.keys():
		var y := at / size.x
		var p := rect_m.position + (Vector2(at - y * size.x, y) + Vector2(0.5, 0.5)) * texel_m
		var d: float = edges.get(at, RIVER_OUT_M)
		if net.body_at(p, false) >= 0:
			d = -d
		if d >= nearest.get(at, INF):
			continue
		var half_code := rivers[at].y if rivers.has(at) else 0
		if half_code == 0:
			var near := net.nearest_reach(p, WaterSurfaces.AREA_MOST_M)
			if near.is_empty():
				continue
			half_code = clampi(roundi(float(near["width"]) * 0.5 / RIVER_HALF_STEP_M), 1, 255)
		nearest[at] = d
		rivers[at] = Vector2i(river_code(d), half_code)


## Keeps in `edges` the smallest distance of the texels within RIVER_OUT_M of a-b.
func _stamp_area_edge(a: Vector2, b: Vector2, edges: Dictionary[int, float]) -> void:
	var grow := Vector2.ONE * RIVER_OUT_M
	var lo := texel_of(a.min(b) - grow)
	var hi := texel_of(a.max(b) + grow)
	for y in range(maxi(lo.y, 0), mini(hi.y, size.y - 1) + 1):
		for x in range(maxi(lo.x, 0), mini(hi.x, size.x - 1) + 1):
			var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
			var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
			if d <= RIVER_OUT_M and d < edges.get(y * size.x + x, INF):
				edges[y * size.x + x] = d


## Distance code of `d` metres from a river's edge (channel B).
static func river_code(d: float) -> int:
	return clampi(1 + roundi((d + RIVER_RANGE_M) / (2.0 * RIVER_RANGE_M) * 254.0), 1, 255)


## The river's shore at `p` (metres) as the shader reads it (scene_river_shore): Vector2(signed
## distance to the edge, negative in the water, half width); (INF, 0) without data.
func river_at(p: Vector2) -> Vector2:
	var f := (p - rect_m.position) / texel_m - Vector2(0.5, 0.5)
	var from := Vector2i(f.floor())
	var u := f - Vector2(from)
	var out := Vector2.ZERO
	for k in 4:
		var x := from.x + (k & 1)
		var y := from.y + (k >> 1)
		var at := y * size.x + x
		if x < 0 or y < 0 or x >= size.x or y >= size.y or not rivers.has(at):
			return Vector2(INF, 0.0)
		var weight := (u.x if k & 1 else 1.0 - u.x) * (u.y if k >> 1 else 1.0 - u.y)
		var code := rivers[at]
		var d := (code.x - 1) / 254.0 * 2.0 * RIVER_RANGE_M - RIVER_RANGE_M
		out += Vector2(d, code.y * RIVER_HALF_STEP_M) * weight
	return out


## The reeds of a river (battle look): the twin of scene_reeds.gdshaderinc. Share 0..1 of the cells
## with a reed `d` metres from the edge (negative in the water) of a river `half` metres to each
## side, for the noises (-1..1) of scene_reed_share; `belt` = (share of the half width, least, most
## metres).
static func scene_river_reed_share(
	d: float, half: float, belt: Vector3, bay: float, clump: float, fine: float
) -> float:
	if d >= RIVER_REED_LAND_M or half <= 0.0:
		return 0.0
	var grows := smoothstep(-0.25, 0.25, bay)
	var wide := clampf(belt.x * half, belt.y, belt.z) * lerpf(0.35, 1.0, 0.5 + 0.5 * clump) * grows
	var inside := 1.0 - smoothstep(0.45, 1.0, maxf(-d, 0.0) / maxf(wide, 0.01))
	inside *= smoothstep(0.0, 0.3, grows) * (1.0 - smoothstep(0.0, RIVER_REED_LAND_M, d))
	return inside * smoothstep(-0.9, 0.1, fine + 1.4 * inside - 0.4)


## Visits every texel within the band of the shore `ring` of a lake at `level` metres, remembering
## its distance to the nearest edge seen and the level (_finish_texels asks the terrain for depths).
func _stamp_ring(level: float, ring: PackedVector2Array) -> void:
	var n := ring.size()
	var band := maxf(LAND_BAND_M, WATER_BAND_M)
	for i in n:
		var a := ring[i]
		var b := ring[(i + 1) % n]
		var ab := b - a
		var len2 := ab.length_squared()
		if len2 < 1e-6:
			continue
		var y0 := maxi(floori((minf(a.y, b.y) - band - rect_m.position.y) / texel_m), 0)
		var y1 := mini(ceili((maxf(a.y, b.y) + band - rect_m.position.y) / texel_m), size.y - 1)
		for y in range(y0, y1 + 1):
			var span := _row_span(a, b, rect_m.position.y + (y + 0.5) * texel_m, band)
			if span.x > span.y:
				continue
			var x0 := maxi(floori((span.x - rect_m.position.x) / texel_m) - 1, 0)
			var x1 := mini(ceili((span.y - rect_m.position.x) / texel_m) + 1, size.x - 1)
			for x in range(x0, x1 + 1):
				var idx := y * size.x + x
				var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
				var q := a + ab * clampf((p - a).dot(ab) / len2, 0.0, 1.0)
				var dist := p.distance_to(q)
				if dist > band or (_dist[idx] != 0.0 and _dist[idx] - 0.001 <= dist):
					continue
				if _dist[idx] == 0.0:
					_visited.append(idx)
				_dist[idx] = dist + 0.001
				_level[idx] = level


## Depth of every visited texel: exact on a stride-2 lattice and wherever the interpolated depth
## is within INTERPOLATE_BELOW_M of the water line, interpolated between lattice texels elsewhere
## (the bed and the land are smooth away from the shoreline; the terrain query is the cost);
## then the band, built-up cover and the code.
func _finish_texels(terrain: WaterTerrain, cover: LandCover) -> void:
	var mpu := terrain.metres_per_unit
	var depth := PackedFloat32Array()
	depth.resize(size.x * size.y)
	depth.fill(NAN)
	for pass_index in 2:
		for idx in _visited:
			var y := idx / size.x
			var x := idx - y * size.x
			var even := (x & 1) == 0 and (y & 1) == 0
			if (pass_index == 0) != even:
				continue
			var exact := even
			var value := 0.0
			if not even:
				var x0 := x & ~1
				var y0 := y & ~1
				var x1 := mini(x0 + 2, size.x - 1)
				var y1 := mini(y0 + 2, size.y - 1)
				var d00 := depth[y0 * size.x + x0]
				var d10 := depth[y0 * size.x + x1]
				var d01 := depth[y1 * size.x + x0]
				var d11 := depth[y1 * size.x + x1]
				if is_nan(d00 + d10 + d01 + d11):
					exact = true
				else:
					var wx := 0.5 * (x & 1)
					var wy := 0.5 * (y & 1)
					value = lerpf(lerpf(d00, d10, wx), lerpf(d01, d11, wx), wy)
					exact = (
						absf(value) < INTERPOLATE_BELOW_M
						or (d00 > 0.0) != (d10 > 0.0)
						or (d00 > 0.0) != (d01 > 0.0)
						or (d00 > 0.0) != (d11 > 0.0)
					)
			if exact:
				var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
				value = _level[idx] - terrain.height_m(p)
			depth[idx] = value
	for idx in _visited:
		var y := idx / size.x
		var x := idx - y * size.x
		var value := depth[idx]
		var dist := _dist[idx] - 0.001
		if (value > 0.0 and dist > WATER_BAND_M) or (value <= 0.0 and dist > LAND_BAND_M):
			continue
		if cover != null:
			var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
			if cover.class_at(p.x / mpu, p.y / mpu) == LandCover.Kind.URBAN:
				continue
		data[idx * 2] = encode_depth(value)
		stamped += 1
	_dist = PackedFloat32Array()
	_level = PackedFloat32Array()


## The x interval (metres, lo > hi when empty) of the row at z = `cz` within `radius` of the segment
## a-b: the capsule is convex, so the hull of its end circles and its strip is exact.
static func _row_span(a: Vector2, b: Vector2, cz: float, radius: float) -> Vector2:
	var lo := INF
	var hi := -INF
	for e in [a, b]:
		var dz: float = cz - e.y
		if absf(dz) <= radius:
			var w := sqrt(radius * radius - dz * dz)
			lo = minf(lo, e.x - w)
			hi = maxf(hi, e.x + w)
	var d := b - a
	var len2 := d.length_squared()
	var rl := radius * sqrt(len2)
	var s_lo := -INF
	var s_hi := INF
	var dz := cz - a.y
	if absf(d.y) > 1e-9:
		var x1 := a.x + (-rl + dz * d.x) / d.y
		var x2 := a.x + (rl + dz * d.x) / d.y
		s_lo = minf(x1, x2)
		s_hi = maxf(x1, x2)
	elif absf(dz * d.x) > rl:
		s_lo = INF
		s_hi = -INF
	if absf(d.x) > 1e-9:
		var t0 := a.x - dz * d.y / d.x
		var t1 := t0 + len2 / d.x
		s_lo = maxf(s_lo, minf(t0, t1))
		s_hi = minf(s_hi, maxf(t0, t1))
	else:
		var t := dz * d.y / len2
		if t < 0.0 or t > 1.0:
			s_lo = INF
			s_hi = -INF
	if s_lo <= s_hi:
		lo = minf(lo, s_lo)
		hi = maxf(hi, s_hi)
	return Vector2(lo, hi)


## No data in the keep-off discs of the data bridges.
func _block_bridges(net: WaterNetwork) -> void:
	for crossing in net.crossings:
		if crossing.kind != WaterNetwork.CrossingKind.BRIDGE:
			continue
		var r := maxf(crossing.length_m * 0.5, 6.0) + BRIDGE_MARGIN_M
		var lo := (crossing.position - Vector2(r, r) - rect_m.position) / texel_m
		var hi := (crossing.position + Vector2(r, r) - rect_m.position) / texel_m
		for y in range(maxi(floori(lo.y), 0), mini(ceili(hi.y), size.y - 1) + 1):
			for x in range(maxi(floori(lo.x), 0), mini(ceili(hi.x), size.x - 1) + 1):
				var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
				if p.distance_to(crossing.position) <= r:
					data[(y * size.x + x) * 2] = 0


## No data within `margin_m` of the `segments` (metres: from x, z, to x, z): no reeds or lilies
## round the jetties of the battle look (TASK-317e). Before the field's texture is made.
func block_segments(segments: PackedVector4Array, margin_m: float) -> void:
	for s in segments:
		var a := Vector2(s.x, s.y)
		var b := Vector2(s.z, s.w)
		var grow := Vector2.ONE * margin_m
		var from := texel_of(a.min(b) - grow)
		var to := texel_of(a.max(b) + grow)
		for y in range(maxi(from.y, 0), mini(to.y, size.y - 1) + 1):
			for x in range(maxi(from.x, 0), mini(to.x, size.x - 1) + 1):
				var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
				if p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) <= margin_m:
					data[(y * size.x + x) * 2] = 0


## No data on the texels of a reach's channel (within its half width plus CHANNEL_MARGIN_M): a
## stream through a lake's shallows or a mouth's bay (TASK-229) keeps its water open through the
## reeds.
func _block_channels(net: WaterNetwork) -> void:
	var bounds := rect_m
	for reach in net.reaches:
		for i in reach.points.size() - 1:
			var a := reach.points[i]
			var b := reach.points[i + 1]
			var ha := reach.width[i] * 0.5 + CHANNEL_MARGIN_M
			var hb := reach.width[i + 1] * 0.5 + CHANNEL_MARGIN_M
			var grow := Vector2.ONE * maxf(ha, hb)
			var box := Rect2(a.min(b) - grow, (a.max(b) - a.min(b)) + grow * 2.0)
			if not bounds.intersects(box):
				continue
			var lo := (box.position - rect_m.position) / texel_m
			var hi := (box.end - rect_m.position) / texel_m
			for y in range(maxi(floori(lo.y), 0), mini(ceili(hi.y), size.y - 1) + 1):
				for x in range(maxi(floori(lo.x), 0), mini(ceili(hi.x), size.x - 1) + 1):
					var at := (y * size.x + x) * 2
					if data[at] == 0:
						continue
					var p := rect_m.position + (Vector2(x, y) + Vector2(0.5, 0.5)) * texel_m
					var t := WaterGeom.project(p, a, b)
					if p.distance_to(a.lerp(b, t)) <= lerpf(ha, hb, t):
						data[at] = 0


## No data on the water texels within BUILT_UP_CLEARANCE_M of built-up land (eight directions).
func _block_in_front_of_built_up(cover: LandCover, mpu: float) -> void:
	var dirs: Array[Vector2] = []
	for k in 8:
		dirs.append(Vector2.from_angle(k * TAU / 8.0) * BUILT_UP_CLEARANCE_M)
	var limit := encode_depth(LILY_DEPTH_TO_M)
	var blocked: Array[int] = []
	for idx in _visited:
		var at := idx * 2
		var code := data[at]
		if code == 0 or code > limit or code <= encode_depth(0.0):
			continue
		var y := idx / size.x
		var p := rect_m.position + (Vector2(idx - y * size.x, y) + Vector2(0.5, 0.5)) * texel_m
		for dir in dirs:
			var q := p + dir
			if cover.class_at(q.x / mpu, q.y / mpu) == LandCover.Kind.URBAN:
				blocked.append(at)
				break
	for at in blocked:
		data[at] = 0


## The enclosure channel of the water texels of lily depth.
func _fill_enclosure() -> void:
	var from_code := encode_depth(LILY_DEPTH_FROM_M)
	var to_code := encode_depth(LILY_DEPTH_TO_M)
	var steps := roundi(ENCLOSURE_RANGE_M / ENCLOSURE_STEP_M)
	var dirs: Array[Vector2] = []
	for k in ENCLOSURE_DIRECTIONS:
		var angle := TAU * (k + 0.5) / ENCLOSURE_DIRECTIONS
		dirs.append(Vector2(cos(angle), sin(angle)) * (ENCLOSURE_STEP_M / texel_m))
	var land_code := encode_depth(0.0)
	# One value per 2 x 2 texels (the enclosure is smooth), computed from the block's corner.
	var half_w := (size.x + 1) / 2
	var done := PackedByteArray()
	done.resize(half_w * ((size.y + 1) / 2))
	for idx in _visited:
		var code := data[idx * 2]
		if code < from_code or code > to_code:
			continue
		var y := idx / size.x
		var x := idx - y * size.x
		var block := (y >> 1) * half_w + (x >> 1)
		if done[block] == 0:
			var hits := 0
			for dir in dirs:
				for step in range(1, steps + 1):
					var q := Vector2(x & ~1, y & ~1) + dir * step
					var other := code_at(floori(q.x), floori(q.y))
					if other != 0 and other <= land_code:
						hits += 1
						break
			done[block] = 1 + hits
		data[idx * 2 + 1] = roundi(255.0 * (done[block] - 1) / ENCLOSURE_DIRECTIONS)
