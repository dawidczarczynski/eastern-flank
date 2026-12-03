class_name FxBudget
extends RefCounted
## Pure selection rules of the pooled battle effects (TASK-233, ADR 0036 decision 3): which
## wrecks get one of the few smoke emitters, which sources get one of the few fire lights, how
## fast a share fades and whether a moving vehicle is close enough to raise dust. No nodes: the
## pools (WreckSmokePool, FireLightPool, MotionFxPool) feed in distances and apply the result.
## The pool sizes and ranges are quality data (GraphicsQuality.features); `limit()` reads them
## and falls back to DEFAULTS.

const DEFAULTS := {
	"fire_lights_max": 8,
	"fire_light_range": 25.0,
	"wreck_smoke_emitters": 8,
	"wreck_smoke_range": 30.0,
	"wreck_billboard_range": 90.0,
	"wreck_billboards_max": 24,
	"motion_fx_sets": 6,
	"motion_fx_range": 30.0,
}
## A source that already holds a slot looks this much nearer (a share of its distance), so two
## sources at nearly the same distance do not swap places every refresh.
const HOLD_FACTOR := 0.8
## World units of distance an older source loses per second of age: a young blaze beats an old
## one at the same distance.
const LIGHT_AGE_WEIGHT := 0.5
## Seconds a smoke share or a light takes to fade in or out (acceptance: at least 0.5 s).
const FADE_SECONDS := 0.8


## The tunable `key` of the quality `features` (DEFAULTS when absent).
static func limit(features: Dictionary, key: String) -> Variant:
	return features.get(key, DEFAULTS[key])


## Ids (best first) of at most `count` candidates {"id": int, "distance": float, "in_view": bool}
## that are in view and within `max_distance`, the nearest first; ids in `held` count as nearer.
static func pick_nearest(
	candidates: Array[Dictionary], count: int, max_distance: float, held: Array = []
) -> Array[int]:
	var scored: Array[Array] = []
	for candidate in candidates:
		var distance: float = candidate["distance"]
		if not candidate["in_view"] or distance > max_distance:
			continue
		scored.append([_score(distance, candidate["id"], held), candidate["id"]])
	return _best(scored, count)


## Ids of at most `count` light sources {"id", "distance", "age"} within `max_distance`: the
## nearest and youngest first (score = distance + age * LIGHT_AGE_WEIGHT), `held` ids favoured.
static func pick_lights(
	candidates: Array[Dictionary], count: int, max_distance: float, held: Array = []
) -> Array[int]:
	var scored: Array[Array] = []
	for candidate in candidates:
		var distance: float = candidate["distance"]
		if distance > max_distance:
			continue
		var weighted := distance + maxf(float(candidate["age"]), 0.0) * LIGHT_AGE_WEIGHT
		scored.append([_score(weighted, candidate["id"], held), candidate["id"]])
	return _best(scored, count)


## `current` moved towards `target` by `delta` seconds of a fade that takes `seconds` end to end.
static func fade_toward(
	current: float, target: float, delta: float, seconds := FADE_SECONDS
) -> float:
	return move_toward(current, target, delta / maxf(seconds, 0.001))


## Whether a vehicle at `distance` from the camera may raise dust and exhaust while it moves.
static func motion_allowed(moving: bool, distance: float, max_distance: float) -> bool:
	return moving and distance <= max_distance


static func _score(value: float, id: int, held: Array) -> float:
	return value * HOLD_FACTOR if held.has(id) else value


static func _best(scored: Array[Array], count: int) -> Array[int]:
	scored.sort_custom(
		func(a: Array, b: Array) -> bool:
			return a[0] < b[0] or (a[0] == b[0] and int(a[1]) < int(b[1]))
	)
	var ids: Array[int] = []
	for entry in scored:
		if ids.size() >= count:
			break
		ids.append(entry[1])
	return ids
