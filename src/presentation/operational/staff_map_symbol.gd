class_name StaffMapSymbol
extends StaffMapCounter
## A formation on the staff map in the HUD v4 look (TASK-346g, docs/design/hud_v4/hud_and_map.html):
## the frame of HudUnitSymbol (own rectangle, enemy diamond, NATO blue, Russia red) on a stem that
## stands on the formation's place, strength as five dots, the short name beside it. Takes the
## place of the hexagonal counter tile and keeps its states: hovered, selected (ice), moved (pale),
## in contact (amber ring), posture mark, country tag, just joined.

const HIT := Vector2(34, 36)
const DOTS := StaffMapFormations.SEGMENTS
const RING := Vector2(13, 6)
const POSTURE_Y := -15.0  # over the frame
const POSTURE_SIZE := 8.0
const MOVED_ALPHA := 0.6

## The frame's centre relative to the formation's place, screen px (StaffMapSymbolSpread).
var head := Vector2(0, -StaffMapSymbolSpread.LIFT):
	set(value):
		if not head.is_equal_approx(value):
			head = value
			queue_redraw()
## 1 = name on the right, -1 = left, 0 = only when hovered or selected.
var title_side := 1:
	set(value):
		if title_side != value:
			title_side = value
			queue_redraw()
var title := ""


func setup(formation: Formation, viewer_player: int, palette: StaffMapPalette) -> void:
	title = StaffMapForcesModel.short_name(formation)
	super(formation, viewer_player, palette)


## Another language: the short name again, the words are drawn anew.
func refresh_title(formation: Formation) -> void:
	title = StaffMapForcesModel.short_name(formation)
	queue_redraw()


func title_text() -> String:
	return title if country_tag == "" else "%s (%s)" % [title, country_tag]


func title_width() -> float:
	return HudPaint.text_width(title_text(), 11)


func hits(local: Vector2) -> bool:
	return frame_rect().has_point(local)


func body_rect() -> Rect2:
	return frame_rect().merge(Rect2(Vector2(-2, -2), Vector2(4, 4)))


## Screen rects no place name may touch: frame with dots, the stem's foot and the name.
func covered_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = [frame_rect().grow(2.0)]
	rects.append(Rect2(Vector2(-4, -8), Vector2(8, 12)))
	if _shows_title():
		var side := title_side if title_side != 0 else 1
		rects.append(
			StaffMapSymbolSpread.title_rect(head, title_width(), side, HudSize.factor()).grow(2.0)
		)
	for i in rects.size():
		rects[i].position += position
	return rects


## The frame with its dots, relative to the place; a click on it picks the formation.
func frame_rect() -> Rect2:
	var k := HudSize.factor()
	return Rect2(head - HIT * 0.5 * k + Vector2(0.0, 2.0 * k), HIT * k)


func _shows_title() -> bool:
	return hovered or selected or (is_own() and title_side != 0)


func _draw() -> void:
	if _palette == null:
		return
	var k := HudSize.factor()
	var nato := owner_id == 0
	var side := HudColors.side(nato)
	var own := is_own()
	self_modulate.a = MOVED_ALPHA if is_moved() and not selected and not hovered else 1.0
	if in_contact:
		_draw_contact(k)
	var dots_y := (14.0 if own else 17.0) * k
	draw_line(head + Vector2(0.0, dots_y), Vector2.ZERO, Color(side, 0.8), maxf(1.0, k), true)
	draw_circle(Vector2.ZERO, 2.0 * k, side, true, -1.0, true)
	var fill := HudColors.NATO_FILL if nato else HudColors.RUSSIA_FILL
	if selected:
		fill = HudColors.ICE if nato else HudColors.RUSSIA
	elif hovered:
		fill = Color(side.darkened(0.25), 0.95)
	var outline := PackedVector2Array()
	for point in HudUnitSymbol.frame(own):
		outline.append(head + point * k)
	draw_colored_polygon(outline, fill)
	outline.append(outline[0])
	draw_polyline(outline, side, HudPaint.stroke(1.3), true)
	var glyph: StringName = MenuContinuePage.CLASS_GLYPHS.get(String(formation_class), &"")
	var ink := HudColors.INK if selected else side
	HudUnitSymbol.draw_glyph(self, glyph, head, ink, k * (1.0 if own else 0.75))
	var dot := HudColors.ICE if nato else HudColors.RUSSIA_DOT
	var dots_at := head + Vector2(-HudPaint.dots_width(DOTS) * 0.5, dots_y)
	HudPaint.dots(self, dots_at, lit_segments(), DOTS, dot, dot)
	if _shows_title():
		_draw_title(k, nato)
	if show_posture and own and posture != &"":
		StaffMapPostureGlyphs.draw(
			self,
			posture,
			head + Vector2(0.0, POSTURE_Y * k),
			POSTURE_SIZE * k,
			HudColors.ICE,
			HudPaint.stroke(1.3)
		)
	if pulse_left > 0.0:
		var t := 1.0 - pulse_left / PULSE_SECONDS
		HudPaint.ring(self, head, (18.0 + PULSE_GROW * t) * k, Color(HudColors.WARN, 1.0 - t), 2.0)


func _draw_title(k: float, nato: bool) -> void:
	var side := title_side if title_side != 0 else 1
	var rect := StaffMapSymbolSpread.title_rect(head, title_width(), side, k)
	var at := Vector2(rect.position.x, HudPaint.centred_baseline(head.y, 11))
	HudPaint.text(self, at, title_text(), 11, Color.WHITE if nato else HudColors.RUSSIA_TEXT)


## An amber dashed ring on the ground around the place.
func _draw_contact(k: float) -> void:
	var points := PackedVector2Array()
	for i in RING_SEGMENTS + 1:
		points.append(Vector2.from_angle(TAU * i / RING_SEGMENTS) * RING * k)
	for i in range(0, RING_SEGMENTS, 2):
		draw_line(points[i], points[i + 1], HudColors.WARN, HudPaint.stroke(1.6), true)
