class_name MinimapStrip
extends Control
## The zoom strip docked under the battle minimap (TASK-280, docs/design/hud_v3/README.md "09
## Minimap with zoom strip"): `-` / `+` end caps, the horizontal logarithmic tape of the camera
## distance (ZoomScale, 120 px per decade) with the §08 ticks, the readout row (HEX under the
## cursor, distance, ALT) and the idle fade of TASK-267. Display only: BattleMinimap hit-tests
## the caps and feeds `hover_item`, `pressed_item` and `hex_text`.

const SIZE := Vector2(304, 53)  # a 1 px line above, the 28 px tape, the 24 px readout row
const CAP_W := 27.0
const TAPE_W := 250.0
const TAPE_H := 28.0
const ROW_H := 24.0
const MAJOR_TICK := 12.0
const MINOR_TICK := 6.0
const LABEL_SIZE := 9
const SIDE_FADE := 30.0
const HEX_RADIUS := 3.5
const EASE_SECONDS := 0.04
const TICK_COLOR := Color(232 / 255.0, 176 / 255.0, 74 / 255.0, 0.5)
const CAP_ICON := Color(232 / 255.0, 176 / 255.0, 74 / 255.0, 0.75)
const CAP_DISABLED := Color(223 / 255.0, 229 / 255.0, 214 / 255.0, 0.3)

## The cap under the cursor / pressed (&"minus", &"plus" or &"").
var hover_item := &"":
	set(value):
		hover_item = value
		queue_redraw()
var pressed_item := &"":
	set(value):
		pressed_item = value
		queue_redraw()
## `12·11` of the hovered tile, or an em dash.
var hex_text := "—":
	set(value):
		hex_text = value
		queue_redraw()

var _zoom_target := 0.0  # log10 of the camera distance in metres
var _zoom_shown := 0.0
var _height_m := 0.0
var _min_m := 1.0
var _max_m := 1.0
var _hex_m := 250.0
var _idle := ZoomScale.HOLD_SECONDS + ZoomScale.FADE_SECONDS
var _has_zoom := false
var _alpha := ZoomScale.IDLE_ALPHA


func _init() -> void:
	name = "MinimapStrip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	custom_minimum_size = SIZE
	size = SIZE


func minus_rect() -> Rect2:
	return Rect2(Vector2(0, 1), Vector2(CAP_W, SIZE.y - 1.0))


func plus_rect() -> Rect2:
	return Rect2(Vector2(CAP_W + TAPE_W, 1), Vector2(CAP_W, SIZE.y - 1.0))


func _tape_rect() -> Rect2:
	return Rect2(Vector2(CAP_W, 1), Vector2(TAPE_W, TAPE_H))


func _row_rect() -> Rect2:
	return Rect2(Vector2(CAP_W, 1.0 + TAPE_H), Vector2(TAPE_W, ROW_H))


## Camera distance and height (metres), the zoom range (metres) and one hex across (metres).
func set_zoom_view(
	distance_m: float, height_m: float, min_m: float, max_m: float, hex_m: float
) -> void:
	var value := log(maxf(distance_m, 0.001)) / log(10.0)
	if not _has_zoom or (is_inside_tree() and not can_process()):  # screenshot runs: no easing
		_zoom_shown = value
		_has_zoom = true
		queue_redraw()
	elif absf(value - _zoom_target) > 1e-5:
		_idle = 0.0
	_zoom_target = value
	_height_m = height_m
	_min_m = min_m
	_max_m = max_m
	_hex_m = hex_m


## The camera distance the strip is going to (metres).
func target_metres() -> float:
	return pow(10.0, _zoom_target)


## Distance currently drawn at the strip's pointer (metres; eases towards the last set_zoom_view).
func shown_metres() -> float:
	return pow(10.0, _zoom_shown)


## Opacity of the ticks and text (1 while zooming, ZoomScale.IDLE_ALPHA when idle); the caps do
## not dim.
func content_alpha() -> float:
	return _alpha


## False for `+` at the closest zoom and `-` at the farthest.
func item_enabled(item: StringName) -> bool:
	var limit := ZoomScale.limit(target_metres(), _min_m, _max_m)
	if item == &"plus":
		return limit != &"min"
	if item == &"minus":
		return limit != &"max"
	return true


func _process(delta: float) -> void:
	_idle += delta
	var before := _zoom_shown
	_zoom_shown = lerpf(_zoom_shown, _zoom_target, 1.0 - exp(-delta / EASE_SECONDS))
	if absf(_zoom_shown - _zoom_target) < 1e-4:
		_zoom_shown = _zoom_target
	var alpha := ZoomScale.idle_alpha(_idle)
	if _zoom_shown != before or alpha != _alpha:
		_alpha = alpha
		queue_redraw()


func _c(color: Color) -> Color:
	return Color(color, color.a * _alpha)


func _draw() -> void:
	if not _has_zoom:
		return
	draw_line(Vector2(0, 0.5), Vector2(SIZE.x, 0.5), UiPalette.LINE, 1.0)
	_draw_cap(&"minus", minus_rect())
	_draw_cap(&"plus", plus_rect())
	var minus := minus_rect()
	draw_line(
		Vector2(minus.end.x - 0.5, minus.position.y),
		Vector2(minus.end.x - 0.5, minus.end.y),
		UiPalette.LINE,
		1.0
	)
	var plus := plus_rect()
	draw_line(
		Vector2(plus.position.x + 0.5, plus.position.y),
		Vector2(plus.position.x + 0.5, plus.end.y),
		UiPalette.LINE,
		1.0
	)
	_draw_tape(_tape_rect())
	var row := _row_rect()
	draw_line(
		Vector2(row.position.x, row.position.y + 0.5),
		Vector2(row.end.x, row.position.y + 0.5),
		UiPalette.LINE,
		1.0
	)
	_draw_row(row)


func _draw_cap(item: StringName, rect: Rect2) -> void:
	var enabled := item_enabled(item)
	var hot := enabled and hover_item == item
	var color := CAP_DISABLED if not enabled else (UiPalette.AMBER if hot else CAP_ICON)
	if hot:
		var fill := 0.2 if pressed_item == item else 0.12
		draw_rect(rect, Color(UiPalette.AMBER, fill))
	var c := rect.get_center()
	var o := c - Vector2(7, 7)
	var plus := item == &"plus"
	_icon_line([Vector2(2, 7), Vector2(12, 7)], o, color)
	if plus:
		_icon_line([Vector2(7, 2), Vector2(7, 12)], o, color)


func _icon_line(points: Array, origin: Vector2, color: Color) -> void:
	var pts := PackedVector2Array()
	for p: Vector2 in points:
		pts.append(origin + p)
	draw_polyline(pts, color, 1.5, true)


func _draw_tape(tape: Rect2) -> void:
	var centre_x := tape.get_center().x
	var centre_m := pow(10.0, _zoom_shown)
	var x_min := ZoomScale.x_of(_min_m, centre_m, centre_x)
	var x_max := ZoomScale.x_of(_max_m, centre_m, centre_x)
	if x_min > tape.position.x:
		_draw_hatch(tape, Rect2(tape.position, Vector2(x_min - tape.position.x, tape.size.y)))
	if x_max < tape.end.x:
		_draw_hatch(
			tape, Rect2(Vector2(x_max, tape.position.y), Vector2(tape.end.x - x_max, tape.size.y))
		)
	var font := HudTheme.mono(400)
	for tick: Dictionary in ZoomScale.ticks(_min_m, _max_m):
		var x := ZoomScale.x_of(tick["metres"], centre_m, centre_x)
		var fade := _side_fade(tape, x)
		if fade <= 0.0:
			continue
		var major: bool = tick["major"]
		var length := MAJOR_TICK if major else MINOR_TICK
		var px := roundf(x) + 0.5
		var color := _c(TICK_COLOR)
		color.a *= fade
		draw_line(Vector2(px, tape.position.y), Vector2(px, tape.position.y + length), color, 1.0)
		if major:
			var text: String = tick["label"]
			var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE).x
			var text_color := _c(UiPalette.HUD_MUTED)
			text_color.a *= fade
			var base_y := tape.position.y + 22.0
			draw_string(
				font,
				Vector2(x - w * 0.5, base_y),
				text,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				LABEL_SIZE,
				text_color
			)
			if is_equal_approx(tick["metres"], _hex_m):
				_draw_hex_mark(Vector2(x - w * 0.5 - 6.0, base_y - 3.5), fade)
	draw_colored_polygon(
		PackedVector2Array(
			[
				Vector2(centre_x - 6.0, tape.position.y),
				Vector2(centre_x + 6.0, tape.position.y),
				Vector2(centre_x, tape.position.y + 8.0),
			]
		),
		_c(UiPalette.AMBER)
	)
	draw_line(
		Vector2(centre_x, tape.position.y),
		Vector2(centre_x, tape.end.y),
		_c(Color(UiPalette.AMBER, 0.6)),
		1.0
	)


func _draw_hex_mark(centre: Vector2, fade: float) -> void:
	var pts := PackedVector2Array()
	for i in 7:
		var a := PI / 3.0 * i
		pts.append(centre + Vector2(cos(a), sin(a)) * HEX_RADIUS)
	var color := _c(UiPalette.AMBER)
	color.a *= fade
	draw_polyline(pts, color, 1.0, true)


func _draw_hatch(tape: Rect2, area: Rect2) -> void:
	var clipped := area.intersection(tape)
	if clipped.size.x <= 0.0:
		return
	for piece in HudShapes.hatch_thin(clipped.size):
		var centroid := Vector2.ZERO
		for p in piece:
			centroid += p
		centroid /= piece.size()
		var color := _c(UiPalette.LINE)
		color.a *= _side_fade(tape, clipped.position.x + centroid.x)
		if color.a <= 0.0:
			continue
		for i in piece.size():
			piece[i] += clipped.position
		draw_colored_polygon(piece, color)


## 0..1: fades out over the left and right SIDE_FADE px of the tape.
func _side_fade(tape: Rect2, x: float) -> float:
	return clampf(minf(x - tape.position.x, tape.end.x - x) / SIDE_FADE, 0.0, 1.0)


func _draw_row(row: Rect2) -> void:
	var small := HudTheme.mono(400, 1)
	var mid := row.position.y + (row.size.y + 1.0) * 0.5
	var base := mid + (small.get_ascent(9) - small.get_descent(9)) * 0.5
	var x := row.position.x + 8.0
	draw_string(
		small, Vector2(x, base), "HEX", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, _c(UiPalette.HUD_MUTED)
	)
	draw_string(
		small,
		Vector2(x + 26.0, base),
		hex_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		9,
		_c(UiPalette.HUD_TEXT)
	)
	var alt := ZoomScale.format(_height_m)
	var alt_text := "%s %s" % [tr("ZOOM_ALT"), alt[0]]
	var alt_w := small.get_string_size(alt_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	draw_string(
		small,
		Vector2(row.end.x - 8.0 - alt_w, base),
		alt_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		9,
		_c(UiPalette.HUD_MUTED)
	)
	_draw_readout(Vector2(row.get_center().x, mid))


func _draw_readout(centre: Vector2) -> void:
	var metres := pow(10.0, _zoom_target)
	var parts := ZoomScale.format(metres)
	var number_font := HudTheme.mono(700)
	var unit_font := HudTheme.mono(400)
	var tag_font := HudTheme.mono(600, 1)
	var number_w := number_font.get_string_size(parts[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var unit_w := unit_font.get_string_size(parts[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	var tag := ""
	match ZoomScale.limit(metres, _min_m, _max_m):
		&"min":
			tag = tr("ZOOM_MIN")
		&"max":
			tag = tr("ZOOM_MAX")
	var tag_w := 0.0
	if tag != "":
		tag_w = tag_font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 10.0
	var total := number_w + 3.0 + unit_w + (6.0 + tag_w if tag != "" else 0.0)
	var x := centre.x - total * 0.5
	var base := centre.y + (number_font.get_ascent(14) - number_font.get_descent(14)) * 0.5
	var zooming := _idle < ZoomScale.HOLD_SECONDS
	draw_string(
		number_font,
		Vector2(x, base),
		parts[0],
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		14,
		_c(UiPalette.AMBER) if zooming else _c(UiPalette.HUD_TEXT)
	)
	x += number_w + 3.0
	draw_string(
		unit_font,
		Vector2(x, base),
		parts[1],
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		9,
		_c(UiPalette.HUD_MUTED)
	)
	if tag != "":
		x += unit_w + 6.0
		var tag_h := ceilf(tag_font.get_height(9)) + 2.0
		var rect := Rect2(Vector2(x, roundf(centre.y - tag_h * 0.5)), Vector2(tag_w, tag_h))
		draw_rect(rect, _c(UiPalette.AMBER))
		draw_string(
			tag_font,
			rect.position + Vector2(5.0, 1.0 + tag_font.get_ascent(9)),
			tag,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			9,
			_c(UiPalette.INK)
		)
