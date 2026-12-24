class_name RailwayEarthworks
extends RefCounted
## The ground the cuttings and embankments of the railways take (TASK-306), once per map from the
## solved tracks of a RailwayPlanner: the footprints that keep the plants off
## (FeatureRibbonPlanner.set_footprints, as RoadEarthworks does for the roads) and the room the
## buildings beside a line leave its slopes. A slope that would run under a building gets steeper
## and ends HOUSE_GAP_M before it, down to a wall at the bed's edge.
##
## Pure, any thread; metres unless said otherwise.

## Free ground between the foot of a slope and a building.
const HOUSE_GAP_M := 0.5
## Spacing of the points looked at along a building's outline.
const OUTLINE_STEP_M := 2.0
## Lower earth than this (metres, at the centre line) is left out: its slopes stay within the strip
## beside the bed that is clear anyway (RailStyles.clear_strip_m).
const LEAST_M := 0.5
## The plants keep this much more ground free than the slopes take: about half a texel of the
## vegetation masks (VegetationMasks.TEXEL_M), so that no texel over a slope is missed.
const PLANT_MARGIN_M := 2.0


## The footprints of all tracks of `planner` as a ribbon plan in world units (lines, half_widths,
## discs); fills `Track.room` and `RailwayPlanner.in_the_way`. Called once, inside the solve.
static func make(planner: RailwayPlanner, mpu: float) -> Dictionary:
	var lines: Array[PackedVector2Array] = []
	var halves: Array[PackedFloat32Array] = []
	var found := {}
	for track in planner.tracks:
		var ends := _earth_intervals(track)
		if ends.is_empty():
			continue
		var need := PackedInt32Array()
		for k in ends:
			if need.is_empty() or need[-1] != k - 1:
				need.append(k - 1)
			need.append(k)
		var sections := RailwayMesh.sections_of(planner, track, need)
		if planner.buildings != null and planner.buildings.count() > 0:
			_give_way(track, ends, sections, planner.buildings, found)
		_append_lines(lines, halves, track, ends, sections, mpu)
	planner.in_the_way = PackedInt32Array(found.keys())
	planner.in_the_way.sort()
	return {"lines": lines, "half_widths": halves, "discs": PackedVector3Array()}


## The intervals of `track` (by their last sample) with earth, off its decks and gaps.
static func _earth_intervals(track: RailwayPlanner.Track) -> PackedInt32Array:
	var result := PackedInt32Array()
	for k in range(1, track.points.size()):
		var a := absf(track.height[k - 1] - track.ground[k - 1])
		if maxf(a, absf(track.height[k] - track.ground[k])) < LEAST_M:
			continue
		var s := (track.along[k - 1] + track.along[k]) * 0.5
		if not (track.inside(track.decks, s) or track.inside(track.gaps, s)):
			result.append(k)
	return result


## Adds the ground between the feet of both slopes, per stretch with a slope one line.
static func _append_lines(
	lines: Array[PackedVector2Array],
	halves: Array[PackedFloat32Array],
	track: RailwayPlanner.Track,
	ends: PackedInt32Array,
	sections: RailwayMesh.Sections,
	mpu: float
) -> void:
	var before := -1
	for k in ends:
		if not (_sloped(track, sections, k - 1) or _sloped(track, sections, k)):
			continue
		if before != k - 1:
			lines.append(PackedVector2Array())
			halves.append(PackedFloat32Array())
			_append_width(lines, halves, track, sections, k - 1, mpu)
		_append_width(lines, halves, track, sections, k, mpu)
		before = k


static func _sloped(track: RailwayPlanner.Track, sections: RailwayMesh.Sections, k: int) -> bool:
	var most := maxf(_reach(track, sections, k, 0), _reach(track, sections, k, 1))
	return most > track.half[k] + 0.01


## Metres from the centre line to the foot of the slope on `side`, as RailwayMesh draws it.
static func _reach(
	track: RailwayPlanner.Track, sections: RailwayMesh.Sections, k: int, side: int
) -> float:
	var reach := sections.reach[sections.slot[k] + side]
	return minf(reach, track.half[k] + track.room_at(k, side))


static func _append_width(
	lines: Array[PackedVector2Array],
	halves: Array[PackedFloat32Array],
	track: RailwayPlanner.Track,
	sections: RailwayMesh.Sections,
	k: int,
	mpu: float
) -> void:
	var left := _reach(track, sections, k, 0)
	var right := _reach(track, sections, k, 1)
	lines[-1].append((track.points[k] + track.normals[k] * (right - left) * 0.5) / mpu)
	halves[-1].append(((left + right) * 0.5 + PLANT_MARGIN_M) / mpu)


## Limits the slopes of `track` to the ground its buildings leave (`Track.room`); `found` collects
## the buildings that would stand on a slope.
static func _give_way(
	track: RailwayPlanner.Track,
	ends: PackedInt32Array,
	sections: RailwayMesh.Sections,
	buildings: BuildingFootprints,
	found: Dictionary
) -> void:
	for k in ends:
		var a := sections.slot[k - 1]
		var b := sections.slot[k]
		var reach := [
			maxf(sections.reach[a], sections.reach[b]),
			maxf(sections.reach[a + 1], sections.reach[b + 1])
		]
		var half := maxf(track.half[k - 1], track.half[k])
		if maxf(reach[0], reach[1]) <= half + 0.01:
			continue
		var from := track.points[k - 1]
		var step := track.points[k] - from
		var length := step.length()
		if length < 0.01:
			continue
		var ahead := step / length
		var right := Vector2(-ahead.y, ahead.x)
		var box := Rect2(from, Vector2.ZERO).expand(track.points[k])
		for n in buildings.candidates(box.grow(maxf(reach[0], reach[1]) + HOUSE_GAP_M)):
			for p in _outline(buildings, n):
				var s := (p - from).dot(ahead)
				if s < -HOUSE_GAP_M or s > length + HOUSE_GAP_M:
					continue
				var across := (p - from).dot(right)
				var side := 1 if across > 0.0 else 0
				if absf(across) > float(reach[side]) + HOUSE_GAP_M:
					continue
				if reach[side] <= half + 0.01:
					continue
				if absf(across) <= float(reach[side]):
					found[n] = true
				for j: int in [k - 1, k]:
					track.limit_room(j, side, absf(across) - HOUSE_GAP_M - track.half[j])


## Points along the outer ring of building `n`, OUTLINE_STEP_M apart (around the disc of a point
## structure).
static func _outline(buildings: BuildingFootprints, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	if buildings.is_point(n):
		for k in 12:
			var way := Vector2.from_angle(TAU * k / 12.0)
			out.append(buildings.anchor(n) + way * buildings.point_radius_m(n))
		return out
	var ring := buildings.rings(n)[0]
	for k in ring.size():
		var a := ring[k]
		var b := ring[(k + 1) % ring.size()]
		var parts := maxi(1, ceili(a.distance_to(b) / OUTLINE_STEP_M))
		for t in parts:
			out.append(a.lerp(b, float(t) / parts))
	return out
