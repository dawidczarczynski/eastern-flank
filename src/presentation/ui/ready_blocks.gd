class_name ReadyBlocks
extends Control
## The ready-unit counter of the end-turn module: one 14 x 8 block per living unit, filled in
## the faction colour for a unit that can still act, a 1 px inset outline for one that is done.
## Past MAX_BLOCKS units (vehicle-level battles, TASK-304) the strip keeps the width of that many:
## the blocks shrink, and below MIN_BLOCK it is one bar filled to the ready share.

const BLOCK := Vector2(14, 8)
const GAP := 3.0
## Eight blocks: a wider strip pushes END TURN past the edge of a 1280 px window.
const MAX_BLOCKS := 8
const MAX_WIDTH := MAX_BLOCKS * (BLOCK.x + GAP) - GAP
## Shrunken blocks: at least this wide, this far apart (whole pixels, so every gap is drawn).
const MIN_BLOCK := 3.0
const SMALL_GAP := 1.0

var ready_count := 0
var total := 0
var color := UiPalette.NEUTRAL_FACTION
## Block drawn in amber: the unit picked in the deployment phase; -1 = none.
var picked := -1:
	set(value):
		picked = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Shows `ready_units` filled blocks out of `total_units` in `fill_color`.
func set_counts(ready_units: int, total_units: int, fill_color: Color) -> void:
	ready_count = clampi(ready_units, 0, maxi(total_units, 0))
	total = maxi(total_units, 0)
	color = fill_color
	update_minimum_size()
	queue_redraw()


## True when the units are too many for separate blocks.
func is_continuous() -> bool:
	return total > floori((MAX_WIDTH + SMALL_GAP) / (MIN_BLOCK + SMALL_GAP))


## The rectangle of block `i` (not used by a continuous strip).
func block_rect(i: int) -> Rect2:
	if total <= MAX_BLOCKS:
		return Rect2(Vector2(i * (BLOCK.x + GAP), 0), BLOCK)
	var pitch := (MAX_WIDTH + SMALL_GAP) / total
	var from := floorf(i * pitch)
	return Rect2(from, 0, floorf((i + 1) * pitch) - from - SMALL_GAP, BLOCK.y)


## Filled width of a continuous strip; one ready unit still shows as a pixel.
func fill_width() -> float:
	if ready_count == 0 or total == 0:
		return 0.0
	return maxf(roundf(MAX_WIDTH * ready_count / total), 1.0)


func _get_minimum_size() -> Vector2:
	return Vector2(maxf(mini(total, MAX_BLOCKS) * (BLOCK.x + GAP) - GAP, 0.0), BLOCK.y)


func _draw() -> void:
	if is_continuous():
		var strip := Rect2(0, 0, MAX_WIDTH, BLOCK.y)
		draw_rect(strip.grow(-0.5), UiPalette.READY_EMPTY, false, 1.0)
		draw_rect(Rect2(0, 0, fill_width(), BLOCK.y), color)
		return
	for i in total:
		var rect := block_rect(i)
		if i == picked:
			draw_rect(rect, UiPalette.AMBER)
		elif i < ready_count:
			draw_rect(rect, color)
		else:
			draw_rect(rect.grow(-0.5), UiPalette.READY_EMPTY, false, 1.0)
