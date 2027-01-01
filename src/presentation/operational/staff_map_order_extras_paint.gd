class_name StaffMapOrderExtrasPaint
extends RefCounted
## Draws the far-zoom stub of an order (StaffMapOrderExtras.stub, TASK-153 stage 2) onto a
## CanvasItem (StaffMapRouteMarks).


## The far-zoom stub `stub` ({from, to}, StaffMapOrderExtras.stub) with a chevron head at its end:
## a dark casing under the line colour, like the ribbon.
static func stub(canvas: CanvasItem, stub_line: Dictionary, colour: Color, ink: Color) -> void:
	var from: Vector2 = stub_line["from"]
	var to: Vector2 = stub_line["to"]
	var along := (to - from).normalized()
	var side := Vector2(-along.y, along.x)
	var head := PackedVector2Array(
		[to + along * 7.0, to - along * 3.0 + side * 7.0, to - along * 3.0 - side * 7.0]
	)
	canvas.draw_line(from, to, Color(ink, 0.85), 5.6, true)
	canvas.draw_line(from, to, colour, 3.0, true)
	canvas.draw_colored_polygon(head, colour)
	var closed := head.duplicate()
	closed.append(head[0])
	canvas.draw_polyline(closed, Color(ink, 0.9), 1.0, true)
