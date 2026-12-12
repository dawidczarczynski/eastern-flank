class_name BuildingExtras
extends RefCounted
## The small features of the building masses (TASK-194b, ADR 0043): house chimneys, the ridge cap,
## and the round masses (silos, tanks, towers, stacks, water towers) of points and footprints.
## Called by BuildingMass; pure and static like it (safe on a worker thread). Sizes are model
## parameters (metres), not balance data.

const MIN_AREA_M2 := BuildingMass.MIN_AREA_M2
const SALT_CHIMNEYS := 4
const SALT_CHIMNEY_A := 5
const SALT_CHIMNEY_B := 6
const SALT_CHIMNEY_H := 7  # and 8 for the second chimney
const SALT_HEIGHT := 10
const SALT_TOP := 11
## Chimneys: box side, height above the roof at the ridge, share of houses with none / one (the
## rest two), distance from the ridge ends they keep.
const CHIMNEY_SIDE_M := 0.5
const CHIMNEY_MIN_H_M := 1.0
const CHIMNEY_MAX_H_M := 1.5
const CHIMNEY_NONE := 0.35
const CHIMNEY_ONE := 0.80
const CHIMNEY_END_MARGIN_M := 0.3
## Ridge cap strip: width and height.
const CAP_WIDTH_M := 0.24
const CAP_HEIGHT_M := 0.08
const CAP_MIN_RIDGE_M := 0.3
## Round masses (silos, tanks, towers, stacks, water towers): default sizes in metres.
const SILO_RADIUS_M := 4.0
const SILO_MIN_H_M := 12.0
const SILO_MAX_H_M := 25.0
const TOWER_RADIUS_M := 2.0
const TOWER_HEIGHT_M := 30.0
const TOWER_TOP_SHARE := 0.75
const STACK_RADIUS_M := 1.5
const STACK_TOP_RADIUS_M := 1.0
const STACK_HEIGHT_M := 40.0
const WATER_TOWER_HEIGHT_M := 25.0
const WATER_TANK_SCALE := 2.0
const WATER_TANK_HEIGHT_M := 6.0
## A tank flares out of the shaft over this height (part of WATER_TANK_HEIGHT_M).
const WATER_TANK_FLARE_M := 1.5
const MIN_ROUND_RADIUS_M := 0.8
const MAX_ROUND_RADIUS_M := 20.0
const SILO_SEGMENTS := 12
const TOWER_SEGMENTS := 8
const SILO_KINDS: Array[String] = ["silo", "storage_tank", "slurry_tank", "digester"]
## Classes whose houses get chimneys.
const CHIMNEY_CLASSES: Array[String] = ["house", "cottage"]

static var _kinds := PackedStringArray()
static var _kinds_ready := false
static var _kinds_mutex := Mutex.new()


## The round mass kind of type id `type_id` ("silo", "tower", "chimney", "water_tower"), or ""
## for a type built from its footprint (a silo or tank is a silo, whatever its footprint).
static func round_kind(type_id: int) -> String:
	_ensure_kinds()
	return _kinds[type_id] if type_id >= 0 and type_id < _kinds.size() else ""


## Round kind of every type id, built once (thread-safe like BuildingDefaults' index).
static func _ensure_kinds() -> void:
	if _kinds_ready:
		return
	_kinds_mutex.lock()
	if not _kinds_ready:
		var table := BuildingTags.shipped().types
		var kinds := PackedStringArray()
		for id in table.size():
			var name := BuildingTags.name_in(table, id)
			if name in SILO_KINDS:
				name = "silo"
			elif name != "tower" and name != "chimney" and name != "water_tower":
				name = ""
			kinds.append(name)
		_kinds = kinds
		_kinds_ready = true
	_kinds_mutex.unlock()


## The round mass of a silo / tank / tower / stack / water tower: at the point of a point
## structure, else over the footprint (radius from its area).
static func build_round(
	geometry: BuildingGeometry, index: int, kind: String, lod: int, skirt_m: float
) -> Dictionary:
	var id := geometry.ids[index]
	var tags := BuildingTags.shipped()
	var type_id := int(geometry.types[index])
	var centre := Vector2.ZERO
	var radius := -1.0
	if geometry.is_point(index):
		centre = geometry.anchor(index)
	else:
		var outer := BuildingFootprint.clean(geometry.outer_ring(index))
		var area := BuildingFootprint.area(outer)
		if outer.size() < 3 or area < MIN_AREA_M2:
			return BuildingMass._empty()
		var rect := BuildingFootprint.min_rect(outer)
		if rect == null:
			return BuildingMass._empty()
		centre = rect.centre
		radius = clampf(sqrt(area / PI), MIN_ROUND_RADIUS_M, MAX_ROUND_RADIUS_M)
	var height_m := geometry.heights_dm[index] / 10.0
	var walls := BuildingMass.Surface.new(true)
	var roof := BuildingMass.Surface.new(false)
	var y0 := -skirt_m
	var top_name := "flat"
	var wall_height := 0.0
	var ridge := 0.0
	var radius_m := 0.0
	if kind == "silo":
		radius_m = radius if radius > 0.0 else SILO_RADIUS_M
		wall_height = (
			height_m
			if height_m > 0.0
			else lerpf(SILO_MIN_H_M, SILO_MAX_H_M, BuildingMass.hash01(id, SALT_HEIGHT))
		)
		var segs := SILO_SEGMENTS if lod == 0 else SILO_SEGMENTS / 2
		walls.frustum(centre, radius_m, radius_m, y0, wall_height, segs, 0, 1)
		var named := BuildingTags.name_in(tags.roof_shapes, int(geometry.roof_shapes[index]))
		if named != "dome" and named != "cone":
			named = "dome" if BuildingMass.hash01(id, SALT_TOP) < 0.5 else "cone"
		top_name = named
		ridge = wall_height + _round_top(roof, centre, radius_m, wall_height, segs, named == "dome")
	else:
		var r0 := TOWER_RADIUS_M
		var r1 := TOWER_RADIUS_M * TOWER_TOP_SHARE
		wall_height = WATER_TOWER_HEIGHT_M if kind == "water_tower" else TOWER_HEIGHT_M
		if kind == "chimney":
			r0 = STACK_RADIUS_M
			r1 = STACK_TOP_RADIUS_M
			wall_height = STACK_HEIGHT_M
		if radius > 0.0:
			r1 = r1 * radius / r0
			r0 = radius
		radius_m = r0
		if height_m > 0.0:
			wall_height = height_m
		var segs := TOWER_SEGMENTS if lod == 0 else TOWER_SEGMENTS / 2
		walls.frustum(centre, r0, r1, y0, wall_height, segs, 0, 1)
		ridge = wall_height
		if kind == "water_tower":
			var tank := r0 * WATER_TANK_SCALE
			var flare_top := wall_height + WATER_TANK_FLARE_M
			var tank_top := wall_height + WATER_TANK_HEIGHT_M
			walls.frustum(centre, r1, tank, wall_height, flare_top, segs, segs, 1)
			walls.frustum(centre, tank, tank, flare_top, tank_top, segs, 2 * segs, 1)
			ridge = tank_top + _round_top(roof, centre, tank, tank_top, segs, false)
			top_name = "cone"
		else:
			roof.roof_piece(_ring_points(centre, r1, wall_height, segs))
	var plan := {
		"type": type_id,
		"class": kind,
		"roof": tags.roof_shape_id(top_name),
		"roof_name": top_name,
		"pitch_deg": 0.0,
		"wall_height": wall_height,
		"ridge_height": ridge,
		"rectangles": [] as Array[Dictionary],
		"polygon": false,
		"round": true,
		"radius": radius_m,
		"centre": centre,
		"floors": 1,
		"chimneys": [] as Array[Dictionary],
	}
	return {
		"walls": walls.to_dict(),
		"roof": roof.to_dict(),
		"details": BuildingMass.Surface.new(false).to_dict(),
		"bounds": BuildingMass._bounds(walls, roof),
		"tris": walls.tris() + roof.tris(),
		"plan": plan,
	}


## The points of a ring of `segs` vertices around `c` at height `y`.
static func _ring_points(c: Vector2, r: float, y: float, segs: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for k in segs:
		var t := -TAU * k / segs
		out.append(Vector3(c.x + r * cos(t), y, c.y + r * sin(t)))
	return out


## A dome (one ring at 80 % radius, then the apex) or a cone over a round wall ending at `y`;
## returns its height.
static func _round_top(
	roof: BuildingMass.Surface, c: Vector2, r: float, y: float, segs: int, dome: bool
) -> float:
	var base := _ring_points(c, r, y, segs)
	if dome:
		var h := 0.5 * r
		var mid := _ring_points(c, 0.8 * r, y + 0.6 * h, segs)
		var apex := Vector3(c.x, y + h, c.y)
		for k in segs:
			var k2 := (k + 1) % segs
			roof.roof_piece(PackedVector3Array([base[k], base[k2], mid[k2], mid[k]]))
			roof.roof_piece(PackedVector3Array([mid[k], mid[k2], apex]))
		return h
	var cone_h := 0.9 * r
	var tip := Vector3(c.x, y + cone_h, c.y)
	for k in segs:
		roof.roof_piece(PackedVector3Array([base[k], base[(k + 1) % segs], tip]))
	return cone_h


## Ridge cap of one roof box (TASK-194b; reshaped in TASK-195a after the playtest): a closed tent
## of ridge tiles along the ridge – two faces from the roof surface CAP_WIDTH_M / 2 either side of
## the ridge up to a crest CAP_HEIGHT_M above it, hugging both slopes, and a triangular end at each
## end of the ridge, flush with the roof's ends (6 triangles). Before, it was an open box standing
## on the slopes: its ends were holes and its sides stood clear of the roof.
static func ridge_cap(
	details: BuildingMass.Surface,
	box: BuildingFootprint.Box,
	shape: BuildingMass.Roof,
	eaves: float,
	rise: float,
	overhang: float
) -> void:
	var reach := (
		box.half.x + overhang if shape == BuildingMass.Roof.GABLED else box.half.x - box.half.y
	)
	if reach < CAP_MIN_RIDGE_M or rise <= 0.05 or box.half.y <= 0.0:
		return
	var u := box.axis
	var v := box.across()
	var c := box.centre
	var half := minf(CAP_WIDTH_M * 0.5, box.half.y)
	var top := eaves + rise
	var foot := top - half * rise / box.half.y
	var crest := top + CAP_HEIGHT_M
	var t := Vector3(u.x, 0.0, u.y)
	var ends: Array[Vector2] = [c - u * reach, c + u * reach]
	var feet: Array[Vector3] = []
	var crests: Array[Vector3] = []
	for p in ends:
		var l := p - v * half
		var r := p + v * half
		feet.append(Vector3(l.x, foot, l.y))
		feet.append(Vector3(r.x, foot, r.y))
		crests.append(Vector3(p.x, crest, p.y))
	for side in 2:
		# side 0: the -v slope (feet 0 and 2), side 1: the +v one (feet 1 and 3).
		var side_sign := -1.0 if side == 0 else 1.0
		var a := feet[side]
		var b := feet[side + 2]
		var n := Vector3(v.x * side_sign, 0.0, v.y * side_sign) * (crest - foot) + Vector3.UP * half
		details.quad(a, b, crests[1], crests[0], n.normalized(), t)
	for e in 2:
		var out := t * (-1.0 if e == 0 else 1.0)
		details.roof_piece(PackedVector3Array([feet[e * 2], feet[e * 2 + 1], crests[e]]), out)


## 0, 1 or 2 chimneys (by id hash) on the ridge of the main body: square, standing on the roof
## surface, CHIMNEY_MIN_H_M..CHIMNEY_MAX_H_M above the ridge, off the middle along it. Walls are
## added to `details` (masonry, no wall info). Returns each one as `centre`,
## `base_y` (the lowest roof height under it), `top_y`, `half`.
static func chimneys(
	details: BuildingMass.Surface,
	id: int,
	box: BuildingFootprint.Box,
	shape: BuildingMass.Roof,
	eaves: float,
	rise: float
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var share := BuildingMass.hash01(id, SALT_CHIMNEYS)
	var count := 0 if share < CHIMNEY_NONE else (1 if share < CHIMNEY_ONE else 2)
	var half := CHIMNEY_SIDE_M * 0.5
	var reach := box.half.x if shape == BuildingMass.Roof.GABLED else box.half.x - box.half.y
	var limit := reach - half - CHIMNEY_END_MARGIN_M
	if count == 0 or limit < 0.3 or rise <= 0.0 or box.half.y <= 0.0:
		return out
	var u := box.axis
	var v := box.across()
	var a := limit * (0.35 + 0.6 * BuildingMass.hash01(id, SALT_CHIMNEY_A))
	var b := limit * (0.35 + 0.6 * BuildingMass.hash01(id, SALT_CHIMNEY_B))
	var offsets: Array[float] = [a if BuildingMass.hash01(id, SALT_CHIMNEY_A + 16) < 0.5 else -a]
	# Two chimneys only where both fit apart (never on a very short ridge).
	if count == 2 and 0.35 * limit * 2.0 >= CHIMNEY_SIDE_M:
		offsets = [a, -b]
	var top := eaves + rise
	var base := top - half * rise / box.half.y
	for k in offsets.size():
		var y_top := (
			top
			+ lerpf(CHIMNEY_MIN_H_M, CHIMNEY_MAX_H_M, BuildingMass.hash01(id, SALT_CHIMNEY_H + k))
		)
		var corners: Array[Vector2] = []
		for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			corners.append(box.centre + u * (offsets[k] + q.x * half) + v * (q.y * half))
		var tops := PackedVector3Array()
		for q in corners:
			tops.append(Vector3(q.x, y_top, q.y))
		for side in 4:
			var p := corners[side]
			var r := corners[(side + 1) % 4]
			var dir := (r - p).normalized()
			details.quad(
				Vector3(p.x, base, p.y),
				Vector3(r.x, base, r.y),
				Vector3(r.x, y_top, r.y),
				Vector3(p.x, y_top, p.y),
				Vector3(dir.y, 0.0, -dir.x),
				Vector3(dir.x, 0.0, dir.y)
			)
		details.quad(tops[0], tops[1], tops[2], tops[3], Vector3.UP, Vector3(u.x, 0.0, u.y))
		var chimney := {
			"centre": box.centre + u * offsets[k],
			"base_y": base,
			"top_y": y_top,
			"half": half,
		}
		out.append(chimney)
	return out
