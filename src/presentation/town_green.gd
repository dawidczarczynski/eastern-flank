class_name TownGreen
extends RefCounted
## The worker jobs behind the plants and places of the towns (TASK-274c) while MapView builds:
## first the byte maps (TownGreenMap: the tree planners ask it), then, once the raised roads are
## solved, the places and the street trees and hedges (TownStreetGreen). The streets take longest:
## the build only needs how many trees they may hold (`take_capacity`) and joins the lines at its
## end (`take_streets`). MapView owns it for one build; main thread.

const PIECES_PER_PART := 32
## Threads the streets leave free (TASK-313): the build waits for short jobs (the shrub masks, the
## far ground) while the streets, needed last, would hold every thread for seconds.
const SPARED_THREADS := 2

var map: TownGreenMap
var streets: TownStreetGreen
var places: TownPlaces
var _paving: TownPaving
var _index: RoadRibbonChunks
var _threads := false
var _map_job: WorkerJob
var _street_job: WorkerJob
var _places_job: WorkerJob
## The map of the houses (nothing on the CPU reads it before the forest) and the weeds' texture.
var _houses_job: WorkerJob
var _herbs_job: WorkerJob
var _gpu := false
var _group := -1
## The looks of the foot ways (TASK-313): the road chunks ask for them later and make those that are
## missing, so nothing waits for this group but the end of the view.
var _foot_group := -1
## The trees of the open country that stand on paving: the lines and their `gone`, filled in parts.
var _open: TreeLines
var _gone: Array[PackedVector4Array] = []
var _footprints: BuildingFootprints


## Loads the rule tables of the towns, on the main thread before any worker asks for one: a load on
## a worker may wait for the main thread. Every quality.
static func load_rules() -> void:
	TownGroundRules.shipped()
	TownPavingRules.shipped()
	TownGreenRules.active()
	TownLookSettings.shipped()
	RoadRibbons.styles()


## Starts the byte maps of `town` (null: no towns, gives null) over `footprints` and the roads of
## `index` (may be null, with `paving`). TOWN_GREEN_OFF=1: none (before / after shots, perf runs).
static func start(
	town: TownGroundMap,
	footprints: BuildingFootprints,
	paving: TownPaving,
	index: RoadRibbonChunks,
	threads: bool
) -> TownGreen:
	if town == null or town.ground == null or OS.get_environment("TOWN_GREEN_OFF") == "1":
		return null
	var out := TownGreen.new()
	out._paving = paving
	out._index = index
	out._footprints = footprints
	out._threads = threads
	var inputs := {}
	if index != null:
		inputs = {"roads": index.roads(), "courses": index.courses(), "widths": index.widths()}
	if paving != null:
		inputs["rails"] = paving.rails
	# The rules load on the main thread; the GPU decides here too (MaskSegmentPainter.available).
	load_rules()
	var gpu := MaskSegmentPainter.available()
	out._gpu = gpu
	out._map_job = WorkerJob.start(
		func() -> TownGreenMap:
			return TownGreenMap.make(town, footprints, inputs, gpu, false, null, false),
		threads,
		"Town green maps"
	)
	return out


func map_ready() -> bool:
	return _map_job == null or _map_job.done()


## The byte maps, now what the tree planners ask (TownGreenMap.active).
func take_map() -> TownGreenMap:
	if _map_job != null:
		map = _map_job.result()
		_map_job = null
		if map != null and _paving != null and _index != null:
			map.use_paving(_paving, _index)
		TownGreenMap.active = map
		if map != null:
			_houses_job = WorkerJob.start(
				map.make_houses.bind(_footprints, _gpu, _gpu), _threads, "Town houses"
			)
	return map


## Starts the lines along the streets and the places of the map; after take_map and once the index
## has its elevation.
func start_streets(seed_value: int) -> void:
	if map == null:
		return
	var green := map
	var footprints := _footprints
	var values := LookPreset.vegetation()
	var orchards := TreeLines.new(seed_value)
	_herbs_job = WorkerJob.start(TownHerbTexture.prepare, _threads, "Town herbs")
	_places_job = WorkerJob.start(
		func() -> Array:
			var made := TownPlaces.plan(green, footprints, seed_value)
			orchards.add_runs(made.orchards, TreeLines.Kind.ORCHARD)
			return [made, TreeLineField.capacities(orchards, values)],
		_threads,
		"Town places"
	)
	if _paving == null or _index == null:
		return
	var paving := _paving
	var index := _index
	var most := TreeLines.new(seed_value)
	_street_job = WorkerJob.start(
		func() -> Array:
			paving.prepare_base(index)
			var made := TownStreetGreen.of(paving, green, seed_value)
			most.add_runs(made.most_trees(), TreeLines.Kind.STREET)
			return [made, TreeLineField.capacities(most, values)],
		_threads,
		"Town streets"
	)


## Whether take_capacity need not wait.
func capacity_ready() -> bool:
	return (
		(_street_job == null or _street_job.done())
		and (_places_job == null or _places_job.done())
		and (_houses_job == null or _houses_job.done())
	)


## Room in the forest's lists (TreeLineField.capacities) for the street trees, at most, and the
## fruit trees. Starts the streets themselves and the trees of `open` (may be null; not changed
## until take_streets) that stand on paving, and in the background the looks of the foot ways.
func take_capacity(open: TreeLines = null) -> PackedInt32Array:
	var out := PackedInt32Array()
	if _houses_job != null:
		map.use_houses(_houses_job.result())
		_houses_job = null
	if _places_job != null:
		var made: Variant = _places_job.result()
		_places_job = null
		if made is Array:
			places = made[0]
			out = RealScaleVegetation.sum_capacities(out, made[1])
	if _street_job != null:
		var made: Variant = _street_job.result()
		_street_job = null
		if made is Array:
			streets = made[0]
			out = RealScaleVegetation.sum_capacities(out, made[1])
			_open = open
			_gone.clear()
			if open != null:
				_gone.resize(ceili(open.piece_count() / float(PIECES_PER_PART)))
			_group = _start_group(_work, streets.count() + _gone.size(), true)
			_foot_group = _start_group(_paving.warm_foot_ways, _paving.foot_way_parts(), false)
	return out


## Runs `work(n)` for n < `count` on the pool and gives the group; without threads here (-1).
func _start_group(work: Callable, count: int, high_priority: bool) -> int:
	if _threads and count > 1:
		return WorkerThreadPool.add_group_task(
			LoadJobs.wrap_group(work, count, "Town streets"),
			count,
			maxi(1, OS.get_processor_count() - SPARED_THREADS),
			high_priority,
			"Town streets"
		)
	for n in count:
		work.call(n)
	return -1


func _work(n: int) -> void:
	var part := n - streets.count()
	if part < 0:
		streets.work(n)
		return
	var out := PackedVector4Array()
	var first := part * PIECES_PER_PART
	for piece in range(first, mini(first + PIECES_PER_PART, _open.piece_count())):
		out.append(_open.gone_of(piece, map.on_paving))
	_gone[part] = out


## Whether take_streets need not wait.
func streets_ready() -> bool:
	return (
		capacity_ready()
		and (_herbs_job == null or _herbs_job.done())
		and (_group < 0 or WorkerThreadPool.is_group_task_completed(_group))
	)


## Adds the street trees and the fruit trees of the allotments to `lines`, the hedges to `places`
## and the sidewalks of the villages to the map.
func take_streets(lines: TreeLines) -> void:
	take_capacity()
	_join_group()
	if _herbs_job != null:
		_herbs_job.wait()
		_herbs_job = null
	if streets != null:
		streets.collect()
		if _open == lines:
			for part in _gone:
				lines.gone.append_array(part)
		lines.add_runs(streets.trees, TreeLines.Kind.STREET)
		map.pave(streets.walks)
	if places != null:
		if streets != null:
			places.add_hedges(streets.hedges)
		lines.add_runs(places.orchards, TreeLines.Kind.ORCHARD)


func _join_group() -> void:
	if _group >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_group)
		_group = -1


## Waits for the jobs (the view goes away).
func discard() -> void:
	_join_group()
	if _foot_group >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_foot_group)
		_foot_group = -1
	for job: WorkerJob in [_map_job, _houses_job, _herbs_job, _street_job, _places_job]:
		if job != null:
			job.discard()
	_map_job = null
	_houses_job = null
	_herbs_job = null
	_street_job = null
	_places_job = null
	if map != null and TownGreenMap.active == map:
		TownGreenMap.active = null
