class_name WaterNetworkSettings
extends Resource
## Numbers of the water network build (TASK-223c, ADR 0034 decisions 1, 2): the bed depth table by
## water width, the surface profile (smoothing, gradient cap), how ends find junctions and lakes,
## and the bank shape by curvature. data/map/water_network.tres. Metres unless stated otherwise.

const PATH := "res://data/map/water_network.tres"
## Reach classes in the order of WaterGeometry.ReachClass (the class tables below).
const CLASS_COUNT := 4

static var _shipped: WaterNetworkSettings

## Bed depth below the surface by water width: `bed_widths_m` ascending, `bed_depths_m` the depth at
## each; linear in between, clamped to the first / last entry outside.
@export var bed_widths_m := PackedFloat32Array([0.0, 2.0, 5.0, 10.0, 20.0, 40.0, 60.0])
@export var bed_depths_m := PackedFloat32Array([0.5, 0.7, 1.0, 1.5, 2.2, 3.2, 4.0])
## The DEM is sampled every `sample_step_m` along a reach and averaged over `smoothing_m`.
@export var sample_step_m := 25.0
@export var smoothing_m := 200.0
## Largest surface gradient (rise over run) the profile makes on its own; steeper only when two
## pins (lake levels) force it. Below WaterValidator.MAX_GRADIENT.
@export var max_gradient := 0.015
## A reach end this close to another reach is a confluence (as WaterValidator.JOIN_M).
@export var join_m := 15.0
## A lake is looked for at a reach end and this far beyond it (as WaterValidator.LAKE_PROBE_M).
@export var lake_probe_m := 60.0
## A reach end (no confluence) this close to a lake or pond is extended to its shore and becomes an
## inflow / outflow at the lake level (TASK-223h; as WaterValidator.LAKE_SNAP_M).
@export var lake_snap_m := 100.0
## A lake whose outflow must start higher than the lake's level (the water it drains into lies
## higher: the DEM's shore level is rough) is raised to it by at most this much; more is left as an
## orphan_end for WaterValidator (TASK-223h).
@export var max_lake_raise_m := 8.0
## A link between two reaches whose end would lie higher than its start ends up to this much below
## the reach it joins (below WaterValidator.JUNCTION_STEP_M); the rest of the step stays at its
## start (TASK-223h).
@export var link_step_m := 0.08
## Curvature (1 / bend radius, 1/m) is measured between the points this far up and down the reach;
## above `cut_bank_curvature` the outer bank is a cut bank and the inner bank a low bank.
@export var curvature_window_m := 60.0
@export var cut_bank_curvature := 1.0 / 250.0
## The bank is the DEM this far beyond the water edge, above the surface (never below 0).
@export var bank_probe_m := 30.0
## A cut bank is at least this high, a low bank at most this high.
@export var cut_bank_min_m := 1.5
@export var low_bank_max_m := 0.5
## Bank steepness (rise over run) of a cut bank and a low bank; a straight bank is its height over
## `bank_probe_m`, clamped to these two.
@export var cut_bank_steepness := 1.2
@export var low_bank_steepness := 0.08
## River shape (TASK-223j). Where OSM gives no measured width a reach is as wide as its upstream
## length (the reach so far plus every tributary above it) says: `hack_widths_m` at each of
## `hack_lengths_m` (ascending, linear in between, Hack's-law style), clamped by the class
## (`class_min_width_m` / `class_max_width_m`, in WaterGeometry.ReachClass order: stream, ditch,
## river, canal). A tributary's length enters the main reach over `confluence_ramp_m` below the
## join; a lake outflow starts with `lake_outflow_upstream_m` of upstream length.
@export var hack_lengths_m := PackedFloat32Array([0.0, 1500.0, 6000.0, 20000.0, 60000.0, 150000.0])
@export var hack_widths_m := PackedFloat32Array([2.0, 3.0, 5.0, 9.0, 15.0, 22.0])
@export var class_min_width_m := PackedFloat32Array([2.0, 2.0, 4.0, 6.0])
@export var class_max_width_m := PackedFloat32Array([6.0, 2.0, 30.0, 14.0])
@export var lake_outflow_upstream_m := 4000.0
@export var confluence_ramp_m := 60.0
## Natural variation: the width of a computed reach is multiplied by 1 +- `variation_share` from a
## deterministic noise that changes over `variation_wavelength_m` (the centre line never moves).
@export var variation_share := 0.15
@export var variation_wavelength_m := 180.0
## Where the line bends as sharply as `cut_bank_curvature` the water is this share wider (a
## symmetric widening: the centre line stays, the point bar side is not modelled).
@export var bend_widen_share := 0.2
## A tributary flares over its last `confluence_flare_widths` widths to 1 + `confluence_flare_share`
## times its width and ends at the main reach's bank; a reach into / out of a lake flares over its
## last `lake_flare_widths` widths. Ditches do not flare.
@export var confluence_flare_widths := 2.0
@export var confluence_flare_share := 0.4
@export var lake_flare_widths := 3.0
@export var lake_flare_share := 0.4
## Mouths (WaterMouths, TASK-229): where a reach enters or leaves a lake, the lake gets a funnel
## bay along the reach's last `mouth_funnel_widths` widths (at least `mouth_funnel_min_m`, at most
## `mouth_funnel_max_share` of the reach), as wide as the reach at its tip and `mouth_share` x the
## reach width (at least the tip plus `mouth_extra_m` a side) at the shore, widening like a
## trumpet; its corners with the shore are rounded with a radius of `mouth_fillet_share` x the
## mouth's half width (at least `mouth_fillet_min_m`). Marsh surrounds it out to `mouth_marsh_share`
## x the funnel length (at least `mouth_marsh_min_m`) from the funnel's middle.
@export var mouth_funnel_widths := 5.0
@export var mouth_funnel_min_m := 18.0
@export var mouth_funnel_max_share := 0.4
## A wide reach's funnel is no longer than this (metres) and its mouth no more than
## `mouth_extra_max_m` a side wider than its tip.
@export var mouth_funnel_max_m := 60.0
@export var mouth_extra_max_m := 15.0
@export var mouth_share := 3.5
@export var mouth_extra_m := 3.0
@export var mouth_fillet_share := 1.6
@export var mouth_fillet_min_m := 5.0
@export var mouth_marsh_share := 1.3
@export var mouth_marsh_min_m := 26.0
## Current (m/s) by Manning: depth^(2/3) * sqrt(gradient) / n, clamped.
## Smoothing of the lines (WaterSmoothing): reach segments and shore ring edges are split into
## pieces of about this length on a Catmull-Rom curve, at most `*_max` pieces per edge.
@export var smooth_reach_step_m := 12.0
@export var smooth_reach_max := 8
@export var smooth_ring_step_m := 10.0
@export var smooth_ring_max := 16
## WaterValidator: the width_jump and flooded_bank rules are not applied within this many metres
## plus `mouth_skip_widths` x the reach width of a reach end on a lake or another reach (the flare).
@export var mouth_skip_base_m := 30.0
@export var mouth_skip_widths := 1.0
@export var manning_n := 0.035
@export var min_current := 0.05
@export var max_current := 2.5


static func shipped() -> WaterNetworkSettings:
	if _shipped == null:
		_shipped = load(PATH) as WaterNetworkSettings
	return _shipped


## Bed depth (metres below the surface) of water `width_m` wide.
func bed_depth(width_m: float) -> float:
	var count := mini(bed_widths_m.size(), bed_depths_m.size())
	if count == 0:
		return 0.0
	if width_m <= bed_widths_m[0]:
		return bed_depths_m[0]
	for i in range(1, count):
		if width_m <= bed_widths_m[i]:
			var span := bed_widths_m[i] - bed_widths_m[i - 1]
			var t := 0.0 if span <= 0.0 else (width_m - bed_widths_m[i - 1]) / span
			return lerpf(bed_depths_m[i - 1], bed_depths_m[i], t)
	return bed_depths_m[count - 1]


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	if bed_widths_m.size() != bed_depths_m.size() or bed_widths_m.is_empty():
		return "bed depth table: widths and depths differ in length or are empty"
	for i in range(1, bed_widths_m.size()):
		if bed_widths_m[i] <= bed_widths_m[i - 1]:
			return "bed depth table: widths not ascending"
	if sample_step_m <= 0.0 or smoothing_m < 0.0 or max_gradient <= 0.0:
		return "profile numbers must be positive"
	if manning_n <= 0.0 or min_current > max_current:
		return "current numbers out of range"
	var hack := _hack_problem()
	if hack != "":
		return hack
	var smoothing := _smoothing_problem()
	return smoothing if smoothing != "" else _shape_problem()


func _hack_problem() -> String:
	var table := hack_lengths_m.size()
	if table == 0 or table != hack_widths_m.size():
		return "hack table: lengths and widths differ in length or are empty"
	for i in range(1, table):
		if hack_lengths_m[i] <= hack_lengths_m[i - 1] or hack_widths_m[i] < hack_widths_m[i - 1]:
			return "hack table: lengths must ascend and widths never fall"
	return ""


func _smoothing_problem() -> String:
	if smooth_reach_step_m <= 0.0 or smooth_ring_step_m <= 0.0:
		return "smoothing steps must be positive"
	if smooth_reach_max < 1 or smooth_ring_max < 1:
		return "smoothing piece counts must be at least 1"
	return ""


func _shape_problem() -> String:
	if class_min_width_m.size() != CLASS_COUNT or class_max_width_m.size() != CLASS_COUNT:
		return "class width tables need one entry per reach class"
	for c in CLASS_COUNT:
		if class_min_width_m[c] <= 0.0 or class_min_width_m[c] > class_max_width_m[c]:
			return "class width range out of order"
	if (
		join_m < 0.0
		or lake_probe_m < 0.0
		or lake_snap_m < 0.0
		or max_lake_raise_m < 0.0
		or link_step_m < 0.0
	):
		return "join distances must not be negative"
	if variation_share < 0.0 or variation_share >= 1.0 or variation_wavelength_m <= 0.0:
		return "variation numbers out of range"
	if (
		mouth_funnel_widths < 0.0
		or mouth_funnel_min_m < 0.0
		or mouth_funnel_max_share < 0.0
		or mouth_funnel_max_share > 0.5
		or mouth_share < 1.0
		or mouth_fillet_share < 0.0
		or mouth_marsh_share < 0.0
	):
		return "mouth numbers out of range"
	return ""


## Width (metres) of a reach of class `reach_class` with `upstream_m` of water above it, before the
## natural variation: the Hack table clamped by the class; never falls as `upstream_m` grows.
func hack_width(upstream_m: float, reach_class: int) -> float:
	var count := hack_lengths_m.size()
	var width := hack_widths_m[count - 1]
	if upstream_m <= hack_lengths_m[0]:
		width = hack_widths_m[0]
	else:
		for i in range(1, count):
			if upstream_m <= hack_lengths_m[i]:
				var span := hack_lengths_m[i] - hack_lengths_m[i - 1]
				var t := (upstream_m - hack_lengths_m[i - 1]) / span
				width = lerpf(hack_widths_m[i - 1], hack_widths_m[i], t)
				break
	var c := clampi(reach_class, 0, CLASS_COUNT - 1)
	return clampf(width, class_min_width_m[c], class_max_width_m[c])
