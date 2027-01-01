class_name NavGrid
extends RefCounted
## The hidden fine navigation grid of the continuous battle map (TASK-206, ADR 0029 decision 3):
## square cells of NavigationSettings.cell_size_m (default 8 m) over TacticalMap.bounds_m, with
## A* paths smoothed by string pulling and the reachable area (isochrone) of the same search.
##
## Cells: a cell takes the terrain cost of the map hex containing its centre (closed when that
## is impassable or off the map, and the outer ring of cells is always closed); a cell whose
## centre lies on a road strip (TacticalMap.road_at) costs TerrainFeatures.road_move_cost; a
## cell on a river strip (TacticalMap.river_at), or crossed by a river link's centre line (so a
## river is a 4-connected barrier at any width), is a river cell unless it is a road cell (a
## bridge). Stepping into a river cell from a non-river cell adds
## NavigationSettings.river_crossing_m of cost-1 ground.
##
## Costs are integers, COST_PER_M per metre of cost-1 ground: a straight step into a cell costs
## round(cell_size_m * COST_PER_M) times the cell's cost, a diagonal step ceil(cell_size_m *
## sqrt(2) * COST_PER_M) times it (rounded up so a straight segment never costs more than the
## steps it replaces) (8-connected, no cutting past a closed corner). A budget is
## metres of path times terrain cost in the same units (cost_of()).
##
## The cost of a path (find_path, NavArea.cost_at) is the optimal grid cost from the cell of
## `from` to the cell of the destination, so a point is reachable exactly when its cell is in
## the reachable area. The returned path is the grid path smoothed by string pulling: a shortcut
## is taken only when every cell it touches is open, it keeps clear of every obstacle circle and
## its own cost (length per cell times cost, plus river crossings) is not above the grid cost it
## replaces; so walking the smoothed path between grid points never costs more than `cost` (up to
## the rounding of each segment to whole units). Only the two end legs – from `from` to the
## centre of its cell's neighbour, and into `to` – are not compared: when `from` / `to` lie off
## their cells' centres they may add up to about a cell of walking. A destination in the start
## cell costs 0 and is reached only by the straight segment, if it misses every circle.
##
## Obstacles are circles, PackedVector3Array of (x, y, radius) in metres (other units'
## footprints, ADR 0029 decision 5): every cell that overlaps one is closed for the query (the
## start cell excepted, so a unit can always leave), and a destination inside one is rejected.
## Ties in the search are broken by a fixed neighbour order (E, W, S, N, SE, SW, NE, NW) and the
## first discovery, so the same inputs give the same path. Results are cached per query (this
## grid belongs to one map version; the query key holds the unit's position, budget and
## obstacles). Pure, read-only after build(); no randomness.

## Fixed-point cost units per metre of cost-1 ground.
const COST_PER_M := 100
## Cached reachable areas and paths per grid (oldest dropped first).
const _AREA_CACHE_SIZE := 32
const _PATH_CACHE_SIZE := 64
## Metres around a hex edge within which a cell's hex is decided by TacticalMap.hex_at.
const _EDGE_EPS := 0.01
const _INF := NavArea.UNREACHED
const _NATIVE_CLASS := &"NativeNav"

## The search runs in the native library when it is there (TASK-298); false: always in GDScript.
static var use_native := true

## Side of one cell in metres.
var cell_size_m := 8.0
## Metre position of the top-left (north-west) corner of cell 0.
var origin_m := Vector2.ZERO
## Cells per row / column (cell index = y * width + x).
var width := 0
var height := 0

var _map: TacticalMap
## Terrain or road cost per metre of each cell; 0 = closed.
var _cost := PackedInt32Array()
var _open := PackedByteArray()
var _road := PackedByteArray()
## 1 = river cell (not on a road).
var _river := PackedByteArray()
var _straight := 0
var _diagonal := 0
var _crossing := 0
var _min_cost := 1
## Index offsets of the 8 neighbours: E, W, S, N, SE, SW, NE, NW.
var _offsets := PackedInt32Array()
## NativeNav holding this grid, or null without the library (addons/ef_native).
var _native: RefCounted
## Start cell, budget and obstacles of the last path searched without its area (_asks_once).
var _asked_from: Array = []
var _areas := {}
var _area_keys: Array = []
var _paths := {}
var _path_keys: Array = []


## The navigation grid of `map` (settings: NavigationSettings.default() when null).
static func build(map: TacticalMap, settings: NavigationSettings = null) -> NavGrid:
	var s := settings if settings != null else NavigationSettings.default()
	var nav := NavGrid.new()
	nav._map = map
	nav.cell_size_m = s.cell_size_m
	var cs := nav.cell_size_m
	nav.origin_m = map.bounds_m.position - Vector2(cs, cs)
	nav.width = ceili(map.bounds_m.size.x / cs) + 2
	nav.height = ceili(map.bounds_m.size.y / cs) + 2
	nav._straight = roundi(cs * COST_PER_M)
	# Rounded up, so a straight segment never costs more than the grid steps it replaces.
	nav._diagonal = ceili(cs * sqrt(2.0) * COST_PER_M)
	nav._crossing = roundi(s.river_crossing_m * COST_PER_M)
	var w := nav.width
	nav._offsets = PackedInt32Array([1, -1, w, -w, w + 1, w - 1, -w + 1, -w - 1])
	nav._build_cells()
	nav._map = null  # only read by the build; the map owns the grid (TacticalMap.nav)
	nav._native = nav._make_native()
	return nav


## Whether the native library is loaded.
static func has_native() -> bool:
	return ClassDB.class_exists(_NATIVE_CLASS)


func _make_native() -> RefCounted:
	if not has_native():
		return null
	var native: RefCounted = ClassDB.instantiate(_NATIVE_CLASS)
	var steps := PackedInt32Array([_straight, _diagonal, _crossing, _min_cost])
	native.call(&"setup", Vector2i(width, height), cell_size_m, origin_m, steps, _cost, _river)
	return native


## Cost units of `metres` of ground of terrain cost `terrain_cost` (a budget).
static func cost_of(metres: float, terrain_cost: int) -> int:
	return roundi(metres * COST_PER_M) * terrain_cost


## Cost units of walking straight from `a` to `b` over open ground (obstacles ignored): metres in
## each cell times its cost plus the river crossings; -1 when the segment touches a closed cell.
func walk_cost(a: Vector2, b: Vector2) -> int:
	return _segment_cost(a, b, _cost)


func cell_count() -> int:
	return width * height


## Index of the cell containing metre point `p`; -1 outside the grid.
func cell_of(p: Vector2) -> int:
	var x := floori((p.x - origin_m.x) / cell_size_m)
	var y := floori((p.y - origin_m.y) / cell_size_m)
	if x < 0 or y < 0 or x >= width or y >= height:
		return -1
	return y * width + x


## Metre position of the centre of cell `i`.
func cell_centre(i: int) -> Vector2:
	@warning_ignore("integer_division")
	var y := i / width
	return origin_m + Vector2((i - y * width) + 0.5, y + 0.5) * cell_size_m


func is_open(i: int) -> bool:
	return i >= 0 and i < _open.size() and _open[i] == 1


## Cost per metre of cell `i` (terrain, or the road cost); Terrain.IMPASSABLE when closed.
func cell_cost(i: int) -> int:
	return _cost[i] if is_open(i) else Terrain.IMPASSABLE


func is_road(i: int) -> bool:
	return is_open(i) and _road[i] == 1


## Whether cell `i` is a river cell (a road cell over a river is a bridge, not a river cell).
func is_river(i: int) -> bool:
	return is_open(i) and _river[i] == 1


## The cheapest path from `from` to `to` within `budget` (cost units) around `obstacles`:
## {"path": PackedVector2Array from `from` to `to` (smoothed), "cost": int (grid cost)}; an empty
## path and cost -1 when `from` is not in an open cell, `to` is closed, inside an obstacle or out
## of budget. A destination in the start cell costs 0.
func find_path(
	from: Vector2, to: Vector2, budget: int, obstacles := PackedVector3Array()
) -> Dictionary:
	var key := [from, to, budget, obstacles]
	if _paths.has(key):
		return (_paths[key] as Dictionary).duplicate()
	var result := _find_path(from, to, budget, obstacles)
	_remember(_paths, _path_keys, _PATH_CACHE_SIZE, key, result)
	return result.duplicate()


## The area reachable from `from` within `budget` around `obstacles` (see NavArea); the same
## object for the same query while it stays in the cache (read it, never change it).
func reachable_area(from: Vector2, budget: int, obstacles := PackedVector3Array()) -> NavArea:
	# The search depends only on the start cell, so one area serves every point of it.
	var s := cell_of(from)
	var key := [s, budget, obstacles]
	if _areas.has(key):
		return _areas[key]
	var area := NavArea.new()
	area.grid_width = width
	area.grid_height = height
	area.cell_size_m = cell_size_m
	area.origin_m = origin_m
	area.obstacles = obstacles
	if is_open(s) and budget >= 0:
		var found: Dictionary
		var b := mini(budget, _INF - 1)
		if use_native and _native != null:
			found = _native.call(&"search_area", s, b, obstacles)
		else:
			found = _search_area(s, b, obstacles)
		area.cells = found["cells"]
		area.costs = found["costs"]
		area.boundary.assign(found["boundary"])
		area.rect = found["rect"]
		area.dist = found["dist"]
		area.parent = found["parent"]
	_remember(_areas, _area_keys, _AREA_CACHE_SIZE, key, area)
	return area


## The search of reachable_area in GDScript: {"cells", "costs", "boundary", "rect", "dist",
## "parent"} as in NavArea. NativeNav.search_area (native/src/native_nav.cpp) returns exactly the
## same and is checked against this one; change both together.
func _search_area(s: int, budget: int, obstacles: PackedVector3Array) -> Dictionary:
	var search := _search(s, budget, _query_costs(s, obstacles))
	var dist: PackedInt32Array = search["dist"]
	var order: PackedInt32Array = search["order"]
	var parent: PackedInt32Array = search["parent"]
	var costs := PackedInt32Array()
	costs.resize(order.size())
	for k in order.size():
		costs[k] = dist[order[k]]
	# Keep only the rows / columns the budget can reach (a step moves at most one cell and
	# costs at least a straight step of the cheapest cell).
	@warning_ignore("integer_division")
	var r := mini(budget / (_straight * _min_cost) + 1, maxi(width, height))
	@warning_ignore("integer_division")
	var sy := s / width
	var sx := s - sy * width
	var x0 := maxi(0, sx - r)
	var y0 := maxi(0, sy - r)
	var x1 := mini(width - 1, sx + r)
	var y1 := mini(height - 1, sy + r)
	var block_dist := PackedInt32Array()
	var block_parent := PackedInt32Array()
	for y in range(y0, y1 + 1):
		var a := y * width + x0
		var b := y * width + x1 + 1
		block_dist.append_array(dist.slice(a, b))
		block_parent.append_array(parent.slice(a, b))
	return {
		"cells": order,
		"costs": costs,
		"boundary": _outline(dist, order),
		"rect": Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1),
		"dist": block_dist,
		"parent": block_parent,
	}


## Path and cost to `to` from the search tree of the reachable area (so both always agree).
func _find_path(
	from: Vector2, to: Vector2, budget: int, obstacles: PackedVector3Array
) -> Dictionary:
	var none := {"path": PackedVector2Array(), "cost": -1}
	var s := cell_of(from)
	var t := cell_of(to)
	var chain := PackedInt32Array()
	var g := PackedInt32Array()
	if s != t and _asks_once(s, budget, obstacles):
		var way := {}
		if is_open(s) and budget >= 0 and t >= 0 and not _in_a_circle(to, obstacles):
			var b := mini(budget, _INF - 1)
			way = _native.call(&"search_path", s, t, b, obstacles)
		if way.is_empty():
			return none
		chain = way["chain"]
		g = way["costs"]
	else:
		var area := reachable_area(from, budget, obstacles)
		if not area.contains(to):
			return none
		if s == t:
			if from == to:
				return {"path": PackedVector2Array([from]), "cost": 0}
			# No grid path inside one cell: only the straight segment, if it misses every circle.
			if not _clear_of(from, to, obstacles):
				return none
			return {"path": PackedVector2Array([from, to]), "cost": 0}
		chain = area.chain_to(t)
		for c in chain:
			g.append(area.cost_of_cell(c))
	var points := PackedVector2Array()
	for c in chain:
		points.append(cell_centre(c))
	points[0] = from
	points[points.size() - 1] = to
	var path: PackedVector2Array
	if use_native and _native != null:
		path = _native.call(&"smooth", points, g, s, obstacles)
	else:
		path = _smooth(points, g, _query_costs(s, obstacles), obstacles)
	return {"path": path, "cost": g[g.size() - 1]}


## Whether only the way to one goal is worth searching (NativeNav.search_path, the same tree): the
## area is not known yet and this is the first path asked for from there (TASK-292: a unit that
## walks on after every interruption). A second one searches the area, which answers all others.
func _asks_once(s: int, budget: int, obstacles: PackedVector3Array) -> bool:
	if not use_native or _native == null:
		return false
	var key := [s, budget, obstacles]
	if _areas.has(key) or key == _asked_from:
		return false
	_asked_from = key
	return true


func _in_a_circle(p: Vector2, circles: PackedVector3Array) -> bool:
	for circle in circles:
		if p.distance_to(Vector2(circle.x, circle.y)) < circle.z:
			return true
	return false


## Dijkstra from cell `start` over the open cells of `q` (_query_costs) within `budget`. Returns
## {"dist" (_INF where not reached), "parent" (-1 at the start), "order" (settled cells,
## cheapest first)}.
## Neighbours in the fixed order of _offsets; a cost is replaced only when strictly lower, so the
## first discovery wins and the tree is deterministic.
func _search(start: int, budget: int, q: PackedInt32Array) -> Dictionary:
	var n := cell_count()
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(_INF)
	var parent := PackedInt32Array()
	parent.resize(n)
	var order := PackedInt32Array()
	var offsets := _offsets
	var river := _river
	var straight := _straight
	var diagonal := _diagonal
	var crossing := _crossing
	# Binary min-heap of costs and their cells.
	var keys := PackedInt32Array()
	var items := PackedInt32Array()
	dist[start] = 0
	parent[start] = -1
	keys.append(0)
	items.append(start)
	while keys.size() > 0:
		var idx := items[0]
		var g := keys[0]
		var last := keys.size() - 1
		var last_key := keys[last]
		var last_item := items[last]
		keys.resize(last)
		items.resize(last)
		if last > 0:
			var i := 0
			while true:
				var l := 2 * i + 1
				if l >= last:
					break
				var ch := l
				if l + 1 < last and keys[l + 1] < keys[l]:
					ch = l + 1
				if keys[ch] >= last_key:
					break
				keys[i] = keys[ch]
				items[i] = items[ch]
				i = ch
			keys[i] = last_key
			items[i] = last_item
		if g != dist[idx]:
			continue  # A stale heap entry: the cell was reached cheaper since.
		order.append(idx)
		var from_river := river[idx]
		for k in 8:
			var m := idx + offsets[k]
			var c := q[m]
			if c == 0:
				continue
			var step := straight
			if k >= 4:
				# No cutting past a closed corner: both orthogonal neighbours must be open.
				if q[idx + offsets[k & 1]] == 0 or q[idx + offsets[2 + ((k >> 1) & 1)]] == 0:
					continue
				step = diagonal
			var ng := g + step * c
			if river[m] == 1 and from_river == 0:
				ng += crossing
			if ng > budget or ng >= dist[m]:
				continue
			dist[m] = ng
			parent[m] = idx
			var j := keys.size()
			keys.append(ng)
			items.append(m)
			while j > 0:
				var p := (j - 1) >> 1
				if keys[p] <= ng:
					break
				keys[j] = keys[p]
				items[j] = items[p]
				j = p
			keys[j] = ng
			items[j] = m
	return {"dist": dist, "parent": parent, "order": order}


## The cell costs of one query (0 = closed): cells overlapping an obstacle circle closed, `start`
## left open.
func _query_costs(start: int, obstacles: PackedVector3Array) -> PackedInt32Array:
	var q := _cost.duplicate()
	var cs := cell_size_m
	for circle in obstacles:
		var c := Vector2(circle.x, circle.y)
		var r := circle.z
		var x0 := maxi(0, floori((c.x - r - origin_m.x) / cs))
		var x1 := mini(width - 1, floori((c.x + r - origin_m.x) / cs))
		var y0 := maxi(0, floori((c.y - r - origin_m.y) / cs))
		var y1 := mini(height - 1, floori((c.y + r - origin_m.y) / cs))
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var lo := origin_m + Vector2(x, y) * cs
				var nearest := c.clamp(lo, lo + Vector2(cs, cs))
				if nearest.distance_to(c) < r:
					q[y * width + x] = 0
	q[start] = _cost[start]
	return q


## Whether the segment `a` -> `b` keeps clear of every obstacle circle.
func _clear_of(a: Vector2, b: Vector2, obstacles: PackedVector3Array) -> bool:
	for circle in obstacles:
		var c := Vector2(circle.x, circle.y)
		if Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) < circle.z:
			return false
	return true


## String pulling: from each kept point, the farthest later point (galloping, then bisecting)
## whose shortcut is valid (_shortcut_ok); consecutive grid points are always kept.
func _smooth(
	points: PackedVector2Array,
	g: PackedInt32Array,
	q: PackedInt32Array,
	obstacles: PackedVector3Array
) -> PackedVector2Array:
	var out := PackedVector2Array([points[0]])
	var last := points.size() - 1
	var i := 0
	while i < last:
		var lo := i + 1
		var hi := lo + 1
		var step := 1
		while lo < last:
			var cand := mini(lo + step, last)
			if _shortcut_ok(points, g, i, cand, q, obstacles):
				lo = cand
				hi = lo + 1
				step *= 2
			else:
				hi = cand
				break
		while hi - lo > 1:
			@warning_ignore("integer_division")
			var mid := (lo + hi) / 2
			if _shortcut_ok(points, g, i, mid, q, obstacles):
				lo = mid
			else:
				hi = mid
		out.append(points[lo])
		i = lo
	return out


## Whether the straight segment points[i] -> points[j] may replace the grid path between them:
## every cell it passes through open, clear of every obstacle, and its cost not above the grid
## cost between them.
func _shortcut_ok(
	points: PackedVector2Array,
	g: PackedInt32Array,
	i: int,
	j: int,
	q: PackedInt32Array,
	obstacles: PackedVector3Array
) -> bool:
	var a := points[i]
	var b := points[j]
	if not _clear_of(a, b, obstacles):
		return false
	var cost := _segment_cost(a, b, q)
	return cost >= 0 and cost <= g[j] - g[i]


## Cost units of walking straight from `a` to `b`: metres in each cell times its cost, plus the
## river crossings; -1 when the segment touches a cell closed in `q` (passing exactly through
## a cell corner touches both side cells).
func _segment_cost(a: Vector2, b: Vector2, q: PackedInt32Array) -> int:
	# The walk of _trace, inlined without arrays (it runs many times per path).
	var w := width
	var ua := (a - origin_m) / cell_size_m
	var ub := (b - origin_m) / cell_size_m
	var x := floori(ua.x)
	var y := floori(ua.y)
	var ex := floori(ub.x)
	var ey := floori(ub.y)
	var dx := float(ub.x) - float(ua.x)
	var dy := float(ub.y) - float(ua.y)
	var length := a.distance_to(b)
	var sx := 1 if dx > 0.0 else -1
	var sy := 1 if dy > 0.0 else -1
	var t_max_x := INF
	var t_max_y := INF
	var t_dx := INF
	var t_dy := INF
	if dx != 0.0:
		t_dx = absf(1.0 / dx)
		t_max_x = ((x + (1 if sx > 0 else 0)) - float(ua.x)) / dx
	if dy != 0.0:
		t_dy = absf(1.0 / dy)
		t_max_y = ((y + (1 if sy > 0 else 0)) - float(ua.y)) / dy
	var t := 0.0
	var guard := absi(ex - x) + absi(ey - y) + 2
	var metres := 0.0
	var crossings := 0
	var prev_river := -1
	while true:
		if x <= 0 or y <= 0 or x >= w - 1 or y >= height - 1:
			return -1  # The outer ring is closed.
		var c := y * w + x
		var t_next := minf(minf(t_max_x, t_max_y), 1.0)
		# A cell the segment only touches (a start exactly on its edge, leaving it) is skipped.
		if t_next > t:
			var cost := q[c]
			if cost == 0:
				return -1
			metres += (t_next - t) * length * cost
			var r := _river[c]
			if r == 1 and prev_river == 0:
				crossings += 1
			prev_river = r
		if t_next >= 1.0 or (x == ex and y == ey) or guard <= 0:
			break
		guard -= 1
		t = t_next
		if absf(t_max_x - t_max_y) <= 1e-9:
			# Exactly through a corner: both side cells must be open.
			if q[c + sx] == 0 or q[c + sy * w] == 0:
				return -1
			x += sx
			y += sy
			t_max_x += t_dx
			t_max_y += t_dy
			guard -= 1
		elif t_max_x < t_max_y:
			x += sx
			t_max_x += t_dx
		else:
			y += sy
			t_max_y += t_dy
	return roundi(metres * COST_PER_M) + crossings * _crossing


## The cells the segment `a` -> `b` passes through, in order (Amanatides-Woo), with the metres
## of the segment in each: [PackedInt32Array cells (-1 outside the grid), PackedFloat64Array].
## Where it passes exactly through a corner, both side cells are listed with 0 m.
func _trace(a: Vector2, b: Vector2) -> Array:
	var ids := PackedInt32Array()
	var lengths := PackedFloat64Array()
	var ua := (Vector2(a) - origin_m) / cell_size_m
	var ub := (Vector2(b) - origin_m) / cell_size_m
	var x := floori(ua.x)
	var y := floori(ua.y)
	var ex := floori(ub.x)
	var ey := floori(ub.y)
	var dx := float(ub.x) - float(ua.x)
	var dy := float(ub.y) - float(ua.y)
	var length := a.distance_to(b)
	var sx := 1 if dx > 0.0 else -1
	var sy := 1 if dy > 0.0 else -1
	var t_max_x := INF
	var t_max_y := INF
	var t_dx := INF
	var t_dy := INF
	if dx != 0.0:
		t_dx = absf(1.0 / dx)
		t_max_x = ((x + (1 if sx > 0 else 0)) - float(ua.x)) / dx
	if dy != 0.0:
		t_dy = absf(1.0 / dy)
		t_max_y = ((y + (1 if sy > 0 else 0)) - float(ua.y)) / dy
	var t := 0.0
	var guard := absi(ex - x) + absi(ey - y) + 2
	while true:
		var t_next := minf(minf(t_max_x, t_max_y), 1.0)
		ids.append(_index(x, y))
		lengths.append((t_next - t) * length)
		if t_next >= 1.0 or (x == ex and y == ey) or guard <= 0:
			break
		guard -= 1
		t = t_next
		if absf(t_max_x - t_max_y) <= 1e-9:
			ids.append(_index(x + sx, y))
			lengths.append(0.0)
			ids.append(_index(x, y + sy))
			lengths.append(0.0)
			x += sx
			y += sy
			t_max_x += t_dx
			t_max_y += t_dy
			guard -= 1
		elif t_max_x < t_max_y:
			x += sx
			t_max_x += t_dx
		else:
			y += sy
			t_max_y += t_dy
	return [ids, lengths]


func _index(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= width or y >= height:
		return -1
	return y * width + x


## The outline of the reached cells `cells` (`dist` below _INF): closed loops of cell corners in
## metres, without the repeated first point and without collinear points. Each loop runs
## clockwise on the map (y south) around reached ground, so holes run the other way; cells that
## touch only at a corner get separate loops. Even-odd over all loops gives the area.
func _outline(dist: PackedInt32Array, cells: PackedInt32Array) -> Array[PackedVector2Array]:
	var w := width
	var cw := w + 1
	var first := {}
	var second := {}
	var starts := PackedInt32Array()
	for i in cells:
		@warning_ignore("integer_division")
		var y := i / w
		var v := y * cw + (i - y * w)
		if dist[i - w] == _INF:
			_add_edge(first, second, starts, v, v + 1)
		if dist[i + 1] == _INF:
			_add_edge(first, second, starts, v + 1, v + 1 + cw)
		if dist[i + w] == _INF:
			_add_edge(first, second, starts, v + 1 + cw, v + cw)
		if dist[i - 1] == _INF:
			_add_edge(first, second, starts, v + cw, v)
	var loops: Array[PackedVector2Array] = []
	for s in starts:
		if not first.has(s):
			continue
		var loop := PackedVector2Array()
		var v := s
		var dir := 0
		var prev_dir := 0x7fffffff
		while true:
			var e: int = first.get(v, -1)
			if e < 0:
				break
			if second.has(v):
				# A saddle: turn right of the incoming direction (keeps corner-touching areas apart).
				var alt: int = second[v]
				if dir != 0 and alt - v == _right_of(dir, cw):
					e = alt
					second.erase(v)
				else:
					first[v] = alt
					second.erase(v)
			else:
				first.erase(v)
			dir = e - v
			if dir != prev_dir:
				@warning_ignore("integer_division")
				var vy := v / cw
				loop.append(origin_m + Vector2(v - vy * cw, vy) * cell_size_m)
				prev_dir = dir
			v = e
			if v == s:
				break
		if loop.size() >= 3:
			loops.append(loop)
	return loops


static func _add_edge(
	first: Dictionary, second: Dictionary, starts: PackedInt32Array, from: int, to: int
) -> void:
	if first.has(from):
		second[from] = to
	else:
		first[from] = to
		starts.append(from)


## The corner-index step to the right of corner step `dir` (y south): east -> south -> west ->
## north -> east.
static func _right_of(dir: int, cw: int) -> int:
	if dir == 1:
		return cw
	if dir == cw:
		return -1
	if dir == -1:
		return -cw
	return 1


static func _remember(
	cache: Dictionary, keys: Array, size: int, key: Array, value: Variant
) -> void:
	if keys.size() >= size:
		cache.erase(keys.pop_front())
	cache[key] = value
	keys.append(key)


func _build_cells() -> void:
	var n := cell_count()
	_cost.resize(n)
	_open.resize(n)
	_road.resize(n)
	_river.resize(n)
	_stamp_hexes()
	for x in width:
		_cost[x] = 0
		_cost[n - 1 - x] = 0
	for y in height:
		_cost[y * width] = 0
		_cost[y * width + width - 1] = 0
	for i in n:
		_open[i] = 1 if _cost[i] > 0 else 0
	for strip in _map.link_strips(true):
		_stamp_strip(strip, true)
	for strip in _map.link_strips(false):
		_stamp_strip(strip, false)
		for c: int in _trace(strip[0], strip[1])[0] as PackedInt32Array:
			if c >= 0 and _open[c] == 1:
				_river[c] = 1
	var road_cost := Terrain.features().road_move_cost
	_min_cost = _INF
	for i in n:
		if _open[i] == 0:
			continue
		if _road[i] == 1:
			_cost[i] = road_cost
			_river[i] = 0
		_min_cost = mini(_min_cost, _cost[i])
	if _min_cost == _INF:
		_min_cost = 1


## Writes each passable hex's terrain cost into the cells whose centres lie in it: per cell row
## the x range of the pointy-top hexagon; cells within _EDGE_EPS of its edge ask hex_at.
func _stamp_hexes() -> void:
	var grid := _map.grid()
	var cs := cell_size_m
	var r := Hex.SIZE * _map.metres_per_unit
	var half_w := r * Hex.SQRT3 * 0.5
	for c in grid.coords():
		var cost := grid.move_cost(c)
		if cost == Terrain.IMPASSABLE:
			continue
		var centre := _map.hex_centre(c)
		var y0 := maxi(0, ceili((centre.y - r - _EDGE_EPS - origin_m.y) / cs - 0.5))
		var y1 := mini(height - 1, floori((centre.y + r + _EDGE_EPS - origin_m.y) / cs - 0.5))
		for y in range(y0, y1 + 1):
			var yc := origin_m.y + (y + 0.5) * cs
			var dy := absf(yc - centre.y)
			var half := half_w if dy <= r * 0.5 else 2.0 * half_w * (1.0 - dy / r)
			if half < -_EDGE_EPS:
				continue
			var x0 := maxi(0, ceili((centre.x - half - _EDGE_EPS - origin_m.x) / cs - 0.5))
			var x1 := mini(width - 1, floori((centre.x + half + _EDGE_EPS - origin_m.x) / cs - 0.5))
			var row := y * width
			for x in range(x0, x1 + 1):
				var xc := origin_m.x + (x + 0.5) * cs
				if absf(absf(xc - centre.x) - half) <= 2.0 * _EDGE_EPS:
					if _map.hex_at(Vector2(xc, yc)) != c:
						continue
				_cost[row + x] = cost


## Flags the open cells whose centres lie within the strip's half width of its segment.
func _stamp_strip(strip: Array, road: bool) -> void:
	var a: Vector2 = strip[0]
	var b: Vector2 = strip[1]
	var hw: float = strip[2]
	var cs := cell_size_m
	var x0 := maxi(0, floori((minf(a.x, b.x) - hw - origin_m.x) / cs))
	var x1 := mini(width - 1, floori((maxf(a.x, b.x) + hw - origin_m.x) / cs))
	var y0 := maxi(0, floori((minf(a.y, b.y) - hw - origin_m.y) / cs))
	var y1 := mini(height - 1, floori((maxf(a.y, b.y) + hw - origin_m.y) / cs))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var i := y * width + x
			if _open[i] == 0:
				continue
			var p := cell_centre(i)
			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) <= hw:
				if road:
					_road[i] = 1
				else:
					_river[i] = 1
