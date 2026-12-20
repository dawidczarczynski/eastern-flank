class_name RibbonNearCells
extends RefCounted
## Faster answers to the clearance index's "is a ribbon near (x, z)" questions (TASK-275o) for a
## pass that asks many of them, such as the tree lines' stand test: the same booleans as
## FeatureRibbonPlanner.is_clear / edge_distance < limit, bit for bit, without scanning every
## segment of the point's tile list (thousands where the real roads are dense: ~0.1–0.5 ms a
## question).
##
## The index registers every centreline segment (and disc, as a zero-length segment) of the road
## and river plans in the tile of its midpoint and that tile's six neighbours; a question scans the
## list of the point's tile. Here the same segments are taken from the plans in runs of BLOCK
## consecutive segments of a line; each run gets a box grown by its largest half width + `reach`,
## and the boxes are bucketed in a grid of BUCKET world units. A question looks only at the runs
## whose box holds the point, and of their segments only at those the index lists for the point's
## tile (midpoint tile within one step of it, the index's own rule), with the index's arithmetic.
## A segment of the tile list outside those runs is farther than its half width + `reach` from the
## point, so it could not answer yes; the answers are booleans, so the order does not matter.
## Limits above `reach` fall back to the index itself.
##
## Pure (RefCounted): made from the plans (FeatureRibbonPlanner.index_plans, main thread), then
## read-only – any thread may ask. Made in ~0.1 s for ~180 000 segments (Suwalki 47:45).

## Consecutive segments of a line per run.
const BLOCK := 8
## Bucket side (world units) of the run boxes' grid.
const BUCKET := 0.25
## Added to every run box: covers the float rounding of the box test.
const SLACK := 1.0e-4
## A midpoint closer than this (world units, squared) to the asked point lies in its tile or a
## neighbour: two tiles two steps apart (Hex.SIZE 1) are at least 1 unit apart, so no tile test.
const SAME_OR_NEIGHBOUR_SQ := 0.81

## Largest limit (world units) answered from the runs; above it the index answers.
var reach := 0.0
var _grid: HexGrid
var _empty := true
## Per Kind: [PackedVector2Array a, b (segment ends), PackedFloat32Array half, PackedVector4Array
## run boxes (min x, min z, max x, max z), PackedInt32Array run start / end segment (2 per run),
## Vector2 bucket origin, Vector2i bucket count, PackedInt32Array bucket offsets, run ids].
var _kinds: Array = []


## The runs of `grid`'s road and river plans, answering limits up to `reach_units` world units
## from them. Without `plans` it takes them from the planner (main thread); with
## FeatureRibbonPlanner.index_plans(grid) taken on the main thread it may run on a worker.
func _init(grid: HexGrid, reach_units: float, plans: Array = []) -> void:
	reach = reach_units
	_grid = grid
	if not FeatureRibbonPlanner.has_features(grid):
		return
	_empty = false
	if plans.is_empty():
		plans = FeatureRibbonPlanner.index_plans(grid)
	for kind: int in FeatureRibbonPlanner.Kind.values():
		_kinds.append(_make_kind(plans[kind]))


## FeatureRibbonPlanner.is_clear(grid, x, z) of the grid this was made for.
func is_clear(x: float, z: float) -> bool:
	if _empty:
		return true
	var coord := Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE)
	for kind: FeatureRibbonPlanner.Kind in FeatureRibbonPlanner._KINDS:
		var limit := FeatureRibbonPlanner.clearance(kind)
		if limit > reach:
			return FeatureRibbonPlanner.is_clear(_grid, x, z)
		var data: Array = _kinds[kind]
		var pa: PackedVector2Array = data[0]
		var pb: PackedVector2Array = data[1]
		var halves: PackedFloat32Array = data[2]
		for i in _candidates(data, coord, x, z):
			# FeatureRibbonPlanner.is_clear's arithmetic, unchanged.
			var reach_i := halves[i] + limit
			if reach_i <= 0.0:
				continue
			var a := pa[i]
			var abx := pb[i].x - a.x
			var aby := pb[i].y - a.y
			var dx := x - a.x
			var dy := z - a.y
			var length_squared := abx * abx + aby * aby
			if length_squared > 0.0:
				var t := clampf((dx * abx + dy * aby) / length_squared, 0.0, 1.0)
				dx -= abx * t
				dy -= aby * t
			if dx * dx + dy * dy < reach_i * reach_i:
				return false
	return true


## Whether FeatureRibbonPlanner.edge_distance(grid, kind, x, z) < `limit`.
func edge_within(kind: FeatureRibbonPlanner.Kind, x: float, z: float, limit: float) -> bool:
	if _empty:
		return false
	if limit > reach:
		return FeatureRibbonPlanner.edge_distance(_grid, kind, x, z) < limit
	var data: Array = _kinds[kind]
	var pa: PackedVector2Array = data[0]
	var pb: PackedVector2Array = data[1]
	var halves: PackedFloat32Array = data[2]
	var p := Vector2(x, z)
	var coord := Hex.from_world(Vector3(x, 0.0, z), Hex.SIZE)
	for i in _candidates(data, coord, x, z):
		# The terms FeatureRibbonPlanner._nearest takes the minimum of: the minimum is below the
		# limit exactly when one of them is.
		if FeatureRibbonPlanner._segment_distance(p, pa[i], pb[i]) - halves[i] < limit:
			return true
	return false


## The segments of `data` the index lists for tile `coord` whose run box holds (x, z).
func _candidates(data: Array, coord: Vector2i, x: float, z: float) -> PackedInt32Array:
	var result := PackedInt32Array()
	var origin: Vector2 = data[5]
	var count: Vector2i = data[6]
	var bx := floori((x - origin.x) / BUCKET)
	var bz := floori((z - origin.y) / BUCKET)
	if bx < 0 or bz < 0 or bx >= count.x or bz >= count.y:
		return result
	var pa: PackedVector2Array = data[0]
	var pb: PackedVector2Array = data[1]
	var boxes: PackedVector4Array = data[3]
	var spans: PackedInt32Array = data[4]
	var offsets: PackedInt32Array = data[7]
	var runs: PackedInt32Array = data[8]
	var bucket := bz * count.x + bx
	for n in range(offsets[bucket], offsets[bucket + 1]):
		var run := runs[n]
		var box := boxes[run]
		if x < box.x or z < box.y or x > box.z or z > box.w:
			continue
		for i in range(spans[2 * run], spans[2 * run + 1]):
			# The index's tile rule (FeatureRibbonPlanner._register): the midpoint's tile and its
			# six neighbours list the segment.
			var mid := (pa[i] + pb[i]) * 0.5
			var mx := mid.x - x
			var mz := mid.y - z
			if mx * mx + mz * mz < SAME_OR_NEIGHBOUR_SQ:
				result.append(i)
				continue
			var d := Hex.from_world(Vector3(mid.x, 0.0, mid.y), Hex.SIZE) - coord
			if absi(d.x) + absi(d.y) + absi(d.x + d.y) <= 2:
				result.append(i)
	return result


## The segments, runs and buckets of one plan (as FeatureRibbonPlanner.index_part registers them:
## every line's segments with the larger half width of their ends, then the discs).
func _make_kind(plan: Dictionary) -> Array:
	var pa := PackedVector2Array()
	var pb := PackedVector2Array()
	var halves := PackedFloat32Array()
	var boxes := PackedVector4Array()
	var spans := PackedInt32Array()
	var all_lines: Array[PackedVector2Array] = plan["lines"]
	var widths: Array[PackedFloat32Array] = plan["half_widths"]
	for li in all_lines.size():
		var line := all_lines[li]
		var w := widths[li]
		for i in line.size() - 1:
			if i % BLOCK == 0:
				_close_run(pa, halves, pb, boxes, spans)
			pa.append(line[i])
			pb.append(line[i + 1])
			halves.append(maxf(w[i], w[i + 1]))
		_close_run(pa, halves, pb, boxes, spans)
	for disc: Vector3 in plan["discs"] as PackedVector3Array:
		var c := Vector2(disc.x, disc.y)
		pa.append(c)
		pb.append(c)
		halves.append(disc.z)
		_close_run(pa, halves, pb, boxes, spans)
	# The bucket grid over every run box.
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for box in boxes:
		lo = lo.min(Vector2(box.x, box.y))
		hi = hi.max(Vector2(box.z, box.w))
	var count := Vector2i.ZERO
	if boxes.size() > 0:
		count = Vector2i(floori((hi.x - lo.x) / BUCKET) + 1, floori((hi.y - lo.y) / BUCKET) + 1)
	var counts := PackedInt32Array()
	counts.resize(count.x * count.y + 1)
	for box in boxes:
		for bz in range(floori((box.y - lo.y) / BUCKET), floori((box.w - lo.y) / BUCKET) + 1):
			for bx in range(floori((box.x - lo.x) / BUCKET), floori((box.z - lo.x) / BUCKET) + 1):
				counts[bz * count.x + bx + 1] += 1
	var offsets := PackedInt32Array()
	offsets.resize(count.x * count.y + 1)
	for b in count.x * count.y:
		offsets[b + 1] = offsets[b] + counts[b + 1]
	var runs := PackedInt32Array()
	runs.resize(offsets[count.x * count.y] if count.x * count.y > 0 else 0)
	var fill := offsets.duplicate()
	for run in boxes.size():
		var box := boxes[run]
		for bz in range(floori((box.y - lo.y) / BUCKET), floori((box.w - lo.y) / BUCKET) + 1):
			for bx in range(floori((box.x - lo.x) / BUCKET), floori((box.z - lo.x) / BUCKET) + 1):
				var b := bz * count.x + bx
				runs[fill[b]] = run
				fill[b] += 1
	return [pa, pb, halves, boxes, spans, lo, count, offsets, runs]


## Ends the open run (the segments after the last closed one): its box, grown by its largest half
## width + reach. Nothing when no segment is open.
func _close_run(
	pa: PackedVector2Array,
	halves: PackedFloat32Array,
	pb: PackedVector2Array,
	boxes: PackedVector4Array,
	spans: PackedInt32Array
) -> void:
	var first := spans[spans.size() - 1] if spans.size() > 0 else 0
	var last := pa.size()
	if last <= first:
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var grow := 0.0
	for i in range(first, last):
		lo = lo.min(pa[i].min(pb[i]))
		hi = hi.max(pa[i].max(pb[i]))
		grow = maxf(grow, halves[i])
	grow += reach + SLACK
	boxes.append(Vector4(lo.x - grow, lo.y - grow, hi.x + grow, hi.y + grow))
	spans.append(first)
	spans.append(last)
