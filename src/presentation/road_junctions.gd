class_name RoadJunctions
extends RefCounted
## Junction rules of the real roads (TASK-202 follow-up): how the ribbons of the roads that meet at
## a shared OSM node are joined, instead of overlapping strips with their verges and markings
## painted across each other. Pure geometry in metres on the RoadCurves courses; RoadRibbons
## draws what it returns. Deterministic, no randomness.
##
## Rules:
## 1. A junction is a node with three or more arms (a run end is one arm, a run passing through
##    is two). Two run ends alone are a joint, rounded by RoadCurves. Tunnel runs have no arms.
## 2. Through road: the two arms of the highest rank that run on (at least THROUGH_MIN_DEG apart),
##    if no second such pair disjoint from them exists. It is drawn on unbroken, markings and all;
##    every other arm is a minor arm. Two runs that end there as the through road meet on their
##    shared mitre (`tangents`).
## 3. A minor arm stops where its kerb returns end, at the least where it has left the through
##    road's carriageway (`cuts`): the corner between two neighbouring arms is an arc
##    tangent to both edges with the lower class's `corner_radius_m`
##    (data/visuals/road_styles.tres), shrunk where the arm is too short for it. The mouth between
##    the minor arms of one side and the through road's carriageway edge is one patch of the
##    best minor arm's surface, lifted above the through road so it covers that road's verge there
##    and reaches MOUTH_INSET_M into its carriageway (no seam at the edge).
## 4. No through road (a crossing of equals, a fork): every arm stops at its kerb returns and the
##    middle is one patch of the best arm's surface, above all of them.
## 5. Patches carry no markings, ruts or wheel paths; their verge runs only along the outer edges
##    (kerb returns and the arm edges up to the cut), going over from one arm's verge width to
##    the next; never along an edge that meets a carriageway.
## 6. Slip roads: two arms less than TAPER_MAX_DEG apart meet in a straight taper to the gore nose
##    (where their edges part), no kerb return; the minor arm starts there.
## 7. Arms leaving the node along the same line (a way drawn twice over itself) are one arm.
## Grade-separated crossings share no OSM node (the upper way is `bridge` with a higher `layer`), so
## they are never a junction here.

## Below this angle (degrees) between two arms their corner is a taper to the gore nose (a slip
## road merging), not a kerb return.
const TAPER_MAX_DEG := 25.0
## Arms closer than this (degrees) leave the node along the same line: one arm (rule 7).
const SAME_ARM_DEG := 2.0
## Smallest angle between the two arms of a through road, degrees.
const THROUGH_MIN_DEG := 135.0
## How far a mouth patch reaches into the through road's carriageway, metres.
const MOUTH_INSET_M := 0.3
## Longest cut of an arm, metres, and the share of the arm's length (to its end or the next
## junction) a cut may take.
const MAX_CUT_M := 40.0
const ROOM_SHARE := 0.45
## Share of the arm's length a cut may take when the arm runs to a free run end.
const FREE_END_SHARE := 0.9
## Shortest cut of a minor arm, metres.
const MIN_CUT_M := 0.5
## Junction nodes per worker block of `build`.
const NODE_BLOCK := 512
## How far (metres) around a node `build_near` must count arms for that node's junction to be the
## whole-cut one: a junction farther along an arm than MAX_CUT_M / ROOM_SHARE leaves the cut at
## MAX_CUT_M (plus a margin for the node key rounding).
const COUNT_REACH_M := MAX_CUT_M / ROOM_SHARE + 4.0
## The vertices of one node key lie within 0.5 / RoadCurves.NODE_KEY_SCALE (per axis) of the key's
## point; a node this far (metres) inside `build_near`'s node rectangle has all of them inside.
const MEMO_INSET_M := 1.0 / RoadCurves.NODE_KEY_SCALE


## `courses`: RoadCurves courses (metres), `info`: per run arrays "half" (carriageway half width m;
## with "widths", the RoadDrawnWidths, as wide as the arm is drawn at the node),
## "verge" (m), "rank", "corner" (corner radius m), "surface" (surface id), "skip" (1 = no arms).
## Returns {"cuts": run -> Array[Vector2] of (from, to) metres along the course to leave out,
## "tangents": Vector2i(run, vertex) -> travel tangent at that run end, "patches": [patch]} with
## patch = {"centre": Vector2, "points": boundary (counter-clockwise from above in x / y maths
## order), "across": PackedFloat32Array (0 = carriageway inside, else the half width there),
## "half": PackedFloat32Array, "trim": PackedByteArray (1 = the edge from this point to the next
## meets an arm's cut: across -half .. +half), "chains": [{"points", "half", "verge"}] outer
## edges with a verge, "surface": int, "rank": int (lift rank of the patch), "node": Vector2 (the
## junction's node, metres)}.
## `threads` (TASK-266): the junctions are built in blocks on the WorkerThreadPool.
static func build(
	courses: Array[PackedVector2Array], info: Dictionary, threads := false
) -> Dictionary:
	var skip: PackedByteArray = info["skip"]
	var counts := {}
	for run in courses.size():
		var course := courses[run]
		if skip[run] != 0 or course.size() < 2:
			continue
		for k in course.size():
			var key := RoadCurves.key(course[k])
			var arms := 1 if k == 0 or k == course.size() - 1 else 2
			counts[key] = int(counts.get(key, 0)) + arms
	var nodes := {}
	for run in courses.size():
		var course := courses[run]
		if skip[run] != 0 or course.size() < 2:
			continue
		_collect_arms(course, run, counts, nodes)
	return _built(nodes, info, threads)


## `build` for the junctions whose node lies in `node_rect` only (TASK-275b: one road ribbon chunk),
## from the runs `runs` (ascending; every run with a course vertex in `count_rect` must be one of
## them). Arms are counted only at vertices in `count_rect`: a node's cuts depend on the junctions
## along its arms up to MAX_CUT_M / ROOM_SHARE metres away (a farther one leaves the cut at
## MAX_CUT_M), so with `count_rect` = `node_rect` grown by COUNT_REACH_M every junction of
## `node_rect` is the whole-cut one (its cuts, tangents and patches, in the same order).
## `memo` (TASK-275i): the junctions built before (by any chunk, any thread) are taken from it and
## the new ones stored – each is the whole-cut junction, so the result is the same with or without.
static func build_near(
	courses: Array[PackedVector2Array],
	info: Dictionary,
	runs: PackedInt32Array,
	count_rect: Rect2,
	node_rect: Rect2,
	memo: Memo = null
) -> Dictionary:
	var skip: PackedByteArray = info["skip"]
	var counts := {}
	for run in runs:
		var course := courses[run]
		if skip[run] != 0 or course.size() < 2:
			continue
		var last := course.size() - 1
		for k in course.size():
			var p := course[k]
			if not count_rect.has_point(p):
				continue
			var key := RoadCurves.key(p)
			counts[key] = int(counts.get(key, 0)) + (1 if k == 0 or k == last else 2)
	var nodes := {}
	for run in runs:
		var course := courses[run]
		if skip[run] != 0 or course.size() < 2:
			continue
		_collect_arms(course, run, counts, nodes, node_rect)
	if memo != null:
		return _remembered(nodes, info, memo, node_rect)
	return _built(nodes, info, false)


## `_built` without threads, each junction taken from `memo` or built and stored there: the same
## cuts (per run in node order), tangents and patches (node order). Only a node whose key lies
## MEMO_INSET_M inside `node_rect` is looked up or stored: every vertex of its key is then in
## the rectangle, so it has all its arms (a node on the rectangle's edge may have only the arms of
## the vertices inside: built as before, never shared).
static func _remembered(
	nodes: Dictionary, info: Dictionary, memo: Memo, node_rect: Rect2
) -> Dictionary:
	var keys := nodes.keys()
	keys.sort()
	var inner := node_rect.grow(-MEMO_INSET_M)
	var cuts := {}
	var tangents := {}
	var patches: Array[Dictionary] = []
	for key: Vector2i in keys:
		var shared := inner.has_point(Vector2(key) / RoadCurves.NODE_KEY_SCALE)
		var built: Array = memo.lookup(key) if shared else []
		if built.is_empty():
			var node_cuts := {}
			var node_tangents := {}
			var node_patches: Array[Dictionary] = []
			_junction(nodes[key], info, node_cuts, node_tangents, node_patches)
			built = [node_cuts, node_tangents, node_patches]
			if shared:
				memo.store(key, built)
		var node_cuts: Dictionary = built[0]
		for run: int in node_cuts:
			(cuts.get_or_add(run, []) as Array).append_array(node_cuts[run])
		tangents.merge(built[1])
		patches.append_array(built[2])
	return {"cuts": cuts, "tangents": tangents, "patches": patches}


## The junctions built so far, by node key (TASK-275i: the road ribbon chunks build the junctions
## within a margin of their cell, so neighbouring chunks and parts share most of them). Thread-safe;
## the entries are read only. Two generations of up to GENERATION nodes: a lookup in the older
## one moves the node to the newer one, and a full newer generation replaces the older one, so
## the memory stays bounded while the ring is planned outwards. What is kept changes only the
## time, never a result.
class Memo:
	extends RefCounted
	const GENERATION := 8192
	## Lookups and hits (statistics, tests).
	var lookups := 0
	var hits := 0
	var _mutex := Mutex.new()
	var _new := {}
	var _old := {}

	## [cuts, tangents, patches] of the node `key` as `_junction` writes them, or [] when not kept.
	func lookup(key: Vector2i) -> Array:
		_mutex.lock()
		lookups += 1
		var found: Array = _new.get(key, [])
		if found.is_empty():
			found = _old.get(key, [])
			if not found.is_empty():
				_put(key, found)
		if not found.is_empty():
			hits += 1
		_mutex.unlock()
		return found

	func store(key: Vector2i, built: Array) -> void:
		_mutex.lock()
		_put(key, built)
		_mutex.unlock()

	func _put(key: Vector2i, built: Array) -> void:
		if _new.size() >= GENERATION:
			_old = _new
			_new = {}
		_new[key] = built


## The junctions of `nodes` (key -> arms) in key order (`threads`: in blocks on the pool).
static func _built(nodes: Dictionary, info: Dictionary, threads: bool) -> Dictionary:
	var keys := nodes.keys()
	keys.sort()
	# TASK-266: the junctions in blocks on the WorkerThreadPool (a junction writes only its own
	# arms' cuts, tangents and patches), joined in node order: the same result as one pass.
	var parts := WorkerBlocks.run(
		ceili(keys.size() / float(NODE_BLOCK)),
		func(b: int) -> Array:
			var cuts := {}
			var tangents := {}
			var patches: Array[Dictionary] = []
			for k in range(b * NODE_BLOCK, mini(keys.size(), (b + 1) * NODE_BLOCK)):
				_junction(nodes[keys[k]], info, cuts, tangents, patches)
			return [cuts, tangents, patches],
		threads,
		"Road junctions"
	)
	var cuts := {}
	var tangents := {}
	var patches: Array[Dictionary] = []
	for part: Array in parts:
		var part_cuts: Dictionary = part[0]
		for run: int in part_cuts:
			(cuts.get_or_add(run, []) as Array).append_array(part_cuts[run])
		tangents.merge(part[1])
		patches.append_array(part[2])
	return {"cuts": cuts, "tangents": tangents, "patches": patches}


# --- arms ---


## The arms of `run` at its marked nodes (`within`: only at nodes in that rectangle, metres).
static func _collect_arms(
	course: PackedVector2Array, run: int, counts: Dictionary, nodes: Dictionary, within := Rect2()
) -> void:
	var marks := PackedInt32Array()
	var wanted := not within.has_area()
	for k in course.size():
		if int(counts.get(RoadCurves.key(course[k]), 0)) >= 3:
			marks.append(k)
			wanted = wanted or within.has_point(course[k])
	if not wanted:
		return
	var along := PackedFloat32Array([0.0])
	for k in range(1, course.size()):
		along.append(along[k - 1] + course[k - 1].distance_to(course[k]))
	var last := course.size() - 1
	for m in marks.size():
		var k := marks[m]
		if within.has_area() and not within.has_point(course[k]):
			continue
		var node: Array = nodes.get_or_add(RoadCurves.key(course[k]), [])
		if k < last:
			var stop := marks[m + 1] if m + 1 < marks.size() else last
			var share := ROOM_SHARE if m + 1 < marks.size() else FREE_END_SHARE
			var room := (along[stop] - along[k]) * share
			node.append(
				_arm(course, run, k, 1, along[k], minf(room, MAX_CUT_M), along[stop] - along[k])
			)
		if k > 0:
			var stop := marks[m - 1] if m > 0 else 0
			var share := ROOM_SHARE if m > 0 else FREE_END_SHARE
			var room := (along[k] - along[stop]) * share
			node.append(
				_arm(course, run, k, -1, along[k], minf(room, MAX_CUT_M), along[k] - along[stop])
			)


## `room`: the longest cut that leaves the arm its share, `reach`: metres to its next junction.
static func _arm(
	course: PackedVector2Array, run: int, k: int, step: int, along: float, room: float, reach: float
) -> Dictionary:
	var at := course[k]
	var j := k + step
	while j + step >= 0 and j + step < course.size() and course[j].distance_to(at) < 0.05:
		j += step
	var u := (course[j] - at).normalized()
	if u == Vector2.ZERO:
		u = Vector2.RIGHT
	return {
		"run": run,
		"k": k,
		"step": step,
		"at": at,
		"u": u,
		"along": along,
		"room": maxf(room, 0.0),
		"reach": minf(reach, MAX_CUT_M),
		"angle": atan2(u.y, u.x),
	}


# --- one junction ---


static func _junction(
	arms: Array, info: Dictionary, cuts: Dictionary, tangents: Dictionary, patches: Array
) -> void:
	if arms.size() < 3:
		return
	var paving: TownPaving = info.get("paving")
	if paving != null:
		# TASK-274b: foot ways that are not drawn have no arm; a road that only met one runs on.
		arms = arms.filter(
			func(arm: Dictionary) -> bool:
				return not paving.dropped(arm["run"], arm["along"], arm["step"])
		)
		if arms.size() == 2:
			_through_tangents(arms[0], arms[1], tangents)
	arms = _distinct_arms(arms, info["rank"])
	if arms.size() < 3:
		return
	var half: PackedFloat32Array = info["half"]
	var verge: PackedFloat32Array = info["verge"]
	var ranks: PackedInt32Array = info["rank"]
	var corner: PackedFloat32Array = info["corner"]
	var surface: PackedInt32Array = info["surface"]
	arms.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			if not is_equal_approx(a["angle"], b["angle"]):
				return a["angle"] < b["angle"]
			return a["run"] < b["run"] or (a["run"] == b["run"] and a["step"] < b["step"])
	)
	var widths: RoadDrawnWidths = info.get("widths")
	for arm: Dictionary in arms:
		var run: int = arm["run"]
		arm["h"] = widths.half_at(run, arm["along"]) if widths != null else half[run]
		if widths != null and widths.is_tapered(run):
			arm["widths"] = widths
		arm["v"] = verge[run]
		arm["rank"] = ranks[run]
		arm["r"] = corner[run]
		arm["surface"] = surface[run]
		arm["through"] = false
		if paving != null:
			_pave_arm(arm, paving)
	var through := _through_pair(arms)
	var centre: Vector2 = arms[0]["at"]
	if through.is_empty():
		var top := 0
		for arm: Dictionary in arms:
			top = maxi(top, arm["rank"])
		patches.append(_pad(arms, centre, top, cuts).to_dictionary(centre))
		return
	var a: Dictionary = arms[through[0]]
	var b: Dictionary = arms[through[1]]
	a["through"] = true
	b["through"] = true
	_through_tangents(a, b, tangents)
	var count := arms.size()
	# The two sides: from a counter-clockwise to b, and from b to a.
	for side in 2:
		var first: int = through[side]
		var last: int = through[1 - side]
		var minors: Array = []
		var i := (first + 1) % count
		while i != last:
			minors.append(arms[i])
			i = (i + 1) % count
		if not minors.is_empty():
			patches.append(
				_mouth(arms[first], minors, arms[last], centre, cuts).to_dictionary(centre)
			)


## TASK-274b: what TownPaving draws along `arm` at the node: "look", its "ext" there and the half
## width; none of them where the arm is drawn as in the open country.
static func _pave_arm(arm: Dictionary, paving: TownPaving) -> void:
	arm["paving"] = paving
	var look := paving.look(arm["run"])
	if look == null:
		return
	var interval := look.interval_at(float(arm["along"]) + 0.05 * arm["step"], arm["step"])
	if look.ext[interval] & TownPavingLook.CLEAN == 0:
		return
	arm["look"] = look
	arm["ext"] = look.ext[interval]
	arm["h"] = look.half_at(interval, arm["along"])
	if look.ext[interval] & TownPavingMesh.PAINT_BITS != 0:
		arm.erase("widths")


## Rule 7: arms that leave the node along the same line (within SAME_ARM_DEG; a way drawn twice
## over itself, overlapping ways) are one arm, the highest rank (then lowest run) kept.
static func _distinct_arms(arms: Array, ranks: PackedInt32Array) -> Array:
	var ordered := arms.duplicate()
	ordered.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var ra := ranks[a["run"]]
			var rb := ranks[b["run"]]
			if ra != rb:
				return ra > rb
			return a["run"] < b["run"] or (a["run"] == b["run"] and a["k"] < b["k"])
	)
	var limit := cos(deg_to_rad(SAME_ARM_DEG))
	var kept: Array = []
	for arm: Dictionary in ordered:
		var same := false
		for other: Dictionary in kept:
			if (arm["u"] as Vector2).dot(other["u"]) >= limit:
				same = true
				break
		if not same:
			kept.append(arm)
	return kept


## Indices of the through road's two arms in `arms`, or [] (rule 2).
static func _through_pair(arms: Array) -> Array:
	var top := 0
	for arm: Dictionary in arms:
		top = maxi(top, arm["rank"])
	var limit := cos(deg_to_rad(THROUGH_MIN_DEG))
	var pairs: Array[Vector2i] = []
	for i in arms.size():
		for j in range(i + 1, arms.size()):
			if arms[i]["rank"] != top or arms[j]["rank"] != top:
				continue
			if (arms[i]["u"] as Vector2).dot(arms[j]["u"]) <= limit:
				pairs.append(Vector2i(i, j))
	if pairs.is_empty():
		return []
	var best := pairs[0]
	for pair in pairs:
		var d: float = (arms[pair.x]["u"] as Vector2).dot(arms[pair.y]["u"])
		if d < (arms[best.x]["u"] as Vector2).dot(arms[best.y]["u"]):
			best = pair
	for pair in pairs:
		if pair.x != best.x and pair.x != best.y and pair.y != best.x and pair.y != best.y:
			return []
	return [best.x, best.y]


## The shared mitre of a through road made of two run ends (rule 2).
static func _through_tangents(a: Dictionary, b: Dictionary, tangents: Dictionary) -> void:
	var joint := ((a["u"] as Vector2) - (b["u"] as Vector2)).normalized()
	if joint == Vector2.ZERO:
		return
	for arm: Dictionary in [a, b]:
		var run: int = arm["run"]
		var k: int = arm["k"]
		var travel: Vector2 = arm["u"] if arm["step"] == 1 else -(arm["u"] as Vector2)
		tangents[Vector2i(run, k)] = joint if joint.dot(travel) >= 0.0 else -joint


# --- corners ---


static func _rot(u: Vector2) -> Vector2:
	return Vector2(-u.y, u.x)


## The corner between the left (+normal) edge of arm `i` and the right edge of the next arm `j`
## counter-clockwise: {"arc": points from arm i's edge to arm j's edge, "si" / "sj": distance
## along each arm where the arc meets its edge}. `hi` / `hj`: edge offsets of the arms.
static func _corner(
	centre: Vector2, i: Dictionary, hi: float, j: Dictionary, hj: float, radius: float
) -> Dictionary:
	var ui: Vector2 = i["u"]
	var uj: Vector2 = j["u"]
	var ai := centre + _rot(ui) * hi
	var aj := centre - _rot(uj) * hj
	var denom := ui.cross(uj)
	var reach := maxf(hi, hj) * 4.0 + 2.0
	if absf(denom) < 1e-3:
		return {"arc": PackedVector2Array([ai, aj]), "si": 0.0, "sj": 0.0}
	var s := (aj - ai).cross(uj) / denom
	var t := (aj - ai).cross(ui) / denom
	var wedge := fposmod(atan2(uj.y, uj.x) - atan2(ui.y, ui.x), TAU)
	if wedge >= PI - 0.02 or radius <= 0.0:
		# Open side (a reflex corner): the edges meet at their mitre, if near enough.
		if absf(s) > reach or absf(t) > reach:
			return {"arc": PackedVector2Array([ai, aj]), "si": 0.0, "sj": 0.0}
		return {"arc": PackedVector2Array([ai + ui * s]), "si": s, "sj": t}
	var x := ai + ui * s
	if wedge < deg_to_rad(TAPER_MAX_DEG):
		# Rule 6: a slip road leaving at a slight angle: a taper to the gore nose, no kerb return.
		var nose_s := minf(s, i["room"])
		var nose_t := minf(t, j["room"])
		return {
			"arc": PackedVector2Array([ai + ui * nose_s, aj + uj * nose_t]),
			"si": nose_s,
			"sj": nose_t
		}
	var tangent := radius / tan(wedge * 0.5)
	var room := minf(float(i["room"]) - s, float(j["room"]) - t)
	if room <= 0.0:
		return {"arc": PackedVector2Array([x]), "si": s, "sj": t}
	if tangent > room:
		radius *= room / tangent
		tangent = room
	var far := tangent * 4.0 + 10.0
	var arc := RoadCurves.fillet(x + ui * far, x, x + uj * far, radius)
	return {"arc": arc, "si": s + tangent, "sj": t + tangent}


static func _lower_radius(i: Dictionary, j: Dictionary) -> float:
	if i["through"]:
		return j["r"]
	if j["through"]:
		return i["r"]
	return i["r"] if int(i["rank"]) <= int(j["rank"]) else j["r"]


## Cut a minor arm `d` metres from the node (rule 3).
static func _cut(arm: Dictionary, d: float, cuts: Dictionary) -> void:
	var along: float = arm["along"]
	var span := Vector2(along, along + d) if arm["step"] == 1 else Vector2(along - d, along)
	(cuts.get_or_add(arm["run"], []) as Array).append(span)


## A patch being built (members are appended to in place; packed arrays in a Dictionary would
## be copied on every write).
class _Patch:
	extends RefCounted
	var centre := Vector2.ZERO
	var points := PackedVector2Array()
	var across := PackedFloat32Array()
	var half := PackedFloat32Array()
	var trim := PackedByteArray()
	var chains: Array = []
	var surface := 0
	var rank := 0
	## TASK-274b: TownPavingLook.ext of the patch's surface; 0 = as before.
	var ext := 0

	## Boundary points `pts[from..stop)` with their `halves` as across and half, no trim; with
	## `last_on_through` the last one's across is 0 (as one `_push` each, TASK-275i).
	func push_points(
		pts: PackedVector2Array,
		halves: PackedFloat32Array,
		from: int,
		stop: int,
		last_on_through: bool
	) -> void:
		if stop <= from:
			return
		points.append_array(pts.slice(from, stop))
		across.append_array(halves.slice(from, stop))
		if last_on_through:
			across[across.size() - 1] = 0.0
		half.append_array(halves.slice(from, stop))
		var zeros := PackedByteArray()
		zeros.resize(stop - from)
		zeros.fill(0)
		trim.append_array(zeros)

	## `node`: the junction's OSM node (its owner among the road ribbon chunks, TASK-275b).
	func to_dictionary(node: Vector2) -> Dictionary:
		var out := {
			"node": node,
			"centre": centre,
			"points": points,
			"across": across,
			"half": half,
			"trim": trim,
			"chains": chains,
			"surface": surface,
			"rank": rank,
		}
		if ext != 0:
			out["ext"] = ext
		return out


static func _new_patch(centre: Vector2) -> _Patch:
	var patch := _Patch.new()
	patch.centre = centre
	return patch


static func _push(patch: _Patch, p: Vector2, across: float, half: float, trim: bool) -> void:
	patch.points.append(p)
	patch.across.append(across)
	patch.half.append(half)
	patch.trim.append(1 if trim else 0)


## A verge chain from arm `i`'s side to arm `j`'s along `points` (verge and half go over from one
## arm's to the other's along the chain).
static func _chain(points: PackedVector2Array, i: Dictionary, j: Dictionary) -> Dictionary:
	var count := points.size()
	var halves := PackedFloat32Array()
	halves.resize(count)
	var verges := PackedFloat32Array()
	verges.resize(count)
	var hi: float = i["h"]
	var hj: float = j["h"]
	var vi: float = i["v"]
	var vj: float = j["v"]
	var steps := PackedFloat64Array()
	steps.resize(count)
	var total := 0.0
	for k in range(1, count):
		steps[k] = points[k - 1].distance_to(points[k])
		total += steps[k]
	var run := 0.0
	for k in count:
		if k > 0:
			run += steps[k]
		var f := run / total if total > 0.0 else 0.5
		halves[k] = lerpf(hi, hj, f)
		verges[k] = lerpf(vi, vj, f)
	var chain := {"points": points, "half": halves, "verge": verges}
	if i.has("look") or j.has("look"):
		var walk := TownPavingMesh.corner(points, i, j)
		if not walk.is_empty():
			chain["walk"] = walk
	return chain


## The edge point of `arm` at distance `s` on its left (+1) or right (-1) side.
static func _edge(centre: Vector2, arm: Dictionary, s: float, side: float, h: float) -> Vector2:
	return centre + (arm["u"] as Vector2) * s + _rot(arm["u"]) * h * side


## The half width of `arm` where it is cut, `d` metres from the node (TASK-314: it may lie in a
## taper).
static func _cut_half(arm: Dictionary, d: float) -> float:
	var widths: RoadDrawnWidths = arm.get("widths")
	if widths == null:
		return arm["h"]
	return widths.half_at(arm["run"], float(arm["along"]) + d * float(arm["step"]))


# --- patches ---


## Rule 4: every arm cut at its kerb returns, one patch in the middle.
static func _pad(arms: Array, centre: Vector2, top: int, cuts: Dictionary) -> _Patch:
	var count := arms.size()
	var corners: Array[Dictionary] = []
	for i in count:
		var a: Dictionary = arms[i]
		var b: Dictionary = arms[(i + 1) % count]
		corners.append(_corner(centre, a, a["h"], b, b["h"], _lower_radius(a, b)))
	var best: Dictionary = arms[0]
	for arm: Dictionary in arms:
		if int(arm["rank"]) > int(best["rank"]):
			best = arm
	var patch := _new_patch(centre)
	patch.surface = best["surface"]
	patch.ext = TownPavingMesh.patch_ext(best)
	patch.rank = top + 1
	var dists := PackedFloat32Array()
	for i in count:
		var arm: Dictionary = arms[i]
		var before: Dictionary = corners[(i - 1 + count) % count]
		var after: Dictionary = corners[i]
		var d := maxf(maxf(before["sj"], after["si"]), MIN_CUT_M)
		d = minf(d, maxf(arm["room"], 0.0))
		dists.append(d)
		_cut(arm, d, cuts)
	for i in count:
		var arm: Dictionary = arms[i]
		var next: Dictionary = arms[(i + 1) % count]
		var h := _cut_half(arm, dists[i])
		_push(patch, _edge(centre, arm, dists[i], -1.0, h), h, h, true)
		var chain := PackedVector2Array([_edge(centre, arm, dists[i], 1.0, h)])
		chain.append_array(corners[i]["arc"])
		var to_next := dists[(i + 1) % count]
		chain.append(_edge(centre, next, to_next, -1.0, _cut_half(next, to_next)))
		var chain_data := _chain(_dedup(chain), arm, next)
		patch.chains.append(chain_data)
		var pts: PackedVector2Array = chain_data["points"]
		patch.push_points(pts, chain_data["half"], 0, pts.size() - 1, false)
	return patch


## Rule 3: the mouth of the minor arms between through arms `a` (first, counter-clockwise) and `b`.
static func _mouth(
	a: Dictionary, minors: Array, b: Dictionary, centre: Vector2, cuts: Dictionary
) -> _Patch:
	var ha: float = a["h"] - MOUTH_INSET_M
	var hb: float = b["h"] - MOUTH_INSET_M
	# TASK-274b: in a town the kerb returns start on the through road's own kerb line; only the
	# middle of the patch reaches into its carriageway.
	var ka: float = a["h"] if a.has("look") else ha
	var kb: float = b["h"] if b.has("look") else hb
	var corners: Array[Dictionary] = []
	var seq: Array = [a]
	seq.append_array(minors)
	seq.append(b)
	for i in seq.size() - 1:
		var p: Dictionary = seq[i]
		var q: Dictionary = seq[i + 1]
		var hp: float = ka if i == 0 else p["h"]
		var hq: float = kb if i + 1 == seq.size() - 1 else q["h"]
		corners.append(_corner(centre, p, hp, q, hq, _lower_radius(p, q)))
	var best: Dictionary = minors[0]
	for arm: Dictionary in minors:
		if int(arm["rank"]) > int(best["rank"]):
			best = arm
	var patch := _new_patch(centre)
	patch.surface = best["surface"]
	patch.ext = TownPavingMesh.patch_ext(best)
	patch.rank = int(a["rank"]) + 1
	# The corner of the two through edges on this side is the fan centre.
	var meet: Dictionary = _corner(centre, a, ha, b, hb, 0.0)
	var q_point: Vector2 = (meet["arc"] as PackedVector2Array)[0]
	var arc_pts: PackedVector2Array = meet["arc"]
	if arc_pts.size() == 2:
		q_point = (arc_pts[0] + arc_pts[1]) * 0.5
	patch.centre = q_point
	var dists := PackedFloat32Array()
	for m in minors.size():
		var arm: Dictionary = minors[m]
		var d := maxf(maxf(corners[m]["sj"], corners[m + 1]["si"]), MIN_CUT_M)
		# Past its room the arm is cut up to the through road's edge: it never lies on that road,
		# however near its next junction is (TASK-314).
		var edge := _edge_m(arm, a, b)
		d = minf(d, maxf(arm["room"], minf(edge, arm["reach"])))
		dists.append(d)
		_cut(arm, d, cuts)
	var hm: float = best["h"]
	_push(patch, q_point, 0.0, hm, false)
	# Through edge of `a` out to the first kerb return.
	var first_arc: PackedVector2Array = corners[0]["arc"]
	_push(patch, first_arc[0], 0.0, hm, false)
	for m in minors.size():
		var arm: Dictionary = minors[m]
		var prev: Dictionary = seq[m]
		var h := _cut_half(arm, dists[m])
		var chain := PackedVector2Array()
		if m == 0:
			chain.append_array(first_arc)
		else:
			chain.append(_edge(centre, prev, dists[m - 1], 1.0, _cut_half(prev, dists[m - 1])))
			chain.append_array(corners[m]["arc"])
		chain.append(_edge(centre, arm, dists[m], -1.0, h))
		var chain_data := _chain(_dedup(chain), prev, arm)
		patch.chains.append(chain_data)
		_push_chain(patch, chain_data, 1 if m == 0 else 0, false)
		_push(patch, _edge(centre, arm, dists[m], -1.0, h), h, h, true)
	var arm_last: Dictionary = minors[minors.size() - 1]
	var d_last := dists[minors.size() - 1]
	var tail := PackedVector2Array(
		[_edge(centre, arm_last, d_last, 1.0, _cut_half(arm_last, d_last))]
	)
	tail.append_array(corners[corners.size() - 1]["arc"])
	var tail_data := _chain(_dedup(tail), arm_last, b)
	patch.chains.append(tail_data)
	_push_chain(patch, tail_data, 0, true)
	return patch


## How far along the minor arm `arm` its carriageway leaves that of the through arms `a` and `b`.
static func _edge_m(arm: Dictionary, a: Dictionary, b: Dictionary) -> float:
	var out := 0.0
	for through: Dictionary in [a, b]:
		var sine := absf((arm["u"] as Vector2).cross(through["u"]))
		var cosine := absf((arm["u"] as Vector2).dot(through["u"]))
		var half: float = float(through["h"]) + float(arm["h"]) * cosine
		out = maxf(out, half / sine if sine > sin(deg_to_rad(TAPER_MAX_DEG)) else 0.0)
	return out


## Boundary points of a chain from index `from`: all but the last (pushed by the caller as the
## next arm's cut corner), or with `tail` all of them, the last on the through edge (across 0).
static func _push_chain(patch: _Patch, chain: Dictionary, from: int, tail: bool) -> void:
	var pts: PackedVector2Array = chain["points"]
	var stop := pts.size() if tail else pts.size() - 1
	patch.push_points(pts, chain["half"], from, stop, tail)


static func _dedup(points: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	if points.is_empty():
		return out
	var last := points[0]
	out.append(last)
	for k in range(1, points.size()):
		var p := points[k]
		if last.distance_to(p) > 0.01:
			out.append(p)
			last = p
	return out
