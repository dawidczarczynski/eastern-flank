class_name WaterGeometry
extends Resource
## Real water geometry of a map or of one tactical layer chunk (TASK-223b, ADR 0034), written by
## tools/import_map.py --water as a sub-resource `water` of ImportedMap / TacticalChunk. Pure data,
## nothing reads it before TASK-223c. All points are Vector2(x east, z south) in metres from the
## centre of tile (0, 0) (the frame of ImportedMap.sample), one decimal.
##
## Reaches (rivers, canals, named or >= 2 m streams and ditches): a run of `reach_sizes[i]` vertices
## in `reach_points` (and `reach_widths`, `reach_width_sources`), **in flow order (downstream)**, as
## OSM draws the way. `reach_ids[i]` is the id of the whole reach; in a layer chunk only the runs
## that touch the chunk are stored and `reach_starts[i]` is the index of the run's first vertex in
## the whole reach, so neighbouring chunks share vertices and `reach_polyline` of the merged runs
## (`merged_reach`) rebuilds it. `reach_classes`: CLASS_*. `reach_flags`: FLAG_*.
## `reach_width_sources`: WIDTH_FROM_* (metres of water width per vertex).
##
## Polygons (lakes, ponds, river areas): `polygon_ring_counts[i]` rings (the first is the outer
## ring, the rest are islands) of `ring_sizes` vertices in `ring_points`; the water is on the left
## of every edge seen north up (outer rings counter-clockwise, holes clockwise). `polygon_levels` is
## the water level in metres above sea level, `polygon_level_sources` LEVEL_*.
##
## Bridges and fords: `*_way_ids` are OSM way ids (0 = unknown), `*_positions` the midpoint,
## `*_lengths` the length along the way in metres (a ford node has 0).
##
## Layer chunks store the vertex arrays (`reach_sizes`, `reach_points`, `reach_widths`,
## `reach_width_sources`, `ring_sizes`, `ring_points`) in `packed` instead of text: setting it
## fills them (format in tools/import_map_water.py `pack_geometry`: magic "WGZ1", uint32 body size,
## zlib of the sizes, the points as int32 decimetres – each line's first point absolute, then
## steps – the widths and their sources).

enum ReachClass { STREAM = 0, DITCH = 1, RIVER = 2, CANAL = 3 }
enum WidthSource { CLASS_DEFAULT = 0, TAG = 1, POLYGON = 2 }
enum PolygonKind { STILL = 0, RIVER = 1 }
enum LevelSource { NONE = 0, TAG = 1, DEM = 2 }
enum BridgeKind { ROAD = 0, RAIL = 1 }

const FLAG_INTERMITTENT := 1
const PACK_MAGIC := "WGZ1"
## The vertex arrays `packed` fills.
const PACKED_FIELDS: Array[StringName] = [
	&"reach_sizes",
	&"reach_points",
	&"reach_widths",
	&"reach_width_sources",
	&"ring_sizes",
	&"ring_points",
]

@export var reach_ids: PackedInt32Array
@export var reach_starts: PackedInt32Array
@export var reach_sizes: PackedInt32Array
@export var reach_classes: PackedInt32Array
@export var reach_flags: PackedInt32Array
@export var reach_names: PackedStringArray
@export var reach_points: PackedVector2Array
@export var reach_widths: PackedFloat32Array
@export var reach_width_sources: PackedByteArray

@export var polygon_ids: PackedInt32Array
@export var polygon_kinds: PackedInt32Array
@export var polygon_levels: PackedFloat32Array
@export var polygon_level_sources: PackedByteArray
@export var polygon_ring_counts: PackedInt32Array
@export var ring_sizes: PackedInt32Array
@export var ring_points: PackedVector2Array

@export var bridge_way_ids: PackedInt64Array
@export var bridge_kinds: PackedInt32Array
@export var bridge_positions: PackedVector2Array
@export var bridge_lengths: PackedFloat32Array

@export var ford_way_ids: PackedInt64Array
@export var ford_positions: PackedVector2Array
@export var ford_lengths: PackedFloat32Array
## Packed vertex arrays (see the class comment); the arrays are filled when it is set.
@export var packed: PackedByteArray:
	set(value):
		packed = value
		_unpack(value)


## With `packed` set, the arrays it fills are not saved again (a binary .res of the chunk would
## otherwise carry them unpacked next to `packed`).
func _validate_property(property: Dictionary) -> void:
	if not packed.is_empty() and StringName(property["name"]) in PACKED_FIELDS:
		property["usage"] = property["usage"] & ~PROPERTY_USAGE_STORAGE


func has_data() -> bool:
	return not (
		reach_sizes.is_empty()
		and polygon_ring_counts.is_empty()
		and bridge_positions.is_empty()
		and ford_positions.is_empty()
	)


func reach_count() -> int:
	return reach_sizes.size()


## Vertices of run `index` in flow order.
func reach_polyline(index: int) -> PackedVector2Array:
	var first := _sum(reach_sizes, index)
	return reach_points.slice(first, first + reach_sizes[index])


## Water widths (metres) of the vertices of run `index`.
func reach_run_widths(index: int) -> PackedFloat32Array:
	var first := _sum(reach_sizes, index)
	return reach_widths.slice(first, first + reach_sizes[index])


func reach_run_width_sources(index: int) -> PackedByteArray:
	var first := _sum(reach_sizes, index)
	return reach_width_sources.slice(first, first + reach_sizes[index])


## The whole reach `reach_id` from its runs, as vertices in flow order (runs of layer chunks overlap
## on shared vertices); empty when there is no such reach.
func merged_reach(reach_id: int) -> PackedVector2Array:
	var by_vertex := {}
	for i in reach_count():
		if reach_ids[i] != reach_id:
			continue
		var line := reach_polyline(i)
		for k in line.size():
			by_vertex[reach_starts[i] + k] = line[k]
	var order := by_vertex.keys()
	order.sort()
	var merged := PackedVector2Array()
	for key: int in order:
		merged.append(by_vertex[key])
	return merged


func polygon_count() -> int:
	return polygon_ring_counts.size()


## Rings of polygon `index`: the outer ring first, then its islands.
func polygon_rings(index: int) -> Array[PackedVector2Array]:
	var ring := _sum(polygon_ring_counts, index)
	var first_point := _sum_range(ring_sizes, 0, ring)
	var rings: Array[PackedVector2Array] = []
	for r in polygon_ring_counts[index]:
		var size := ring_sizes[ring + r]
		rings.append(ring_points.slice(first_point, first_point + size))
		first_point += size
	return rings


func bridge_count() -> int:
	return bridge_positions.size()


func ford_count() -> int:
	return ford_positions.size()


## "" when the arrays agree in length, else what is wrong.
func problem() -> String:
	var found := _reach_problem()
	if found == "":
		found = _polygon_problem()
	if found == "":
		found = _crossing_problem()
	return found


func _reach_problem() -> String:
	var reaches := reach_sizes.size()
	if (
		reach_ids.size() != reaches
		or reach_starts.size() != reaches
		or reach_classes.size() != reaches
		or reach_flags.size() != reaches
		or reach_names.size() != reaches
	):
		return "reach arrays differ in length"
	var vertices := _sum(reach_sizes, reaches)
	if (
		reach_points.size() != vertices
		or reach_widths.size() != vertices
		or reach_width_sources.size() != vertices
	):
		return "%d reach vertices but %d points" % [vertices, reach_points.size()]
	return ""


func _polygon_problem() -> String:
	var polygons := polygon_ring_counts.size()
	if (
		polygon_ids.size() != polygons
		or polygon_kinds.size() != polygons
		or polygon_levels.size() != polygons
		or polygon_level_sources.size() != polygons
	):
		return "polygon arrays differ in length"
	if ring_sizes.size() != _sum(polygon_ring_counts, polygons):
		return "ring count does not match the polygons"
	if ring_points.size() != _sum(ring_sizes, ring_sizes.size()):
		return "ring points do not match the ring sizes"
	return ""


func _crossing_problem() -> String:
	var bridges := bridge_positions.size()
	if (
		bridge_way_ids.size() != bridges
		or bridge_kinds.size() != bridges
		or bridge_lengths.size() != bridges
	):
		return "bridge arrays differ in length"
	var fords := ford_positions.size()
	if ford_way_ids.size() != fords or ford_lengths.size() != fords:
		return "ford arrays differ in length"
	return ""


static func _sum(sizes: PackedInt32Array, count: int) -> int:
	return _sum_range(sizes, 0, count)


static func _sum_range(sizes: PackedInt32Array, from: int, to: int) -> int:
	var total := 0
	for i in range(from, to):
		total += sizes[i]
	return total


func _unpack(data: PackedByteArray) -> void:
	if data.size() < 8 or data.slice(0, 4).get_string_from_ascii() != PACK_MAGIC:
		return
	var size := data.decode_u32(4)
	var body := data.slice(8).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if body.size() != size or size < 16:
		return
	var reaches := body.decode_u32(0)
	var reach_total := body.decode_u32(4)
	var rings := body.decode_u32(8)
	var ring_total := body.decode_u32(12)
	if size != 16 + 4 * (reaches + rings) + 13 * reach_total + 8 * ring_total:
		return
	var at := 16
	var sizes := body.slice(at, at + 4 * reaches).to_int32_array()
	at += 4 * reaches
	var ring_counts := body.slice(at, at + 4 * rings).to_int32_array()
	at += 4 * rings
	if _total(sizes) != reach_total or _total(ring_counts) != ring_total:
		return
	var points := _points(body, at, sizes, reach_total)
	at += 8 * reach_total
	var widths := body.slice(at, at + 4 * reach_total).to_float32_array()
	at += 4 * reach_total
	var sources := body.slice(at, at + reach_total)
	at += reach_total
	reach_sizes = sizes
	reach_points = points
	reach_widths = widths
	reach_width_sources = sources
	ring_sizes = ring_counts
	ring_points = _points(body, at, ring_counts, ring_total)


## `total` points of lines of `sizes` from int32 x then int32 z decimetres at `at` of `body`.
static func _points(
	body: PackedByteArray, at: int, sizes: PackedInt32Array, total: int
) -> PackedVector2Array:
	var xs := body.slice(at, at + 4 * total).to_int32_array()
	var zs := body.slice(at + 4 * total, at + 8 * total).to_int32_array()
	var out := PackedVector2Array()
	out.resize(total)
	var k := 0
	for size in sizes:
		var x := 0
		var z := 0
		for j in size:
			x = xs[k] if j == 0 else x + xs[k]
			z = zs[k] if j == 0 else z + zs[k]
			out[k] = Vector2(x / 10.0, z / 10.0)
			k += 1
	return out


static func _total(sizes: PackedInt32Array) -> int:
	var total := 0
	for size in sizes:
		total += size
	return total
