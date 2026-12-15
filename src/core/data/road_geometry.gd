class_name RoadGeometry
extends Resource
## Real road geometry of a map or of one tactical layer chunk (TASK-202), written by
## tools/import_map.py as a sub-resource `roads` of ImportedMap / TacticalChunk, like WaterGeometry
## for the water. All points are Vector2(x east, z south) in metres from the centre of tile (0, 0)
## (the frame of ImportedMap.sample), one decimal. Null `roads` = old data: readers keep the hex
## road ribbon.
##
## A run is `run_sizes[i]` consecutive vertices of `run_points` of one OSM way, in the order the
## way is drawn (a oneway=-1 way is reversed, so oneway runs go along the traffic). Junctions are
## the shared OSM nodes: vertices of two runs at the same point. `run_way_ids[i]` is the OSM way
## id; in a layer chunk only the runs that touch the chunk are stored and `run_starts[i]` is the
## index of the run's first vertex in the whole way, so neighbouring chunks share vertices and
## `merged_way` of their runs rebuilds the way.
##
## `run_classes` / `run_surfaces`: the OSM class id and surface id of RoadStyles (0 = unknown, a
## surface of 0 = no tag, the class default applies). `run_widths`: carriageway width in metres and
## `run_width_sources` where it came from (WidthSource); a CLASS_DEFAULT width is the importer's
## copy of data/visuals/road_styles.tres, use `run_width_m` to read the current data value.
## `run_flags`: FLAG_*. `run_layers`: the OSM `layer` tag (-5..5, 0 = none).
##
## Layer chunks store the runs in `packed` instead of the text arrays (a third of the size): setting
## it fills the arrays (format in tools/import_map_roads.py: magic "RGZ1", uint32 body size, zlib of
## the run fields and the points as int32 decimetres, each run's first point absolute, then steps).

enum WidthSource { CLASS_DEFAULT = 0, TAG = 1, LANES = 2 }

const FLAG_BRIDGE := 1
const FLAG_TUNNEL := 2
const FLAG_ONEWAY := 4
const PACK_MAGIC := "RGZ1"
## The run arrays `packed` fills.
const PACKED_FIELDS: Array[StringName] = [
	&"run_way_ids",
	&"run_starts",
	&"run_sizes",
	&"run_classes",
	&"run_surfaces",
	&"run_widths",
	&"run_width_sources",
	&"run_flags",
	&"run_layers",
	&"run_points",
]

@export var run_way_ids: PackedInt64Array
@export var run_starts: PackedInt32Array
@export var run_sizes: PackedInt32Array:
	set(value):
		run_sizes = value
		_first_lock.lock()
		_first = PackedInt32Array()
		_first_lock.unlock()
@export var run_classes: PackedInt32Array
@export var run_surfaces: PackedInt32Array
@export var run_widths: PackedFloat32Array
@export var run_width_sources: PackedByteArray
@export var run_flags: PackedInt32Array
@export var run_layers: PackedInt32Array
@export var run_points: PackedVector2Array
## Packed run arrays (see the class comment); the arrays are filled when it is set.
@export var packed: PackedByteArray:
	set(value):
		packed = value
		_unpack(value)

var _first := PackedInt32Array()
var _first_lock := Mutex.new()


## With `packed` set, the arrays it fills are not saved again (a binary .res of the chunk would
## otherwise carry them unpacked next to `packed`).
func _validate_property(property: Dictionary) -> void:
	if not packed.is_empty() and StringName(property["name"]) in PACKED_FIELDS:
		property["usage"] = property["usage"] & ~PROPERTY_USAGE_STORAGE


func has_data() -> bool:
	return not run_sizes.is_empty()


func run_count() -> int:
	return run_sizes.size()


## Vertices of run `index`.
func run_polyline(index: int) -> PackedVector2Array:
	var first := _first_vertices()[index]
	return run_points.slice(first, first + run_sizes[index])


## Index in `run_points` of each run's first vertex, plus the total at the end. Kept between reads
## (summing the sizes before a run on every read made a loop over a city's ~36 000 runs take
## 30 s); rebuilt when the run or vertex count changed. Runs are read from worker threads too.
func _first_vertices() -> PackedInt32Array:
	_first_lock.lock()
	if _first.size() != run_sizes.size() + 1 or _first[-1] != run_points.size():
		_first.resize(run_sizes.size() + 1)
		var total := 0
		for i in run_sizes.size():
			_first[i] = total
			total += run_sizes[i]
		_first[-1] = total
	var result := _first
	_first_lock.unlock()
	return result


## Style byte (RoadStyles.make_style) of run `index`: class id and the tagged surface id.
func run_style(index: int) -> int:
	return RoadStyles.make_style(run_classes[index], run_surfaces[index])


## Carriageway width in metres of run `index`: the tagged width or lanes x 3.5 m of the data, else
## the class default from `styles` (data/visuals/road_styles.tres).
func run_width_m(index: int, styles: RoadStyles) -> float:
	if run_width_sources[index] == WidthSource.CLASS_DEFAULT:
		return styles.width_m(run_style(index))
	return run_widths[index]


func run_has_flag(index: int, flag: int) -> bool:
	return (run_flags[index] & flag) != 0


## The whole way `way_id` from its runs, as vertices in way order (runs of layer chunks overlap on
## shared vertices); empty when there is no such way. A way that leaves and re-enters a cut leaves
## gaps that are closed, use the runs when that matters.
func merged_way(way_id: int) -> PackedVector2Array:
	var by_vertex := {}
	for i in run_count():
		if run_way_ids[i] != way_id:
			continue
		var line := run_polyline(i)
		for k in line.size():
			by_vertex[run_starts[i] + k] = line[k]
	var order := by_vertex.keys()
	order.sort()
	var merged := PackedVector2Array()
	for key: int in order:
		merged.append(by_vertex[key])
	return merged


## "" when the arrays agree in length, else what is wrong.
func problem() -> String:
	var runs := run_sizes.size()
	if (
		run_way_ids.size() != runs
		or run_starts.size() != runs
		or run_classes.size() != runs
		or run_surfaces.size() != runs
		or run_widths.size() != runs
		or run_width_sources.size() != runs
		or run_flags.size() != runs
		or run_layers.size() != runs
	):
		return "road run arrays differ in length"
	var vertices := _sum(run_sizes, runs)
	if run_points.size() != vertices:
		return "%d road run vertices but %d points" % [vertices, run_points.size()]
	return ""


func _unpack(data: PackedByteArray) -> void:
	if data.size() < 8 or data.slice(0, 4).get_string_from_ascii() != PACK_MAGIC:
		return
	var size := data.decode_u32(4)
	var body := data.slice(8).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if body.size() != size or size < 8:
		return
	var n := body.decode_u32(0)
	var total := body.decode_u32(4)
	if size != 8 + n * 25 + total * 8:
		return
	var at := 8
	run_way_ids = body.slice(at, at + 8 * n).to_int64_array()
	at += 8 * n
	run_starts = body.slice(at, at + 4 * n).to_int32_array()
	at += 4 * n
	run_sizes = body.slice(at, at + 4 * n).to_int32_array()
	at += 4 * n
	if _sum(run_sizes, n) != total:
		run_way_ids = PackedInt64Array()
		run_starts = PackedInt32Array()
		run_sizes = PackedInt32Array()
		return
	run_widths = body.slice(at, at + 4 * n).to_float32_array()
	at += 4 * n
	run_classes = _ints(body.slice(at, at + n), 0)
	at += n
	run_surfaces = _ints(body.slice(at, at + n), 0)
	at += n
	run_width_sources = body.slice(at, at + n)
	at += n
	run_flags = _ints(body.slice(at, at + n), 0)
	at += n
	run_layers = _ints(body.slice(at, at + n), -5)
	at += n
	var xs := body.slice(at, at + 4 * total).to_int32_array()
	at += 4 * total
	var zs := body.slice(at, at + 4 * total).to_int32_array()
	var points := PackedVector2Array()
	points.resize(total)
	var k := 0
	for i in n:
		var x := 0
		var z := 0
		for j in run_sizes[i]:
			x = xs[k] if j == 0 else x + xs[k]
			z = zs[k] if j == 0 else z + zs[k]
			points[k] = Vector2(x / 10.0, z / 10.0)
			k += 1
	run_points = points


static func _ints(bytes: PackedByteArray, offset: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(bytes.size())
	for i in bytes.size():
		out[i] = bytes[i] + offset
	return out


static func _sum(sizes: PackedInt32Array, count: int) -> int:
	var total := 0
	for i in count:
		total += sizes[i]
	return total
