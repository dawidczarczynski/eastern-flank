class_name TownAhead
extends RefCounted
## Chooses the street furniture and the fences of the towns before the camera gets there (TASK-315,
## TASK-318). What they share between chunks is chosen once per map (village shelters, yards, fenced
## borders, rows of houses, power lines), and the first chunk that touched it paid for all of it:
## up to ~150 ms of a worker. Here one low-priority job at a time does a chunk of the town, the one
## nearest the camera first, and only while the chunk layers have nothing to do - the pool has few
## low-priority threads and the streaming uses them too. The results lie in the caches of
## TownFurniture and TownFences; what stands where does not depend on the order.

var _furniture: TownFurniture
var _planner: RoadFurniturePlanner
## Null: no fences on this map.
var _fences: TownFences
var _area: Rect2
var _side: float
## The chunks still to do; the running job's while there is one.
var _left: Array[Vector2i] = []
var _listed := false
var _job: WorkerJob
## Read by the job between its steps; only ever set.
var _stopped := false


## The chunks of `side` metres of `area` (metres).
func _init(
	furniture: TownFurniture,
	planner: RoadFurniturePlanner,
	fences: TownFences,
	area: Rect2,
	side: float
) -> void:
	_furniture = furniture
	_planner = planner
	_fences = fences
	_area = area
	_side = side


## Starts the next chunk, the nearest to `target` (metres), when none is running and the chunk
## layers are `idle`. Main thread, every frame. `threaded` false: at once (tests, tools).
func process(target: Vector2, idle: bool, threaded := true) -> void:
	if _job != null:
		if not _job.done():
			return
		_job.discard()
		_job = null
	if idle and not is_done():
		_job = WorkerJob.start(_next.bind(target), threaded, "Town ahead", false)


## Whether nothing is left to do.
func is_done() -> bool:
	return _stopped or (_job == null and _listed and _left.is_empty())


## Ends the running job and starts no other: before the map goes.
func stop() -> void:
	_stopped = true
	if _job != null:
		_job.discard()
		_job = null


func _next(target: Vector2) -> void:
	if not _listed:
		_left = _town_chunks()
		_listed = true
		return
	var best := 0
	var nearest := INF
	for n in _left.size():
		var away := _rect_of(_left[n]).get_center().distance_squared_to(target)
		if away < nearest:
			nearest = away
			best = n
	var chunk := _left[best]
	_left[best] = _left[_left.size() - 1]
	_left.pop_back()
	_choose(_rect_of(chunk))


func _choose(rect: Rect2) -> void:
	if _fences == null:
		_furniture.items_in(_planner, rect)
		return
	_furniture.standing(_planner, rect)
	for step: Callable in [_fences.line_stretches, _fences.spans_in, _fences.supply_stretches]:
		if _stopped:
			return
		step.call(rect)


func _rect_of(chunk: Vector2i) -> Rect2:
	return Rect2(Vector2(chunk) * _side, Vector2.ONE * _side)


## The chunks with anything of a town, a village or a fenced area.
func _town_chunks() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for chunk in TownFenceIndex._cells(_area, _side):
		var rect := _rect_of(chunk)
		if TownFurniturePlanner.new(_furniture, _planner, rect).touches_town():
			out.append(chunk)
		elif _fences != null and not _fences.index.borders_in(rect).is_empty():
			out.append(chunk)
	return out
