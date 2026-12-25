class_name TownPavingLook
extends RefCounted
## How one road run is drawn where it touches a town or is a cycle path (TASK-274b, TownPaving):
## its course as cross sections and, per interval between two of them, what is paved. A run without
## a look is drawn by RoadRibbons as before.
## Sides: 0 = left of the run's direction (-normal), 1 = right (+normal). Lengths in metres; the
## widths beside the carriageway count from its edge.

## What replaces the own surface of a road.
enum Paint { NONE, CYCLE_PATH, PARK_PAVERS, GRAVEL, BAY_LINES, KERB_LINE, ASPHALT }
## Numbers per interval, side and end in `lanes`: `lane(i, side, end) + INNER ...`.
enum Lane { INNER, OUTER, BAY, LOW, COUNT }

## Bits of `ext` (the shader's code is the old one + EXT_UNIT * ext, road.gdshader).
const EXT_UNIT := 512
## No earth verge on the sides that are not RAW: the ground runs up to the carriageway.
const CLEAN := 1
## Two bits: TownPavingRules.Walk.
const SURFACE_SHIFT := 1
## A kerb beside the carriageway; a sidewalk behind it.
const KERB := 8
const WALK := 16
## Three bits: what replaces the road's own surface (Paint).
const PAINT_SHIFT := 5
## The side keeps the earth verge of the open country.
const RAW_LEFT := 256
const RAW_RIGHT := 512

## Width of the lane that only smooths the edge of a carriageway without verge or sidewalk.
const EDGE_M := 0.3

var points := PackedVector2Array()
var along := PackedFloat32Array()
## Per interval: 0 = not drawn.
var drawn := PackedByteArray()
var ext := PackedInt32Array()
## Half width of the carriageway where an interval begins and where it ends (TASK-314: a taper).
var half := PackedFloat32Array()
var half_to := PackedFloat32Array()
## Whether the carriageway changes its width along the run (else all of `half` is one number).
var tapered := false
## Per interval of a cycle path the metres along of the painted bicycle that reaches into it, INF =
## none (TownCyclePaths); empty on other roads.
var symbols := PackedFloat32Array()
## The bicycles are read by who travels against the run (one direction along a whole path).
var symbols_against := false
## Per interval, side (0, 1), end (0, 1): sidewalk from INNER to OUTER (0 = none), the depth of the
## street bays before the kerb (BAY) and how far the kerb is lowered (LOW, 0..1).
var lanes := PackedFloat32Array()


func intervals() -> int:
	return ext.size()


static func lane(interval: int, side: int, end: int) -> int:
	return ((interval * 2 + side) * 2 + end) * Lane.COUNT


## The half width of the carriageway in interval `i`, `at` metres along the run.
func half_at(i: int, at: float) -> float:
	if half[i] == half_to[i]:
		return half[i]
	var length := along[i + 1] - along[i]
	return lerpf(half[i], half_to[i], clampf((at - along[i]) / maxf(length, 1e-6), 0.0, 1.0))


## The widest place of interval `i`.
func half_most(i: int) -> float:
	return maxf(half[i], half_to[i])


## Draws interval `i` `metres` to each side.
func set_half(i: int, metres: float) -> void:
	half[i] = metres
	half_to[i] = metres


func is_raw(interval: int, side: int) -> bool:
	var bits := ext[interval]
	return bits & CLEAN == 0 or bits & (RAW_RIGHT if side == 1 else RAW_LEFT) != 0


func has_walk(interval: int, side: int) -> bool:
	return lanes[lane(interval, side, 0) + Lane.OUTER] > 0.0


## The interval that holds `at` metres along the run; on a section the one after it (`step` 1) or
## before it (-1).
func interval_at(at: float, step := 1) -> int:
	var k := along.bsearch(at, step < 0)
	# bsearch: the first section >= at (before) or > at (after).
	return clampi(k - 1, 0, maxi(intervals() - 1, 0))


## The four numbers (Lane) of `side` at `at` metres along, in interval `i`.
func side_at(i: int, at: float, side: int) -> PackedFloat32Array:
	var length := along[i + 1] - along[i]
	var f := clampf((at - along[i]) / length, 0.0, 1.0) if length > 0.0 else 0.0
	var a := lane(i, side, 0)
	var b := lane(i, side, 1)
	var out := PackedFloat32Array()
	for k in Lane.COUNT:
		out.append(lerpf(lanes[a + k], lanes[b + k], f))
	return out


## Whether the section between intervals `i` - 1 and `i` differs on its two sides (drawn twice).
func breaks_at(i: int) -> bool:
	if ext[i - 1] != ext[i] or half_to[i - 1] != half[i] or drawn[i - 1] != drawn[i]:
		return true
	if not symbols.is_empty() and symbols[i - 1] != symbols[i]:
		return true
	for side in 2:
		var a := lane(i - 1, side, 1)
		var b := lane(i, side, 0)
		for k in Lane.COUNT:
			if lanes[a + k] != lanes[b + k]:
				return true
	return false
