class_name RailLines
extends RefCounted
## The course of the railways (TASK-219b). Pure, deterministic, metres (x east, y = world z south,
## the frame of RoadGeometry and RailPoint).
##
## A map with real lines (HexGrid.rails, RailGeometry, TASK-305) gets exactly those: `_real_lines`
## rounds their vertices (at most ROUND_M beside them) and samples them, the flags of every bridge
## and tunnel ending where the data has them.
##
## A map without them (imported before, or hand-made) gets a course rebuilt from the per-tile data
## (link masks, one style byte a tile and the station / crossing points):
##
## 1. Chains: at every tile the links are paired, straightest pair of the same class first; a link
##    left over is a branch that runs into the pair's straighter arm (a turnout), a lone link a
##    dead end. A chain of one link between two branches (two parallel tracks in neighbouring
##    tiles) is noise and dropped.
## 2. The line crosses the shared side of two linked tiles somewhere: that side is a gate with one
##    unknown. A level crossing is a real position, so the line passes through it. The gates are
##    solved for the least bending (`_solve`): the smoothest line through the same tiles, which is
##    how a railway runs, instead of a zigzag over the tile centres.
## 3. A cubic spline through the gates, sampled every STEP_M.
##
## The true line lies in the same tiles but anywhere inside them: see `Line.level` for the places
## that are exact.

## Spacing of the samples of a line, metres.
const STEP_M := 10.0
## Share of a side a gate may lie from its middle (the importer drops short corner clips, so the
## line may pass a little beyond the side's end).
const GATE_REACH := 0.58
## Crossing points nearer than this along the line are one crossing (a node per track).
const CROSSING_MERGE_M := 30.0
## A gate this close to a crossing says nothing the crossing does not.
const GATE_CROSSING_M := 45.0
## A line turning more than this (radians) from knot to knot at a crossing does not run through it.
const CROSSING_TURN := 0.6
## Dead ends stop this share of the way from the side to the tile's centre.
const DEAD_END := 0.8
## Weight of a straight pair (angle steps lost against 180 degrees) and of a class change.
const TURN_COST := 2
const CLASS_COST := 3
## A stretch of single or double track shorter than this many links takes its neighbours' state.
const MIN_DOUBLE_LINKS := 3
## A branch of at most this many links is dropped when it turns more than CURL_TURN (radians)
## between two chords of CURL_M (a radius under ~90 m) or CURL_TOTAL in all.
const CURL_LINKS := 5
const CURL_M := 50.0
const CURL_TURN := 0.55
const CURL_TOTAL := 1.9
const CURL_RANKS: Array[int] = [2, 3, 99]
## Real lines: how far a rounded vertex may leave the data, the most of a segment it may use, the
## turn (radians) below which it stays, and the distance of a crossing's node from its line.
const ROUND_M := 0.4
const ROUND_SHARE := 0.45
const ROUND_TURN := 0.01
const LEVEL_REACH_M := 6.0
const LEVEL_CELL_M := 25.0
const _SOLVES := 3
const _ACTIVE_PASSES := 12


## One railway line.
class Line:
	extends RefCounted
	var points := PackedVector2Array()
	## Metres from the first point.
	var along := PackedFloat32Array()
	## Per point: RailStyle.Kind, 0..1 how far the two tracks are apart (0 = single track), and
	## RailStyle.Structure of the tile (NONE for an earthwork).
	var kinds := PackedByteArray()
	var double := PackedFloat32Array()
	var structures := PackedByteArray()
	## Per point 1 where the line is electrified.
	var electrified := PackedByteArray()
	## Metres along the line of its level crossings (real positions).
	var level := PackedFloat32Array()
	## Whether it is a real line of the data, and then its bridges and tunnels as (from, to, metres
	## along; RailStyle.Structure), ascending.
	var exact := false
	var spans := PackedVector3Array()
	## Whether the line starts / ends on another line (a turnout).
	var joins_first := false
	var joins_last := false


## A chain while it is solved: its links (tile, dir) in order and, per end, the gate it joins.
class Chain:
	extends RefCounted
	var links: Array[Vector3i] = []
	## Link keys (_key) of the two gates of the other line an end runs into, or empty.
	var join_first: Array[Vector3i] = []
	var join_last: Array[Vector3i] = []
	var rank := 99
	## The solved points: gates, crossings, ends.
	var knots := PackedVector2Array()
	## Per knot the index of its link (the nearest one for a crossing or an end), and whether it is
	## a level crossing.
	var knot_link := PackedInt32Array()
	var knot_level := PackedByteArray()
	## Knots of the joined line at each end (0..2), and how many of them are beyond the line.
	var first := 0
	var last := 0


static var _cache: Array[Line] = []
static var _cache_key: Array = []
static var _cache_lock := Mutex.new()

var _grid: HexGrid
var _mpu := 1.0
## Link key -> solved gate position.
var _gates := {}
## Vector2i tile -> Array[Vector2] of merged crossings.
var _crossings := {}


## `build` of `grid`, cached per grid, its rail_version and the map scale. The first call for a grid
## is made on the main thread (FeatureRibbonPlanner.prime_plans); workers only read it.
static func of(grid: HexGrid) -> Array[Line]:
	if grid == null or not grid.has_rail():
		return []
	var key := [grid.get_instance_id(), grid.rail_version(), MapScale.metres_per_unit]
	_cache_lock.lock()
	if key != _cache_key:
		_cache = build(grid)
		_cache_key = key
	var result := _cache
	_cache_lock.unlock()
	return result


## The lines in FeatureRibbonPlanner's plan format (world units): `lines` with, per vertex, the half
## width kept clear of plants (bed and strip beside it, RailStyles); tunnels are left out.
static func clear_plan(grid: HexGrid) -> Dictionary:
	var lines: Array[PackedVector2Array] = []
	var halves: Array[PackedFloat32Array] = []
	var mpu := MapScale.metres_per_unit
	var styles := RailStyles.load_default()
	for line in of(grid):
		var points := PackedVector2Array()
		var half := PackedFloat32Array()
		for k in line.points.size() + 1:
			var ends := k == line.points.size()
			if ends or line.structures[k] == RailStyle.Structure.TUNNEL:
				if points.size() >= 2:
					lines.append(points)
					halves.append(half)
				points = PackedVector2Array()
				half = PackedFloat32Array()
				continue
			points.append(line.points[k] / mpu)
			var bed := styles.half_bed_m(line.kinds[k], line.double[k])
			half.append((bed + styles.clear_strip_m) / mpu)
	return {"lines": lines, "half_widths": halves, "discs": PackedVector3Array()}


## The railway lines of `grid` (empty without rail), the main lines first.
static func build(grid: HexGrid) -> Array[Line]:
	var result: Array[Line] = []
	if grid == null or not grid.has_rail():
		return result
	var solver := RailLines.new()
	solver._grid = grid
	solver._mpu = MapScale.metres_per_unit
	var rails := grid.rails()
	if rails != null and rails.has_data() and rails.problem() == "":
		return solver._real_lines(rails)
	for chain in solver._solved():
		var line := solver._line(chain)
		if line.points.size() >= 2:
			result.append(line)
	return result


## Order of the classes: the main line first, a dismantled one last.
static func rank_of(kind: int) -> int:
	return 99 if kind == RailStyle.Kind.DISMANTLED or kind == RailStyle.Kind.NONE else kind


# --- the real lines ---


## The lines of the data, the main lines first, then the longest.
func _real_lines(rails: RailGeometry) -> Array[Line]:
	var crossings := {}
	for point in _grid.rail_points():
		if point.kind == RailPoint.Kind.LEVEL_CROSSING:
			var cell := Vector2i((point.position / LEVEL_CELL_M).floor())
			(crossings.get_or_add(cell, []) as Array).append(point.position)
	var lines: Array[Line] = []
	var keys: Array[Vector3i] = []
	var first := 0
	var run := 0
	while run < rails.run_count():
		# The runs of one line follow each other and share a vertex.
		var points := rails.run_points.slice(first, first + rails.run_sizes[run])
		var runs := PackedInt32Array()
		runs.resize(points.size() - 1)
		runs.fill(run)
		first += rails.run_sizes[run]
		var next := run + 1
		while (
			next < rails.run_count()
			and rails.run_ids[next] == rails.run_ids[run]
			and rails.run_starts[next] == rails.run_starts[next - 1] + rails.run_sizes[next - 1] - 1
			and rails.run_points[first] == points[-1]
		):
			points.append_array(rails.run_points.slice(first + 1, first + rails.run_sizes[next]))
			while runs.size() < points.size() - 1:
				runs.append(next)
			first += rails.run_sizes[next]
			next += 1
		var line := _real_line(rails, points, runs)
		_find_level(line, crossings)
		var rank := 99
		for kind in line.kinds:
			rank = mini(rank, rank_of(kind))
		keys.append(Vector3i(rank, -roundi(line.along[-1]), lines.size()))
		lines.append(line)
		run = next
	keys.sort()
	var result: Array[Line] = []
	for key in keys:
		result.append(lines[key.z])
	return result


## The samples of a line with the vertices `points`; `runs`: the run of every segment. A bend is
## rounded by a parabola between its two segments; where the run changes its middle is the border.
static func _real_line(
	rails: RailGeometry, points: PackedVector2Array, runs: PackedInt32Array
) -> Line:
	var line := Line.new()
	line.exact = true
	var double := PackedFloat32Array()
	_add(line, double, rails, points[0], runs[0], runs[0])
	var starts := PackedVector2Array([Vector2(0.0, runs[0])])  # metres along, run
	for k in range(1, points.size()):
		var run := runs[k - 1]
		if k == points.size() - 1:
			_add_to(line, double, rails, points[k], run, run)
			break
		var after := runs[k]
		var p := points[k]
		var a := points[k - 1] - p
		var b := points[k + 1] - p
		var turn := absf((-a).angle_to(b))
		if turn < ROUND_TURN:
			_add_to(line, double, rails, p, run, after)
			if run != after:
				starts.append(Vector2(line.along[-1], after))
			continue
		# A parabola with arms of length t leaves its corner by t * sin(turn / 2) / 2.
		var t := minf(a.length(), b.length()) * ROUND_SHARE
		t = minf(t, 2.0 * ROUND_M / sin(turn * 0.5))
		var from := p + a.normalized() * t
		var to := p + b.normalized() * t
		_add_to(line, double, rails, from, run, run)
		var half := ceili(t / STEP_M)
		for i in range(1, 2 * half + 1):
			var u := i / (2.0 * half)
			var at := from.lerp(p, u).lerp(p.lerp(to, u), u)
			_add(line, double, rails, at, run if i <= half else after, after if i >= half else run)
			if i == half and run != after:
				starts.append(Vector2(line.along[-1], after))
	for k in starts.size():
		var kind := _structure(rails, int(starts[k].y))
		if kind != RailStyle.Structure.NONE:
			var end := line.along[-1] if k + 1 == starts.size() else starts[k + 1].x
			var last := line.spans.size() - 1
			if last >= 0 and int(line.spans[last].z) == kind and line.spans[last].y == starts[k].x:
				line.spans[last].y = end  # one bridge over a change of class or layer
			else:
				line.spans.append(Vector3(starts[k].x, end, kind))
	line.double = _eased(double) if double.has(0.0) and double.has(1.0) else double
	return line


## Samples from the last point of `line` straight to `p`, at most STEP_M apart.
static func _add_to(
	line: Line, double: PackedFloat32Array, rails: RailGeometry, p: Vector2, run: int, after: int
) -> void:
	var from := line.points[-1]
	var parts := ceili(from.distance_to(p) / STEP_M)
	for i in range(1, parts):
		_add(line, double, rails, from.lerp(p, float(i) / parts), run, run)
	_add(line, double, rails, p, run, after)


## One sample between a segment of run `run` and one of run `after`.
static func _add(
	line: Line, double: PackedFloat32Array, rails: RailGeometry, p: Vector2, run: int, after: int
) -> void:
	var s := 0.0
	if not line.points.is_empty():
		var step := line.points[-1].distance_to(p)
		if step < 0.01:
			return
		s = line.along[-1] + step
	line.points.append(p)
	line.along.append(s)
	line.kinds.append(rails.run_classes[after])
	double.append(1.0 if rails.run_tracks[after] == 2 else 0.0)
	# A border belongs to the bridge or tunnel that starts or ends there.
	line.structures.append(maxi(_structure(rails, run), _structure(rails, after)))
	line.electrified.append(int(rails.run_flags[after] & RailGeometry.FLAG_ELECTRIFIED != 0))


static func _structure(rails: RailGeometry, run: int) -> int:
	var flags := rails.run_flags[run]
	if flags & RailGeometry.FLAG_BRIDGE:
		return RailStyle.Structure.BRIDGE
	if flags & RailGeometry.FLAG_TUNNEL:
		return RailStyle.Structure.TUNNEL
	return RailStyle.Structure.NONE


## The level crossings whose node lies on `line` (beside it on a double track).
static func _find_level(line: Line, crossings: Dictionary) -> void:
	if crossings.is_empty():
		return
	for k in range(1, line.points.size()):
		var a := line.points[k - 1]
		var b := line.points[k]
		var middle := (a + b) * 0.5
		var low := Vector2i(((middle - Vector2.ONE * STEP_M * 1.2) / LEVEL_CELL_M).floor())
		var high := Vector2i(((middle + Vector2.ONE * STEP_M * 1.2) / LEVEL_CELL_M).floor())
		for x in range(low.x, high.x + 1):
			for y in range(low.y, high.y + 1):
				for p: Vector2 in crossings.get(Vector2i(x, y), []):
					var on := Geometry2D.get_closest_point_to_segment(p, a, b)
					var s := line.along[k - 1] + a.distance_to(on)
					if on.distance_to(p) > LEVEL_REACH_M:
						continue
					if line.level.is_empty() or s - line.level[-1] > LEVEL_REACH_M:
						line.level.append(s)


# --- chains ---


## The two ends of a link share one key: the smaller tile and its direction.
static func _key(link: Vector3i) -> Vector3i:
	if link.z < 3:
		return link
	var d := Hex.DIRECTIONS[link.z]
	return Vector3i(link.x + d.x, link.y + d.y, link.z - 3)


static func _other_side(link: Vector3i) -> Vector3i:
	var d := Hex.DIRECTIONS[link.z]
	return Vector3i(link.x + d.x, link.y + d.y, (link.z + 3) % 6)


static func _tile(link: Vector3i) -> Vector2i:
	return Vector2i(link.x, link.y)


## Whether both tiles of a link are on the map and know it.
func _linked(link: Vector3i) -> bool:
	var back := _other_side(link)
	return (_grid.rail_links(_tile(back)) >> back.z) & 1 == 1


## The class of a link: the lesser one of its two tiles (a siding leaves a main line's tile).
func _link_kind(link: Vector3i) -> int:
	if _grid.rail_links(_tile(link)) == 0:
		link = _other_side(link)  # from outside the map
	var own := RailStyle.kind_of(_grid.rail_style(_tile(link)))
	if not _linked(link):
		return own
	var other := RailStyle.kind_of(_grid.rail_style(_tile(_other_side(link))))
	return own if rank_of(own) >= rank_of(other) else other


func _solved() -> Array[Chain]:
	var tiles: Array[Vector2i] = []
	for c in _grid.coords():
		if _grid.rail_links(c) != 0:
			tiles.append(c)
	tiles.sort()
	_read_crossings()
	# Per link end the link end it continues to in its tile (absent: a branch or a dead end).
	var next := {}
	var pairs := {}
	for tile in tiles:
		var made := _pairs(tile)
		pairs[tile] = made
		for pair: Vector2i in made:
			next[Vector3i(tile.x, tile.y, pair.x)] = Vector3i(tile.x, tile.y, pair.y)
			next[Vector3i(tile.x, tile.y, pair.y)] = Vector3i(tile.x, tile.y, pair.x)
	var chains: Array[Chain] = []
	var used := {}
	# Open chains start at a link end without a continuation, or at the map's edge.
	for pass_open: bool in [true, false]:
		for tile in tiles:
			for dir in 6:
				var link := Vector3i(tile.x, tile.y, dir)
				if (_grid.rail_links(tile) >> dir) & 1 == 0 or used.has(_key(link)):
					continue
				if pass_open and next.has(link) and _linked(link):
					continue
				var start := link
				if next.has(link) and not _linked(link):
					start = _other_side(link)  # from outside the map inwards
				var chain := _walk(start, next, used)
				_find_joins(chain, next, pairs)
				if _is_noise(chain):
					continue
				chains.append(chain)
	chains.sort_custom(
		func(a: Chain, b: Chain) -> bool:
			if a.rank != b.rank:
				return a.rank < b.rank
			if a.links.size() != b.links.size():
				return a.links.size() > b.links.size()
			return a.links[0] < b.links[0]
	)
	# First on their own, then the branches onto the lines they join.
	for chain in chains:
		_solve_chain(chain, false)
	for chain in chains:
		if not chain.join_first.is_empty() or not chain.join_last.is_empty():
			_solve_chain(chain, true)
	return chains.filter(func(chain: Chain) -> bool: return not _is_curl(chain))


## The pairs of link directions of a tile that are one line, the straightest first.
func _pairs(tile: Vector2i) -> Array[Vector2i]:
	var mask := _grid.rail_links(tile)
	var kinds := PackedInt32Array()
	var found: Array[Vector3i] = []
	for dir in 6:
		kinds.append(_link_kind(Vector3i(tile.x, tile.y, dir)) if (mask >> dir) & 1 == 1 else -1)
	for a in 6:
		for b in range(a + 1, 6):
			if kinds[a] < 0 or kinds[b] < 0:
				continue
			var cost := TURN_COST * (3 - mini(b - a, 6 - b + a))
			if kinds[a] != kinds[b]:
				cost += CLASS_COST
			# A tie goes to the more important line.
			cost = cost * 100 + mini(rank_of(kinds[a]), rank_of(kinds[b]))
			found.append(Vector3i(cost, a, b))
	found.sort()
	var result: Array[Vector2i] = []
	var taken := 0
	for entry in found:
		var bits := (1 << entry.y) | (1 << entry.z)
		if taken & bits != 0:
			continue
		# Two neighbouring sides are one line only when nothing else is in the tile.
		if not result.is_empty() and absi(entry.y - entry.z) in [1, 5]:
			continue
		taken |= bits
		result.append(Vector2i(entry.y, entry.z))
	return result


## Follows the line from link end `start` (its tile side) until it has no continuation.
func _walk(start: Vector3i, next: Dictionary, used: Dictionary) -> Chain:
	var chain := Chain.new()
	var link := start
	while true:
		if used.has(_key(link)):
			break
		used[_key(link)] = true
		chain.links.append(link)
		if _grid.rail_links(_tile(link)) != 0:
			chain.rank = mini(chain.rank, rank_of(_link_kind(link)))
		var entry := _other_side(link)
		if not next.has(entry) or (_grid.rail_links(_tile(entry)) >> entry.z) & 1 == 0:
			break
		link = next[entry]
	return chain


## The gates of the line a chain's branch ends run into: at the branch's tile the arm of a pair
## that lies straightest ahead, and the gate after it (for the tangent).
func _find_joins(chain: Chain, next: Dictionary, pairs: Dictionary) -> void:
	chain.join_first = _join_at(chain.links[0], next, pairs)
	chain.join_last = _join_at(_other_side(chain.links[-1]), next, pairs)


func _join_at(end: Vector3i, next: Dictionary, pairs: Dictionary) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	if next.has(end):
		return result
	var best := -1
	var angle := 0
	for pair: Vector2i in pairs.get(_tile(end), []):
		for dir: int in [pair.x, pair.y]:
			var apart := absi(dir - end.z)
			apart = mini(apart, 6 - apart)
			if apart > angle:
				angle = apart
				best = dir
	if best < 0:
		return result
	var arm := Vector3i(end.x, end.y, best)
	result.append(_key(arm))
	var after := _other_side(arm)
	if next.has(after):
		result.append(_key(next[after]))
	return result


## One link between two branches: the cross link of two tracks in neighbouring tiles. A short loop
## (three tiles around a corner) is the same.
func _is_noise(chain: Chain) -> bool:
	if not chain.join_first.is_empty() and not chain.join_last.is_empty():
		return chain.links.size() <= 2
	return chain.links.size() <= 3 and _tile(chain.links[0]) == _tile(_other_side(chain.links[-1]))


## A short siding or dismantled branch bent tighter than any railway: yard tracks spread over a few
## tiles whose links do not say which track goes where. It is left out.
func _is_curl(chain: Chain) -> bool:
	if chain.links.size() > CURL_LINKS or not chain.rank in CURL_RANKS:
		return false
	if chain.first == 0 and chain.last == 0:
		return false
	var points: PackedVector2Array = _spline(chain.knots)[0]
	var reach := roundi(CURL_M / STEP_M)
	var total := 0.0
	for k in range(reach, points.size() - reach):
		var before := points[k] - points[k - reach]
		if absf(before.angle_to(points[k + reach] - points[k])) > CURL_TURN:
			return true
		total += (points[k] - points[k - 1]).angle_to(points[k + 1] - points[k])
	return absf(total) > CURL_TOTAL


# --- the smoothest line through the gates ---


func _centre(tile: Vector2i) -> Vector2:
	var w := Hex.to_world(tile, Hex.SIZE)
	return Vector2(w.x, w.z) * _mpu


## Crossings per tile: the nodes of the tracks of one road are averaged later, along the line.
func _read_crossings() -> void:
	for point in _grid.rail_points():
		if point.kind != RailPoint.Kind.LEVEL_CROSSING:
			continue
		var at := point.position / _mpu
		var tile := Hex.from_world(Vector3(at.x, 0.0, at.y), Hex.SIZE)
		(_crossings.get_or_add(tile, []) as Array).append(point.position)


## The merged crossings of `tile` in the order of the direction `dir`.
func _crossings_in(tile: Vector2i, dir: Vector2) -> PackedVector2Array:
	var list: Array = (_crossings.get(tile, []) as Array).duplicate()
	list.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.dot(dir) < b.dot(dir))
	var result := PackedVector2Array()
	var sum := Vector2.ZERO
	var count := 0
	for p: Vector2 in list:
		if count > 0 and p.dot(dir) - (sum / count).dot(dir) > CROSSING_MERGE_M:
			result.append(sum / count)
			sum = Vector2.ZERO
			count = 0
		sum += p
		count += 1
	if count > 0:
		result.append(sum / count)
	return result


## Builds the knots of a chain (gates, crossings, ends) and solves them; `joined`: its branch ends
## lie on the solved gates of the lines they join.
func _solve_chain(chain: Chain, joined: bool) -> void:
	var at := PackedVector2Array()
	var free := PackedVector2Array()  # half the side's vector; ZERO = a fixed knot
	chain.knot_link = PackedInt32Array()
	chain.knot_level = PackedByteArray()
	chain.first = 0
	chain.last = 0
	var add := func(p: Vector2, move: Vector2, link: int, level: int) -> void:
		at.append(p)
		free.append(move)
		chain.knot_link.append(link)
		chain.knot_level.append(level)
	var count := chain.links.size()
	if joined and not chain.join_first.is_empty():
		for k in range(chain.join_first.size() - 1, -1, -1):
			add.call(_gates.get(chain.join_first[k], Vector2.ZERO), Vector2.ZERO, 0, 0)
			chain.first += 1
	elif _grid.rail_links(_tile(chain.links[0])) != 0:
		_add_end(add, chain.links[0], 0)
	for k in count:
		var link := chain.links[k]
		var a := _centre(_tile(link))
		var b := _centre(_tile(_other_side(link)))
		var side := (b - a).orthogonal().normalized() * (Hex.SIZE * _mpu)
		add.call((a + b) * 0.5, side, k, 0)
		if k + 1 < count:
			var after := _centre(_tile(_other_side(chain.links[k + 1])))
			for p in _crossings_in(_tile(chain.links[k + 1]), (after - a).normalized()):
				if chain.rank == _rank_in(_tile(chain.links[k + 1])):
					add.call(p, Vector2.ZERO, k, 1)
	if joined and not chain.join_last.is_empty():
		for key in chain.join_last:
			add.call(_gates.get(key, Vector2.ZERO), Vector2.ZERO, count - 1, 0)
			chain.last += 1
	elif _grid.rail_links(_tile(_other_side(chain.links[-1]))) != 0:
		_add_end(add, _other_side(chain.links[-1]), count - 1)
	_drop_gates_at_crossings(chain, at, free)
	chain.knots = _solve(at, free)
	# A crossing of another track in the tile (a yard's siding) would kink the line: it is dropped.
	for _k in at.size():
		var worst := _sharpest_crossing(chain)
		if worst < 0:
			break
		at.remove_at(worst)
		free.remove_at(worst)
		chain.knot_link.remove_at(worst)
		chain.knot_level.remove_at(worst)
		chain.knots = _solve(at, free)
	for k in chain.knots.size():
		if free[k] != Vector2.ZERO:
			_gates[_key(chain.links[chain.knot_link[k]])] = chain.knots[k]


## The level crossing knot (or the neighbour of a bend) where a solved chain turns the most, if that
## is more than CROSSING_TURN; -1 = none.
func _sharpest_crossing(chain: Chain) -> int:
	var worst := -1
	var most := CROSSING_TURN
	var p := chain.knots
	for k in range(1, p.size() - 1):
		var turn := absf((p[k] - p[k - 1]).angle_to(p[k + 1] - p[k]))
		if turn <= most:
			continue
		for j: int in [k, k - 1, k + 1]:
			if chain.knot_level[j] == 1:
				worst = j
				most = turn
				break
	return worst


## The best class rank among the links of a tile (its crossings belong to that line).
func _rank_in(tile: Vector2i) -> int:
	var best := 99
	for dir in 6:
		if (_grid.rail_links(tile) >> dir) & 1 == 1:
			best = mini(best, rank_of(_link_kind(Vector3i(tile.x, tile.y, dir))))
	return best


## A dead end (or a branch end before it is joined) in the tile of link end `end`.
func _add_end(add: Callable, end: Vector3i, link: int) -> void:
	var c := _centre(_tile(end))
	var gate := (c + _centre(_tile(_other_side(end)))) * 0.5
	var side := (c - gate).orthogonal().normalized() * (Hex.SIZE * _mpu)
	add.call(gate.lerp(c, DEAD_END), side * 0.8, link, 0)


## Gates right beside a crossing would bend the line there: they go (their link keeps its place in
## `_gates` from the crossing itself).
func _drop_gates_at_crossings(
	chain: Chain, at: PackedVector2Array, free: PackedVector2Array
) -> void:
	for k in range(at.size() - 1, -1, -1):
		if free[k] == Vector2.ZERO:
			continue
		var normal := free[k].orthogonal().normalized()
		for j: int in [k - 1, k + 1]:
			if j < 0 or j >= at.size() or chain.knot_level[j] == 0:
				continue
			if absf((at[j] - at[k]).dot(normal)) < GATE_CROSSING_M:
				_gates[_key(chain.links[chain.knot_link[k]])] = at[j]
				at.remove_at(k)
				free.remove_at(k)
				chain.knot_link.remove_at(k)
				chain.knot_level.remove_at(k)
				break


## The points at[i] + u * free[i], |u| <= GATE_REACH, with the least bending: the sum of the squared
## changes of direction over their distance, a pentadiagonal system in u (a gate that runs into
## its limit is held there). ZERO `free` = a fixed point.
static func _solve(at: PackedVector2Array, free: PackedVector2Array) -> PackedVector2Array:
	var n := at.size()
	var p := at.duplicate()
	if n < 3:
		return p
	var u := PackedFloat64Array()
	u.resize(n)
	for _round in _SOLVES:
		var held := PackedByteArray()
		held.resize(n)
		for i in n:
			held[i] = 1 if free[i] == Vector2.ZERO else 0
			u[i] = 0.0 if held[i] == 1 else u[i]
		var h := PackedFloat64Array()
		for i in n - 1:
			h.append(maxf(p[i].distance_to(p[i + 1]), 40.0))
		for _pass in _ACTIVE_PASSES:
			var next := _banded(at, free, h, u, held)
			var hit := false
			for i in n:
				if held[i] == 0 and absf(next[i]) > GATE_REACH:
					next[i] = signf(next[i]) * GATE_REACH
					held[i] = 1
					hit = true
			u = next
			if not hit:
				break
		for i in n:
			p[i] = at[i] + free[i] * u[i]
	return p


## Solves the normal equations of `_solve` for the gates that are not `held` (LDL, two bands).
static func _banded(
	at: PackedVector2Array,
	free: PackedVector2Array,
	h: PackedFloat64Array,
	u: PackedFloat64Array,
	held: PackedByteArray
) -> PackedFloat64Array:
	var n := at.size()
	var d0 := PackedFloat64Array()
	var d1 := PackedFloat64Array()
	var d2 := PackedFloat64Array()
	var rhs := PackedFloat64Array()
	d0.resize(n)
	d1.resize(n)
	d2.resize(n)
	rhs.resize(n)
	for i in n:
		d0[i] = 1.0 if held[i] == 1 else 1e-9
		rhs[i] = u[i] if held[i] == 1 else 0.0
	for i in range(1, n - 1):
		var w := 2.0 / (h[i - 1] + h[i])
		var c := [1.0 / h[i - 1], -1.0 / h[i - 1] - 1.0 / h[i], 1.0 / h[i]]
		# The bend is base + sum of c * free * u over the three knots.
		var base := Vector2.ZERO
		for k in 3:
			var j := i - 1 + k
			base += at[j] * float(c[k])
			if held[j] == 1:
				base += free[j] * float(c[k]) * u[j]
		for k in 3:
			var j := i - 1 + k
			if held[j] == 1:
				continue
			var g := free[j] * float(c[k])
			d0[j] += w * g.dot(g)
			rhs[j] -= w * g.dot(base)
			for m in range(k + 1, 3):
				var q := i - 1 + m
				if held[q] == 1:
					continue
				var both := w * g.dot(free[q] * float(c[m]))
				if m - k == 1:
					d1[j] += both
				else:
					d2[j] += both
	# LDL of the symmetric matrix with diagonals d0, d1 (j, j + 1), d2 (j, j + 2).
	var l1 := PackedFloat64Array()
	var l2 := PackedFloat64Array()
	l1.resize(n)
	l2.resize(n)
	for i in n:
		if i >= 1:
			d0[i] -= l1[i - 1] * l1[i - 1] * d0[i - 1]
			rhs[i] -= l1[i - 1] * rhs[i - 1]
		if i >= 2:
			d0[i] -= l2[i - 2] * l2[i - 2] * d0[i - 2]
			rhs[i] -= l2[i - 2] * rhs[i - 2]
		if i + 1 < n:
			var off := d1[i]
			if i >= 1:
				off -= l1[i - 1] * l2[i - 1] * d0[i - 1]
			l1[i] = off / d0[i]
		if i + 2 < n:
			l2[i] = d2[i] / d0[i]
	var x := PackedFloat64Array()
	x.resize(n)
	for i in range(n - 1, -1, -1):
		x[i] = rhs[i] / d0[i]
		if i + 1 < n:
			x[i] -= l1[i] * x[i + 1]
		if i + 2 < n:
			x[i] -= l2[i] * x[i + 2]
	return x


# --- the drawn line ---


## The sampled line of a solved chain: the spline through its knots without the joined line's far
## knot, with the class, track count and structure of every sample.
func _line(chain: Chain) -> Line:
	var line := Line.new()
	line.joins_first = chain.first > 0
	line.joins_last = chain.last > 0
	var from := maxi(chain.first - 1, 0)
	var to := chain.knots.size() - 1 - maxi(chain.last - 1, 0)
	var made := _spline(chain.knots)
	var points: PackedVector2Array = made[0]
	var knot_sample: PackedInt32Array = made[1]
	if to <= from:
		return line
	line.points = points.slice(knot_sample[from], knot_sample[to] + 1)
	var total := 0.0
	line.along.append(0.0)
	for k in range(1, line.points.size()):
		total += line.points[k].distance_to(line.points[k - 1])
		line.along.append(total)
	var kinds := PackedByteArray()
	var double := PackedByteArray()
	var structures := PackedByteArray()
	for link in chain.links:
		kinds.append(_link_kind(link))
		var a := _grid.rail_style(_tile(link))
		var b := _grid.rail_style(_tile(_other_side(link)))
		double.append(1 if RailStyle.is_double(a) and (b == 0 or RailStyle.is_double(b)) else 0)
	double = _without_short(double, MIN_DOUBLE_LINKS)
	kinds = _without_short(kinds, MIN_DOUBLE_LINKS)
	for k in range(from, to + 1):
		if chain.knot_level[k] == 1:
			line.level.append(line.along[knot_sample[k] - knot_sample[from]])
	# A sample belongs to the tile it lies in; its link is the one of the nearer knot.
	line.kinds.resize(line.points.size())
	line.double.resize(line.points.size())
	line.structures.resize(line.points.size())
	line.electrified.resize(line.points.size())
	var knot := from
	for i in line.points.size():
		var at := i + knot_sample[from]
		while knot < to and at * 2 > knot_sample[knot] + knot_sample[knot + 1]:
			knot += 1
		var link := chain.knot_link[knot]
		line.kinds[i] = kinds[link]
		line.double[i] = double[link]
		var p := line.points[i] / _mpu
		var tile := Hex.from_world(Vector3(p.x, 0.0, p.y), Hex.SIZE)
		var structure := RailStyle.structure_of(_grid.rail_style(tile))
		line.structures[i] = structure
		line.electrified[i] = int(RailStyle.is_electrified(_grid.rail_style(tile)))
	line.double = _eased(line.double)
	return line


## `values` with every inner run shorter than `least` set to the value before it.
static func _without_short(values: PackedByteArray, least: int) -> PackedByteArray:
	var out := values.duplicate()
	var start := 0
	for k in range(1, out.size() + 1):
		if k < out.size() and out[k] == out[start]:
			continue
		if start > 0 and k < out.size() and k - start < least:
			for j in range(start, k):
				out[j] = out[start - 1]
		else:
			start = k
			continue
		while start > 0 and out[start - 1] == out[k - 1]:
			start -= 1
		if out[k] != out[start]:
			start = k
	return out


## 0 / 1 steps as ramps of 80 m (two tracks run into one over a turnout's length).
static func _eased(values: PackedFloat32Array) -> PackedFloat32Array:
	var reach := roundi(40.0 / STEP_M)
	var out := PackedFloat32Array()
	for i in values.size():
		var sum := 0.0
		for j in range(i - reach, i + reach + 1):
			sum += values[clampi(j, 0, values.size() - 1)]
		var t := sum / (2 * reach + 1)
		out.append(t * t * (3.0 - 2.0 * t))
	return out


## A natural cubic spline through `knots` (chord length parameter), sampled at most STEP_M apart:
## [points, knot -> its sample].
static func _spline(knots: PackedVector2Array) -> Array:
	var n := knots.size()
	var points := PackedVector2Array()
	var samples := PackedInt32Array()
	if n == 0:
		return [points, samples]
	points.append(knots[0])
	samples.append(0)
	var h := PackedFloat64Array()
	for i in n - 1:
		h.append(maxf(knots[i].distance_to(knots[i + 1]), 1e-3))
	# Second derivatives (zero at the ends), the usual tridiagonal system.
	var m := PackedVector2Array()
	m.resize(n)
	var c := PackedFloat64Array()
	c.resize(n)
	for i in range(1, n - 1):
		var slope := (knots[i + 1] - knots[i]) / h[i] - (knots[i] - knots[i - 1]) / h[i - 1]
		var pivot := 2.0 * (h[i - 1] + h[i]) - h[i - 1] * c[i - 1]
		c[i] = h[i] / pivot
		m[i] = (slope * 6.0 - m[i - 1] * h[i - 1]) / pivot
	for i in range(n - 2, 0, -1):
		m[i] -= m[i + 1] * c[i]
	for i in n - 1:
		var parts := maxi(1, ceili(h[i] / STEP_M))
		for s in range(1, parts + 1):
			var b := float(s) / parts
			var a := 1.0 - b
			var bend := m[i] * (a * a * a - a) + m[i + 1] * (b * b * b - b)
			points.append(knots[i] * a + knots[i + 1] * b + bend * (h[i] * h[i] / 6.0))
		samples.append(points.size() - 1)
	return [points, samples]
