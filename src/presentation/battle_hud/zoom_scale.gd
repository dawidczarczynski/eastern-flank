class_name ZoomScale
extends RefCounted
## Pure maths of the zoom row at the battle minimap (TASK-360): where a camera distance lies on a
## logarithmic line between the farthest view (0) and the closest (1), and how it is written.

const LIMIT_EPSILON := 0.001  # relative


## 0 = the farthest view, 1 = the closest; every wheel notch moves it equally far.
static func fraction(distance: float, closest: float, farthest: float) -> float:
	return clampf(log(farthest / maxf(distance, 0.0001)) / log(farthest / closest), 0.0, 1.0)


## The distance at `part` of the line, the inverse of `fraction`.
static func distance_at(part: float, closest: float, farthest: float) -> float:
	return farthest * pow(closest / farthest, clampf(part, 0.0, 1.0))


static func is_closest(distance: float, closest: float) -> bool:
	return distance <= closest * (1.0 + LIMIT_EPSILON)


static func is_farthest(distance: float, farthest: float) -> bool:
	return distance >= farthest * (1.0 - LIMIT_EPSILON)


## "25 m", "640 m", "1.9 km".
static func text(metres: float) -> String:
	if metres < 995.0:
		return "%d m" % roundi(metres)
	return "%.1f km" % (metres / 1000.0)
