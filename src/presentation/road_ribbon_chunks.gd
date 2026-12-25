class_name RoadRibbonChunks
extends RefCounted
## The real-road ribbon (RoadRibbons) planned per cell of a regular grid (TASK-275b): the union of
## all cells' arrays is the whole-cut `RoadRibbons.mesh` as a multiset of triangles, every triangle
## in exactly one cell, so the road ribbon can be a ChunkLayer (RoadRibbonField) built near the
## camera first instead of for the whole cut before the first frame.
##
## The whole-cut part is cheap and made once (`_init`): the run boxes in buckets, the drawing
## order, the junction inputs and the bridge circles (the courses are RoadRibbons' cache). A cell's
## plan (`plan`, pure, any thread) finds the runs near it and builds only what it needs:
## - the junctions (RoadJunctions.build_near) of the nodes within NODE_MARGIN_M of the cell, with
##   their arms counted within COUNT_REACH_M more – each is the whole-cut junction;
## - every run near the cell with RoadRibbons.append_run on its whole course, keeping only the
##   intervals between two cross sections the cell owns: an interval whose centreline midpoint
##   lies within OWN_RADIUS_M of a junction node belongs to the cell of the nearest such node (it
##   is drawn with the junction's patches, which cover its verge: one mesh keeps their order),
##   else to the cell of its midpoint. A cross section shared by two cells is computed from the
##   whole run in both, so both copies are bit-identical (no gap, no overlap);
## - the patches of the junctions whose node lies in the cell.
## Arrays as RoadRibbons.mesh: runs in drawing order, then patches in node order.

## An interval within this many metres of a junction node (its centreline midpoint) is drawn by
## the node's cell: the junction patches cover the arms' verges up to their cuts.
const OWN_RADIUS_M := 48.0
## Farthest a sidewalk's outer edge or a road's edge lies from its course; how far a sidewalk that
## is cut at another cell's road runs on under its edge.
const MAX_BESIDE_M := 16.0
const EDGE_UNDER_M := 0.15
## Runs within this of a cell may own an interval of it (OWN_RADIUS_M, a section step, a cap).
const STRIP_MARGIN_M := OWN_RADIUS_M + 2.0 * RoadRibbons.MAX_STEP_M + 8.0
## Junction nodes within this of a cell are built: every cut that shapes a section the cell draws
## (MAX_CUT_M from its node, three section steps for the neighbours of a piece end, sections up to
## OWN_RADIUS_M outside the cell) and every node that may claim an interval near the cell
## (2 x OWN_RADIUS_M), with a margin.
const NODE_MARGIN_M := OWN_RADIUS_M + RoadJunctions.MAX_CUT_M + 3.0 * RoadRibbons.MAX_STEP_M + 12.0
## Side of a bucket of the run index, metres.
const BUCKET_M := 512.0
## Side of a cell of the road length map (`length_in`), metres.
const LENGTH_CELL_M := 256.0
## Runs per worker block of the index.
const INDEX_BLOCK := 2048

## TASK-274b: what is paved in the towns (null: nothing), set before the first plan.
var paving: TownPaving
var _roads: RoadGeometry
var _courses: Array[PackedVector2Array] = []
var _info: Dictionary = {}
var _widths: RoadDrawnWidths
## The bridge sites (TASK-275h: per chunk; a fixed list for tests and the hex-ribbon maps).
var _sites: BridgeSiteLookup
var _mpu := 1.0
## Run -> its index in the drawing order (RoadRibbons.drawn_runs), -1 = not drawn.
var _position := PackedInt32Array()
var _order: Array[int] = []
## Per run its box (course and raw polyline, metres).
var _boxes: Array[Rect2] = []
## Vector2i bucket -> Array of the runs whose box touches it (ascending).
var _buckets := {}
## Vector2i length cell -> metres of course whose segment midpoint lies in it.
var _length := {}
## The junctions the cells built (TASK-275i: neighbouring cells share most of theirs).
var _memo := RoadJunctions.Memo.new()
## The runs' strip numbers (TASK-275i: a run crosses many cells).
var _strip_styles := RoadRibbons.StripStyles.new()
## The height profile of the grade-separated crossings (TASK-255; null: everything draped) and the
## earth under it (TASK-301), both there after `finish_elevation`.
var _elevation: RoadElevation
var _earthworks := RoadEarthworks.new()
var _paved := {}
var _paved_mutex := Mutex.new()
## The worker job that makes them: [RoadElevation or null, RoadEarthworks, ms, ms].
var _solving: WorkerJob


## The index of `grid`'s real roads; `bridge_sites` as RoadRibbons.mesh (bridge runs are cut
## under their decks), or `lookup` (TASK-275h: the sites near a cell are asked for when it is
## planned); `threads`: the run boxes in blocks on the pool (the same index). `drape` (TASK-255):
## Callable(points: PackedVector2Array world units) -> PackedVector3Array, the ribbon's exact
## drape; when valid the grade-separated crossings are solved (RoadElevation) on that ground and
## the raised runs' vertices carry their heights (`raise`). `exact` (as `drape`, optional): the
## ground asked for the profile and the embankments, whose points lie metres apart (a lattice drape
## asks for up to four heights each). With `threads` they are made on a worker and
## `finish_elevation` must be called before the first `plan`. `rails` (TASK-306): Callable(index:
## RoadRibbonChunks) -> Callable(course), called once the index is made and before that worker
## starts: the railways the road bridges pass over (RoadElevation.solve). Main thread (loads
## the style rules).
func _init(
	grid: HexGrid,
	bridge_sites: Array[Dictionary] = [],
	threads := false,
	lookup: BridgeSiteLookup = null,
	drape := Callable(),
	exact := Callable(),
	rails := Callable()
) -> void:
	_roads = grid.roads()
	_mpu = MapScale.metres_per_unit
	RoadRibbons.load_rules()
	_courses = RoadRibbons.courses(grid)
	_info = RoadRibbons.junction_info(grid)
	_widths = _info["widths"]
	_sites = lookup if lookup != null else BridgeSiteLookup.fixed(bridge_sites)
	_order = RoadRibbons.drawn_runs(_roads)
	_position.resize(_roads.run_count())
	_position.fill(-1)
	for k in _order.size():
		_position[_order[k]] = k
	# Boxes and road lengths in blocks of runs (on the pool with `threads`), joined in order.
	var parts := WorkerBlocks.run(
		ceili(_roads.run_count() / float(INDEX_BLOCK)), _index_block, threads, "Road index"
	)
	for part: Array in parts:
		_boxes.append_array(part[0])
		var lengths: Dictionary = part[1]
		for cell: Vector2i in lengths:
			_length[cell] = float(_length.get(cell, 0.0)) + float(lengths[cell])
	for run in _boxes.size():
		var box := _boxes[run]
		var first := Vector2i((box.position / BUCKET_M).floor())
		var last := Vector2i((box.end / BUCKET_M).floor())
		for x in range(first.x, last.x + 1):
			for y in range(first.y, last.y + 1):
				(_buckets.get_or_add(Vector2i(x, y), []) as Array).append(run)
	if drape.is_valid():
		var ground := exact if exact.is_valid() else drape
		var over: Callable = rails.call(self) if rails.is_valid() else Callable()
		_solving = WorkerJob.start(_solve_elevation.bind(ground, over), threads, "Road elevation")
		if not threads:
			finish_elevation()


## Whether `finish_elevation` would not wait.
func elevation_done() -> bool:
	return _solving == null or _solving.done()


## Takes over the height profile and the embankments from the worker. Main thread.
func finish_elevation() -> void:
	if _solving == null:
		return
	var made: Variant = _solving.result()
	_solving = null
	if not made is Array or made[0] == null:
		return
	_elevation = made[0]
	_earthworks = made[1]
	print(
		"Road elevation: %.0f ms, embankments %.0f ms, %s" % [made[2], made[3], _elevation.stats()]
	)


## Drops the worker job (the owner goes away before it was taken over).
func discard_elevation() -> void:
	if _solving != null:
		_solving.discard()
		_solving = null


## The grade-separated crossings on the ground of `drape` (metres in and out); river bridge runs
## (a bridge site covers them) are left to the bridges. As `_solving` gives it. Any thread.
func _solve_elevation(drape: Callable, rails: Callable) -> Array:
	var started := Time.get_ticks_usec()
	var mpu := _mpu
	var ground := func(points: PackedVector2Array) -> PackedFloat32Array:
		var units := PackedVector2Array()
		units.resize(points.size())
		for k in points.size():
			units[k] = points[k] / mpu
		var draped: PackedVector3Array = drape.call(units)
		var out := PackedFloat32Array()
		out.resize(draped.size())
		for k in draped.size():
			out[k] = draped[k].y * mpu
		return out
	var solved := RoadElevation.solve(
		_roads, _courses, ground, _info["half"], _info["verge"], runs_in, is_river_bridge, rails
	)
	var spent := (Time.get_ticks_usec() - started) / 1000.0
	if solved.is_empty():
		return [null, null, spent, 0.0]
	started = Time.get_ticks_usec()
	var earth := RoadEarthworks.of(solved, ground, _info["half"], _info["verge"])
	return [solved, earth, spent, (Time.get_ticks_usec() - started) / 1000.0]


## Whether a bridge site covers `run`: its deck is the river bridge's. Any thread.
func is_river_bridge(run: int) -> bool:
	return not _circles_of(run).is_empty()


## The raised roads' profile (TASK-255; null: none).
func elevation() -> RoadElevation:
	return _elevation


## The earth under the raised roads (empty: none).
func earthworks() -> RoadEarthworks:
	return _earthworks


## How wide the roads are drawn along their courses.
func widths() -> RoadDrawnWidths:
	return _widths


## Per run the carriageway half width at its widest place, metres.
func half_widths() -> PackedFloat32Array:
	return _info["half"]


## Per run the verge width, metres.
func verges() -> PackedFloat32Array:
	return _info["verge"]


## Block `b` of the runs: [their boxes, Vector2i length cell -> metres of drawn course].
func _index_block(b: int) -> Array:
	var boxes: Array[Rect2] = []
	var lengths := {}
	for run in range(b * INDEX_BLOCK, mini(_roads.run_count(), (b + 1) * INDEX_BLOCK)):
		var course := _courses[run]
		var lo := Vector2.INF
		var hi := -Vector2.INF
		for p in course:
			lo = lo.min(p)
			hi = hi.max(p)
		for p in _roads.run_polyline(run):
			lo = lo.min(p)
			hi = hi.max(p)
		boxes.append(Rect2(lo, hi - lo) if lo.x <= hi.x else Rect2())
		if _position[run] < 0:
			continue
		for k in range(1, course.size()):
			var cell := Vector2i(((course[k - 1] + course[k]) * (0.5 / LENGTH_CELL_M)).floor())
			lengths[cell] = float(lengths.get(cell, 0.0)) + course[k - 1].distance_to(course[k])
	return [boxes, lengths]


## Whether there is no drawn run.
func is_empty() -> bool:
	return _order.is_empty()


## The bridge sites whose point lies in `rect` (world units, half-open; BridgeSiteLookup.sites_in):
## pure, cached, any thread (the decks of a chunk, the road furniture).
func sites_in(rect: Rect2) -> Array[Dictionary]:
	return _sites.sites_in(rect)


## The bridge site lookup.
func site_lookup() -> BridgeSiteLookup:
	return _sites


## Metres of drawn road course in `rect` (world units; LENGTH_CELL_M cells by their centre):
## the plan cost estimate (RoadRibbonField slices a chunk by it).
func length_in(rect: Rect2) -> float:
	var metres := Rect2(rect.position * _mpu, rect.size * _mpu)
	var first := Vector2i((metres.position / LENGTH_CELL_M).floor())
	var last := Vector2i((metres.end / LENGTH_CELL_M).ceil())
	var total := 0.0
	for x in range(first.x, last.x):
		for y in range(first.y, last.y):
			var centre := (Vector2(x, y) + Vector2.ONE * 0.5) * LENGTH_CELL_M
			if metres.has_point(centre):
				total += float(_length.get(Vector2i(x, y), 0.0))
	return total


## The ribbon arrays of grid cell `cell` (world units: the square `origin` + `cell` * `size`,
## side `size`), as RoadRibbons.mesh ("points" world XZ before the drape, "indices", "uv", "dirs",
## "custom0", "custom1", "lift"). Pure: the same for the same cell, on any thread, in any order.
func plan(origin: Vector2, size: float, cell: Vector2i) -> Dictionary:
	var out := RoadRibbons.MeshArrays.new()
	var rect := Rect2((origin + Vector2(cell) * size) * _mpu, Vector2.ONE * size * _mpu)
	var node_rect := rect.grow(NODE_MARGIN_M)
	var count_rect := node_rect.grow(RoadJunctions.COUNT_REACH_M)
	var near := runs_in(count_rect)
	var info := _paved_info()
	if paving != null:
		var owns := func(p: Vector2) -> bool: return _cell_of(p, origin, size) == cell
		paving.parking.append(out, rect.grow(TownParking.PIECE_M), owns, _mpu)
		paving.pitches.append(out, rect.grow(TownParking.PIECE_M), owns, _mpu)
	if near.is_empty():
		return out.to_dictionary()
	var skip: PackedByteArray = info["skip"]
	var joins := RoadJunctions.build_near(_courses, info, near, count_rect, node_rect, _memo)
	var strip_rect := rect.grow(STRIP_MARGIN_M)
	var positions := PackedInt32Array()
	for run in near:
		if _position[run] >= 0 and skip[run] == 0 and _boxes[run].intersects(strip_rect, true):
			positions.append(_position[run])
	positions.sort()
	var strips: Array[int] = []
	for k in positions:
		strips.append(_order[k])
	var nodes := RoadRibbons.end_nodes(_roads, strips)
	var claims := Claims.new(joins["patches"], rect.grow(OWN_RADIUS_M + 1.0))
	var owner := RoadRibbons.Owner.new(
		func(centres: PackedVector2Array) -> PackedByteArray:
			return _owned(centres, claims, [origin, size, cell]),
		strip_rect,
		_strip_styles,
		_elevation
	)
	for run in strips:
		var circles := _circles_of(run)
		var look := paving.look(run) if paving != null else null
		if look != null:
			var last := _courses[run].size() - 1
			TownPavingMesh.append_run(
				out, _roads, run, look, last, nodes, circles, joins, _mpu, owner
			)
			continue
		RoadRibbons.append_run(out, _roads, run, _widths, nodes, circles, joins, _mpu, owner)
	for patch: Dictionary in joins["patches"]:
		if _cell_of(patch["node"], origin, size) == cell:
			var base := out.points.size()
			RoadPatchMesh.append(out, patch, _mpu)
			if _elevation != null:
				_raise_patch(out, base, patch["node"])
	if not out.under.is_empty() or not out.base.is_empty():
		TownPavingMesh.cut(
			out, _foreign_roads(strips, claims, joins["patches"], [origin, size, cell]), _mpu
		)
	return out.to_dictionary()


## The carriageways (metres, convex pieces) near the cell `grid` ([origin, size, cell]) that other
## cells draw: the order in one mesh keeps no sidewalk off them (TownPavingMesh.cut).
func _foreign_roads(
	strips: Array[int], claims: Claims, patches: Array, grid: Array
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var rect := Rect2((grid[0] + Vector2(grid[2]) * grid[1]) * _mpu, Vector2.ONE * grid[1] * _mpu)
	var reach := rect.grow(OWN_RADIUS_M + MAX_BESIDE_M)
	for run in strips:
		var look := paving.look(run)
		var points: PackedVector2Array
		var along: PackedFloat32Array
		if look != null:
			points = look.points
		else:
			var dense := _widths.sections(run)
			points = dense[0]
			along = dense[1]
		var first := points.size()
		var last := -1
		for k in points.size():
			if reach.has_point(points[k]):
				first = mini(first, k)
				last = k
		if last < 0:
			continue
		first = maxi(first - 1, 0)
		points = points.slice(first, last + 2)
		var keep := _owned(points, claims, grid)
		# (a little narrower: the sidewalk runs on under the road's edge)
		for i in keep.size():
			# The neighbour of a foreign interval too: a junction may cut it short and pass it on.
			# That an own road is cut out as well does not show.
			if (
				keep[i] != 0
				and keep[maxi(i - 1, 0)] != 0
				and keep[mini(i + 1, keep.size() - 1)] != 0
			):
				continue
			if look != null and look.drawn[first + i] == 0:
				continue
			var half := -EDGE_UNDER_M
			if look != null:
				half += minf(look.half[first + i], look.half_to[first + i])
			else:
				half += minf(
					_widths.half_at(run, along[first + i]),
					_widths.half_at(run, along[first + i + 1])
				)
			var t := (points[i + 1] - points[i]).normalized()
			var side := Vector2(-t.y, t.x) * half
			var a := points[i]
			var b := points[i + 1]
			out.append(PackedVector2Array([a - side, b - side, b + side, a + side]))
	for patch: Dictionary in patches:
		var ring: PackedVector2Array = patch["points"]
		if ring.size() >= 3 and _cell_of(patch["node"], grid[0], grid[1]) != grid[2]:
			if reach.has_point(patch["node"]):
				out.append(ring)
	return out


## The junction inputs, with the paving of the towns (made ready here on the first plan).
func _paved_info() -> Dictionary:
	if paving == null:
		return _info
	paving.prepare(self)
	_paved_mutex.lock()
	if _paved.is_empty():
		_paved = paved_info(_info, paving)
	var result := _paved
	_paved_mutex.unlock()
	return result


## `info` (RoadRibbons.junction_info) as RoadJunctions reads it with `paving` (prepared).
static func paved_info(info: Dictionary, paved: TownPaving) -> Dictionary:
	var out := info.duplicate()
	var skip: PackedByteArray = (info["skip"] as PackedByteArray).duplicate()
	for run in skip.size():
		if paved.skip[run] != 0:
			skip[run] = 1
	out["skip"] = skip
	out["paving"] = paved
	return out


## The real roads and their courses (RoadRibbons.courses).
func roads() -> RoadGeometry:
	return _roads


func courses() -> Array[PackedVector2Array]:
	return _courses


## TASK-255: the vertices of a junction patch from `base` on take the height of the raised run
## nearest to each (RoadElevation.height_near), when a raised run touches the patch's node.
func _raise_patch(out: RoadRibbons.MeshArrays, base: int, node: Vector2) -> void:
	if _elevation.height_near(node, node) <= RoadElevation.NONE:
		return
	out.pad_raise()
	for k in range(base, out.points.size()):
		var height := _elevation.height_near(out.points[k] * _mpu, node)
		out.raise[k] = height / _mpu if height > RoadElevation.NONE else RoadRibbons.RAISE_NONE


## The deck circles (RoadRibbons.site_circles) that may cut run `run`: none for a run that is not
## a bridge, else every site whose deck may reach the run's box (a cut depends only on the circles
## covering the run's points, so these give the whole-cut cut).
func _circles_of(run: int) -> Array[Vector3]:
	if not _roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE):
		return []
	var box := _boxes[run]
	var units := Rect2(box.position / _mpu, box.size / _mpu)
	if not _sites.may_reach(units):
		return []
	return RoadRibbons.site_circles(_sites.sites_near(units), _mpu)


## The runs whose box touches `rect` (metres), ascending.
func runs_in(rect: Rect2) -> PackedInt32Array:
	var first := Vector2i((rect.position / BUCKET_M).floor())
	var last := Vector2i((rect.end / BUCKET_M).floor())
	var seen := {}
	var result := PackedInt32Array()
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			for run: int in _buckets.get(Vector2i(x, y), []):
				if seen.has(run) or not _boxes[run].intersects(rect, true):
					continue
				seen[run] = true
				result.append(run)
	result.sort()
	return result


## The grid cell (world units, `origin`, side `size`) of point `p` in metres.
func _cell_of(p: Vector2, origin: Vector2, size: float) -> Vector2i:
	var at := p / _mpu
	return Vector2i(floori((at.x - origin.x) / size), floori((at.y - origin.y) / size))


## Per interval between the sections `centres` (metres): 1 when the cell `grid` ([origin, size,
## cell]) draws it (`Claims.keep_mask`).
func _owned(centres: PackedVector2Array, claims: Claims, grid: Array) -> PackedByteArray:
	return claims.keep_mask(centres, grid[0], grid[1], grid[2], _mpu)


## The junction nodes that claim the intervals near them (OWN_RADIUS_M), rasterised over the
## cell grown by OWN_RADIUS_M (`area`, metres; a midpoint outside it is never the cell's).
class Claims:
	extends RefCounted
	## Raster pixel side, metres.
	const PIXEL_M := 16.0
	var _area := Rect2()
	var _width := 0
	var _height := 0
	## Per pixel the index of its node list in _lists, -1 = no node within reach.
	var _pixels := PackedInt32Array()
	var _lists: Array[PackedVector2Array] = []

	func _init(patches: Array, area: Rect2) -> void:
		_area = area
		_width = ceili(area.size.x / PIXEL_M)
		_height = ceili(area.size.y / PIXEL_M)
		_pixels.resize(_width * _height)
		_pixels.fill(-1)
		var seen := {}
		var reach := RoadRibbonChunks.OWN_RADIUS_M + PIXEL_M
		for patch: Dictionary in patches:
			var node: Vector2 = patch["node"]
			if seen.has(node):
				continue
			seen[node] = true
			var lo := Vector2i(((node - Vector2.ONE * reach - area.position) / PIXEL_M).floor())
			var hi := Vector2i(((node + Vector2.ONE * reach - area.position) / PIXEL_M).floor())
			for y in range(maxi(lo.y, 0), mini(hi.y, _height - 1) + 1):
				for x in range(maxi(lo.x, 0), mini(hi.x, _width - 1) + 1):
					var i := y * _width + x
					if _pixels[i] < 0:
						_pixels[i] = _lists.size()
						_lists.append(PackedVector2Array())
					_lists[_pixels[i]].append(node)

	## Per interval between the sections `centres` (metres): 1 when the cell `cell` of the grid
	## (`origin`, `size`, units; `mpu` metres per unit) draws it: the cell of the nearest node within
	## OWN_RADIUS_M of its midpoint (ties: lower x, then z), else of its midpoint; 0 when the
	## midpoint is outside the area. One loop, no call per interval (TASK-275i).
	func keep_mask(
		centres: PackedVector2Array, origin: Vector2, size: float, cell: Vector2i, mpu: float
	) -> PackedByteArray:
		var keep := PackedByteArray()
		keep.resize(maxi(centres.size() - 1, 0))
		var corner := _area.position
		for s in keep.size():
			var mid := (centres[s] + centres[s + 1]) * 0.5
			var f := (mid - corner) / PIXEL_M
			var x := floori(f.x)
			var y := floori(f.y)
			if x < 0 or y < 0 or x >= _width or y >= _height:
				keep[s] = 0
				continue
			var list := _pixels[y * _width + x]
			var at := mid if list < 0 else _nearest(list, mid)
			var c := at / mpu
			keep[s] = (
				1
				if (
					floori((c.x - origin.x) / size) == cell.x
					and floori((c.y - origin.y) / size) == cell.y
				)
				else 0
			)
		return keep

	## The nearest node of node list `list` within OWN_RADIUS_M of `mid` (ties: lower x, then
	## z), else `mid`.
	func _nearest(list: int, mid: Vector2) -> Vector2:
		var reach := RoadRibbonChunks.OWN_RADIUS_M * RoadRibbonChunks.OWN_RADIUS_M
		var best := Vector2.INF
		var best_d := INF
		for node in _lists[list]:
			var d := mid.distance_squared_to(node)
			# Nearer, or as near with the lower x, then z.
			if (
				d <= reach
				and (
					d < best_d
					or (d == best_d and (node.x < best.x or (node.x == best.x and node.y < best.y)))
				)
			):
				best_d = d
				best = node
		return best if best_d < INF else mid
