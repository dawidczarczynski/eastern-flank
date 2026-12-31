class_name TrackExposure
extends RefCounted
## Which parts of a planned move known enemies see (TASK-346e): the question Movement asks after
## each step of a move (a SightLines ray from the enemy to the mover), asked for every point of the
## drawn track. Traced on a worker thread (`advance`, BattleOrdersController), so `lines` must be
## over a map of its own (TacticalMap.sight_copy).

var points: PackedVector2Array
## One byte per point: 1 = an enemy sees it.
var seen := PackedByteArray()
## Ids of the enemies that see the last point.
var watchers: Array[int] = []
## Set by another thread: `advance` returns soon and can go on later.
var stop := false

var _lines: SightLines
var _ids: Array[int] = []
var _places := PackedVector2Array()
var _next := 0


func _init(lines: SightLines, track: PackedVector2Array, enemies: Array[Unit]) -> void:
	_lines = lines
	points = track
	seen.resize(track.size())
	for enemy in enemies:
		_ids.append(enemy.id)
		_places.append(enemy.position)


func is_done() -> bool:
	return _next >= points.size()


## Traces on until all is done or `stop` is set. True when complete.
func advance() -> bool:
	while _next < points.size() and not stop:
		var last := _next == points.size() - 1
		for i in _ids.size():
			if _lines.trace(_places[i], points[_next]):
				seen[_next] = 1
				if not last:
					break
				watchers.append(_ids[i])
		_next += 1
	return is_done()
