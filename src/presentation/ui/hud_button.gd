class_name HudButton
extends Button
## A button of the HUD v4 look: MAIN (lit blue with arrows, one per screen), ALERT (red fill) or
## PLAIN (1 px line, blue fill when chosen: a toggle button). 24 px high at 100 %; MAIN is the call
## to action: 40 px with a glow, `large` 56 px where it is the one goal of a page or window.

enum Kind { MAIN, PLAIN, ALERT }

const HEIGHT := 24.0
const RADIUS := 2.0
const FONT_SIZE := 12
const COMPACT_HEIGHT := 22.0
const COMPACT_FONT_SIZE := 11
const COMPACT_PAD := 7.0
const DISABLED_ALPHA := 0.45
const MAIN_HEIGHT := 40.0
const MAIN_FONT_SIZE := 15
const MAIN_PAD := 18.0
const MAIN_GLOW := 9.0
const LARGE_HEIGHT := 56.0
const LARGE_FONT_SIZE := 20
const LARGE_PAD := 30.0
const LARGE_GLOW := 12.0
const HOVER_GLOW := 1.6  # times the glow at rest
const CALL_RADIUS := 3.0
const CALL_DISABLED_ALPHA := 0.4
## The two arrows after the words of a call to action, in shares of the font size; they move to the
## right when the button is pointed at.
const ARROW := Vector2(0.36, 0.72)
const ARROW_STEP := 0.42
const ARROW_GAP := 0.7
const ARROW_MOVE := 5.0
const ARROW_SECONDS := 0.15
## A choice of a page's settings: 28 px high, ice when chosen.
const CHOICE_HEIGHT := 28.0
const CHOICE_FONT_SIZE := 13

var kind: Kind
## The smaller one for a row of choices (brigade builder, "Start from"): 22 px high, no glow.
var compact := false:
	set(value):
		compact = value
		apply_hud_size()
var large := false:
	set(value):
		large = value
		apply_hud_size()
var choice := false:
	set(value):
		choice = value
		apply_hud_size()
## Devtools page only: &"hover" or &"focus" is drawn without the mouse or keyboard.
var pose: StringName = &"":
	set(value):
		pose = value
		apply_hud_size()

var _arrow_shift := 0.0:  # 0 at rest, 1 pointed at
	set(value):
		_arrow_shift = value
		queue_redraw()
var _arrow_tween: Tween


func _init(label := "", button_kind := Kind.PLAIN, toggles := false) -> void:
	text = label
	kind = button_kind
	toggle_mode = toggles
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_entered.connect(_move_arrows.bind(1.0))
	mouse_exited.connect(_move_arrows.bind(0.0))
	HudSize.track(self)


## Room between the words above a `large` button and its glow, beside a container's own separation.
static func gap_above() -> Control:
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gap.custom_minimum_size.y = 4.0
	return gap


## The end of a full-screen window in `column`: the `large` buttons centred, one per row, and under
## them `others`, the row with the rest of the buttons.
static func stack_calls(column: Container, calls: Array[HudButton], others: Control) -> void:
	column.add_child(gap_above())
	for call in calls:
		call.large = true
		call.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		column.add_child(call)
	column.add_child(gap_above())
	column.add_child(others)


func apply_hud_size() -> void:
	custom_minimum_size.y = HudSize.px(_height())
	add_theme_font_override(&"font", HudPaint.font(kind != Kind.PLAIN))
	add_theme_font_size_override(&"font_size", HudSize.font_px(_letters()))
	var clear := Color(0, 0, 0, 0)
	if kind == Kind.PLAIN:
		_state([&"normal"], clear, HudColors.LINE, HudColors.SOFT)
		_state(
			[&"hover", &"pressed", &"hover_pressed"],
			HudColors.CHOSEN,
			HudColors.LINE,
			HudColors.ICE
		)
		_state(
			[&"disabled"],
			clear,
			Color(HudColors.LINE, HudColors.LINE.a * DISABLED_ALPHA),
			Color(HudColors.SOFT, DISABLED_ALPHA)
		)
		if choice:
			_state([&"pressed", &"hover_pressed"], HudColors.ICE, HudColors.ICE, HudColors.INK)
	else:
		var fill := HudColors.ICE if kind == Kind.MAIN else HudColors.RUSSIA
		var ink := HudColors.INK if kind == Kind.MAIN else HudColors.RUSSIA_INK
		_state([&"normal", &"pressed"], fill, clear, ink)
		_state([&"hover", &"hover_pressed"], Color.WHITE, clear, ink)
		_state([&"disabled"], Color(fill, DISABLED_ALPHA), clear, Color(ink, 0.7))
	if _is_call():
		_call_states()
	else:
		remove_theme_color_override(&"font_outline_color")
		remove_theme_constant_override(&"outline_size")
	var focus := _box(clear, HudColors.ICE)
	focus.set_expand_margin_all(HudSize.px(2.0) + 1.0)
	add_theme_stylebox_override(&"focus", focus)
	if pose == &"hover":
		add_theme_stylebox_override(&"normal", get_theme_stylebox(&"hover"))
		add_theme_color_override(&"font_color", get_theme_color(&"font_hover_color"))
	queue_redraw()


func _draw() -> void:
	if pose == &"focus":
		draw_style_box(get_theme_stylebox(&"focus"), Rect2(Vector2.ZERO, size))
	if _is_call():
		_draw_arrows()


## A call to action: lit blue, larger than the buttons around it.
func _is_call() -> bool:
	return kind == Kind.MAIN and not compact


func _call_states() -> void:
	var glow := HudSize.px(LARGE_GLOW if large else MAIN_GLOW)
	var top := HudColors.CALL_TOP
	var bottom := HudColors.CALL_BOTTOM
	_call_state(&"normal", _call_box(top, bottom, glow))
	for state: StringName in [&"hover", &"hover_pressed"]:
		var lit := glow * HOVER_GLOW
		_call_state(state, _call_box(top.lightened(0.15), bottom.lightened(0.12), lit))
	_call_state(&"pressed", _call_box(bottom, bottom.lerp(top, 0.4), glow))
	_call_state(&"disabled", _call_box(top, bottom, 0.0, CALL_DISABLED_ALPHA))
	add_theme_color_override(&"font_disabled_color", Color(Color.WHITE, 0.5))
	add_theme_color_override(&"font_focus_color", Color.WHITE)
	add_theme_color_override(&"font_outline_color", Color(HudColors.TEXT_OUTLINE, 0.4))
	add_theme_constant_override(&"outline_size", maxi(1, roundi(HudSize.px(2.0))))


func _call_state(state: StringName, box: HudCallBox) -> void:
	add_theme_stylebox_override(state, box)
	var color_name := &"font_color" if state == &"normal" else StringName("font_%s_color" % state)
	add_theme_color_override(color_name, Color.WHITE)


func _call_box(top: Color, bottom: Color, glow: float, strength := 1.0) -> HudCallBox:
	var box := HudCallBox.new(top, bottom, HudSize.px(CALL_RADIUS), glow, strength)
	var side := HudSize.px(LARGE_PAD if large else MAIN_PAD)
	box.content_margin_left = side
	box.content_margin_right = side + _arrow_room()
	box.content_margin_top = 0.0
	box.content_margin_bottom = 0.0
	return box


## Width the arrows take after the words, with the gap before them.
func _arrow_room() -> float:
	return HudSize.font_px(_letters()) * (ARROW_GAP + ARROW_STEP + ARROW.x)


func _draw_arrows() -> void:
	var letter := float(HudSize.font_px(_letters()))
	var words := HudPaint.text_width(text, _letters(), true)
	var left := (size.x - words - _arrow_room()) * 0.5 + words + letter * ARROW_GAP
	var shift := 1.0 if pose == &"hover" else _arrow_shift
	left += shift * HudSize.px(ARROW_MOVE)
	var ink := Color(Color.WHITE, 0.5 if disabled else 1.0)
	var arrow := ARROW * letter
	for i in 2:
		var from := Vector2(left + i * ARROW_STEP * letter, (size.y - arrow.y) * 0.5)
		var line := PackedVector2Array(
			[from, from + Vector2(arrow.x, arrow.y * 0.5), from + Vector2(0.0, arrow.y)]
		)
		draw_polyline(line, ink, letter * 0.14, true)


func _move_arrows(to: float) -> void:
	if not _is_call() or not is_inside_tree() or (disabled and to > 0.0):
		return
	if _arrow_tween != null:
		_arrow_tween.kill()
	_arrow_tween = create_tween()
	_arrow_tween.tween_property(self, ^"_arrow_shift", to, ARROW_SECONDS)


func _height() -> float:
	if large:
		return LARGE_HEIGHT
	if choice:
		return CHOICE_HEIGHT
	if _is_call():
		return MAIN_HEIGHT
	return COMPACT_HEIGHT if compact else HEIGHT


func _letters() -> int:
	if large:
		return LARGE_FONT_SIZE
	if choice:
		return CHOICE_FONT_SIZE
	if _is_call():
		return MAIN_FONT_SIZE
	return COMPACT_FONT_SIZE if compact else FONT_SIZE


func _state(states: Array[StringName], fill: Color, line: Color, ink: Color) -> void:
	for state in states:
		add_theme_stylebox_override(state, _box(fill, line))
		var color_name: StringName = (
			&"font_color" if state == &"normal" else StringName("font_%s_color" % state)
		)
		add_theme_color_override(color_name, ink)
	if &"normal" in states:
		add_theme_color_override(&"font_focus_color", ink)


func _box(fill: Color, line: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.draw_center = fill.a > 0.0
	box.border_color = line
	box.set_border_width_all(1 if line.a > 0.0 else 0)
	box.set_corner_radius_all(roundi(HudSize.px(RADIUS)))
	var side := HudSize.px(10.0 if kind == Kind.PLAIN else 14.0)
	if compact:
		side = HudSize.px(COMPACT_PAD)
	box.content_margin_left = side
	box.content_margin_right = side
	box.content_margin_top = 0.0
	box.content_margin_bottom = 0.0
	return box
