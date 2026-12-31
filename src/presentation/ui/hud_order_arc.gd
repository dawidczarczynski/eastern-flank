class_name HudOrderArc
extends RadialRing
## Orders as circles in an arc beside a place with their words next to them, no panel: the HUD v4
## look shared by the operational map (StaffMapOrderArc) and the battle (BattleOrderArc). Same
## slots, signals and keys as the RadialRing it stands in for. A subclass says where the circles
## stand (`circle_at`). Between the circles the map keeps its clicks.

const CIRCLE := 13.0
const LABEL_GAP := 7.0
const FONT_SIZE := 12
const NOTE_SIZE := 10
const NOTE_BELOW := 12.0  # from the middle of the words to the middle of the note
const NOTE_HALF := 7.0
const DIM_ALPHA := 0.6
const CIRCLE_FILL := Color(10 / 255.0, 52 / 255.0, 98 / 255.0, 0.85)

var _left := false  # the words stand at the left of the place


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


## What stands in the circle of a slot instead of its number: an icon (RadialRing); &"" = the
## number.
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
