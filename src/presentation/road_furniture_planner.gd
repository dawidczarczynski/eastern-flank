# gdlint: disable=max-file-lines
class_name RoadFurniturePlanner
extends RefCounted
## What road furniture stands where (TASK-218a, ADR 0042): the rules of data/visuals/
## road_furniture_rules.tres applied to the real roads (TASK-202 courses, class, width, bridge
## sites) and to the map around them (settlement, buildings, water, slope). Roads, junctions and
## bridges are map data; the planner does NOT make a list of items: it gives stretches ("slices",
## see RoadFurnitureItems) - road id, first slot, step, count - and the GPU derives every item of
## a stretch from its index (road_furniture.gdshader). The only per-slot work is the test whether
## a slot may hold an item (ground, clearance, rule), done where RoadFurnitureItems says the item
## stands. Pure, deterministic and thread-safe (a plan keeps all its state in locals).
##
## Everything in metres, x east, z south, in the frame of RoadGeometry (grid frame). A road
## (`runs`) is {line: PackedVector2Array, class: int, half_m: carriageway half width at its widest
## place, stations: its half widths along a tapered road (RoadFurnitureRuns; optional), verge_m,
## bridge: bool (the run is a bridge deck)}; `bridges` are {position: Vector2, span_m: float};
## `world` has optional Callables: height(Vector2) -> float, built_up(Vector2) -> bool,
## building(Vector2) -> bool (a footprint covers the point; without it built-up land stands in for
## the buildings of a noise screen, TASK-193 has no building data yet), water(Vector2) -> bool.
## Beside a raised road (`earthworks`, TASK-301) an item stands on the embankment: the ground under
## it does not matter, a high one counts as an embankment for the rails; decks (`decks` of a run,
## metres along it) have parapets instead; nothing stands where another road's embankment buries it.
## A plan covers the roads in a rectangle: an item belongs to the rectangle its position is in, so
## chunks plan alone and give the same stretches in any order.

enum Stand { GROUND, EARTH, NOWHERE }

## Modes whose items stand on the slot grid of the road.
const SLOT_MODES: Array[int] = [
	RoadFurnitureRule.Mode.ALWAYS,
	RoadFurnitureRule.Mode.RISK,
	RoadFurnitureRule.Mode.NEAR_BRIDGE,
	RoadFurnitureRule.Mode.PARALLEL,
	RoadFurnitureRule.Mode.BUILDING_SPAN,
	RoadFurnitureRule.Mode.PERIODIC,
]

## Cell of the index of road segments, metres (a query looks at the 3 x 3 cells around a point).
const INDEX_CELL_M := 32.0
## Cell of the index of road boxes, metres.
const RUN_CELL_M := 256.0
## Cells per metre of the ids of point items (a position quantised to a quarter metre).
const POINT_CELL_PER_M := 4.0
## Cell id range of one row (rows of one kind on one road never share cell ids).
const ROW_CELL_STRIDE := 1000000
## Sampling of the settlement test (metres): positions are snapped to this grid, so the answer
## is a function of the snapped point alone.
const SETTLEMENT_SNAP_M := 2.0
## A road within this distance (metres) of a bridge site's point belongs to the bridge.
const BRIDGE_SNAP_M := 8.0
## Slack added to the neighbourhood a plan gathers (metres).
const REACH_SLACK_M := 20.0
## A prime that mixes a junction key's x into one cell id for the sign hash.
const KEY_MIX := 7919
## Lines of two carriageways count as parallel above this dot product of their directions.
const PARALLEL_DOT := 0.8
const GROUND_PROBE_M := 1.0
## Earth of another road's embankment this deep (metres) over its foot buries an item.
const BURIED_M := 0.3

## TASK-275h: Callable(area: Rect2, metres) -> the bridge sites near a plan (as `bridges`; any
## thread, BridgeSiteLookup) instead of the whole-cut list `bridges`; invalid: that list.
var bridge_source := Callable()
## The earth under the raised roads (null: none), set before the first plan.
var earthworks: RoadEarthworks
var _rules: RoadFurnitureRules
var _runs: Array[Dictionary]
var _boxes: Array[Rect2] = []
var _bridges: Array[Dictionary]
## Metres beyond a plan's rectangle in which a bridge site may still change a slot of it.
var _bridge_reach := 0.0
var _height: Callable
var _built_up: Callable
var _building: Callable
var _water: Callable
var _seed := 0
## Road class -> Array[RoadFurnitureRule] and rule -> index (for cell ids).
var _by_class := {}
var _reach := 0.0
## The packed line of every road (ScatterPolyline.packed), read-only after the constructor.
var _packed: Array[PackedVector4Array] = []
## Cell -> PackedInt32Array of (road, segment) pairs of every road, and the widest ribbon +
## clearance.
var _index := {}
var _clearance_m := 0.0
## Per road: its line, and the squared distance an item must keep from it (half width + verge +
## clearance).
var _lines: Array[PackedVector2Array] = []
var _clear_sq := PackedFloat32Array()
## 1 for a road of class 1 (the median barrier looks for the other carriageway among them).
var _is_class1 := PackedByteArray()
## Coarse cell (RUN_CELL_M) -> PackedInt32Array of the roads with rules whose box touches it.
var _run_cells := {}


func _init(
	rules: RoadFurnitureRules,
	runs: Array[Dictionary],
	world := {},
	seed_value := 0,
	bridges: Array[Dictionary] = []
) -> void:
	_rules = rules
	_runs = runs
	_bridges = bridges
	_seed = seed_value & 0xFFFFFFFF
	_height = world.get("height", Callable())
	_built_up = world.get("built_up", Callable())
	_building = world.get("building", Callable())
	_water = world.get("water", Callable())
	for i in rules.rows.size():
		var row := rules.rows[i]
		_bridge_reach = maxf(_bridge_reach, row.jitter_m)
		if row.mode == RoadFurnitureRule.Mode.NONE:
			continue
		if not _by_class.has(row.road_class):
			_by_class[row.road_class] = []
		(_by_class[row.road_class] as Array).append(i)
	_reach = _neighbourhood()
	_bridge_reach += 2.0 * _reach + rules.bridge_approach_m + rules.bridge_gap_m + BRIDGE_SNAP_M
	for id in runs.size():
		var line: PackedVector2Array = runs[id]["line"]
		var box := Rect2(line[0], Vector2.ZERO) if line.size() > 0 else Rect2()
		for p in line:
			box = box.expand(p)
		_boxes.append(box)
		_is_class1.append(1 if int(runs[id]["class"]) == 1 else 0)
		_packed.append(ScatterPolyline.packed(line))
		_lines.append(line)
		var reach := (
			float(runs[id]["half_m"]) + float(runs[id]["verge_m"]) + rules.ribbon_clearance_m
		)
		_clear_sq.append(reach * reach)
		if _by_class.has(runs[id]["class"]):
			for cell in _cells_of(box):
				var members: PackedInt32Array = _run_cells.get(cell, PackedInt32Array())
				members.append(id)
				_run_cells[cell] = members
		if int(runs[id]["class"]) > 0:
			_index_segments(id, line)
			_clearance_m = maxf(
				_clearance_m,
				float(runs[id]["half_m"]) + float(runs[id]["verge_m"]) + rules.ribbon_clearance_m
			)


## Half width of the carriageway of `run` (an entry of `runs`), `s` metres along it.
static func half_at(run: Dictionary, s: float) -> float:
	var stations: PackedVector2Array = run.get("stations", PackedVector2Array())
	if stations.is_empty():
		return run["half_m"]
	return RoadDrawnWidths.at_stations(stations, s)


## The cells of the road box index that `box` touches.
static func _cells_of(box: Rect2) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var lo := Vector2i(floori(box.position.x / RUN_CELL_M), floori(box.position.y / RUN_CELL_M))
	var hi := Vector2i(floori(box.end.x / RUN_CELL_M), floori(box.end.y / RUN_CELL_M))
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			result.append(Vector2i(cx, cz))
	return result


func rules() -> RoadFurnitureRules:
	return _rules


func seed_value() -> int:
	return _seed


## Slices of every road in `rect` (the items whose position lies in it); `kinds` (empty: all)
## limits the rows.
func plan_rect(rect: Rect2, kinds: Array = []) -> Array[Dictionary]:
	var slices: Array[Dictionary] = []
	var area := rect.grow(_reach)
	var g := _Gather.new()
	var seen := {}
	for cell in _cells_of(area):
		for id: int in _run_cells.get(cell, PackedInt32Array()):
			if not seen.has(id) and _boxes[id].intersects(area, true):
				seen[id] = true
				g.ids.append(id)
	g.ids.sort()
	if g.ids.is_empty():
		return slices
	g.bridges.assign(
		bridge_source.call(rect.grow(_bridge_reach)) if bridge_source.is_valid() else _bridges
	)
	_gather(g, area)
	for id in g.ids:
		var rows: Array = _by_class[_runs[id]["class"]]
		for row_index: int in rows:
			if not kinds.is_empty() and _rules.rows[row_index].kind not in kinds:
				continue
			_plan_row(slices, g, id, row_index, _rules.rows[row_index], rect, area)
	return slices


## The number of items per kind of `slices`.
static func counts(slices: Array[Dictionary]) -> PackedInt32Array:
	var result := PackedInt32Array()
	result.resize(RoadFurnitureRules.KIND_COUNT)
	for slice in slices:
		result[slice["kind"]] += slice["count"]
	return result


# --- gathering the neighbourhood ---


## What a plan knows about the roads around its rectangle.
class _Gather:
	extends RefCounted
	var ids := PackedInt32Array()
	## Run id -> PackedVector4Array (ScatterPolyline.packed of the line).
	var packed := {}
	## Run id -> Array of {s, node} (junctions on the run, ascending s).
	var junctions := {}
	## Run id -> Array[Vector2] deck spans (s from, s to).
	var spans := {}
	## Minor arms: {run, s, last (the run ends at the node), major (best class at the node)}.
	var minor: Array[Dictionary] = []
	## Run id -> PackedVector2Array of the stretches that stay free of rails, posts and lights.
	var gaps := {}
	## Number of class-1 roads in the neighbourhood.
	var class1 := 0
	var bridges: Array[Dictionary] = []


func _neighbourhood() -> float:
	var reach := maxf(_rules.junction_gap_m, _rules.median_gap_m)
	reach = maxf(reach, _rules.bridge_approach_m + _rules.bridge_gap_m)
	reach = maxf(reach, _rules.settlement_radius_m)
	reach = maxf(reach, _rules.screen_building_m + _rules.screen_extra_m)
	for row in _rules.rows:
		reach = maxf(reach, row.distance_m + _rules.junction_gap_m)
		reach = maxf(reach, row.offset_m + REACH_SLACK_M)
	return reach + REACH_SLACK_M


func _gather(g: _Gather, area: Rect2) -> void:
	var nodes := {}
	for id in g.ids:
		var line: PackedVector2Array = _runs[id]["line"]
		var packed := _packed[id]
		g.packed[id] = packed
		if int(_runs[id]["class"]) == 1:
			g.class1 += 1
		var last := line.size() - 1
		for v in line.size():
			var p := line[v]
			if not area.has_point(p):
				continue
			var key := Vector2i(roundi(p.x * 10.0), roundi(p.y * 10.0))
			if not nodes.has(key):
				nodes[key] = []
			(nodes[key] as Array).append(
				{"run": id, "s": packed[v].z, "end": v == 0 or v == last, "last": v == last}
			)
		g.spans[id] = _spans(id, packed, g.bridges)
	var keys := nodes.keys()
	keys.sort()
	for key: Vector2i in keys:
		var arms: Array = nodes[key]
		var valence := 0
		var best := 99
		for arm: Dictionary in arms:
			valence += 1 if arm["end"] else 2
			best = mini(best, int(_runs[arm["run"]]["class"]))
		if valence < 3:
			continue
		for arm: Dictionary in arms:
			var id: int = arm["run"]
			if not g.junctions.has(id):
				g.junctions[id] = []
			(g.junctions[id] as Array).append({"s": arm["s"], "key": key, "end": arm["end"]})
			if arm["end"] and int(_runs[id]["class"]) > best:
				g.minor.append(
					{"run": id, "s": arm["s"], "last": arm["last"], "major": best, "key": key}
				)

	for id in g.ids:
		g.gaps[id] = _merged_gaps(g, id)


## The stretches of road `id` where a rail, post or light must not stand: within junction_gap_m of a
## junction, and over a bridge deck plus bridge_gap_m beyond; sorted, no overlaps (lo, hi).
func _merged_gaps(g: _Gather, id: int) -> PackedVector2Array:
	var raw: Array[Vector2] = []
	for junction: Dictionary in g.junctions.get(id, []):
		var s: float = junction["s"]
		raw.append(Vector2(s - _rules.junction_gap_m, s + _rules.junction_gap_m))
	for span: Vector2 in g.spans.get(id, []):
		raw.append(Vector2(span.x - _rules.bridge_gap_m, span.y + _rules.bridge_gap_m))
	raw.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var result := PackedVector2Array()
	for gap in raw:
		var n := result.size()
		if n > 0 and gap.x <= result[n - 1].y:
			result[n - 1].y = maxf(result[n - 1].y, gap.y)
		else:
			result.append(gap)
	return result


func _index_segments(id: int, line: PackedVector2Array) -> void:
	for k in line.size() - 1:
		var a := line[k]
		var b := line[k + 1]
		var lo := Vector2i(
			floori(minf(a.x, b.x) / INDEX_CELL_M), floori(minf(a.y, b.y) / INDEX_CELL_M)
		)
		var hi := Vector2i(
			floori(maxf(a.x, b.x) / INDEX_CELL_M), floori(maxf(a.y, b.y) / INDEX_CELL_M)
		)
		for cx in range(lo.x, hi.x + 1):
			for cz in range(lo.y, hi.y + 1):
				var cell := Vector2i(cx, cz)
				var entries: PackedInt32Array = _index.get(cell, PackedInt32Array())
				entries.append(id)
				entries.append(k)
				_index[cell] = entries


## The stretches of road `id` that are a bridge deck: the whole run (a bridge run) or the span of a
## bridge site the road passes through.
func _spans(id: int, packed: PackedVector4Array, bridges: Array[Dictionary]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var total := packed[packed.size() - 1].z
	if _runs[id].get("bridge", false):
		result.append(Vector2(0.0, total))
	result.append_array(_runs[id].get("decks", []) as Array)
	for site in bridges:
		var at: Vector2 = site["position"]
		var best := INF
		var best_s := 0.0
		for k in packed.size() - 1:
			var a := Vector2(packed[k].x, packed[k].y)
			var b := Vector2(packed[k + 1].x, packed[k + 1].y)
			var c := Geometry2D.get_closest_point_to_segment(at, a, b)
			var d := c.distance_to(at)
			if d < best:
				best = d
				best_s = packed[k].z + a.distance_to(c)
		if best <= BRIDGE_SNAP_M:
			var half := float(site["span_m"]) * 0.5
			result.append(Vector2(best_s - half, best_s + half))
	return result


# --- one row on one road ---


func _plan_row(
	slices: Array[Dictionary],
	g: _Gather,
	id: int,
	row_index: int,
	row: RoadFurnitureRule,
	rect: Rect2,
	area: Rect2
) -> void:
	if row.mode in SLOT_MODES:
		_plan_slots(slices, g, id, row_index, row, rect)
		return
	match row.mode:
		RoadFurnitureRule.Mode.JUNCTION, RoadFurnitureRule.Mode.JUNCTION_EXIT:
			for junction: Dictionary in g.junctions.get(id, []):
				var s: float = junction["s"] + row.distance_m
				_point(slices, g, id, row_index, row, rect, s, _row_side(row), junction["key"])
		RoadFurnitureRule.Mode.JUNCTION_MINOR:
			for arm: Dictionary in g.minor:
				if arm["run"] == id:
					_minor_arm(slices, g, id, row_index, row, rect, arm)
		RoadFurnitureRule.Mode.SETTLEMENT_ENTRY, RoadFurnitureRule.Mode.SETTLEMENT_TRANSITION:
			_plan_transitions(slices, g, id, row_index, row, rect, area)
		RoadFurnitureRule.Mode.BEND:
			_plan_bends(slices, g, id, row_index, row, rect, area)


func _row_side(row: RoadFurnitureRule) -> int:
	return -1 if row.sides == RoadFurnitureRule.SIDES_BOTH else row.sides


func _sides_of(row: RoadFurnitureRule) -> Array[int]:
	if row.sides == RoadFurnitureRule.SIDES_BOTH:
		return [-1, 1]
	return [row.sides]


func _salt(kind: int) -> int:
	return RoadFurnitureItems.salt_of(_rules, kind)


## Stretches of a row that fills slots of `spacing_m` along the road (every kind that is a run of
## items: rails, screens, posts, lights, periodic signs).
func _plan_slots(
	slices: Array[Dictionary],
	g: _Gather,
	id: int,
	_row_index: int,
	row: RoadFurnitureRule,
	rect: Rect2
) -> void:
	var packed: PackedVector4Array = g.packed[id]
	var run := _runs[id]
	var half: float = run["half_m"]
	var edge := half + row.offset_m
	var stations: PackedVector2Array = run.get("stations", PackedVector2Array())
	# Along a taper the items keep off the edge in steps, not each by its own distance.
	var taper_step := RoadRibbons.styles().taper_step_m
	var spacing := maxf(row.spacing_m, 0.1)
	var extra := 0
	var probe_every := 1
	if row.mode == RoadFurnitureRule.Mode.BUILDING_SPAN:
		extra = ceili(_rules.screen_extra_m / spacing)
		probe_every = maxi(1, floori(_rules.screen_probe_every_m / spacing))
	# The ground tests run on every `every`-th slot of the road's grid: the stretch is padded by
	# that many slots so the samples around any slot of the rect exist, whatever the chunk.
	var every := maxi(1, floori(_rules.placeable_sample_m / spacing))
	var pad := extra + every
	var reach := rect.grow(edge + _rules.reach_margin_m + pad * spacing)
	var span := _s_range(packed, reach)
	if span.y < span.x:
		return
	var k0 := floori(span.x / spacing) - pad
	var k1 := ceili(span.y / spacing) + pad
	var count := k1 - k0 + 1
	var kind: int = row.kind
	var salt := _salt(kind)
	var total := packed[packed.size() - 1].z
	# The road at every slot (items of both sides share it): distance, point, direction.
	var ss := PackedFloat32Array()
	var roads := PackedVector2Array()
	var tangents := PackedVector2Array()
	var valid := PackedByteArray()
	ss.resize(count)
	roads.resize(count)
	tangents.resize(count)
	valid.resize(count)
	var mode: int = row.mode
	var context: int = row.context
	var gapped: bool = kind != RoadFurnitureRules.Kind.SIGN
	var seg := 0
	var last_seg := maxi(packed.size() - 2, 0)
	for i in count:
		var k := k0 + i
		var s := (k + 0.5) * spacing
		if row.jitter_m > 0.0:
			var h := RoadFurnitureItems.cell_hash(_seed, id, k, salt)
			s += (VegetationHash.unit(h, RoadFurnitureItems.PART_JITTER) - 0.5) * row.jitter_m
		if s < 0.0 or s > total:
			continue
		while seg > 0 and packed[seg].z > s:
			seg -= 1
		while seg < last_seg and packed[seg + 1].z <= s:
			seg += 1
		var a := packed[seg]
		var b := packed[seg + 1]
		var length := b.z - a.z
		var f := 0.0 if length <= 0.0 else (s - a.z) / length
		var direction := Vector2(b.x - a.x, b.y - a.y)
		direction = direction / maxf(direction.length(), 1.0e-9)
		var road := Vector2(lerpf(a.x, b.x, f), lerpf(a.y, b.y, f))
		if not reach.has_point(road):
			continue
		ss[i] = s
		roads[i] = road
		tangents[i] = direction
		# What does not depend on the side: the context (open land / settlement) and the gaps.
		var want_settlement := context == RoadFurnitureRule.Context.SETTLEMENT
		if context != RoadFurnitureRule.Context.ANY and _settlement(road) != want_settlement:
			continue
		if gapped and _in_gap(g, id, s):
			continue
		valid[i] = 1
	var always := mode == RoadFurnitureRule.Mode.ALWAYS or mode == RoadFurnitureRule.Mode.PERIODIC
	var parallel := {}
	var parallel_every := maxi(1, floori(_rules.parallel_sample_m / spacing))
	if mode == RoadFurnitureRule.Mode.PARALLEL and not _has_parallel_neighbour(g, id):
		return
	for side in _sides_of(row):
		var raw := PackedByteArray()
		raw.resize(count)
		for i in count:
			if valid[i] == 1:
				if always:
					raw[i] = 1
				elif mode == RoadFurnitureRule.Mode.BUILDING_SPAN:
					# The probe is costly: every PROBE_EVERY-th slot of the road's grid asks, the
					# dilation below fills the slots between.
					if (k0 + i) % probe_every == 0:
						var d := tangents[i]
						var at := Vector4(roads[i].x, roads[i].y, d.x, d.y)
						if _mode_stands(g, id, row, ss[i], at, side):
							raw[i] = 1
				elif mode == RoadFurnitureRule.Mode.PARALLEL:
					# The other carriageway changes slowly: one search per parallel_every slots.
					var rep := floori(float(k0 + i) / parallel_every) * parallel_every
					if not parallel.has(rep):
						var at := ScatterPolyline.point_at(packed, (rep + 0.5) * spacing)
						parallel[rep] = _parallel_side(
							g, id, Vector2(at.x, at.y), Vector2(at.z, at.w)
						)
					if parallel[rep] == side:
						raw[i] = 1
				else:
					var d := tangents[i]
					var at := Vector4(roads[i].x, roads[i].y, d.x, d.y)
					if _mode_stands(g, id, row, ss[i], at, side):
						raw[i] = 1
		if extra > 0:
			raw = _dilate(raw, extra + (probe_every - 1) / 2)
		var positions := PackedVector2Array()
		positions.resize(count)
		var edges := PackedFloat32Array()
		edges.resize(count)
		edges.fill(edge)
		for i in count:
			var d := tangents[i]
			if not stations.is_empty():
				# In steps, so that a stretch along a taper stays a few stretches.
				var drawn := RoadDrawnWidths.at_stations(stations, ss[i])
				edges[i] = ceilf(drawn / taper_step) * taper_step + row.offset_m
			positions[i] = roads[i] + Vector2(d.y, -d.x) * (float(side) * edges[i])
		var cache := PackedByteArray()
		cache.resize(count)
		var first := -1
		for i in range(count + 1):
			var stands := false
			if i < count and raw[i] == 1 and valid[i] == 1 and rect.has_point(positions[i]):
				match _on_earth(id, positions[i], ss[i], side, edges[i]):
					Stand.GROUND:
						var phase := posmod(k0 + i, every)
						stands = _placeable_sampled(id, positions, valid, cache, i, phase, every)
					Stand.EARTH:
						stands = _clear_of_roads(id, positions[i])
			if first >= 0 and (not stands or edges[i] != edges[first]):
				var spec := {
					"cell0": k0 + first,
					"count": i - first,
					"step": spacing,
					"side": side,
					"offset": edges[first],
					"param": 0,
				}
				_add_slice(slices, packed, id, row, spec)
				first = -1
			if stands and first < 0:
				first = i


func _dilate(raw: PackedByteArray, extra: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(raw.size())
	var last := -1000000
	for i in raw.size():
		if raw[i] == 1:
			last = i
			for j in range(maxi(i - extra, 0), i):
				out[j] = 1
		if i - last <= extra:
			out[i] = 1
	return out


## Whether the rule of `row` (beyond context and gaps) lets an item of slot distance `s` (road point
## and tangent `at`) stand on `side`, before the ground tests.
func _mode_stands(
	g: _Gather, id: int, row: RoadFurnitureRule, s: float, at: Vector4, side: int
) -> bool:
	var road := Vector2(at.x, at.y)
	var tangent := Vector2(at.z, at.w)
	match row.mode:
		RoadFurnitureRule.Mode.ALWAYS, RoadFurnitureRule.Mode.PERIODIC:
			return true
		RoadFurnitureRule.Mode.NEAR_BRIDGE:
			return _near_bridge(g, id, s)
		RoadFurnitureRule.Mode.RISK:
			return (
				_near_bridge(g, id, s)
				or _bend_at(g.packed[id], s)
				or _embankment(road, tangent, side, _runs[id]["half_m"])
				or (earthworks != null and earthworks.raise_at(id, s) > _rules.embankment_drop_m)
			)
		RoadFurnitureRule.Mode.PARALLEL:
			return _parallel_side(g, id, road, tangent) == side
		RoadFurnitureRule.Mode.BUILDING_SPAN:
			return _building_beside(road, tangent, side, _runs[id]["half_m"], row)
	return false


func _context_ok(row: RoadFurnitureRule, road: Vector2) -> bool:
	if row.context == RoadFurnitureRule.Context.ANY:
		return true
	return _settlement(road) == (row.context == RoadFurnitureRule.Context.SETTLEMENT)


## Built-up land at the point or around it (settlement_radius_m), the point snapped to a grid.
func _settlement(p: Vector2) -> bool:
	if not _built_up.is_valid():
		return false
	var q := ((p / SETTLEMENT_SNAP_M).floor() + Vector2(0.5, 0.5)) * SETTLEMENT_SNAP_M
	if _built_up.call(q):
		return true
	var r := _rules.settlement_radius_m
	return (
		_built_up.call(q + Vector2(r, 0.0))
		or _built_up.call(q - Vector2(r, 0.0))
		or _built_up.call(q + Vector2(0.0, r))
		or _built_up.call(q - Vector2(0.0, r))
	)


## Whether `s` lies in a gap of the road (see _merged_gaps).
func _in_gap(g: _Gather, id: int, s: float) -> bool:
	var gaps: PackedVector2Array = g.gaps[id]
	var lo := 0
	var hi := gaps.size() - 1
	while lo <= hi:
		var mid := (lo + hi) >> 1
		if s < gaps[mid].x:
			hi = mid - 1
		elif s > gaps[mid].y:
			lo = mid + 1
		else:
			return true
	return false


func _near_bridge(g: _Gather, id: int, s: float) -> bool:
	for span: Vector2 in g.spans.get(id, []):
		if s <= span.x - _rules.bridge_gap_m and s > span.x - _rules.bridge_approach_m:
			return true
		if s >= span.y + _rules.bridge_gap_m and s < span.y + _rules.bridge_approach_m:
			return true
	return false


## Whether the road bends tighter than bend_radius_m at `s`: the turn of its direction over
## sample_m on each side.
func _bend_at(packed: PackedVector4Array, s: float) -> bool:
	var step := _rules.sample_m
	var a := ScatterPolyline.point_at(packed, s - step)
	var b := ScatterPolyline.point_at(packed, s + step)
	var turn := absf(Vector2(a.z, a.w).angle_to(Vector2(b.z, b.w)))
	return turn > 2.0 * step / _rules.bend_radius_m


func _embankment(road: Vector2, tangent: Vector2, side: int, half: float) -> bool:
	if not _height.is_valid():
		return false
	var out := Vector2(tangent.y, -tangent.x) * float(side)
	var near: float = _height.call(road + out * half)
	var far: float = _height.call(road + out * (half + _rules.embankment_probe_m))
	return near - far > _rules.embankment_drop_m


## Whether another class-1 road passes within median_gap_m of road `id` (the boxes of the roads).
func _has_parallel_neighbour(g: _Gather, id: int) -> bool:
	if g.class1 < 2 or _is_class1[id] == 0:
		return false
	var box := _boxes[id].grow(_rules.median_gap_m)
	for other in g.ids:
		if other > id and _is_class1[other] == 1 and _boxes[other].intersects(box, true):
			return true
	return false


## Which side (+1 left, -1 right, 0 none) of the road another class-1 carriageway runs on within
## median_gap_m and nearly parallel. Only the road with the lower id answers (one barrier per pair).
func _parallel_side(g: _Gather, id: int, road: Vector2, tangent: Vector2) -> int:
	if g.class1 < 2:
		return 0
	var half: float = _runs[id]["half_m"]
	var verge: float = _runs[id]["verge_m"]
	var gap := _rules.median_gap_m
	var best := INF
	var side := 0
	var lo := Vector2i(floori((road.x - gap) / INDEX_CELL_M), floori((road.y - gap) / INDEX_CELL_M))
	var hi := Vector2i(floori((road.x + gap) / INDEX_CELL_M), floori((road.y + gap) / INDEX_CELL_M))
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var entries: PackedInt32Array = _index.get(Vector2i(cx, cz), PackedInt32Array())
			for n in entries.size() / 2:
				var other := entries[2 * n]
				if other <= id or _is_class1[other] == 0:
					continue
				var line: PackedVector2Array = _runs[other]["line"]
				var a := line[entries[2 * n + 1]]
				var b := line[entries[2 * n + 1] + 1]
				var direction := (b - a).normalized()
				if absf(direction.dot(tangent)) < PARALLEL_DOT:
					continue
				var c := Geometry2D.get_closest_point_to_segment(road, a, b)
				var d := c.distance_to(road)
				var lowest := half + float(_runs[other]["half_m"]) + 2.0 * verge
				if d < best and d >= lowest and d <= gap:
					best = d
					var left := Vector2(tangent.y, -tangent.x)
					side = 1 if (c - road).dot(left) > 0.0 else -1
	return side


## Whether the ground on `side` of the road holds a building within screen_building_m of the edge.
func _building_beside(
	road: Vector2, tangent: Vector2, side: int, half: float, row: RoadFurnitureRule
) -> bool:
	var out := Vector2(tangent.y, -tangent.x) * float(side)
	var step := _rules.screen_probe_m
	var d := half + row.offset_m + step
	var limit := half + _rules.screen_building_m
	while d <= limit:
		if _built(road + out * d):
			return true
		d += step
	return false


## A building at `p` (the footprints; built-up land when the map has none).
func _built(p: Vector2) -> bool:
	if _building.is_valid():
		return _building.call(p)
	return _built_up.is_valid() and _built_up.call(p)


## `_placeable` at slot `i` with the ground tests answered from the slots `phase` before and
## `every - phase` after it (both must pass) when those are valid slots of the stretch: ground,
## water and buildings change
## slowly along a road and cost the most (the height callable). The distance to the other roads is
## exact: a crossing is narrower than a sample step.
func _placeable_sampled(
	id: int,
	positions: PackedVector2Array,
	valid: PackedByteArray,
	cache: PackedByteArray,
	i: int,
	phase: int,
	every: int
) -> bool:
	if not _clear_of_roads(id, positions[i]):
		return false
	var j0 := i - phase
	var j1 := j0 + every
	if j1 >= positions.size() or j0 < 0 or valid[j0] == 0 or valid[j1] == 0:
		return _ground_ok(positions[i])
	for j in [j0, j1]:
		if cache[j] == 0:
			cache[j] = 1 if _ground_ok(positions[j]) else 2
		if cache[j] == 2:
			return false
	return true


## Whether an item at `s` metres along road `id`, `offset` metres to `side`, may stand at `pos`: not
## on water, not in a building, on a slope of at most max_slope (or on the road's embankment), and
## outside the carriageway and verge (and clearance) of every other road.
func _placeable(id: int, pos: Vector2, s: float, side: int, offset: float) -> bool:
	var on := _on_earth(id, pos, s, side, offset)
	if on == Stand.NOWHERE or (on == Stand.GROUND and not _ground_ok(pos)):
		return false
	return _clear_of_roads(id, pos)


## What carries an item at `pos` (as `_placeable`): the terrain, the embankment of its road, or
## nothing (its road is a deck there, a building stands there or another embankment buries it).
func _on_earth(id: int, pos: Vector2, s: float, side: int, offset: float) -> Stand:
	if earthworks == null:
		return Stand.GROUND
	var other := earthworks.cover(pos, id)
	if earthworks.raise_at(id, s) <= RoadElevation.RAISED_MIN_M:
		return Stand.NOWHERE if other.y > BURIED_M else Stand.GROUND
	for span: Vector2 in _runs[id].get("decks", []):
		if s >= span.x and s <= span.y:
			return Stand.NOWHERE
	if _building.is_valid() and _building.call(pos):
		return Stand.NOWHERE
	var own := earthworks.height_at(id, s, side, offset)
	if own <= RoadElevation.NONE:
		return Stand.NOWHERE if other.y > BURIED_M else Stand.GROUND
	return Stand.NOWHERE if other.x > own + BURIED_M else Stand.EARTH


## Not on water, not in a building, on a slope of at most max_slope.
func _ground_ok(pos: Vector2) -> bool:
	if _water.is_valid() and _water.call(pos):
		return false
	if _building.is_valid() and _building.call(pos):
		return false
	if _height.is_valid():
		var h0: float = _height.call(pos)
		var dx: float = float(_height.call(pos + Vector2(GROUND_PROBE_M, 0.0))) - h0
		var dz: float = float(_height.call(pos + Vector2(0.0, GROUND_PROBE_M))) - h0
		if Vector2(dx, dz).length() / GROUND_PROBE_M > _rules.max_slope:
			return false
	return true


## Outside the carriageway and verge (and clearance) of every other road.
func _clear_of_roads(id: int, pos: Vector2) -> bool:
	var lo := Vector2i(
		floori((pos.x - _clearance_m) / INDEX_CELL_M), floori((pos.y - _clearance_m) / INDEX_CELL_M)
	)
	var hi := Vector2i(
		floori((pos.x + _clearance_m) / INDEX_CELL_M), floori((pos.y + _clearance_m) / INDEX_CELL_M)
	)
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var entries: PackedInt32Array = _index.get(Vector2i(cx, cz), PackedInt32Array())
			for n in entries.size() / 2:
				var other := entries[2 * n]
				if other == id:
					continue
				var line := _lines[other]
				var k := entries[2 * n + 1]
				var c := Geometry2D.get_closest_point_to_segment(pos, line[k], line[k + 1])
				if c.distance_squared_to(pos) < _clear_sq[other]:
					return false
	return true


# --- point items ---


## One item at distance `s` of the road, if it is inside `rect`, in its context and placeable.
## Returns the slice (empty: none).
func _point(
	slices: Array[Dictionary],
	g: _Gather,
	id: int,
	row_index: int,
	row: RoadFurnitureRule,
	rect: Rect2,
	s: float,
	side: int,
	key: Vector2i,
	major := 99
) -> void:
	var packed: PackedVector4Array = g.packed[id]
	if s < 0.0 or s > packed[packed.size() - 1].z:
		return
	var at := ScatterPolyline.point_at(packed, s)
	var road := Vector2(at.x, at.y)
	if not _context_ok(row, road):
		return
	var edge := half_at(_runs[id], s) + row.offset_m
	var slice := {
		"run": id,
		"cell0": row_index * ROW_CELL_STRIDE + roundi(s * POINT_CELL_PER_M),
		"s_first": s,
		"step": 1.0,
		"jitter_m": 0.0,
		"side": side,
		"offset_m": edge,
		"count": 1,
	}
	var item := RoadFurnitureItems.item(slice, packed, 0, _seed, _salt(row.kind))
	if row.kind == RoadFurnitureRules.Kind.ZEBRA:
		item["position"] = road
	var pos: Vector2 = item["position"]
	if not rect.has_point(pos) or not _placeable(id, pos, s, side, slice["offset_m"]):
		return
	var param := 0
	if row.kind == RoadFurnitureRules.Kind.SIGN:
		param = _sign_mask(row, key, id, major)
	elif row.kind == RoadFurnitureRules.Kind.ZEBRA:
		slice["offset_m"] = 0.0
	var spec := {
		"cell0": slice["cell0"],
		"count": 1,
		"step": 1.0,
		"side": side,
		"offset": slice["offset_m"],
		"param": param,
		"s": s,
	}
	_add_slice(slices, packed, id, row, spec)
	if row.kind == RoadFurnitureRules.Kind.ZEBRA and row.with_sign >= 0:
		var sign_row := RoadFurnitureRule.new()
		sign_row.kind = RoadFurnitureRules.Kind.SIGN
		sign_row.road_class = row.road_class
		var sign_edge := edge
		var sign_slice := slice.duplicate()
		sign_slice["offset_m"] = sign_edge
		var sign_item := RoadFurnitureItems.item(
			sign_slice, packed, 0, _seed, _salt(RoadFurnitureRules.Kind.SIGN)
		)
		var sign_pos: Vector2 = sign_item["position"]
		if rect.has_point(sign_pos) and _placeable(id, sign_pos, s, side, sign_edge):
			spec["offset"] = sign_edge
			spec["param"] = 1 << row.with_sign
			_add_slice(slices, packed, id, sign_row, spec)


## The sign ids a point item of `row` may show: all of the row's, a give-way sign becomes a
## stop sign
## by the rules' stop_share at a junction with a class-2 or better road.
func _sign_mask(row: RoadFurnitureRule, key: Vector2i, id: int, major: int) -> int:
	var mask := 0
	for type in row.sign_types:
		mask |= 1 << type
	var give_way := 1 << RoadFurnitureRules.SignType.GIVE_WAY
	var stop := 1 << RoadFurnitureRules.SignType.STOP
	if mask == (give_way | stop):
		# A stop sign only where the major road is class 2 or better.
		var salt := _salt(RoadFurnitureRules.Kind.SIGN)
		var h := RoadFurnitureItems.cell_hash(_seed, id, key.x * KEY_MIX + key.y, salt)
		mask = stop if major <= 2 and VegetationHash.unit(h, 3) < _rules.stop_share else give_way
	return mask


## A sign / zebra on a minor arm: `distance_m` from the node along the arm, on the side of the
## approaching traffic (right of its direction of travel).
func _minor_arm(
	slices: Array[Dictionary],
	g: _Gather,
	id: int,
	row_index: int,
	row: RoadFurnitureRule,
	rect: Rect2,
	arm: Dictionary
) -> void:
	var packed: PackedVector4Array = g.packed[id]
	var length := packed[packed.size() - 1].z
	var last: bool = arm["last"]
	var s: float = length - row.distance_m if last else row.distance_m
	var dir := 1 if last else -1
	_point(slices, g, id, row_index, row, rect, s, -dir, arm["key"], arm["major"])


func _plan_transitions(
	slices: Array[Dictionary],
	g: _Gather,
	id: int,
	row_index: int,
	row: RoadFurnitureRule,
	rect: Rect2,
	area: Rect2
) -> void:
	var packed: PackedVector4Array = g.packed[id]
	var range_s := _s_range(packed, area)
	if range_s.y < range_s.x:
		return
	var step := _rules.sample_m
	var i0 := floori(range_s.x / step)
	var i1 := ceili(range_s.y / step)
	var length := packed[packed.size() - 1].z
	var before := false
	for i in range(i0, i1 + 1):
		var s := minf(i * step, length)
		var at := ScatterPolyline.point_at(packed, s)
		var inside := _settlement(Vector2(at.x, at.y))
		if i > i0 and inside != before:
			var dir := 1 if inside else -1
			var at_s := s - dir * (step * 0.5) + dir * row.distance_m
			var key := Vector2i(i, dir)
			_point(slices, g, id, row_index, row, rect, at_s, -dir, key)
		before = inside


func _plan_bends(
	slices: Array[Dictionary],
	g: _Gather,
	id: int,
	row_index: int,
	row: RoadFurnitureRule,
	rect: Rect2,
	area: Rect2
) -> void:
	var packed: PackedVector4Array = g.packed[id]
	var range_s := _s_range(packed, area)
	if range_s.y < range_s.x:
		return
	var step := _rules.sample_m
	var i0 := floori(range_s.x / step)
	var i1 := ceili(range_s.y / step)
	var length := packed[packed.size() - 1].z
	var before := false
	for i in range(i0, i1 + 1):
		var s := minf(i * step, length)
		var bend := _bend_at(packed, s)
		if i > i0 and bend != before:
			var dir := 1 if bend else -1
			# The sign stands before the bend for the traffic that reaches it.
			var at_s := s - dir * row.distance_m
			_point(slices, g, id, row_index, row, rect, at_s, -dir, Vector2i(i, dir))
		before = bend


# --- helpers ---


## The distance range [x, y] of the road segments that touch `box` (y < x: none).
func _s_range(packed: PackedVector4Array, box: Rect2) -> Vector2:
	var lo := INF
	var hi := -INF
	for k in packed.size() - 1:
		var a := Vector2(packed[k].x, packed[k].y)
		var b := Vector2(packed[k + 1].x, packed[k + 1].y)
		var seg := Rect2(a, Vector2.ZERO).expand(b)
		if seg.intersects(box, true):
			lo = minf(lo, packed[k].z)
			hi = maxf(hi, packed[k + 1].z)
	return Vector2(lo, hi) if lo != INF else Vector2(1.0, 0.0)


## Appends a stretch with the road polyline around it. `spec`: cell0 (cell of item 0), count, step,
## side, offset (from the centreline), param, and for a point item `s` (its distance; a slot
## stretch has item 0 at (cell0 + 0.5) x step).
func _add_slice(
	slices: Array[Dictionary],
	packed: PackedVector4Array,
	id: int,
	row: RoadFurnitureRule,
	spec: Dictionary
) -> void:
	var point: bool = spec.has("s")
	var step: float = spec["step"]
	var count: int = spec["count"]
	var cell0: int = spec["cell0"]
	var s_first: float = spec["s"] if point else (cell0 + 0.5) * step
	var s_last := s_first + (count - 1) * step
	var margin := row.jitter_m * 0.5 + step + 1.0
	var run := _runs[id]
	var slice := {
		"kind": row.kind,
		"run": id,
		"cell0": cell0,
		"s_first": s_first,
		"step": step,
		"count": count,
		"jitter_m": 0.0 if point else row.jitter_m,
		"side": spec["side"],
		"offset_m": spec["offset"],
		"param": spec["param"],
		"lift_m": 0.0,
		"verts": _cut(packed, s_first - margin, s_last + margin),
		"class": run["class"],
	}
	if row.kind == RoadFurnitureRules.Kind.ZEBRA:
		slice["param"] = 0
		slice["half_m"] = half_at(run, s_first)
		slice["lift_m"] = RoadRibbons.lift_m(RoadRibbons.rank(int(run["class"])))
	slices.append(slice)


## The vertices of `packed` that cover [lo, hi], with the neighbours just outside.
static func _cut(packed: PackedVector4Array, lo: float, hi: float) -> PackedVector4Array:
	var first := 0
	var last := packed.size() - 1
	for k in packed.size():
		if packed[k].z <= lo:
			first = k
		if packed[k].z >= hi:
			last = k
			break
	return packed.slice(first, last + 1)
