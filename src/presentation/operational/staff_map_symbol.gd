class_name StaffMapSymbol
extends Control
## A formation on the staff map (TASK-092b, TASK-346g; look: docs/design/hud_v4/hud_and_map.html):
## the frame of HudUnitSymbol (own rectangle, enemy diamond, NATO blue, Russia red) on a stem that
## stands on the formation's place, strength as five dots, the short name beside it. States:
## hovered, selected (ice), moved (pale), in contact (amber ring), posture mark, country tag, just
## joined. The control's origin is the formation's place; ignores the mouse - picking is a 2D hit
## test in StaffMapCounters.

const HIT := Vector2(34, 36)
const DOTS := StaffMapFormations.SEGMENTS
const RING := Vector2(13, 6)
const POSTURE_Y := -15.0  # over the frame
const POSTURE_SIZE := 8.0
const MOVED_ALPHA := 0.6
const RING_SEGMENTS := 28
const PULSE_SECONDS := 1.6
const PULSE_GROW := 26.0

var formation_id: StringName
var formation_class: StringName
var relation := StaffMapFormations.OWN
var owner_id := 0
var strength := 0
var max_strength := 0

var hovered := false:
	set(value):
		if hovered != value:
			hovered = value
			queue_redraw()
var selected := false:
	set(value):
		if selected != value:
			selected = value
			queue_redraw()
## The formation moved this turn (TASK-092e): pale, own side only.
var moved := false:
	set(value):
		if moved != value:
			moved = value
			queue_redraw()
## The formation is in contact (TASK-092e): a dashed ring on the ground.
var in_contact := false:
	set(value):
		if in_contact != value:
			in_contact = value
			queue_redraw()
## Country of origin of a joined ally (TASK-118): its ISO code stands behind the name.
var country_tag := "":
	set(value):
		if country_tag != value:
			country_tag = value
			queue_redraw()
## The formation's posture (TASK-158), drawn on own symbols while `show_posture` (zoom level 1
## and closer).
var posture: StringName = &"":
	set(value):
		if posture != value:
			posture = value
			queue_redraw()
var show_posture := false:
	set(value):
		if show_posture != value:
			show_posture = value
			queue_redraw()
## Remaining seconds of the "just joined" pulse ring (0 = none).
var pulse_left := 0.0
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


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	set_process(false)


func setup(formation: Formation, viewer_player: int) -> void:
	formation_id = formation.id
	name = String(formation.id)
	formation_class = formation.definition.formation_class
	title = StaffMapForcesModel.short_name(formation)
	set_viewer(formation.owner_id, viewer_player)
	set_strength(formation.strength(), formation.max_strength())


func set_viewer(p_owner_id: int, viewer_player: int) -> void:
	owner_id = p_owner_id
	relation = StaffMapFormations.viewer_relation(p_owner_id, viewer_player)
	queue_redraw()


func set_strength(value: int, maximum: int) -> void:
	strength = value
	max_strength = maximum
	queue_redraw()


func is_own() -> bool:
	return relation == StaffMapFormations.OWN


func lit_segments() -> int:
	return StaffMapFormations.lit_segments(strength, max_strength)


## Drawn as moved (own formations only: the other side's moves are not shown).
func is_moved() -> bool:
	return moved and is_own()


## A short expanding amber ring: the formation has just appeared (TASK-118).
func start_pulse() -> void:
	pulse_left = PULSE_SECONDS
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	pulse_left = maxf(pulse_left - delta, 0.0)
	if pulse_left <= 0.0:
		set_process(false)
	queue_redraw()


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
	if formation_id == &"":
		return
	var k := HudSize.factor()
	var nato := owner_id == 0
	var side := HudColors.side(nato)
	var own := is_own()
	self_modulate.a = MOVED_ALPHA if is_moved() and not selected and not hovered else 1.0
	if in_contact:
		_draw_contact(k)
	var stem := head + Vector2(0.0, HudUnitSymbol.dots_below(own))
	draw_line(stem, Vector2.ZERO, Color(side, 0.8), maxf(1.0, k), true)
	draw_circle(Vector2.ZERO, 2.0 * k, side, true, -1.0, true)
	var glyph: StringName = MenuContinuePage.CLASS_GLYPHS.get(String(formation_class), &"")
	HudUnitSymbol.draw_mark(self, head, nato, own, glyph, lit_segments(), DOTS, selected, hovered)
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
