class_name DynamicResolution
extends RefCounted
## Optional dynamic resolution of HIGH (TASK-231, ADR 0036 decision 2; off by default, `--dynres`
## or EF_DYNRES=1): a safety net that lowers the 3D render scale in steps of STEP, never below
## FLOOR, only while the 1 s average frame cost is above the 60 FPS budget, and climbs back with
## hysteresis. Pure: frame costs and time come in through `add_frame`, DynamicResolutionDriver
## feeds it and applies the scale to the viewport (the HUD stays native).

const STEP := 0.05
const FLOOR := 0.67
const BUDGET_MS := 16.6
const WINDOW_S := 1.0
## Climb back only when the frame predicted at the next step (pixel cost ~ scale squared) fits this
## share of the budget: a frame just under 16.6 ms does not climb into a frame over it (no flicker
## between two steps every second).
const CLIMB_SHARE := 0.9

var scale := 1.0
var top := 1.0

var _sum_ms := 0.0
var _frames := 0
var _elapsed_s := 0.0


## `top_scale`: the AA mode's own scale (1.0 native, 0.67 FSR2 quality), the most it climbs to.
func _init(top_scale: float = 1.0) -> void:
	top = top_scale
	scale = top_scale


## The lowest scale for a mode whose own scale is `top_scale` (a mode below FLOOR never drops).
static func floor_for(top_scale: float) -> float:
	return minf(FLOOR, top_scale)


## The scale after one window whose average frame cost was `avg_ms`: one STEP down while over the
## budget, one STEP up (capped at `top_scale`) when the predicted cost at the higher scale fits
## CLIMB_SHARE of the budget, else unchanged.
static func next_scale(current: float, avg_ms: float, top_scale: float) -> float:
	var lowest := floor_for(top_scale)
	if avg_ms > BUDGET_MS:
		return maxf(_hundredths(current - STEP), lowest)
	if current >= top_scale:
		return top_scale
	var higher := minf(_hundredths(current + STEP), top_scale)
	var predicted := avg_ms * pow(higher / maxf(current, 0.01), 2.0)
	if predicted <= BUDGET_MS * CLIMB_SHARE:
		return higher
	return current


## Scales are kept on a 0.01 grid (equal to their literals: 0.67 + 0.05 == 0.72).
static func _hundredths(value: float) -> float:
	return roundf(value * 100.0) / 100.0


## Adds one frame's cost (ms) that took `delta_s` seconds; once WINDOW_S has passed, steps the
## scale from the window's average. True when `scale` changed.
func add_frame(frame_ms: float, delta_s: float) -> bool:
	_sum_ms += frame_ms
	_frames += 1
	_elapsed_s += delta_s
	if _elapsed_s < WINDOW_S - 0.0001:  # 60 x 1/60 s in floats may stay just under 1 s
		return false
	var avg := _sum_ms / _frames
	_sum_ms = 0.0
	_frames = 0
	_elapsed_s = 0.0
	var before := scale
	scale = next_scale(scale, avg, top)
	return not is_equal_approx(scale, before)
