class_name HudPaint
extends RefCounted
## Drawing helpers shared by the HUD v4 parts: text with the dark outline, strength dots, focus
## frame. Lengths and font sizes are in design pixels (100 %), positions in real pixels.

enum Align { LEFT, CENTER, RIGHT }

## Godot outline size that gives the design's 2.5 px stroke (half of it outside the letters).
const OUTLINE := 4.0
const DOT_STEP := 6.5
const DOT_RADIUS := 2.1


## Width for an antialiased line that looks `width` design pixels wide: Godot adds a soft edge.
static func stroke(width: float) -> float:
	return maxf(HudSize.px(width) - 0.6, 0.7)


static func font(bold: bool) -> Font:
	return HudFonts.bold() if bold else HudFonts.regular()


static func text_width(text: String, size: int, bold := false) -> float:
	return font(bold).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, HudSize.font_px(size)).x


## Draws `text` with its baseline at `at`; `outlined` for text that stands on the map.
static func text(
	item: CanvasItem,
	at: Vector2,
	words: String,
	size: int,
	color: Color,
	bold := false,
	align := Align.LEFT,
	outlined := true
) -> void:
	var face := font(bold)
	var pixels := HudSize.font_px(size)
	var width := text_width(words, size, bold)
	var start := at
	if align == Align.CENTER:
		start.x -= width * 0.5
	elif align == Align.RIGHT:
		start.x -= width
	start = start.round()
	if outlined:
		var outline := HudColors.TEXT_OUTLINE
		outline.a *= color.a
		var outline_size := maxi(1, roundi(HudSize.px(OUTLINE)))
		face.draw_string_outline(
			item.get_canvas_item(),
			start,
			words,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			pixels,
			outline_size,
			outline
		)
	face.draw_string(
		item.get_canvas_item(), start, words, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color
	)


## The baseline that centres one line of text of `size` on the height `middle`.
static func centred_baseline(middle: float, size: int, bold := false) -> float:
	var face := font(bold)
	var pixels := HudSize.font_px(size)
	return middle + (face.get_ascent(pixels) - face.get_descent(pixels)) * 0.5


## A thin circle line.
static func ring(
	item: CanvasItem, centre: Vector2, radius: float, color: Color, width: float
) -> void:
	item.draw_circle(centre, radius, color, false, stroke(width), true)


static func dots_width(total: int) -> float:
	return HudSize.px(maxi(total - 1, 0) * DOT_STEP + DOT_RADIUS * 2.0)


## Strength as `total` dots, `filled` of them full, the first one's left edge at `at`.
static func dots(
	item: CanvasItem, at: Vector2, filled: int, total: int, full: Color, empty: Color
) -> void:
	var radius := HudSize.px(DOT_RADIUS)
	for i in total:
		var centre := at + Vector2(radius + HudSize.px(i * DOT_STEP), 0.0)
		if i < filled:
			item.draw_circle(centre, radius, full, true, -1.0, true)
		else:
			ring(item, centre, radius, empty, 0.8)
