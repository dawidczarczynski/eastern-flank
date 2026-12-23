class_name RailGeometry
extends Resource
## Real railway lines of a map or of one tactical layer chunk (TASK-305), written by
## tools/import_map.py --railways as a sub-resource `rails` of ImportedMap / TacticalChunk, the
## twin of RoadGeometry. All points are Vector2(x east, z south) in metres from the centre of tile
## (0, 0), one decimal. Null `rails` = a map imported before: RailLines rebuilds the course
## from the hex rail links, which stay the data of the game rules either way.
##
## A line is one track, or the middle of a double track, over any number of OSM ways (how the
## importer joins and pairs them: tools/import_map_rail_lines.py). It is stored as runs of constant
## class, tracks, flags and layer: run `i` is `run_sizes[i]` consecutive vertices of `run_points`,
## `run_ids[i]` names the line and `run_starts[i]` is the index of the run's first vertex in the
## whole line. Consecutive runs share a vertex, so bridges and tunnels start and end exactly where
## OSM has them, and neighbouring chunks share vertices too.
##
## `run_classes`: RailStyle.Kind. `run_tracks`: 1 or 2. `run_flags`: FLAG_*. `run_layers`: the OSM
## `layer` tag (-5..5, 0 = none).
##
## `packed` is the stored form (format in tools/import_map_rail_lines.py: magic "LGZ1", uint32 body
## size, zlib of the run fields and the points as int32 decimetres, each run's first point absolute,
## then steps); setting it fills the arrays.

const FLAG_BRIDGE := 1
const FLAG_TUNNEL := 2
## A track through a building or under a roof, at ground level.
const FLAG_PASSAGE := 4
const FLAG_ELECTRIFIED := 8
const PACK_MAGIC := "LGZ1"
## The run arrays `packed` fills.
const PACKED_FIELDS: Array[StringName] = [
	&"run_ids",
	&"run_starts",
	&"run_sizes",
	&"run_classes",
	&"run_tracks",
	&"run_flags",
	&"run_layers",
	&"run_points",
]

@export var run_ids: PackedInt64Array
@export var run_starts: PackedInt32Array
@export var run_sizes: PackedInt32Array
@export var run_classes: PackedByteArray
@export var run_tracks: PackedByteArray
@export var run_flags: PackedByteArray
@export var run_layers: PackedInt32Array
@export var run_points: PackedVector2Array
@export var packed: PackedByteArray:
	set(value):
		packed = value
		_unpack(value)


## With `packed` set, the arrays it fills are not saved again (as RoadGeometry).
func _validate_property(property: Dictionary) -> void:
	if not packed.is_empty() and StringName(property["name"]) in PACKED_FIELDS:
		property["usage"] = property["usage"] & ~PROPERTY_USAGE_STORAGE


func has_data() -> bool:
	return not run_sizes.is_empty()


func run_count() -> int:
	return run_sizes.size()


## Appends a run. `like` / `index`: the run of another geometry it takes its attributes from.
func add_run(
	like: RailGeometry, index: int, id: int, start: int, points: PackedVector2Array
) -> void:
	run_ids.append(id)
	run_starts.append(start)
	run_sizes.append(points.size())
	run_classes.append(like.run_classes[index])
	run_tracks.append(like.run_tracks[index])
	run_flags.append(like.run_flags[index])
	run_layers.append(like.run_layers[index])
	run_points.append_array(points)


## "" when the arrays agree in length, else what is wrong.
func problem() -> String:
	var runs := run_sizes.size()
	if (
		run_ids.size() != runs
		or run_starts.size() != runs
		or run_classes.size() != runs
		or run_tracks.size() != runs
		or run_flags.size() != runs
		or run_layers.size() != runs
	):
		return "rail run arrays differ in length"
	var vertices := 0
	for size in run_sizes:
		vertices += size
	if run_points.size() != vertices:
		return "%d rail run vertices but %d points" % [vertices, run_points.size()]
	return ""


func _unpack(data: PackedByteArray) -> void:
	if data.size() < 8 or data.slice(0, 4).get_string_from_ascii() != PACK_MAGIC:
		return
	var size := data.decode_u32(4)
	if size < 8:
		return
	var body := data.slice(8).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if body.size() != size:
		return
	var n := body.decode_u32(0)
	var total := body.decode_u32(4)
	if size != 8 + n * 20 + total * 8:
		return
	var sizes := body.slice(8 + 12 * n, 8 + 16 * n).to_int32_array()
	var vertices := 0
	for count in sizes:
		vertices += count
	if vertices != total:
		return
	run_ids = body.slice(8, 8 + 8 * n).to_int64_array()
	run_starts = body.slice(8 + 8 * n, 8 + 12 * n).to_int32_array()
	run_sizes = sizes
	run_classes = body.slice(8 + 16 * n, 8 + 17 * n)
	run_tracks = body.slice(8 + 17 * n, 8 + 18 * n)
	run_flags = body.slice(8 + 18 * n, 8 + 19 * n)
	var layers := PackedInt32Array()
	for layer in body.slice(8 + 19 * n, 8 + 20 * n):
		layers.append(layer - 5)
	run_layers = layers
	var at := 8 + 20 * n
	var xs := body.slice(at, at + 4 * total).to_int32_array()
	var zs := body.slice(at + 4 * total, at + 8 * total).to_int32_array()
	var points := PackedVector2Array()
	points.resize(total)
	var k := 0
	for count in sizes:
		var x := 0
		var z := 0
		for _j in count:
			x += xs[k]
			z += zs[k]
			points[k] = Vector2(x / 10.0, z / 10.0)
			k += 1
	run_points = points
