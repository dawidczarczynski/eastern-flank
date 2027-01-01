class_name HeavyMove
extends RefCounted
## Timeline of a tracked / wheeled vehicle driving a path. At the start and at every sharp bend it
## stops, pivots in place to the new heading and only then drives off; stretches without one are
## driven as one run with a slow acceleration and braking, the hull following the gentle bends
## (a smoothed track round an obstacle is a row of them, TASK-210). Pure math, a function of the
## move's animation time only; the move lasts longer than MoveAnimation.duration() by the time of
## the pivots and the ramps.

## Pivot speed (radians per second) and the shortest pivot.
const PIVOT_RATE := 1.0
const PIVOT_MIN := 0.3
## A heading change below this is no turn (radians).
const TURN_EPSILON := 0.03
## A bend up to this (radians) is taken rolling.
const ROLLING_TURN := 0.6

const PIVOT := &"pivot"
const DRIVE := &"drive"


## Phases of the move along world `points` for a hull facing `start_yaw`: {kind, t0, t1, yaw0,
## yaw1, path0 / path1 (path times of the run's start and end), bends (runs)}, plus `duration`,
## `path_end` (path time of the last point) and the `points`. A pivot's path times are the start of
## the run after it.
static func plan(points: PackedVector3Array, start_yaw: float) -> Dictionary:
	var phases: Array[Dictionary] = []
	var segments := points.size() - 1
	var path_end := MoveAnimation.duration(points)
	var t := 0.0
	var yaw := start_yaw
	var path0 := 0.0
	var i := 0
	while i < segments:
		var heading := _heading(points, i, yaw)
		var diff := MoveAnimation.wrap_angle(heading - yaw)
		if absf(diff) > TURN_EPSILON:
			var turning := maxf(PIVOT_MIN, absf(diff) / PIVOT_RATE)
			phases.append(_phase(PIVOT, t, t + turning, yaw, heading, path0, path0))
			t += turning
		yaw = heading
		var walked := 0.0
		var bends := false
		while true:
			walked += Vector2(points[i + 1].x - points[i].x, points[i + 1].z - points[i].z).length()
			i += 1
			if i >= segments:
				break
			var next := _heading(points, i, yaw)
			if absf(MoveAnimation.wrap_angle(next - yaw)) > ROLLING_TURN:
				break
			bends = bends or next != yaw
			yaw = next
		var cruise := walked / MoveAnimation.SPEED
		var seconds := MoveAnimation.run_time(cruise, MoveAnimation.HEAVY_ACCEL_TIME)
		phases.append(_phase(DRIVE, t, t + seconds, heading, yaw, path0, path0 + cruise))
		phases[-1]["bends"] = bends
		t += seconds
		path0 += cruise
	return {"phases": phases, "duration": t, "path_end": path_end, "end_yaw": yaw, "points": points}


## State at `elapsed`: {path_time (MoveAnimation.sample's argument), yaw, driving, run_t,
## run_duration (progress inside the current phase), turn_left (radians still to pivot)}.
static func pose(move: Dictionary, elapsed: float) -> Dictionary:
	var phases: Array = move["phases"]
	var e := clampf(elapsed, 0.0, move["duration"])
	for index in phases.size():
		var phase: Dictionary = phases[index]
		if e > phase["t1"] and index < phases.size() - 1:
			continue
		var length: float = phase["t1"] - phase["t0"]
		var local := clampf(e - phase["t0"], 0.0, length)
		if phase["kind"] == PIVOT:
			var u := smoothstep(0.0, 1.0, local / length)
			var diff := MoveAnimation.wrap_angle(phase["yaw1"] - phase["yaw0"])
			return {
				"path_time": phase["path0"],
				"yaw": phase["yaw0"] + diff * u,
				"driving": false,
				"run_t": local,
				"run_duration": length,
				"turn_left": diff * (1.0 - u),
			}
		var path: float = (
			phase["path0"]
			+ MoveAnimation.run_progress(
				local, phase["path1"] - phase["path0"], MoveAnimation.HEAVY_ACCEL_TIME
			)
		)
		return {
			"path_time": path,
			"yaw":
			(
				MoveAnimation.steered_yaw(move["points"], path, phase["path0"], phase["path1"])
				if phase["bends"]
				else phase["yaw1"]
			),
			"driving": true,
			"run_t": local,
			"run_duration": length,
			"turn_left": 0.0,
		}
	return {
		"path_time": move["path_end"],
		"yaw": move["end_yaw"],
		"driving": false,
		"run_t": 0.0,
		"run_duration": 0.0,
		"turn_left": 0.0,
	}


static func _phase(
	kind: StringName, t0: float, t1: float, yaw0: float, yaw1: float, path0: float, path1: float
) -> Dictionary:
	return {
		"kind": kind,
		"t0": t0,
		"t1": t1,
		"yaw0": yaw0,
		"yaw1": yaw1,
		"path0": path0,
		"path1": path1,
	}


## Heading of segment `i`; `fallback` for a zero-length one.
static func _heading(points: PackedVector3Array, i: int, fallback: float) -> float:
	var a := points[i]
	var b := points[i + 1]
	if Vector2(b.x - a.x, b.z - a.z).length_squared() < 0.000001:
		return fallback
	return MoveAnimation.facing_yaw(a, b)
