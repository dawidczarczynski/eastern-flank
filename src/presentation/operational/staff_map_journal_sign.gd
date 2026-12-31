class_name StaffMapJournalSign
extends Control
## The small sign before a line of the journal (docs/design/hud_v4/screens.html journal()): a
## crosshair for a strike, crossed lines for a battle, an arrow for a move, a circle for politics.

const SIZE := 14.0

var kind: StringName
var ink: Color


func _init(category: StringName, colour: Color) -> void:
	kind = category
	ink = colour
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = Vector2.ONE * HudSize.px(SIZE)
	queue_redraw()


func _draw() -> void:
	var k := HudSize.factor()
	var c := Vector2(SIZE * 0.5, SIZE * 0.5 + 1.0) * k
	var r := 4.5 * k
	var width := 1.3 * k
	match kind:
		&"strike":
			draw_arc(c, r * 0.65, 0.0, TAU, 20, ink, width, true)
			for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				draw_line(c + direction * r * 0.3, c + direction * r * 1.25, ink, width, true)
		&"battle":
			draw_line(c + Vector2(-r, -r), c + Vector2(r, r), ink, width, true)
			draw_line(c + Vector2(-r, r), c + Vector2(r, -r), ink, width, true)
		&"move":
			draw_line(c + Vector2(-r, 0), c + Vector2(r, 0), ink, width, true)
			draw_polyline(
				[c + Vector2(r * 0.3, -r * 0.7), c + Vector2(r, 0), c + Vector2(r * 0.3, r * 0.7)],
				ink,
				width,
				true
			)
		_:
			draw_arc(c, r, 0.0, TAU, 24, ink, width, true)
			draw_line(c + Vector2(-r * 0.6, 0), c + Vector2(r * 0.6, 0), ink, width, true)
