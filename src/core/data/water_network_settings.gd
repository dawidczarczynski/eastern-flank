class_name WaterNetworkSettings
extends Resource
## Numbers of the water network build (TASK-223c, ADR 0034 decisions 1, 2): the bed depth table by
## water width, the surface profile (smoothing, gradient cap), how ends find junctions and lakes,
## and the bank shape by curvature. data/map/water_network.tres. Metres unless stated otherwise.

const PATH := "res://data/map/water_network.tres"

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
## Current (m/s) by Manning: depth^(2/3) * sqrt(gradient) / n, clamped.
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
	if (
		join_m < 0.0
		or lake_probe_m < 0.0
		or lake_snap_m < 0.0
		or max_lake_raise_m < 0.0
		or link_step_m < 0.0
	):
		return "join distances must not be negative"
	if manning_n <= 0.0 or min_current > max_current:
		return "current numbers out of range"
	return ""
