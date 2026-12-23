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
## Samples per ground query of a profile.
const GROUND_BLOCK := 16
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
	var ground := PackedFloat32Array()
	## Absolute height of the road surface, NONE where not raised (a sample just past a ramp's
	## foot keeps the ramp's value below the ground, so a section between them interpolates
	## onto the terrain).
	var height := PackedFloat32Array()
	## 1 = the sample is on a deck (bridge run, or over a lower road), else an embankment.
	var deck := PackedByteArray()
	var grade := GRADE_OTHER
	## Per block of GROUND_BLOCK samples: 1 when its ground heights are known (the solver asks
	## for the ground only where a ramp reaches; NAN elsewhere).
	var filled := PackedByteArray()
	## Sample -> course vertex (the vertices only).
	var sample_vertex := {}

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


## The grade-separated crossings: {upper, lower, point, upper_along, lower_along, sin, base}.
var crossings: Array[Dictionary] = []
## Crossings of two runs with no shared node, no bridge flag and no layer difference.
var flat_crossings := 0
var _roads: RoadGeometry
var _courses: Array[PackedVector2Array] = []
var _ground := Callable()
var _near := Callable()
var _skip := Callable()
var _half := PackedFloat32Array()
var _verge := PackedFloat32Array()
## Run -> Profile (every run the solver touched; `profile` returns only raised ones).
var _profiles := {}
## Run -> Profile of the raised runs (made at the end of the solve).
var _raised := {}
## Run ids that are the lower road of a crossing and never the upper (never raised).
var _pinned := {}
## Run -> {node key: its first course vertex} (made on demand).
var _keys := {}
## Run boxes when no `near` lookup is given.
var _boxes: Array[Rect2] = []
## The heap of the propagation: heights and (run, sample) pairs.
var _heap_h := PackedFloat64Array()
var _heap_at: Array[Vector2i] = []


## Solves the profile. `courses`: the RoadCurves courses (metres), `ground`: Callable(points:
## PackedVector2Array metres) -> PackedFloat32Array of ground heights (metres), `half` / `verge`:
## per run carriageway half width and verge (metres), `near`: Callable(rect: Rect2 metres) ->
## PackedInt32Array of the runs whose box touches it (invalid: made here), `skip`: Callable(run:
## int) -> bool, the runs left alone (river bridges; invalid: none).
static func solve(
	roads: RoadGeometry,
	courses: Array[PackedVector2Array],
	ground: Callable,
	half: PackedFloat32Array,
	verge: PackedFloat32Array,
	near := Callable(),
	skip := Callable()
) -> RoadElevation:
	var solver := RoadElevation.new()
	solver._roads = roads
	solver._courses = courses
	solver._ground = ground
	solver._half = half
	solver._verge = verge
	solver._near = near
	solver._skip = skip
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
	var key := RoadCurves.key(node)
	var best := INF
	var height := NONE
	for run in _runs_near(Rect2(node, Vector2.ZERO).grow(1.0)):
		var prof: Profile = _raised.get(run)
		if prof == null or _vertex_of(run, key) < 0:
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
	return _skip.is_valid() and bool(_skip.call(run))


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
	var uppers := {}
	for c in crossings:
		uppers[c["upper"]] = true
	for c in crossings:
		if not uppers.has(c["lower"]):
			_pinned[c["lower"]] = true
	for c in crossings:
		c["base"] = _ground_at(c["point"])
	for _pass in MAX_PASSES:
		_propagate_all()
		var changed := false
		for c in crossings:
			var lower: Profile = _profiles.get(c["lower"])
			if lower == null:
				continue
			var h := lower.height_at(c["lower_along"])
			if h > float(c["base"]) + 0.01:
				c["base"] = h
				changed = true
		if not changed:
			break
	for u in candidates:
		if _roads.run_has_flag(u, RoadGeometry.FLAG_BRIDGE) and not _skipped(u):
			_viaduct(u)
	for run: int in _profiles:
		var prof: Profile = _profiles[run]
		_fill_used(prof)
		if prof.any_raised():
			_raised[run] = prof
			# The node keys height_near reads on the chunk workers: made here, read only there.
			_vertex_of(run, Vector2i.ZERO)


## The grade-separated (and flat) crossings of candidate run `u` with the runs near it; a pair of
## two candidates is handled by the lower run index.
func _find_crossings(u: int, is_candidate: Dictionary) -> void:
	var course_u := _courses[u]
	var box := _box(course_u)
	var keys_u := {}
	for p in course_u:
		keys_u[RoadCurves.key(p)] = true
	for v in _runs_near(box.grow(0.5)):
		if v == u or not _drawn(v) or (is_candidate.has(v) and v < u):
			continue
		var course_v := _courses[v]
		if not _box(course_v).intersects(box.grow(0.5), true):
			continue
		var shared := PackedVector2Array()
		for p in course_v:
			if keys_u.has(RoadCurves.key(p)):
				shared.append(p)
		for hit in _intersections(course_u, course_v):
			var at: Vector2 = hit[0]
			var at_node := false
			for p in shared:
				if p.distance_to(at) < 1.0:
					at_node = true
					break
			if at_node:
				continue
			_add_crossing(u, v, hit)


## The crossing points of two courses: [point, along a, along b, sine of the angle].
func _intersections(a: PackedVector2Array, b: PackedVector2Array) -> Array:
	var hits := []
	var along_a := 0.0
	for i in range(1, a.size()):
		var p := a[i - 1]
		var r := a[i] - p
		var len_a := r.length()
		var lo := p.min(a[i])
		var hi := p.max(a[i])
		var along_b := 0.0
		for j in range(1, b.size()):
			var q := b[j - 1]
			var s := b[j] - q
			var len_b := s.length()
			if (
				maxf(q.x, b[j].x) < lo.x
				or minf(q.x, b[j].x) > hi.x
				or maxf(q.y, b[j].y) < lo.y
				or minf(q.y, b[j].y) > hi.y
			):
				along_b += len_b
				continue
			var denom := r.cross(s)
			if absf(denom) > 1e-9:
				var t := (q - p).cross(s) / denom
				var w := (q - p).cross(r) / denom
				# Half-open on each segment, so a crossing at a shared vertex counts once.
				if t >= 0.0 and t < 1.0 and w >= 0.0 and w < 1.0:
					var sine := absf(denom) / (len_a * len_b)
					hits.append([p + r * t, along_a + len_a * t, along_b + len_b * w, sine])
			along_b += len_b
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


## The ground height (metres) of sample `k` of `prof`, its block asked for on first use.
func _g(prof: Profile, k: int) -> float:
	var block := k / GROUND_BLOCK
	if prof.filled[block] == 0:
		_fill_block(prof, block)
	return prof.ground[k]


func _fill_block(prof: Profile, block: int) -> void:
	var lo := block * GROUND_BLOCK
	var hi := mini(lo + GROUND_BLOCK, prof.points.size())
	var heights: PackedFloat32Array = _ground.call(prof.points.slice(lo, hi))
	for k in range(lo, hi):
		prof.ground[k] = heights[k - lo]
	prof.filled[block] = 1


## Fills the ground of every block of `prof` that holds a height or touches one that does (the
## structures read the ground next to the raised samples).
func _fill_used(prof: Profile) -> void:
	var blocks := prof.filled.size()
	for b in blocks:
		var used := false
		var lo := maxi(b * GROUND_BLOCK - 2, 0)
		var hi := mini((b + 1) * GROUND_BLOCK + 2, prof.points.size())
		for k in range(lo, hi):
			if prof.height[k] > NONE:
				used = true
				break
		if used and prof.filled[b] == 0:
			_fill_block(prof, b)


func _ground_at(p: Vector2) -> float:
	var heights: PackedFloat32Array = _ground.call(PackedVector2Array([p]))
	return heights[0]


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
	for v in prof.vertex_sample.size():
		prof.sample_vertex[prof.vertex_sample[v]] = v
	prof.ground.resize(prof.points.size())
	prof.ground.fill(NAN)
	prof.filled.resize(ceili(prof.points.size() / float(GROUND_BLOCK)))
	prof.filled.fill(0)
	prof.height.resize(prof.points.size())
	prof.height.fill(NONE)
	prof.deck.resize(prof.points.size())
	prof.deck.fill(0)
	prof.grade = grade_of(_roads.run_classes[run])
	_profiles[run] = prof
	return prof


## Sets the deck sources of every crossing (on fresh heights) and spreads them.
func _propagate_all() -> void:
	for run: int in _profiles:
		var prof: Profile = _profiles[run]
		prof.height.fill(NONE)
		prof.deck.fill(0)
	_heap_h.clear()
	_heap_at.clear()
	var by_upper := {}
	for c in crossings:
		(by_upper.get_or_add(c["upper"], []) as Array).append(c)
	var uppers := by_upper.keys()
	uppers.sort()
	for upper: int in uppers:
		var prof := _profile_of(upper)
		var list: Array = by_upper[upper]
		if _roads.run_has_flag(upper, RoadGeometry.FLAG_BRIDGE):
			# The whole bridge run is one flat deck at its highest crossing.
			var top := NONE
			for c: Dictionary in list:
				top = maxf(top, float(c["base"]) + CLEARANCE_M + DECK_M)
			for k in prof.points.size():
				_raise(prof, k, top)
				prof.deck[k] = 1
			continue
		for c: Dictionary in list:
			var top := float(c["base"]) + CLEARANCE_M + DECK_M
			var lower: int = c["lower"]
			var reach := (
				(_half[lower] + _verge[lower] + DECK_MARGIN_M) / maxf(float(c["sin"]), MIN_SIN)
			)
			var at: float = c["upper_along"]
			for k in prof.points.size():
				if absf(prof.along[k] - at) <= reach:
					_raise(prof, k, top)
					prof.deck[k] = 1
			# The nearest sample always carries the deck (a long segment over the lower road).
			var nearest := clampi(prof.along.bsearch(at), 0, prof.points.size() - 1)
			_raise(prof, nearest, top)
			prof.deck[nearest] = 1
	_spread()
	# Bridge runs reached by a ramp are decks where they are raised.
	for run: int in _profiles:
		if not _roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE):
			continue
		var prof: Profile = _profiles[run]
		for k in prof.points.size():
			if prof.raised(k):
				prof.deck[k] = 1


## Raises sample `k` of `prof` to `h` when higher, queued for spreading when above the ground.
func _raise(prof: Profile, k: int, h: float) -> void:
	# The heights are float32: a raise smaller than EPS_M is none (else a float64 height a hair
	# above its stored copy would be queued again forever).
	if h <= prof.height[k] + EPS_M:
		return
	prof.height[k] = h
	var g := _g(prof, k)
	if h > g:
		_push(h - g, Vector2i(prof.run, k))


## The propagation: the sample highest over the ground first; its height over the ground drops
## by its run's grade per metre to its neighbours (the ramp follows the terrain's own slope
## plus at most the grade, so a ramp is as long as an overpass is high, wherever the road runs
## down a hill), and it shares its height with the runs at its node.
func _spread() -> void:
	while not _heap_h.is_empty():
		var popped := _pop()
		var above: float = popped[0]
		var at: Vector2i = popped[1]
		var prof: Profile = _profiles[at.x]
		var k := at.y
		var h := prof.height[k]
		var g := _g(prof, k)
		if above < h - g - EPS_M:
			continue
		for nb in [k - 1, k + 1]:
			if nb < 0 or nb >= prof.points.size():
				continue
			var drop := prof.grade * absf(prof.along[nb] - prof.along[k])
			_raise(prof, nb, _g(prof, nb) + (h - g) - drop)
		if not prof.sample_vertex.has(k):
			continue
		var point := prof.points[k]
		var key := RoadCurves.key(point)
		for other in _runs_near(Rect2(point, Vector2.ZERO).grow(1.0)):
			if other == at.x or _pinned.has(other) or not _drawn(other) or _skipped(other):
				continue
			var ov := _vertex_of(other, key)
			if ov < 0:
				continue
			var oprof := _profile_of(other)
			_raise(oprof, oprof.vertex_sample[ov], h)
		# The same run through the node again (a loop: its first vertex there shares the height).
		var first := _vertex_of(at.x, key)
		if first >= 0 and prof.vertex_sample[first] != k:
			_raise(prof, prof.vertex_sample[first], h)


## Course vertex of `run` at node `key`, -1 when none (the first; keys cached per run).
func _vertex_of(run: int, key: Vector2i) -> int:
	var keys: Dictionary = _keys.get(run, {})
	if keys.is_empty():
		var course := _courses[run]
		for v in range(course.size() - 1, -1, -1):
			keys[RoadCurves.key(course[v])] = v
		_keys[run] = keys
	return keys.get(key, -1)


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
	for b in prof.filled.size():
		if prof.filled[b] == 0:
			_fill_block(prof, b)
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


static func _box(course: PackedVector2Array) -> Rect2:
	var lo := Vector2.INF
	var hi := -Vector2.INF
	for p in course:
		lo = lo.min(p)
		hi = hi.max(p)
	return Rect2(lo, hi - lo) if lo.x <= hi.x else Rect2()


# --- heap (max on height over the ground, ties by run then sample: deterministic) ---


func _push(h: float, at: Vector2i) -> void:
	_heap_h.append(h)
	_heap_at.append(at)
	var i := _heap_h.size() - 1
	while i > 0:
		var parent := (i - 1) >> 1
		if not _above(i, parent):
			break
		_swap(i, parent)
		i = parent


func _pop() -> Array:
	var top := [_heap_h[0], _heap_at[0]]
	var last := _heap_h.size() - 1
	_swap(0, last)
	_heap_h.resize(last)
	_heap_at.resize(last)
	var i := 0
	while true:
		var l := 2 * i + 1
		var r := l + 1
		var best := i
		if l < last and _above(l, best):
			best = l
		if r < last and _above(r, best):
			best = r
		if best == i:
			break
		_swap(i, best)
		i = best
	return top


func _above(i: int, j: int) -> bool:
	if _heap_h[i] != _heap_h[j]:
		return _heap_h[i] > _heap_h[j]
	if _heap_at[i].x != _heap_at[j].x:
		return _heap_at[i].x < _heap_at[j].x
	return _heap_at[i].y < _heap_at[j].y


func _swap(i: int, j: int) -> void:
	var h := _heap_h[i]
	_heap_h[i] = _heap_h[j]
	_heap_h[j] = h
	var at := _heap_at[i]
	_heap_at[i] = _heap_at[j]
	_heap_at[j] = at
