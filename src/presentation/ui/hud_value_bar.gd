class_name HudValueBar
extends Control
## The thin bar of the HUD v4 look (move left, ammunition): 54 x 4 px at 100 %.

const BAR := Vector2(54, 4)

## The filled share, 0 to 1.
var value := 1.0:
	set(share):
		value = clampf(share, 0.0, 1.0)
		queue_redraw()
var color := HudColors.NATO:
	set(ink):
		color = ink
		queue_redraw()


func _init(share := 1.0, ink := HudColors.NATO) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	value = share
	color = ink
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = Vector2(HudSize.px(BAR.x), HudSize.px(BAR.y))
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), HudColors.TRACK)
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * value, size.y)), color)
