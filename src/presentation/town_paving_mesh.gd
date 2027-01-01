class_name TownPavingMesh
extends RefCounted
## Writes what TownPaving decided into the arrays of the road ribbon (TASK-274b): the strip of a run
## with a TownPavingLook and the kerb and sidewalk round a street corner. No extra vertex buffer,
## node or draw call: the lane beside the carriageway, the earth verge of the open country, carries
## kerb, green strip, bays and sidewalk, painted by road.gdshader from the widths in its vertices.
##
## Per vertex, as RoadRibbons but on a paved side: CUSTOM0.z = where the sidewalk begins and
## CUSTOM1.y = where it ends (metres from the carriageway's edge, EDGE_M without one), CUSTOM0.w = 1
## + how far the kerb is lowered, CUSTOM1.w = - the depth of the street bays, CUSTOM1.z = the
## old code + TownPavingLook.EXT_UNIT * ext. On a cycle path CUSTOM0.z = the metres along the path
## from the painted bicycle and UV.y counts to the right of the path's direction, not the run's
## (TASK-314). Paved lanes go into MeshArrays.under: every
## carriageway and junction patch is drawn over them, so a sidewalk runs on under a mouth and never
## covers another road.

const EDGE_M := TownPavingLook.EDGE_M
const LANE := TownPavingLook.Lane
## Metres to the painted bicycle on a stretch of a cycle path without one.
const NO_SYMBOL_M := 1000.0
const PAINT_BITS := 7 << TownPavingLook.PAINT_SHIFT
## Share of a corner's radius its sidewalk may fill (no fold on the inside).
const CORNER_SHARE := 0.95
## RoadRibbons.rank of a service road.
const SERVICE_RANK := 2
## Side of a lookup cell of `cut`.
const CUT_CELL_M := 16.0
## Longest side of a triangle of `cut`.
const TRIANGLE_M := 9.0

## Metres a way without a kerb takes to run out at an open end: longer with the battle look
## (SceneGround).
static var end_fade_m := EDGE_M


## What the sections of one strip share.
class Strip:
	extends RefCounted
	var out: RoadRibbons.MeshArrays
	var look: TownPavingLook
	var points := PackedVector2Array()
	var along := PackedFloat32Array()
	var start_tangent := Vector2.ZERO
	var end_tangent := Vector2.ZERO
	var way_id := 0
	var code := 0
	var verge := 0.0
	var ruts := false
	var lift := 0.0
	var mpu := 1.0
	var profile: RoadElevation.Profile

	## Direction of travel and mitre at point `k`.
	func frame(k: int) -> Vector3:
		var last := points.size() - 1
		var n_in := (points[k] - points[k - 1]).normalized() if k > 0 else Vector2.ZERO
		var tangent := RoadRibbons._tangent(points, k)
		if k == 0 and start_tangent != Vector2.ZERO:
			tangent = start_tangent
		elif k == last and end_tangent != Vector2.ZERO:
			tangent = end_tangent
		elif k > 0 and k < last:
			return Vector3(
				tangent.x, tangent.y, 1.0 / maxf(tangent.dot(n_in), 1.0 / RoadRibbons.MITRE_MAX)
			)
		return Vector3(tangent.x, tangent.y, 1.0)

	## Writes the cross section at `centre`, `at` metres along, as interval `i` of the look shows it
	## (`fade` 0 at the outer end of a cap); its first vertex.
	func section(centre: Vector2, turn: Vector3, at: float, i: int, fade: float) -> int:
		var base := out.points.size()
		var normal := Vector2(-turn.y, turn.x)
		var half := look.half_at(i, at)
		var bits := look.ext[i]
		var full := float(code + TownPavingLook.EXT_UNIT * bits)
		if bits & TownPavingMesh.PAINT_BITS != 0:
			full = float(code & ~(RoadRibbons.RUTS_BIT) | (TownPavingLook.EXT_UNIT * bits))
		var grass := 0.0
		if (
			ruts
			and bits == 0
			and fade > 0.0
			and (
				RoadStyles.grassy_hash(way_id, floori(at / RoadStyles.GRASSY_STRETCH_M))
				< RoadStyles.GRASSY_CENTRE_SHARE
			)
		):
			grass = 1.0
		var facing := -1.0 if look.symbols_against else 1.0
		var raise := RoadRibbons.RAISE_NONE
		if profile != null:
			var height := profile.height_at(at)
			if height > RoadElevation.NONE:
				raise = height / mpu
		for side in 2:
			var sign_of := -1.0 if side == 0 else 1.0
			var wide := verge
			var inner := grass
			var low := 0.0
			var bay := 0.0
			if not look.is_raw(i, side):
				wide = TownPavingMesh.EDGE_M
				inner = 0.0
				if not look.symbols.is_empty():
					inner = clampf(at - look.symbols[i], -NO_SYMBOL_M, NO_SYMBOL_M) * facing
				if bits & TownPavingLook.KERB != 0:
					var lane := look.side_at(i, at, side)
					wide = maxf(lane[LANE.OUTER], wide)
					inner = lane[LANE.INNER]
					low = lane[LANE.LOW]
					bay = lane[LANE.BAY]
			var outward := normal * sign_of
			for n in 2:
				# Left: outer edge, carriageway edge; right: carriageway edge, outer edge.
				var across := (half + (wide if n == side else 0.0)) * sign_of
				out.points.append((centre + normal * across * turn.z) / mpu)
				out.uv.append(Vector2(at, across * facing))
				out.dirs.append(outward)
				out.custom0.append(outward.x)
				out.custom0.append(outward.y)
				out.custom0.append(inner)
				out.custom0.append(fade * (1.0 + low))
				out.custom1.append(half)
				out.custom1.append(wide)
				out.custom1.append(full)
				out.custom1.append(-bay)
				out.lift.append(lift)
				if profile != null:
					out.raise.append(raise)
		return base

	## The three lanes between the sections at vertices `a` and `b` of interval `i`.
	func quads(a: int, b: int, i: int) -> void:
		var left := out.indices if look.is_raw(i, 0) else out.under
		var right := out.indices if look.is_raw(i, 1) else out.under
		TownPavingMesh.quad(out.points, left, a, a + 1, b, b + 1)
		TownPavingMesh.quad(out.points, out.indices, a + 1, a + 2, b + 1, b + 2)
		TownPavingMesh.quad(out.points, right, a + 2, a + 3, b + 2, b + 3)


## The strip of `run` drawn as `look` (`last_vertex`: the last vertex of its course, RoadJunctions'
## key of its end); the other arguments as RoadRibbons.append_run.
static func append_run(
	out: RoadRibbons.MeshArrays,
	roads: RoadGeometry,
	run: int,
	look: TownPavingLook,
	last_vertex: int,
	nodes: Dictionary,
	circles: Array[Vector3],
	joins: Dictionary,
	mpu: float,
	owner: RoadRibbons.Owner = null
) -> void:
	var poly := roads.run_polyline(run)
	var spans: Array = (joins["cuts"] as Dictionary).get(run, [])
	var pieces := RoadRibbons._keep(look.points, look.along, spans)
	if roads.run_has_flag(run, RoadGeometry.FLAG_BRIDGE) and not circles.is_empty():
		var bridged: Array[Dictionary] = []
		for piece in pieces:
			for sub in RoadRibbons._outside(piece["points"], piece["along"], circles):
				sub["cut_start"] = sub["cut_start"] or piece["cut_start"]
				sub["cut_end"] = sub["cut_end"] or piece["cut_end"]
				bridged.append(sub)
		pieces = bridged
	var loop := poly[0] == poly[poly.size() - 1]
	var tangents: Dictionary = joins["tangents"]
	var numbers := (
		owner.strip_styles.of(roads, run)
		if owner != null and owner.strip_styles != null
		else RoadRibbons.strip_style(roads, run)
	)
	for piece in pieces:
		var strip := Strip.new()
		strip.points = piece["points"]
		if strip.points.size() < 2:
			continue
		strip.along = piece["along"]
		strip.out = out
		strip.look = look
		strip.way_id = roads.run_way_ids[run]
		strip.verge = numbers[0]
		strip.code = int(numbers[1])
		strip.ruts = numbers[3] != 0.0
		strip.lift = RoadRibbons.lift_m(int(numbers[2])) / mpu
		strip.mpu = mpu
		if owner != null and owner.elevation != null:
			strip.profile = owner.elevation.profile(run)
		var first_cap := false
		var last_cap := false
		if not piece["cut_start"]:
			var mode := RoadRibbons._end_mode(nodes, run, false, poly[0], loop)
			strip.start_tangent = tangents.get(Vector2i(run, 0), mode["tangent"])
			first_cap = mode["cap"]
		if not piece["cut_end"]:
			var mode := RoadRibbons._end_mode(nodes, run, true, poly[poly.size() - 1], loop)
			strip.end_tangent = tangents.get(Vector2i(run, last_vertex), mode["tangent"])
			last_cap = mode["cap"]
		_append_strip(strip, first_cap, last_cap, owner)


static func _append_strip(
	strip: Strip, first_cap: bool, last_cap: bool, owner: RoadRibbons.Owner
) -> void:
	var points := strip.points
	var along := strip.along
	var look := strip.look
	var count := points.size()
	# The points near the owner's clip and their neighbours, as RoadRibbons._append_strip.
	var lo := 0
	var hi := count - 1
	if owner != null:
		lo = count
		hi = -1
		for k in count:
			if owner.clip.has_point(points[k]):
				lo = mini(lo, k)
				hi = k
		if hi < 0:
			return
		lo = maxi(lo - 1, 0)
		hi = mini(hi + 1, count - 1)
	first_cap = first_cap and lo == 0
	last_cap = last_cap and hi == count - 1
	var centres := points.slice(lo, hi + 1)
	var caps := Vector2.ZERO
	if first_cap:
		caps.x = _cap_m(strip, 0)
		var turn := strip.frame(0)
		centres.insert(0, points[0] - Vector2(turn.x, turn.y) * caps.x)
	if last_cap:
		caps.y = _cap_m(strip, look.intervals() - 1)
		var turn := strip.frame(count - 1)
		centres.append(points[count - 1] + Vector2(turn.x, turn.y) * caps.y)
	var keep := PackedByteArray()
	if owner != null:
		keep = owner.keep.call(centres)
	if strip.profile != null:
		strip.out.pad_raise()
	# Point index of section s (a cap: one outside the points).
	var shift := lo - (1 if first_cap else 0)
	var drawn_to := -1  # the section the last quad ended on, its vertices and look interval
	var end := 0
	var before := -1
	for s in centres.size() - 1:
		if not keep.is_empty() and keep[s] == 0:
			continue
		var k := s + shift
		var a := clampi(k, 0, count - 1)
		var b := clampi(k + 1, 0, count - 1)
		# The interval of the look; a cap continues the one beside it.
		var i := look.interval_at((along[a] + along[b]) * 0.5)
		if k < 0:
			i = look.interval_at(along[0], 1)
		elif k + 1 >= count:
			i = look.interval_at(along[count - 1], -1)
		if look.drawn[i] == 0:
			continue
		var start := end
		if drawn_to != s or (before != i and (i != before + 1 or look.breaks_at(i))):
			var from := along[0] - caps.x if k < 0 else along[a]
			start = strip.section(centres[s], strip.frame(a), from, i, 0.0 if k < 0 else 1.0)
		var past := k + 1 >= count
		var to := along[count - 1] + caps.y if past else along[b]
		end = strip.section(centres[s + 1], strip.frame(b), to, i, 0.0 if past else 1.0)
		strip.quads(start, end, i)
		drawn_to = s + 1
		before = i


static func _cap_m(strip: Strip, i: int) -> float:
	var ext := strip.look.ext[i]
	if ext & TownPavingLook.CLEAN == 0:
		return strip.verge
	return EDGE_M if ext & TownPavingLook.KERB != 0 else end_fade_m


## Appends the quad a0 a1 / b0 b1 as two triangles, clockwise seen from above.
static func quad(
	points: PackedVector2Array, indices: PackedInt32Array, a0: int, a1: int, b0: int, b1: int
) -> void:
	RoadRibbons._triangle(points, indices, a0, b0, a1)
	RoadRibbons._triangle(points, indices, a1, b0, b1)


# --- corners ---


## The surface bits of a junction patch whose best arm is `arm`; 0 = as before.
static func patch_ext(arm: Dictionary) -> int:
	if not arm.has("look"):
		return 0
	return TownPavingLook.CLEAN | (int(arm["ext"]) & PAINT_BITS)


## What runs along the kerb return `points` from the left edge of arm `i` to the right edge of arm
## `j` (seen from the node): {"inner", "outer", "low": per point, "ext"}; empty = the earth verge.
static func corner(points: PackedVector2Array, i: Dictionary, j: Dictionary) -> Dictionary:
	var count := points.size()
	if count < 2:
		return {}
	var first := _arm_side(i, points[0], 1)
	var second := _arm_side(j, points[count - 1], -1)
	var walk_i := not first.is_empty() and first[LANE.OUTER] > 0.0
	var walk_j := not second.is_empty() and second[LANE.OUTER] > 0.0
	if not walk_i and not walk_j and (first.is_empty() or second.is_empty()):
		return {}
	var inner := PackedFloat32Array()
	inner.resize(count)
	var outer := inner.duplicate()
	outer.fill(EDGE_M)
	var low := inner.duplicate()
	var ext := TownPavingLook.CLEAN
	if walk_i or walk_j:
		# The kerb is flush where a service road or a path joins.
		ext |= TownPavingLook.KERB
		low.fill(1.0 if mini(i["rank"], j["rank"]) <= SERVICE_RANK else 0.0)
	if walk_i and walk_j:
		var better := i if int(i["rank"]) >= int(j["rank"]) else j
		ext |= int(better["ext"]) & (TownPavingLook.WALK | (3 << TownPavingLook.SURFACE_SHIFT))
		var steps := PackedFloat32Array([0.0])
		for k in range(1, count):
			steps.append(steps[k - 1] + points[k - 1].distance_to(points[k]))
		var total := maxf(steps[count - 1], 1e-3)
		var paving: TownPaving = i["paving"]
		for k in count:
			var f := steps[k] / total
			inner[k] = lerpf(first[LANE.INNER], second[LANE.INNER], f)
			outer[k] = lerpf(first[LANE.OUTER], second[LANE.OUTER], f)
			if k == 0 or k == count - 1:
				continue
			var fits := minf(outer[k], _radius(points, k) * CORNER_SHARE)
			outer[k] = maxf(paving.corner_room(points[k], fits), EDGE_M)
			inner[k] = minf(inner[k], maxf(outer[k] - paving.rules.walk_min_m, 0.0))
	return {"inner": inner, "outer": outer, "low": low, "ext": ext}


## The lanes of arm `arm` on its left (`left` 1) or right (-1) side beside `p`, seen from the node;
## empty where that side has an earth verge.
static func _arm_side(arm: Dictionary, p: Vector2, left: int) -> PackedFloat32Array:
	if not arm.has("look"):
		return PackedFloat32Array()
	var look: TownPavingLook = arm["look"]
	var step: int = arm["step"]
	var out := (p - (arm["at"] as Vector2)).dot(arm["u"])
	var at := float(arm["along"]) + step * maxf(out, 0.05)
	# The arm's left is the run's right (+normal) when the arm leaves in the run's direction.
	var side := 1 if step * left > 0 else 0
	var i := look.interval_at(at, step)
	if look.is_raw(i, side):
		return PackedFloat32Array()
	return look.side_at(i, at, side)


## Radius of the bend at point `k` of a kerb return.
static func _radius(points: PackedVector2Array, k: int) -> float:
	var a := points[k] - points[k - 1]
	var b := points[k + 1] - points[k]
	var turn := absf(a.angle_to(b))
	return minf(a.length(), b.length()) / turn if turn > 1e-3 else INF


## The lane along a kerb return (RoadPatchMesh's verge band in a town): kerb and sidewalk.
static func append_band(
	out: RoadRibbons.MeshArrays, chain: Dictionary, code: float, lift: float, mpu: float
) -> void:
	var points: PackedVector2Array = chain["points"]
	var halves: PackedFloat32Array = chain["half"]
	var walk: Dictionary = chain["walk"]
	var inner: PackedFloat32Array = walk["inner"]
	var outer: PackedFloat32Array = walk["outer"]
	var low: PackedFloat32Array = walk["low"]
	var full := fmod(code, TownPavingLook.EXT_UNIT) + TownPavingLook.EXT_UNIT * int(walk["ext"])
	var base := out.points.size()
	var total := 0.0
	for k in points.size():
		var n_in := (points[k] - points[k - 1]).normalized() if k > 0 else Vector2.ZERO
		var t := RoadRibbons._tangent(points, k)
		var miter := 1.0
		if k > 0:
			total += points[k - 1].distance_to(points[k])
			if k < points.size() - 1:
				miter = 1.0 / maxf(t.dot(n_in), 1.0 / RoadRibbons.MITRE_MAX)
		var outward := Vector2(t.y, -t.x)
		for v in 2:
			var wide := outer[k] * v
			out.points.append((points[k] + outward * wide * miter) / mpu)
			out.uv.append(Vector2(total, halves[k] + wide))
			out.dirs.append(outward)
			out.custom0.append_array([outward.x, outward.y, inner[k], 1.0 + low[k]])
			out.custom1.append_array([halves[k], outer[k], full, 1.0])
			out.lift.append(lift)
		if k > 0:
			var a := base + 2 * (k - 1)
			quad(out.points, out.under, a, a + 1, a + 2, a + 3)


# --- roads of other cells ---


## Takes the parts under `roads` (metres, polygons) out of the sidewalks and markings: another mesh
## draws those roads, maybe before this one.
static func cut(out: RoadRibbons.MeshArrays, roads: Array[PackedVector2Array], mpu: float) -> void:
	if roads.is_empty():
		return
	# Lookup cell -> the roads near it: those that a triangle with a corner in the cell may touch.
	var near := {}
	var boxes: Array[Rect2] = []
	for n in roads.size():
		var box := _bounds(roads[n])
		boxes.append(box)
		box = box.grow(TRIANGLE_M)
		var first := Vector2i((box.position / CUT_CELL_M).floor())
		var last := Vector2i((box.end / CUT_CELL_M).floor())
		for x in range(first.x, last.x + 1):
			for y in range(first.y, last.y + 1):
				(near.get_or_add(Vector2i(x, y), []) as Array).append(n)
	out.base = _cut_list(out, out.base, roads, boxes, near, mpu)
	out.under = _cut_list(out, out.under, roads, boxes, near, mpu)


static func _bounds(points: PackedVector2Array) -> Rect2:
	var box := Rect2(points[0], Vector2.ZERO)
	for p in points:
		box = box.expand(p)
	return box


static func _cut_list(
	out: RoadRibbons.MeshArrays,
	indices: PackedInt32Array,
	roads: Array[PackedVector2Array],
	boxes: Array[Rect2],
	near: Dictionary,
	mpu: float
) -> PackedInt32Array:
	var kept := PackedInt32Array()
	var per_cell := mpu / CUT_CELL_M
	var from := 0
	for k in range(0, indices.size(), 3):
		var cell := Vector2i((out.points[indices[k]] * per_cell).floor())
		if not near.has(cell):
			continue
		var corners := indices.slice(k, k + 3)
		var shape := PackedVector2Array()
		for i in corners:
			shape.append(out.points[i] * mpu)
		var box := _bounds(shape)
		var pieces: Array[PackedVector2Array] = [shape]
		var touched := false
		for n: int in near[cell]:
			if not boxes[n].intersects(box):
				continue
			if Geometry2D.intersect_polygons(shape, roads[n]).is_empty():
				continue
			touched = true
			var left: Array[PackedVector2Array] = []
			for piece in pieces:
				for part in Geometry2D.clip_polygons(piece, roads[n]):
					# (a hole, clockwise: the road lies inside one triangle, nothing to keep of it)
					if not Geometry2D.is_polygon_clockwise(part):
						left.append(part)
			pieces = left
		if not touched:
			continue
		kept.append_array(indices.slice(from, k))
		from = k + 3
		for piece in pieces:
			_append_piece(out, kept, corners, shape, piece, mpu)
	if from == 0:
		return indices
	kept.append_array(indices.slice(from))
	return kept


## Appends the polygon `piece` of the triangle `shape` with the vertices `corners`; every number of
## its vertices is that of the triangle at the point.
static func _append_piece(
	out: RoadRibbons.MeshArrays,
	indices: PackedInt32Array,
	corners: PackedInt32Array,
	shape: PackedVector2Array,
	piece: PackedVector2Array,
	mpu: float
) -> void:
	var order := Geometry2D.triangulate_polygon(piece)
	var whole := (shape[1] - shape[0]).cross(shape[2] - shape[0])
	if order.is_empty() or absf(whole) < 1e-6:
		return
	var base := out.points.size()
	var raised := not out.raise.is_empty()
	if raised:
		out.pad_raise()
	for p in piece:
		var share := Vector3(0.0, (p - shape[0]).cross(shape[2] - shape[0]) / whole, 0.0)
		share.z = (shape[1] - shape[0]).cross(p - shape[0]) / whole
		share.x = 1.0 - share.y - share.z
		var uv := Vector2.ZERO
		var dir := Vector2.ZERO
		var first := Vector4.ZERO
		var second := Vector4.ZERO
		for n in 3:
			var i := corners[n]
			uv += out.uv[i] * share[n]
			dir += out.dirs[i] * share[n]
			for c in 4:
				first[c] += out.custom0[4 * i + c] * share[n]
				second[c] += out.custom1[4 * i + c] * share[n]
		# The code is a number of bits: exactly that of the triangle.
		second.z = out.custom1[4 * corners[0] + 2]
		out.points.append(p / mpu)
		out.uv.append(uv)
		out.dirs.append(dir)
		out.custom0.append_array([first.x, first.y, first.z, first.w])
		out.custom1.append_array([second.x, second.y, second.z, second.w])
		out.lift.append(out.lift[corners[0]])
		if raised:
			out.raise.append(RoadRibbons.RAISE_NONE)
	for k in range(0, order.size(), 3):
		RoadRibbons._triangle(
			out.points, indices, base + order[k], base + order[k + 1], base + order[k + 2]
		)
