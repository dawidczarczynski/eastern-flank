class_name WornPaths
extends RefCounted
## The trodden paths of the towns with the battle look (TASK-317c): from the entrances of every
## building to the nearest way, and from house to house across the yards of the estates. Pure and
## deterministic from the footprints and the roads; made once per battle on a worker (`make`),
## read-only after it. The terrain material draws them (assets/shaders/worn_paths.gdshaderinc,
## `apply`): a segment list in one texture and, per cell of CELL_M, which of them are near in
## another. A path lies under the roads and sidewalks (their own meshes) and only shows on soft
## ground.

const CELL_M := 16.0
## A cell's code is `first entry * CODE_STEP + count` (exact in a float up to 262,144 entries), so a
## cell lists at most PER_CELL segments (`dropped` counts what did not fit); the widest texture row
## (texels).
const CODE_STEP := 64
const PER_CELL := CODE_STEP - 1
const ROW := 2048
## Longest side of the cell texture.
const MOST_CELLS := 2048
## Footprints below this are sheds without a path.
const LEAST_AREA_M2 := 45.0
## Blocks from this footprint on have an entrance per ENTRANCE_M of their front.
const BLOCK_AREA_M2 := 300.0
const ENTRANCE_M := 24.0
## A path starts this far from the wall; the check against other houses keeps this clearance.
const OFF_WALL_M := 0.4
const CLEAR_M := 0.6
const STEP_M := 1.5
## Paths shorter than this are not drawn.
const LEAST_M := 2.0

## Segments, metres: four floats each (from x, z, to x, z), and their half widths.
var ends := PackedVector4Array()
var halves := PackedFloat32Array()
## Entries that found their cell full.
var dropped := 0
## Metres of the cell texture's corner and its cells.
var corner := Vector2.ZERO
var cells := Vector2i.ZERO
var _starts := PackedFloat32Array()
var _list := PackedFloat32Array()
var _textures: Array = []


## The paths round `buildings`. `width_m`: narrowest and widest; `reach_m`: how far the next house
## may be. `threads`: spread over the pool.
static func make(
	buildings: BuildingSet, roads: RoadGeometry, width_m: Vector2, reach_m: float, threads := true
) -> WornPaths:
	var out := WornPaths.new()
	if buildings == null or buildings.count() == 0 or roads == null or width_m.y <= 0.0:
		return out
	var streets := BuildingStreets.make(roads)
	var houses := BuildingFootprints.new(buildings.geometry)
	var jobs := BuildingSet.JOBS
	var parts: Array = []
	parts.resize(jobs)
	var count := buildings.count()
	var job := func(k: int) -> void:
		var found: Array[Vector4] = []
		@warning_ignore("integer_division")
		for i in range(count * k / jobs, count * (k + 1) / jobs):
			found.append_array(paths_of(buildings, streets, houses, i, reach_m))
		parts[k] = found
	if threads:
		WorkerCrew.spread(job, jobs, "Worn paths")
	else:
		for k in jobs:
			job.call(k)
	for part: Array[Vector4] in parts:
		for path in part:
			out._add_path(path, width_m)
	out._index()
	return out


func is_empty() -> bool:
	return ends.is_empty()


## The straight paths (from x, z, to x, z; metres) of building `i`.
static func paths_of(
	buildings: BuildingSet,
	streets: BuildingStreets,
	houses: BuildingFootprints,
	i: int,
	reach_m: float
) -> Array[Vector4]:
	var out: Array[Vector4] = []
	if buildings.drawable[i] == 0 or buildings.area_m2[i] < LEAST_AREA_M2:
		return out
	if buildings.geometry.is_point(i):
		return out
	var block := buildings.area_m2[i] >= BLOCK_AREA_M2
	var doors := entrances(buildings, i, block)
	for door in doors:
		var way := streets.nearest(door)
		if way != door:
			_append(out, houses, door, way)
	if not block or doors.is_empty():
		return out
	# Across the yard: to the nearest other block.
	var from := buildings.box_centre[i]
	var best := -1
	var least := reach_m + buildings.box_half[i].x
	for other in houses.candidates(Rect2(from, Vector2.ZERO).grow(least)):
		if other == i or buildings.drawable[other] == 0:
			continue
		if buildings.area_m2[other] < BLOCK_AREA_M2:
			continue
		var gap := from.distance_to(buildings.box_centre[other])
		if gap < least:
			least = gap
			best = other
	if best >= 0:
		var there := entrances(buildings, best, true)
		if not there.is_empty():
			var nearest := there[0]
			for door in there:
				if door.distance_squared_to(doors[0]) < nearest.distance_squared_to(doors[0]):
					nearest = door
			if doors[0].distance_to(nearest) <= reach_m:
				_append(out, houses, doors[0], nearest)
	return out


## Points (metres) just outside the wall where building `i` is entered: on its street side, in the
## middle, or every ENTRANCE_M along the front of a `block`. Empty without a street.
static func entrances(buildings: BuildingSet, i: int, block: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	var street := buildings.street_dir[i]
	if street == Vector2.ZERO:
		return out
	var along := buildings.box_axis[i]
	var half := buildings.box_half[i]
	var across := Vector2(-along.y, along.x)
	var normal := along * signf(along.dot(street))
	var front := across
	var depth := half.x
	var wide := half.y
	# A block is entered from a long side whatever is nearer its short one.
	if block or absf(across.dot(street)) >= absf(along.dot(street)):
		var side := across.dot(street)
		normal = across * (1.0 if side >= 0.0 else -1.0)
		front = along
		depth = half.y
		wide = half.x
	var count := maxi(1, int(wide * 2.0 / ENTRANCE_M)) if block else 1
	var ring := buildings.geometry.outer_ring(i)
	for n in count:
		var at := (float(n) + 0.5) / count * 2.0 - 1.0
		var base := buildings.box_centre[i] + front * (at * wide)
		var wall := _outmost(ring, base + normal * (depth + 1.0), base - normal * (depth + 1.0))
		if wall.is_finite():
			out.append(wall + normal * (OFF_WALL_M + CLEAR_M))
	return out


## Where the line from `from` to `to` first meets `ring`; not finite when it misses.
static func _outmost(ring: PackedVector2Array, from: Vector2, to: Vector2) -> Vector2:
	var best := Vector2(INF, INF)
	var least := INF
	for k in ring.size():
		var hit: Variant = Geometry2D.segment_intersects_segment(
			from, to, ring[k], ring[(k + 1) % ring.size()]
		)
		if hit != null and from.distance_squared_to(hit) < least:
			least = from.distance_squared_to(hit)
			best = hit
	return best


## Adds the path `a` .. `b` unless a house stands in the way.
static func _append(
	out: Array[Vector4], houses: BuildingFootprints, a: Vector2, b: Vector2
) -> void:
	var length := a.distance_to(b)
	if length < LEAST_M:
		return
	var steps := ceili(length / STEP_M)
	for k in range(0, steps + 1):
		if houses.contains(a.lerp(b, float(k) / steps), CLEAR_M * 0.5):
			return
	out.append(Vector4(a.x, a.y, b.x, b.y))


## A path as three segments that bend a little; feet do not walk along a ruler.
func _add_path(path: Vector4, width_m: Vector2) -> void:
	var a := Vector2(path.x, path.y)
	var b := Vector2(path.z, path.w)
	var roll := VegetationHash.cell_hash(317, Vector2i((a * 4.0).round()), 5)
	var side := (b - a).orthogonal() * 0.07
	var p := a.lerp(b, 0.33) + side * (VegetationHash.unit(roll, 0) * 2.0 - 1.0)
	var q := a.lerp(b, 0.67) + side * (VegetationHash.unit(roll, 1) * 2.0 - 1.0)
	var half := 0.5 * lerpf(width_m.x, width_m.y, VegetationHash.unit(roll, 2))
	for piece: Array in [[a, p], [p, q], [q, b]]:
		ends.append(Vector4(piece[0].x, piece[0].y, piece[1].x, piece[1].y))
		halves.append(half)


func _index() -> void:
	if ends.is_empty():
		return
	var box := Rect2(Vector2(ends[0].x, ends[0].y), Vector2.ZERO)
	for e in ends:
		box = box.expand(Vector2(e.x, e.y)).expand(Vector2(e.z, e.w))
	box = box.grow(2.0)
	corner = box.position
	cells = Vector2i((box.size / CELL_M).ceil()).mini(MOST_CELLS)
	var lists := {}
	for n in ends.size():
		var a := Vector2(ends[n].x, ends[n].y)
		var b := Vector2(ends[n].z, ends[n].w)
		var steps := ceili(a.distance_to(b) / (CELL_M * 0.25)) + 1
		var last := Vector2i(-1, -1)
		for k in steps + 1:
			var p := (a.lerp(b, float(k) / steps) - corner) / CELL_M
			# The path's width and the noise of its edge reach into the next cell.
			for off: Vector2 in [
				Vector2.ZERO, Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)
			]:
				var cell := Vector2i((p + off * 0.1).floor())
				if cell == last or not Rect2i(Vector2i.ZERO, cells).has_point(cell):
					continue
				last = cell
				var list: PackedInt32Array = lists.get(cell, PackedInt32Array())
				if list.has(n):
					continue
				if list.size() >= PER_CELL:
					dropped += 1
				else:
					list.append(n)
					lists[cell] = list
	_starts.resize(cells.x * cells.y)
	for cell: Vector2i in lists:
		var list: PackedInt32Array = lists[cell]
		@warning_ignore("integer_division")
		_starts[cell.y * cells.x + cell.x] = _list.size() / 8 * CODE_STEP + list.size()
		for n in list:
			var e := ends[n]
			_list.append_array([e.x, e.y, e.z, e.w, halves[n], 0.0, 0.0, 0.0])


## How far point `p` (metres) is inside a path (metres, negative outside; -INF far from any): the
## shader's lookup without the noise of the edge.
func inside(p: Vector2) -> float:
	var best := -INF
	var cell := Vector2i(((p - corner) / CELL_M).floor())
	if ends.is_empty() or not Rect2i(Vector2i.ZERO, cells).has_point(cell):
		return best
	var code := int(_starts[cell.y * cells.x + cell.x])
	for k in code % CODE_STEP:
		@warning_ignore("integer_division")
		var at := (code / CODE_STEP + k) * 8
		var a := Vector2(_list[at], _list[at + 1])
		var b := Vector2(_list[at + 2], _list[at + 3])
		var near := Geometry2D.get_closest_point_to_segment(p, a, b)
		best = maxf(best, _list[at + 4] - p.distance_to(near))
	return best


## Hands the paths to the terrain material; null or empty: none. Main thread.
static func apply(material: ShaderMaterial, paths: WornPaths) -> void:
	var on := paths != null and not paths.is_empty()
	material.set_shader_parameter(&"worn_on", on)
	if not on:
		return
	var textures := paths.textures()
	material.set_shader_parameter(&"worn_cells", textures[0])
	material.set_shader_parameter(&"worn_list", textures[1])
	material.set_shader_parameter(&"worn_corner_m", paths.corner)


## The cell texture (R32F) and the segment list (RGBA32F), made at the first call (main thread).
func textures() -> Array:
	if is_empty():
		return [null, null]
	if _textures.is_empty():
		var rows := ceili(_list.size() / 4.0 / ROW)
		var data := _list.duplicate()
		data.resize(rows * ROW * 4)
		var list := Image.create_from_data(
			ROW, rows, false, Image.FORMAT_RGBAF, data.to_byte_array()
		)
		var grid := Image.create_from_data(
			cells.x, cells.y, false, Image.FORMAT_RF, _starts.to_byte_array()
		)
		_textures = [ImageTexture.create_from_image(grid), ImageTexture.create_from_image(list)]
	return _textures
