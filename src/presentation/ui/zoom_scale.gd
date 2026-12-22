class_name ZoomScale
extends RefCounted
## Pure maths of the battle HUD zoom tape (TASK-267, docs/design/hud_v3/README.md "08 Zoom
## indicator"): a logarithmic scale of the camera distance in metres, its ticks, the readout
## format, the limit tag and the idle fade. No drawing here, so it is unit-testable.

const PX_PER_DECADE := 150.0
const MAJOR_MANTISSAS: Array[float] = [1.0, 2.5, 5.0]
const HOLD_SECONDS := 1.5  # full opacity this long after the last zoom change
const FADE_SECONDS := 0.3
const IDLE_ALPHA := 0.55
const LIMIT_EPSILON := 0.001  # relative
## Pixels per decade of the horizontal zoom strip of the minimap (TASK-280).
const STRIP_PX_PER_DECADE := 120.0


## Screen y of `metres` on a tape whose centre value `centre_metres` is drawn at `centre_y`;
## larger values are higher (smaller y).
static func y_of(metres: float, centre_metres: float, centre_y: float) -> float:
	return centre_y - (_log10(metres) - _log10(centre_metres)) * PX_PER_DECADE


## Ticks inside [lo, hi] metres: {metres, major, label}. Majors at 1 / 2.5 / 5 x 10^n (labelled),
## minors at the other 1..9 x 10^n.
static func ticks(lo: float, hi: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var first := floori(_log10(maxf(lo, 1.0)))
	var last := ceili(_log10(maxf(hi, 1.0)))
	for e in range(first, last + 1):
		var base := pow(10.0, e)
		var mantissas: Array[float] = [1.0, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0]
		for k in mantissas:
			var v := k * base
			if v < lo * (1.0 - LIMIT_EPSILON) or v > hi * (1.0 + LIMIT_EPSILON):
				continue
			var major := MAJOR_MANTISSAS.has(k)
			result.append({"metres": v, "major": major, "label": _label(v) if major else ""})
	return result


## Readout [number, unit]: whole metres below 1 km, then km with 3 significant digits.
static func format(metres: float) -> PackedStringArray:
	if roundf(metres) < 1000.0:
		return PackedStringArray([str(int(roundf(metres))), "m"])
	var km := metres / 1000.0
	if km < 10.0:
		return PackedStringArray(["%.2f" % km, "km"])
	return PackedStringArray(["%.1f" % km, "km"])


## &"min" / &"max" at a zoom limit, else &"".
static func limit(metres: float, lo: float, hi: float) -> StringName:
	if metres <= lo * (1.0 + LIMIT_EPSILON):
		return &"min"
	if metres >= hi * (1.0 - LIMIT_EPSILON):
		return &"max"
	return &""


## Opacity of the indicator `idle_seconds` after the last zoom change.
static func idle_alpha(idle_seconds: float) -> float:
	var t := clampf((idle_seconds - HOLD_SECONDS) / FADE_SECONDS, 0.0, 1.0)
	return lerpf(1.0, IDLE_ALPHA, t)


## One hex across (flat to flat) in metres for a map of `metres_per_unit`.
static func hex_metres(metres_per_unit: float) -> float:
	return sqrt(3.0) * Hex.SIZE * metres_per_unit


static func _label(metres: float) -> String:
	if metres < 1000.0:
		return str(int(metres))
	var km := metres / 1000.0
	if is_equal_approx(km, roundf(km)):
		return "%dk" % int(roundf(km))
	return "%sk" % String.num(km, 1)


static func _log10(v: float) -> float:
	return log(maxf(v, 0.001)) / log(10.0)


## Screen x of `metres` on the horizontal strip whose centre value `centre_metres` is drawn at
## `centre_x`; larger values are to the right.
static func x_of(metres: float, centre_metres: float, centre_x: float) -> float:
	return centre_x + (_log10(metres) - _log10(centre_metres)) * STRIP_PX_PER_DECADE
