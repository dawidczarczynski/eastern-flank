class_name StaffMapOrderArc
extends HudOrderArc
## The orders of the staff map in the HUD v4 look (docs/design/hud_v4/map_windows.html): numbered
## circles in an arc beside the place. Without an order the place of "Cancel order" stays, dimmed.
## An order that is not possible says why when it is pointed at.

const RADIUS := 52.0  # at least; grows with the number of orders
const STEP := 34.0  # from circle to circle, downwards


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
		widest = maxf(widest, words_width(slot))
	return HudSize.px(_radius() + CIRCLE + LABEL_GAP + 4.0) + widest


## The slots with an action and the empty "Cancel order".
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
	var words := super(slot)
	var reason := String(slots[slot].get("reason", ""))
	if slot == hovered and reason != "":
		words += ". " + reason
	return words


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
