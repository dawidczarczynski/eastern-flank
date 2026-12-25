# gdlint: disable=max-file-lines
class_name RailwayPlanner
extends RefCounted
## The railways of a map as drawable geometry (TASK-219b), pure and in metres until the arrays:
## the lines (RailLines) with their height profile (RailProfile), decks, tunnels, and per chunk
## rectangle the track ribbon, cutting slopes, embankments (RailwayMesh). Every width is a number
## of RailStyles.
##
## The works of a line, by priority:
## - bridges of a real line (RailLines.Line.exact, TASK-305): a deck exactly as long as in the data
##   (longer only where the drawn water is wider); over a road or another railway the track passes
##   `road_clearance_m` above the ground;
## - tunnel (style flag): nothing is drawn between its two portals;
## - water crossed (WaterNetwork): a deck over it with the clearance and abutments of the river
##   bridges (Bridges / BridgeSites), whatever the tile's flag says (a railway has no fords);
## - a road crossed in a tile flagged as a bridge with no level crossing on record there: the track
##   passes over it, `road_clearance_m` above the terrain (as far as the gradient from the nearest
##   level crossing allows, OVERBRIDGE_MIN_M at least), the road untouched;
## - a road that is a bridge itself: it passes over the track (RoadElevation asks `under_course`),
##   which keeps its height;
## - every other road crossed: at grade, the track lies on the terrain there and the road ribbon,
##   drawn later and lifted higher, over it.
## A line that meets one placed before it (a turnout, a crossing of two railways, a parallel
## track) takes that line's height there, unless one of them is on a bridge. Real tracks side by
## side also share one bed: no slope between them, their edges meet in the middle (`_join_beds`);
## a little farther apart they share the floor of their cutting (RailwaySharedEarth).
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
## Real tracks: beds this close (metres between their edges) lie at one height, and those closer
## than the second number are one surface. The bed never gets narrower than its ballast.
const SHARE_GAP_M := 2.5
const JOIN_GAP_M := 2.0
## Real tracks whose middles are closer than this run into each other (a turnout): not side by side.
const MERGED_M := 1.0
## A sample of another track counts as beside a point at most this far ahead of or behind it.
const ALONGSIDE_M := 6.0
## Cells that tell quickly that no other track is near (`_busy`).
const BUSY_CELL_M := 40.0
## Samples per bounding box of a track (Track.blocks).
const TRACK_BLOCK := 16
const EDGE_CELL_M := 100.0
## `_thin`: the longest interval it makes, and what a dropped sample may be off (metres).
const THIN_LENGTH_M := 40.0
const THIN_M := 0.05
const THIN_GROUND_M := 0.1
## Steepest climb from a level crossing (or a crossed track) up to a real bridge near it.
const BRIDGE_GRADE := 0.05
## Bridges up to this length are level (`_level_decks`), with a level run of the second before them.
const LEVEL_DECK_M := 80.0
const DECK_RUN_M := 25.0
## Under a real bridge a service road or farm track and a footpath (RoadStyles class ids) need less
## headroom than a road, metres.
const LOW_CLEARANCE_M := {5: 4.5, 6: 3.5}
## Samples per box test of the water and road searches.
const BLOCK := 12
const LENGTH_CELL_M := 100.0
## Samples this close to the end of the map count as off it (the terrain ends there).
const MAP_EDGE_M := 1.0


## One line with its height: `points`, `along`, `ground`, `height` (track formation) per sample.
class Track:
	extends RefCounted
	const NO_MEET := Vector3(INF, 0.0, 0.0)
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
	## Per sample whether another bed adjoins on the left (1) and the right (2).
	var beside := PackedByteArray()
	var box := Rect2()
	## Bounds of the samples n * TRACK_BLOCK .. (n + 1) * TRACK_BLOCK (both included).
	var blocks: Array[Rect2] = []
	## Decks and undrawn stretches (tunnels, the gap of a dismantled line over water) as [from, to]
	## metres along; the samples include their ends.
	var decks: Array[Vector2] = []
	var gaps: Array[Vector2] = []
	## The gaps that are tunnels.
	var tunnels: Array[Vector2] = []
	## Per sample the metres a slope may reach from the bed's edge on the left and on the right
	## (RailwayEarthworks: buildings); empty: as far as it needs.
	var room := PackedFloat32Array()
	## Per sample and side (2 k + side) where its earth meets that of the next track
	## (RailwaySharedEarth): (metres from the bed's edge, height there, terrain there), NO_MEET
	## where it has its own slope; empty: nowhere.
	var meet := PackedVector3Array()
	## The roads that cross it, as `_road_crossings` gives them (without the bridges over it).
	var roads := []

	## Whether its earth goes on to the next track's on `side`, before any building in the way.
	func meets(k: int, side: int) -> bool:
		if meet.is_empty() or not is_finite(meet[2 * k + side].x):
			return false
		return meet[2 * k + side].x <= room_at(k, side)

	func room_at(k: int, side: int) -> float:
		return INF if room.is_empty() else room[2 * k + side]

	func limit_room(k: int, side: int, metres: float) -> void:
		if room.is_empty():
			room.resize(2 * points.size())
			room.fill(INF)
		room[2 * k + side] = minf(room[2 * k + side], maxf(metres, 0.0))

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
## The buildings the slopes give way to (null: none), set before the solve, and after it the indices
## of those that stood on a slope, ascending.
var buildings: BuildingFootprints
var in_the_way := PackedInt32Array()
var _footprints := {}
var _lines: Array[RailLines.Line] = []
var _grid: HexGrid
## Callable(points: PackedVector2Array metres) -> PackedFloat32Array metres.
var _ground := Callable()
var _water: WaterTerrain
var _roads: RoadGeometry
var _courses: Array[PackedVector2Array] = []
var _road_widths: RoadDrawnWidths
## Callable(rect metres) -> PackedInt32Array of road runs.
var _runs_in := Callable()
## Callable(run: int) -> bool: a road bridge that RoadElevation lifts over the rails
## (`under_course`).
var _rises := Callable()
var _mpu := 1.0
## Vector2i cell of LENGTH_CELL_M -> metres of line (main thread, `length_in`).
var _length := {}
var _solved := false
var _mutex := Mutex.new()
## Vector2i cell -> Array[Vector2i(track, sample)] of the placed tracks.
var _placed := {}
## [track, sample, track placed before, its sample] where the first lies in the bed of the second.
var _merged := []
## Vector2i cell of BUSY_CELL_M within a step of a placed track -> true.
var _busy := {}
## Vector2i cell of EDGE_CELL_M -> whether it lies on the map, a tile away from its edge.
var _inland := {}
## The decks as RoadStructures reads them.
var _elevation: RoadElevation
## Bounds of the lines (`_box_of`).
var _boxes: Array[Rect2] = []
var _deck_half := PackedFloat32Array()
var _deck_verge := PackedFloat32Array()


## Main thread (reads the grid, the road courses and the style resource). `ground`: Callable(points
## PackedVector2Array, metres) -> PackedFloat32Array (metres, the drawn frame), thread-safe;
## `water` the drawn water (null: none); `runs_in`: Callable(rect: Rect2 metres) ->
## PackedInt32Array of the road runs near it (invalid: roads are not looked at); `rises`:
## Callable(run: int) -> bool, the road bridges that pass over the rails, which then keep their
## height (invalid: such a road is crossed at grade).
func _init(
	grid: HexGrid,
	ground: Callable,
	water: WaterTerrain = null,
	runs_in := Callable(),
	rises := Callable()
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
		_road_widths = RoadDrawnWidths.of(grid)
		_runs_in = runs_in
		_rises = rises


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
		var before := Time.get_ticks_usec()
		RailwaySharedEarth.share(self, _placed, _merged)
		_merged.clear()
		stats["shared_ms"] = (Time.get_ticks_usec() - before) / 1000.0
		for track in tracks:
			if track.line.exact:
				_thin(track)
		var placed := Time.get_ticks_usec()
		_footprints = RailwayEarthworks.make(self, _mpu)
		stats["footprint_ms"] = (Time.get_ticks_usec() - placed) / 1000.0
		stats["in_the_way"] = in_the_way.size()
		_solved = true
		stats["solve_ms"] = (Time.get_ticks_usec() - started) / 1000.0
		print("Railways: %s" % stats)
	_mutex.unlock()


## Heights of the ground at `points` (metres), any thread.
func ground_at(points: PackedVector2Array) -> PackedFloat32Array:
	return _ground.call(points)


## The road runs near `rect` as [course, carriageway half width with its verge] (metres).
func roads_near(rect: Rect2) -> Array:
	var result := []
	if _roads == null:
		return result
	for run: int in _runs_in.call(rect):
		if _roads.run_has_flag(run, RoadGeometry.FLAG_TUNNEL):
			continue
		var verge := RoadRibbons.verge_m(_roads.run_style(run))
		result.append([_courses[run], road_half_m(run) + verge])
	return result


func road_half_m(run: int) -> float:
	return _road_widths.half(run)


## The half width of road `run` as it is drawn beside `p` (metres).
func road_half_beside_m(run: int, p: Vector2) -> float:
	return _road_widths.half_beside(run, p)


func road_class(run: int) -> int:
	return _roads.run_classes[run]


func road_is_bridge(run: int) -> bool:
	return _roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE)


## The ground under the cuttings and embankments as FeatureRibbonPlanner.set_footprints takes it.
func footprints() -> Dictionary:
	solve()
	return _footprints


## Where a road course (metres) passes over the rails, for RoadElevation: [point, metres along the
## course, sine of the angle, height of the track]. Not where the track is itself on a deck or in a
## tunnel.
func under_course(course: PackedVector2Array) -> Array:
	solve()
	var hits := []
	if course.size() < 2:
		return hits
	var box := Rect2(course[0], Vector2.ZERO)
	for p in course:
		box = box.expand(p)
	for track in tracks:
		if not track.box.grow(0.5).intersects(box, true):
			continue
		for b in track.blocks.size():
			if not track.blocks[b].grow(0.5).intersects(box, true):
				continue
			var first := b * TRACK_BLOCK + 1
			for k in range(first, mini(first + TRACK_BLOCK, track.points.size())):
				_cross(track, k, course, hits)
	return hits


static func _cross(track: Track, k: int, course: PackedVector2Array, hits: Array) -> void:
	var a := track.points[k - 1]
	var b := track.points[k]
	var total := 0.0
	for i in range(1, course.size()):
		var hit: Variant = Geometry2D.segment_intersects_segment(a, b, course[i - 1], course[i])
		if hit != null:
			var t := a.distance_to(hit) / maxf(a.distance_to(b), 1e-6)
			var s := lerpf(track.along[k - 1], track.along[k], t)
			if not (track.inside(track.decks, s) or track.inside(track.gaps, s)):
				var sine := absf(
					(b - a).normalized().cross((course[i] - course[i - 1]).normalized())
				)
				var height := lerpf(track.height[k - 1], track.height[k], t)
				hits.append([hit, total + course[i - 1].distance_to(hit), sine, height])
		total += course[i - 1].distance_to(course[i])


func _place(line: RailLines.Line) -> void:
	var track := Track.new()
	track.line = line
	_find_tunnels(track)
	_find_bridges(track)
	_find_water(track)
	var roads := _road_crossings(line)
	track.roads = roads.duplicate()  # the entries are shared: they learn of the overbridges
	_find_rails_below(track, roads)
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
		if line.exact:
			for out_by: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
				var near := track.points[k] + out_by * 2.0 * RailLines.STEP_M
				_busy[Vector2i((near / BUSY_CELL_M).floor())] = true
	tracks.append(track)


# --- works ---


## The bridges of a real line; a dismantled one is a gap.
func _find_bridges(track: Track) -> void:
	var line := track.line
	for span in line.spans:
		if int(span.z) == RailStyle.Structure.BRIDGE:
			var gone := _kind_at(line, (span.x + span.y) * 0.5) == RailStyle.Kind.DISMANTLED
			(track.gaps if gone else track.decks).append(Vector2(span.x, span.y))


## The other railways a bridge of a real line passes over, as roads to clear (`_road_crossings`).
func _find_rails_below(track: Track, roads: Array) -> void:
	var line := track.line
	if track.decks.is_empty() or not line.exact:
		return
	for deck in track.decks:
		var first := clampi(line.along.bsearch(deck.x, false) - 1, 0, line.points.size() - 2)
		var last := clampi(line.along.bsearch(deck.y), first + 1, line.points.size() - 1)
		var box := Rect2(line.points[first], Vector2.ZERO)
		for k in range(first, last + 1):
			box = box.expand(line.points[k])
		for n in _lines.size():
			var other := _lines[n]
			if other == line or not _box_of(n).intersects(box, true):
				continue
			for j in range(1, other.points.size()):
				var a := other.points[j - 1]
				var b := other.points[j]
				if not box.intersects(Rect2(a, Vector2.ZERO).expand(b), true):
					continue
				for k in range(first, last):
					var hit: Variant = Geometry2D.segment_intersects_segment(
						line.points[k], line.points[k + 1], a, b
					)
					if hit == null:
						continue
					var s := line.along[k] + line.points[k].distance_to(hit)
					var there := other.along[j - 1] + a.distance_to(hit)
					if s > deck.x and s < deck.y and not _on_bridge(other, there):
						var half := styles.half_bed_m(other.kinds[j], other.double[j])
						roads.append([s, half, false, styles.road_clearance_m, false])
	roads.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])


static func _on_bridge(line: RailLines.Line, s: float) -> bool:
	for span in line.spans:
		if int(span.z) == RailStyle.Structure.BRIDGE and s >= span.x and s <= span.y:
			return true
	return false


func _box_of(n: int) -> Rect2:
	while _boxes.size() <= n:
		var points := _lines[_boxes.size()].points
		var box := Rect2(points[0], Vector2.ZERO)
		for p in points:
			box = box.expand(p)
		_boxes.append(box)
	return _boxes[n]


func _find_tunnels(track: Track) -> void:
	var line := track.line
	if line.exact:
		for span in line.spans:
			if int(span.z) == RailStyle.Structure.TUNNEL and span.y - span.x > RailLines.STEP_M:
				track.gaps.append(Vector2(span.x, span.y))
				track.tunnels.append(Vector2(span.x, span.y))
		return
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
		var wider := false
		for spans_at: Array[Vector2] in [track.decks, track.gaps]:
			for i in spans_at.size():
				if span.x < spans_at[i].y and span.y > spans_at[i].x and line.exact:
					# The water under a real bridge: the deck is only as long as it must be.
					spans_at[i].x = minf(spans_at[i].x, span.x)
					spans_at[i].y = maxf(spans_at[i].y, span.y)
					wider = true
		if wider:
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
## road bridge (true) or unknown (false), the track's height over it on a bridge, whether the track
## passes over it (`_find_overbridges`), road run, its direction there]], ascending.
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
						_road_widths.half_beside(run, hit)
						+ RoadRibbons.verge_m(_roads.run_style(run))
					)
					var s := line.along[k] + line.points[k].distance_to(hit)
					var level := _roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE)
					if level and _rises.is_valid() and _rises.call(run) and not _on_bridge(line, s):
						continue
					for at in line.level:
						level = level or absf(at - s) < LEVEL_NEAR_M
					var room := styles.road_clearance_m
					if line.exact:
						room = LOW_CLEARANCE_M.get(_roads.run_classes[run], room)
					var reach := width / maxf(absf(dir.cross(side)), 0.3)
					result.append([s, reach, level, room, false, run, side])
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
		if line.exact and not track.inside(track.decks, s):
			continue
		var room: float = road[3]
		var grade := styles.class_style(line.kinds[k]).max_grade
		if line.exact:
			grade = maxf(grade, BRIDGE_GRADE)
		for other: Array in roads:
			if other[2]:
				room = minf(room, absf(float(other[0]) - s) * grade)
		if room < minf(OVERBRIDGE_MIN_M, road[3]):
			continue
		road[3] = room
		road[4] = true
		if line.exact:
			continue
		var reach := float(road[1]) + DECK_MARGIN_M
		var deck := Vector2(maxf(s - reach, 0.0), minf(s + reach, line.along[-1]))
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
		if road[4] or road[2] or track.inside(track.decks, s) or track.inside(track.gaps, s):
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
	_make_blocks(track)
	track.ground = _ground.call(track.points)
	_end_at_the_map(track)


static func _make_blocks(track: Track) -> void:
	track.blocks.clear()
	for k in track.points.size():
		if k > 0:
			track.blocks[-1] = track.blocks[-1].expand(track.points[k])
		if k % TRACK_BLOCK == 0 and k + 1 < track.points.size():
			track.blocks.append(Rect2(track.points[k], Vector2.ZERO))


## Drops the samples of a placed track that the straight line between their neighbours replaces: on
## even ground a yard's kilometres of track need a third of the triangles.
func _thin(track: Track) -> void:
	var n := track.points.size()
	var stops := {}
	for spans: Array[Vector2] in [track.decks, track.gaps]:
		for span in spans:
			for s: float in [span.x, span.y]:
				var at := track.along.bsearch(s - 0.02)
				for k in range(maxi(at - 1, 0), mini(at + 2, n)):
					stops[k] = true
	var kept := PackedInt32Array([0])
	for k in range(1, n - 1):
		if (
			stops.has(k)
			or track.along[k + 1] - track.along[kept[-1]] > THIN_LENGTH_M
			or not _is_straight(track, kept[-1], k + 1)
		):
			kept.append(k)
	if n > 1:
		kept.append(n - 1)
	if kept.size() == n:
		return
	for name: StringName in [
		&"points",
		&"along",
		&"normals",
		&"ground",
		&"height",
		&"kinds",
		&"offset",
		&"half",
		&"beside"
	]:
		var values: Variant = track.get(name)
		for i in kept.size():
			values[i] = values[kept[i]]
		values.resize(kept.size())
		track.set(name, values)
	if not track.meet.is_empty():
		var meet := PackedVector3Array()
		for k in kept:
			meet.append_array([track.meet[2 * k], track.meet[2 * k + 1]])
		track.meet = meet
	_make_blocks(track)


## Whether the shared earth of sample `k` lies between that of `a` and `b`, a share `t` on.
static func _is_meet_straight(track: Track, a: int, k: int, b: int, t: float) -> bool:
	if track.meet.is_empty():
		return true
	for side in 2:
		var from := track.meet[2 * a + side]
		var here := track.meet[2 * k + side]
		var to := track.meet[2 * b + side]
		if is_finite(from.x) != is_finite(here.x) or is_finite(to.x) != is_finite(here.x):
			return false
		if is_finite(here.x) and here.distance_to(from.lerp(to, t)) > THIN_M * 2.0:
			return false
	return true


## Whether the samples between `a` and `b` lie on the straight line from one to the other in place,
## height and ground, with the same bed.
static func _is_straight(track: Track, a: int, b: int) -> bool:
	for k in range(a + 1, b):
		var t := inverse_lerp(track.along[a], track.along[b], track.along[k])
		if (
			track.beside[k] != track.beside[a]
			or track.beside[k] != track.beside[b]
			or track.kinds[k] != track.kinds[a]
			or track.kinds[k] != track.kinds[b]
			or absf(track.height[k] - lerpf(track.height[a], track.height[b], t)) > THIN_M
			or absf(track.ground[k] - lerpf(track.ground[a], track.ground[b], t)) > THIN_GROUND_M
			or absf(track.half[k] - lerpf(track.half[a], track.half[b], t)) > THIN_M
			or absf(track.offset[k] - lerpf(track.offset[a], track.offset[b], t)) > THIN_M
			or track.points[k].distance_to(track.points[a].lerp(track.points[b], t)) > THIN_M
			or not _is_meet_straight(track, a, k, b, t)
		):
			return false
	return true


## Off the map the terrain answers 0 m: such samples take the height of the nearest one on it and
## are not drawn.
func _end_at_the_map(track: Track) -> void:
	var n := track.points.size()
	var on := PackedByteArray()
	on.resize(n)
	for k in n:
		if _is_inland(track.points[k]):
			on[k] = 1
			continue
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


## Whether `p` is on the map and clear of its edge, by cells; false needs a closer look.
func _is_inland(p: Vector2) -> bool:
	var cell := Vector2i((p / EDGE_CELL_M).floor())
	if not _inland.has(cell):
		var middle := (Vector2(cell) + Vector2.ONE * 0.5) * EDGE_CELL_M / _mpu
		var tile := Hex.from_world(Vector3(middle.x, 0.0, middle.y), Hex.SIZE)
		var inland := _grid.has_tile(tile) and EDGE_CELL_M < Hex.SIZE * _mpu
		for dir in Hex.DIRECTIONS:
			inland = inland and _grid.has_tile(tile + dir)
		_inland[cell] = inland
	return _inland[cell]


func _on_map(p: Vector2) -> bool:
	return _grid.has_tile(Hex.from_world(Vector3(p.x, 0.0, p.y) / _mpu, Hex.SIZE))


func _append_sample(track: Track, line: RailLines.Line, k: int, p: Vector2, s: float) -> void:
	track.points.append(p)
	track.along.append(s)
	track.kinds.append(line.kinds[k])
	track.offset.append(styles.track_offset_m(line.kinds[k], line.double[k]))
	track.half.append(styles.half_bed_m(line.kinds[k], line.double[k]))
	track.beside.append(0)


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
		if road[4]:
			high.append(Vector2(road[0], road[3]))
	for road: Array in roads:
		var s: float = road[0]
		var reach := float(road[1])
		var on_ramp := false
		for bridge in high:
			on_ramp = on_ramp or absf(bridge.x - s) < bridge.y / 0.02
		if road[4] or (on_ramp and not road[2]):
			continue
		reach = maxf(reach, RailLines.STEP_M * 0.5)
		for k in range(track.along.bsearch(s - reach), track.along.bsearch(s + reach, false)):
			if absf(track.along[k] - s) <= reach:
				lo[k] = track.ground[k]
				hi[k] = track.ground[k]
	for bridge in high:
		for k in track.points.size():
			if track.inside(track.decks, track.along[k]) and absf(track.along[k] - bridge.x) < 25.0:
				lo[k] = track.ground[k] + bridge.y
				hi[k] = maxf(hi[k], lo[k])
	if _water != null:
		_water_bands(track, lo, hi)
	if track.line.exact:
		_level_decks(track, lo, hi)
		_join_beds(track, lo, hi)
		return [lo, hi]
	for k in track.points.size():
		var shared := _placed_height(track.points[k])
		if not is_nan(shared):
			lo[k] = shared
			hi[k] = shared
	return [lo, hi]


## A short real bridge is level and the line reaches its height DECK_RUN_M before it, so the climb
## is rounded beside the deck and not a hump on it; a level crossing that near keeps its height.
func _level_decks(track: Track, lo: PackedFloat32Array, hi: PackedFloat32Array) -> void:
	for deck in track.decks:
		if deck.y - deck.x > LEVEL_DECK_M:
			continue
		var top := -INF
		var first := track.along.bsearch(deck.x - 0.02)
		var last := mini(track.along.bsearch(deck.y - 0.02), track.points.size() - 1)
		for k in range(first, last + 1):
			if lo[k] > track.ground[k] - styles.max_earthwork_m + 0.01:
				top = maxf(top, lo[k])
		if top == -INF:
			continue
		for way: int in [-1, 1]:
			var k := first if way < 0 else last
			while k >= 0 and k < track.points.size():
				var s := track.along[k]
				if s < deck.x - DECK_RUN_M or s > deck.y + DECK_RUN_M:
					break
				var pinned := hi[k] - lo[k] < 0.01 and (s < deck.x or s > deck.y)
				if pinned and hi[k] < top:
					break
				lo[k] = maxf(lo[k], top)
				k += way
		for k in range(first, last + 1):
			lo[k] = maxf(lo[k], top)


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


## A real track beside ones placed before (turnouts, yards): the height of the nearest one, and with
## the nearest on each side a common bed. A track on a bridge and one that is not have nothing in
## common. Per sample of the others: the point's place in the frame of the track there.
func _join_beds(track: Track, lo: PackedFloat32Array, hi: PackedFloat32Array) -> void:
	for k in track.points.size():
		var p := track.points[k]
		if not _busy.has(Vector2i((p / BUSY_CELL_M).floor())):
			continue
		var cell := Vector2i((p / RailLines.STEP_M).floor())
		var on_deck := track.inside(track.decks, track.along[k])
		var normal := track.normals[k]
		var nearest := INF
		var sides := [INF, INF]
		var picked := [-1, -1]
		var found: Array[Vector2i] = []
		for x in range(cell.x - 1, cell.x + 2):
			for y in range(cell.y - 1, cell.y + 2):
				for entry: Vector2i in _placed.get(Vector2i(x, y), []):
					var other := tracks[entry.x]
					var j := entry.y
					var from := p - other.points[j]
					var across := other.normals[j]
					var ahead := from.x * across.y - from.y * across.x
					if absf(ahead) > ALONGSIDE_M:
						continue
					var d := absf(from.dot(across))
					if d > track.half[k] + other.half[j] + SHARE_GAP_M:
						continue
					if on_deck != other.inside(other.decks, other.along[j]):
						continue
					found.append(entry)
					if d < MERGED_M:
						_merged.append([track, k, other, j])
					if d < nearest:
						nearest = d
						lo[k] = _height_beside(other, j, ahead)
						hi[k] = lo[k]
					var side := 0 if from.dot(normal) > 0.0 else 1
					if d < sides[side]:
						sides[side] = d
						picked[side] = entry.x
		for entry in found:
			var from := p - tracks[entry.x].points[entry.y]
			var side := 0 if from.dot(normal) > 0.0 else 1
			if entry.x == picked[side]:
				_join_bed(track, k, side, from, entry)


## The height of a placed track `ahead` metres past its sample `j`.
static func _height_beside(other: Track, j: int, ahead: float) -> float:
	var to := clampi(j + (1 if ahead > 0.0 else -1), 0, other.points.size() - 1)
	var step := absf(other.along[to] - other.along[j])
	if step < 0.01:
		return other.height[j]
	return lerpf(other.height[j], other.height[to], minf(absf(ahead) / step, 1.0))


## Track sample `k` and sample `at` = (track, sample) of another one, on its `side`, `from` there.
func _join_bed(track: Track, k: int, side: int, from: Vector2, at: Vector2i) -> void:
	var other := tracks[at.x]
	var j := at.y
	var apart := absf(from.dot(other.normals[j]))
	var gap := apart - track.half[k] - other.half[j]
	if gap > JOIN_GAP_M or apart < MERGED_M:
		return
	track.beside[k] |= 1 << side
	other.beside[j] |= 2 if from.dot(other.normals[j]) > 0.0 else 1
	var least := styles.class_style(track.kinds[k]).ballast_m * 0.5 + track.offset[k]
	least = minf(least, track.half[k])
	var others := styles.class_style(other.kinds[j]).ballast_m * 0.5 + other.offset[j]
	others = minf(others, other.half[j])
	# Half of the gap or overlap each; what one's ballast does not allow the other gives up.
	var width := track.half[k] + other.half[j] + gap
	track.half[k] = maxf(track.half[k] + gap * 0.5, least)
	other.half[j] = maxf(minf(other.half[j] + gap * 0.5, width - track.half[k]), others)
	track.half[k] = maxf(minf(track.half[k], width - other.half[j]), least)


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
