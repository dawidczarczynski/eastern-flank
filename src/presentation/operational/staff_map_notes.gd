class_name StaffMapNotes
extends Control
## The words of the HUD v4 look that stand on the staff map (TASK-346g): "Reach this turn" at the
## outline of the reach, and the likely attack – a red dashed line from the enemy to the place, with
## who, when and the odds beside it. Screen space, drawn again only when something changed.

const REACH_SIZE := 10
const TITLE_SIZE := 12
const ROW_SIZE := 11
const ROW_HEIGHT := 15.0
const COLUMN_GAP := 12.0
const BEND := 0.16
const CURVE_STEPS := 24
## Places tried for the text, from the threatened point (design px, corner nearest to it).
const SPOTS: Array[Vector2] = [
	Vector2(30, -6), Vector2(-30, -6), Vector2(30, 26), Vector2(-30, 26), Vector2(30, -70)
]
const TIGHT_SPOTS: Array[Vector2] = [Vector2(-30, -70), Vector2(30, 60), Vector2(-30, 60)]

var _reach_at := Vector3.INF
var _threat := {}  # {from: StringName, at: Vector3, title, rows: Array of [label, value]}
var _reach_point := Vector2.INF
var _from := Vector2.INF
var _to := Vector2.INF
var _text_rect := Rect2()
var _spot := 0  # the place the text took last: it stays there as long as it fits


func _init() -> void:
	name = "Notes"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## Where the reach caption stands; Vector3.INF = none. True when it changed.
func set_reach(at: Vector3) -> bool:
	if at == _reach_at:
		return false
	_reach_at = at
	return true


## The likely attack ({} = none), see `_threat`.
func set_threat(threat: Dictionary) -> void:
	_threat = threat
	_spot = 0


func threat() -> Dictionary:
	return _threat


## Puts everything where the camera shows it. `from` = the enemy symbol's place on the screen,
## `clear` = the screen no bar covers, `obstacles` = symbols and times the text must not touch.
func layout(project: Callable, from: Vector2, clear: Rect2, obstacles: Array[Rect2]) -> void:
	_reach_point = project.call(_reach_at) if _reach_at.is_finite() else Vector2.INF
	if _reach_point.is_finite() and obstacles.any(_reach_rect().intersects):
		_reach_point = Vector2.INF  # a symbol stands there: the outline alone says it
	_from = from
	_to = project.call(_threat["at"]) if not _threat.is_empty() else Vector2.INF
	_text_rect = Rect2()
	if _to.is_finite() and clear.has_point(_to):
		_text_rect = _find_room(clear, obstacles)
	queue_redraw()


## Screen rects the place names keep free.
func covered_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if _text_rect.has_area():
		rects.append(_text_rect)
	if _reach_point.is_finite():
		rects.append(_reach_rect())
	return rects


func _reach_rect() -> Rect2:
	var width := HudPaint.text_width(tr("Reach this turn"), REACH_SIZE)
	return Rect2(
		_reach_point + Vector2(-width * 0.5, HudSize.px(4.0)), Vector2(width, HudSize.px(14.0))
	)


func text_rect() -> Rect2:
	return _text_rect


func _find_room(clear: Rect2, obstacles: Array[Rect2]) -> Rect2:
	var k := HudSize.factor()
	var size_px := _text_size()
	var spots := SPOTS + TIGHT_SPOTS
	for i in range(-1, spots.size()):
		var index := _spot if i < 0 else i
		var spot := spots[index]
		var corner := _to + spot * k
		if spot.x < 0.0:
			corner.x -= size_px.x
		var rect := Rect2(corner, size_px)
		if clear.encloses(rect) and not obstacles.any(rect.intersects):
			_spot = index
			return rect
	return Rect2()  # no room: the red line alone says it


func _text_size() -> Vector2:
	var width := HudPaint.text_width(_threat["title"], TITLE_SIZE, true)
	var values := 0.0
	for row: Array in _threat["rows"]:
		values = maxf(values, HudPaint.text_width(row[1], ROW_SIZE))
	width = maxf(width, _label_width() + values)
	return Vector2(width, HudSize.px(ROW_HEIGHT * ((_threat["rows"] as Array).size() + 1)))


func _label_width() -> float:
	var width := 0.0
	for row: Array in _threat["rows"]:
		width = maxf(width, HudPaint.text_width(row[0], ROW_SIZE))
	return width + HudSize.px(COLUMN_GAP)


func _draw() -> void:
	if _reach_point.is_finite():
		var below := _reach_point + Vector2(0.0, HudSize.px(15.0))
		HudPaint.text(
			self,
			below,
			tr("Reach this turn"),
			REACH_SIZE,
			HudColors.ICE,
			false,
			HudPaint.Align.CENTER
		)
	if _threat.is_empty() or not _to.is_finite() or not _from.is_finite():
		return
	_draw_line()
	if not _text_rect.has_area():
		return
	var y := _text_rect.position.y + HudSize.px(ROW_HEIGHT - 4.0)
	var x := _text_rect.position.x
	HudPaint.text(self, Vector2(x, y), _threat["title"], TITLE_SIZE, Color.WHITE, true)
	var value_x := x + _label_width()
	for row: Array in _threat["rows"]:
		y += HudSize.px(ROW_HEIGHT)
		HudPaint.text(self, Vector2(x, y), row[0], ROW_SIZE, HudColors.NATO)
		HudPaint.text(self, Vector2(value_x, y), row[1], ROW_SIZE, HudColors.ICE)


func _draw_line() -> void:
	var middle := (_from + _to) * 0.5 + (_to - _from).orthogonal() * BEND
	var previous := _from
	for i in range(1, CURVE_STEPS + 1):
		var t := float(i) / CURVE_STEPS
		var at := _from.lerp(middle, t).lerp(middle.lerp(_to, t), t)
		if i % 2 == 0:
			previous = at
			continue
		draw_line(previous, at, HudColors.RUSSIA, HudPaint.stroke(2.0), true)
		previous = at
