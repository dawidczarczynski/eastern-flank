class_name RangeOverlayModel
extends RefCounted
## Pure model of the range circles of a unit (TASK-211): the effective, maximum and minimum range
## of its weapon in metres and the thin rings every kilometre inside the maximum. Which ground
## direct fire cannot see is RangeSight; indirect fire has no such parts.

## Ranges below this are not drawn (the circle would hide under the unit).
const SHOWN_FROM_M := 500
const RING_EVERY_M := 1000
## At most this many kilometre rings, however far the weapon reaches.
const MAX_RINGS := 5
## A kilometre ring this close to the effective or maximum range is left out (two lines in one).
const RING_GAP_M := 150


static func shown(definition: UnitDefinition) -> bool:
	return definition.max_range_m >= SHOWN_FROM_M


## {min_m, effective_m (0 = same as the maximum), max_m, indirect, rings_m}.
static func build(definition: UnitDefinition) -> Dictionary:
	var effective := definition.effective_range_m
	var rings := PackedInt32Array()
	var ring := RING_EVERY_M
	while ring < definition.max_range_m and rings.size() < MAX_RINGS:
		if (
			absi(ring - effective) >= RING_GAP_M
			and definition.max_range_m - ring >= RING_GAP_M
			and ring > definition.min_range_m
		):
			rings.append(ring)
		ring += RING_EVERY_M
	return {
		"min_m": definition.min_range_m,
		"effective_m": effective if effective < definition.max_range_m else 0,
		"max_m": definition.max_range_m,
		"indirect": definition.is_indirect(),
		"rings_m": rings,
	}
