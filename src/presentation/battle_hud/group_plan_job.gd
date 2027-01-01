class_name GroupPlanJob
extends RefCounted
## Plans where several units would stand, on a worker thread (TASK-361): a plan takes 20-200 ms, too
## long for a frame. Always the newest point asked for; an older one under way is finished and
## dropped. The plan searches routes on the battle's own map, so nothing else may meanwhile: the
## work begins in `take`, once per frame, and the owner calls `settle` before an order or the reach
## of a unit is worked out.

var _wanted := {}  # {"state", "ids", "target"}: not begun yet
var _running := {}
var _task := -1
var _plan: GroupMovePlan  # written by the worker while _task runs
var _ready := false  # _plan is done and was not taken


## Plans for `ids` going to metre point `target`, from the state as it is when the work begins.
func ask(state: GameState, ids: Array[int], target: Vector2) -> void:
	_wanted = {"state": state, "ids": ids.duplicate(), "target": target}


## The plan of the last point asked for, once; null while there is none. Begins what was asked.
func take() -> GroupMovePlan:
	if _task >= 0 and not WorkerThreadPool.is_task_completed(_task):
		return null
	settle()
	if not _wanted.is_empty():  # the cursor went on
		_start()
		return null
	var done := _plan if _ready else null
	_ready = false
	return done


## Waits for the worker; what it planned can still be taken.
func settle() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_ready = true


## Drops everything: the units or the state changed.
func forget() -> void:
	settle()
	_wanted = {}
	_ready = false


## Plans the last point at once (tests, screenshots); null when nothing was asked.
func finish() -> GroupMovePlan:
	settle()
	if not _wanted.is_empty():
		_start()
		settle()
	return take()


func _start() -> void:
	_running = _wanted
	_running["state"] = (_running["state"] as GameState).movement_copy()
	_wanted = {}
	_ready = false
	_task = WorkerThreadPool.add_task(_work, true, "Group move plan")


func _work() -> void:
	_plan = GroupMovePlan.make(_running["state"], _running["ids"], _running["target"])


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
