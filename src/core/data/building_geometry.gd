class_name BuildingGeometry
extends Resource
## Real buildings of one tactical layer chunk or of a cut (TASK-193, ADR 0043), written by
## tools/import_map.py --profile=layer --buildings as the sub-resource `buildings` of TacticalChunk.
## Pure data: nothing draws it before TASK-194 .. 198. Points are Vector2(x east, z south) in metres
## from the centre of tile (0, 0) of the layer (or of the cut, RegionBuildings), on the 0.1 m grid.
##
## Building `i`: `ids[i]` is stable over the whole layer (`osm_id * 1024 + kind * 256 + part`,
## kind 0 way, 1 relation, 2 node; part = outer ring index of a multipolygon), so a building that
## crosses a chunk border is stored in each chunk it touches with the same id and consumers dedupe
## by id (`RegionBuildings`, `TacticalLayer.buildings_in`). Its `ring_counts[i]` rings of
## `ring_sizes` vertices in `points` are the outer ring (counter-clockwise seen from above with
## north up) and its holes (clockwise, courtyards); a point structure (a `man_made` node,
## FLAG_POINT) is one ring of one vertex. Tags are ids into data/map/building_tags.tres
## (`BuildingTags`): `types`,
## `materials`, `roof_shapes`, `roof_materials`; `levels` (whole levels), `heights_dm` (decimetres)
## and `roof_colours` (0xRRGGBB); 0 is always untagged / unknown - defaulting is the renderer's job
## (TASK-194 / 196). `flags`: FLAG_*.
##
## Layer chunks store every array in `packed` (the first read of an array after it is set fills
## them all, so loading a chunk for its hex planes costs nothing here; format in
## tools/import_map_buildings.py: magic "BGZ1", uint32 body size, zlib of the counts, the ids, the
## tag columns, the ring counts and sizes, and the points as int32 decimetres, each the step from
## the point before it in the block). `pack()` writes the same format.
## The first decode is thread-safe: `_ensure` and the ring index take `_mutex` (double-checked on
## `_decoded`, which is set only after every array is filled), so the cached resource may be read
## from a worker thread (TASK-194) and the main thread at once; a dense city chunk takes ~150 ms
## to decode, so read those off the main thread. A block that does not decode (truncated, wrong
## sizes) leaves no buildings and `problem()` says so.

const FLAG_PART := 1
const FLAG_POINT := 2
const PACK_MAGIC := "BGZ1"
## The arrays `packed` fills.
const PACKED_FIELDS: Array[StringName] = [
	&"ids",
	&"types",
	&"flags",
	&"levels",
	&"materials",
	&"roof_shapes",
	&"roof_materials",
	&"heights_dm",
	&"roof_colours",
	&"ring_counts",
	&"ring_sizes",
	&"points",
]

@export var ids: PackedInt64Array:
	get:
		_ensure()
		return ids
@export var types: PackedByteArray:
	get:
		_ensure()
		return types
@export var flags: PackedByteArray:
	get:
		_ensure()
		return flags
@export var levels: PackedByteArray:
	get:
		_ensure()
		return levels
@export var materials: PackedByteArray:
	get:
		_ensure()
		return materials
@export var roof_shapes: PackedByteArray:
	get:
		_ensure()
		return roof_shapes
@export var roof_materials: PackedByteArray:
	get:
		_ensure()
		return roof_materials
@export var heights_dm: PackedInt32Array:
	get:
		_ensure()
		return heights_dm
@export var roof_colours: PackedInt32Array:
	get:
		_ensure()
		return roof_colours
@export var ring_counts: PackedInt32Array:
	get:
		_ensure()
		return ring_counts
@export var ring_sizes: PackedInt32Array:
	get:
		_ensure()
		return ring_sizes
@export var points: PackedVector2Array:
	get:
		_ensure()
		return points
## Packed arrays (see the class comment); the arrays are filled when it is set.
@export var packed: PackedByteArray:
	set(value):
		_mutex.lock()
		packed = value
		_pending = value
		_corrupt = false
		_decoded = value.is_empty()
		_mutex.unlock()

## `packed` bytes not decoded yet: a chunk loaded for its hex planes does not pay for its buildings;
## the first read of an array decodes them all (`_ensure`).
var _pending := PackedByteArray()
## True once `_pending` is decoded (or there was nothing to decode); read without the lock.
var _decoded := true
## `packed` did not decode.
var _corrupt := false
var _mutex := Mutex.new()

## First ring of each building and first point of each ring (built on first use).
var _first_ring := PackedInt32Array()
var _first_point := PackedInt32Array()


## With `packed` set, the arrays it fills are not saved again (a binary .res of the chunk would
## otherwise carry them next to `packed`).
func _validate_property(property: Dictionary) -> void:
	if not packed.is_empty() and StringName(property["name"]) in PACKED_FIELDS:
		property["usage"] = property["usage"] & ~PROPERTY_USAGE_STORAGE


func count() -> int:
	return ids.size()


func has_data() -> bool:
	return not ids.is_empty()


func is_point(index: int) -> bool:
	return flags[index] & FLAG_POINT != 0


func is_part(index: int) -> bool:
	return flags[index] & FLAG_PART != 0


## Rings of building `index`: the outer ring first, then its holes.
func rings(index: int) -> Array[PackedVector2Array]:
	_build_index()
	var out: Array[PackedVector2Array] = []
	var ring := _first_ring[index]
	for r in ring_counts[index]:
		var first := _first_point[ring + r]
		out.append(points.slice(first, first + ring_sizes[ring + r]))
	return out


func outer_ring(index: int) -> PackedVector2Array:
	_build_index()
	var first := _first_point[_first_ring[index]]
	return points.slice(first, first + ring_sizes[_first_ring[index]])


## The first vertex of building `index` (the position of a point structure).
func anchor(index: int) -> Vector2:
	_build_index()
	return points[_first_point[_first_ring[index]]]


func bounds(index: int) -> Rect2:
	var outer := outer_ring(index)
	var box := Rect2(outer[0], Vector2.ZERO)
	for p in outer:
		box = box.expand(p)
	return box


## Square metres of the outer ring minus the holes (0 for a point).
func footprint_area(index: int) -> float:
	if is_point(index):
		return 0.0
	var all := rings(index)
	var area := absf(_signed_area(all[0]))
	for r in range(1, all.size()):
		area -= absf(_signed_area(all[r]))
	return area


## Shoelace sum of a ring (x east, z south): negative for a counter-clockwise ring seen from above
## with north up.
static func _signed_area(ring: PackedVector2Array) -> float:
	var sum := 0.0
	var n := ring.size()
	for k in n:
		var a := ring[k - 1] if k > 0 else ring[n - 1]
		var b := ring[k]
		sum += a.x * b.y - b.x * a.y
	return 0.5 * sum


## "" when the arrays agree in length, else what is wrong.
func problem() -> String:
	_ensure()
	if _corrupt:
		return "packed buildings do not decode"
	var n := ids.size()
	for column: Variant in [
		types, flags, levels, materials, roof_shapes, roof_materials, heights_dm, roof_colours
	]:
		if column.size() != n:
			return "building tag arrays differ in length"
	if ring_counts.size() != n:
		return "%d buildings but %d ring counts" % [n, ring_counts.size()]
	return _ring_problem()


func _ring_problem() -> String:
	var rings_total := 0
	for c in ring_counts:
		if c < 1:
			return "a building without a ring"
		rings_total += c
	if ring_sizes.size() != rings_total:
		return "%d rings counted but %d ring sizes" % [rings_total, ring_sizes.size()]
	var points_total := 0
	for s in ring_sizes:
		if s < 1:
			return "an empty ring"
		points_total += s
	if points.size() != points_total:
		return "%d ring vertices but %d points" % [points_total, points.size()]
	return ""


## The packed form of the arrays (the importer's format); empty when `problem()` is not "".
func pack() -> PackedByteArray:
	if problem() != "":
		return PackedByteArray()
	var n := ids.size()
	var body := PackedByteArray()
	body.resize(12)
	body.encode_u32(0, n)
	body.encode_u32(4, ring_sizes.size())
	body.encode_u32(8, points.size())
	body.append_array(ids.to_byte_array())
	for column: PackedByteArray in [types, flags, levels, materials, roof_shapes, roof_materials]:
		body.append_array(column)
	body.append_array(heights_dm.to_byte_array())
	body.append_array(roof_colours.to_byte_array())
	body.append_array(ring_counts.to_byte_array())
	body.append_array(ring_sizes.to_byte_array())
	var xs := PackedInt32Array()
	var zs := PackedInt32Array()
	xs.resize(points.size())
	zs.resize(points.size())
	var px := 0
	var pz := 0
	var all := points
	for k in all.size():
		var x := roundi(all[k].x * 10.0)
		var z := roundi(all[k].y * 10.0)
		xs[k] = x - px
		zs[k] = z - pz
		px = x
		pz = z
	body.append_array(xs.to_byte_array())
	body.append_array(zs.to_byte_array())
	var out := PACK_MAGIC.to_ascii_buffer()
	var size := PackedByteArray()
	size.resize(4)
	size.encode_u32(0, body.size())
	out.append_array(size)
	out.append_array(body.compress(FileAccess.COMPRESSION_DEFLATE))
	return out


func _ensure() -> void:
	if _decoded:
		return
	_mutex.lock()
	if not _decoded:
		if not _pending.is_empty():
			_corrupt = not _unpack(_pending)
		_pending = PackedByteArray()
		_decoded = true
	_mutex.unlock()


func _build_index() -> void:
	_ensure()
	_mutex.lock()
	_fill_index()
	_mutex.unlock()


func _fill_index() -> void:
	if _first_ring.size() == ring_counts.size() and _first_point.size() == ring_sizes.size():
		return
	_first_ring.resize(ring_counts.size())
	var at := 0
	for i in ring_counts.size():
		_first_ring[i] = at
		at += ring_counts[i]
	_first_point.resize(ring_sizes.size())
	at = 0
	for r in ring_sizes.size():
		_first_point[r] = at
		at += ring_sizes[r]


## False when `data` does not decode (the arrays are left as they are).
func _unpack(data: PackedByteArray) -> bool:
	_first_ring = PackedInt32Array()
	_first_point = PackedInt32Array()
	for field in PACKED_FIELDS:
		set(field, null)
	if data.size() < 8 or data.slice(0, 4).get_string_from_ascii() != PACK_MAGIC:
		return false
	var size := data.decode_u32(4)
	var body := data.slice(8).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if body.size() != size or size < 12:
		return false
	var n := body.decode_u32(0)
	var r := body.decode_u32(4)
	var p := body.decode_u32(8)
	if size != 12 + 26 * n + 4 * r + 8 * p:
		return false
	var at := 12
	var new_ids := body.slice(at, at + 8 * n).to_int64_array()
	at += 8 * n
	var columns: Array[PackedByteArray] = []
	for c in 6:
		columns.append(body.slice(at, at + n))
		at += n
	var heights := body.slice(at, at + 4 * n).to_int32_array()
	at += 4 * n
	var colours := body.slice(at, at + 4 * n).to_int32_array()
	at += 4 * n
	var counts := body.slice(at, at + 4 * n).to_int32_array()
	at += 4 * n
	var sizes := body.slice(at, at + 4 * r).to_int32_array()
	at += 4 * r
	var total := 0
	for c in counts:
		total += c
	if total != r:
		return false
	total = 0
	for s in sizes:
		total += s
	if total != p:
		return false
	var xs := body.slice(at, at + 4 * p).to_int32_array()
	var zs := body.slice(at + 4 * p, at + 8 * p).to_int32_array()
	var out := PackedVector2Array()
	out.resize(p)
	var x := 0
	var z := 0
	for k in p:
		x += xs[k]
		z += zs[k]
		out[k] = Vector2(x / 10.0, z / 10.0)
	ids = new_ids
	types = columns[0]
	flags = columns[1]
	levels = columns[2]
	materials = columns[3]
	roof_shapes = columns[4]
	roof_materials = columns[5]
	heights_dm = heights
	roof_colours = colours
	ring_counts = counts
	ring_sizes = sizes
	points = out
	return true
