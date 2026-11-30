class_name WaterMouths
extends RefCounted
## Mouths of the reaches at the lakes (TASK-229, ADR 0034 addendum): where a reach enters or leaves
## a lake, the lake gets a funnel-shaped bay along the reach's last stretch - as wide as the reach
## at the bay's tip, widening like a trumpet towards the lake - whose corners with the shore are
## rounded (a local morphological closing of the lake). The bay is the lake's own water, so the
## ground shaped by the lake (WaterTerrain), the lake mesh, the shore vegetation (ShoreField) and
## the keep-off of the plants follow it. The mouths are kept on the network: the meshes and the
## ground blend the reach's colour into the lake's along the funnel (`lake_share`) and the land
## round a mouth is marsh (`marsh_at`). Runs last in WaterNetwork.build. Pure and deterministic.

## A funnel shorter than this (metres) is not cut (a reach of a few metres between two lakes).
const MIN_LENGTH_M := 3.0
## Sample spacing (metres) of the funnel's sides, and its count bounds.
const SIDE_STEP_M := 1.5
const MIN_SIDE_SAMPLES := 8
## The funnel runs this share of the mouth's half width on into the lake (no sliver at a curved
## shore).
const OVERLAP_SHARE := 0.6
## Corners of the circles that bound the rounding.
const DISC_SIDES := 48
## Marsh noise: wavelength (metres) and how far it moves the marsh edge (share of the radius).
const MARSH_NOISE_M := 18.0
const MARSH_NOISE_SHARE := 0.3
## Marsh this strong (marsh_of) is open: no forest and no open-country trees on it, only reeds.
const OPEN_MARSH := 0.6
## The marsh is full out to this share of its radius.
const MARSH_FULL_SHARE := 0.45


## Finds the mouths of `net` (into `net.mouths`) and cuts their bays into the lakes; returns how
## many bays were cut (`net`'s body index is stale then).
static func shape(net: WaterNetwork, s: WaterNetworkSettings) -> int:
	net.mouths.clear()
	var cut := 0
	for j in net.junctions:
		if j.kind == WaterNetwork.JunctionKind.CONFLUENCE:
			continue
		if j.other < 0 or j.other >= net.bodies.size():
			continue
		var body := net.bodies[j.other]
		if body.kind != WaterGeometry.PolygonKind.STILL:
			continue
		var mouth := _mouth(net, j, s)
		if mouth == null:
			continue
		net.mouths.append(mouth)
		if _cut_bay(net, mouth):
			cut += 1
	return cut


## Share 0..1 of the lake in the water `along` metres from the start of the mouth's reach (`total`
## metres long): 0 above the funnel's tip, rising smoothly to 1 at the shore.
static func lake_share(mouth: WaterNetwork.Mouth, along: float, total: float) -> float:
	var from_shore := along if mouth.at_start else total - along
	return 1.0 - smoothstep(0.0, 1.0, clampf(from_shore / maxf(mouth.length_m, 0.01), 0.0, 1.0))


## Half width (metres) of the funnel of `mouth` at `u` (0 at its tip, 1 at the shore): a trumpet.
static func funnel_half(mouth: WaterNetwork.Mouth, u: float) -> float:
	var k := clampf(u, 0.0, 1.0)
	return lerpf(mouth.tip_half_m, mouth.mouth_half_m, k * k)


## The share of the lake at `along` metres of reach `reach_index` (the strongest of its mouths), 0
## without one.
static func reach_lake_share(net: WaterNetwork, reach_index: int, along: float) -> float:
	var share := 0.0
	for mouth in net.mouths:
		if mouth.reach == reach_index:
			share = maxf(share, lake_share(mouth, along, net.reaches[reach_index].length()))
	return share


## Marsh strength 0..1 at `p` (metres) round the mouths of `net`: full near a mouth, out to a noisy
## edge at about `marsh_m` from its centre.
static func marsh_at(net: WaterNetwork, p: Vector2) -> float:
	var best := 0.0
	for mouth in net.mouths:
		best = maxf(best, marsh_of(mouth, p))
	return best


## Marsh strength 0..1 of one mouth at `p` (metres).
static func marsh_of(mouth: WaterNetwork.Mouth, p: Vector2) -> float:
	var d := p.distance_to(mouth.marsh_centre)
	if d >= mouth.marsh_m * (1.0 + MARSH_NOISE_SHARE):
		return 0.0
	var edge := mouth.marsh_m * (1.0 + MARSH_NOISE_SHARE * (2.0 * noise(p) - 1.0))
	return 1.0 - smoothstep(mouth.marsh_m * MARSH_FULL_SHARE, edge, d)


## Smooth 2D value noise 0..1 (MARSH_NOISE_M wavelength), the same at the same point.
static func noise(p: Vector2) -> float:
	var f := p / MARSH_NOISE_M
	var i := Vector2i(floori(f.x), floori(f.y))
	var u := f - Vector2(i)
	u = Vector2(smoothstep(0.0, 1.0, u.x), smoothstep(0.0, 1.0, u.y))
	var top := lerpf(_lattice(i.x, i.y), _lattice(i.x + 1, i.y), u.x)
	var bottom := lerpf(_lattice(i.x, i.y + 1), _lattice(i.x + 1, i.y + 1), u.x)
	return lerpf(top, bottom, u.y)


static func _lattice(x: int, y: int) -> float:
	var h := ((x * 73856093) ^ (y * 19349663) ^ 0x2C1B3C6D) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0


## The mouth of junction `j` (an inflow / outflow of a lake), null when the reach is too short.
static func _mouth(
	net: WaterNetwork, j: WaterNetwork.Junction, s: WaterNetworkSettings
) -> WaterNetwork.Mouth:
	var reach := net.reaches[j.reach]
	var n := reach.points.size()
	if n < 2:
		return null
	var total := reach.length()
	var end_i := 0 if j.at_start else n - 1
	var width := reach.width[end_i]
	var length := minf(
		minf(maxf(s.mouth_funnel_widths * width, s.mouth_funnel_min_m), s.mouth_funnel_max_m),
		s.mouth_funnel_max_share * total
	)
	if length < MIN_LENGTH_M:
		return null
	var mouth := WaterNetwork.Mouth.new()
	mouth.reach = j.reach
	mouth.at_start = j.at_start
	mouth.body = j.other
	mouth.position = reach.points[end_i]
	var inner := reach.points[1] if j.at_start else reach.points[n - 2]
	mouth.direction = (mouth.position - inner).normalized()
	mouth.length_m = length
	var tip_along := length if j.at_start else total - length
	mouth.tip_half_m = _width_at(reach, tip_along) * 0.5
	mouth.mouth_half_m = clampf(
		s.mouth_share * mouth.tip_half_m,
		mouth.tip_half_m + s.mouth_extra_m,
		mouth.tip_half_m + maxf(s.mouth_extra_max_m, s.mouth_extra_m)
	)
	mouth.fillet_m = maxf(s.mouth_fillet_share * mouth.mouth_half_m, s.mouth_fillet_min_m)
	mouth.marsh_centre = mouth.position - mouth.direction * length * 0.5
	mouth.marsh_m = maxf(s.mouth_marsh_share * length, s.mouth_marsh_min_m) + mouth.mouth_half_m
	return mouth


## Cuts the bay of `mouth` into its lake's outer ring; false when the polygon operations gave
## nothing usable (the lake is left as it was).
static func _cut_bay(net: WaterNetwork, mouth: WaterNetwork.Mouth) -> bool:
	var body := net.bodies[mouth.body]
	var ring := _ccw(body.rings[0])
	var funnel := _funnel(net.reaches[mouth.reach], mouth)
	if funnel.size() < 3:
		return false
	var united := ring
	for piece in _off_other_water(net, mouth.body, funnel):
		var merged := _largest(Geometry2D.merge_polygons(united, piece))
		if not merged.is_empty():
			united = merged
	# Round the corners near the mouth: close (grow, then shrink) the lake cut to a disc round the
	# mouth, and keep what the closing adds inside a smaller disc (the cut's own edge stays out).
	var r := mouth.fillet_m
	var keep := mouth.mouth_half_m + 1.6 * r
	var local := Geometry2D.intersect_polygons(united, _disc(mouth.position, keep + 2.5 * r))
	var added: Array[PackedVector2Array] = []
	for piece in local:
		if Geometry2D.is_polygon_clockwise(piece):
			continue
		for grown in _offset(piece, r):
			for closed in _offset(grown, -r):
				for part in Geometry2D.intersect_polygons(closed, _disc(mouth.position, keep)):
					if not Geometry2D.is_polygon_clockwise(part):
						added.append_array(_off_other_water(net, mouth.body, part))
	for part in added:
		var merged := _largest(Geometry2D.merge_polygons(united, part))
		if not merged.is_empty():
			united = merged
	body.rings[0] = united
	var box := Rect2(united[0], Vector2.ZERO)
	for p in united:
		box = box.expand(p)
	body.box = box
	return true


## The parts of `piece` outside every water body but `own`: a bay never reaches into another
## lake (it would lie at the wrong level there) or a river area.
static func _off_other_water(
	net: WaterNetwork, own: int, piece: PackedVector2Array
) -> Array[PackedVector2Array]:
	var parts: Array[PackedVector2Array] = [piece]
	var box := Rect2(piece[0], Vector2.ZERO)
	for p in piece:
		box = box.expand(p)
	for b in net.bodies.size():
		if b == own or not net.bodies[b].box.intersects(box, true):
			continue
		var other := _ccw(net.bodies[b].rings[0])
		var kept: Array[PackedVector2Array] = []
		for part in parts:
			for left in Geometry2D.clip_polygons(part, other):
				if not Geometry2D.is_polygon_clockwise(left):
					kept.append(left)
		parts = kept
	return parts


## The funnel polygon of `mouth`: both sides of the reach's last `length_m` metres (half width from
## the tip's to the mouth's, quadratic: a trumpet), run on past the shore into the lake.
static func _funnel(reach: WaterNetwork.Reach, mouth: WaterNetwork.Mouth) -> PackedVector2Array:
	var total := reach.length()
	var count := maxi(MIN_SIDE_SAMPLES, ceili(mouth.length_m / SIDE_STEP_M))
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for k in count + 1:
		var u := float(k) / count  # 0 at the tip, 1 at the shore
		var from_shore := (1.0 - u) * mouth.length_m
		var along := from_shore if mouth.at_start else total - from_shore
		var p := _point_at(reach, along)
		var ahead := _point_at(reach, along + (-0.5 if mouth.at_start else 0.5))
		var behind := _point_at(reach, along - (-0.5 if mouth.at_start else 0.5))
		var dir := (ahead - behind).normalized()
		if dir == Vector2.ZERO:
			dir = mouth.direction
		var half := funnel_half(mouth, u)
		var normal := Vector2(-dir.y, dir.x)
		left.append(p + normal * half)
		right.append(p - normal * half)
	var beyond := mouth.position + mouth.direction * mouth.mouth_half_m * OVERLAP_SHARE
	var normal_end := Vector2(-mouth.direction.y, mouth.direction.x)
	left.append(beyond + normal_end * mouth.mouth_half_m)
	right.append(beyond - normal_end * mouth.mouth_half_m)
	right.reverse()
	var out := left
	out.append_array(right)
	return _ccw(out)


## Point of `reach` `along` metres from its start (clamped to the line).
static func _point_at(reach: WaterNetwork.Reach, along: float) -> Vector2:
	return WaterGeom.point_along(reach.points, reach.along, clampf(along, 0.0, reach.length()))


## Width of `reach` `along` metres from its start.
static func _width_at(reach: WaterNetwork.Reach, along: float) -> float:
	for i in reach.points.size() - 1:
		if along <= reach.along[i + 1]:
			var span := reach.along[i + 1] - reach.along[i]
			var t := 0.0 if span <= 0.0 else clampf((along - reach.along[i]) / span, 0.0, 1.0)
			return lerpf(reach.width[i], reach.width[i + 1], t)
	return reach.width[reach.width.size() - 1]


## `polygon` offset by `delta` metres (grown when positive), whatever its winding.
static func _offset(polygon: PackedVector2Array, delta: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for part in Geometry2D.offset_polygon(_ccw(polygon), delta, Geometry2D.JOIN_ROUND):
		if not Geometry2D.is_polygon_clockwise(part):
			out.append(part)
	return out


static func _disc(centre: Vector2, radius: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in DISC_SIDES:
		out.append(centre + Vector2.from_angle(TAU * k / DISC_SIDES) * radius)
	return _ccw(out)


## The outer polygon of the largest area of a polygon operation's result (holes skipped), empty
## without.
static func _largest(polygons: Array[PackedVector2Array]) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_area := 0.0
	for p in polygons:
		if Geometry2D.is_polygon_clockwise(p):
			continue
		var area := absf(_area(p))
		if area > best_area:
			best_area = area
			best = p
	return best


## `ring` in the winding Geometry2D treats as an outer polygon.
static func _ccw(ring: PackedVector2Array) -> PackedVector2Array:
	if not Geometry2D.is_polygon_clockwise(ring):
		return ring
	var copy := ring.duplicate()
	copy.reverse()
	return copy


static func _area(ring: PackedVector2Array) -> float:
	var total := 0.0
	for i in ring.size():
		total += ring[i].cross(ring[(i + 1) % ring.size()])
	return total * 0.5
