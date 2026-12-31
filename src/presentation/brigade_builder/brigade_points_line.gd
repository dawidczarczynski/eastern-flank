class_name BrigadePointsLine
extends Control
## The points line on top of the brigade builder, 760 x 64 px at 100 %: what is used, what the
## drag in progress would cost or free, a tick every 50 points.

const SIZE := Vector2(760, 64)
const FROM := 70.0
const LENGTH := 620.0
const TRACK_Y := 34.0
const TICK := 50
const TRACK := Color(222 / 255.0, 241 / 255.0, 1.0, 0.3)
const TICK_INK := Color(222 / 255.0, 241 / 255.0, 1.0, 0.7)
const FREED := Color("#5f86ab")

var points := 0
var budget := 350
var delta := 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudSize.track(self)


func apply_hud_size() -> void:
	size = SIZE * HudSize.factor()
	queue_redraw()


func show_points(used: int, limit: int, change := 0) -> void:
	points = used
	budget = limit
	delta = change
	queue_redraw()


## What the line says above the track.
func words() -> String:
	var after := points + delta
	if delta != 0:
		return String(tr("BRIGADE_OF_POINTS %d %d")) % [after, budget]
	if points == budget:
		return String(tr("BRIGADE_ALL_USED %d")) % budget
	if points > budget:
		return BrigadeBuilderText.counted("BRIGADE_OVER", points - budget)
	return BrigadeBuilderText.counted("BRIGADE_LEFT", budget - points)


func _x(value: int) -> float:
	return HudSize.px(FROM + clampf(float(value) / budget, 0.0, 1.0) * LENGTH)


func _draw() -> void:
	var after := points + delta
	var over := after > budget
	var ink := HudColors.RUSSIA_DOT if over else Color.WHITE
	var middle := HudSize.px(380.0)
	HudPaint.text(
		self, Vector2(middle, HudSize.px(16.0)), words(), 14, ink, true, HudPaint.Align.CENTER
	)
	var y := HudSize.px(TRACK_Y)
	var width := HudSize.px(7.0)
	draw_line(Vector2(_x(0), y), Vector2(_x(budget), y), TRACK, width)
	var kept := mini(points, after)
	if kept > 0:
		draw_line(Vector2(_x(0), y), Vector2(_x(kept), y), HudColors.BLUE, width)
	if delta != 0:
		var change := HudColors.RUSSIA if over else (FREED if delta < 0 else Color.WHITE)
		draw_line(Vector2(_x(kept), y), Vector2(_x(maxi(points, after)), y), change, width)
	for value in range(0, budget + 1, TICK):
		var major := value == 0 or value == budget
		var top := Vector2(_x(value), HudSize.px(40.0))
		draw_line(top, top + Vector2(0, HudSize.px(7.0 if major else 4.0)), TICK_INK, 1.0)
		HudPaint.text(
			self,
			Vector2(_x(value), HudSize.px(57.0)),
			str(value),
			10,
			HudColors.SOFT,
			false,
			HudPaint.Align.CENTER
		)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		queue_redraw()
