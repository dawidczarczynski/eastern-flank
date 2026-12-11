class_name RoadRibbons
extends RefCounted
## Roads drawn from their real OSM polylines (TASK-202, presentation half), the road twin of the
## water geometry: `RoadGeometry` (HexGrid.roads(), metres in the grid frame) instead of the hex
## link ribbon. Active only on the `true` VisualScale preset and when the map has road runs;
## otherwise FeatureRibbonPlanner keeps today's hex ribbon, byte for byte.
##
## `plan` gives the centrelines for everything that reads road centrelines (scatter clearance,
## tree lines, forest masks, bridge sites) in FeatureRibbonPlanner's plan format, so those
## consumers need no change. `mesh` is the drawn ribbon: per run a strip of cross sections
## [-(h + verge), -h, +h, +(h + verge)] (h = half the carriageway width of the data, metres via
## MapScale) at most MAX_STEP_M apart so the drape follows the ground, mitred at bends. Per vertex:
## UV = (metres along the run, signed metres across), CUSTOM0 = (outward direction xz, grassy
## centre 0..1, end fade 1..0), CUSTOM1 = (h, verge, code, 0) with `code` = surface + 4 * marking
## + 16 * ruts + 32 * rank (see assets/shaders/road.gdshader). Junctions come from the shared OSM
## nodes: strips are drawn lowest class first and the more important road is lifted a step higher
## (RANK_LIFT_M), so overlapping quads are never coplanar; two runs that meet end to end share their
## joint tangent; a dead end gets a cap of one verge width that fades out. A bridge run
## (`FLAG_BRIDGE`) is cut where a bridge site's deck covers it (the deck is the road there).
## Pure and deterministic (no randomness).

## Longest distance between two cross sections, metres.
const MAX_STEP_M := 4.0
## Height of the ribbon over the ground, metres; plus RANK_LIFT_M per class rank step.
const BASE_LIFT_M := 0.05
const RANK_LIFT_M := 0.012
## Largest stretch of a cross section at a bend (1 / cos of half the turn).
const MITRE_MAX := 2.0
## Verge of a class without one (the default row), metres.
const MIN_VERGE_M := 0.5
## Distance, metres, within which two run ends count as one OSM node.
const NODE_KEY_SCALE := 10.0
const MARKING_BITS := 4
const RUTS_BIT := 16
const RANK_BIT := 32
const LANES := 3


## The mesh arrays being built: members of an object are appended to in place (a Dictionary of
## packed arrays would copy each array on every write).
class _Mesh:
	extends RefCounted
	var points := PackedVector2Array()
	var indices := PackedInt32Array()
	var uv := PackedVector2Array()
	var dirs := PackedVector2Array()
	var custom0 := PackedFloat32Array()
	var custom1 := PackedFloat32Array()
	var lift := PackedFloat32Array()

	func to_dictionary() -> Dictionary:
		return {
			"points": points,
			"indices": indices,
			"uv": uv,
			"dirs": dirs,
			"custom0": custom0,
			"custom1": custom1,
			"lift": lift,
		}


static var _styles: RoadStyles
static var _active_grid := 0
static var _active_roads := -1
static var _active_value := false


static func styles() -> RoadStyles:
	if _styles == null:
		_styles = RoadStyles.load_default()
	return _styles


## Whether `grid` is drawn from real road polylines: the `true` preset and a map with road runs.
## Cached per grid and its roads_version (set_roads on the same grid, or a new grid, recompute).
static func active(grid: HexGrid) -> bool:
	if grid == null or not VisualScale.is_true_size() or not grid.may_have_roads():
		return false
	var id := grid.get_instance_id()
	if _active_grid == id and _active_roads == grid.roads_version():
		return _active_value
	var roads := grid.roads()
	var value := roads != null and roads.has_data() and roads.problem() == ""
	_active_grid = id
	_active_roads = grid.roads_version()
	_active_value = value
	return value


## Importance of a road class: 6 motorway / trunk ... 1 path, 0 unknown. Higher is drawn on top.
static func rank(class_id: int) -> int:
	return 7 - class_id if class_id >= 1 and class_id <= 6 else 0


## Height of a ribbon of `rank` over the ground, metres.
static func lift_m(rank_value: int) -> float:
	return BASE_LIFT_M + RANK_LIFT_M * rank_value


## Verge width of a style in metres.
static func verge_m(style: int) -> float:
	return maxf(styles().verge_m(style), MIN_VERGE_M)


## Opacity of the ribbon at `across_m` metres from the centre: 1 over the carriageway, falling to
## 0 at the verge's outer edge (the GDScript twin of the shader's alpha).
static func edge_alpha(across_m: float, half_m: float, verge: float) -> float:
	return 1.0 - smoothstep(half_m + verge * 0.15, half_m + verge, absf(across_m))


## The centrelines in FeatureRibbonPlanner's plan format (world units): `lines`, per vertex
## `half_widths` of the whole ribbon (carriageway + verge), no discs. Tunnels are left out.
static func plan(grid: HexGrid) -> Dictionary:
	var lines: Array[PackedVector2Array] = []
	var halves: Array[PackedFloat32Array] = []
	var classes := PackedInt32Array()
	var roads := grid.roads()
	var mpu := MapScale.metres_per_unit
	for i in roads.run_count():
		if roads.run_has_flag(i, RoadGeometry.FLAG_TUNNEL) or roads.run_sizes[i] < 2:
			continue
		var poly := roads.run_polyline(i)
		var half := PackedFloat32Array()
		var whole := roads.run_width_m(i, styles()) * 0.5 + verge_m(roads.run_style(i))
		var line := PackedVector2Array()
		for p in poly:
			line.append(p / mpu)
			half.append(whole / mpu)
		lines.append(line)
		halves.append(half)
		classes.append(roads.run_classes[i])
	var outer: Array[PackedVector2Array] = []
	var edges: Array[PackedVector2Array] = []
	var water: Array[PackedFloat32Array] = []
	var fade: Array[PackedFloat32Array] = []
	var along: Array[PackedFloat32Array] = []
	var late: Array[bool] = []
	return {
		"lines": lines,
		"classes": classes,
		"half_widths": halves,
		"discs": PackedVector3Array(),
		"along": along,
		"outer": outer,
		"edges": edges,
		"water": water,
		"fade": fade,
		"late": late,
		"base_water_m": PackedFloat32Array(),
	}


## The ribbon mesh arrays (see the class comment): points (world XZ), indices (clockwise from
## above), uv, dirs, custom0, custom1 (float, 4 per vertex), lift (world units, per vertex).
## `bridge_sites` = Bridges sites ({position, span_m}); bridge runs are left out under them.
static func mesh(grid: HexGrid, bridge_sites: Array[Dictionary] = []) -> Dictionary:
	var out := _Mesh.new()
	var roads := grid.roads()
	var mpu := MapScale.metres_per_unit
	var order: Array[int] = []
	for i in roads.run_count():
		if roads.run_sizes[i] >= 2 and not roads.run_has_flag(i, RoadGeometry.FLAG_TUNNEL):
			order.append(i)
	order.sort_custom(
		func(a: int, b: int) -> bool:
			var ra := rank(roads.run_classes[a])
			var rb := rank(roads.run_classes[b])
			return ra < rb or (ra == rb and a < b)
	)
	var nodes := _nodes(roads, order)
	var sites := _site_circles(bridge_sites, mpu)
	for i in order:
		_append_run(out, roads, i, nodes, sites, mpu)
	return out.to_dictionary()


# --- junction nodes ---


static func _key(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x * NODE_KEY_SCALE), roundi(p.y * NODE_KEY_SCALE))


## {"touch": node key -> run ids touching it with any vertex, "ends": node key -> [{run, last,
## out}] of the run ends there (out = unit direction pointing out of the run)}.
static func _nodes(roads: RoadGeometry, order: Array[int]) -> Dictionary:
	var touch := {}
	var ends := {}
	for i in order:
		var poly := roads.run_polyline(i)
		for p in poly:
			var key := _key(p)
			var ids: Array = touch.get_or_add(key, [])
			if ids.is_empty() or ids[-1] != i:
				ids.append(i)
		var last := poly.size() - 1
		var first_out := (poly[0] - poly[1]).normalized()
		var last_out := (poly[last] - poly[last - 1]).normalized()
		(ends.get_or_add(_key(poly[0]), []) as Array).append(
			{"run": i, "last": false, "out": first_out}
		)
		(ends.get_or_add(_key(poly[last]), []) as Array).append(
			{"run": i, "last": true, "out": last_out}
		)
	return {"touch": touch, "ends": ends}


## Tangent (travel direction of the run) at a run end that meets exactly one other run end, so the
## two strips share their joint; ZERO when the end is no such joint.
static func _joint_tangent(nodes: Dictionary, run: int, last: bool, at: Vector2) -> Vector2:
	var list: Array = (nodes["ends"] as Dictionary).get(_key(at), [])
	if list.size() != 2:
		return Vector2.ZERO
	var mine: Dictionary = {}
	var other: Dictionary = {}
	for entry: Dictionary in list:
		if entry["run"] == run and entry["last"] == last:
			mine = entry
		else:
			other = entry
	if mine.is_empty() or other.is_empty() or other["run"] == run:
		return Vector2.ZERO
	var joint := ((mine["out"] as Vector2) - (other["out"] as Vector2)).normalized()
	if joint == Vector2.ZERO:
		return Vector2.ZERO
	var travel: Vector2 = mine["out"] if last else -(mine["out"] as Vector2)
	return joint if joint.dot(travel) >= 0.0 else -joint


static func _is_dead_end(nodes: Dictionary, run: int, at: Vector2, loop: bool) -> bool:
	if loop:
		return false
	for id: int in (nodes["touch"] as Dictionary).get(_key(at), []):
		if id != run:
			return false
	return true


# --- bridges ---


static func _site_circles(sites: Array[Dictionary], mpu: float) -> Array[Vector3]:
	var circles: Array[Vector3] = []
	for site in sites:
		var at: Vector2 = site["position"]
		circles.append(Vector3(at.x * mpu, at.y * mpu, float(site["span_m"]) * 0.5))
	return circles


static func _covered(p: Vector2, circles: Array[Vector3]) -> bool:
	for c in circles:
		if p.distance_to(Vector2(c.x, c.y)) < c.z:
			return true
	return false


## The parts of the densified run outside the `circles`: [{points, along, cut_start, cut_end}].
static func _outside(
	points: PackedVector2Array, along: PackedFloat32Array, circles: Array[Vector3]
) -> Array[Dictionary]:
	var pieces: Array[Dictionary] = []
	var cut_start := false
	var piece_points := PackedVector2Array()
	var piece_along := PackedFloat32Array()
	for k in points.size():
		if not _covered(points[k], circles):
			if piece_points.is_empty() and k > 0:
				var cut := _cut(points[k - 1], points[k], along[k - 1], along[k], circles, true)
				piece_points.append(cut[0])
				piece_along.append(cut[1])
				cut_start = true
			piece_points.append(points[k])
			piece_along.append(along[k])
		elif not piece_points.is_empty():
			var cut := _cut(points[k - 1], points[k], along[k - 1], along[k], circles, false)
			piece_points.append(cut[0])
			piece_along.append(cut[1])
			pieces.append(_piece(piece_points, piece_along, cut_start, true))
			piece_points = PackedVector2Array()
			piece_along = PackedFloat32Array()
			cut_start = false
	if not piece_points.is_empty():
		pieces.append(_piece(piece_points, piece_along, cut_start, false))
	return pieces


static func _piece(
	points: PackedVector2Array, along: PackedFloat32Array, cut_start: bool, cut_end: bool
) -> Dictionary:
	return {"points": points, "along": along, "cut_start": cut_start, "cut_end": cut_end}


## The point where the segment a -> b leaves (`entering` false: b is inside) or enters (a is
## inside) the circles, with its along value: [Vector2, float].
static func _cut(
	a: Vector2, b: Vector2, along_a: float, along_b: float, circles: Array[Vector3], entering: bool
) -> Array:
	var lo := 0.0  # outside end of the segment
	var hi := 1.0
	if entering:
		# a is inside, b outside: search from b backwards.
		for _step in 10:
			var mid := (lo + hi) * 0.5
			if _covered(b.lerp(a, mid), circles):
				hi = mid
			else:
				lo = mid
		var t := 1.0 - lo
		return [a.lerp(b, t), lerpf(along_a, along_b, t)]
	for _step in 10:
		var mid := (lo + hi) * 0.5
		if _covered(a.lerp(b, mid), circles):
			hi = mid
		else:
			lo = mid
	return [a.lerp(b, lo), lerpf(along_a, along_b, lo)]


# --- strips ---


static func _densify(poly: PackedVector2Array) -> Array:
	var points := PackedVector2Array()
	var along := PackedFloat32Array()
	var total := 0.0
	points.append(poly[0])
	along.append(0.0)
	for k in range(1, poly.size()):
		var a := poly[k - 1]
		var b := poly[k]
		var length := a.distance_to(b)
		var parts := maxi(1, ceili(length / MAX_STEP_M))
		for s in range(1, parts + 1):
			points.append(a.lerp(b, float(s) / parts))
			along.append(total + length * s / parts)
		total += length
	return [points, along]


static func _tangent(points: PackedVector2Array, k: int) -> Vector2:
	var a := (points[k] - points[k - 1]).normalized() if k > 0 else Vector2.ZERO
	var b := (points[k + 1] - points[k]).normalized() if k < points.size() - 1 else Vector2.ZERO
	var sum := a + b
	if sum.length_squared() > 1e-6:
		return sum.normalized()
	return b if b != Vector2.ZERO else (a if a != Vector2.ZERO else Vector2.RIGHT)


static func _append_run(
	out: _Mesh,
	roads: RoadGeometry,
	run: int,
	nodes: Dictionary,
	circles: Array[Vector3],
	mpu: float
) -> void:
	var poly := roads.run_polyline(run)
	var dense := _densify(poly)
	var pieces: Array[Dictionary] = []
	if roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE) and not circles.is_empty():
		pieces = _outside(dense[0], dense[1], circles)
	else:
		pieces.append(_piece(dense[0], dense[1], false, false))
	var loop := poly[0] == poly[poly.size() - 1]
	for piece in pieces:
		var points: PackedVector2Array = piece["points"]
		if points.size() < 2:
			continue
		var start_free: bool = not piece["cut_start"]
		var end_free: bool = not piece["cut_end"]
		_append_strip(
			out,
			roads,
			run,
			piece,
			mpu,
			_end_mode(nodes, run, false, poly[0], loop) if start_free else {},
			_end_mode(nodes, run, true, poly[poly.size() - 1], loop) if end_free else {}
		)


## {"tangent": joint tangent or ZERO, "cap": whether the end is a dead end}.
static func _end_mode(
	nodes: Dictionary, run: int, last: bool, at: Vector2, loop: bool
) -> Dictionary:
	return {
		"tangent": _joint_tangent(nodes, run, last, at),
		"cap": _is_dead_end(nodes, run, at, loop),
	}


static func _append_strip(
	out: _Mesh,
	roads: RoadGeometry,
	run: int,
	piece: Dictionary,
	mpu: float,
	start_mode: Dictionary,
	end_mode: Dictionary
) -> void:
	var style := roads.run_style(run)
	var class_style := styles().class_style(style)
	var half := roads.run_width_m(run, styles()) * 0.5
	var verge := verge_m(style)
	var rank_value := rank(roads.run_classes[run])
	var has_ruts := _has_ruts(style)
	var code := (
		(styles().surface(style) & 3)
		+ int(class_style.marking) * MARKING_BITS
		+ (RUTS_BIT if has_ruts else 0)
		+ RANK_BIT * rank_value
	)
	var points: PackedVector2Array = piece["points"]
	var along: PackedFloat32Array = piece["along"]
	var way_id := roads.run_way_ids[run]
	var offsets := [-(half + verge), -half, half, half + verge]
	var lift := lift_m(rank_value) / mpu
	var count := points.size()
	var base := out.points.size()
	var sections := 0
	# Dead-end caps: one extra section a verge beyond the end, fading to nothing.
	var first_cap: bool = not start_mode.is_empty() and start_mode["cap"]
	var last_cap: bool = not end_mode.is_empty() and end_mode["cap"]
	if first_cap:
		var t := _tangent(points, 0)
		_append_section(
			out,
			points[0] - t * verge,
			t,
			1.0,
			offsets,
			along[0] - verge,
			half,
			verge,
			code,
			0.0,
			0.0,
			lift,
			mpu
		)
		sections += 1
	for k in count:
		var t := _tangent(points, k)
		var miter := 1.0
		if k == 0 and not start_mode.is_empty() and start_mode["tangent"] != Vector2.ZERO:
			t = start_mode["tangent"]
		elif k == count - 1 and not end_mode.is_empty() and end_mode["tangent"] != Vector2.ZERO:
			t = end_mode["tangent"]
		elif k > 0 and k < count - 1:
			var n_in := (points[k] - points[k - 1]).normalized()
			var cos_half := t.dot(n_in)
			miter = 1.0 / maxf(cos_half, 1.0 / MITRE_MAX)
		var grass := (
			1.0
			if (
				has_ruts
				and (
					RoadStyles.grassy_hash(way_id, floori(along[k] / RoadStyles.GRASSY_STRETCH_M))
					< RoadStyles.GRASSY_CENTRE_SHARE
				)
			)
			else 0.0
		)
		_append_section(
			out, points[k], t, miter, offsets, along[k], half, verge, code, grass, 1.0, lift, mpu
		)
		sections += 1
	if last_cap:
		var t := _tangent(points, count - 1)
		_append_section(
			out,
			points[count - 1] + t * verge,
			t,
			1.0,
			offsets,
			along[count - 1] + verge,
			half,
			verge,
			code,
			0.0,
			0.0,
			lift,
			mpu
		)
		sections += 1
	for s in sections - 1:
		for lane in LANES:
			var a := base + 4 * s + lane
			var b := a + 1
			var c := a + 4
			var d := c + 1
			_triangle(out.points, out.indices, a, b, c)
			_triangle(out.points, out.indices, b, d, c)


## Wheel ruts: dirt tracks of the data, and any unpaved surface of a class that has ruts on dirt
## (most OSM tracks carry no surface tag or only `gravel`).
static func _has_ruts(style: int) -> bool:
	return (
		styles().class_style(style).ruts_on_dirt
		and styles().surface(style) != RoadStyles.SURFACE_ASPHALT
	)


static func _append_section(
	out: _Mesh,
	centre: Vector2,
	tangent: Vector2,
	miter: float,
	offsets: Array,
	along_m: float,
	half: float,
	verge: float,
	code: int,
	grass: float,
	end_fade: float,
	lift: float,
	mpu: float
) -> void:
	var normal := Vector2(-tangent.y, tangent.x)
	for off: float in offsets:
		out.points.append((centre + normal * off * miter) / mpu)
		out.uv.append(Vector2(along_m, off))
		var outward := normal if off > 0.0 else -normal
		out.dirs.append(outward)
		out.custom0.append_array(PackedFloat32Array([outward.x, outward.y, grass, end_fade]))
		out.custom1.append_array(PackedFloat32Array([half, verge, float(code), 0.0]))
		out.lift.append(lift)


## Triangle (a, b, c) wound clockwise seen from +Y (XZ, +Z south) whatever its order.
static func _triangle(
	points: PackedVector2Array, indices: PackedInt32Array, a: int, b: int, c: int
) -> void:
	if (points[b] - points[a]).cross(points[c] - points[a]) < 0.0:
		indices.append_array(PackedInt32Array([a, c, b]))
	else:
		indices.append_array(PackedInt32Array([a, b, c]))
