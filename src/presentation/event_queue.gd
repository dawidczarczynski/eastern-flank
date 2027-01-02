class_name EventQueue
extends RefCounted
## The simulation events waiting to be shown by the view, and which of them may start (TASK-362):
## units move at their real speed, so moves of different units run side by side, while everything a
## unit does keeps its order. It also knows how long a shot takes and the playback speed that keeps
## many of them within MAX_BURST_SECONDS; moves have the speed the player chose. No nodes/tweens.

## Upper bound for all shots and deaths of one burst together at its computed speed, in seconds.
const MAX_BURST_SECONDS := 8.0
## Units that move at the same time at most; the others wait for a place.
const MAX_MOVERS := 16
## A rocket volley never plays faster than this because of its burst (TASK-074): the ripple
## salvo's pauses must stay visible in a sped-up AI turn. Only MAX_VOLLEYS_SECONDS goes above it.
const MAX_VOLLEY_SPEED := 1.5
## Upper bound for all volleys of one burst together, in seconds: a brigade's artillery fires
## dozens of them in a turn (TASK-345d), which took a minute and a half at the readable speed.
const MAX_VOLLEYS_SECONDS := 15.0
const ATTACK_DURATION := 0.4
const DEATH_DURATION := 0.85
## View-only event annotation: the controller sets it (seconds at speed 1) on events whose
## animation is longer than the default, e.g. a rocket volley. See with_view_duration().
const VIEW_DURATION_KEY := &"view_duration"
## View-only event annotation naming the effect to play (e.g. FX_ROCKET_VOLLEY).
const VIEW_FX_KEY := &"view_fx"
## View-only event annotation: the unit whose move brought an event that names none.
const VIEW_UNIT_KEY := &"view_unit"
## Events that only repeat a number of the state: they wait for nothing.
const NOTICES: Array[StringName] = [&"command_points_changed"]
## Events after which the state may tell more than the picture shows.
const TELLING: Array[StringName] = [
	&"unit_attacked", &"unit_died", &"fire_support_used", &"fire_support_hit"
]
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


## Removes and returns the first event that may start while `running` are still shown, or `{}` when
## all have to wait. An event waits for the earlier ones of its units; shots and the like play one
## at a time; an event of no unit (the turn ends, the battle is over) waits for everything before
## it, and everything after it waits for it.
func pop_ready(running: Array[Dictionary]) -> Dictionary:
	var busy := {}
	var movers := 0
	var acting := false
	for event in running:
		if is_barrier(event):
			return {}
		_occupy(event, busy)
		movers += int(is_move(event))
		acting = acting or not is_move(event)
	for i in _events.size():
		var event := _events[i]
		if event.get("type", &"") in NOTICES:
			return _events.pop_at(i)
		if is_barrier(event):
			return _events.pop_at(i) if i == 0 and running.is_empty() else {}
		var free := units_of(event).all(func(id: int) -> bool: return not busy.has(id))
		if free and (movers < MAX_MOVERS if is_move(event) else not acting):
			return _events.pop_at(i)
		_occupy(event, busy)
	return {}


static func _occupy(event: Dictionary, busy: Dictionary) -> void:
	for id in units_of(event):
		busy[id] = true


static func is_move(event: Dictionary) -> bool:
	return event.get("type", &"") == &"unit_moved"


## Whether `event` belongs to no unit and so divides the events before it from those after it.
static func is_barrier(event: Dictionary) -> bool:
	return units_of(event).is_empty() and not event.get("type", &"") in NOTICES


## Ids of the units `event` is about.
static func units_of(event: Dictionary) -> Array[int]:
	var ids: Array[int] = []
	for key: StringName in [&"unit_id", &"attacker_id", &"target_id", VIEW_UNIT_KEY]:
		if event.has(key):
			ids.append(event[key])
	return ids


## Whether an event that holds up the player's orders waits: the end of a turn or of the battle.
func has_barrier() -> bool:
	return _events.any(is_barrier)


## Whether the state is ahead of the picture by more than where units stand.
static func is_telling(event: Dictionary) -> bool:
	return event.get("type", &"") in TELLING or is_barrier(event)


func has_telling() -> bool:
	return _events.any(is_telling)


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


## Animation time of an event at speed 1.0; events without an animation take 0.0, and a move too: it
## takes as long as its way (UnitView.move_along) and has the player's speed. An event
## carrying VIEW_DURATION_KEY plays for exactly that long.
static func base_duration(event: Dictionary) -> float:
	if event.has(VIEW_DURATION_KEY):
		return float(event[VIEW_DURATION_KEY])
	match event.get("type", &""):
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
