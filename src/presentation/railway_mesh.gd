class_name RailwayMesh
extends RefCounted
## The triangles of the railways in a rectangle (TASK-219b) from the placed tracks of a
## RailwayPlanner: the track ribbon (bed, sleepers and rails are painted by rail.gdshader), the
## slopes of cuttings, the embankments, and tunnel portals. Per interval between two samples, owned
## by the rectangle of its midpoint. Pure, any thread.
##
## A cutting lies below the terrain, which is not carved: its bed and slopes carry their depth
## under the terrain (`below`) and the shader draws them where the view ray enters the ground, so
## the cut is seen through the surface it is cut into, with the near edge hiding what it would.
##
## Track arrays (rail.gdshader): UV = (metres along, metres across, right positive), CUSTOM0 =
## (right vector x, z, `below` in metres, distance of the two tracks from the centre line),
## CUSTOM1 = (left and right edge of the cutting at the terrain in metres across, NO_CUT without
## one, half bed width, code), COLOR = the earth colour of a slope, alpha = 0.5 + the ground's
## rise along the track. code = RailStyle.Kind + 8 * part (Part).

enum Part { BED = 0, SLOPE = 1, DARK = 2, WALL = 3 }

## The ribbon lies this far over its embankment top, under the road ribbons (RoadRibbons.lift_m).
const LIFT_M := 0.03
## Smaller steps between the bed's edge and the terrain get no slope.
const STEP_MIN_M := 0.1
const NO_CUT := 1.0e4
## The floors of two tracks in one cutting overlap by twice this, so no seam shows between them.
const SHARED_LAP_M := 0.2
## UV of a bank vertex without a foot to fade.
const FULL := Vector2(100.0, 100.0)
## Share of the land's hue in the colour of slopes.
const EARTH_TINT := 0.7
## Portal: opening height over the track, wall beside and over it, its depth.
const PORTAL_CLEAR_M := 5.5
const PORTAL_WALL_M := 1.2
const PORTAL_DEPTH_M := 1.5
## Longest and shortest slope of a real track's earthworks, shares of the slope on level ground: on
## a hillside the foot would jump from section to section.
const REACH_MOST := 2.0
const REACH_LEAST := 0.5


## The arrays while they grow.
class Out:
	extends RefCounted
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var custom0 := PackedFloat32Array()
	var custom1 := PackedFloat32Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	var bank := [PackedVector3Array(), PackedVector3Array(), PackedVector2Array()]
	var concrete := [PackedVector3Array(), PackedVector3Array()]
	var mpu := 1.0
	## Slope corners whose colour is looked up at the end.
	var tinted := PackedInt32Array()


## The cross sections of a track at the samples a rectangle needs, two entries a section (left,
## right) from slot[sample]: the bed's edge, the ground there, the slope's foot (or a cutting's
## top) as (x, height, z) metres and how far across it lies.
class Sections:
	extends RefCounted
	var slot := PackedInt32Array()
	var edge := PackedVector2Array()
	var ground := PackedFloat32Array()
	var toe := PackedVector3Array()
	var reach := PackedFloat32Array()
	## Height of the bed over the ground at the edge (negative: in a cutting).
	var over := PackedFloat32Array()
	## Whether another bed adjoins there: no slope, no edge of the cutting.
	var beside := PackedByteArray()
	## Whether the earth goes on to the next track there: `toe` is the middle between the beds.
	var shared := PackedByteArray()
	## Depth of `toe` under the terrain (0 but on a shared side in a cutting).
	var sunk := PackedFloat32Array()


static func build(
	planner: RailwayPlanner, rect: Rect2, ground: Callable, mpu: float, colour: Callable
) -> Dictionary:
	var out := Out.new()
	out.mpu = mpu
	# Least important first: a turnout's branch lies under the main track.
	for t in range(planner.tracks.size() - 1, -1, -1):
		var track := planner.tracks[t]
		if track.box.grow(1.0).intersects(rect, true):
			_append_track(out, planner, track, rect, ground)
	var bank_colours := PackedColorArray()
	var seen := {}  # a corner is shared by several triangles
	for v: Vector3 in out.bank[0]:
		if not seen.has(v):
			seen[v] = _earth(colour, v)
		bank_colours.append(seen[v])
	for k in out.tinted:
		var v := out.vertices[k]
		var earth := _earth(colour, v)
		earth.a = out.colours[k].a
		out.colours[k] = earth
	return {
		"track":
		{
			"vertices": out.vertices,
			"normals": out.normals,
			"uv": out.uv,
			"custom0": out.custom0,
			"custom1": out.custom1,
			"colours": out.colours,
			"indices": out.indices,
		},
		"concrete": out.concrete,
		"bank": [out.bank[0], out.bank[1], out.bank[2], bank_colours],
	}


## The plans of neighbouring rectangles as one.
static func joined(plans: Array) -> Dictionary:
	var result: Dictionary = plans[0]
	for n in range(1, plans.size()):
		var more: Dictionary = plans[n]
		var track: Dictionary = result["track"]
		var base := (track["vertices"] as PackedVector3Array).size()
		for key: String in more["track"]:
			if key != "indices":
				track[key].append_array(more["track"][key])
		var indices: PackedInt32Array = more["track"]["indices"]
		for k in indices.size():
			indices[k] += base
		track["indices"].append_array(indices)
		for key: String in ["concrete", "bank"]:
			for k in (result[key] as Array).size():
				result[key][k].append_array(more[key][k])
	return result


## The earth colour at `v` (world units): the embankment grass taken most of the way to the hue of
## the land around (a railway runs through crops and dry meadows, not only green ones).
static func _earth(colour: Callable, v: Vector3) -> Color:
	var land: Color = colour.call(v.x, v.z) if colour.is_valid() else Color(0, 0, 0, 0)
	return RoadStructures.bank_colour(land, EARTH_TINT)


static func _append_track(
	out: Out, planner: RailwayPlanner, track: RailwayPlanner.Track, rect: Rect2, ground: Callable
) -> void:
	var n := track.points.size()
	# The intervals drawn here (by their last sample), and per interval whether it is on a deck.
	var drawn := PackedInt32Array()
	var decked := PackedByteArray()
	var need := PackedInt32Array()
	for b in track.blocks.size():
		if not track.blocks[b].grow(1.0).intersects(rect, true):
			continue
		var first := b * RailwayPlanner.TRACK_BLOCK + 1
		for k in range(first, mini(first + RailwayPlanner.TRACK_BLOCK, n)):
			if not rect.has_point((track.points[k - 1] + track.points[k]) * 0.5):
				continue
			var s := (track.along[k - 1] + track.along[k]) * 0.5
			if track.inside(track.gaps, s):
				continue
			drawn.append(k)
			decked.append(int(track.inside(track.decks, s)))
			if need.is_empty() or need[-1] != k - 1:
				need.append(k - 1)
			need.append(k)
	for span in track.tunnels:
		for last: bool in [false, true]:
			_portal(out, planner, track, rect, span, last)
	if need.is_empty():
		return
	var sections := _sections(track, need, planner.styles.slope, ground)
	# Cutting slopes under the beds, so a bed is never covered by a neighbour's slope.
	for i in drawn.size():
		var k := drawn[i]
		if decked[i] == 0:
			_cut(out, track, sections, k)
			_bank(out, track, sections, k)
			if k > 1 and _on_deck(track, k - 1):
				_wings(out, track, sections, k - 1, -1.0)
			if k + 1 < n and _on_deck(track, k + 1):
				_wings(out, track, sections, k, 1.0)
	_beds(out, track, sections, drawn, decked)


## Whether the interval ending at sample `k` lies on a deck.
static func _on_deck(track: RailwayPlanner.Track, k: int) -> bool:
	return track.inside(track.decks, (track.along[k - 1] + track.along[k]) * 0.5)


## The cross sections of `track` at the samples `need` (ascending) on the planner's own ground,
## without the height of the slopes' feet.
static func sections_of(
	planner: RailwayPlanner, track: RailwayPlanner.Track, need: PackedInt32Array
) -> Sections:
	return _sections(track, need, planner.styles.slope, planner._ground, false)


## The cross sections of the samples `need`. The slope's foot is the crossing of the slope line
## with the terrain (between the edge and a first guess), its height the terrain's there: no gap. A
## building beside the line makes it steeper (`Track.room`).
static func _sections(
	track: RailwayPlanner.Track,
	need: PackedInt32Array,
	slope: float,
	ground: Callable,
	with_feet := true
) -> Sections:
	var made := Sections.new()
	made.slot.resize(track.points.size())
	for n in need.size():
		var k := need[n]
		made.slot[k] = 2 * n
		var out_by := track.normals[k] * track.half[k]
		made.edge.append(track.points[k] - out_by)
		made.edge.append(track.points[k] + out_by)
	made.ground = ground.call(made.edge)
	# Only the sides with an embankment or a cutting ask for more ground.
	var sides := PackedInt32Array()
	var guesses := PackedVector2Array()
	made.reach.resize(made.edge.size())
	made.toe.resize(made.edge.size())
	for i in made.edge.size():
		var k := need[i >> 1]
		var over := track.height[k] - made.ground[i]
		made.over.append(over)
		made.beside.append((track.beside[k] >> (i & 1)) & 1)
		made.reach[i] = track.half[k]
		made.toe[i] = Vector3(made.edge[i].x, made.ground[i], made.edge[i].y)
		made.sunk.append(0.0)
		made.shared.append(int(made.beside[i] == 0 and track.meets(k, i & 1)))
		if made.shared[i] == 1:
			var meet := track.meet[2 * k + (i & 1)]
			var at := made.edge[i] + _outwards(track, k, i) * (meet.x + SHARED_LAP_M)
			made.reach[i] += meet.x + SHARED_LAP_M
			made.toe[i] = Vector3(at.x, meet.y, at.y)
			made.sunk[i] = maxf(meet.z - meet.y, 0.0)
			continue
		if absf(over) > STEP_MIN_M and made.beside[i] == 0:
			sides.append(i)
			guesses.append(made.edge[i] + _outwards(track, k, i) * absf(over) * slope)
	if sides.is_empty():
		return made
	var guessed: PackedFloat32Array = ground.call(guesses)
	var feet := PackedVector2Array()
	for j in sides.size():
		var i := sides[j]
		var over := made.over[i]
		var far := absf(over) * slope
		# How much farther the slope runs because the ground falls away (rises: shorter).
		var rest := (made.ground[i] - guessed[j]) * signf(over)
		var reach := clampf(far * far / maxf(far - rest * slope, far * 0.25), 0.0, far * 4.0)
		if track.line.exact:
			reach = clampf(reach, far * REACH_LEAST, far * REACH_MOST)
		reach = minf(reach, track.room_at(need[i >> 1], i & 1))
		made.reach[i] += reach
		feet.append(made.edge[i] + _outwards(track, need[i >> 1], i) * reach)
	if not with_feet:
		return made
	var foot_ground: PackedFloat32Array = ground.call(feet)
	for j in sides.size():
		made.toe[sides[j]] = Vector3(feet[j].x, foot_ground[j], feet[j].y)
	return made


static func _outwards(track: RailwayPlanner.Track, k: int, i: int) -> Vector2:
	return track.normals[k] if i & 1 == 1 else -track.normals[k]


## The beds of the drawn intervals: two vertices a section, shared by the intervals on its sides
## unless the class changes there or a deck begins.
static func _beds(
	out: Out,
	track: RailwayPlanner.Track,
	sections: Sections,
	drawn: PackedInt32Array,
	decked: PackedByteArray
) -> void:
	var before := -1
	var before_code := -1
	for i in drawn.size():
		var k := drawn[i]
		var goes_on := i > 0 and drawn[i - 1] == k - 1 and decked[i - 1] == decked[i]
		var code := maxi(track.kinds[k - 1], track.kinds[k]) + 8 * Part.BED
		if not goes_on or code != before_code:
			before = _bed_section(out, track, sections, k - 1, code, decked[i] == 1)
		var here := _bed_section(out, track, sections, k, code, decked[i] == 1)
		# Clockwise seen from above.
		out.indices.append_array([before, here, before + 1, before + 1, here, here + 1])
		before = here
		before_code = code


static func _bed_section(
	out: Out, track: RailwayPlanner.Track, sections: Sections, k: int, code: int, on_deck: bool
) -> int:
	var first := out.vertices.size()
	var i := sections.slot[k]
	var y := track.height[k] + LIFT_M
	var left := -sections.reach[i] if _has_slope(sections, i) else -NO_CUT
	var right := sections.reach[i + 1] if _has_slope(sections, i + 1) else NO_CUT
	if on_deck:
		left = -NO_CUT
		right = NO_CUT
	for side in 2:
		var below := 0.0 if on_deck else maxf(-sections.over[i + side], 0.0)
		_vertex(
			out,
			track,
			k,
			sections.edge[i + side],
			y,
			track.half[k] * (2 * side - 1),
			Vector4(below, left, right, code)
		)
		out.normals.append(Vector3.UP)
	return first


## Whether a cutting's slope rises from side `i` of a section.
static func _has_slope(sections: Sections, i: int) -> bool:
	return sections.over[i] < -STEP_MIN_M and sections.beside[i] == 0 and sections.shared[i] == 0


static func _has_bank(sections: Sections, i: int) -> bool:
	return sections.over[i] > STEP_MIN_M and sections.beside[i] == 0


## Whether side `i` of a section is a cutting whose floor goes on to the next track.
static func _has_floor(sections: Sections, i: int) -> bool:
	return sections.over[i] < -STEP_MIN_M and sections.shared[i] == 1


## The slope of a cutting on each side: from the bed's edge up to the terrain.
static func _cut(out: Out, track: RailwayPlanner.Track, sections: Sections, k: int) -> void:
	for side in 2:
		var a := sections.slot[k - 1] + side
		var b := sections.slot[k] + side
		if not (_has_slope(sections, a) or _has_slope(sections, b)):
			if not (_has_floor(sections, a) or _has_floor(sections, b)):
				continue
		var sign := 2.0 * side - 1.0
		var start := out.vertices.size()
		for j: int in [k - 1, k]:
			var i := sections.slot[j]
			var left := -sections.reach[i] if _has_slope(sections, i) else -NO_CUT
			var right := sections.reach[i + 1] if _has_slope(sections, i + 1) else NO_CUT
			var code := 8 * Part.SLOPE + track.kinds[j]
			var below := maxf(-sections.over[i + side], 0.0)
			var foot := sections.edge[i + side]
			var half := track.half[j]
			_vertex(
				out, track, j, foot, track.height[j], half * sign, Vector4(below, left, right, code)
			)
			# A side that is no cutting here ends the slope at the bed's edge; beside another bed
			# it stays down there, or its end would stand between the two like a wall.
			var cut := _has_slope(sections, i + side) or _has_floor(sections, i + side)
			var down := sections.beside[i + side] == 1
			var toe := sections.toe[i + side]
			_vertex(
				out,
				track,
				j,
				Vector2(toe.x, toe.z) if cut else foot,
				toe.y if cut else track.height[j] + (0.0 if down else below),
				(sections.reach[i + side] if cut else half) * sign,
				Vector4(
					sections.sunk[i + side] if cut else (below if down else 0.0), left, right, code
				)
			)
		for i in 4:
			out.tinted.append(start + i)
		var inwards := -track.normals[k] * sign
		var up := Vector3(inwards.x, 1.5, inwards.y).normalized()
		if sections.shared[a] == 1 or sections.shared[b] == 1:
			var v := out.vertices
			up = _lie_of(v[start], v[start + 3], v[start + 1], v[start + 2], up)
		_faces(out, start, up)


## The embankment: its top under the ribbon and the slopes down to the terrain.
static func _bank(out: Out, track: RailwayPlanner.Track, sections: Sections, k: int) -> void:
	var used := false
	for side in 2:
		var a := sections.slot[k - 1] + side
		var b := sections.slot[k] + side
		if sections.over[a] <= STEP_MIN_M and sections.over[b] <= STEP_MIN_M:
			continue
		used = true
		if not _has_bank(sections, a) and not _has_bank(sections, b):
			continue
		var top_a := _bank_top(track, sections, k - 1, side)
		var top_b := _bank_top(track, sections, k, side)
		var toe_a := sections.toe[a] if _has_bank(sections, a) else top_a
		var toe_b := sections.toe[b] if _has_bank(sections, b) else top_b
		var outwards := track.normals[k] * (2.0 * side - 1.0)
		var up := Vector3(outwards.x, 1.5, outwards.y).normalized()
		if sections.shared[a] == 1 or sections.shared[b] == 1:
			up = _lie_of(top_a, toe_b, toe_a, top_b, up)
		var long_a := top_a.distance_to(toe_a)
		var long_b := top_b.distance_to(toe_b)
		_earth_quad(
			out,
			[top_a / out.mpu, top_b / out.mpu, toe_b / out.mpu, toe_a / out.mpu],
			up,
			[
				# No foot to fade where the earth goes on to the next track.
				FULL if sections.shared[a] == 1 else Vector2(long_a, long_a),
				FULL if sections.shared[b] == 1 else Vector2(long_b, long_b),
				FULL if sections.shared[b] == 1 else Vector2(0.0, long_b),
				FULL if sections.shared[a] == 1 else Vector2(0.0, long_a),
			]
		)
	if used:
		var corners := [
			_bank_top(track, sections, k - 1, 0) / out.mpu,
			_bank_top(track, sections, k - 1, 1) / out.mpu,
			_bank_top(track, sections, k, 1) / out.mpu,
			_bank_top(track, sections, k, 0) / out.mpu,
		]
		_earth_quad(out, corners, Vector3.UP)


## One quad of earth facing `outward`, wound and lit as RoadStructures.append_earth does, with the
## UV rail_bank.gdshader reads: per corner metres up the slope from its foot and the slope's length;
## FULL without a foot to fade.
static func _earth_quad(out: Out, corners: Array, outward: Vector3, feet: Array = []) -> void:
	var a: Vector3 = corners[0]
	var b: Vector3 = corners[1]
	var c: Vector3 = corners[2]
	var d: Vector3 = corners[3]
	var normal := (b - a).cross(d - a).normalized()
	if normal == Vector3.ZERO:
		normal = outward
	if normal.dot(outward) < 0.0:
		normal = -normal
	var first := (b - a).cross(c - a).dot(normal) > 0.0
	var second := (c - a).cross(d - a).dot(normal) > 0.0
	out.bank[0].append_array(
		PackedVector3Array(
			[a, c if first else b, b if first else c, a, d if second else c, c if second else d]
		)
	)
	out.bank[1].append_array(PackedVector3Array([normal, normal, normal, normal, normal, normal]))
	var at := PackedVector2Array([FULL, FULL, FULL, FULL])
	if not feet.is_empty():
		at = PackedVector2Array(feet)
	(
		out
		. bank[2]
		. append_array(
			PackedVector2Array(
				[
					at[0],
					at[2 if first else 1],
					at[1 if first else 2],
					at[0],
					at[3 if second else 2],
					at[2 if second else 3],
				]
			)
		)
	)


## Concrete wing walls where an embankment stops at a deck: they close its open end, from the top
## edge down to the foot on both sides. `k`: the sample the deck starts at, `towards`: 1 when it
## lies ahead, -1 behind.
static func _wings(
	out: Out, track: RailwayPlanner.Track, sections: Sections, k: int, towards: float
) -> void:
	var facing := Vector3(track.normals[k].y, 0.0, -track.normals[k].x) * towards
	for side in 2:
		var i := sections.slot[k] + side
		if not _has_bank(sections, i):
			continue
		var top := _bank_top(track, sections, k, side)
		var toe := sections.toe[i]
		var base := Vector3(top.x, minf(sections.ground[i], toe.y) - 0.3, top.z)
		RoadStructures.append_concrete(
			out.concrete, [top / out.mpu, base / out.mpu, toe / out.mpu, top / out.mpu], facing
		)


## The edge of an embankment's top at sample `k`: the bed's edge, where the bed lies in a cutting
## the ground over it (the ribbon there is drawn on the ground too).
static func _bank_top(
	track: RailwayPlanner.Track, sections: Sections, k: int, side: int
) -> Vector3:
	var i := sections.slot[k] + side
	return Vector3(
		sections.edge[i].x, maxf(track.height[k], sections.ground[i]), sections.edge[i].y
	)


## The portal at one end of tunnel `span`: a concrete wall around a dark opening and an earth
## mound behind it down to the terrain, with concrete wing walls beside the opening.
static func _portal(
	out: Out,
	planner: RailwayPlanner,
	track: RailwayPlanner.Track,
	rect: Rect2,
	span: Vector2,
	last: bool
) -> void:
	var s := span.y if last else span.x
	var k := clampi(track.along.bsearch(s - 0.02), 0, track.points.size() - 1)
	var p := track.points[k]
	var ends := k == 0 or k == track.points.size() - 1
	if ends or not rect.has_point(p) or not _has_rails(planner, track.kinds[k]):
		return
	var nrm := track.normals[k]
	var into := Vector2(nrm.y, -nrm.x) * (-1.0 if last else 1.0)
	var facing := Vector3(-into.x, 0.0, -into.y)
	var low := minf(track.height[k], track.ground[k]) - 0.5
	var top := track.height[k] + PORTAL_CLEAR_M
	var inner := track.half[k]
	var outer := inner + PORTAL_WALL_M
	var at := func(across: float, y: float, depth: float) -> Vector3:
		var q := p + nrm * across + into * depth
		return Vector3(q.x, y, q.y) / out.mpu
	var over := top + PORTAL_WALL_M
	var walls := [
		[-outer, -inner, low, over], [inner, outer, low, over], [-inner, inner, top, over]
	]
	# In a cutting the front lies under the terrain, which is not carved: the track's shader shows it.
	var sunk := track.ground[k] - track.height[k]
	var open := NO_CUT if sunk <= STEP_MIN_M else inner + planner.styles.slope * sunk
	var front := func(w: Array, depth: float, part: Part) -> void:
		var start := out.vertices.size()
		for y: float in [w[2], w[3]]:
			for across: float in [w[0], w[1]]:
				var q := p + nrm * across + into * depth
				var below := maxf(track.ground[k] - y, 0.0) if sunk > STEP_MIN_M else 0.0
				var info := Vector4(below, -open, open, track.kinds[k] + 8 * part)
				_vertex(out, track, k, q, y, across, info)
		_faces(out, start, facing)
	for w: Array in walls:
		if sunk > STEP_MIN_M:
			front.call([w[0], w[1], maxf(w[2], track.height[k]), w[3]], 0.0, Part.WALL)
		RoadStructures.append_concrete(
			out.concrete,
			[
				at.call(w[0], w[2], 0.0),
				at.call(w[1], w[2], 0.0),
				at.call(w[1], w[3], 0.0),
				at.call(w[0], w[3], 0.0)
			],
			facing
		)
	var side := Vector3(nrm.x, 0.0, nrm.y)
	RoadStructures.append_concrete(
		out.concrete,
		[
			at.call(-outer, over, 0.0),
			at.call(outer, over, 0.0),
			at.call(outer, over, PORTAL_DEPTH_M),
			at.call(-outer, over, PORTAL_DEPTH_M)
		],
		Vector3.UP
	)
	for sign: float in [-1.0, 1.0]:
		RoadStructures.append_concrete(
			out.concrete,
			[
				at.call(outer * sign, low, 0.0),
				at.call(outer * sign, over, 0.0),
				at.call(outer * sign, over, PORTAL_DEPTH_M),
				at.call(outer * sign, low, PORTAL_DEPTH_M)
			],
			side * sign
		)
	# The dark inside, a little behind the wall's face.
	front.call([-inner, inner, track.height[k] if sunk > STEP_MIN_M else low, top], 0.4, Part.DARK)
	# The mound: a pyramid from the wall's top back down to the ground.
	var rise := over - track.ground[k]
	if rise < 0.5:
		return
	var foot := track.ground[k] - 0.3
	var far := planner.styles.slope * rise
	var tl: Vector3 = at.call(-outer, over, PORTAL_DEPTH_M)
	var tr: Vector3 = at.call(outer, over, PORTAL_DEPTH_M)
	var bl: Vector3 = at.call(-outer - far, foot, PORTAL_DEPTH_M)
	var br: Vector3 = at.call(outer + far, foot, PORTAL_DEPTH_M)
	var back_l: Vector3 = at.call(-outer, foot, PORTAL_DEPTH_M + far)
	var back_r: Vector3 = at.call(outer, foot, PORTAL_DEPTH_M + far)
	var back := (Vector3(into.x, 1.5, into.y)).normalized()
	_earth_quad(out, [tl, tr, back_r, back_l], back)
	_earth_quad(out, [tl, back_l, bl, bl], (Vector3.UP * 1.5 - side - facing).normalized())
	_earth_quad(out, [tr, back_r, br, br], (Vector3.UP * 1.5 + side - facing).normalized())
	RoadStructures.append_concrete(
		out.concrete, [tl, bl, at.call(-outer, foot, PORTAL_DEPTH_M), tl], facing
	)
	RoadStructures.append_concrete(
		out.concrete, [tr, br, at.call(outer, foot, PORTAL_DEPTH_M), tr], facing
	)


static func _has_rails(planner: RailwayPlanner, kind: int) -> bool:
	return planner.styles.class_style(kind).surface != RailClassStyle.Surface.GRASS


## One track vertex at `p`, height `y` (metres); `info` = (below, left cut, right cut, code). Its
## normal is appended by the caller.
static func _vertex(
	out: Out,
	track: RailwayPlanner.Track,
	k: int,
	p: Vector2,
	y: float,
	across: float,
	info: Vector4
) -> void:
	out.vertices.append(Vector3(p.x, y, p.y) / out.mpu)
	out.uv.append(Vector2(track.along[k], across))
	var nrm := track.normals[k]
	out.custom0.append(nrm.x)
	out.custom0.append(nrm.y)
	out.custom0.append(info.x)
	out.custom0.append(track.offset[k])
	out.custom1.append(info.y)
	out.custom1.append(info.z)
	out.custom1.append(track.half[k])
	out.custom1.append(info.w)
	# The ground's rise along the track, for the shader's way out of a cutting.
	var a := maxi(k - 1, 0)
	var b := mini(k + 1, track.along.size() - 1)
	var rise := (track.ground[b] - track.ground[a]) / maxf(track.along[b] - track.along[a], 0.01)
	out.colours.append(Color(1.0, 1.0, 1.0, clampf(0.5 + rise, 0.0, 1.0)))


## The normal of the quad with the diagonals a-b and c-d, upwards; `fallback` for one without area.
static func _lie_of(a: Vector3, b: Vector3, c: Vector3, d: Vector3, fallback: Vector3) -> Vector3:
	var n := (b - a).cross(d - c)
	if n.length_squared() < 1e-20:
		return fallback
	return (n if n.y > 0.0 else -n).normalized()


## Two triangles over the last four vertices (a0, a1, b0, b1) from `start`, facing `up`.
static func _faces(out: Out, start: int, up: Vector3) -> void:
	var v := out.vertices
	var n := (v[start + 1] - v[start]).cross(v[start + 2] - v[start])
	if n.length_squared() < 1e-20:
		n = (v[start + 3] - v[start + 1]).cross(v[start + 2] - v[start + 1])
	# Front faces are clockwise seen from outside.
	var order := [0, 2, 1, 1, 2, 3] if n.dot(up) > 0.0 else [0, 1, 2, 1, 3, 2]
	for i: int in order:
		out.indices.append(start + i)
	for _i in 4:
		out.normals.append(up)
