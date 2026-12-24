class_name TownData
extends Resource
## The town ground of one tactical layer chunk (TASK-274a, ADR 0048), written by
## tools/import_map.py --profile=layer --town-ground-only. Look only: no game rule reads it.
## Coordinates are metres from the centre of the layer's tile (0, 0) (x east, z south).
##
## `raster`: a TownGroundRules.Ground per 4 m cell and a TownGroundRules.Zone per 32 m cell, in the
## 256 m blocks that hold a settlement (block (0, 0) starts at `grid_origin`, row 0 north). Each
## block is in exactly one chunk. Stored as separately compressed segments of 8 x 8 blocks, so a
## reader pays only for what it touches: "TGZ1", uint32 segments, per segment int32 x, int32 y,
## uint32 blocks, uint32 size; then the zlib segments (uint8 x, y per block, all class planes, all
## zone planes). `areas`: the OSM area polygons on those blocks, "TGA1" (the layout of
## BuildingGeometry's block with a kind and a surface per polygon). A polygon on a chunk border is
## in each chunk with the same id.
##
## Loading a chunk decodes nothing; the first read of a block or an area array does, behind a
## mutex, so worker threads may share the cached chunk. Data that does not decode leaves no ground
## there and `problem()` says so.

enum Settlement { NONE, VILLAGE, LARGE_VILLAGE, TOWN, CITY }

const RASTER_MAGIC := "TGZ1"
const AREAS_MAGIC := "TGA1"
const CELL_M := 4.0
const ZONE_M := 32.0
const BLOCK_M := 256.0
## Cells per block side.
const BLOCK_CELLS := 64
const BLOCK_ZONES := 8
const SEGMENT_BLOCKS := 8
const CLASS_BYTES := BLOCK_CELLS * BLOCK_CELLS
const ZONE_BYTES := BLOCK_ZONES * BLOCK_ZONES

@export var grid_origin: Vector2
@export var raster: PackedByteArray:
	set(value):
		_mutex.lock()
		raster = value
		_indexed = false
		_mutex.unlock()
@export var areas: PackedByteArray:
	set(value):
		_mutex.lock()
		areas = value
		_areas_decoded = false
		_mutex.unlock()
## OSM way ids (sorted) of the cycle paths near this chunk: match with RoadGeometry.run_way_ids.
@export var cycle_way_ids: PackedInt64Array
## One row per settlement whose centre lies in this chunk: Settlement, centre, built-up hectares.
@export var settlement_kinds: PackedByteArray
@export var settlement_centres: PackedVector2Array
@export var settlement_hectares: PackedFloat32Array

## Area polygons, decoded on first use: `area_ring_counts[i]` rings (the outer one first,
## counter-clockwise seen from above, then holes) of `area_ring_sizes` vertices in `area_points`.
var area_ids: PackedInt64Array:
	get:
		_ensure_areas()
		return area_ids
## Indices into TownGroundRules.area_tags / surfaces.
var area_kinds: PackedByteArray:
	get:
		_ensure_areas()
		return area_kinds
var area_surfaces: PackedByteArray:
	get:
		_ensure_areas()
		return area_surfaces
var area_ring_counts: PackedInt32Array:
	get:
		_ensure_areas()
		return area_ring_counts
var area_ring_sizes: PackedInt32Array:
	get:
		_ensure_areas()
		return area_ring_sizes
var area_points: PackedVector2Array:
	get:
		_ensure_areas()
		return area_points

var _mutex := Mutex.new()
var _indexed := false
var _areas_decoded := false
var _raster_problem := ""
var _areas_problem := ""
## Segment (Vector2i) -> Vector3i(first byte, size, blocks) in `raster`.
var _segments: Dictionary = {}
## Segment -> decoded bytes; block (Vector2i) -> its index in them.
var _bodies: Dictionary = {}
var _slots: Dictionary = {}


## "" when the stored data is consistent, else what is wrong. The raster's index is checked and the
## segments read so far; `check_all()` decodes everything.
func problem() -> String:
	_ensure_index()
	if _raster_problem != "":
		return _raster_problem
	if (
		settlement_kinds.size() != settlement_centres.size()
		or settlement_kinds.size() != settlement_hectares.size()
	):
		return "settlement arrays differ in length"
	if areas.is_empty():
		return ""
	if areas.size() < 8 or areas.slice(0, 4).get_string_from_ascii() != AREAS_MAGIC:
		return "packed town areas do not decode"
	return _areas_problem


## `problem()` after decoding every segment and the areas (tools and tests).
func check_all() -> String:
	_ensure_index()
	for segment: Vector2i in _segments:
		_body(segment)
	_ensure_areas()
	return problem()


## The blocks with town ground, in the grid of the layer.
func blocks() -> Array[Vector2i]:
	_ensure_index()
	var out: Array[Vector2i] = []
	for segment: Vector2i in _segments:
		_body(segment)
	_mutex.lock()
	out.assign(_slots.keys())
	_mutex.unlock()
	return out


## The blocks with town ground inside `range_blocks` (decodes only the segments it touches).
func blocks_in(range_blocks: Rect2i) -> Array[Vector2i]:
	_ensure_index()
	var out: Array[Vector2i] = []
	for segment: Vector2i in _segments:
		var first := segment * SEGMENT_BLOCKS
		if not range_blocks.intersects(Rect2i(first, Vector2i.ONE * SEGMENT_BLOCKS)):
			continue
		var body := _body(segment)
		for i in (_segments[segment] as Vector3i).z if not body.is_empty() else 0:
			var block := first + Vector2i(body[2 * i], body[2 * i + 1])
			if range_blocks.has_point(block):
				out.append(block)
	return out


## The 64 x 64 ground classes of a block (row 0 north); empty for a block without town ground.
func block_classes(block: Vector2i) -> PackedByteArray:
	var segment := segment_of(block)
	var body := _body(segment)
	var slot := _slot(block)
	if slot < 0:
		return PackedByteArray()
	var first := 2 * (_segments[segment] as Vector3i).z + CLASS_BYTES * slot
	return body.slice(first, first + CLASS_BYTES)


## The 8 x 8 zones of a block (row 0 north); empty for a block without town ground.
func block_zones(block: Vector2i) -> PackedByteArray:
	var segment := segment_of(block)
	var body := _body(segment)
	var slot := _slot(block)
	if slot < 0:
		return PackedByteArray()
	var first := (2 + CLASS_BYTES) * (_segments[segment] as Vector3i).z + ZONE_BYTES * slot
	return body.slice(first, first + ZONE_BYTES)


static func segment_of(block: Vector2i) -> Vector2i:
	return Vector2i(
		floori(float(block.x) / SEGMENT_BLOCKS), floori(float(block.y) / SEGMENT_BLOCKS)
	)


func area_count() -> int:
	return area_ids.size()


## Reads the raster's index: where each segment lies.
func _ensure_index() -> void:
	if _indexed:
		return
	_mutex.lock()
	if not _indexed:
		_segments = {}
		_bodies = {}
		_slots = {}
		_raster_problem = "" if raster.is_empty() else _read_index()
		if _raster_problem != "":
			_segments = {}
		_indexed = true
	_mutex.unlock()


func _read_index() -> String:
	const BAD := "packed town ground does not decode"
	if raster.size() < 8 or raster.slice(0, 4).get_string_from_ascii() != RASTER_MAGIC:
		return BAD
	var count := raster.decode_u32(4)
	var at := 8 + 16 * count
	if at > raster.size():
		return BAD
	for k in count:
		var entry := 8 + 16 * k
		var size := raster.decode_u32(entry + 12)
		_segments[Vector2i(raster.decode_s32(entry), raster.decode_s32(entry + 4))] = Vector3i(
			at, size, raster.decode_u32(entry + 8)
		)
		at += size
	return "" if at == raster.size() else BAD


## The decoded bytes of a segment (decoded on first use); empty when there is none or it is bad.
func _body(segment: Vector2i) -> PackedByteArray:
	_ensure_index()
	if not _segments.has(segment):
		return PackedByteArray()
	_mutex.lock()
	if not _bodies.has(segment):
		var place: Vector3i = _segments[segment]
		var size := place.z * (2 + CLASS_BYTES + ZONE_BYTES)
		var body := raster.slice(place.x, place.x + place.y).decompress(
			size, FileAccess.COMPRESSION_DEFLATE
		)
		if body.size() != size:
			_raster_problem = "town ground segment %s does not decode" % segment
			body = PackedByteArray()
		for i in place.z if not body.is_empty() else 0:
			_slots[segment * SEGMENT_BLOCKS + Vector2i(body[2 * i], body[2 * i + 1])] = i
		_bodies[segment] = body
	var found: PackedByteArray = _bodies[segment]
	_mutex.unlock()
	return found


## Index of a block in its decoded segment (read `_body` first), -1 when it has no town ground.
func _slot(block: Vector2i) -> int:
	_mutex.lock()
	var slot: int = _slots.get(block, -1)
	_mutex.unlock()
	return slot


func _ensure_areas() -> void:
	if _areas_decoded:
		return
	_mutex.lock()
	if not _areas_decoded:
		_areas_problem = ""
		if not areas.is_empty() and not _read_areas():
			_areas_problem = "packed town areas do not decode"
		_areas_decoded = true
	_mutex.unlock()


## Fills the area arrays from `areas`; false (arrays as they were) when it does not decode.
func _read_areas() -> bool:
	if areas.size() < 8 or areas.slice(0, 4).get_string_from_ascii() != AREAS_MAGIC:
		return false
	var size := areas.decode_u32(4)
	var body := areas.slice(8).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if body.size() != size or size < 12:
		return false
	var n := body.decode_u32(0)
	var r := body.decode_u32(4)
	var p := body.decode_u32(8)
	if size != 12 + 14 * n + 4 * r + 8 * p:
		return false
	var at := 12 + 8 * n
	var ids := body.slice(12, at).to_int64_array()
	var kinds := body.slice(at, at + n)
	var surfaces := body.slice(at + n, at + 2 * n)
	at += 2 * n
	var counts := body.slice(at, at + 4 * n).to_int32_array()
	at += 4 * n
	var sizes := body.slice(at, at + 4 * r).to_int32_array()
	at += 4 * r
	var rings := 0
	for c in counts:
		rings += c
	var total := 0
	for s in sizes:
		total += s
	if rings != r or total != p:
		return false
	var xs := body.slice(at, at + 4 * p).to_int32_array()
	var zs := body.slice(at + 4 * p, at + 8 * p).to_int32_array()
	var points := PackedVector2Array()
	points.resize(p)
	var x := 0
	var z := 0
	for k in p:
		x += xs[k]
		z += zs[k]
		points[k] = Vector2(x / 10.0, z / 10.0)
	area_ids = ids
	area_kinds = kinds
	area_surfaces = surfaces
	area_ring_counts = counts
	area_ring_sizes = sizes
	area_points = points
	return true
