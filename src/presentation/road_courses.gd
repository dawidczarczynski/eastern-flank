class_name RoadCourses
extends RefCounted
## The courses of a map's real roads (RoadCurves, bend radius per class from the data) and how wide
## they are drawn (RoadDrawnWidths, TASK-314), made together once per grid: on a worker while the
## battle loads (`start`, `take`) or on the first ask (`of`, which then gathers the grid's
## buildings: the widths keep off them). Read them through RoadRibbons.courses / widths.

static var _made: RoadCourses

## Per run its polyline, metres.
var lines: Array[PackedVector2Array] = []
var widths: RoadDrawnWidths
## What they were made of: another grid, new roads or buildings make them again.
var _grid := 0
var _roads := -1
var _buildings := false


## The courses of `grid`. Main thread.
static func of(grid: HexGrid) -> RoadCourses:
	if not _is_made(grid):
		_keep(grid, _make(grid, RoadRibbons.styles()))
	return _made


## Starts the courses of `grid` on a worker; null: made already, or no real roads. Main thread;
## until `take` nothing else may ask for them or the grid's buildings. The grid's sources are
## opened here: the worker reads no tactical layer.
static func start(grid: HexGrid, threads := true) -> WorkerJob:
	if not RoadRibbons.active(grid) or _is_made(grid):
		return null
	grid.open_buildings()
	# Loaded here for BuildingFootprints: a first load() inside a worker waits on the pool, behind
	# the ground textures being packed (it held this job for 8.7 s).
	BuildingTags.shipped()
	return WorkerJob.start(_make.bind(grid, RoadRibbons.styles()), threads, "Road courses")


## Takes over what `start` made for `grid` (waits for it). Main thread.
static func take(grid: HexGrid, job: WorkerJob) -> void:
	_keep(grid, job.result())


static func _is_made(grid: HexGrid) -> bool:
	return (
		_made != null
		and _made._grid == grid.get_instance_id()
		and _made._roads == grid.roads_version()
		and _made._buildings == grid.may_have_buildings()
	)


## Any thread.
static func _make(grid: HexGrid, rules: RoadStyles) -> RoadCourses:
	var roads := grid.roads()
	var radii := PackedFloat32Array()
	for i in roads.run_count():
		radii.append(rules.curve_radius_m(roads.run_style(i)))
	var nodes := {}
	var out := RoadCourses.new()
	out.lines = RoadCurves.smooth_runs(roads, radii, nodes)
	var houses := BuildingFootprints.new(grid.buildings())
	out.widths = RoadDrawnWidths.make(roads, out.lines, nodes, rules, houses)
	return out


## Published as one object, whole.
static func _keep(grid: HexGrid, made: RoadCourses) -> void:
	made._grid = grid.get_instance_id()
	made._roads = grid.roads_version()
	made._buildings = grid.may_have_buildings()
	_made = made
