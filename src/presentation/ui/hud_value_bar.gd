class_name HudValueBar
extends Control
## The thin bar of the HUD v4 look (move left, ammunition): 54 x 4 px at 100 %.

const BAR := Vector2(54, 4)
## A unit value (attack, armour, speed) that fills the bar of a unit's card.
const FULL_STAT := 8.0

## Length and height in design pixels.
var bar: Vector2
var track := HudColors.TRACK
## Fills from the right end (the enemy's side of the result screen).
var from_right := false
## The filled share, 0 to 1.
var value := 1.0:
	set(share):
		value = clampf(share, 0.0, 1.0)
		queue_redraw()
var color := HudColors.NATO:
	set(ink):
		color = ink
		queue_redraw()


func _init(share := 1.0, ink := HudColors.NATO, bar_size := BAR) -> void:
	bar = bar_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	value = share
	color = ink
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = bar * HudSize.factor()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), track)
	var from := size.x * (1.0 - value) if from_right else 0.0
	draw_rect(Rect2(Vector2(from, 0.0), Vector2(size.x * value, size.y)), color)
