class_name HudOrderArc
extends Control
## Orders as circles in an arc beside a place with their words next to them, no panel: the HUD v4
## look shared by the operational map (StaffMapOrderArc) and the battle (BattleOrderArc). A subclass
## says where the circles stand (`circle_at`). Slots come as dictionaries {"key", "action", "label"
## (translation keys), "icon", "enabled", "empty"}; the owner moves the arc and decides what the
## signals mean. Between the circles the map keeps its clicks.

signal slot_hovered(slot: int)
signal slot_pressed(slot: int)
## A right click on a slot.
signal dismissed

const SLOT_COUNT := 6  # keys 1 - 6
const CIRCLE := 13.0
const LABEL_GAP := 7.0
const FONT_SIZE := 12
const NOTE_SIZE := 10
const NOTE_BELOW := 12.0  # from the middle of the words to the middle of the note
const NOTE_HALF := 7.0
const DIM_ALPHA := 0.6
const CIRCLE_FILL := Color(10 / 255.0, 52 / 255.0, 98 / 255.0, 0.85)

const ICON_STROKE := 1.5
## Stroke icons in a 24 x 24 box, for those OrderIcons does not have; circles are [centre x, centre
## y, radius].
const ICON_LINES := {
	&"attack": [[2, 12, 7, 12], [17, 12, 22, 12], [12, 2, 12, 7], [12, 17, 12, 22]],
	&"info": [[12, 10.5, 12, 17.5], [12, 6.5, 12, 8.3]],
	&"march":
	[[2, 12, 6, 12], [9, 12, 13, 12], [16, 12, 21, 12], [16, 7, 21, 12], [16, 17, 21, 12]],
	&"defend": [[2, 12, 13, 12]],
	&"cancel": [[6, 6, 18, 18], [18, 6, 6, 18]],
}
const ICON_CIRCLES := {
	&"attack": [[12, 12, 6], [12, 12, 1]],
	&"info": [[12, 12, 9.5]],
}
## Arcs [centre x, centre y, radius, from angle, to angle] (radians).
const ICON_ARCS := {
	&"defend": [[13, 12, 7, -1.1, 1.1]],
}

var slots: Array[Dictionary] = []:
	set(value):
		slots = value
		queue_redraw()
## Slot drawn in the hover state, -1 = none.
var hovered := -1:
	set(value):
		if value == hovered:
			return
		hovered = value
		mouse_default_cursor_shape = (
			Control.CURSOR_FORBIDDEN if value >= 0 and not _enabled(value) else Control.CURSOR_ARROW
		)
		queue_redraw()
var _left := false  # the words stand at the left of the place


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


## Middle of the circle of `slot`, from the middle of the control.
func circle_at(_slot: int) -> Vector2:
	return Vector2.ZERO


## Slots drawn, in order.
func shown() -> Array[int]:
	var result: Array[int] = []
	for i in slots.size():
		if not _is_empty(i):
			result.append(i)
	return result


func label_of(slot: int) -> String:
	var parts := PackedStringArray()
	for key: Variant in slots[slot].get("label", []):
		parts.append(tr(String(key)))
	return " ".join(parts)


## A second, small line under the words; "" = none.
func note_of(_slot: int) -> String:
	return ""


## What stands in the circle of a slot instead of its number: an icon (OrderIcons or one of
## the tables above); &"" = the number.
func icon_of(_slot: int) -> StringName:
	return &""


## Whether the circle of `slot` is filled with ice.
func is_lit(slot: int) -> bool:
	return slot == hovered and _enabled(slot)


## Screen rects of the circles with their words.
func covered_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for slot in shown():
		var rect := _slot_rect(slot)
		rect.position += position + size * 0.5
		rects.append(rect)
	return rects


func _has_point(point: Vector2) -> bool:
	return _usable_slot_at(point) >= 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and hovered != -1:
		hovered = -1
		slot_hovered.emit(-1)


func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		var under := _usable_slot_at(motion.position)
		if under != hovered:
			hovered = under
			slot_hovered.emit(under)
		return
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return
	if button.button_index == MOUSE_BUTTON_LEFT:
		var slot := _usable_slot_at(button.position)
		if slot >= 0:
			slot_pressed.emit(slot)
		else:
			dismissed.emit()
		accept_event()
	elif button.button_index == MOUSE_BUTTON_RIGHT:
		dismissed.emit()
		accept_event()


func _is_empty(slot: int) -> bool:
	return slot >= slots.size() or bool(slots[slot].get("empty", true))


func _enabled(slot: int) -> bool:
	return slot < slots.size() and bool(slots[slot].get("enabled", false))


## The non-empty slot under a local point, else -1.
func _usable_slot_at(point: Vector2) -> int:
	var at := point - size * 0.5
	for slot in shown():
		if not _is_empty(slot) and _slot_rect(slot).has_point(at):
			return slot
	return -1


## Width of the words of `slot` with everything beside its circle.
func words_width(slot: int) -> float:
	var width := HudPaint.text_width(label_of(slot), FONT_SIZE)
	if icon_of(slot) != &"":
		width += HudPaint.text_width(_number(slot), NOTE_SIZE)
	return maxf(width, HudPaint.text_width(note_of(slot), NOTE_SIZE))


## Circle and words together.
func _slot_rect(slot: int) -> Rect2:
	var centre := circle_at(slot)
	var radius := HudSize.px(CIRCLE)
	var long := radius + HudSize.px(LABEL_GAP) + words_width(slot)
	var from := centre.x - long if _left else centre.x - radius
	var below := radius
	if note_of(slot) != "":
		below = maxf(radius, HudSize.px(NOTE_BELOW + NOTE_HALF))
	return Rect2(from, centre.y - radius, long + radius, radius + below)


func _number(slot: int) -> String:
	return "%d  " % (slot + 1) if _left else "  %d" % (slot + 1)


func _draw() -> void:
	draw_set_transform(size * 0.5)
	for slot in shown():
		_draw_order(slot)


func _draw_order(slot: int) -> void:
	var radius := HudSize.px(CIRCLE)
	var centre := circle_at(slot)
	var usable := _enabled(slot)
	var alpha := 1.0 if usable or slot == hovered else DIM_ALPHA
	var lit := is_lit(slot)
	var fill := HudColors.ICE if lit else Color(CIRCLE_FILL, CIRCLE_FILL.a * alpha)
	draw_circle(centre, radius, fill, true, -1.0, true)
	if not lit:
		HudPaint.ring(self, centre, radius, Color(HudColors.LINE, 0.6 * alpha), 1.0)
	var ink := HudColors.INK if lit else Color(HudColors.ICE, alpha)
	var middle := HudPaint.centred_baseline(centre.y, FONT_SIZE)
	var icon := icon_of(slot)
	if icon != &"":
		_draw_icon(icon, centre, ink, HudSize.px(15.0))
	else:
		var number := str(slot + 1)
		HudPaint.text(
			self,
			Vector2(centre.x, middle),
			number,
			FONT_SIZE,
			ink,
			false,
			HudPaint.Align.CENTER,
			not lit
		)
	var side := -1.0 if _left else 1.0
	var align := HudPaint.Align.RIGHT if _left else HudPaint.Align.LEFT
	var beside := centre.x + side * (radius + HudSize.px(LABEL_GAP))
	var refused := slot == hovered and not usable
	var words := label_of(slot)
	var colour := Color(HudColors.WARN_TEXT if refused else HudColors.ICE, alpha)
	HudPaint.text(self, Vector2(beside, middle), words, FONT_SIZE, colour, false, align)
	if icon != &"":
		var past := beside + side * HudPaint.text_width(words, FONT_SIZE)
		var soft := Color(HudColors.SOFT, alpha)
		HudPaint.text(self, Vector2(past, middle), _number(slot), NOTE_SIZE, soft, false, align)
	var note := note_of(slot)
	if note != "":
		var line := HudPaint.centred_baseline(centre.y + HudSize.px(NOTE_BELOW), NOTE_SIZE)
		var pale := HudColors.WARN_TEXT if refused else Color(HudColors.SOFT, 0.9)
		HudPaint.text(self, Vector2(beside, line), note, NOTE_SIZE, pale, false, align)


## An icon centred on `center`: an order icon (OrderIcons, tinted) or one of ICON_LINES /
## ICON_CIRCLES / ICON_ARCS.
func _draw_icon(icon: StringName, center: Vector2, color: Color, side: float) -> void:
	if OrderIcons.has_icon(icon):
		var texture := OrderIcons.texture(icon)
		if texture != null:
			var box := Vector2.ONE * side
			draw_texture_rect(texture, Rect2((center - box * 0.5).round(), box), false, color)
		return
	var scale := side / 24.0
	var origin := center - Vector2(12, 12) * scale
	for line: Array in ICON_LINES.get(icon, []):
		var a := origin + Vector2(line[0], line[1]) * scale
		var b := origin + Vector2(line[2], line[3]) * scale
		draw_line(a, b, color, ICON_STROKE, true)
	for circle: Array in ICON_CIRCLES.get(icon, []):
		var c := origin + Vector2(circle[0], circle[1]) * scale
		var radius: float = circle[2] * scale
		if radius <= 1.5:
			draw_circle(c, radius, color, true, -1.0, true)
		else:
			draw_arc(c, radius, 0.0, TAU, 32, color, ICON_STROKE, true)
	for arc: Array in ICON_ARCS.get(icon, []):
		var c := origin + Vector2(arc[0], arc[1]) * scale
		draw_arc(c, arc[2] * scale, arc[3], arc[4], 16, color, ICON_STROKE, true)
