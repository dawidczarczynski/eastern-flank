class_name PlatoonTile
extends Control
## One group of the brigade in the battle ribbon (TASK-361, docs/design/hud_v4/battle_ribbon.html):
## its number, a mark per vehicle (full = can act, outline = has acted, half = damaged, stroke =
## lost), a crosshair while it can fire, a dashed edge when it is done. Drawn again only on a
## change; the owner gives it its place and width.

signal pressed(key: String)
signal pointed_at(key: String, on: bool)

const SIZE := Vector2(52, 56)
const NUMBER_SIZE := 16
const MARK := Vector2(11, 6)
const MARK_GAP := 3.0
const MARKS_A_ROW := 3
const PAD := 6.0
const CROSSHAIR := 14.0
const CROSSHAIR_UNDER := 28.0
const EDGE := Color(160 / 255.0, 210 / 255.0, 1.0, 0.4)
const DONE_EDGE := Color(160 / 255.0, 210 / 255.0, 1.0, 0.3)
const DONE_FILL := Color(10 / 255.0, 48 / 255.0, 90 / 255.0, 0.28)
const CHOSEN_BOTTOM := Color(111 / 255.0, 182 / 255.0, 1.0, 0.5)
const DONE_ALPHA := 0.6

var key := ""
var _tile := {}
var _hovered := false


func _init() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))


## `tile` of BattleRibbonModel.build.
func show_tile(tile: Dictionary) -> void:
	if tile == _tile:
		return
	_tile = tile
	key = tile["key"]
	tooltip_text = tile["tip"]
	queue_redraw()


func tile() -> Dictionary:
	return _tile


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		pressed.emit(key)


func _on_hover(on: bool) -> void:
	_hovered = on
	queue_redraw()
	pointed_at.emit(key, on)


func _draw() -> void:
	if _tile.is_empty():
		return
	var box := Rect2(Vector2.ZERO, size)
	var spent: bool = _tile["spent"]
	if _tile["chosen"]:
		BrigadeSlot.paint_gradient(self, box, HudColors.CHOSEN, CHOSEN_BOTTOM)
		BrigadeSlot.paint_frame(self, box, HudColors.ICE, false)
		BrigadeSlot.paint_frame(self, box.grow(-1.0), HudColors.ICE, false)
	elif spent:
		draw_rect(box, DONE_FILL)
		BrigadeSlot.paint_frame(self, box, HudColors.ICE if _hovered else DONE_EDGE, not _hovered)
	else:
		BrigadeSlot.paint_gradient(self, box, DeploymentSlot.FULL_TOP, DeploymentSlot.FULL_BOTTOM)
		BrigadeSlot.paint_frame(self, box, HudColors.ICE if _hovered else EDGE, false)
	var pad := _pad()
	var ink := HudColors.SOFT if spent else Color.WHITE
	var middle := HudSize.px(13.0)
	var number: String = _tile["number"]
	var at := Vector2(pad, HudPaint.centred_baseline(middle, NUMBER_SIZE, not spent))
	HudPaint.text(self, at, number, NUMBER_SIZE, ink, not spent, HudPaint.Align.LEFT, false)
	if _tile["fires"]:
		var sight := Vector2(size.x - pad - HudSize.px(CROSSHAIR * 0.5) + 1.0, middle)
		var number_end := pad + HudPaint.text_width(number, NUMBER_SIZE, not spent)
		if sight.x - HudSize.px(CROSSHAIR * 0.5) < number_end:  # too narrow: under the number
			sight = Vector2(size.x * 0.5, HudSize.px(CROSSHAIR_UNDER))
		_draw_crosshair(sight)
	_draw_marks(pad)


## Narrow tiles keep less room at their sides.
func _pad() -> float:
	return minf(HudSize.px(PAD), size.x * PAD / SIZE.x)


func _draw_crosshair(at: Vector2) -> void:
	var k := HudSize.factor()
	var width := HudPaint.stroke(1.6)
	draw_circle(at, 4.0 * k, HudColors.WARN, false, width, true)
	for way: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		draw_line(at + way * 3.0 * k, at + way * 7.0 * k, HudColors.WARN, width, true)


func _draw_marks(pad: float) -> void:
	var marks: Array = _tile["marks"]
	var k := HudSize.factor()
	var gap := MARK_GAP * k
	var room := (size.x - 2.0 * pad - (MARKS_A_ROW - 1) * gap) / MARKS_A_ROW
	var mark := Vector2(minf(MARK.x * k, room), MARK.y * k)
	var rows := ceili(float(marks.size()) / MARKS_A_ROW)
	var top := size.y - HudSize.px(PAD) - rows * mark.y - (rows - 1) * gap
	var ink := Color(HudColors.ICE, DONE_ALPHA if _tile["spent"] else 1.0)
	var pale := Color(HudColors.SOFT, DONE_ALPHA if _tile["spent"] else 1.0)
	for i in marks.size():
		var place := (
			Vector2(i % MARKS_A_ROW, floori(float(i) / MARKS_A_ROW)) * (mark + Vector2(gap, gap))
		)
		var box := Rect2(Vector2(pad, top) + place, mark)
		var kind: BattleRibbonModel.Mark = marks[i]
		if kind == BattleRibbonModel.Mark.LOST:
			draw_line(
				Vector2(box.position.x, box.end.y),
				Vector2(box.end.x, box.position.y),
				pale,
				1.0,
				true
			)
			continue
		var damaged := (
			kind == BattleRibbonModel.Mark.READY_DAMAGED
			or kind == BattleRibbonModel.Mark.DONE_DAMAGED
		)
		if damaged:
			box.size.x = roundf(box.size.x * 0.5)
		if kind == BattleRibbonModel.Mark.READY or kind == BattleRibbonModel.Mark.READY_DAMAGED:
			draw_rect(box, ink)
		else:
			draw_rect(box.grow(-0.5), pale, false, 1.0)
