class_name RailwaySharedEarth
extends RefCounted
## Neighbouring real tracks in one cutting or on one embankment (TASK-309): where two beds stand
## closer than their two slopes need, the ground between them is a floor from bed to bed instead of
## two slopes to the old terrain (RailwayPlanner.Track.meet). Where they part, the middle rises
## (falls) to the terrain little by little, and the same before a track ends. Beds that touch are
## one surface already (`Track.beside`).
##
## Once per map inside the solve, after the heights. Pure, any thread; metres.

## Lower earth than this gets its own small slopes.
const LEAST_M := 0.3
## The floor lies level until the gap is as wide as both slopes need, and reaches the terrain at
## this multiple of it.
const PART_SHARE := 1.5
## Over this length before the end of either track the middle rises towards the terrain.
const END_M := 25.0
## A track that turns away more than this (cosine) crosses instead of running beside.
const PARALLEL := 0.9
## Tracks farther apart than this never share (metres between their middles).
const FARTHEST_M := 40.0


## Fills `Track.meet` of the exact tracks of `planner`; `placed`: Vector2i cell of RailLines.STEP_M
## -> Array[Vector2i(track, sample)]; `merged`: [track, sample, trunk, its sample] where a
## branch lies in the bed of its trunk.
static func share(planner: RailwayPlanner, placed: Dictionary, merged: Array) -> void:
	var at := PackedVector2Array()
	var found := []  # [track, slot in `meet`, metres to the middle, height there, share of terrain]
	for pair: Array in merged:
		_take_sides(pair[0], pair[1], pair[2], pair[3])
	for t in planner.tracks.size():
		var track := planner.tracks[t]
		if not track.line.exact:
			continue
		for k in track.points.size():
			var over := track.height[k] - track.ground[k]
			if absf(over) < LEAST_M or track.beside[k] == 3:
				continue
			for side in 2:
				if (track.beside[k] >> side) & 1:
					continue
				var hit := _neighbour(planner, placed, t, k, side)
				if hit.is_empty():
					continue
				var out := track.normals[k] * (2.0 * side - 1.0)
				at.append(track.points[k] + out * (track.half[k] + float(hit[0])))
				found.append([track, 2 * k + side, hit[0], hit[1], hit[2], signf(over)])
	if found.is_empty():
		return
	var ground := planner.ground_at(at)
	for n in found.size():
		var track: RailwayPlanner.Track = found[n][0]
		if track.meet.is_empty():
			track.meet.resize(2 * track.points.size())
			track.meet.fill(RailwayPlanner.Track.NO_MEET)
		# Never beyond the terrain: a floor over a cutting's ground, or under an embankment's.
		var flat: float = found[n][3]
		if (ground[n] - flat) * float(found[n][5]) > 0.0:
			flat = ground[n]
		# Nor steeper than a slope of their own would be.
		var most := float(found[n][2]) / planner.styles.slope
		var rise := clampf((ground[n] - flat) * float(found[n][4]), -most, most)
		track.meet[found[n][1]] = Vector3(found[n][2], flat + rise, ground[n])


## A branch that still lies in the bed of the track it leaves has no slope on a side where that one
## has a neighbour: it would stand on the neighbour.
static func _take_sides(
	track: RailwayPlanner.Track, k: int, trunk: RailwayPlanner.Track, j: int
) -> void:
	var same := trunk.normals[j].dot(track.normals[k])
	if absf(same) < PARALLEL:
		return
	for side in 2:
		if (trunk.beside[j] >> (side if same > 0.0 else 1 - side)) & 1:
			track.beside[k] |= 1 << side


## The track nearest to sample `k` of track `t` on `side` if they share their earth: [metres from
## the bed's edge to the middle between the beds, height of the beds there, share of the terrain's
## height 0 .. 1], else [].
static func _neighbour(
	planner: RailwayPlanner, placed: Dictionary, t: int, k: int, side: int
) -> Array:
	var track := planner.tracks[t]
	if _off_ground(track, k):
		return []
	var p := track.points[k]
	var normal := track.normals[k]
	var over := track.height[k] - track.ground[k]
	var slope := planner.styles.slope
	var most := minf(track.half[k] * 2.0 + PART_SHARE * 3.0 * absf(over) * slope + 2.0, FARTHEST_M)
	var out := normal * (2.0 * side - 1.0)
	var nearest := most
	var best := Vector2i(-1, -1)
	# Outwards step by step, no farther than the first one found; `near` reaches the corners of the
	# strip halfway to the next step.
	var near := Vector2(RailwayPlanner.ALONGSIDE_M, RailLines.STEP_M * 0.5).length()
	near /= RailLines.STEP_M
	var steps := ceili(most / RailLines.STEP_M) + 1
	var from_cell := p / RailLines.STEP_M
	for step in steps:
		if (step - 1) * RailLines.STEP_M > nearest:
			break
		var at := from_cell + out * minf(step, most / RailLines.STEP_M)
		var high := Vector2i((at + Vector2(near, near)).floor())
		var low := Vector2i((at - Vector2(near, near)).floor())
		for x in range(low.x, high.x + 1):
			for y in range(low.y, high.y + 1):
				var cell := Vector2i(x, y)
				if not placed.has(cell):
					continue
				var entries: Array = placed[cell]
				for entry: Vector2i in entries:
					if entry.x == t:
						continue
					var other := planner.tracks[entry.x]
					var from := p - other.points[entry.y]
					if from.dot(out) > 0.0:
						continue
					var across := other.normals[entry.y]
					var d := absf(from.dot(across))
					if d >= nearest or absf(from.cross(across)) > RailwayPlanner.ALONGSIDE_M:
						continue
					if absf(across.dot(normal)) >= PARALLEL:
						nearest = d
						best = entry
	if best.x < 0 or nearest < RailwayPlanner.MERGED_M:
		return []
	var other := planner.tracks[best.x]
	var over_there := other.height[best.y] - other.ground[best.y]
	if not other.line.exact or _off_ground(other, best.y) or over * over_there <= 0.0:
		return []
	var gap := nearest - track.half[k] - other.half[best.y]
	var need := (absf(over) + absf(over_there)) * slope
	if gap <= 0.0 or gap >= need * PART_SHARE:
		return []
	var to_end := minf(_to_end(track, k), _to_end(other, best.y))
	var share := maxf(smoothstep(need, need * PART_SHARE, gap), 1.0 - to_end / END_M)
	var from := p - other.points[best.y]
	var ahead := from.cross(other.normals[best.y])
	var beside := RailwayPlanner._height_beside(other, best.y, ahead)
	return [gap * 0.5, (track.height[k] + beside) * 0.5, share]


static func _off_ground(track: RailwayPlanner.Track, k: int) -> bool:
	return track.inside(track.decks, track.along[k]) or track.inside(track.gaps, track.along[k])


static func _to_end(track: RailwayPlanner.Track, k: int) -> float:
	return minf(track.along[k], track.along[-1] - track.along[k])
