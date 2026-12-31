class_name EventQueue
extends RefCounted
## Pure FIFO of simulation events waiting to be animated by the view. It knows how long each
## event type takes to play and computes the playback speed for a burst, so that a long burst
## (e.g. a whole AI turn) never takes noticeably longer than MAX_BURST_SECONDS. No nodes/tweens.

## Upper bound for the playback time of one burst at its computed speed, in seconds.
const MAX_BURST_SECONDS := 8.0
## A rocket volley never plays faster than this because of its burst (TASK-074): the ripple
## salvo's pauses must stay visible in a sped-up AI turn. Only MAX_VOLLEYS_SECONDS goes above it.
const MAX_VOLLEY_SPEED := 1.5
## Upper bound for all volleys of one burst together, in seconds: a brigade's artillery fires
## dozens of them in a turn (TASK-345d), which took a minute and a half at the readable speed.
const MAX_VOLLEYS_SECONDS := 15.0
## Duration of a move event without a `path` (old events).
const MOVE_DURATION := 0.55
## Time a unit takes for one tile (TacticalSpace.TILE_PITCH_M) of its `path`; a shorter move lasts
## as long (TASK-022, TASK-210). MoveAnimation moves the view at that speed.
const SECONDS_PER_TILE := 0.8
const ATTACK_DURATION := 0.4
const DEATH_DURATION := 0.85
## View-only event annotation: the controller sets it (seconds at speed 1) on events whose
## animation is longer than the default, e.g. a rocket volley. See with_view_duration().
const VIEW_DURATION_KEY := &"view_duration"
## View-only event annotation naming the effect to play (e.g. FX_ROCKET_VOLLEY).
const VIEW_FX_KEY := &"view_fx"
const FX_ROCKET_VOLLEY := &"rocket_volley"
## A turreted vehicle's attack: turret turns, gun elevates, hit, turret returns (TASK-047).
const FX_DIRECT_FIRE := &"direct_fire"
## A barrel-artillery barrage: the gun lifts with the distance and fires a few shells in a row.
const FX_BARRAGE := &"barrage"
## An infantry squad's rifle fire with tracers (TASK-188b), and the same with one anti-tank rocket
## from the launcher gunner when the target is a vehicle.
const FX_INFANTRY_FIRE := &"infantry_fire"
const FX_INFANTRY_AT := &"infantry_at"

var _events: Array[Dictionary] = []


func push(event: Dictionary) -> void:
	_events.append(event)


## Removes and returns the oldest event, or `{}` when the queue is empty.
func pop() -> Dictionary:
	if _events.is_empty():
		return {}
	return _events.pop_front()


func is_empty() -> bool:
	return _events.is_empty()


func size() -> int:
	return _events.size()


## Copy of `event` annotated with its animation time; the simulation's event stays untouched.
static func with_view_duration(event: Dictionary, seconds: float) -> Dictionary:
	var copy := event.duplicate()
	copy[VIEW_DURATION_KEY] = seconds
	return copy


## `path` (metres, a `unit_moved` event's) with every corner kept and the legs longer than a tile
## cut into equal pieces of at most one tile: the marks of a move follow the ground in such pieces.
## A path without length gives its first point only.
static func track_points(path: PackedVector2Array) -> PackedVector2Array:
	var result := path.slice(0, 1)
	for i in range(1, path.size()):
		var leg := path[i - 1].distance_to(path[i])
		if leg <= 0.0:
			continue
		var pieces := ceili(leg / TacticalSpace.TILE_PITCH_M - 0.001)
		for k in range(1, pieces):
			result.append(path[i - 1].lerp(path[i], float(k) / pieces))
		result.append(path[i])
	return result


## Seconds a move along `path` (metres) takes: SECONDS_PER_TILE per tile pitch, at least one.
static func move_seconds(path: PackedVector2Array) -> float:
	var length := 0.0
	for i in range(1, path.size()):
		length += path[i - 1].distance_to(path[i])
	if length <= 0.0:
		return 0.0
	return SECONDS_PER_TILE * maxf(1.0, length / TacticalSpace.TILE_PITCH_M)


## Animation time of an event at speed 1.0; events without an animation take 0.0. An event
## carrying VIEW_DURATION_KEY plays for exactly that long.
static func base_duration(event: Dictionary) -> float:
	if event.has(VIEW_DURATION_KEY):
		return float(event[VIEW_DURATION_KEY])
	match event.get("type", &""):
		&"unit_moved":
			if event.has("path"):
				return move_seconds(event["path"])
			return MOVE_DURATION
		&"unit_attacked":
			return ATTACK_DURATION
		&"unit_died":
			return DEATH_DURATION
		_:
			return 0.0


## Sum of base_duration() over all queued events.
func pending_duration() -> float:
	var total := 0.0
	for event in _events:
		total += base_duration(event)
	return total


## Sum of base_duration() over the queued events the burst speed applies to: everything except
## rocket volleys (they play at playback_speed, see there).
func burst_duration() -> float:
	var total := 0.0
	for event in _events:
		if not is_volley(event):
			total += base_duration(event)
	return total


## Playback speed for the burst about to play (the currently queued events). The caller keeps
## it fixed until the queue is empty again. Never below 1.0. Volleys don't count (burst_duration).
func begin_burst() -> float:
	return maxf(1.0, burst_duration() / MAX_BURST_SECONDS)


## Lowest speed the queued volleys may play at so that together they keep MAX_VOLLEYS_SECONDS.
## Taken with begin_burst() and fixed as long. Never below 1.0.
func volley_speed() -> float:
	return maxf(1.0, (pending_duration() - burst_duration()) / MAX_VOLLEYS_SECONDS)


## Whether `event` is annotated as a rocket volley or a barrel-artillery barrage (both play a
## multi-shot salvo).
static func is_volley(event: Dictionary) -> bool:
	return event.get(VIEW_FX_KEY, &"") in [FX_ROCKET_VOLLEY, FX_BARRAGE]


## Speed one event plays at within a burst of `burst_speed`: a volley at most MAX_VOLLEY_SPEED,
## unless the burst has so many of them that they need `least_volley_speed` (volley_speed()).
static func playback_speed(
	event: Dictionary, burst_speed: float, least_volley_speed := 1.0
) -> float:
	if not is_volley(event):
		return burst_speed
	return maxf(minf(burst_speed, MAX_VOLLEY_SPEED), least_volley_speed)
