class_name HudTimeLine
extends Control
## The time line at the top centre of the HUD v4 look, 760 x 64 px at 100 %: turns or half-days with
## the current one marked, coming events in amber. The battle shows its goals as dots, the
## operational map the level of the war. Set the properties, then call refresh().

enum Goal { NATO, NONE, RUSSIA }

const BOX := Vector2(760, 64)
const LINE_X := 190.0
const LINE_WIDTH := 380.0
const LINE_Y := 30.0
const NAME_GAP := 14.0

var steps := 12
var current := 1  # 1 .. steps
var title := ""  # over the current step
var left_text := ""
var right_text := ""
var sides_named := true  # left and right are the two sides (bold, in their colours)
## {"at": float (step, 11.5 = between 11 and 12), "text": String}
var events: Array[Dictionary] = []
var goals: Array[Goal] = []
var war_level := 0
var war_levels := 0  # 0: no scale
var enemy_turn := false
var ringed: Array[int] = []  # steps with a small ring over them (the day turns)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = BOX * HudSize.factor()
	queue_redraw()


func refresh() -> void:
	queue_redraw()


## Design-pixel x of the middle of `step`.
func step_x(step: float) -> float:
	return LINE_X + LINE_WIDTH * (step - 0.5) / maxi(steps, 1)


func _draw() -> void:
	var line := HudColors.RUSSIA if enemy_turn else HudColors.ICE
	var now := step_x(current)
	_stroke(LINE_X, LINE_Y, LINE_X + LINE_WIDTH, LINE_Y, Color(line, 0.5), 1.0)
	_stroke(LINE_X, LINE_Y, now, LINE_Y, line, 2.0)
	for step in range(1, steps + 1):
		var is_now := step == current
		var x := step_x(step)
		_stroke(x, 21.0 if is_now else 26.0, x, LINE_Y, line, 2.0 if is_now else 1.0)
		if step in ringed and not is_now:
			HudPaint.ring(self, Vector2(x, 23.0) * HudSize.factor(), HudSize.px(2.0), line, 0.8)
	_text(now, 16.0, title, 12, Color.WHITE, true, HudPaint.Align.CENTER)
	for event in events:
		var x := step_x(float(event["at"]))
		_stroke(x, 31.0, x, 38.0, HudColors.WARN, 1.0)
		_text(x, 49.0, String(event["text"]), 10, HudColors.WARN_TEXT, false, HudPaint.Align.CENTER)
	var left := Color.WHITE if sides_named else HudColors.ICE
	_text(LINE_X - NAME_GAP, 34.0, left_text, 12, left, sides_named, HudPaint.Align.RIGHT)
	var right := HudColors.RUSSIA_TEXT if sides_named else Color.WHITE
	var right_y := 28.0 if war_levels > 0 else 34.0
	_text(LINE_X + LINE_WIDTH + NAME_GAP, right_y, right_text, 12, right, true)
	_draw_goals()
	_draw_war_level()


func _draw_goals() -> void:
	var k := HudSize.factor()
	for i in goals.size():
		var at := Vector2(step_x(2.0) + i * 13.0, 46.0) * k
		if goals[i] != Goal.NONE:
			draw_circle(at, 4.3 * k, HudColors.side(goals[i] == Goal.NATO), true, -1.0, true)
		HudPaint.ring(self, at, 4.3 * k, HudColors.ICE, 0.8)


func _draw_war_level() -> void:
	var k := HudSize.factor()
	for i in war_levels:
		var x := LINE_X + LINE_WIDTH + NAME_GAP + i * 11.0
		var box := PackedVector2Array(
			[Vector2(x, 35), Vector2(x + 8, 35), Vector2(x + 6.5, 41), Vector2(x - 1.5, 41)]
		)
		for p in box.size():
			box[p] *= k
		var empty := Color(HudColors.TEXT_OUTLINE, 0.5)
		draw_colored_polygon(box, HudColors.WARN if i < war_level else empty)
		box.append(box[0])
		draw_polyline(box, HudColors.WARN, HudPaint.stroke(0.7), true)


func _stroke(x0: float, y0: float, x1: float, y1: float, color: Color, width: float) -> void:
	var k := HudSize.factor()
	draw_line(Vector2(x0, y0) * k, Vector2(x1, y1) * k, color, width * k)


func _text(
	x: float,
	y: float,
	words: String,
	font_size: int,
	color: Color,
	bold := false,
	align := HudPaint.Align.LEFT
) -> void:
	HudPaint.text(self, Vector2(x, y) * HudSize.factor(), words, font_size, color, bold, align)
