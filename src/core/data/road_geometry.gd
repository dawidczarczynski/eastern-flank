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

enum WidthSource { CLASS_DEFAULT = 0, TAG = 1, LANES = 2 }

const FLAG_BRIDGE := 1
const FLAG_TUNNEL := 2
const FLAG_ONEWAY := 4

@export var run_way_ids: PackedInt64Array
@export var run_starts: PackedInt32Array
@export var run_sizes: PackedInt32Array
@export var run_classes: PackedInt32Array
@export var run_surfaces: PackedInt32Array
@export var run_widths: PackedFloat32Array
@export var run_width_sources: PackedByteArray
@export var run_flags: PackedInt32Array
@export var run_layers: PackedInt32Array
@export var run_points: PackedVector2Array


func has_data() -> bool:
	return not run_sizes.is_empty()


func run_count() -> int:
	return run_sizes.size()


## Vertices of run `index`.
func run_polyline(index: int) -> PackedVector2Array:
	var first := _sum(run_sizes, index)
	return run_points.slice(first, first + run_sizes[index])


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


static func _sum(sizes: PackedInt32Array, count: int) -> int:
	var total := 0
	for i in count:
		total += sizes[i]
	return total
