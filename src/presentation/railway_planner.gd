class_name RailwayPlanner
extends RefCounted
## The railways of a map as drawable geometry (TASK-219b), pure and in metres until the arrays:
## the lines (RailLines) with their height profile (RailProfile), decks, tunnels, and per chunk
## rectangle the track ribbon, cutting slopes, embankments (RailwayMesh). Every width is a number
## of RailStyles.
##
## The works of a line, by priority:
## - tunnel (style flag): nothing is drawn between its two portals;
## - water crossed (WaterNetwork): a deck over it with the clearance and abutments of the river
##   bridges (Bridges / BridgeSites), whatever the tile's flag says (a railway has no fords);
## - a road crossed in a tile flagged as a bridge with no level crossing on record there: the track
##   passes over it, `road_clearance_m` above the terrain (as far as the gradient from the nearest
##   level crossing allows, OVERBRIDGE_MIN_M at least), the road untouched;
## - every other road crossed: at grade, the track lies on the terrain there and the road ribbon,
##   drawn later and lifted higher, over it.
## A line that meets one placed before it (a turnout, a crossing of two railways, a parallel
## track) takes that line's height there.
##
## The whole-map part (`solve`) runs once, on the first worker that asks (guarded by a mutex);
## `plan` only reads it and is safe on any thread.

## Shortest useful headroom of a track over a road; below it the crossing is at grade.
const OVERBRIDGE_MIN_M := 4.5
## A level crossing on record this near is this road's.
const LEVEL_NEAR_M := 40.0
## Deck beyond the lower road's verge.
const DECK_MARGIN_M := 3.0
## Water narrower than this runs through a culvert; two waters closer than this share a deck.
const WATER_MIN_M := 1.5
const WATER_STEP_M := 1.0
const WATER_MERGE_M := 15.0
## A line this close to one placed before it lies at the same height.
const SHARE_M := 5.0
## Samples per box test of the water and road searches.
const BLOCK := 12
const LENGTH_CELL_M := 100.0
## Samples this close to the end of the map count as off it (the terrain ends there).
const MAP_EDGE_M := 1.0


## One line with its height: `points`, `along`, `ground`, `height` (track formation) per sample.
class Track:
	extends RefCounted
	var line: RailLines.Line
	var points := PackedVector2Array()
	var along := PackedFloat32Array()
	## Unit vector to the right of the line per sample.
	var normals := PackedVector2Array()
	var ground := PackedFloat32Array()
	var height := PackedFloat32Array()
	## Per sample: RailStyle.Kind, distance of the tracks from the centre line, half bed width.
	var kinds := PackedByteArray()
	var offset := PackedFloat32Array()
	var half := PackedFloat32Array()
	var box := Rect2()
	## Decks and undrawn stretches (tunnels, the gap of a dismantled line over water) as [from, to]
	## metres along; the samples include their ends.
	var decks: Array[Vector2] = []
	var gaps: Array[Vector2] = []
	## The gaps that are tunnels.
	var tunnels: Array[Vector2] = []

	## Its decks and tunnels: [middle (world units), length, height over the ground (metres)].
	func works(mpu: float) -> Array:
		var out := []
		for spans: Array[Vector2] in [decks, tunnels]:
			for span in spans:
				var k := clampi(along.bsearch((span.x + span.y) * 0.5), 0, points.size() - 1)
				out.append([points[k] / mpu, span.y - span.x, height[k] - ground[k]])
		return out

	func inside(spans: Array[Vector2], s: float) -> bool:
		for span in spans:
			if s > span.x + 0.01 and s < span.y - 0.01:
				return true
		return false


var tracks: Array[Track] = []
var styles: RailStyles
## How long `solve` took and what it found (statistics).
var stats := {}
var _lines: Array[RailLines.Line] = []
var _grid: HexGrid
## Callable(points: PackedVector2Array metres) -> PackedFloat32Array metres.
var _ground := Callable()
var _water: WaterTerrain
var _roads: RoadGeometry
var _courses: Array[PackedVector2Array] = []
## Callable(rect metres) -> PackedInt32Array of road runs.
var _runs_in := Callable()
var _mpu := 1.0
## Vector2i cell of LENGTH_CELL_M -> metres of line (main thread, `length_in`).
var _length := {}
var _solved := false
var _mutex := Mutex.new()
## Vector2i cell -> Array[Vector2i(track, sample)] of the placed tracks.
var _placed := {}
## The decks as RoadStructures reads them.
var _elevation: RoadElevation
var _deck_half := PackedFloat32Array()
var _deck_verge := PackedFloat32Array()


## Main thread (reads the grid, the road courses and the style resource). `ground`: Callable(points
## PackedVector2Array, metres) -> PackedFloat32Array (metres, the drawn frame), thread-safe;
## `water` the drawn water (null: none); `runs_in`: Callable(rect: Rect2 metres) ->
## PackedInt32Array of the road runs near it (invalid: roads are not looked at).
func _init(
	grid: HexGrid, ground: Callable, water: WaterTerrain = null, runs_in := Callable()
) -> void:
	styles = RailStyles.load_default()
	_mpu = MapScale.metres_per_unit
	_lines = RailLines.of(grid)
	_grid = grid
	_ground = ground
	_water = water
	if runs_in.is_valid() and RoadRibbons.active(grid):
		_roads = grid.roads()
		RoadRibbons.styles()
		_courses = RoadRibbons.courses(grid)
		_runs_in = runs_in


func is_empty() -> bool:
	return _lines.is_empty()


## Everything drawn in `rect` (metres, half-open; an interval belongs to its midpoint's rectangle):
## {"track", "concrete", "bank"} arrays as RailwayMesh makes them. `colour` as RoadStructures.build.
func plan(rect: Rect2, colour := Callable()) -> Dictionary:
	solve()
	var made := RailwayMesh.build(self, rect, _ground, _mpu, colour)
	if _elevation != null:
		var decks := RoadStructures.build(
			_elevation, rect, _ground, _deck_half, _deck_verge, _mpu, colour
		)
		for k in 2:
			made["concrete"][k].append_array(decks["concrete"][k])
	return made


## Metres of line in `rect` (metres), within a sample or two; cheap, before the solve.
func length_in(rect: Rect2) -> float:
	if _length.is_empty():
		for line in _lines:
			for p in line.points:
				var cell := Vector2i((p / LENGTH_CELL_M).floor())
				_length[cell] = float(_length.get(cell, 0.0)) + RailLines.STEP_M
	var total := 0.0
	var first := Vector2i((rect.position / LENGTH_CELL_M).floor())
	var last := Vector2i((rect.end / LENGTH_CELL_M).ceil())
	for x in range(first.x, last.x):
		for y in range(first.y, last.y):
			total += float(_length.get(Vector2i(x, y), 0.0))
	return total


## Places every line (once).
func solve() -> void:
	_mutex.lock()
	if not _solved:
		var started := Time.get_ticks_usec()
		for line in _lines:
			_place(line)
		_make_decks()
		_solved = true
		stats["solve_ms"] = (Time.get_ticks_usec() - started) / 1000.0
		print("Railways: %s" % stats)
	_mutex.unlock()


func _place(line: RailLines.Line) -> void:
	var track := Track.new()
	track.line = line
	_find_tunnels(track)
	_find_water(track)
	var roads := _road_crossings(line)
	_find_overbridges(track, roads)
	_sample(track)
	var band := _bands(track, roads)
	var grade := PackedFloat32Array()
	for kind in track.kinds:
		grade.append(styles.class_style(kind).max_grade)
	track.height = RailProfile.solve(
		track.along, track.ground, grade, band[0], band[1], styles.profile_window_m
	)
	_underpasses(track, roads)
	for k in track.points.size():
		var cell := Vector2i((track.points[k] / RailLines.STEP_M).floor())
		(_placed.get_or_add(cell, []) as Array).append(Vector2i(tracks.size(), k))
	tracks.append(track)


# --- works ---


func _find_tunnels(track: Track) -> void:
	var line := track.line
	var from := -1
	for k in line.points.size() + 1:
		var under := k < line.points.size() and line.structures[k] == RailStyle.Structure.TUNNEL
		if under and from < 0:
			from = k
		elif not under and from >= 0:
			var span := Vector2(line.along[from], line.along[k - 1])
			if span.y - span.x > RailLines.STEP_M:
				track.gaps.append(span)
				track.tunnels.append(span)
			from = -1


## Decks over the water the line crosses (gaps on a dismantled line).
func _find_water(track: Track) -> void:
	if _water == null:
		return
	var line := track.line
	var net := _water.network
	var found: Array[Vector2] = []
	for first in range(0, line.points.size() - 1, BLOCK):
		var last := mini(first + BLOCK, line.points.size() - 1)
		var box := Rect2(line.points[first], Vector2.ZERO)
		for k in range(first, last + 1):
			box = box.expand(line.points[k])
		if not _has_water(net, box):
			continue
		var s := line.along[first]
		while s < line.along[last]:
			var k := clampi(line.along.bsearch(s, false), 1, line.points.size() - 1)
			var t := inverse_lerp(line.along[k - 1], line.along[k], s)
			if _water.height_and_dry(line.points[k - 1].lerp(line.points[k], t)).y < 0.5:
				found.append(Vector2(s - WATER_STEP_M * 0.5, s + WATER_STEP_M * 0.5))
			s += WATER_STEP_M
	found.sort()
	var spans: Array[Vector2] = []
	for span in found:
		if not spans.is_empty() and span.x - spans[-1].y < WATER_MERGE_M:
			spans[-1].y = maxf(spans[-1].y, span.y)
		else:
			spans.append(span)
	for span in spans:
		if span.y - span.x < WATER_MIN_M or track.inside(track.tunnels, (span.x + span.y) * 0.5):
			continue
		var deck := Vector2(
			maxf(span.x - FeatureRibbonPlanner.BRIDGE_ABUTMENT_M, 0.0),
			minf(span.y + FeatureRibbonPlanner.BRIDGE_ABUTMENT_M, line.along[-1])
		)
		var gone := _kind_at(line, (span.x + span.y) * 0.5) == RailStyle.Kind.DISMANTLED
		(track.gaps if gone else track.decks).append(deck)


static func _has_water(net: WaterNetwork, box: Rect2) -> bool:
	if not net.reaches_in(box.grow(60.0)).is_empty():
		return true
	for body in net.bodies:
		if body.box.intersects(box, true):
			return true
	return false


static func _kind_at(line: RailLines.Line, s: float) -> int:
	return line.kinds[clampi(line.along.bsearch(s), 0, line.kinds.size() - 1)]


## The drawn roads the line crosses: [[along, half length of the crossing, level: on record or
## road bridge (true) or unknown (false)]], ascending.
func _road_crossings(line: RailLines.Line) -> Array:
	var result := []
	if _roads == null:
		return result
	for first in range(0, line.points.size() - 1, BLOCK):
		var last := mini(first + BLOCK, line.points.size() - 1)
		var box := Rect2(line.points[first], Vector2.ZERO)
		for k in range(first, last + 1):
			box = box.expand(line.points[k])
		for run: int in _runs_in.call(box.grow(1.0)):
			if _roads.run_has_flag(run, RoadGeometry.FLAG_TUNNEL):
				continue
			var course := _courses[run]
			for i in range(1, course.size()):
				if not Rect2(course[i - 1], Vector2.ZERO).expand(course[i]).intersects(box, true):
					continue
				for k in range(first, last):
					var hit: Variant = Geometry2D.segment_intersects_segment(
						line.points[k], line.points[k + 1], course[i - 1], course[i]
					)
					if hit == null:
						continue
					var dir := (line.points[k + 1] - line.points[k]).normalized()
					var side := (course[i] - course[i - 1]).normalized()
					var width := (
						_roads.run_width_m(run, RoadRibbons.styles()) * 0.5
						+ RoadRibbons.verge_m(_roads.run_style(run))
					)
					var s := line.along[k] + line.points[k].distance_to(hit)
					var level := _roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE)
					for at in line.level:
						level = level or absf(at - s) < LEVEL_NEAR_M
					result.append([s, width / maxf(absf(dir.cross(side)), 0.3), level])
	result.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return result


## Decks over the roads the line passes in a bridge tile (see the class comment).
func _find_overbridges(track: Track, roads: Array) -> void:
	var line := track.line
	for road: Array in roads:
		var s: float = road[0]
		var k := clampi(line.along.bsearch(s), 0, line.points.size() - 1)
		if (
			road[2]
			or line.structures[k] != RailStyle.Structure.BRIDGE
			or line.kinds[k] == RailStyle.Kind.DISMANTLED
			or track.inside(track.gaps, s)
		):
			continue
		var room := styles.road_clearance_m
		var grade := styles.class_style(line.kinds[k]).max_grade
		for other: Array in roads:
			if other[2]:
				room = minf(room, absf(float(other[0]) - s) * grade)
		if room < OVERBRIDGE_MIN_M:
			continue
		var reach := float(road[1]) + DECK_MARGIN_M
		var deck := Vector2(maxf(s - reach, 0.0), minf(s + reach, line.along[-1]))
		road.append(room)
		_add_deck(track, deck)


## Adds a deck, joined with the ones it overlaps.
static func _add_deck(track: Track, deck: Vector2) -> void:
	var kept: Array[Vector2] = []
	for other in track.decks:
		if other.y < deck.x - 5.0 or other.x > deck.y + 5.0:
			kept.append(other)
		else:
			deck = Vector2(minf(deck.x, other.x), maxf(deck.y, other.y))
	kept.append(deck)
	kept.sort()
	track.decks = kept


## After the solve: a road under an embankment high enough for it gets its deck too.
func _underpasses(track: Track, roads: Array) -> void:
	for road: Array in roads:
		var s: float = road[0]
		if (
			road.size() > 3
			or road[2]
			or track.inside(track.decks, s)
			or track.inside(track.gaps, s)
		):
			continue
		var k := clampi(track.along.bsearch(s), 0, track.points.size() - 1)
		if track.height[k] - track.ground[k] < OVERBRIDGE_MIN_M:
			continue
		var reach := float(road[1]) + DECK_MARGIN_M
		# From sample to sample: the heights are fixed by now.
		var first := maxi(track.along.bsearch(s - reach, false) - 1, 0)
		var last := mini(track.along.bsearch(s + reach), track.points.size() - 1)
		_add_deck(track, Vector2(track.along[first], track.along[last]))


# --- samples and heights ---


## The samples of a track: the line's plus the ends of its decks and gaps.
func _sample(track: Track) -> void:
	var line := track.line
	var stops := PackedFloat32Array()
	for spans: Array[Vector2] in [track.decks, track.gaps]:
		for span in spans:
			stops.append(span.x)
			stops.append(span.y)
	stops.sort()
	var next := 0
	for k in line.points.size():
		while next < stops.size() and stops[next] < line.along[k] - 0.01:
			if track.along.is_empty() or stops[next] > track.along[-1] + 0.01:
				var t := inverse_lerp(line.along[k - 1], line.along[k], stops[next])
				_append_sample(
					track, line, k, line.points[k - 1].lerp(line.points[k], t), stops[next]
				)
			next += 1
		_append_sample(track, line, k, line.points[k], line.along[k])
	var n := track.points.size()
	track.box = Rect2(track.points[0], Vector2.ZERO)
	for k in n:
		track.box = track.box.expand(track.points[k])
		var dir := (track.points[mini(k + 1, n - 1)] - track.points[maxi(k - 1, 0)]).normalized()
		track.normals.append(Vector2(-dir.y, dir.x))
	track.ground = _ground.call(track.points)
	_end_at_the_map(track)


## Off the map the terrain answers 0 m: such samples take the height of the nearest one on it and
## are not drawn.
func _end_at_the_map(track: Track) -> void:
	var n := track.points.size()
	var on := PackedByteArray()
	on.resize(n)
	for k in n:
		var out_by := track.normals[k].orthogonal() * MAP_EDGE_M
		on[k] = int(_on_map(track.points[k] + out_by) and _on_map(track.points[k] - out_by))
	if on.find(0) < 0 or on.find(1) < 0:
		return
	var first := -1
	for k in n + 1:
		if k < n and on[k] == 0:
			first = k if first < 0 else first
		elif first >= 0:
			for j in range(first, k):
				var before := first > 0 and (k == n or j - first < k - j)
				track.ground[j] = track.ground[first - 1 if before else k]
			track.gaps.append(Vector2(track.along[maxi(first - 1, 0)], track.along[mini(k, n - 1)]))
			first = -1


func _on_map(p: Vector2) -> bool:
	return _grid.has_tile(Hex.from_world(Vector3(p.x, 0.0, p.y) / _mpu, Hex.SIZE))


func _append_sample(track: Track, line: RailLines.Line, k: int, p: Vector2, s: float) -> void:
	track.points.append(p)
	track.along.append(s)
	track.kinds.append(line.kinds[k])
	track.offset.append(styles.track_offset_m(line.kinds[k], line.double[k]))
	track.half.append(styles.half_bed_m(line.kinds[k], line.double[k]))


## The lowest and highest height per sample: the terrain -/+ `max_earthwork_m`, pinned at level
## crossings and at the lines placed before, over the water and the roads on a deck.
func _bands(track: Track, roads: Array) -> Array:
	var lo := PackedFloat32Array()
	var hi := PackedFloat32Array()
	for g in track.ground:
		lo.append(g - styles.max_earthwork_m)
		hi.append(g + styles.max_earthwork_m)
	var high: Array[Vector2] = []
	for road: Array in roads:
		if road.size() > 3:
			high.append(Vector2(road[0], road[3]))
	for road: Array in roads:
		var s: float = road[0]
		var reach := float(road[1])
		var on_ramp := false
		for bridge in high:
			on_ramp = on_ramp or absf(bridge.x - s) < bridge.y / 0.02
		if road.size() > 3 or (on_ramp and not road[2]):
			continue
		for k in track.points.size():
			if absf(track.along[k] - s) <= maxf(reach, RailLines.STEP_M * 0.5):
				lo[k] = track.ground[k]
				hi[k] = track.ground[k]
	for bridge in high:
		for k in track.points.size():
			if track.inside(track.decks, track.along[k]) and absf(track.along[k] - bridge.x) < 25.0:
				lo[k] = track.ground[k] + bridge.y
				hi[k] = maxf(hi[k], lo[k])
	if _water != null:
		_water_bands(track, lo, hi)
	for k in track.points.size():
		var shared := _placed_height(track.points[k])
		if not is_nan(shared):
			lo[k] = shared
			hi[k] = shared
	return [lo, hi]


## A deck over water clears its surface by Bridges.DECK_CLEARANCE_M.
func _water_bands(track: Track, lo: PackedFloat32Array, hi: PackedFloat32Array) -> void:
	for deck in track.decks:
		var level := NAN
		var first := track.along.bsearch(deck.x - 0.02)
		var last := mini(track.along.bsearch(deck.y - 0.02), track.points.size() - 1)
		for k in range(first, last):
			for t: float in [0.0, 0.25, 0.5, 0.75]:
				var p := track.points[k].lerp(track.points[k + 1], t) / _mpu
				var at := _water.water_level_at(p.x, p.y)
				if not is_nan(at):
					level = at * _mpu if is_nan(level) else maxf(level, at * _mpu)
		if is_nan(level):
			continue
		var least := level + Bridges.DECK_CLEARANCE_M + RoadElevation.DECK_M
		for k in range(first, last + 1):
			lo[k] = maxf(lo[k], least)
			hi[k] = maxf(lo[k], minf(hi[k], least + styles.max_earthwork_m))


## The height of a line placed before at `p` (within SHARE_M), NAN without one.
func _placed_height(p: Vector2) -> float:
	var cell := Vector2i((p / RailLines.STEP_M).floor())
	var best := SHARE_M
	var height := NAN
	for x in range(cell.x - 1, cell.x + 2):
		for y in range(cell.y - 1, cell.y + 2):
			for at: Vector2i in _placed.get(Vector2i(x, y), []):
				var other := tracks[at.x]
				for j: int in [at.y, at.y + 1]:
					if j < 1 or j >= other.points.size():
						continue
					var a := other.points[j - 1]
					var b := other.points[j]
					var on := Geometry2D.get_closest_point_to_segment(p, a, b)
					var d := on.distance_to(p)
					if d < best:
						best = d
						var t := a.distance_to(on) / maxf(a.distance_to(b), 1e-6)
						height = lerpf(other.height[j - 1], other.height[j], t)
	return height


## The deck stretches as raised road profiles, for RoadStructures (decks, parapets, piers).
func _make_decks() -> void:
	var profiles: Array[RoadElevation.Profile] = []
	var length := 0.0
	var gaps := 0
	for track in tracks:
		gaps += track.tunnels.size()
		for deck in track.decks:
			var prof := RoadElevation.Profile.new()
			var half := 0.0
			for k in track.points.size():
				if track.along[k] < deck.x - 0.02 or track.along[k] > deck.y + 0.02:
					continue
				prof.points.append(track.points[k])
				prof.along.append(track.along[k])
				prof.ground.append(track.ground[k])
				prof.height.append(track.height[k])
				prof.deck.append(1)
				half = maxf(half, track.half[k])
			if prof.points.size() < 2:
				continue
			prof.run = profiles.size()
			profiles.append(prof)
			_deck_half.append(half)
			_deck_verge.append(0.0)
			length += deck.y - deck.x
	_elevation = RoadElevation.of_profiles(profiles) if not profiles.is_empty() else null
	stats["decks"] = profiles.size()
	stats["deck_m"] = length
	stats["tunnels"] = gaps
	stats["lines"] = tracks.size()
	_measure()


## Statistics: kilometres of line, its decks and tunnels (Track.works), the highest embankment and
## the deepest cutting (metres) and where they are (world units).
func _measure() -> void:
	var km := 0.0
	var works := []
	var fill := 0.0
	var cut := 0.0
	for track in tracks:
		km += track.along[-1] / 1000.0
		for k in track.points.size():
			if (
				track.inside(track.decks, track.along[k])
				or track.inside(track.gaps, track.along[k])
			):
				continue
			var over := track.height[k] - track.ground[k]
			if over > fill:
				fill = over
				stats["fill_at"] = track.points[k] / _mpu
			if -over > cut:
				cut = -over
				stats["cut_at"] = track.points[k] / _mpu
		for work: Array in track.works(_mpu):
			works.append(work)
	stats["km"] = km
	stats["works"] = works
	stats["fill_m"] = fill
	stats["cut_m"] = cut
