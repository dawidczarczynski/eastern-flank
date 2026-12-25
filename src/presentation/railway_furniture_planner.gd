class_name RailwayFurniturePlanner
extends RefCounted
## What stands along the railways (TASK-219c) by the numbers of RailwayFurnitureRules: catenary
## masts and wires on electrified lines, signals before stations, crossings and junctions, panels
## and barriers at level crossings, platforms at the stations of the map data, lanterns at turnouts,
## fences in settlements and boundary posts outside. Positions come from the solved tracks of a
## RailwayPlanner; nothing here is random.
##
## The sites (crossings, stations, turnouts and the signals before them) are found once per map, on
## the first worker that asks; the repeated items are counted off along a line, so a rectangle finds
## its own (`plan_rect`, any thread). Metres; an item belongs to the rectangle of its position.
##
## A few dozen items per chunk that need the solved track height, the neighbouring tracks, roads and
## buildings: planned on the CPU and drawn as one mesh (RailwayFurnitureMesh), not a GPU layer; what
## repeats closely (fence posts and wires) is painted by the shader on a strip.

enum Kind {
	MAST,
	PORTAL,
	SIGNAL,
	PANEL,
	BARRIER,
	CROSS_SIGN,
	PLATFORM,
	SHELTER,
	LAMP,
	NAME_SIGN,
	LANTERN,
	BOUNDARY,
	WIRE,
	FENCE,
}

## Step of the items that follow the line (fences, platforms), metres.
const STEP_M := 10.0
## Crossings of one road nearer than this are one site.
const SITE_M := 40.0
## A crossing on record this near is this road's.
const RECORD_M := 12.0
## A track this far over or under the ground does not cross a road at grade.
const GRADE_M := 1.2
## An end this near to another line is a turnout.
const JOIN_M := 2.0
const CELL_M := 32.0
## As far as `_free` looks for beds and roads (half a wide road and the margin).
const REACH_M := 12.0
## No repeated item stands farther from its track (fences beyond the slopes of the earthworks).
const NEAR_M := 32.0
## Pieces of wire between two masts.
const WIRE_PARTS := 4
## A fence is not drawn between tracks: metres to the next bed.
const FENCE_CLEAR_M := 5.0
const NO_CUT := RailwayMesh.NO_CUT


## One item: its foot `at` (height `y`), `dir` its local x axis; `to` / `to_y` the far end of one
## with a length (WIRE, FENCE, PLATFORM); `extent` its size as its kind needs it (WIRE: how far the
## carrying wire is over the contact wire at both ends).
class Item:
	extends RefCounted
	var kind := 0
	var at := Vector2.ZERO
	var y := 0.0
	var dir := Vector2.RIGHT
	var to := Vector2.ZERO
	var to_y := 0.0
	var extent := Vector3.ZERO
	## In a cutting (rail.gdshader): the terrain over it, its place across the track, the unit vector
	## across, the edges of the cutting; NO_CUT outside one.
	var terrain := 0.0
	var across := 0.0
	var right := Vector2.ZERO
	var cut := Vector2(-NO_CUT, NO_CUT)


## A track at `s` metres along it.
class Frame:
	extends RefCounted
	var track: RailwayPlanner.Track
	var s := 0.0
	var p := Vector2.ZERO
	var dir := Vector2.RIGHT
	var right := Vector2.DOWN
	var height := 0.0
	var ground := 0.0
	var half := 0.0
	var offset := 0.0
	var kind := 0
	## Metres from the centre line to the feet of the slopes, left and right.
	var reach := Vector2.ZERO
	## Where the fence stands left and right (Vector2; false: nowhere; null: not looked at yet).
	var posts := [null, null]


var rules: RailwayFurnitureRules
var _planner: RailwayPlanner
var _points: Array[RailPoint] = []
## Callable(Vector2 metres) -> bool: built-up land / water.
var _built_up := Callable()
var _water := Callable()
var _mutex := Mutex.new()
var _ready := false
## The items of the sites, and per track the [from, to] of its platforms.
var _sites: Array[Item] = []
var _platforms := {}
## Vector2i cell -> Array[Vector2i(track, sample)] of the track intervals through it.
var _cells := {}
## Vector2i cell -> `_around` of it, made when asked for.
var _near_cells := {}
## Vector2i(track, block) -> the feet of its slopes (`_feet`).
var _block_feet := {}
## Of both.
var _cache_lock := Mutex.new()


func _init(
	planner: RailwayPlanner,
	p_rules: RailwayFurnitureRules,
	points: Array[RailPoint] = [],
	built_up := Callable(),
	water := Callable()
) -> void:
	_planner = planner
	rules = p_rules
	_points = points
	_built_up = built_up
	_water = water


## The items in `rect` (half-open), in a fixed order.
func plan_rect(rect: Rect2) -> Array[Item]:
	_find_sites()
	var result: Array[Item] = []
	for item in _sites:
		if rect.has_point(item.at):
			result.append(item)
	var near := rect.grow(NEAR_M)
	for t in _planner.tracks.size():
		var track := _planner.tracks[t]
		if not track.box.grow(1.0).intersects(near, true):
			continue
		for b in track.blocks.size():
			if not track.blocks[b].grow(1.0).intersects(near, true):
				continue
			var first := b * RailwayPlanner.TRACK_BLOCK
			var last := mini(first + RailwayPlanner.TRACK_BLOCK, track.points.size() - 1)
			_repeat(result, rect, t, track.along[first], track.along[last])
	return result


# --- along the line ---


## The repeated items of track `t` whose place along it lies in [from, to).
func _repeat(out: Array[Item], rect: Rect2, t: int, from: float, to: float) -> void:
	var track := _planner.tracks[t]
	if _built_up.is_valid():
		_fences(out, rect, t, from, to)
	if track.line.electrified.has(1):
		_each(from, to, rules.mast_spacing_m / WIRE_PARTS, _wires.bind(out, rect, track), 0)
		_each(
			from,
			to,
			rules.mast_spacing_m,
			func(i: int, s: float) -> void:
				if _is_near(track, s, rect) and _is_wired(track, s) and _on_ground(track, s):
					_masts(out, rect, _frame(track, s), i)
		)
	_each(
		from,
		to,
		rules.boundary_spacing_m,
		func(i: int, s: float) -> void:
			if _is_near(track, s, rect) and _on_ground(track, s):
				_boundary(out, rect, _frame(track, s), i)
	)


## Cheap: whether an item at `s` along `track` can stand in `rect` (its slopes are not looked at).
static func _is_near(track: RailwayPlanner.Track, s: float, rect: Rect2) -> bool:
	var k := clampi(track.along.bsearch(s), 1, track.points.size() - 1)
	var b := track.points[k]
	var a := track.points[k - 1]
	var t := inverse_lerp(track.along[k - 1], track.along[k], s)
	return rect.grow(NEAR_M).has_point(a.lerp(b, t))


static func _each(from: float, to: float, spacing: float, make: Callable, first := 1) -> void:
	var i := maxi(ceili(from / spacing), first)
	while i * spacing < to:
		make.call(i, i * spacing)
		i += 1


## The wires of one part of a span from `s`: one item a track.
func _wires(_i: int, s: float, out: Array[Item], rect: Rect2, track: RailwayPlanner.Track) -> void:
	var end := minf(s + rules.mast_spacing_m / WIRE_PARTS, track.along[-1])
	if end - s < 0.5 or not _is_near(track, s, rect):
		return
	if not _is_wired(track, s) or track.inside(track.gaps, s) or track.inside(track.gaps, end):
		return
	var a := _frame(track, s)
	var b := _frame(track, end)
	if not rect.has_point((a.p + b.p) * 0.5):
		return
	for side: float in [-1.0, 1.0] if a.offset > 0.5 else [0.0]:
		var item := _item(Kind.WIRE, a, a.offset * side)
		item.y = a.height + rules.contact_wire_m
		item.to = b.p + b.right * b.offset * side
		item.to_y = b.height + rules.contact_wire_m
		item.extent = Vector3(_carrier(a) - item.y, _carrier(b) - item.to_y, 0.0)
		out.append(item)


## Height of the carrying wire: it hangs between the masts.
func _carrier(frame: Frame) -> float:
	var u := fposmod(frame.s / rules.mast_spacing_m, 1.0)
	return frame.height + rules.carrier_wire_m - rules.carrier_sag_m * 4.0 * u * (1.0 - u)


func _masts(out: Array[Item], rect: Rect2, frame: Frame, i: int) -> void:
	var away := frame.offset + rules.mast_offset_m
	var double := frame.offset > 0.5
	if double and i % rules.portal_every == 0 and _has_room(frame, away):
		if rect.has_point(frame.p):
			var portal := _item(Kind.PORTAL, frame, 0.0)
			portal.dir = frame.right
			portal.extent = Vector3(away, rules.mast_height_m, 0.0)
			out.append(portal)
		return
	for side: int in [1, -1]:
		if not _free(frame, away * side, 0.2):
			continue
		if rect.has_point(frame.p + frame.right * away * side):
			var mast := _item(Kind.MAST, frame, away * side)
			# The arm reaches from the mast over the track.
			mast.dir = -frame.right * side
			mast.extent = Vector3(rules.mast_offset_m, rules.mast_height_m, 0.0)
			out.append(mast)
		if not double:
			return  # one mast a place


func _has_room(frame: Frame, away: float) -> bool:
	return _free(frame, away, 0.2) and _free(frame, -away, 0.2)


## The fences of track `t` in settlements between `from` and `to`.
func _fences(out: Array[Item], rect: Rect2, t: int, from: float, to: float) -> void:
	var track := _planner.tracks[t]
	var fences: Array[Item] = []
	var next: Frame = null
	var n := ceili(from / STEP_M)
	while n * STEP_M < to:
		var a := n * STEP_M
		n += 1
		var k := clampi(track.along.bsearch(a), 1, track.points.size() - 1)
		if not _is_line(track.kinds[k - 1]) or not _is_near(track, a, rect):
			continue
		if not _built_up.call(track.points[k]):
			continue
		var frame := next if next != null and next.s == a else _frame(track, a)
		next = _frame(track, minf(a + STEP_M, track.along[-1]))
		if next.s - a > 0.5 and _on_ground(track, a) and _on_ground(track, next.s):
			_fence(fences, rect, t, frame, next)
	_set_down(fences)
	out.append_array(fences)


func _fence(out: Array[Item], rect: Rect2, t: int, a: Frame, b: Frame) -> void:
	for span: Vector2 in _platforms.get(t, []):
		if b.s > span.x - STEP_M and a.s < span.y + STEP_M:
			return
	for side: int in [-1, 1]:
		var from: Variant = _post(a, side, rect)
		var to: Variant = null if from == null else _post(b, side, rect)
		if to == null or not rect.has_point((from + to) * 0.5):
			continue
		var item := Item.new()
		item.kind = Kind.FENCE
		item.dir = a.dir
		item.at = from
		item.to = to
		# Where it starts along the line, so the posts go on from piece to piece.
		item.extent = Vector3(a.s, rules.fence_height_m, 0.0)
		out.append(item)


## The place of the fence beside `frame`, or null: no room, or not near `rect`.
func _post(frame: Frame, side: int, rect: Rect2) -> Variant:
	var i := (side + 1) / 2
	if frame.posts[i] == null:
		var foot := frame.reach.x if side < 0 else frame.reach.y
		var away := maxf(frame.offset + rules.fence_offset_m, foot + 1.0) * side
		var place := frame.p + frame.right * away
		var good := rect.grow(STEP_M).has_point(place) and _free(frame, away, 1.0, FENCE_CLEAR_M)
		frame.posts[i] = place if good else false
	return frame.posts[i] if frame.posts[i] is Vector2 else null


## The ground under the ends of `fences`, asked for at once.
func _set_down(fences: Array[Item]) -> void:
	if fences.is_empty():
		return
	var ends := PackedVector2Array()
	for item in fences:
		ends.append(item.at)
		ends.append(item.to)
	var ground := _planner.ground_at(ends)
	for i in fences.size():
		fences[i].y = ground[2 * i]
		fences[i].to_y = ground[2 * i + 1]


func _boundary(out: Array[Item], rect: Rect2, frame: Frame, i: int) -> void:
	if not _is_line(frame.kind) or not rect.grow(NEAR_M).has_point(frame.p):
		return
	if _built_up.is_valid() and _built_up.call(frame.p):
		return
	var side := 1 if i % 2 == 0 else -1
	var foot := frame.reach.x if side < 0 else frame.reach.y
	var away := maxf(frame.offset + rules.fence_offset_m, foot + 1.0) * side
	var post := _item(Kind.BOUNDARY, frame, away)
	post.cut = Vector2(-NO_CUT, NO_CUT)
	if rect.has_point(post.at) and _free(frame, away, 0.5):
		out.append(post)


# --- sites ---


func _find_sites() -> void:
	_mutex.lock()
	if not _ready:
		_planner.solve()
		_index_tracks()
		var before: Array = []  # per track the places signals stand before
		before.resize(_planner.tracks.size())
		for t in before.size():
			before[t] = PackedFloat32Array()
		_crossings(before)
		_turnouts(before)
		_stations(before)
		for t in before.size():
			_signals(t, before[t])
		_ready = true
	_mutex.unlock()


func _index_tracks() -> void:
	for t in _planner.tracks.size():
		var track := _planner.tracks[t]
		for k in range(1, track.points.size()):
			var a := track.points[k - 1]
			var b := track.points[k]
			var seen := {}
			var parts := ceili(a.distance_to(b) / STEP_M) + 1
			for i in parts + 1:
				seen[Vector2i((a.lerp(b, float(i) / parts) / CELL_M).floor())] = true
			for cell: Vector2i in seen:
				if not _cells.has(cell):
					var made: Array[Vector2i] = []
					_cells[cell] = made
				_cells[cell].append(Vector2i(t, k))


## Panels, barriers and cross signs where a road crosses at grade.
func _crossings(before: Array) -> void:
	var by_run := {}
	for t in _planner.tracks.size():
		var track := _planner.tracks[t]
		for road: Array in track.roads:
			var s: float = road[0]
			if road.size() < 7 or road[4] or not _on_ground(track, s):
				continue
			var frame := _frame(track, s)
			if (
				_planner.road_is_bridge(road[5])
				or frame.kind == RailStyle.Kind.DISMANTLED
				or absf(frame.height - frame.ground) > GRADE_M
			):
				continue
			var on_record := false
			for level in track.line.level:
				on_record = on_record or absf(level - s) < RECORD_M
			(by_run.get_or_add(road[5], []) as Array).append([frame, road, on_record, t])
	var runs := by_run.keys()
	runs.sort()
	for run: int in runs:
		var left: Array = by_run[run]
		while not left.is_empty():
			var site := [left.pop_front()]
			var rest := []
			for hit: Array in left:
				var near: bool = (hit[0] as Frame).p.distance_to((site[0][0] as Frame).p) < SITE_M
				(site if near else rest).append(hit)
			left = rest
			_crossing(run, site, before)


## One crossing: `hits` = [[frame, road entry, on record, track], ...] of the tracks side by side.
func _crossing(run: int, hits: Array, before: Array) -> void:
	var on_record := false
	for hit: Array in hits:
		on_record = on_record or hit[2]
	var barriers := _planner.road_class(run) <= rules.barrier_max_class
	if not barriers and not on_record:
		return
	var first: Frame = hits[0][0]
	var road_dir: Vector2 = (hits[0][1] as Array)[6]
	var half := _planner.road_half_beside_m(run, first.p)
	var extent := Vector2(INF, -INF)
	for hit: Array in hits:
		var frame: Frame = hit[0]
		var sine := maxf(absf(frame.dir.cross(road_dir)), 0.3)
		var at := (frame.p - first.p).dot(road_dir)
		extent.x = minf(extent.x, at - frame.half / sine)
		extent.y = maxf(extent.y, at + frame.half / sine)
		if barriers:
			before[hit[3]].append(frame.s)
		var panel := _item(Kind.PANEL, frame, 0.0)
		panel.cut = Vector2(-NO_CUT, NO_CUT)
		panel.y = maxf(frame.height, frame.ground)
		panel.dir = frame.dir
		var gauge := _planner.styles.class_style(frame.kind).gauge_m
		# Along the track: the carriageway and the skew of the crossing.
		var skew := absf(frame.dir.dot(road_dir)) * (gauge * 0.5 + rules.panel_margin_m) / sine
		panel.extent = Vector3(half / sine + skew, frame.offset, gauge)
		_sites.append(panel)
	for way: float in [-1.0, 1.0]:
		var facing := road_dir * way  # towards the driver who comes from there
		var approach := -facing
		var reach := (extent.y if way > 0.0 else -extent.x) + rules.barrier_setback_m
		var beside := half + rules.barrier_offset_m
		var at := first.p + facing * reach + Vector2(-approach.y, approach.x) * beside
		var item := Item.new()
		item.kind = Kind.BARRIER if barriers else Kind.CROSS_SIGN
		item.at = at
		item.dir = facing
		item.y = _planner.ground_at(PackedVector2Array([at]))[0]
		item.extent = Vector3(rules.barrier_length_m, 0.0, 0.0)
		_sites.append(item)


## Lanterns where a siding leaves a main or secondary line; signals stand before both.
func _turnouts(before: Array) -> void:
	for t in _planner.tracks.size():
		var track := _planner.tracks[t]
		if track.points.size() < 2:
			continue
		for last: bool in [false, true]:
			var frame := _frame(track, track.along[-1] if last else 0.0)
			if frame.kind != RailStyle.Kind.SIDING or not _on_ground(track, frame.s):
				continue
			var hit := _nearest_line(frame.p, t)
			if hit.is_empty():
				continue
			before[hit[0]].append(hit[1])
			var main := _frame(_planner.tracks[hit[0]], hit[1])
			var into := frame.dir * (-1.0 if last else 1.0)
			# On the siding's side, at the points.
			var side := signf(into.dot(main.right))
			side = 1.0 if side == 0.0 else side
			var away := (main.offset + rules.lantern_offset_m) * side
			var lantern := _item(Kind.LANTERN, main, away)
			lantern.dir = main.dir
			_sites.append(lantern)


## [track, metres along] of a main or secondary line through `p` other than `except`, or [].
func _nearest_line(p: Vector2, except: int) -> Array:
	var best := JOIN_M
	var found := []
	for entry: Vector2i in _around(p)[0]:
		var track := _planner.tracks[entry.x]
		if entry.x == except or not _is_line(track.kinds[entry.y]):
			continue
		var a := track.points[entry.y - 1]
		var on := Geometry2D.get_closest_point_to_segment(p, a, track.points[entry.y])
		var reach := maxf(track.offset[entry.y], 0.0)
		var d := maxf(on.distance_to(p) - reach, 0.0)
		if d < best:
			best = d
			found = [entry.x, track.along[entry.y - 1] + a.distance_to(on)]
	return found


## Platforms, shelters, lamps and name signs at the stations and halts of the map data.
func _stations(before: Array) -> void:
	var taken := PackedVector2Array()
	for point in _points:
		if point.kind != RailPoint.Kind.STATION and point.kind != RailPoint.Kind.HALT:
			continue
		var places := []
		for t in _planner.tracks.size():
			var track := _planner.tracks[t]
			if not track.box.grow(rules.station_reach_m).has_point(point.position):
				continue
			var near := _project(track, point.position)
			var kind := _frame(track, near.y).kind
			if near.x > rules.station_reach_m or kind == RailStyle.Kind.DISMANTLED:
				continue
			# Between the tracks of a station there is often no room: then beside its outer sidings.
			var siding := int(not _is_line(kind))
			if siding == 0:
				before[t].append(near.y)
			var shift := 0.0
			while shift <= rules.platform_shift_m:
				for way: float in [1.0, -1.0] if shift > 0.0 else [1.0]:
					var s := near.y + shift * way
					for side: int in [1, -1]:
						places.append([siding, near.x + shift, places.size(), t, s, side])
				shift += rules.platform_shift_m * 0.25
		places.sort()
		var built := 0
		for place: Array in places:
			if built == 2:
				break
			if _platform(place[3], place[4], place[5], taken):
				built += 1


## Builds the platform centred at `s` on `side` of track `t` if there is room; `taken`: the middles
## of the others.
func _platform(t: int, s: float, side: int, taken: PackedVector2Array) -> bool:
	var track := _planner.tracks[t]
	var from := s - rules.platform_length_m * 0.5
	var to := s + rules.platform_length_m * 0.5
	if from < 0.0 or to > track.along[-1]:
		return false
	var frames: Array[Frame] = []
	var count := maxi(1, roundi(rules.platform_length_m / STEP_M))
	for i in count + 1:
		var frame := _frame(track, lerpf(from, to, float(i) / count))
		var away := _platform_middle(frame) * side
		if (
			frame.kind == RailStyle.Kind.DISMANTLED
			or not _on_ground(track, frame.s)
			or absf(frame.height - frame.ground) > GRADE_M
			or not _free(frame, away, rules.platform_width_m * 0.5)
		):
			return false
		var middle := frame.p + frame.right * away
		for other in taken:
			if other.distance_to(middle) < STEP_M * 0.6 + rules.platform_width_m:
				return false
		frames.append(frame)
	(_platforms.get_or_add(t, []) as Array).append(Vector2(from, to))
	for i in frames.size():
		var frame := frames[i]
		var away := _platform_middle(frame) * side
		taken.append(frame.p + frame.right * away)
		if i + 1 < frames.size():
			var next := frames[i + 1]
			var piece := _deck_item(Kind.PLATFORM, frame, away, side)
			piece.to = next.p + next.right * _platform_middle(next) * side
			piece.to_y = next.height + rules.platform_height_m
			piece.extent = Vector3(
				rules.platform_width_m, float(i == 0), float(i + 2 == frames.size())
			)
			_sites.append(piece)
	var outer := rules.platform_width_m * 0.5 - 0.35
	var lamps := floori(rules.platform_length_m / rules.lamp_spacing_m)
	for i in lamps:
		var frame := _frame(track, from + (i + 0.5) * rules.lamp_spacing_m)
		_sites.append(_deck_item(Kind.LAMP, frame, (_platform_middle(frame) + outer) * side, side))
	var middle := _frame(track, s)
	_sites.append(
		_deck_item(Kind.SHELTER, middle, (_platform_middle(middle) + outer - 0.35) * side, side)
	)
	for at: float in [from + 8.0, to - 8.0]:
		var frame := _frame(track, at)
		_sites.append(
			_deck_item(Kind.NAME_SIGN, frame, (_platform_middle(frame) + outer) * side, side)
		)
	return true


## An item on a platform, its x axis towards the track.
func _deck_item(kind: Kind, frame: Frame, away: float, side: int) -> Item:
	var item := _item(kind, frame, away)
	item.y = frame.height + rules.platform_height_m
	item.dir = -frame.right * side
	return item


func _platform_middle(frame: Frame) -> float:
	var ballast := _planner.styles.class_style(frame.kind).ballast_m * 0.5
	return frame.offset + ballast + rules.platform_gap_m + rules.platform_width_m * 0.5


## Signals of track `t` before the places `before`, one for each direction.
func _signals(t: int, before: PackedFloat32Array) -> void:
	var track := _planner.tracks[t]
	before.sort()
	for way: int in [1, -1]:
		var last := -INF
		for place in before:
			var s := place - rules.signal_distance_m * way
			if s <= 0.0 or s >= track.along[-1] or s - last < rules.signal_apart_m:
				continue
			var frame := _frame(track, s)
			if not _is_line(frame.kind) or not _on_ground(track, s):
				continue
			for side: int in [way, -way]:
				var away := (frame.offset + rules.signal_offset_m) * side
				if not _free(frame, away, 0.1):
					continue
				var item := _item(Kind.SIGNAL, frame, away)
				item.dir = -frame.dir * way  # the lamps face the driver
				item.extent = Vector3(0.0, rules.signal_height_m, 0.0)
				_sites.append(item)
				last = s
				break


# --- geometry ---


static func _is_line(kind: int) -> bool:
	return kind == RailStyle.Kind.MAIN or kind == RailStyle.Kind.SECONDARY


static func _on_ground(track: RailwayPlanner.Track, s: float) -> bool:
	for spans: Array[Vector2] in [track.decks, track.gaps]:
		for span in spans:
			if s > span.x - 0.5 and s < span.y + 0.5:
				return false
	return true


static func _is_wired(track: RailwayPlanner.Track, s: float) -> bool:
	var line := track.line
	return line.electrified[clampi(line.along.bsearch(s), 0, line.along.size() - 1)] == 1


func _frame(track: RailwayPlanner.Track, s: float) -> Frame:
	var made := Frame.new()
	var k := clampi(track.along.bsearch(s), 1, track.points.size() - 1)
	var t := clampf(inverse_lerp(track.along[k - 1], track.along[k], s), 0.0, 1.0)
	made.track = track
	made.s = s
	made.p = track.points[k - 1].lerp(track.points[k], t)
	made.dir = (track.points[k] - track.points[k - 1]).normalized()
	made.right = track.normals[k - 1].lerp(track.normals[k], t).normalized()
	made.height = lerpf(track.height[k - 1], track.height[k], t)
	made.ground = lerpf(track.ground[k - 1], track.ground[k], t)
	made.half = lerpf(track.half[k - 1], track.half[k], t)
	made.offset = lerpf(track.offset[k - 1], track.offset[k], t)
	made.kind = track.kinds[k - 1]
	made.reach = Vector2.ONE * made.half
	if absf(made.height - made.ground) > RailwayMesh.STEP_MIN_M * 2.0:
		var block := (k - 1) / RailwayPlanner.TRACK_BLOCK
		var feet := _feet(track, block)
		var i := (k - 1) - block * RailwayPlanner.TRACK_BLOCK
		made.reach = feet[i].lerp(feet[i + 1], t)
	return made


## The feet of the slopes (Frame.reach) at the samples of a block of `track`; found once.
func _feet(track: RailwayPlanner.Track, block: int) -> PackedVector2Array:
	var key := Vector2i(_planner.tracks.find(track), block)
	_cache_lock.lock()
	var known: Variant = _block_feet.get(key)
	_cache_lock.unlock()
	if known != null:
		return known
	var first := block * RailwayPlanner.TRACK_BLOCK
	var last := mini(first + RailwayPlanner.TRACK_BLOCK, track.points.size() - 1)
	var need := PackedInt32Array(range(first, last + 1))
	var sections := RailwayMesh.sections_of(_planner, track, need)
	var made := PackedVector2Array()
	for i in need.size():
		made.append(Vector2(sections.reach[2 * i], sections.reach[2 * i + 1]))
	_cache_lock.lock()
	_block_feet[key] = made
	_cache_lock.unlock()
	return made


## An item standing `across` metres beside the centre line, on the bed or its slope.
func _item(kind: Kind, frame: Frame, across: float) -> Item:
	var item := Item.new()
	item.kind = kind
	item.at = frame.p + frame.right * across
	item.dir = frame.dir
	item.right = frame.right
	item.across = across
	item.y = frame.height
	item.terrain = frame.ground
	var reach := frame.reach.x if across < 0.0 else frame.reach.y
	if absf(across) > frame.half:
		var ground := _planner.ground_at(PackedVector2Array([item.at]))[0]
		var t := clampf((absf(across) - frame.half) / maxf(reach - frame.half, 0.01), 0.0, 1.0)
		item.y = lerpf(frame.height, ground, t)
		item.terrain = ground
	if frame.ground - frame.height > RailwayMesh.STEP_MIN_M:
		item.cut = Vector2(-frame.reach.x, frame.reach.y)
	return item


## (distance, metres along) of the point of `track` nearest to `p`.
static func _project(track: RailwayPlanner.Track, p: Vector2) -> Vector2:
	var best := Vector2(INF, 0.0)
	for k in range(1, track.points.size()):
		var a := track.points[k - 1]
		var on := Geometry2D.get_closest_point_to_segment(p, a, track.points[k])
		var d := on.distance_to(p)
		if d < best.x:
			best = Vector2(d, track.along[k - 1] + a.distance_to(on))
	return best


## Whether the place `across` metres beside `frame` is at least `margin` metres clear of every other
## bed (`beds` metres, if that is more), road, building and water.
func _free(frame: Frame, across: float, margin: float, beds := 0.0) -> bool:
	var p := frame.p + frame.right * across
	var around := _around(p)
	for entry: Vector2i in around[0]:
		var track := _planner.tracks[entry.x]
		if track == frame.track:
			continue
		var on := Geometry2D.get_closest_point_to_segment(
			p, track.points[entry.y - 1], track.points[entry.y]
		)
		var ballast := _planner.styles.class_style(track.kinds[entry.y]).ballast_m * 0.5
		if on.distance_to(p) < track.offset[entry.y] + ballast + maxf(margin, beds):
			return false
	for road: Array in around[1]:
		var on := Geometry2D.get_closest_point_to_segment(p, road[0], road[1])
		if on.distance_to(p) < float(road[2]) + margin:
			return false
	if _planner.buildings != null and _planner.buildings.contains(p, margin):
		return false
	return not (_water.is_valid() and _water.call(p))


## What stands near the cell of `p`, found once: [track intervals as Vector2i(track, sample), road
## segments as [a, b, half width]], each within REACH_M of it.
func _around(p: Vector2) -> Array:
	var cell := Vector2i((p / CELL_M).floor())
	_cache_lock.lock()
	var known: Variant = _near_cells.get(cell)
	_cache_lock.unlock()
	if known != null:
		return known
	var box := Rect2(Vector2(cell) * CELL_M, Vector2.ONE * CELL_M).grow(REACH_M)
	var made := [_tracks_in(box), _roads_in(box)]
	_cache_lock.lock()
	_near_cells[cell] = made
	_cache_lock.unlock()
	return made


func _tracks_in(box: Rect2) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var seen := {}
	var low := Vector2i((box.position / CELL_M).floor())
	var high := Vector2i((box.end / CELL_M).floor())
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			for entry: Vector2i in _cells.get(Vector2i(x, y), []):
				if seen.has(entry):
					continue
				seen[entry] = true
				var track := _planner.tracks[entry.x]
				if _touches(track.points[entry.y - 1], track.points[entry.y], box):
					result.append(entry)
	return result


func _roads_in(box: Rect2) -> Array:
	var result := []
	for road: Array in _planner.roads_near(box):
		var course: PackedVector2Array = road[0]
		for i in range(1, course.size()):
			if _touches(course[i - 1], course[i], box):
				result.append([course[i - 1], course[i], road[1]])
	return result


static func _touches(a: Vector2, b: Vector2, box: Rect2) -> bool:
	return (
		minf(a.x, b.x) <= box.end.x
		and maxf(a.x, b.x) >= box.position.x
		and minf(a.y, b.y) <= box.end.y
		and maxf(a.y, b.y) >= box.position.y
	)
