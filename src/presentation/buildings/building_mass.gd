class_name BuildingMass
extends RefCounted
## The 3D mass of one real building (TASK-194a, ADR 0043): walls extruded from the footprint, a
## roof that follows it and defaults where OSM is silent (BuildingDefaults). Pure and static: no
## Node, no scene tree, safe on a worker thread (TASK-195 builds off the main thread and caches by
## building id). Nothing here is drawn yet.
##
## `build` returns
## - `walls`, `roof`: surfaces for ArrayMesh (`vertices`, `normals`, `uvs`, `indices`; walls also
##   `wall_info`, 4 floats per vertex for TASK-196's CUSTOM0: wall id, outward azimuth in radians
##   (atan2(n.x, -n.z): 0 = north, PI / 2 = east), wall length in m, floor count). Front faces are
##   clockwise seen from outside, as Godot draws them. Walls (gable and mono-pitch end pieces
##   included) use u = metres along the wall, v = metres of height (y); roofs use metres in the roof
##   plane.
## - `details` (TASK-194b, LOD0 only; vertices, normals, uvs, indices, no wall_info): house
##   chimneys and the ridge cap (BuildingExtras); empty at LOD1.
## - `bounds` (AABB, details included), `tris` (triangle count), `plan` (`type` id, `class`, `roof`
##   id and `roof_name`, `pitch_deg`, `wall_height`, `ridge_height`, `rectangles` (each `centre`,
##   `axis` = ridge direction, `half` sizes along / across it, `rise`), `polygon` (true when the
##   roof follows the footprint polygon instead of rectangles)).
## Mesh frame = layer frame: x east, z south, y up, ground at y = 0 (`skirt_m` extends the walls
## below it for the ground fit). An unbuildable footprint gives empty surfaces. Silos, tanks, towers
## and stacks (footprints and FLAG_POINT structures) are round masses (BuildingExtras.build_round:
## walls = the shaft, roof = the dome / cone / cap, `plan.round`); a point of another type is empty.
##
## The footprint is cleaned and cut into 1-3 rectangles (BuildingFootprint.decompose: an L-house is
## a main body and an annex, each with its own roof); what does not decompose, and every building
## with a courtyard, gets a flat roof of its polygon (a convex one with a pitched default a hip
## roof to its centroid), flush with the walls. The building id is the only seed: the roof shape
## (when the class lists several), the pitch inside the class range and the high side of a
## mono-pitch roof are hashes of it.

enum Roof { FLAT, GABLED, HIPPED, PYRAMIDAL, SKILLION }

const ROOF_NAMES: Array[String] = ["flat", "gabled", "hipped", "pyramidal", "skillion"]
## Tagged roof shapes drawn as one of ROOF_NAMES (the rest fall back to the class default).
const ROOF_ALIASES := {
	"half_hipped": "hipped",
	"side_hipped": "hipped",
	"side_half_hipped": "hipped",
	"crosspitched": "gabled",
}
## Most ring vertices of a polygon plan at LOD1 (walls + roof within ~24 triangles).
const LOD1_RING_VERTICES := 8
## Smaller footprints are not built.
const MIN_AREA_M2 := 4.0
## Smaller holes are ignored.
const MIN_HOLE_M2 := 1.0
## A gable or mono-pitch end piece is built only where its base lies this close to the footprint
## (an annex end hidden in the main roof gets none).
const ON_RING_M := 0.75
## An annex this close to square takes its ridge out from the main body.
const SQUARE_ASPECT := 1.15
## Hash salts.
const SALT_ROOF := 1
const SALT_PITCH := 2
const SALT_HIGH_SIDE := 3
## An annex ridge is at least this far below the main ridge (when the main rise leaves
## MIN_ANNEX_RISE_M for the annex).
const ANNEX_STEP_M := 0.5
const MIN_ANNEX_RISE_M := 0.3
## Tagged roof materials that the battle look takes for a pitched roof (`made_flat`).
const PITCHED_MATERIALS: Array[String] = [
	"roof_tiles", "metal", "slate", "thatch", "wood", "copper", "asphalt_shingle", "zinc"
]


## One surface being built.
class Surface:
	extends RefCounted
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var info := PackedFloat32Array()
	var with_info := false

	func _init(walls: bool) -> void:
		with_info = walls

	func tris() -> int:
		@warning_ignore("integer_division")
		return indices.size() / 3

	func to_dict() -> Dictionary:
		var out := {
			"vertices": vertices,
			"normals": normals,
			"uvs": uvs,
			"indices": indices,
		}
		if with_info:
			out["wall_info"] = info
		return out

	## Triangle (i0, i1, i2), wound clockwise seen from the side `n` points to.
	func tri(i0: int, i1: int, i2: int, n: Vector3) -> void:
		var a := vertices[i0]
		var cross := (vertices[i1] - a).cross(vertices[i2] - a)
		var flip := cross.dot(n) > 0.0
		indices.append(i0)
		indices.append(i2 if flip else i1)
		indices.append(i1 if flip else i2)

	## A planar convex wall piece (fan from its first point) facing `n2`; u measured from
	## `start` along `dir`, v = height. (Members are appended here, inside the class: appending
	## to another object's packed array from outside copies it.)
	func wall_piece(
		points: PackedVector3Array,
		start: Vector2,
		dir: Vector2,
		n2: Vector2,
		id: int,
		length: float,
		floors: int
	) -> void:
		var n := Vector3(n2.x, 0.0, n2.y)
		var azimuth := atan2(n2.x, -n2.y)
		var first := vertices.size()
		for p in points:
			vertices.append(p)
			normals.append(n)
			uvs.append(Vector2((Vector2(p.x, p.z) - start).dot(dir), p.y))
			info.append(id)
			info.append(azimuth)
			info.append(length)
			info.append(floors)
		for k in range(1, points.size() - 1):
			tri(first, first + k, first + k + 1, n)

	## Walls over every edge of `ring` (outward on the right of a counter-clockwise ring) from
	## `y0` to `y1`, ids from `first_id`: the hot path, inlined.
	func ring_walls(
		ring: PackedVector2Array, y0: float, y1: float, first_id: int, floors: int
	) -> void:
		var n := ring.size()
		for k in n:
			var a := ring[k]
			var b := ring[k + 1] if k + 1 < n else ring[0]
			var d := b - a
			var length := d.length()
			var wall := first_id + k
			if length >= 1e-4:
				var n2 := Vector2(-d.y, d.x) / length
				var normal := Vector3(n2.x, 0.0, n2.y)
				var azimuth := atan2(n2.x, -n2.y)
				var first := vertices.size()
				vertices.append(Vector3(a.x, y0, a.y))
				vertices.append(Vector3(b.x, y0, b.y))
				vertices.append(Vector3(b.x, y1, b.y))
				vertices.append(Vector3(a.x, y1, a.y))
				for i in 4:
					normals.append(normal)
					info.append(wall)
					info.append(azimuth)
					info.append(length)
					info.append(floors)
				uvs.append(Vector2(0.0, y0))
				uvs.append(Vector2(length, y0))
				uvs.append(Vector2(length, y1))
				uvs.append(Vector2(0.0, y1))
				# Clockwise seen from outside.
				indices.append(first)
				indices.append(first + 2)
				indices.append(first + 1)
				indices.append(first)
				indices.append(first + 3)
				indices.append(first + 2)

	## A conical or cylindrical wall of `segs` flat segments around `c` (radius `r0` at `y0`, `r1`
	## at `y1`), ids `first_id` + segment; u = metres around (at the base radius), v = height.
	func frustum(
		c: Vector2,
		r0: float,
		r1: float,
		y0: float,
		y1: float,
		segs: int,
		first_id: int,
		floors: int
	) -> void:
		var step := TAU / segs
		var chord := 2.0 * r0 * sin(PI / segs)
		var rise := y1 - y0
		var lean := (r0 - r1) / rise if rise > 1e-6 else 0.0
		for k in segs:
			var t0 := -k * step
			var t1 := -(k + 1) * step
			var mid := -(k + 0.5) * step
			var n2 := Vector2(cos(mid), sin(mid))
			var n := Vector3(n2.x, lean, n2.y).normalized()
			var first := vertices.size()
			vertices.append(Vector3(c.x + r0 * cos(t0), y0, c.y + r0 * sin(t0)))
			vertices.append(Vector3(c.x + r0 * cos(t1), y0, c.y + r0 * sin(t1)))
			vertices.append(Vector3(c.x + r1 * cos(t1), y1, c.y + r1 * sin(t1)))
			vertices.append(Vector3(c.x + r1 * cos(t0), y1, c.y + r1 * sin(t0)))
			var u0 := k * chord
			var scale_top := r1 / r0 if r0 > 1e-6 else 1.0
			uvs.append(Vector2(u0, y0))
			uvs.append(Vector2(u0 + chord, y0))
			uvs.append(Vector2(u0 + chord * scale_top, y1))
			uvs.append(Vector2(u0, y1))
			for i in 4:
				normals.append(n)
				info.append(first_id + k)
				info.append(atan2(n2.x, -n2.y))
				info.append(chord)
				info.append(floors)
			tri(first, first + 1, first + 2, n)
			tri(first, first + 2, first + 3, n)

	## A planar quad a-b-c-d facing the unit normal `n`; uv = metres along `t` (a unit vector in
	## its plane) and across it. The hot path of the small details (no normal to compute).
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, t: Vector3) -> void:
		var bt := n.cross(t)
		var first := vertices.size()
		vertices.append(a)
		vertices.append(b)
		vertices.append(c)
		vertices.append(d)
		uvs.append(Vector2(a.dot(t), a.dot(bt)))
		uvs.append(Vector2(b.dot(t), b.dot(bt)))
		uvs.append(Vector2(c.dot(t), c.dot(bt)))
		uvs.append(Vector2(d.dot(t), d.dot(bt)))
		for i in 4:
			normals.append(n)
		tri(first, first + 1, first + 2, n)
		tri(first, first + 2, first + 3, n)

	## A planar convex roof piece (fan from its first point), facing up (or the side `facing`
	## points to); uv = metres in its plane.
	func roof_piece(points: PackedVector3Array, facing := Vector3.UP) -> void:
		var n := Vector3.ZERO
		for k in range(1, points.size() - 1):
			n += (points[k] - points[0]).cross(points[k + 1] - points[0])
		if n.length_squared() < 1e-12:
			return
		n = n.normalized()
		if n.dot(facing) < 0.0:
			n = -n
		var t := Vector3.UP.cross(n)
		t = Vector3.RIGHT if t.length_squared() < 1e-8 else t.normalized()
		var bt := n.cross(t)
		var first := vertices.size()
		for p in points:
			vertices.append(p)
			normals.append(n)
			uvs.append(Vector2(p.dot(t), p.dot(bt)))
		for k in range(1, points.size() - 1):
			tri(first, first + k, first + k + 1, n)

	## Flat triangles `tris` over `points` at height `y`; uv = x, z.
	func flat(points: PackedVector2Array, tris: PackedInt32Array, y: float) -> void:
		var first := vertices.size()
		for q in points:
			vertices.append(Vector3(q.x, y, q.y))
			normals.append(Vector3.UP)
			uvs.append(q)
		for k in range(0, tris.size(), 3):
			tri(first + tris[k], first + tris[k + 1], first + tris[k + 2], Vector3.UP)


## The mass of building `index` of `geometry` at `lod` (0 full, 1 boxes + roof of the same plan).
## `flat_from` > 0 (battle look, TASK-317d, `made_flat`): a building with that many storeys and no
## tagged roof gets a flat roof at its full height (untagged towers would be long barns with a
## gable), and the chimneys are only planned, not built (SceneParts builds them, visible farther).
## Flat-roofed buildings keep their whole outline at LOD1.
static func build(
	geometry: BuildingGeometry,
	index: int,
	defaults: BuildingDefaults,
	lod: int = 0,
	skirt_m: float = 0.0,
	flat_from := 0
) -> Dictionary:
	if index < 0 or index >= geometry.count():
		return _empty()
	var round_kind := BuildingExtras.round_kind(int(geometry.types[index]))
	if geometry.is_point(index) or round_kind != "":
		# Points and silo / tower footprints are round masses; a point of another type builds
		# nothing.
		if round_kind == "":
			return _empty()
		return BuildingExtras.build_round(geometry, index, round_kind, lod, skirt_m)
	var rings := _clean_rings(geometry.rings(index))
	if rings.is_empty():
		return _empty()
	var outer := rings[0]
	var area := BuildingFootprint.area(outer)
	for k in range(1, rings.size()):
		area -= BuildingFootprint.area(rings[k])
	var rect := BuildingFootprint.min_rect(outer)
	if rect == null:
		return _empty()
	var id := geometry.ids[index]
	var tags := BuildingTags.shipped()
	var type_id := int(geometry.types[index])
	var cls := defaults.class_of_type(type_id)
	if cls < 0:
		cls = defaults.classify(area, rect.half.x / maxf(rect.half.y, 0.01), 2.0 * rect.half.y)
		type_id = defaults.class_type_id(cls)
	var shape := _roof_shape(int(geometry.roof_shapes[index]), tags, defaults, cls, id)
	if made_flat(geometry, index, defaults.class_names[cls], flat_from):
		shape = Roof.FLAT
	var pitch := 0.0
	if shape != Roof.FLAT:
		pitch = lerpf(
			defaults.pitch_min_deg[cls], defaults.pitch_max_deg[cls], hash01(id, SALT_PITCH)
		)
	var slope := tan(deg_to_rad(pitch))
	var high_side := 1.0 if hash01(id, SALT_HIGH_SIDE) < 0.5 else -1.0

	var boxes: Array[BuildingFootprint.Box] = []
	if rings.size() == 1:
		boxes = BuildingFootprint.decompose(outer, rect)
	var polygon := boxes.is_empty()
	var polygon_hip := (
		polygon and shape != Roof.FLAT and rings.size() == 1 and BuildingFootprint.is_convex(outer)
	)
	var wall_boxes: Array[BuildingFootprint.Box] = []
	var roof_boxes: Array[BuildingFootprint.Box] = []
	if polygon:
		wall_boxes.append(rect)
		roof_boxes.append(rect)
		if not polygon_hip:
			shape = Roof.FLAT
		elif shape != Roof.FLAT:
			shape = Roof.HIPPED
	else:
		if shape == Roof.PYRAMIDAL and boxes.size() > 1:
			shape = Roof.HIPPED
		wall_boxes = _main_first(boxes)
	if shape == Roof.FLAT:
		pitch = 0.0
		slope = 0.0
	if not polygon:
		roof_boxes = _roof_boxes(wall_boxes, slope if _steps_down(shape) else 0.0)

	# Rises: each roof box from its own width; a polygon hip from its centroid's inradius (the
	# same plan at every LOD).
	var rises := PackedFloat32Array()
	var apex := Vector2.ZERO
	if polygon_hip:
		apex = _centroid(outer)
		rises.append(_inradius(outer, apex) * slope)
	else:
		for box in roof_boxes:
			rises.append(box.half.y * slope * (2.0 if shape == Roof.SKILLION else 1.0))
		if _steps_down(shape):
			for k in range(1, rises.size()):
				rises[k] = _annex_rise(rises[0], rises[k])
	var main_rise := rises[0]

	var levels := int(geometry.levels[index])
	var height_m := geometry.heights_dm[index] / 10.0
	var eaves := 0.0
	if height_m > 0.0:
		eaves = height_m - main_rise
		if eaves < defaults.min_eaves_m:
			eaves = defaults.min_eaves_m
			var scale := maxf(height_m - eaves, 0.0) / main_rise if main_rise > 0.0 else 0.0
			for k in rises.size():
				rises[k] *= scale
	else:
		eaves = defaults.eaves_height(cls, levels, area)
	var floors := levels
	if floors <= 0:
		var above := (eaves - defaults.ground_floor_heights_m[cls]) / defaults.floor_heights_m[cls]
		floors = maxi(1, 1 + roundi(above))

	# A flat roof over several rectangles is one polygon (per-box quads would overlap coplanar).
	var flat_polygon := polygon or shape == Roof.FLAT and roof_boxes.size() > 1
	var overhang := 0.0
	if not flat_polygon:
		overhang = defaults.flat_overhang_m if shape == Roof.FLAT else defaults.overhangs_m[cls]

	# LOD1: a rectangle plan whose outline has no more corners than its boxes keeps the outline (the
	# walls, and so the facades of TASK-316, are LOD0's), others as boxes; a polygon plan extruded
	# as it is when it is small, else its outer ring cut to LOD1_RING_VERTICES (bounds kept) without
	# courtyards.
	# the battle look keeps the outline of flat-roofed buildings: their facades and balconies follow
	# it.
	var wall_rings := rings
	if lod > 0 and flat_from > 0 and shape == Roof.FLAT:
		pass
	elif lod > 0 and not polygon and outer.size() > 4 * wall_boxes.size():
		wall_rings = []
		for box in wall_boxes:
			var box_ring := PackedVector2Array(
				[box.corner(0), box.corner(1), box.corner(2), box.corner(3)]
			)
			# The outer rings' winding (_clean_rings: signed area <= 0) – the box corners run the
			# other way round, which turned every LOD1 wall inwards (back faces culled).
			if BuildingFootprint.signed_area(box_ring) > 0.0:
				box_ring.reverse()
			wall_rings.append(box_ring)
	elif lod > 0 and polygon:
		var total := 0
		for ring in rings:
			total += ring.size()
		if total > LOD1_RING_VERTICES:
			wall_rings = [BuildingFootprint.simplify(outer, LOD1_RING_VERTICES)]
	var walls := Surface.new(true)
	var roof := Surface.new(false)
	var details := Surface.new(false)
	var wall_id := 0
	for ring in wall_rings:
		walls.ring_walls(ring, -skirt_m, eaves, wall_id, floors)
		wall_id += ring.size()

	var rectangles: Array[Dictionary] = []
	var chimneys: Array[Dictionary] = []
	for k in roof_boxes.size():
		if polygon:
			break
		var box := roof_boxes[k]
		if not flat_polygon:
			_box_roof(roof, walls, rings, box, shape, eaves, rises[k], overhang, high_side, floors)
			if lod == 0 and _steps_down(shape):
				BuildingExtras.ridge_cap(details, box, shape, eaves, rises[k], overhang)
		rectangles.append(
			{"centre": box.centre, "axis": box.axis, "half": box.half, "rise": rises[k]}
		)
	if (
		lod == 0
		and not polygon
		and _steps_down(shape)
		and defaults.class_names[cls] in BuildingExtras.CHIMNEY_CLASSES
	):
		var built := details if flat_from == 0 else Surface.new(false)
		chimneys = BuildingExtras.chimneys(built, id, roof_boxes[0], shape, eaves, rises[0])
	if polygon_hip:
		_hip_polygon(roof, wall_rings[0], apex, eaves, eaves + rises[0])
	elif flat_polygon:
		_flat_polygon(roof, rings if lod == 0 or not polygon else wall_rings, eaves)
	var ridge := eaves
	for r in rises:
		ridge = maxf(ridge, eaves + r)
	var plan := {
		"type": type_id,
		"class": defaults.class_names[cls],
		"roof": defaults.roof_shape_id(ROOF_NAMES[shape]),
		"roof_name": ROOF_NAMES[shape],
		"pitch_deg": pitch,
		"wall_height": eaves,
		"ridge_height": ridge,
		"rectangles": rectangles,
		"polygon": polygon,
		"floors": floors,
		"chimneys": chimneys,
	}
	return {
		"walls": walls.to_dict(),
		"roof": roof.to_dict(),
		"details": details.to_dict(),
		"bounds": _bounds(walls, roof, details),
		"tris": walls.tris() + roof.tris() + details.tris(),
		"plan": plan,
	}


## Whether the battle look gives building `index` of class `cls` a flat roof: at least `flat_from`
## storeys (0: never) and no roof shape, or material of a pitched roof, in its tags. The mass, its
## colours and the silhouette all ask here.
static func made_flat(geometry: BuildingGeometry, index: int, cls: String, flat_from: int) -> bool:
	if (
		flat_from <= 0
		or int(geometry.levels[index]) < flat_from
		or int(geometry.roof_shapes[index]) != 0
		or cls == "church"
	):
		return false
	var material := int(geometry.roof_materials[index])
	return (
		material == 0
		or not PITCHED_MATERIALS.has(
			BuildingTags.name_in(BuildingTags.shipped().roof_materials, material)
		)
	)


## The height (metres) of the roof of a building without a pitch, as `build` gives it.
static func flat_height(
	geometry: BuildingGeometry, index: int, defaults: BuildingDefaults, cls: int, area: float
) -> float:
	var tagged := geometry.heights_dm[index] / 10.0
	if tagged > 0.0:
		return maxf(tagged, defaults.min_eaves_m)
	return defaults.eaves_height(cls, int(geometry.levels[index]), area)


## A uniform value in [0, 1) from the building id and a salt (the only randomness of a building).
static func hash01(id: int, salt: int) -> float:
	var h := (id ^ (id >> 32)) & 0xFFFFFFFF
	h = (h ^ (salt * 0x9E3779B1)) & 0xFFFFFFFF
	h = (((h >> 16) ^ h) * 0x45D9F3B) & 0xFFFFFFFF
	h = (((h >> 16) ^ h) * 0x45D9F3B) & 0xFFFFFFFF
	h = (h >> 16) ^ h
	return h / 4294967296.0


static func _empty() -> Dictionary:
	return {
		"walls": Surface.new(true).to_dict(),
		"roof": Surface.new(false).to_dict(),
		"details": Surface.new(false).to_dict(),
		"bounds": AABB(),
		"tris": 0,
		"plan": {},
	}


## Cleaned rings, outer counter-clockwise (seen from above, north up), holes clockwise; empty when
## the outer ring is not buildable.
static func _clean_rings(rings: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if rings.is_empty():
		return out
	var outer := BuildingFootprint.clean(rings[0])
	var signed := BuildingFootprint.signed_area(outer)
	if outer.size() < 3 or absf(signed) < MIN_AREA_M2:
		return out
	if signed > 0.0:
		outer.reverse()
	out.append(outer)
	for k in range(1, rings.size()):
		var hole := BuildingFootprint.clean(rings[k])
		var hole_signed := BuildingFootprint.signed_area(hole)
		if hole.size() < 3 or absf(hole_signed) < MIN_HOLE_M2:
			continue
		if hole_signed < 0.0:
			hole.reverse()
		out.append(hole)
	return out


static func _roof_shape(
	tag_id: int, tags: BuildingTags, defaults: BuildingDefaults, cls: int, id: int
) -> Roof:
	var name := BuildingTags.name_in(tags.roof_shapes, tag_id)
	name = ROOF_ALIASES.get(name, name)
	var at := ROOF_NAMES.find(name)
	if at >= 0:
		return at as Roof
	var options := defaults.class_roof_shapes(cls)
	var pick := options[mini(int(hash01(id, SALT_ROOF) * options.size()), options.size() - 1)]
	at = ROOF_NAMES.find(ROOF_ALIASES.get(pick, pick))
	return (at if at >= 0 else Roof.FLAT) as Roof


## The boxes with the main body first: the widest short side (the highest ridge), then the area.
static func _main_first(boxes: Array[BuildingFootprint.Box]) -> Array[BuildingFootprint.Box]:
	if boxes.size() == 1 and boxes[0].half.x >= boxes[0].half.y:
		return boxes
	var out: Array[BuildingFootprint.Box] = []
	for box in boxes:
		out.append(box.long_axis())
	var main := 0
	for k in out.size():
		var a := out[k]
		var b := out[main]
		if a.half.y > b.half.y + 0.01 or absf(a.half.y - b.half.y) <= 0.01 and a.area() > b.area():
			main = k
	var first := out[main]
	out.remove_at(main)
	out.push_front(first)
	return out


## Roof boxes of the wall boxes (main first): an annex next to the main body whose ridge runs out
## from it reaches into the main roof up to the main ridge, so its inner gable is hidden; a square
## annex takes that direction.
static func _roof_boxes(
	walls: Array[BuildingFootprint.Box], slope: float
) -> Array[BuildingFootprint.Box]:
	if walls.size() == 1:
		return walls
	var out: Array[BuildingFootprint.Box] = [walls[0]]
	var main := walls[0]
	for k in range(1, walls.size()):
		var annex := walls[k]
		var d := annex.centre - main.centre
		# Gaps between the two along the main axis and across it (~0 where they touch).
		var gap_u := absf(d.dot(main.axis)) - main.half.x - _extent(annex, main.axis)
		var gap_v := absf(d.dot(main.across())) - main.half.y - _extent(annex, main.across())
		var out_dir := main.axis if gap_u > gap_v else main.across()
		if out_dir.dot(d) < 0.0:
			out_dir = -out_dir
		var touching := maxf(gap_u, gap_v) <= 0.5
		if annex.half.x <= annex.half.y * SQUARE_ASPECT and absf(annex.axis.dot(out_dir)) < 0.5:
			annex = annex.turned()
		if touching and absf(annex.axis.dot(out_dir)) > 0.5:
			var reach := minf(main.half.y, _extent(main, out_dir))
			if slope > 0.0 and absf(out_dir.dot(main.across())) > 0.7:
				# The lower annex ridge ends on the main roof surface, not inside its volume.
				var main_rise := main.half.y * slope
				var annex_rise := _annex_rise(main_rise, annex.half.y * slope)
				reach = minf(reach, main.half.y * annex_rise / main_rise)
			annex = BuildingFootprint.Box.new(
				annex.centre - out_dir * reach * 0.5,
				annex.axis,
				Vector2(annex.half.x + reach * 0.5, annex.half.y)
			)
		out.append(annex)
	return out


## Pitched roofs whose annexes get a lower ridge than the main body.
static func _steps_down(shape: Roof) -> bool:
	return shape == Roof.GABLED or shape == Roof.HIPPED


## Rise of an annex roof: at least ANNEX_STEP_M below the main rise (where the main roof is high
## enough to afford it).
static func _annex_rise(main_rise: float, rise: float) -> float:
	if main_rise - ANNEX_STEP_M < MIN_ANNEX_RISE_M:
		return rise
	return minf(rise, main_rise - ANNEX_STEP_M)


## Half extent of `box` along unit direction `dir`.
static func _extent(box: BuildingFootprint.Box, dir: Vector2) -> float:
	return absf(box.axis.dot(dir)) * box.half.x + absf(box.across().dot(dir)) * box.half.y


static func _centroid(ring: PackedVector2Array) -> Vector2:
	# Relative to the first vertex: Vector2 is single precision and the layer frame spans tens of
	# kilometres, so products of absolute coordinates lose the building.
	var origin := ring[0]
	var sx := 0.0
	var sy := 0.0
	var twice := 0.0
	for k in range(1, ring.size() - 1):
		var a := ring[k] - origin
		var b := ring[k + 1] - origin
		var c := float(a.x) * b.y - float(a.y) * b.x
		sx += (a.x + b.x) * c
		sy += (a.y + b.y) * c
		twice += c
	if absf(twice) < 1e-9:
		return origin
	return origin + Vector2(sx, sy) / (3.0 * twice)


## Shortest distance from `p` to the lines of the ring's edges.
static func _inradius(ring: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	for k in ring.size():
		var a := ring[k]
		var e := ring[(k + 1) % ring.size()] - a
		if e.length() > 1e-6:
			best = minf(best, absf(e.cross(p - a)) / e.length())
	return best if best < INF else 0.0


## A planar convex roof piece (fan from its first point), facing up; uv = metres in its plane.
static func _roof_piece(s: Surface, corners: Array) -> void:
	s.roof_piece(PackedVector3Array(corners))


## Point (sx along `u`, sy along `v`) from `c` at height `y`.
static func _at(c: Vector2, u: Vector2, v: Vector2, sx: float, sy: float, y: float) -> Vector3:
	return Vector3(c.x + u.x * sx + v.x * sy, y, c.y + u.y * sx + v.y * sy)


## Roof of one box (and its gable / mono-pitch end walls where they meet the footprint).
static func _box_roof(
	roof: Surface,
	walls: Surface,
	rings: Array[PackedVector2Array],
	box: BuildingFootprint.Box,
	shape: Roof,
	eaves: float,
	rise: float,
	overhang: float,
	high_side: float,
	floors: int
) -> void:
	var u := box.axis
	var v := box.across()
	var hx := box.half.x
	var hy := box.half.y
	var c := box.centre
	var slope := rise / hy if hy > 0.0 else 0.0
	if shape == Roof.SKILLION:
		slope = rise / (2.0 * hy) if hy > 0.0 else 0.0
	var ex := hx + overhang
	var ey := hy + overhang
	var low := eaves - overhang * slope
	var top := eaves + rise
	if shape == Roof.HIPPED and hx - hy < 0.05:
		shape = Roof.PYRAMIDAL
	match shape:
		Roof.FLAT:
			_roof_piece(
				roof,
				[
					_at(c, u, v, -ex, -ey, eaves),
					_at(c, u, v, ex, -ey, eaves),
					_at(c, u, v, ex, ey, eaves),
					_at(c, u, v, -ex, ey, eaves)
				]
			)
		Roof.GABLED:
			for side: float in [-1.0, 1.0]:
				_roof_piece(
					roof,
					[
						_at(c, u, v, -ex, 0.0, top),
						_at(c, u, v, ex, 0.0, top),
						_at(c, u, v, ex, side * ey, low),
						_at(c, u, v, -ex, side * ey, low)
					]
				)
			for end: float in [-1.0, 1.0]:
				_end_wall(
					walls,
					rings,
					[
						_at(c, u, v, end * hx, -hy, eaves),
						_at(c, u, v, end * hx, hy, eaves),
						_at(c, u, v, end * hx, 0.0, top)
					],
					u * end,
					floors
				)
		Roof.HIPPED:
			var r := hx - hy
			for side: float in [-1.0, 1.0]:
				_roof_piece(
					roof,
					[
						_at(c, u, v, -r, 0.0, top),
						_at(c, u, v, r, 0.0, top),
						_at(c, u, v, ex, side * ey, low),
						_at(c, u, v, -ex, side * ey, low)
					]
				)
			for end: float in [-1.0, 1.0]:
				_roof_piece(
					roof,
					[
						_at(c, u, v, end * r, 0.0, top),
						_at(c, u, v, end * ex, -ey, low),
						_at(c, u, v, end * ex, ey, low)
					]
				)
		Roof.PYRAMIDAL:
			for k in 4:
				var a := box.corner(k, overhang) - c
				var b := box.corner((k + 1) % 4, overhang) - c
				_roof_piece(
					roof,
					[
						_at(c, u, v, 0.0, 0.0, top),
						_at(c, u, v, a.dot(u), a.dot(v), low),
						_at(c, u, v, b.dot(u), b.dot(v), low)
					]
				)
		Roof.SKILLION:
			# High along sy = -high_side * hy, low (the eaves) along sy = high_side * hy.
			var h := func(sy: float) -> float:
				return eaves + rise * (hy - high_side * sy) / (2.0 * hy)
			_roof_piece(
				roof,
				[
					_at(c, u, v, -ex, -ey, h.call(-ey)),
					_at(c, u, v, ex, -ey, h.call(-ey)),
					_at(c, u, v, ex, ey, h.call(ey)),
					_at(c, u, v, -ex, ey, h.call(ey))
				]
			)
			var hs := -high_side * hy
			_end_wall(
				walls,
				rings,
				[
					_at(c, u, v, -hx, hs, eaves),
					_at(c, u, v, hx, hs, eaves),
					_at(c, u, v, hx, hs, top),
					_at(c, u, v, -hx, hs, top)
				],
				v * signf(hs),
				floors
			)
			for end: float in [-1.0, 1.0]:
				_end_wall(
					walls,
					rings,
					[
						_at(c, u, v, end * hx, -hs, eaves),
						_at(c, u, v, end * hx, hs, eaves),
						_at(c, u, v, end * hx, hs, top)
					],
					u * end,
					floors
				)


## A gable or mono-pitch end piece above the eaves (base = its first two points), facing `n2`,
## built only where its base lies on the footprint; it takes the id of the nearest wall.
static func _end_wall(
	walls: Surface, rings: Array[PackedVector2Array], points: Array, n2: Vector2, floors: int
) -> void:
	var p0: Vector3 = points[0]
	var p1: Vector3 = points[1]
	var a := Vector2(p0.x, p0.z)
	var b := Vector2(p1.x, p1.z)
	var mid := (a + b) * 0.5
	var nearest := -1
	var best := ON_RING_M
	var id := 0
	for ring in rings:
		var n := ring.size()
		for k in n:
			var r0 := ring[k]
			var e := (ring[k + 1] if k + 1 < n else ring[0]) - r0
			var t := clampf((mid - r0).dot(e) / maxf(e.length_squared(), 1e-12), 0.0, 1.0)
			var dist := (r0 + e * t).distance_to(mid)
			if dist <= best:
				best = dist
				nearest = id
			id += 1
	if nearest < 0:
		return
	var dir := (b - a).normalized()
	walls.wall_piece(PackedVector3Array(points), a, dir, n2, nearest, a.distance_to(b), floors)


## Flat roof of the footprint polygon (holes cut out), flush with the walls.
static func _flat_polygon(roof: Surface, rings: Array[PackedVector2Array], y: float) -> void:
	var points := PackedVector2Array()
	var tris := PackedInt32Array()
	if rings.size() == 1:
		points = rings[0]
		tris = Geometry2D.triangulate_polygon(points)
	if tris.is_empty():
		var traps := _trapezoids(rings)
		points = traps[0]
		tris = traps[1]
	roof.flat(points, tris, y)


## Hip roof of a convex polygon: one triangle per edge to the apex.
static func _hip_polygon(
	roof: Surface, ring: PackedVector2Array, apex: Vector2, eaves: float, top: float
) -> void:
	var tip := Vector3(apex.x, top, apex.y)
	for k in ring.size():
		var a := ring[k]
		var b := ring[(k + 1) % ring.size()]
		_roof_piece(roof, [tip, Vector3(a.x, eaves, a.y), Vector3(b.x, eaves, b.y)])


## Even-odd trapezoid decomposition of rings (any polygon with holes, also a self-touching one):
## [points, triangle indices].
static func _trapezoids(rings: Array[PackedVector2Array]) -> Array:
	var xs := PackedFloat32Array()
	for ring in rings:
		for q in ring:
			xs.append(q.x)
	xs.sort()
	var points := PackedVector2Array()
	var tris := PackedInt32Array()
	for s in range(xs.size() - 1):
		var x0 := xs[s]
		var x1 := xs[s + 1]
		if x1 - x0 < 1e-5:
			continue
		var xm := (x0 + x1) * 0.5
		var cuts: Array[Vector3] = []
		for ring in rings:
			for k in ring.size():
				var a := ring[k]
				var b := ring[(k + 1) % ring.size()]
				if (a.x < xm) == (b.x < xm):
					continue
				var at := func(x: float) -> float:
					return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)
				cuts.append(Vector3(at.call(xm), at.call(x0), at.call(x1)))
		cuts.sort_custom(func(l: Vector3, r: Vector3) -> bool: return l.x < r.x)
		for k in range(0, cuts.size() - 1, 2):
			var lo := cuts[k]
			var hi := cuts[k + 1]
			var first := points.size()
			points.append_array(
				[Vector2(x0, lo.y), Vector2(x1, lo.z), Vector2(x1, hi.z), Vector2(x0, hi.y)]
			)
			if hi.z - lo.z > 1e-5:
				tris.append_array([first, first + 1, first + 2])
			if hi.y - lo.y > 1e-5:
				tris.append_array([first, first + 2, first + 3])
	return [points, tris]


static func _bounds(walls: Surface, roof: Surface, details: Surface = null) -> AABB:
	var box := AABB()
	var started := false
	for s: Surface in [walls, roof, details]:
		if s == null:
			continue
		for q in s.vertices:
			if not started:
				box = AABB(q, Vector3.ZERO)
				started = true
			else:
				box = box.expand(q)
	return box
