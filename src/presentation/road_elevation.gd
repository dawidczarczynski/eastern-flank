class_name RoadElevation
extends RefCounted
## The height profile of the grade-separated road crossings of the real roads (TASK-255): where OSM
## says one road passes over another (the two courses cross with no shared node and one of them is a
## `bridge` run or has the higher `layer`), the upper road stands on a deck CLEARANCE_M + DECK_M
## above the lower road's surface, and the height spreads from the deck along the connected runs
## (approaches, slip roads, roads that join at a node), its height over the terrain dropping by the
## class grade (GRADE_MAIN on classes 1-2, GRADE_OTHER on the others) per metre until it meets the
## terrain. Where two ramps meet the higher wins; the runs that share a node share its height. The
## lower road of a crossing is never raised (a barrier: a ramp stops at its nodes). A bridge run
## over nothing drawn (a valley viaduct) gets a straight deck between its two end heights when the
## terrain dips more than VALLEY_MIN_M below that line; a river bridge (`skip`) is left to
## WaterBridges. Two runs crossing without a node, a bridge flag or a layer difference (a data
## error) stay flat and are counted.
##
## Pure, deterministic and in metres: heights are absolute (the ground's frame), sampled along
## each raised run's course at the road ribbon's cross sections (RoadRibbons: every course vertex
## and at most MAX_STEP_M apart), so the ribbon reads the profile at its own sections. Solved once
## per map / cut (only the neighbourhood of the crossings is visited: the cost scales with the
## raised stretches, not the road network).
##
## The solve works on heights above the ground (TASK-301): a ramp loses its grade per metre of road
## whatever the terrain does and roads that share a node share its ground, so spreading needs no
## ground at all. The ground is asked twice, each time for everything at once: under the crossings
## and bridges before the spreading, under the raised stretches after it.

## Clearance over the lower road and deck thickness, metres.
const CLEARANCE_M := 5.5
const DECK_M := 1.2
## Steepest ramp of classes 1-2 (motorway, trunk, primary) and of the others.
const GRADE_MAIN := 0.05
const GRADE_OTHER := 0.07
## A bridge run with no road below is a viaduct when the terrain dips this far under its chord.
const VALLEY_MIN_M := 2.0
## A sample this far above the ground is raised (deck or embankment).
const RAISED_MIN_M := 0.05
## A layer-only upper run (no bridge flag) is a deck this far beyond the lower road's verge.
const DECK_MARGIN_M := 3.0
## Height of a sample that is not raised.
const NONE := -1.0e9
## Smallest sine of a crossing angle the deck length uses (a very skew crossing).
const MIN_SIN := 0.3
## Re-solves when a lower road is raised itself (a stacked crossing), at most this many times.
const MAX_PASSES := 3
## Smallest raise that counts, metres.
const EPS_M := 1e-3
## The ground under a profile is asked at most this far apart along it, metres; between two answers
## it is linear (a few centimetres at most: the terrain's own lattice is 36 m).
const GROUND_STEP_M := 8.0
## The lower "run" of a crossing over a railway (TASK-306).
const RAIL := -1
## Bucket side of `count_flat_crossings`, metres.
const FLAT_BUCKET_M := 64.0


## One raised run: its course sampled at the ribbon's sections.
class Profile:
	extends RefCounted
	var run := -1
	var points := PackedVector2Array()
	var along := PackedFloat32Array()
	## Course vertex -> its sample.
	var vertex_sample := PackedInt32Array()
	## Ground height, NAN where the solver never needed it.
	var ground := PackedFloat32Array()
	## Absolute height of the road surface, NONE where not raised (a sample just past a ramp's
	## foot keeps the ramp's value below the ground, so a section between them interpolates
	## onto the terrain).
	var height := PackedFloat32Array()
	## 1 = the sample is on a deck (bridge run, or over a lower road), else an embankment.
	var deck := PackedByteArray()
	var grade := GRADE_OTHER
	## Solver: height above the ground (NONE: no ramp reaches the sample) and, per course vertex, the
	## value last shared with the other roads at its node.
	var above := PackedFloat32Array()
	var shared := PackedFloat32Array()

	## Height at `s` metres along the course (linear between samples), NONE where not raised.
	func height_at(s: float) -> float:
		var n := along.size()
		if n == 0:
			return NONE
		var k := along.bsearch(s)
		if k <= 0:
			return height[0]
		if k >= n:
			return height[n - 1]
		var a := height[k - 1]
		var b := height[k]
		if a <= NONE:
			return b
		if b <= NONE:
			return a
		var span := along[k] - along[k - 1]
		var t := 0.0 if span <= 0.0 else (s - along[k - 1]) / span
		return lerpf(a, b, t)

	## Whether sample `k` is raised.
	func raised(k: int) -> bool:
		return height[k] > ground[k] + RAISED_MIN_M

	## Whether any sample is raised.
	func any_raised() -> bool:
		for k in height.size():
			if raised(k):
				return true
		return false


## The grade-separated crossings: {upper, lower (RAIL: a railway), point, upper_along, lower_along,
## sin, base}.
var crossings: Array[Dictionary] = []
## Crossings of two runs with no shared node, no bridge flag and no layer difference.
var flat_crossings := 0
var _roads: RoadGeometry
var _courses: Array[PackedVector2Array] = []
var _ground := Callable()
var _near := Callable()
var _skip := Callable()
var _rails := Callable()
var _half := PackedFloat32Array()
var _verge := PackedFloat32Array()
## Run -> Profile (every run the solver touched; `profile` returns only raised ones).
var _profiles := {}
## Run -> Profile of the raised runs (made at the end of the solve).
var _raised := {}
## Run ids that are the lower road of a crossing and never the upper (never raised).
var _pinned := {}
## Node key -> [run, its first course vertex there, ...] of the drawn runs near a raised one (read
## only once solved: the chunk workers ask height_near).
var _nodes := {}
## Runs whose vertices are in `_nodes`, and runs whose neighbours are.
var _indexed := {}
var _surrounded := {}
var _course_boxes := {}
## Run -> the answer of `_skip`.
var _skips := {}
## Run boxes when no `near` lookup is given.
var _boxes: Array[Rect2] = []


## Solves the profile. `courses`: the RoadCurves courses (metres), `ground`: Callable(points:
## PackedVector2Array metres) -> PackedFloat32Array of ground heights (metres), `half` / `verge`:
## per run carriageway half width and verge (metres), `near`: Callable(rect: Rect2 metres) ->
## PackedInt32Array of the runs whose box touches it (invalid: made here), `skip`: Callable(run:
## int) -> bool, the runs left alone (river bridges; invalid: none), `rails`: Callable(course) ->
## Array, the railways a bridge run passes over (RailwayPlanner.under_course; invalid: none).
static func solve(
	roads: RoadGeometry,
	courses: Array[PackedVector2Array],
	ground: Callable,
	half: PackedFloat32Array,
	verge: PackedFloat32Array,
	near := Callable(),
	skip := Callable(),
	rails := Callable()
) -> RoadElevation:
	var solver := RoadElevation.new()
	solver._roads = roads
	solver._courses = courses
	solver._ground = ground
	solver._half = half
	solver._verge = verge
	solver._near = near
	solver._skip = skip
	solver._rails = rails
	solver._run()
	return solver


## Ready-made profiles (`run` = their index) in this form, for RoadStructures: the decks of the
## railways (TASK-219b). No crossings, nothing is solved.
static func of_profiles(profiles: Array[Profile]) -> RoadElevation:
	var made := RoadElevation.new()
	for prof in profiles:
		made._profiles[prof.run] = prof
		made._raised[prof.run] = prof
	return made


## Steepest ramp of a road class.
static func grade_of(class_id: int) -> float:
	return GRADE_MAIN if class_id == 1 or class_id == 2 else GRADE_OTHER


## The samples of `course` (RoadRibbons' sections: every vertex, at most MAX_STEP_M apart):
## [points, along, vertex -> sample].
static func samples(course: PackedVector2Array) -> Array:
	var points := PackedVector2Array()
	var along := PackedFloat32Array()
	var vertex := PackedInt32Array()
	var total := 0.0
	points.append(course[0])
	along.append(0.0)
	vertex.append(0)
	for k in range(1, course.size()):
		var a := course[k - 1]
		var b := course[k]
		var length := a.distance_to(b)
		var parts := maxi(1, ceili(length / RoadRibbons.MAX_STEP_M))
		for s in range(1, parts + 1):
			points.append(a.lerp(b, float(s) / parts))
			along.append(total + length * s / parts)
		total += length
		vertex.append(points.size() - 1)
	return [points, along, vertex]


## Crossings of two drawn runs with no shared node, no bridge flag and no layer difference in the
## whole network (a full scan over segment buckets; the build statistics and tests: the solver
## itself only looks around the bridge and layer runs).
static func count_flat_crossings(roads: RoadGeometry, courses: Array[PackedVector2Array]) -> int:
	var solver := RoadElevation.new()
	solver._roads = roads
	solver._courses = courses
	var buckets := {}
	for run in roads.run_count():
		if not solver._drawn(run):
			continue
		var course := courses[run]
		for k in range(1, course.size()):
			var lo := Vector2i((course[k - 1].min(course[k]) / FLAT_BUCKET_M).floor())
			var hi := Vector2i((course[k - 1].max(course[k]) / FLAT_BUCKET_M).floor())
			for x in range(lo.x, hi.x + 1):
				for y in range(lo.y, hi.y + 1):
					var list: Array = buckets.get_or_add(Vector2i(x, y), [])
					if list.is_empty() or list[-1] != run:
						list.append(run)
	var pairs := {}
	for list: Array in buckets.values():
		for i in list.size():
			for j in range(i + 1, list.size()):
				var a: int = mini(list[i], list[j])
				var b: int = maxi(list[i], list[j])
				if (
					roads.run_layers[a] == roads.run_layers[b]
					and (
						roads.run_has_flag(a, RoadGeometry.FLAG_BRIDGE)
						== roads.run_has_flag(b, RoadGeometry.FLAG_BRIDGE)
					)
				):
					pairs[Vector2i(a, b)] = true
	var count := 0
	for pair: Vector2i in pairs:
		var keys := {}
		for p in courses[pair.x]:
			keys[RoadCurves.key(p)] = true
		var shared := PackedVector2Array()
		for p in courses[pair.y]:
			if keys.has(RoadCurves.key(p)):
				shared.append(p)
		for hit in solver._intersections(courses[pair.x], courses[pair.y]):
			var at_node := false
			for p in shared:
				at_node = at_node or p.distance_to(hit[0]) < 1.0
			if not at_node:
				count += 1
	return count


## The raised profile of `run`, null when the run is not raised.
func profile(run: int) -> Profile:
	return _raised.get(run)


## The raised runs, ascending.
func raised_runs() -> PackedInt32Array:
	var result := PackedInt32Array(_raised.keys())
	result.sort()
	return result


## Whether nothing is raised.
func is_empty() -> bool:
	return raised_runs().is_empty()


## The crossings whose upper road is `run`.
func crossings_of(run: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for c in crossings:
		if c["upper"] == run:
			result.append(c)
	return result


## Height (metres) of the road surface at `point` near the node `node` (a junction patch's
## vertex): the profile of the raised run touching the node whose course passes nearest to the
## point, NONE when no raised run touches the node.
func height_near(point: Vector2, node: Vector2) -> float:
	var at_node: PackedInt32Array = _nodes.get(RoadCurves.key(node), PackedInt32Array())
	var best := INF
	var height := NONE
	for n in range(0, at_node.size(), 2):
		var prof: Profile = _raised.get(at_node[n])
		if prof == null:
			continue
		# The nearest point of the sampled course, its height interpolated along the segment.
		for k in range(1, prof.points.size()):
			var a := prof.points[k - 1]
			var b := prof.points[k]
			var ab := b - a
			var t := clampf((point - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
			var d := point.distance_squared_to(a + ab * t)
			if d < best:
				best = d
				height = prof.height_at(lerpf(prof.along[k - 1], prof.along[k], t))
	return height


## Whether another raised run than `except` is a deck at the node `node`.
func deck_at(node: Vector2, except: int) -> bool:
	var at_node: PackedInt32Array = _nodes.get(RoadCurves.key(node), PackedInt32Array())
	for n in range(0, at_node.size(), 2):
		var prof: Profile = _raised.get(at_node[n])
		if prof == null or prof.run == except:
			continue
		var k := prof.vertex_sample[at_node[n + 1]]
		if prof.deck[k] == 1 and prof.raised(k):
			return true
	return false


## Build statistics: grade-separated crossings, flat crossings, raised runs, metres of deck and
## of embankment.
func stats() -> Dictionary:
	var deck := 0.0
	var bank := 0.0
	for run in raised_runs():
		var prof: Profile = _profiles[run]
		for k in range(1, prof.points.size()):
			if not (prof.raised(k - 1) or prof.raised(k)):
				continue
			var length := prof.along[k] - prof.along[k - 1]
			if prof.deck[k - 1] == 1 and prof.deck[k] == 1:
				deck += length
			else:
				bank += length
	return {
		"crossings": crossings.size(),
		"flat": flat_crossings,
		"raised_runs": raised_runs().size(),
		"deck_m": deck,
		"embankment_m": bank,
	}


# --- solving ---


func _drawn(run: int) -> bool:
	return (
		_roads.run_sizes[run] >= 2
		and not _roads.run_has_flag(run, RoadGeometry.FLAG_TUNNEL)
		and _courses[run].size() >= 2
	)


func _skipped(run: int) -> bool:
	if not _skip.is_valid():
		return false
	if not _skips.has(run):
		_skips[run] = bool(_skip.call(run))
	return _skips[run]


func _run() -> void:
	var candidates := PackedInt32Array()
	for run in _roads.run_count():
		if not _drawn(run):
			continue
		if _roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE) or _roads.run_layers[run] != 0:
			candidates.append(run)
	if candidates.is_empty():
		return
	var is_candidate := {}
	for run in candidates:
		is_candidate[run] = true
	for u in candidates:
		_find_crossings(u, is_candidate)
		_find_rails(u)
	var uppers := {}
	for c in crossings:
		uppers[c["upper"]] = true
	for c in crossings:
		if c["lower"] != RAIL and not uppers.has(c["lower"]):
			_pinned[c["lower"]] = true
	_ask_first(candidates)
	for _pass in MAX_PASSES:
		_propagate_all()
		var changed := false
		for c in crossings:
			var lower: Profile = _profiles.get(c["lower"])
			if lower == null:
				continue  # flat, or a railway: it has its height
			var above := _above_at(lower, c["lower_along"])
			if above > 0.0 and float(c["ground"]) + above > float(c["base"]) + 0.01:
				c["base"] = float(c["ground"]) + above
				changed = true
		if not changed:
			break
	_ease_ends()
	_ask_raised()
	for u in candidates:
		if _roads.run_has_flag(u, RoadGeometry.FLAG_BRIDGE) and not _skipped(u):
			_viaduct(u)
	for run: int in _profiles:
		var prof: Profile = _profiles[run]
		if prof.any_raised():
			_raised[run] = prof
			_surround(run)


## The grade-separated (and flat) crossings of candidate run `u` with the runs near it; a pair of
## two candidates is handled by the lower run index.
func _find_crossings(u: int, is_candidate: Dictionary) -> void:
	var course_u := _courses[u]
	var box := _course_box(u)
	var keys_u := {}
	for v in _runs_near(box.grow(0.5)):
		if v == u or not _drawn(v) or (is_candidate.has(v) and v < u):
			continue
		var course_v := _courses[v]
		if not _course_box(v).intersects(box.grow(0.5), true):
			continue
		var hits := _intersections(course_u, course_v)
		if hits.is_empty():
			continue
		if keys_u.is_empty():
			for p in course_u:
				keys_u[RoadCurves.key(p)] = true
		var shared := PackedVector2Array()
		for p in course_v:
			if keys_u.has(RoadCurves.key(p)):
				shared.append(p)
		for hit: Array in hits:
			var at: Vector2 = hit[0]
			var at_node := false
			for p in shared:
				if p.distance_to(at) < 1.0:
					at_node = true
					break
			if at_node:
				continue
			_add_crossing(u, v, hit)


## The railways the bridge run `u` passes over: crossings with the track's height as their base.
func _find_rails(u: int) -> void:
	if not _rails.is_valid() or not _roads.run_has_flag(u, RoadGeometry.FLAG_BRIDGE):
		return
	if _skipped(u):
		return
	for hit: Array in _rails.call(_courses[u]):
		(
			crossings
			. append(
				{
					"upper": u,
					"lower": RAIL,
					"point": hit[0],
					"upper_along": hit[1],
					"lower_along": 0.0,
					"sin": hit[2],
					"base": hit[3],
				}
			)
		)


## The crossing points of two courses: [point, along a, along b, sine of the angle].
func _intersections(a: PackedVector2Array, b: PackedVector2Array) -> Array:
	var hits := []
	# Only the segments of each that touch the other's box can cross.
	var near_b := PackedInt32Array()
	var starts_b := PackedFloat32Array()
	var box_a := _box(a).grow(0.01)
	var total := 0.0
	for j in range(1, b.size()):
		if (
			maxf(b[j - 1].x, b[j].x) >= box_a.position.x
			and minf(b[j - 1].x, b[j].x) <= box_a.end.x
			and maxf(b[j - 1].y, b[j].y) >= box_a.position.y
			and minf(b[j - 1].y, b[j].y) <= box_a.end.y
		):
			near_b.append(j)
			starts_b.append(total)
		total += b[j - 1].distance_to(b[j])
	if near_b.is_empty():
		return hits
	var along_a := 0.0
	for i in range(1, a.size()):
		var p := a[i - 1]
		var r := a[i] - p
		var len_a := r.length()
		var lo := p.min(a[i])
		var hi := p.max(a[i])
		for n in near_b.size():
			var j := near_b[n]
			var along_b := starts_b[n]
			var q := b[j - 1]
			var s := b[j] - q
			var len_b := s.length()
			if (
				maxf(q.x, b[j].x) < lo.x
				or minf(q.x, b[j].x) > hi.x
				or maxf(q.y, b[j].y) < lo.y
				or minf(q.y, b[j].y) > hi.y
			):
				continue
			var denom := r.cross(s)
			if absf(denom) > 1e-9:
				var t := (q - p).cross(s) / denom
				var w := (q - p).cross(r) / denom
				# Half-open on each segment, so a crossing at a shared vertex counts once.
				if t >= 0.0 and t < 1.0 and w >= 0.0 and w < 1.0:
					var sine := absf(denom) / (len_a * len_b)
					hits.append([p + r * t, along_a + len_a * t, along_b + len_b * w, sine])
		along_a += len_a
	return hits


func _add_crossing(u: int, v: int, hit: Array) -> void:
	var lu := _roads.run_layers[u]
	var lv := _roads.run_layers[v]
	var bu := _roads.run_has_flag(u, RoadGeometry.FLAG_BRIDGE)
	var bv := _roads.run_has_flag(v, RoadGeometry.FLAG_BRIDGE)
	var upper := -1
	if lu > lv or (lu == lv and bu and not bv):
		upper = u
	elif lv > lu or (lu == lv and bv and not bu):
		upper = v
	if upper < 0:
		flat_crossings += 1
		return
	if _skipped(upper):
		return
	var lower := v if upper == u else u
	(
		crossings
		. append(
			{
				"upper": upper,
				"lower": lower,
				"point": hit[0],
				"upper_along": hit[1] if upper == u else hit[2],
				"lower_along": hit[2] if upper == u else hit[1],
				"sin": hit[3],
			}
		)
	)


## The ground (metres) under samples `first` .. `last` of `prof` still unknown: the points to ask,
## at most GROUND_STEP_M apart, appended to `points`, and [prof, the samples asked] to
## `spans` for `_fill`.
static func _want(
	prof: Profile, first: int, last: int, points: PackedVector2Array, spans: Array
) -> void:
	var asked := PackedInt32Array()
	var along := prof.along
	var from := -INF
	for k in range(first, last + 1):
		if k == last or along[k + 1] - from > GROUND_STEP_M:
			asked.append(k)
			points.append(prof.points[k])
			from = along[k]
	spans.append([prof, asked])


## Fills the ground of `spans` (`_want`) from `heights`, theirs from index `next` on.
static func _fill(heights: PackedFloat32Array, next: int, spans: Array) -> void:
	for span: Array in spans:
		var prof: Profile = span[0]
		var asked: PackedInt32Array = span[1]
		var ground := prof.ground
		var along := prof.along
		for i in asked.size():
			var b := asked[i]
			ground[b] = heights[next + i]
			if i == 0:
				continue
			var a := asked[i - 1]
			var length := along[b] - along[a]
			for k in range(a + 1, b):
				ground[k] = lerpf(ground[a], ground[b], (along[k] - along[a]) / length)
		prof.ground = ground
		next += asked.size()


## The first ground query: under every crossing, every deck of a layer-only upper run and every
## bridge run (its deck is level, or it may span a valley).
func _ask_first(candidates: PackedInt32Array) -> void:
	var points := PackedVector2Array()
	for c in crossings:
		points.append(c["point"])
	var spans := []
	for u in candidates:
		if _roads.run_has_flag(u, RoadGeometry.FLAG_BRIDGE) and not _skipped(u):
			var prof := _profile_of(u)
			_want(prof, 0, prof.points.size() - 1, points, spans)
	for c in crossings:
		if not _roads.run_has_flag(c["upper"], RoadGeometry.FLAG_BRIDGE):
			var prof := _profile_of(c["upper"])
			var span := _deck_span(prof, c)
			_want(prof, span.x, span.y, points, spans)
	if points.is_empty():
		return
	var heights: PackedFloat32Array = _ground.call(points)
	for i in crossings.size():
		crossings[i]["ground"] = heights[i]
		if crossings[i]["lower"] != RAIL:
			crossings[i]["base"] = heights[i]
	_fill(heights, crossings.size(), spans)


## The second ground query: under every stretch a ramp reached and two samples beyond it (the
## structures read the ground next to the raised samples), then the absolute heights.
func _ask_raised() -> void:
	var points := PackedVector2Array()
	var spans := []
	for run: int in _profiles:
		var prof: Profile = _profiles[run]
		if _roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE) and not is_nan(prof.ground[0]):
			continue  # asked before the spreading, whole
		var above := prof.above
		var n := above.size()
		var k := 0
		while k < n:
			if above[k] <= NONE:
				k += 1
				continue
			var first := maxi(k - 2, 0)
			var last := k
			while k < n and k <= last + 4:
				if above[k] > NONE:
					last = k
				k += 1
			last = mini(last + 2, n - 1)
			k = last + 1
			_want(prof, first, last, points, spans)
	if not points.is_empty():
		_fill(_ground.call(points), 0, spans)
	for run: int in _profiles:
		var prof: Profile = _profiles[run]
		var bridge := _roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE)
		var above := prof.above
		var ground := prof.ground
		var height := prof.height
		for k in above.size():
			if above[k] <= NONE:
				continue
			height[k] = ground[k] + above[k]
			# A bridge run a ramp reached is a deck where it is raised.
			if bridge and above[k] > RAISED_MIN_M:
				prof.deck[k] = 1
		prof.height = height


## The samples of `prof` (a layer-only upper run) that are deck at crossing `c`: over the lower
## road, its verge and DECK_MARGIN_M, at least the nearest one.
func _deck_span(prof: Profile, c: Dictionary) -> Vector2i:
	var lower: int = c["lower"]
	var reach := (_half[lower] + _verge[lower] + DECK_MARGIN_M) / maxf(float(c["sin"]), MIN_SIN)
	var at: float = c["upper_along"]
	var nearest := clampi(prof.along.bsearch(at), 0, prof.points.size() - 1)
	var span := Vector2i(nearest, nearest)
	while span.x > 0 and prof.along[span.x - 1] >= at - reach:
		span.x -= 1
	while span.y < prof.points.size() - 1 and prof.along[span.y + 1] <= at + reach:
		span.y += 1
	return span


func _profile_of(run: int) -> Profile:
	var found: Profile = _profiles.get(run)
	if found != null:
		return found
	var prof := Profile.new()
	prof.run = run
	var made := samples(_courses[run])
	prof.points = made[0]
	prof.along = made[1]
	prof.vertex_sample = made[2]
	var n := prof.points.size()
	prof.ground.resize(n)
	prof.ground.fill(NAN)
	prof.height.resize(n)
	prof.height.fill(NONE)
	prof.above.resize(n)
	prof.above.fill(NONE)
	prof.shared.resize(prof.vertex_sample.size())
	prof.deck.resize(n)
	prof.grade = grade_of(_roads.run_classes[run])
	_profiles[run] = prof
	return prof


## Sets the decks of every crossing (on fresh heights) and spreads them.
func _propagate_all() -> void:
	for run: int in _profiles:
		var prof: Profile = _profiles[run]
		prof.above.fill(NONE)
		prof.shared.fill(0.0)
		prof.deck.fill(0)
	var tops := {}
	for c in crossings:
		var top := float(c["base"]) + CLEARANCE_M + DECK_M
		tops[c["upper"]] = maxf(tops.get(c["upper"], NONE), top)
	var sources := tops.keys()
	sources.sort()
	for c in crossings:
		var prof := _profile_of(c["upper"])
		var top := float(c["base"]) + CLEARANCE_M + DECK_M
		var span := Vector2i(0, prof.points.size() - 1)
		if _roads.run_has_flag(prof.run, RoadGeometry.FLAG_BRIDGE):
			# The whole bridge run is one flat deck at its highest crossing.
			top = tops[prof.run]
		else:
			span = _deck_span(prof, c)
		for k in range(span.x, span.y + 1):
			prof.above[k] = maxf(prof.above[k], top - prof.ground[k])
			prof.deck[k] = 1
	_spread(sources)


## The propagation over the runs of `queue`: along a run the height over the ground drops by its
## grade per metre (the ramp follows the terrain's own slope plus at most the grade, so a ramp is as
## long as an overpass is high, wherever the road runs down a hill), at a node it is shared with
## the other roads there. A run raised at a node is swept again: the result is the highest value any
## way through the network gives, in whatever order the runs are visited.
func _spread(queue: Array) -> void:
	var waiting := {}
	for run: int in queue:
		waiting[run] = true
	var head := 0
	while head < queue.size():
		var run: int = queue[head]
		head += 1
		waiting.erase(run)
		var prof: Profile = _profiles[run]
		_surround(run)
		_sweep(prof)
		for v in prof.vertex_sample.size():
			var k := prof.vertex_sample[v]
			var above := prof.above[k]
			# A raise smaller than EPS_M is none (float32 copies would go round forever).
			if above <= prof.shared[v] + EPS_M:
				continue
			prof.shared[v] = above
			var at_node: PackedInt32Array = _nodes[RoadCurves.key(prof.points[k])]
			for n in range(0, at_node.size(), 2):
				var other := at_node[n]
				if _pinned.has(other) or (other != run and _skipped(other)):
					continue
				var oprof := _profile_of(other)
				var ok := oprof.vertex_sample[at_node[n + 1]]
				if above <= oprof.above[ok] + EPS_M:
					continue
				oprof.above[ok] = above
				if not waiting.has(other):
					waiting[other] = true
					queue.append(other)


## Spreads the heights of `prof` along it, forwards and back.
static func _sweep(prof: Profile) -> void:
	var above := prof.above
	var along := prof.along
	var n := above.size()
	for k in range(1, n):
		if above[k - 1] > 0.0:
			above[k] = maxf(above[k], above[k - 1] - prof.grade * (along[k] - along[k - 1]))
	for k in range(n - 2, -1, -1):
		if above[k + 1] > 0.0:
			above[k] = maxf(above[k], above[k + 1] - prof.grade * (along[k + 1] - along[k]))
	prof.above = above


## A slip road too short for its grade would end above the lower road it joins (a barrier: never
## raised). There it comes down evenly instead, from its last deck sample or node with another
## raised road to the ground at the barrier's node, however steep that is.
func _ease_ends() -> void:
	for run: int in _profiles:
		if _pinned.has(run):
			continue
		var prof: Profile = _profiles[run]
		for v in prof.vertex_sample.size():
			var k := prof.vertex_sample[v]
			if prof.above[k] <= RAISED_MIN_M or prof.deck[k] == 1 or not _at_barrier(prof, k):
				continue
			for step: int in [-1, 1]:
				_ease(prof, k, step)
			prof.above[k] = 0.0


## Lowers the samples of `prof` from sample `k` on in direction `step` to the straight line from
## the ground at `k` to the first fixed sample.
func _ease(prof: Profile, k: int, step: int) -> void:
	var fixed := k + step
	while fixed >= 0 and fixed < prof.points.size():
		if prof.deck[fixed] == 1 or prof.above[fixed] <= 0.0 or _joins_raised(prof, fixed):
			break
		fixed += step
	fixed = clampi(fixed, 0, prof.points.size() - 1)
	var length := absf(prof.along[fixed] - prof.along[k])
	if length <= 0.0 or prof.above[fixed] <= 0.0:
		return
	var i := k + step
	while i != fixed:
		var share := absf(prof.along[i] - prof.along[k]) / length
		prof.above[i] = minf(prof.above[i], prof.above[fixed] * share)
		i += step


## Whether sample `k` of `prof` is a node of a lower road that is never raised.
func _at_barrier(prof: Profile, k: int) -> bool:
	var at_node: PackedInt32Array = _nodes.get(RoadCurves.key(prof.points[k]), PackedInt32Array())
	for n in range(0, at_node.size(), 2):
		if _pinned.has(at_node[n]):
			return true
	return false


## Whether another raised road meets `prof` at sample `k`.
func _joins_raised(prof: Profile, k: int) -> bool:
	var v := prof.vertex_sample.bsearch(k)
	if v >= prof.vertex_sample.size() or prof.vertex_sample[v] != k:
		return false
	var at_node: PackedInt32Array = _nodes.get(RoadCurves.key(prof.points[k]), PackedInt32Array())
	for n in range(0, at_node.size(), 2):
		if at_node[n] != prof.run and _profiles.has(at_node[n]):
			return true
	return false


## Height above the ground of `prof` at `s` metres along it, NONE where no ramp reaches.
static func _above_at(prof: Profile, s: float) -> float:
	var k := clampi(prof.along.bsearch(s), 1, prof.points.size() - 1)
	var a := prof.above[k - 1]
	var b := prof.above[k]
	if a <= NONE or b <= NONE:
		return maxf(a, b)
	var length := prof.along[k] - prof.along[k - 1]
	return lerpf(a, b, clampf((s - prof.along[k - 1]) / maxf(length, 1e-6), 0.0, 1.0))


## Puts the vertices of the drawn runs near `run` into `_nodes`.
func _surround(run: int) -> void:
	if _surrounded.has(run):
		return
	_surrounded[run] = true
	for other in _runs_near(_course_box(run).grow(1.0)):
		if _indexed.has(other):
			continue
		_indexed[other] = true
		if not _drawn(other):
			continue
		var course := _courses[other]
		for v in course.size():
			var key := RoadCurves.key(course[v])
			var at_node: PackedInt32Array = _nodes.get(key, PackedInt32Array())
			var n := at_node.size()
			if n > 0 and at_node[n - 2] == other:
				continue
			at_node.append(other)
			at_node.append(v)
			_nodes[key] = at_node


## A bridge run no ramp reached: a straight deck between its end heights over a valley.
func _viaduct(run: int) -> void:
	var existing: Profile = _profiles.get(run)
	if existing != null and existing.any_raised():
		return
	var prof := _profile_of(run)
	var n := prof.points.size()
	var total := prof.along[n - 1]
	if total <= 0.0:
		return
	var a := prof.ground[0]
	var b := prof.ground[n - 1]
	var dip := 0.0
	for k in n:
		dip = maxf(dip, lerpf(a, b, prof.along[k] / total) - prof.ground[k])
	if dip < VALLEY_MIN_M:
		return
	for k in n:
		prof.height[k] = lerpf(a, b, prof.along[k] / total)
		prof.deck[k] = 1


# --- lookup ---


func _runs_near(rect: Rect2) -> PackedInt32Array:
	if _near.is_valid():
		return _near.call(rect)
	if _boxes.is_empty():
		for run in _roads.run_count():
			_boxes.append(_box(_courses[run]) if _courses[run].size() > 0 else Rect2())
	var result := PackedInt32Array()
	for run in _boxes.size():
		if _boxes[run].grow(1e-3).intersects(rect, true):
			result.append(run)
	return result


## The box of the course of `run` (kept).
func _course_box(run: int) -> Rect2:
	if not _course_boxes.has(run):
		_course_boxes[run] = _box(_courses[run])
	return _course_boxes[run]


static func _box(course: PackedVector2Array) -> Rect2:
	var lo := Vector2.INF
	var hi := -Vector2.INF
	for p in course:
		lo = lo.min(p)
		hi = hi.max(p)
	return Rect2(lo, hi - lo) if lo.x <= hi.x else Rect2()
