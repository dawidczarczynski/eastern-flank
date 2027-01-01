class_name StaffMapNote
extends RefCounted
## A few words on a small HUD v4 panel beside or above a mark of the staff map (border incidents,
## closed country, two orders to one place): a bold `title` (may be "") and wrapped `words`.
## Drawn onto the CanvasItem of the marks, always inside the screen.

const TEXT_SIZE := 11
const WIDTH := 200.0
const PAD := Vector2(9, 6)
const EDGE := 4.0


## At the right of `at`, `gap` pixels away; at the left when there is no room.
static func beside(
	canvas: CanvasItem,
	at: Vector2,
	gap: float,
	title: String,
	words: String,
	title_ink := HudColors.WARN_TEXT
) -> void:
	var extent := size_of(title, words)
	var corner := at + Vector2(gap, -extent.y * 0.5)
	if corner.x + extent.x > canvas.get_viewport_rect().size.x - EDGE:
		corner.x = at.x - gap - extent.x
	_draw(canvas, corner, extent, title, words, title_ink)


## Over `foot` (the middle of its lower edge); when the bars at the top of the screen are in the
## way its upper edge is at `below` instead.
static func above(
	canvas: CanvasItem,
	foot: Vector2,
	title: String,
	words: String,
	title_ink := HudColors.WARN_TEXT,
	below := INF
) -> void:
	var extent := size_of(title, words)
	var corner := foot - Vector2(extent.x * 0.5, extent.y)
	if below != INF and corner.y < StaffMapInsets.top:
		corner.y = below
	_draw(canvas, corner, extent, title, words, title_ink)


static func size_of(title: String, words: String) -> Vector2:
	var lines := _wrapped(words)
	var width := maxf(lines.x, HudPaint.text_width(title, TEXT_SIZE, true))
	var pad := PAD * HudSize.factor()
	return Vector2(width, lines.y + _title_height(title)) + pad * 2.0


static func _title_height(title: String) -> float:
	return HudPaint.font(true).get_height(HudSize.font_px(TEXT_SIZE)) if title != "" else 0.0


static func _wrapped(words: String) -> Vector2:
	return HudPaint.font(false).get_multiline_string_size(
		words, HORIZONTAL_ALIGNMENT_LEFT, HudSize.px(WIDTH), HudSize.font_px(TEXT_SIZE)
	)


static func _draw(
	canvas: CanvasItem, corner: Vector2, extent: Vector2, title: String, words: String, ink: Color
) -> void:
	var room := (canvas.get_viewport_rect().size - extent - Vector2.ONE * EDGE).max(
		Vector2.ONE * EDGE
	)
	var place := corner.clamp(Vector2.ONE * EDGE, room).round()
	var box := StyleBoxFlat.new()
	box.bg_color = HudColors.PANEL
	box.set_corner_radius_all(roundi(HudSize.px(HudPanel.RADIUS)))
	canvas.draw_style_box(box, Rect2(place, extent))
	var at := place + PAD * HudSize.factor()
	var pixels := HudSize.font_px(TEXT_SIZE)
	if title != "":
		var baseline := at + Vector2(0.0, HudPaint.font(true).get_ascent(pixels))
		HudPaint.text(canvas, baseline, title, TEXT_SIZE, ink, true, HudPaint.Align.LEFT, false)
		at.y += _title_height(title)
	canvas.draw_multiline_string(
		HudPaint.font(false),
		at + Vector2(0.0, HudPaint.font(false).get_ascent(pixels)),
		words,
		HORIZONTAL_ALIGNMENT_LEFT,
		HudSize.px(WIDTH),
		pixels,
		-1,
		HudColors.ICE
	)
