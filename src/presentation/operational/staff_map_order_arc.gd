class_name StaffMapOrderArc
extends RadialRing
## The orders of the staff map in the HUD v4 look (docs/design/hud_v4/map_windows.html): numbered
## circles in an arc beside the place, the words next to them, no panel. Same slots, signals and
## keys as the RadialRing it stands in for. Without an order the place of "Cancel order" stays,
## dimmed. An order that is not possible says why when it is pointed at.

const RADIUS := 52.0  # at least; grows with the number of orders
const STEP := 34.0  # from circle to circle, downwards
const CIRCLE := 13.0
const LABEL_GAP := 7.0
const FONT_SIZE := 12
const DIM_ALPHA := 0.6
const CIRCLE_FILL := Color(10 / 255.0, 52 / 255.0, 98 / 255.0, 0.85)

var _left := false  # the words stand at the left of the place


## Puts the arc beside `point`, on the side where its words fit into `clear`.
func place(point: Vector2, clear: Rect2) -> void:
	_left = point.x + reach() > clear.end.x and point.x - reach() >= clear.position.x
	var half := HudSize.px(_radius() + CIRCLE + 4.0)
	size = Vector2(reach() * 2.0, half * 2.0)
	custom_minimum_size = size
	var top := clampf(
		point.y, clear.position.y + half, maxf(clear.end.y - half, clear.position.y + half)
	)
	position = (Vector2(point.x, top) - size * 0.5).round()
	queue_redraw()


## Width the arc takes beside its place.
func reach() -> float:
	var widest := 0.0
	for slot in shown():
		widest = maxf(widest, HudPaint.text_width(label_of(slot), FONT_SIZE))
	return HudSize.px(_radius() + CIRCLE + LABEL_GAP + 4.0) + widest


## Slots drawn, in order: the ones with an action and the empty "Cancel order".
func shown() -> Array[int]:
	var result: Array[int] = []
	for i in slots.size():
		if not _is_empty(i) or _is_missing_cancel(i):
			result.append(i)
	return result


## "Attack"; with the reason behind it when the order is not possible and pointed at.
func label_of(slot: int) -> String:
	if _is_missing_cancel(slot):
		return tr("Cancel order, none given")
	var parts := PackedStringArray()
	for key: Variant in slots[slot].get("label", []):
		parts.append(tr(String(key)))
	var words := " ".join(parts)
	var reason := String(slots[slot].get("reason", ""))
	if slot == hovered and reason != "":
		words += ". " + reason
	return words


## Middle of the circle of `slot`, from the middle of the control.
func circle_at(slot: int) -> Vector2:
	var order := shown()
	var y := (order.find(slot) - (order.size() - 1) * 0.5) * STEP
	var radius := _radius()
	var at := Vector2(sqrt(radius * radius - y * y), y) * HudSize.factor()
	return Vector2(-at.x, at.y) if _left else at


## Radius that holds every circle, design px.
func _radius() -> float:
	return maxf(RADIUS, (shown().size() - 1) * 0.5 * STEP * 1.1)


func _is_missing_cancel(slot: int) -> bool:
	return (
		slot == StaffMapOrderRingModel.SLOT_CANCEL
		and _is_empty(slot)
		and not _is_empty(StaffMapOrderRingModel.SLOT_CANCEL - 1)
	)


func _has_point(point: Vector2) -> bool:
	return _usable_slot_at(point) >= 0


func _usable_slot_at(point: Vector2) -> int:
	var at := point - size * 0.5
	for slot in shown():
		if not _is_empty(slot) and _slot_rect(slot).has_point(at):
			return slot
	return -1


## Screen rects of the circles with their words.
func covered_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for slot in shown():
		var rect := _slot_rect(slot)
		rect.position += position + size * 0.5
		rects.append(rect)
	return rects


## Circle and words together.
func _slot_rect(slot: int) -> Rect2:
	var centre := circle_at(slot)
	var radius := HudSize.px(CIRCLE)
	var long := radius + HudSize.px(LABEL_GAP) + HudPaint.text_width(label_of(slot), FONT_SIZE)
	var from := centre.x - long if _left else centre.x - radius
	return Rect2(from, centre.y - radius, long + radius, radius * 2.0)


func _draw() -> void:
	draw_set_transform(size * 0.5)
	var radius := HudSize.px(CIRCLE)
	for slot in shown():
		var centre := circle_at(slot)
		var usable := _enabled(slot)
		var alpha := 1.0 if usable or slot == hovered else DIM_ALPHA
		var chosen := slot == hovered and usable
		draw_circle(
			centre,
			radius,
			HudColors.ICE if chosen else Color(CIRCLE_FILL, CIRCLE_FILL.a * alpha),
			true,
			-1.0,
			true
		)
		if not chosen:
			HudPaint.ring(self, centre, radius, Color(HudColors.LINE, 0.6 * alpha), 1.0)
		var middle := HudPaint.centred_baseline(centre.y, FONT_SIZE)
		HudPaint.text(
			self,
			Vector2(centre.x, middle),
			str(slot + 1),
			FONT_SIZE,
			HudColors.INK if chosen else Color(HudColors.ICE, alpha),
			false,
			HudPaint.Align.CENTER,
			not chosen
		)
		var side := -1.0 if _left else 1.0
		HudPaint.text(
			self,
			Vector2(centre.x + side * (radius + HudSize.px(LABEL_GAP)), middle),
			label_of(slot),
			FONT_SIZE,
			Color(HudColors.WARN_TEXT if slot == hovered and not usable else HudColors.ICE, alpha),
			false,
			HudPaint.Align.RIGHT if _left else HudPaint.Align.LEFT
		)
