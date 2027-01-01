class_name HudCallBox
extends StyleBox
## The plate of a call to action (docs/design/hud_v4/cta-button.html, variant B): a blue gradient
## with a light edge, a bright line along the top and a glow. HudButton draws the words and arrows.

const CORNER_STEPS := 4

var top: Color
var bottom: Color
var line: Color
## Design pixels at the current HUD size (already scaled).
var radius: float
var glow: float
## Of the whole plate; a dimmed one has no glow.
var alpha := 1.0


func _init(
	top_color: Color, bottom_color: Color, corner: float, glow_size: float, strength := 1.0
) -> void:
	top = top_color
	bottom = bottom_color
	line = HudColors.CALL_LINE
	radius = corner
	glow = glow_size
	alpha = strength


func _draw(item: RID, rect: Rect2) -> void:
	if glow > 0.0:
		var light := StyleBoxFlat.new()
		light.draw_center = false
		light.set_corner_radius_all(roundi(radius))
		light.shadow_color = Color(HudColors.CALL_GLOW, HudColors.CALL_GLOW.a * alpha)
		light.shadow_size = roundi(glow)
		light.draw(item, rect)
	var points := _outline(rect)
	var colors := PackedColorArray()
	for point in points:
		var shade := top.lerp(bottom, (point.y - rect.position.y) / maxf(rect.size.y, 1.0))
		colors.append(Color(shade, shade.a * alpha))
	RenderingServer.canvas_item_add_polygon(item, points, colors)
	var edge := StyleBoxFlat.new()
	edge.draw_center = false
	edge.set_corner_radius_all(roundi(radius))
	edge.set_border_width_all(1)
	edge.border_color = Color(line, line.a * alpha)
	edge.draw(item, rect)
	var shine := Rect2(
		rect.position + Vector2(radius, 1.0), Vector2(rect.size.x - radius * 2.0, 1.0)
	)
	RenderingServer.canvas_item_add_rect(item, shine, Color(1.0, 1.0, 1.0, 0.45 * alpha))


## The glow reaches out of the button.
func _get_draw_rect(rect: Rect2) -> Rect2:
	return rect.grow(glow)


## The rounded rectangle, clockwise.
func _outline(rect: Rect2) -> PackedVector2Array:
	var points := PackedVector2Array()
	var inner := rect.grow(-radius)
	var corners: Array[Vector2] = [
		inner.position,
		Vector2(inner.end.x, inner.position.y),
		inner.end,
		Vector2(inner.position.x, inner.end.y),
	]
	for i in 4:
		for step in CORNER_STEPS + 1:
			var angle := PI + (i + float(step) / CORNER_STEPS) * PI * 0.5
			points.append(corners[i] + Vector2.from_angle(angle) * radius)
	return points
