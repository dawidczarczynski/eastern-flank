class_name RoadRibbons
extends RefCounted
## Roads drawn from their real OSM polylines (TASK-202, presentation half), the road twin of the
## water geometry: `RoadGeometry` (HexGrid.roads(), metres in the grid frame) instead of the hex
## link ribbon. Active when the map has road runs; otherwise FeatureRibbonPlanner keeps the hex
## ribbon, byte for byte.
##
## The courses are the OSM polylines with their bends between junctions rounded (RoadCurves,
## `courses`), so the drawn ribbon and everything that reads its centrelines follow one smooth line.
## `plan` gives the centrelines for everything that reads road centrelines (scatter clearance,
## tree lines, forest masks, bridge sites) in FeatureRibbonPlanner's plan format, so those
## consumers need no change. `mesh` is the drawn ribbon: per run a strip of cross sections
## [-(h + verge), -h, +h, +(h + verge)] (h = half the carriageway width of the data, metres via
## MapScale) at most MAX_STEP_M apart so the drape follows the ground, mitred at bends. Per vertex:
## UV = (metres along the run, signed metres across), CUSTOM0 = (outward direction xz, grassy
## centre 0..1, end fade 1..0), CUSTOM1 = (h, verge, code, 0) with `code` = surface + 4 * marking
## + 16 * ruts + 32 * rank + 256 * edge lines (see assets/shaders/road.gdshader). Junctions come
## from the shared OSM nodes: strips are drawn lowest class first and the more important road is
## lifted a step higher (RANK_LIFT_M), so overlapping quads are never coplanar; two runs that
## meet end to end share their joint tangent; a dead end gets a cap of one verge width that fades
## out. A bridge run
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
## Solid line along each edge besides the class's own centre marking (RoadFurnitureRules).
const EDGE_LINES_BIT := 256
const LANES := 3
## Runs and junction patches per worker block of `mesh`.
const RUN_BLOCK := 256
const PATCH_BLOCK := 256


## The mesh arrays being built: members of an object are appended to in place (a Dictionary of
## packed arrays would copy each array on every write). Also the road ribbon chunks' (TASK-275b).
class MeshArrays:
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


## Which intervals of a strip a road ribbon chunk draws (TASK-275b, RoadRibbonChunks): `keep`
## = Callable(centres: PackedVector2Array of section centres, metres) -> PackedByteArray, 1 per
## interval between two sections that is drawn; only sections within `clip` (metres) and their
## neighbours are computed (every interval `keep` may keep lies inside it).
class Owner:
	extends RefCounted
	var keep := Callable()
	var clip := Rect2()

	func _init(keep_fn: Callable, clip_rect: Rect2) -> void:
		keep = keep_fn
		clip = clip_rect


static var _styles: RoadStyles
static var _furniture: RoadFurnitureRules
static var _active_grid := 0
static var _active_roads := -1
static var _active_value := false
static var _curves_grid := 0
static var _curves_roads := -1
static var _curves: Array[PackedVector2Array] = []


## Whether a road of `class_id` gets edge lines on top of its centre marking (the furniture rules).
static func _edge_lines(class_id: int, class_style: RoadClassStyle) -> bool:
	if class_style.marking == RoadClassStyle.Marking.EDGE_LINES:
		return false
	if _furniture == null:
		_furniture = RoadFurnitureRules.load_default()
	return _furniture != null and _furniture.has_edge_lines(class_id)


static func styles() -> RoadStyles:
	if _styles == null:
		_styles = RoadStyles.load_default()
	return _styles


## Whether `grid` is drawn from real road polylines: a map with road runs.
## Cached per grid and its roads_version (set_roads on the same grid, or a new grid, recompute).
static func active(grid: HexGrid) -> bool:
	if grid == null or not grid.may_have_roads():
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


## The run polylines with their bends rounded (RoadCurves, radius per class from the data),
## metres; cached per grid and its roads_version.
static func courses(grid: HexGrid) -> Array[PackedVector2Array]:
	var id := grid.get_instance_id()
	if _curves_grid == id and _curves_roads == grid.roads_version():
		return _curves
	var roads := grid.roads()
	var radii := PackedFloat32Array()
	for i in roads.run_count():
		radii.append(styles().curve_radius_m(roads.run_style(i)))
	_curves = RoadCurves.smooth_runs(roads, radii)
	_curves_grid = id
	_curves_roads = grid.roads_version()
	return _curves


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
	var course := courses(grid)
	for i in roads.run_count():
		if roads.run_has_flag(i, RoadGeometry.FLAG_TUNNEL) or roads.run_sizes[i] < 2:
			continue
		var poly := course[i]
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
## `threads` (TASK-266): the strips and patches are built in blocks on the WorkerThreadPool and
## joined in order – the same arrays as without.
static func mesh(
	grid: HexGrid, bridge_sites: Array[Dictionary] = [], threads := false
) -> Dictionary:
	var roads := grid.roads()
	var mpu := MapScale.metres_per_unit
	var order := drawn_runs(roads)
	var nodes := end_nodes(roads, order)
	var sites := site_circles(bridge_sites, mpu)
	var course := courses(grid)
	var joins := junctions(grid, threads)
	var patches: Array = joins["patches"]
	load_rules()
	var run_blocks := ceili(order.size() / float(RUN_BLOCK))
	var patch_blocks := ceili(patches.size() / float(PATCH_BLOCK))
	var build_block := func(b: int) -> MeshArrays:
		var part := MeshArrays.new()
		if b < run_blocks:
			for k in range(b * RUN_BLOCK, mini(order.size(), (b + 1) * RUN_BLOCK)):
				var i := order[k]
				append_run(part, roads, i, course[i], nodes, sites, joins, mpu)
		else:
			var p := b - run_blocks
			for k in range(p * PATCH_BLOCK, mini(patches.size(), (p + 1) * PATCH_BLOCK)):
				append_patch(part, patches[k], mpu)
		return part
	var parts := WorkerBlocks.run(run_blocks + patch_blocks, build_block, threads, "Road ribbon")
	return _joined(parts, threads).to_dictionary()


## The drawn runs of `roads` (two points or more, no tunnel) in drawing order: lowest rank first,
## then by run index.
static func drawn_runs(roads: RoadGeometry) -> Array[int]:
	# One native sort of (rank, run) keys instead of a GDScript comparator over every run.
	var keys := PackedInt64Array()
	for i in roads.run_count():
		if roads.run_sizes[i] >= 2 and not roads.run_has_flag(i, RoadGeometry.FLAG_TUNNEL):
			keys.append((rank(roads.run_classes[i]) << 32) | i)
	keys.sort()
	var order: Array[int] = []
	for key in keys:
		order.append(key & 0xFFFFFFFF)
	return order


## Loads the lazily loaded style and furniture rules (main thread, before workers read them).
static func load_rules() -> void:
	styles()
	if _furniture == null:
		_furniture = RoadFurnitureRules.load_default()


## The block meshes `parts` as one, in order (their indices moved past the vertices before them).
static func _joined(parts: Array, threads: bool) -> MeshArrays:
	var bases := PackedInt32Array()
	var base := 0
	for part: MeshArrays in parts:
		bases.append(base)
		base += part.points.size()
	var shift := func(b: int) -> bool:
		var part: MeshArrays = parts[b]
		var by := bases[b]
		if by != 0:
			var indices := part.indices
			for k in indices.size():
				indices[k] += by
			part.indices = indices
		return true
	WorkerBlocks.run(parts.size(), shift, threads, "Road ribbon indices")
	var out := MeshArrays.new()
	for part: MeshArrays in parts:
		out.points.append_array(part.points)
		out.indices.append_array(part.indices)
		out.uv.append_array(part.uv)
		out.dirs.append_array(part.dirs)
		out.custom0.append_array(part.custom0)
		out.custom1.append_array(part.custom1)
		out.lift.append_array(part.lift)
	return out


## RoadJunctions of the courses (cuts, through-road tangents, patches), metres; `threads`: built
## on the WorkerThreadPool (the same result).
static func junctions(grid: HexGrid, threads := false) -> Dictionary:
	return RoadJunctions.build(courses(grid), junction_info(grid), threads)


## The per-run arrays RoadJunctions reads ("half", "verge", "rank", "corner", "surface", "skip").
static func junction_info(grid: HexGrid) -> Dictionary:
	var roads := grid.roads()
	var half := PackedFloat32Array()
	var verge := PackedFloat32Array()
	var ranks := PackedInt32Array()
	var corner := PackedFloat32Array()
	var surface := PackedInt32Array()
	var skip := PackedByteArray()
	for i in roads.run_count():
		var style := roads.run_style(i)
		half.append(roads.run_width_m(i, styles()) * 0.5)
		verge.append(verge_m(style))
		ranks.append(rank(roads.run_classes[i]))
		corner.append(styles().corner_radius_m(style))
		surface.append(styles().surface(style) & 3)
		skip.append(1 if roads.run_has_flag(i, RoadGeometry.FLAG_TUNNEL) else 0)
	return {
		"half": half,
		"verge": verge,
		"rank": ranks,
		"corner": corner,
		"surface": surface,
		"skip": skip
	}


# --- junction nodes ---


static func _key(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x * NODE_KEY_SCALE), roundi(p.y * NODE_KEY_SCALE))


## {"touch": node key -> run ids touching it with any vertex, "ends": node key -> [{run, last,
## out}] of the run ends there (out = unit direction pointing out of the run)} of the runs `order`.
static func end_nodes(roads: RoadGeometry, order: Array[int]) -> Dictionary:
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


## The bridge sites as circles (x, z, radius; metres): bridge runs are cut inside them.
static func site_circles(sites: Array[Dictionary], mpu: float) -> Array[Vector3]:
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


## Appends the strip of run `run` to `out`. `owner` (TASK-275b, a road ribbon chunk): only the
## intervals it keeps and their sections are appended (null: all of them, the whole-cut mesh).
static func append_run(
	out: MeshArrays,
	roads: RoadGeometry,
	run: int,
	course: PackedVector2Array,
	nodes: Dictionary,
	circles: Array[Vector3],
	joins: Dictionary,
	mpu: float,
	owner: Owner = null
) -> void:
	var poly := roads.run_polyline(run)
	var dense := _densify(course)
	var spans: Array = (joins["cuts"] as Dictionary).get(run, [])
	var pieces := _keep(dense[0], dense[1], spans)
	if roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE) and not circles.is_empty():
		var bridged: Array[Dictionary] = []
		for piece in pieces:
			for sub in _outside(piece["points"], piece["along"], circles):
				sub["cut_start"] = sub["cut_start"] or piece["cut_start"]
				sub["cut_end"] = sub["cut_end"] or piece["cut_end"]
				bridged.append(sub)
		pieces = bridged
	var loop := poly[0] == poly[poly.size() - 1]
	var tangents: Dictionary = joins["tangents"]
	for piece in pieces:
		var points: PackedVector2Array = piece["points"]
		if points.size() < 2:
			continue
		var start_mode := {}
		var end_mode := {}
		if not piece["cut_start"]:
			start_mode = _end_mode(nodes, run, false, poly[0], loop)
			if tangents.has(Vector2i(run, 0)):
				start_mode["tangent"] = tangents[Vector2i(run, 0)]
		if not piece["cut_end"]:
			end_mode = _end_mode(nodes, run, true, poly[poly.size() - 1], loop)
			var last := Vector2i(run, course.size() - 1)
			if tangents.has(last):
				end_mode["tangent"] = tangents[last]
		_append_strip(out, roads, run, piece, mpu, start_mode, end_mode, owner)


## The parts of the densified run outside the along `spans` (Vector2(from, to), metres; junction
## cuts): [{points, along, cut_start, cut_end}], cut ends at the exact span ends.
static func _keep(
	points: PackedVector2Array, along: PackedFloat32Array, spans: Array
) -> Array[Dictionary]:
	if spans.is_empty():
		return [_piece(points, along, false, false)]
	var pieces: Array[Dictionary] = []
	var piece_points := PackedVector2Array()
	var piece_along := PackedFloat32Array()
	var cut_start := false
	for k in points.size():
		var inside := _in_spans(along[k], spans)
		if not inside:
			if piece_points.is_empty() and k > 0:
				var at := _span_edge(along[k - 1], along[k], spans)
				var t := inverse_lerp(along[k - 1], along[k], at)
				piece_points.append(points[k - 1].lerp(points[k], t))
				piece_along.append(at)
				cut_start = true
			piece_points.append(points[k])
			piece_along.append(along[k])
		elif not piece_points.is_empty():
			var at := _span_edge(along[k - 1], along[k], spans)
			var t := inverse_lerp(along[k - 1], along[k], at)
			piece_points.append(points[k - 1].lerp(points[k], t))
			piece_along.append(at)
			pieces.append(_piece(piece_points, piece_along, cut_start, true))
			piece_points = PackedVector2Array()
			piece_along = PackedFloat32Array()
			cut_start = false
	if not piece_points.is_empty():
		pieces.append(_piece(piece_points, piece_along, cut_start, false))
	return pieces


static func _in_spans(at: float, spans: Array) -> bool:
	for span: Vector2 in spans:
		if at >= span.x - 1e-4 and at <= span.y + 1e-4:
			return true
	return false


## The span end between along values `a` and `b` (one inside a span, one outside).
static func _span_edge(a: float, b: float, spans: Array) -> float:
	var lo := minf(a, b)
	var hi := maxf(a, b)
	for span: Vector2 in spans:
		if span.x >= lo and span.x <= hi:
			return span.x
		if span.y >= lo and span.y <= hi:
			return span.y
	return (a + b) * 0.5


## {"tangent": joint tangent or ZERO, "cap": whether the end is a dead end}.
static func _end_mode(
	nodes: Dictionary, run: int, last: bool, at: Vector2, loop: bool
) -> Dictionary:
	return {
		"tangent": _joint_tangent(nodes, run, last, at),
		"cap": _is_dead_end(nodes, run, at, loop),
	}


static func _append_strip(
	out: MeshArrays,
	roads: RoadGeometry,
	run: int,
	piece: Dictionary,
	mpu: float,
	start_mode: Dictionary,
	end_mode: Dictionary,
	owner: Owner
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
		+ (EDGE_LINES_BIT if _edge_lines(roads.run_classes[run], class_style) else 0)
	)
	var points: PackedVector2Array = piece["points"]
	var along: PackedFloat32Array = piece["along"]
	var way_id := roads.run_way_ids[run]
	var offsets := [-(half + verge), -half, half, half + verge]
	var lift := lift_m(rank_value) / mpu
	var count := points.size()
	# The points whose sections are computed: all, or those within the owner's clip and their
	# neighbours (a section needs only its neighbour points).
	var lo := 0
	var hi := count - 1
	if owner != null:
		lo = count
		hi = -1
		for k in count:
			if owner.clip.has_point(points[k]):
				lo = mini(lo, k)
				hi = k
		if hi < 0:
			return
		lo = maxi(lo - 1, 0)
		hi = mini(hi + 1, count - 1)
	# The cross sections first (centre, tangent, mitre, along, grassy centre, end fade), then the
	# drawn ones (all, or those of the intervals `owner` keeps) and their quads.
	var centres := PackedVector2Array()
	var tangents := PackedVector2Array()
	var miters := PackedFloat64Array()
	var alongs := PackedFloat64Array()
	var grasses := PackedFloat64Array()
	var fades := PackedFloat64Array()
	# Dead-end caps: one extra section a verge beyond the end, fading to nothing.
	var first_cap: bool = lo == 0 and not start_mode.is_empty() and start_mode["cap"]
	var last_cap: bool = hi == count - 1 and not end_mode.is_empty() and end_mode["cap"]
	if first_cap:
		var t := _tangent(points, 0)
		centres.append(points[0] - t * verge)
		tangents.append(t)
		miters.append(1.0)
		alongs.append(along[0] - verge)
		grasses.append(0.0)
		fades.append(0.0)
	for k in range(lo, hi + 1):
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
		centres.append(points[k])
		tangents.append(t)
		miters.append(miter)
		alongs.append(along[k])
		grasses.append(grass)
		fades.append(1.0)
	if last_cap:
		var t := _tangent(points, count - 1)
		centres.append(points[count - 1] + t * verge)
		tangents.append(t)
		miters.append(1.0)
		alongs.append(along[count - 1] + verge)
		grasses.append(0.0)
		fades.append(0.0)
	var sections := centres.size()
	var keep := PackedByteArray()
	if owner != null:
		keep = owner.keep.call(centres)
	var bases := PackedInt32Array()
	bases.resize(sections)
	for s in sections:
		bases[s] = -1
		if (
			not keep.is_empty()
			and not (s > 0 and keep[s - 1] == 1)
			and not (s < sections - 1 and keep[s] == 1)
		):
			continue
		bases[s] = out.points.size()
		_append_section(
			out,
			centres[s],
			tangents[s],
			miters[s],
			offsets,
			alongs[s],
			half,
			verge,
			code,
			grasses[s],
			fades[s],
			lift,
			mpu
		)
	for s in sections - 1:
		if not keep.is_empty() and keep[s] == 0:
			continue
		for lane in LANES:
			var a := bases[s] + lane
			var b := a + 1
			var c := bases[s + 1] + lane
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
	out: MeshArrays,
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
	# Packed arrays are references: appending to these locals appends to `out`'s (and skips the
	# member lookups and temporary arrays, TASK-266).
	var points := out.points
	var uv := out.uv
	var dirs := out.dirs
	var custom0 := out.custom0
	var custom1 := out.custom1
	var lifts := out.lift
	for off: float in offsets:
		points.append((centre + normal * off * miter) / mpu)
		uv.append(Vector2(along_m, off))
		var outward := normal if off > 0.0 else -normal
		dirs.append(outward)
		custom0.append(outward.x)
		custom0.append(outward.y)
		custom0.append(grass)
		custom0.append(end_fade)
		custom1.append(half)
		custom1.append(verge)
		custom1.append(float(code))
		custom1.append(0.0)
		lifts.append(lift)


## Triangle (a, b, c) wound clockwise seen from +Y (XZ, +Z south) whatever its order.
static func _triangle(
	points: PackedVector2Array, indices: PackedInt32Array, a: int, b: int, c: int
) -> void:
	indices.append(a)
	if (points[b] - points[a]).cross(points[c] - points[a]) < 0.0:
		indices.append(c)
		indices.append(b)
	else:
		indices.append(b)
		indices.append(c)


# --- junction patches (RoadJunctions) ---


## One junction patch: a fan of triangles from its centre over its boundary, then a verge band
## along each outer chain. CUSTOM1.w = 1 marks junction surface (no wheel paths in the shader).
## The fan shares its vertices (TASK-266): the centre once, each boundary point once, plus a
## second vertex where an edge meets an arm's cut (`trim`: across -half .. +half on that edge).
static func append_patch(out: MeshArrays, patch: Dictionary, mpu: float) -> void:
	var surface: int = patch["surface"]
	var rank_value: int = patch["rank"]
	var code := float(surface + RANK_BIT * rank_value)
	var lift := lift_m(rank_value) / mpu
	var centre: Vector2 = patch["centre"]
	var pts: PackedVector2Array = patch["points"]
	var across: PackedFloat32Array = patch["across"]
	var halves: PackedFloat32Array = patch["half"]
	var trim: PackedByteArray = patch["trim"]
	var count := pts.size()
	var centre_half := halves[0] if count > 0 else 1.0
	var chains: Array = patch["chains"]
	var verge := 1.0
	if not chains.is_empty():
		verge = (chains[0]["verge"] as PackedFloat32Array)[0]
	if count > 0:
		var base := out.points.size()
		_patch_vertex(out, centre, 0.0, centre_half, verge, code, lift, mpu)
		for k in count:
			_patch_vertex(out, pts[k], across[k], halves[k], verge, code, lift, mpu)
		for k in count:
			var a := base + 1 + k
			if trim[k] == 1:
				a = out.points.size()
				_patch_vertex(out, pts[k], -across[k], halves[k], verge, code, lift, mpu)
			_triangle(out.points, out.indices, base, a, base + 1 + (k + 1) % count)
	for chain: Dictionary in chains:
		_append_band(out, chain, code, lift, mpu)


static func _patch_vertex(
	out: MeshArrays,
	p: Vector2,
	across: float,
	half: float,
	verge: float,
	code: float,
	lift: float,
	mpu: float
) -> void:
	out.points.append(p / mpu)
	out.uv.append(Vector2(0.0, across))
	out.dirs.append(Vector2.ZERO)
	var custom0 := out.custom0
	custom0.append(0.0)
	custom0.append(0.0)
	custom0.append(0.0)
	custom0.append(1.0)
	var custom1 := out.custom1
	custom1.append(half)
	custom1.append(verge)
	custom1.append(code)
	custom1.append(1.0)
	out.lift.append(lift)


## The verge band of a patch's outer chain: inner edge on the chain (across = half), outer edge a
## verge further out (to the right of the chain's direction, away from the patch).
static func _append_band(
	out: MeshArrays, chain: Dictionary, code: float, lift: float, mpu: float
) -> void:
	var pts: PackedVector2Array = chain["points"]
	var halves: PackedFloat32Array = chain["half"]
	var verges: PackedFloat32Array = chain["verge"]
	var count := pts.size()
	if count < 2:
		return
	var base := out.points.size()
	for k in count:
		var t := _tangent(pts, k)
		var outward := Vector2(t.y, -t.x)
		var miter := 1.0
		if k > 0 and k < count - 1:
			var n_in := (pts[k] - pts[k - 1]).normalized()
			miter = 1.0 / maxf(t.dot(n_in), 1.0 / MITRE_MAX)
		var h := halves[k]
		var v := verges[k]
		for side in 2:
			var p := pts[k] + outward * v * miter * side
			out.points.append(p / mpu)
			out.uv.append(Vector2(0.0, h + v * side))
			out.dirs.append(outward)
			var custom0 := out.custom0
			custom0.append(outward.x)
			custom0.append(outward.y)
			custom0.append(0.0)
			custom0.append(1.0)
			var custom1 := out.custom1
			custom1.append(h)
			custom1.append(v)
			custom1.append(code)
			custom1.append(1.0)
			out.lift.append(lift)
	for s in count - 1:
		var a := base + 2 * s
		_triangle(out.points, out.indices, a, a + 1, a + 2)
		_triangle(out.points, out.indices, a + 1, a + 3, a + 2)
