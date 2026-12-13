class_name ZoomIndicator
extends Control
## The battle HUD zoom tape (TASK-267, docs/design/hud_v3/README.md "08 Zoom indicator",
## `zoom_indicator.html` variant A): a `ZOOM` tab over a framed logarithmic tape of the camera
## distance in metres that slides past a fixed pointer, a readout chip beside it and the camera
## height (ALT) under it. Display only; dims when the zoom has not changed for a while.
## The maths is in ZoomScale; BattleHud feeds `set_view` every frame.

const TAPE_SIZE := Vector2(56, 300)
const FRAME_CHAMFER := 10.0
const CHIP_CHAMFER := 8.0
const CHIP_GAP := 10.0  # frame right edge to chip
const CHIP_PADDING := Vector2(9, 6)
const CHIP_SIZE := 15
const CHIP_UNIT_SIZE := 10
const TAG_SIZE := 9
const CARET := Vector2(8, 12)
const MAJOR_TICK := 12.0
const MINOR_TICK := 6.0
const LABEL_SIZE := 9
const LABEL_RIGHT := 15.0  # label right edge, from the tape's right edge
const FADE_PX := 40.0
const HEX_RADIUS := 4.5
const HEX_X := 5.5
const ALT_SIZE := 9
const ALT_GAP := 6.0
const EASE_SECONDS := 0.04  # time constant: ~95 % of a step in 0.12 s
const TICK_COLOR := Color(232 / 255.0, 176 / 255.0, 74 / 255.0, 0.5)
const WIDTH := 220.0

var _target := 0.0  # log10 of the camera distance in metres
var _shown := 0.0
var _height_m := 0.0
var _min_m := 1.0
var _max_m := 1.0
var _hex_m := 250.0
var _idle := ZoomScale.HOLD_SECONDS + ZoomScale.FADE_SECONDS  # start dimmed
var _has_value := false
var _alpha := ZoomScale.IDLE_ALPHA  # content opacity; the panel fill stays full


func _init() -> void:
	name = "ZoomIndicator"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(WIDTH, tape_top() + TAPE_SIZE.y + 2.0 + ALT_GAP + 14.0)


## Places the indicator at the left edge, its tape centre on the vertical centre of the area
## above the bottom bar (`bottom_inset` px).
func place(left: float, bottom_inset: float) -> void:
	anchor_left = 0.0
	anchor_right = 0.0
	anchor_top = 0.5
	anchor_bottom = 0.5
	var centre := tape_top() + 1.0 + TAPE_SIZE.y * 0.5
	offset_left = left
	offset_right = left + custom_minimum_size.x
	offset_top = -bottom_inset * 0.5 - centre
	offset_bottom = offset_top + custom_minimum_size.y


## y of the frame's top edge (under the tab).
func tape_top() -> float:
	return _tab_height()


## Camera distance and height (metres), the zoom range (metres) and one hex across (metres).
func set_view(distance_m: float, height_m: float, min_m: float, max_m: float, hex_m: float) -> void:
	var value := log(maxf(distance_m, 0.001)) / log(10.0)
	if not _has_value or (is_inside_tree() and not can_process()):  # screenshot runs: no easing
		_shown = value
		_has_value = true
		queue_redraw()
	elif absf(value - _target) > 1e-5:
		_idle = 0.0
	_target = value
	_height_m = height_m
	_min_m = min_m
	_max_m = max_m
	_hex_m = hex_m


## Distance currently drawn at the pointer (metres; eases towards the last set_view).
func shown_metres() -> float:
	return pow(10.0, _shown)


func _process(delta: float) -> void:
	_idle += delta
	var before := _shown
	_shown = lerpf(_shown, _target, 1.0 - exp(-delta / EASE_SECONDS))
	if absf(_shown - _target) < 1e-4:
		_shown = _target
	var alpha := ZoomScale.idle_alpha(_idle)
	if _shown != before or alpha != _alpha:
		_alpha = alpha
		queue_redraw()


## Opacity of the ticks, text and frame (1 while zooming, ZoomScale.IDLE_ALPHA when idle); the
## panel fill is not dimmed, so the tape stays readable over bright terrain.
func content_alpha() -> float:
	return _alpha


func _c(color: Color) -> Color:
	return Color(color, color.a * _alpha)


func _draw() -> void:
	if not _has_value:
		return
	var top := tape_top()
	_draw_tab()
	var frame := Vector2(TAPE_SIZE.x + 2.0, TAPE_SIZE.y + 2.0)
	_draw_framed(Vector2(0, top), frame, Vector4(0, FRAME_CHAMFER, 0, FRAME_CHAMFER))
	var tape := Rect2(Vector2(1, top + 1), TAPE_SIZE)
	_draw_tape(tape)
	var cy := tape.position.y + TAPE_SIZE.y * 0.5
	draw_line(Vector2(tape.position.x, cy), Vector2(tape.end.x, cy), _c(UiPalette.AMBER), 1.0)
	var caret_x := frame.x
	draw_colored_polygon(
		PackedVector2Array(
			[
				Vector2(caret_x, cy),
				Vector2(caret_x + CARET.x, cy - CARET.y * 0.5),
				Vector2(caret_x + CARET.x, cy + CARET.y * 0.5),
			]
		),
		_c(UiPalette.AMBER)
	)
	_draw_chip(Vector2(frame.x + CHIP_GAP, cy))
	_draw_alt(Vector2(0, top + frame.y + ALT_GAP))


func _draw_tab() -> void:
	var font := HudTheme.mono(600, FramedPanel.TAB_SPACING)
	var text := tr("ZOOM")
	var size_px := FramedPanel.TAB_FONT_SIZE
	var text_w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var tab := Vector2(
		FramedPanel.TAB_PADDING.x + text_w + FramedPanel.TAB_RIGHT_PADDING, _tab_height()
	)
	draw_colored_polygon(HudShapes.header_tab(tab), _c(UiPalette.AMBER))
	var baseline := Vector2(
		FramedPanel.TAB_PADDING.x, FramedPanel.TAB_PADDING.y + font.get_ascent(size_px)
	)
	draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, _c(UiPalette.INK))


func _tab_height() -> float:
	var font := HudTheme.mono(600, FramedPanel.TAB_SPACING)
	return ceilf(font.get_height(FramedPanel.TAB_FONT_SIZE)) + FramedPanel.TAB_PADDING.y * 2.0


func _draw_framed(origin: Vector2, box: Vector2, c: Vector4) -> void:
	var outer := HudShapes.chamfer(box, c.x, c.y, c.z, c.w)
	var inner := HudShapes.chamfer_inset(box, 1.0, c.x, c.y, c.z, c.w)
	for i in outer.size():
		outer[i] += origin
	for i in inner.size():
		inner[i] += origin
	draw_colored_polygon(outer, _c(UiPalette.LINE))
	draw_colored_polygon(inner, UiPalette.PANEL)


func _draw_tape(tape: Rect2) -> void:
	var centre_m := pow(10.0, _shown)
	var cy := tape.position.y + tape.size.y * 0.5
	# Out of range: thin hatch above the maximum and below the minimum.
	var y_max := ZoomScale.y_of(_max_m, centre_m, cy)
	var y_min := ZoomScale.y_of(_min_m, centre_m, cy)
	if y_max > tape.position.y:
		_draw_hatch(tape, Rect2(tape.position, Vector2(tape.size.x, y_max - tape.position.y)))
	if y_min < tape.end.y:
		_draw_hatch(
			tape, Rect2(Vector2(tape.position.x, y_min), Vector2(tape.size.x, tape.end.y - y_min))
		)
	var font := HudTheme.mono(400)
	for tick: Dictionary in ZoomScale.ticks(_min_m, _max_m):
		var y := ZoomScale.y_of(tick["metres"], centre_m, cy)
		var fade := _edge_fade(tape, y)
		if fade <= 0.0:
			continue
		var major: bool = tick["major"]
		var length := MAJOR_TICK if major else MINOR_TICK
		var px := roundf(y) + 0.5
		var color := _c(TICK_COLOR)
		color.a *= fade
		draw_line(Vector2(tape.end.x - length, px), Vector2(tape.end.x, px), color, 1.0)
		if major:
			var text: String = tick["label"]
			var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE).x
			var text_color := _c(UiPalette.HUD_MUTED)
			text_color.a *= fade
			var base := Vector2(
				tape.end.x - LABEL_RIGHT - w,
				y + (font.get_ascent(LABEL_SIZE) - font.get_descent(LABEL_SIZE)) * 0.5
			)
			draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, text_color)
	var y_hex := ZoomScale.y_of(_hex_m, centre_m, cy)
	var hex_fade := _edge_fade(tape, y_hex)
	if hex_fade > 0.0:
		var pts := PackedVector2Array()
		for i in 7:
			var a := PI / 3.0 * i
			pts.append(
				Vector2(tape.position.x + HEX_X, y_hex) + Vector2(cos(a), sin(a)) * HEX_RADIUS
			)
		var hex_color := _c(UiPalette.AMBER)
		hex_color.a *= hex_fade
		draw_polyline(pts, hex_color, 1.0, true)


func _draw_hatch(tape: Rect2, area: Rect2) -> void:
	var clipped := area.intersection(tape)
	if clipped.size.y <= 0.0:
		return
	for piece in HudShapes.hatch_thin(clipped.size):
		var centroid := Vector2.ZERO
		for p in piece:
			centroid += p
		centroid /= piece.size()
		var color := _c(UiPalette.LINE)
		color.a *= _edge_fade(tape, clipped.position.y + centroid.y)
		if color.a <= 0.0:
			continue
		for i in piece.size():
			piece[i] += clipped.position
		draw_colored_polygon(piece, color)


## 0..1: fades out over the top and bottom FADE_PX of the tape.
func _edge_fade(tape: Rect2, y: float) -> float:
	var from_edge := minf(y - tape.position.y, tape.end.y - y)
	return clampf(from_edge / FADE_PX, 0.0, 1.0)


func _draw_chip(left_mid: Vector2) -> void:
	var metres := pow(10.0, _target)
	var parts := ZoomScale.format(metres)
	var number_font := HudTheme.mono(700)
	var unit_font := HudTheme.mono(400)
	var number_w := (
		number_font.get_string_size(parts[0], HORIZONTAL_ALIGNMENT_LEFT, -1, CHIP_SIZE).x
	)
	var unit_w := (
		unit_font.get_string_size(parts[1], HORIZONTAL_ALIGNMENT_LEFT, -1, CHIP_UNIT_SIZE).x
	)
	var tag := ""
	match ZoomScale.limit(metres, _min_m, _max_m):
		&"min":
			tag = tr("ZOOM_MIN")
		&"max":
			tag = tr("ZOOM_MAX")
	var tag_font := HudTheme.mono(600, 1)
	var tag_w := 0.0
	if tag != "":
		tag_w = tag_font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE).x + 10.0
	var height := ceilf(number_font.get_height(CHIP_SIZE)) + CHIP_PADDING.y * 2.0
	var width := (
		CHIP_PADDING.x * 2.0 + number_w + 3.0 + unit_w + (6.0 + tag_w if tag_w > 0.0 else 0.0)
	)
	var origin := Vector2(left_mid.x, roundf(left_mid.y - height * 0.5))
	_draw_framed(origin, Vector2(width, height), Vector4(0, CHIP_CHAMFER, 0, CHIP_CHAMFER))
	var baseline := (
		origin.y
		+ (height + number_font.get_ascent(CHIP_SIZE) - number_font.get_descent(CHIP_SIZE)) * 0.5
	)
	var zooming := _idle < ZoomScale.HOLD_SECONDS
	var number_color := _c(UiPalette.AMBER) if zooming else _c(UiPalette.HUD_TEXT)
	var x := origin.x + CHIP_PADDING.x
	draw_string(
		number_font,
		Vector2(x, baseline),
		parts[0],
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		CHIP_SIZE,
		number_color
	)
	x += number_w + 3.0
	draw_string(
		unit_font,
		Vector2(x, baseline),
		parts[1],
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		CHIP_UNIT_SIZE,
		_c(UiPalette.HUD_MUTED)
	)
	if tag != "":
		x += unit_w + 6.0
		var tag_h := ceilf(tag_font.get_height(TAG_SIZE)) + 2.0
		var tag_rect := Rect2(Vector2(x, roundf(left_mid.y - tag_h * 0.5)), Vector2(tag_w, tag_h))
		draw_rect(tag_rect, _c(UiPalette.AMBER))
		var tag_base := tag_rect.position + Vector2(5.0, 1.0 + tag_font.get_ascent(TAG_SIZE))
		draw_string(
			tag_font, tag_base, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE, _c(UiPalette.INK)
		)


func _draw_alt(top_left: Vector2) -> void:
	var font := HudTheme.mono(400, 1)
	var parts := ZoomScale.format(_height_m)
	var text := "%s %s %s" % [tr("ZOOM_ALT"), parts[0], parts[1]]
	draw_string(
		font,
		top_left + Vector2(0, font.get_ascent(ALT_SIZE)),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		ALT_SIZE,
		_c(UiPalette.HUD_MUTED)
	)
