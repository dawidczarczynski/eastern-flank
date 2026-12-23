class_name RoadEarthworks
extends RefCounted
## The earth under the raised roads (TASK-301) from their height profile (RoadElevation): per
## sample of an embankment the foot of its slope on both sides. Made once per map, on a worker, and
## read by everything that has to know where that earth is: the embankment mesh (RoadStructures),
## the plants kept off it (`footprints`, FeatureRibbonPlanner.set_footprints), the road furniture
## that stands on it (`height_at`) or would be buried by it (`height_over`).
##
## A slope falls 1 : SLOPE from the edge of the road's verge to the terrain. Next to another raised
## road it ends halfway instead: roads at most SHARED_GAP_M apart stand on one embankment, flat
## between them; the wider the gap, the deeper the hollow, down to the plain meeting line of the
## two slopes at APART_GAP_M. Both roads find the same meeting line, so the two halves close.
##
## Pure (the ground is a callable), deterministic, any thread; metres. Look values, not balance
## data.

## Side slope: horizontal metres per metre of height.
const SLOPE := 1.5
## A foot on the terrain lies this far under it.
const FOOT_SINK_M := 0.3
## The top lies this far under the ribbon.
const TOP_SINK_M := 0.03
## Gap between the verges of two raised roads: up to the first one embankment, from the second on
## two.
const SHARED_GAP_M := 14.0
const APART_GAP_M := 24.0
## Two roads share earth only when they run side by side: the cosine of the angle between them where
## sharing begins and where it is full.
const SIDE_BY_SIDE := Vector2(0.8, 0.95)
## The two halves of a shared embankment reach this far past their meeting line.
const OVERLAP_M := 0.15
## A course nearer than this (metres) is the next run of the same road, not a neighbour.
const SAME_ROAD_M := 1.0
## No bank half width (carriageway and verge) is wider than this.
const WIDEST_M := 12.0
## Longest piece of a footprint, metres.
const FOOTPRINT_STEP_M := 10.0
## Cell of the indexes, metres.
const CELL_M := 32.0
const NO_FOOT := Vector3(NAN, NAN, NAN)


## The slopes of one run.
class Bank:
	extends RefCounted
	var profile: RoadElevation.Profile
	## Half width of the top.
	var half := 0.0
	## Unit vector to the right of the road at each sample.
	var normals := PackedVector2Array()
	## Height of the road surface at each sample (never under the ground).
	var top := PackedFloat32Array()
	## Per sample the left and the right foot (x, height, z); NO_FOOT off the embankments.
	var feet := PackedVector3Array()
	## Per foot 1 when it lies on earth shared with a neighbour, not on the terrain.
	var shared := PackedByteArray()

	## Whether the interval ending at sample `k` is embankment.
	func is_bank(k: int) -> bool:
		return (
			(profile.raised(k - 1) or profile.raised(k))
			and not (profile.deck[k - 1] == 1 and profile.deck[k] == 1)
		)


var _elevation: RoadElevation
var _banks := {}
## Vector2i cell -> PackedInt32Array of (run, end sample) of the embankment intervals whose
## footprint touches it.
var _cells := {}


## The earthworks of `elevation` (null: none). `ground`: Callable(points: PackedVector2Array) ->
## PackedFloat32Array, asked twice; `half` / `verge`: per run carriageway half width and verge.
static func of(
	elevation: RoadElevation, ground: Callable, half: PackedFloat32Array, verge: PackedFloat32Array
) -> RoadEarthworks:
	var made := RoadEarthworks.new()
	if elevation == null:
		return made
	made._elevation = elevation
	for run in elevation.raised_runs():
		var bank := _bank(elevation.profile(run), half[run] + verge[run])
		for k in range(1, bank.top.size()):
			if bank.is_bank(k):
				made._banks[run] = bank
				break
	made._make_feet(ground)
	made._index()
	return made


func is_empty() -> bool:
	return _banks.is_empty()


## The slopes of `run`, null when it has no embankment.
func bank(run: int) -> Bank:
	return _banks.get(run)


## The ground the embankments cover as FeatureRibbonPlanner takes it (world units): per stretch a
## line between the feet with half their distance, as the plan of a ribbon.
func footprints(mpu: float) -> Dictionary:
	var lines: Array[PackedVector2Array] = []
	var halves: Array[PackedFloat32Array] = []
	for run: int in _banks:
		var b: Bank = _banks[run]
		var open := false
		var from := 0
		for k in range(1, b.top.size()):
			if not b.is_bank(k):
				open = false
				continue
			if not open:
				open = true
				lines.append(PackedVector2Array())
				halves.append(PackedFloat32Array())
				_add_width(lines, halves, b, k - 1, mpu)
				from = k - 1
			# Pieces of FOOTPRINT_STEP_M are enough: each takes the wider of its two ends.
			var last := k == b.top.size() - 1 or not b.is_bank(k + 1)
			if last or b.profile.along[k + 1] - b.profile.along[from] > FOOTPRINT_STEP_M:
				_add_width(lines, halves, b, k, mpu)
				from = k
	return {"lines": lines, "half_widths": halves, "discs": PackedVector3Array()}


## Adds the ground between the feet of `b` at sample `k` to the last line.
static func _add_width(
	lines: Array[PackedVector2Array], halves: Array[PackedFloat32Array], b: Bank, k: int, mpu: float
) -> void:
	var left := Vector2(b.feet[2 * k].x, b.feet[2 * k].z)
	var right := Vector2(b.feet[2 * k + 1].x, b.feet[2 * k + 1].z)
	lines[-1].append((left + right) * 0.5 / mpu)
	halves[-1].append(left.distance_to(right) * 0.5 / mpu)


## Height of the earth of `run` at `s` metres along it and `offset` metres beside its centreline,
## `side` +1 left, -1 right (as the road furniture counts); RoadElevation.NONE where the run is not
## on an embankment there or the point lies past the foot of its slope.
func height_at(run: int, s: float, side: int, offset: float) -> float:
	var b: Bank = _banks.get(run)
	if b == null:
		return RoadElevation.NONE
	var along := b.profile.along
	var k := clampi(along.bsearch(s), 1, along.size() - 1)
	if not b.is_bank(k):
		return RoadElevation.NONE
	var t := clampf((s - along[k - 1]) / maxf(along[k] - along[k - 1], 1e-6), 0.0, 1.0)
	return _across(b, k, t, 0 if side > 0 else 1, offset)


## Metres the road surface of `run` lies above the terrain at `s` metres along it (0: at grade).
func raise_at(run: int, s: float) -> float:
	var prof: RoadElevation.Profile = _elevation.profile(run) if _elevation != null else null
	if prof == null:
		return 0.0
	var k := clampi(prof.along.bsearch(s), 1, prof.along.size() - 1)
	if not (prof.raised(k - 1) or prof.raised(k)):
		return 0.0
	var t := (s - prof.along[k - 1]) / maxf(prof.along[k] - prof.along[k - 1], 1e-6)
	return maxf(prof.height_at(s) - lerpf(prof.ground[k - 1], prof.ground[k], t), 0.0)


## The raised runs.
func runs() -> PackedInt32Array:
	return _elevation.raised_runs() if _elevation != null else PackedInt32Array()


## The stretches of `run` on a deck: (from, to) in metres along it.
func deck_spans(run: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var prof: RoadElevation.Profile = _elevation.profile(run) if _elevation != null else null
	if prof == null:
		return result
	var open := false
	for k in range(1, prof.along.size()):
		var deck := (
			prof.deck[k - 1] == 1 and prof.deck[k] == 1 and (prof.raised(k - 1) or prof.raised(k))
		)
		if deck and open:
			result[-1].y = prof.along[k]
		elif deck:
			result.append(Vector2(prof.along[k - 1], prof.along[k]))
		open = deck
	return result


## Height of the highest embankment over `point`, except run `except`'s; RoadElevation.NONE where
## there is none.
func height_over(point: Vector2, except := -1) -> float:
	return cover(point, except).x


## (height of the highest embankment over `point`, except run `except`'s, metres of earth between
## the terrain and it there); (RoadElevation.NONE, 0) where there is none.
func cover(point: Vector2, except := -1) -> Vector2:
	var best := Vector2(RoadElevation.NONE, 0.0)
	var entries: PackedInt32Array = _cells.get(
		Vector2i((point / CELL_M).floor()), PackedInt32Array()
	)
	for n in range(0, entries.size(), 2):
		if entries[n] == except:
			continue
		var b: Bank = _banks[entries[n]]
		var k := entries[n + 1]
		var a := b.profile.points[k - 1]
		var ab := b.profile.points[k] - a
		var t := (point - a).dot(ab) / maxf(ab.length_squared(), 1e-9)
		if t < -0.01 or t > 1.01:
			continue
		t = clampf(t, 0.0, 1.0)
		var beside := (point - a - ab * t).dot(b.normals[k - 1].lerp(b.normals[k], t))
		var side := 0 if beside < 0.0 else 1
		var height := _across(b, k, t, side, absf(beside))
		if height > best.x:
			var ground := lerpf(b.profile.ground[k - 1], b.profile.ground[k], t)
			if b.shared[2 * k + side] == 0:
				# On a hillside the terrain at the foot is another than under the road.
				var foot := b.feet[2 * k + side]
				var reach := Vector2(foot.x, foot.z).distance_to(b.profile.points[k])
				var share := clampf(absf(beside) / maxf(reach, 1e-3), 0.0, 1.0)
				ground = lerpf(ground, foot.y + FOOT_SINK_M, share)
			best = Vector2(height, height - ground)
	return best


## Height of the interval ending at sample `k` of `b`, `t` of the way along it, `offset` metres to
## side `side` (0 left, 1 right); NONE past the foot.
static func _across(b: Bank, k: int, t: float, side: int, offset: float) -> float:
	var top := lerpf(b.top[k - 1], b.top[k], t)
	if offset <= b.half:
		return top
	var foot := b.feet[2 * (k - 1) + side].lerp(b.feet[2 * k + side], t)
	var reach := Vector2(foot.x, foot.z).distance_to(
		b.profile.points[k - 1].lerp(b.profile.points[k], t)
	)
	if offset >= reach:
		return RoadElevation.NONE
	return lerpf(top, foot.y, (offset - b.half) / maxf(reach - b.half, 1e-3))


static func _bank(prof: RoadElevation.Profile, half: float) -> Bank:
	var made := Bank.new()
	made.profile = prof
	made.half = half
	made.normals = normals_of(prof.points)
	made.top = tops_of(prof)
	made.feet.resize(2 * prof.points.size())
	made.feet.fill(NO_FOOT)
	made.shared.resize(2 * prof.points.size())
	return made


## Unit vectors to the right of the course at its points.
static func normals_of(points: PackedVector2Array) -> PackedVector2Array:
	var n := points.size()
	var normals := PackedVector2Array()
	normals.resize(n)
	for k in n:
		var t := (points[mini(k + 1, n - 1)] - points[maxi(k - 1, 0)]).normalized()
		normals[k] = Vector2(-t.y, t.x)
	return normals


## The heights the road surface really has (never under the ground).
static func tops_of(prof: RoadElevation.Profile) -> PackedFloat32Array:
	var top := PackedFloat32Array()
	top.resize(prof.points.size())
	for k in top.size():
		top[k] = maxf(prof.height[k], prof.ground[k])
	return top


func _make_feet(ground: Callable) -> void:
	var at: Array[Vector2i] = []
	var edges := PackedVector2Array()
	for run: int in _banks:
		var b: Bank = _banks[run]
		var n := b.top.size()
		for k in n:
			if (k > 0 and b.is_bank(k)) or (k < n - 1 and b.is_bank(k + 1)):
				at.append(Vector2i(run, k))
				edges.append(b.profile.points[k] - b.normals[k] * b.half)
				edges.append(b.profile.points[k] + b.normals[k] * b.half)
	if at.is_empty():
		return
	var under: PackedFloat32Array = ground.call(edges)
	var courses := _course_cells()
	var toes := PackedVector2Array()
	var toe_of := PackedInt32Array()
	for i in edges.size():
		var b: Bank = _banks[at[i >> 1].x]
		var k := at[i >> 1].y
		var outwards := b.normals[k] * (-1.0 if i % 2 == 0 else 1.0)
		var foot := _meeting(courses, at[i >> 1].x, k, outwards)
		if not is_nan(foot.x):
			b.feet[2 * k + i % 2] = foot
			b.shared[2 * k + i % 2] = 1
			continue
		toes.append(edges[i] + outwards * SLOPE * maxf(b.top[k] - under[i], 0.0))
		toe_of.append(i)
	var toe_ground: PackedFloat32Array = ground.call(toes)
	for n in toes.size():
		var i := toe_of[n]
		var b: Bank = _banks[at[i >> 1].x]
		b.feet[2 * at[i >> 1].y + i % 2] = Vector3(
			toes[n].x, toe_ground[n] - FOOT_SINK_M, toes[n].y
		)


## Vector2i cell -> PackedInt32Array of (run, end sample) of the embankment intervals near it.
func _course_cells() -> Dictionary:
	var cells := {}
	for run: int in _banks:
		var b: Bank = _banks[run]
		for k in range(1, b.top.size()):
			if b.is_bank(k):
				var box := Rect2(b.profile.points[k - 1], Vector2.ZERO)
				_enter(cells, box.expand(b.profile.points[k]), run, k)
	return cells


static func _enter(cells: Dictionary, box: Rect2, run: int, k: int) -> void:
	var first := Vector2i((box.position / CELL_M).floor())
	var last := Vector2i((box.end / CELL_M).floor())
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			var entries: PackedInt32Array = cells.get(Vector2i(x, y), PackedInt32Array())
			entries.append(run)
			entries.append(k)
			cells[Vector2i(x, y)] = entries


## Where the slope of `run` at sample `k` towards `outwards` meets the earth of a raised road
## beside it, NO_FOOT when it runs down to the terrain.
func _meeting(courses: Dictionary, run: int, k: int, outwards: Vector2) -> Vector3:
	var own: Bank = _banks[run]
	var from := own.profile.points[k]
	var reach := outwards * (own.half + APART_GAP_M + WIDEST_M)
	var box := Rect2(from, Vector2.ZERO).expand(from + reach)
	var first := Vector2i((box.position / CELL_M).floor())
	var last := Vector2i((box.end / CELL_M).floor())
	var nearest := 1.0
	var beside: Bank = null
	var cosine := 0.0
	var height := 0.0
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			var entries: PackedInt32Array = courses.get(Vector2i(x, y), PackedInt32Array())
			for n in range(0, entries.size(), 2):
				if entries[n] == run:
					continue
				var b: Bank = _banks[entries[n]]
				var j := entries[n + 1]
				var a := b.profile.points[j - 1]
				var along := b.profile.points[j] - a
				var across := reach.cross(along)
				if absf(across) < 1e-6:
					continue
				var t := (a - from).cross(along) / across
				var u := (a - from).cross(reach) / across
				if t < 0.0 or t >= nearest or u < 0.0 or u > 1.0:
					continue
				nearest = t
				beside = b
				cosine = absf(across) / (reach.length() * along.length())
				height = lerpf(b.top[j - 1], b.top[j], u)
	if beside == null:
		return NO_FOOT
	var distance := nearest * reach.length()
	var gap := distance - own.half - beside.half / maxf(cosine, 0.1)
	var share := (
		(1.0 - smoothstep(SHARED_GAP_M, APART_GAP_M, gap))
		* smoothstep(SIDE_BY_SIDE.x, SIDE_BY_SIDE.y, cosine)
	)
	if distance < SAME_ROAD_M or gap <= 0.0 or share <= 0.0:
		return NO_FOOT
	# The two slopes meet `out` metres from the edge; a road low on the other's slope is not
	# buried: the slope ends at its edge.
	var top := own.top[k]
	var out := clampf((gap + SLOPE * (top - height)) * 0.5, 0.0, gap)
	var level := lerpf(top, height, out / gap)
	var hollow := minf(top - out / SLOPE, level) if out < gap else height
	var at := from + outwards * (own.half + minf(out + OVERLAP_M, gap))
	return Vector3(at.x, lerpf(hollow, level, share) - TOP_SINK_M, at.y)


## Fills `_cells`.
func _index() -> void:
	for run: int in _banks:
		var b: Bank = _banks[run]
		for k in range(1, b.top.size()):
			if not b.is_bank(k):
				continue
			var box := Rect2(b.profile.points[k], Vector2.ZERO)
			for i in range(2 * (k - 1), 2 * (k + 1)):
				box = box.expand(Vector2(b.feet[i].x, b.feet[i].z))
			_enter(_cells, box, run, k)
