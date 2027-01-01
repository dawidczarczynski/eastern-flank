class_name DeploymentSteps
extends Control
## The line under "Place your units", 520 px at 100 % (TASK-359): one part per platoon, blue when it
## is placed. Ignores the mouse.

const SIZE := Vector2(520, 6)
const GAP := 3.0
const EMPTY := Color(HudColors.INK, 0.55)

var total := 0
var done := 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = SIZE * HudSize.factor()
	queue_redraw()


func show_steps(placed: int, of: int) -> void:
	done = placed
	total = of
	queue_redraw()


func _draw() -> void:
	var gap := HudSize.px(GAP)
	var width := (size.x - gap * maxi(total - 1, 0)) / maxi(total, 1)
	for i in total:
		var part := Rect2(i * (width + gap), 0.0, width, size.y)
		draw_rect(part, HudColors.BLUE if i < done else EMPTY)
