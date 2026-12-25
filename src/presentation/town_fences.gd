# gdlint: disable=max-public-methods
class_name TownFences
extends RefCounted
## The fences and walls, heating pipes, transformer stations and power lines of the towns and
## villages (TASK-274f): TownFenceField asks for the stretches and wires of a chunk. Everything is
## chosen once per map from its own neighbourhood - a border by its area, a school by its buildings,
## a row of houses, a power line and a pipe by their street, a transformer by its cell - kept in
## a cache and only cut to the chunk by position, so no chunking doubles or loses a panel.
##
## Order (each keeps off what comes before): borders, schools, transformers, power lines, pipes,
## yard walls, house fences. The village fences come last so that switching them off
## (TownFenceRules.village_fences_enabled) changes nothing else.
##
## Metres, the frame of RoadGeometry; pure, any thread. The caches' makers run outside the lock
## (two workers may make the same, the first one's stands).

## What a stretch is drawn with; its values never meet RoadFurnitureRules.Kind.
enum Group { WALLS = 100, FENCES, SUPPLY }
## The things of the supply mesh (TownFenceMeshes), a stretch's `param`.
enum Supply { PIPE, PORTAL, PIPE_END, POLE_CONCRETE, POLE_WOOD, KIOSK, TOWER }
enum Kind { BORDER, SCHOOL, YARD, HOUSE }

const STYLE_SALT := 0x5F01
const SHARE_SALT := 0x5F02
const SIDE_SALT := 0x5F03
const PIPE_SALT := 0x6904
const WOOD_SALT := 0x5F05
const LANE := TownPavingLook.Lane


## A fence or wall that stands.
class Line:
	extends RefCounted
	var points := PackedVector2Array()
	var style := 0
	var kind := Kind.BORDER
	var box := Rect2()

	func _init(line: PackedVector2Array, style_index: int, line_kind: Kind) -> void:
		points = line
		style = style_index
		kind = line_kind
		box = Rect2(line[0], Vector2.ZERO)
		for p in line:
			box = box.expand(p)

	## Metres from `p`, at most `most`.
	func distance(p: Vector2, most: float) -> float:
		if not box.grow(most).has_point(p):
			return most
		var out := most
		for k in points.size() - 1:
			var near := Geometry2D.get_closest_point_to_segment(p, points[k], points[k + 1])
			out = minf(out, near.distance_to(p))
		return out


var rules: TownFenceRules
var town: TownFurniture
var planner: RoadFurniturePlanner
var index: TownFenceIndex
## Callable(Vector2 metres) -> the drawn ground, metres (invalid: flat).
var ground := Callable()
## Clipped hedges along the streets (TownStreetGreen.hedges): no fence beside one.
var hedges: Array[Line] = []
var seed_value := 0
var _cache := {}
var _mutex := Mutex.new()


## The fences over the paving and roads of `furniture`; `made` the index of the same map and rules.
static func make(
	furniture: TownFurniture,
	planner_in: RoadFurniturePlanner,
	made: TownFenceIndex,
	table: TownFenceRules = null
) -> TownFences:
	if furniture == null or planner_in == null or made == null:
		return null
	var out := TownFences.new()
	out.rules = table if table != null else TownFenceRules.shipped()
	out.town = furniture
	out.planner = planner_in
	out.index = made
	out.seed_value = planner_in.seed_value()
	return out


## The value of `key`, made by `maker` the first time (outside the lock).
func once(key: Variant, maker: Callable) -> Variant:
	_mutex.lock()
	var known := _cache.has(key)
	var found: Variant = _cache.get(key)
	_mutex.unlock()
	if known:
		return found
	found = maker.call()
	_mutex.lock()
	if not _cache.has(key):
		_cache[key] = found
	found = _cache[key]
	_mutex.unlock()
	return found


func unit(p: Vector2, salt: int, part := 0) -> float:
	return VegetationHash.unit(
		VegetationHash.cell_hash(seed_value, Vector2i((p * 2.0).round()), salt), part
	)


## One of `styles` by the hash of `p`.
func pick(p: Vector2, styles: PackedByteArray) -> int:
	return styles[mini(int(unit(p, STYLE_SALT, 1) * styles.size()), styles.size() - 1)]


# --- what stands ---


func border(n: int) -> Array[Line]:
	return once(["border", n], func() -> Variant: return TownFenceLines.new(self).border(n))


## The whole closed line the fence of border `n` is cut from.
func border_line(n: int) -> PackedVector2Array:
	return once(["moved", n], func() -> Variant: return TownFenceLines.new(self).moved(n))


func school(n: int) -> Array[Line]:
	return once(["school", n], func() -> Variant: return TownFenceLines.new(self).school(n))


## The rows of houses along a street that have a fence (Array of TownFenceRows.Row), the fence of
## row `n` of them, and the walls between the houses of a street.
func rows(street: int) -> Array:
	return once(["rows", street], func() -> Variant: return TownFenceRows.new(self).rows(street))


func row(street: int, n: int) -> Array[Line]:
	return once(
		["row", street, n],
		func() -> Variant: return TownFenceRows.new(self).fence(street, rows(street)[n])
	)


func yards(street: int) -> Array[Line]:
	return once(["yards", street], func() -> Variant: return TownFenceRows.new(self).yards(street))


## [street, side, metres along, first, last metre along, distance] of the road house `i` belongs to.
func home(i: int) -> Array:
	return once(["home", i], func() -> Variant: return TownFenceRows.new(self).home(i))


## The transformer of a cell of transformer_cell_m: a TownFurniture item, {} without.
func transformer(cell: Vector2i) -> Dictionary:
	return once(
		["transformer", cell], func() -> Variant: return TownSupply.new(self).transformer(cell)
	)


## The power lines of a street: Array of TownSupply.PowerLine.
func power_lines(street: int) -> Array:
	return once(
		["power", street], func() -> Variant: return TownSupply.new(self).power_lines(street)
	)


## The pole of slot `k` of `line`, {} without.
func pole(street: int, line: TownSupply.PowerLine, k: int) -> Dictionary:
	return once(
		["pole", street, k], func() -> Variant: return TownSupply.new(self).pole(street, line, k)
	)


## The wires from slot `k` to the next one, null without.
func span(street: int, line: TownSupply.PowerLine, k: int) -> TownSupply.Span:
	return once(
		["span", street, k],
		func() -> Variant:
			return TownSupply.new(self).span(pole(street, line, k), pole(street, line, k + 1))
	)


## The heating pipes of a street: Array of TownSupply.Pipe.
func pipes(street: int) -> Array:
	return once(["pipes", street], func() -> Variant: return TownSupply.new(self).pipes(street))


## Every line within `rect`. `upto`: only the kinds that come before it.
func lines_in(rect: Rect2, upto := Kind.size()) -> Array[Line]:
	var out: Array[Line] = []
	for n in index.borders_in(rect):
		_keep(out, border(n), rect)
	if upto > Kind.SCHOOL:
		for n in index.schools_in(rect):
			_keep(out, school(n), rect)
	if upto > Kind.YARD:
		for n in index.streets_in(rect):
			if upto > Kind.HOUSE:
				var of_street := rows(n)
				for k in of_street.size():
					if (of_street[k] as TownFenceRows.Row).box.intersects(rect, true):
						_keep(out, row(n, k), rect)
			_keep(out, yards(n), rect)
	return out


static func _keep(out: Array[Line], lines: Array[Line], rect: Rect2) -> void:
	for line in lines:
		if line.box.grow(0.01).intersects(rect, true):
			out.append(line)


## The transformers whose position is in `rect`.
func transformers_in(rect: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var side := rules.transformer_cell_m
	for key in TownFenceIndex._cells(rect, side):
		var item := transformer(key)
		if not item.is_empty() and rect.has_point(item["position"]):
			out.append(item)
	return out


## The poles whose position is in `rect`, as items.
func poles_in(rect: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var around := rect.grow(rules.pole_reach_m)
	for street in index.streets_in(rect):
		for line: TownSupply.PowerLine in power_lines(street):
			for k in line.slots.size():
				if around.has_point(line.slots[k]):
					var found := pole(street, line, line.from + k)
					if not found.is_empty() and rect.has_point(found["position"]):
						out.append(found)
	return out


## The spans of wire whose middle is in `rect`.
func spans_in(rect: Rect2) -> Array:
	var out: Array = []
	var around := rect.grow(rules.pole_reach_m)
	for street in index.streets_in(rect.grow(rules.span_longest_m)):
		for line: TownSupply.PowerLine in power_lines(street):
			for k in line.slots.size() - 1:
				if not around.has_point((line.slots[k] + line.slots[k + 1]) * 0.5):
					continue
				var found := span(street, line, line.from + k)
				if found != null and rect.has_point((found.a + found.b) * 0.5):
					out.append(found)
	return out


## The lamps and town furniture whose box may come within `reach` of `p` (items, TownFurniture).
func furniture_near(p: Vector2, reach: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item in furniture_in(Rect2(p, Vector2.ZERO).grow(reach + TownFenceSpace.ITEM_REACH_M)):
		if (
			(item["position"] as Vector2).distance_to(p)
			< reach + (item["half"] as Vector2).length()
		):
			out.append(item)
	return out


## The lamps and town furniture that stand in `rect`. A chunk the street furniture's layer has
## planned is read as it is; elsewhere (that layer reaches less far) only the quarter that is asked
## for is planned. Both give the same items: what stands where does not depend on the rectangle.
func furniture_in(rect: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var side := RoadFurnitureField.CHUNK_UNITS * MapScale.metres_per_unit * 0.5
	for key in TownFenceIndex._cells(rect, side):
		var quarter := Rect2(Vector2(key) * side, Vector2.ONE * side)
		for item in _furniture_of(key, side):
			if rect.has_point(item["position"]) and quarter.has_point(item["position"]):
				out.append(item)
	return out


func _furniture_of(quarter: Vector2i, side: float) -> Array[Dictionary]:
	var chunk := Vector2i((Vector2(quarter) * 0.5).floor())
	var known: Variant = town.known_standing(
		Rect2(Vector2(chunk) * side * 2.0, Vector2.ONE * side * 2.0)
	)
	if known != null:
		return known
	return town.standing(planner, Rect2(Vector2(quarter) * side, Vector2.ONE * side))


# --- streets ---


## The point `s` metres along a street: [point, unit direction].
func on_street(street: int, s: float) -> Array:
	var course := index.streets[street]
	var k := clampi(course.along.bsearch(s, false) - 1, 0, course.line.size() - 2)
	var a := course.line[k]
	var b := course.line[k + 1]
	var ahead := (b - a).normalized()
	return [a + ahead * clampf(s - course.along[k], 0.0, a.distance_to(b)), ahead]


static func out_of(ahead: Vector2, side: int) -> Vector2:
	return Vector2(-ahead.y, ahead.x) * (1.0 if side == 1 else -1.0)


## Metres from the middle of a street to the edge of what is paved on `side`, its half carriageway,
## and 1 where a sidewalk or bay lies there: (edge, half, paved).
func edge(street: int, s: float, side: int) -> Vector3:
	var parts := index.streets[street].parts
	var n := 0
	while n < parts.size() - 1 and s > float(parts[n][1]) + float(parts[n][2]):
		n += 1
	var run: int = parts[n][0]
	var at := clampf(s - float(parts[n][1]), 0.0, float(parts[n][2]))
	var own := side
	if parts[n][3]:
		at = float(parts[n][2]) - at
		own = 1 - side
	var look := town.paving.look(run)
	if look != null and look.intervals() > 0:
		var i := look.interval_at(at)
		if look.drawn[i] != 0:
			var half := look.half_at(i, at)
			var lanes := look.side_at(i, at, own)
			var beside := maxf(lanes[LANE.OUTER], lanes[LANE.BAY])
			return Vector3(half + beside, half, 1.0 if beside > 0.0 else 0.0)
	var plain := town.index.widths().half_at(run, at)
	return Vector3(plain, plain, 0.0)


## The verge of a street without a sidewalk, metres.
func verge(street: int, s: float) -> float:
	var parts := index.streets[street].parts
	var n := 0
	while n < parts.size() - 1 and s > float(parts[n][1]) + float(parts[n][2]):
		n += 1
	return RoadRibbons.verge_m(town.paving.roads().run_style(parts[n][0]))


# --- stretches ---


## The stretches of `rect` for RoadFurnitureTexture: kind = Group, param = the style or Supply.
## Panels belong to the rectangle their middle is in.
func stretches(rect: Rect2) -> Array[Dictionary]:
	var out := line_stretches(rect)
	out.append_array(supply_stretches(rect))
	return out


## Those of the fences and walls.
func line_stretches(rect: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for line in lines_in(rect):
		_add_line(out, line, rect)
	return out


## Those of the stations, poles and pipes (Group.SUPPLY), which are seen from further away.
func supply_stretches(rect: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item in transformers_in(rect):
		out.append(slice_of(item))
	for item in poles_in(rect):
		out.append(slice_of(item))
	for street in index.streets_in(rect):
		for pipe: TownSupply.Pipe in pipes(street):
			_add_pipe(out, pipe, rect)
	return out


func _add_line(out: Array[Dictionary], line: Line, rect: Rect2) -> void:
	var wanted := rules.styles[line.style].panel_m
	for part in parted(line.points, rules.corner_deg):
		var packed := ScatterPolyline.packed(part)
		var total := packed[packed.size() - 1].z
		var count := maxi(roundi(total / wanted), 1)
		var style := line.style
		while style >= 0:
			var look := rules.styles[style]
			_add_slices(
				out,
				packed,
				Vector3(0.0, total / count, count),
				Group.FENCES if look.see_through else Group.WALLS,
				style,
				rect
			)
			style = look.also


func _add_pipe(out: Array[Dictionary], pipe: TownSupply.Pipe, rect: Rect2) -> void:
	var packed := ScatterPolyline.packed(pipe.points)
	for part in pipe.parts:
		var length := part.y - part.x
		var count := maxi(roundi(length / rules.pipe_step_m), 1)
		var steps := Vector3(part.x, length / count, count)
		_add_slices(out, packed, steps, Group.SUPPLY, Supply.PIPE, rect)
	for portal in pipe.portals:
		var steps := Vector3(portal.x, portal.y - portal.x, 1)
		_add_slices(out, packed, steps, Group.SUPPLY, Supply.PORTAL, rect)
	# Both ends go down into a chamber, each beyond the last support.
	var back := pipe.points.duplicate()
	back.reverse()
	var total := packed[packed.size() - 1].z
	for end: Array in [
		[packed, pipe.parts[pipe.parts.size() - 1].y],
		[ScatterPolyline.packed(back), total - pipe.parts[0].x]
	]:
		_add_slices(out, end[0], Vector3(end[1], 0.0, 1), Group.SUPPLY, Supply.PIPE_END, rect)


## Appends the runs of panels in `rect` of the line `packed`: `steps` = (metres of the first one's
## beginning, panel length, count).
static func _add_slices(
	out: Array[Dictionary],
	packed: PackedVector4Array,
	steps: Vector3,
	group: Group,
	param: int,
	rect: Rect2
) -> void:
	var first := -1
	for k in int(steps.z) + 1:
		var inside := false
		if k < int(steps.z):
			var at := ScatterPolyline.point_at(packed, steps.x + (k + 0.5) * steps.y)
			inside = rect.has_point(Vector2(at.x, at.y))
		if inside and first < 0:
			first = k
		elif not inside and first >= 0:
			var from := steps.x + first * steps.y
			var to := steps.x + k * steps.y
			# (the end of a pipe has no length of its own: it goes on as the line came)
			var line := cropped(packed, from - (1.0 if steps.y <= 0.0 else 0.0), to)
			out.append(_slice(line, from + steps.y * 0.5, steps.y, k - first))
			out[out.size() - 1]["kind"] = group
			out[out.size() - 1]["param"] = param
			first = -1


static func _slice(verts: PackedVector4Array, first: float, step: float, count: int) -> Dictionary:
	return {
		"kind": 0,
		"run": 0,
		"cell0": 0,
		"s_first": first,
		"step": step,
		"count": count,
		"jitter_m": 0.0,
		"side": -1,
		"offset_m": 0.0,
		"param": 0,
		"lift_m": 0.0,
		"verts": verts,
		"class": 0,
		"free": true,
	}


## A stretch of the one item `item` (a pole or transformer): it stands upright on the ground at the
## middle of a short line.
static func slice_of(item: Dictionary) -> Dictionary:
	var p: Vector2 = item["position"]
	var dir: Vector2 = item["dir"]
	var out := _slice(
		PackedVector4Array(
			[
				Vector4(p.x - dir.x, p.y - dir.y, 0.0, 0.0),
				Vector4(p.x, p.y, 1.0, 0.0),
				Vector4(p.x + dir.x, p.y + dir.y, 2.0, 0.0)
			]
		),
		1.0,
		1.0,
		1
	)
	out["kind"] = Group.SUPPLY
	out["param"] = item["item"]
	return out


## The part of the line `packed` from `from` to `to` metres, distances kept.
static func cropped(packed: PackedVector4Array, from: float, to: float) -> PackedVector4Array:
	var total := packed[packed.size() - 1].z
	from = clampf(from, 0.0, total)
	to = clampf(maxf(to, from + 0.01), 0.0, total)
	var a := ScatterPolyline.point_at(packed, from)
	var out := PackedVector4Array([Vector4(a.x, a.y, from, 0.0)])
	for v in packed:
		if v.z > from + 0.01 and v.z < to - 0.01:
			out.append(v)
	var b := ScatterPolyline.point_at(packed, to)
	out.append(Vector4(b.x, b.y, to, 0.0))
	return out


## `cropped` as points.
static func part_of(line: PackedVector2Array, from: float, to: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for v in cropped(ScatterPolyline.packed(line), from, to):
		out.append(Vector2(v.x, v.y))
	return out


## `line` cut at the vertices where it turns by more than `degrees`: panels end at a corner.
static func parted(line: PackedVector2Array, degrees: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var part := PackedVector2Array([line[0]])
	for k in range(1, line.size()):
		if line[k].distance_to(part[part.size() - 1]) < 0.01:
			continue
		if part.size() > 1:
			var before := part[part.size() - 1] - part[part.size() - 2]
			if absf(before.angle_to(line[k] - part[part.size() - 1])) > deg_to_rad(degrees):
				out.append(part)
				part = PackedVector2Array([part[part.size() - 1]])
		part.append(line[k])
	if part.size() > 1:
		out.append(part)
	return out
