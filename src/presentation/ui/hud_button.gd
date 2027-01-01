class_name HudButton
extends Button
## A button of the HUD v4 look: MAIN (ice fill, one per screen), ALERT (the same in red, fire) or
## PLAIN (1 px line, blue fill when chosen: a toggle button). 24 px high at 100 %.

enum Kind { MAIN, PLAIN, ALERT }

const HEIGHT := 24.0
const RADIUS := 2.0
const FONT_SIZE := 12
const COMPACT_HEIGHT := 22.0
const COMPACT_FONT_SIZE := 11
const COMPACT_PAD := 7.0
const DISABLED_ALPHA := 0.45
## The one goal of a page (Skirmish, "Fight"): 56 px high with a glow.
const LARGE_HEIGHT := 56.0
const LARGE_FONT_SIZE := 20
const GLOW := 12.0
## A choice of a page's settings: 28 px high, ice when chosen.
const CHOICE_HEIGHT := 28.0
const CHOICE_FONT_SIZE := 13

var kind: Kind
## The smaller one for a row of choices (brigade builder, "Start from"): 22 px high.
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


func _init(label := "", button_kind := Kind.PLAIN, toggles := false) -> void:
	text = label
	kind = button_kind
	toggle_mode = toggles
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	HudSize.track(self)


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
	var focus := _box(clear, HudColors.ICE)
	focus.set_expand_margin_all(HudSize.px(2.0) + 1.0)
	add_theme_stylebox_override(&"focus", focus)
	if large and kind != Kind.PLAIN:
		for state: StringName in [&"normal", &"pressed", &"hover", &"hover_pressed"]:
			var box := get_theme_stylebox(state) as StyleBoxFlat
			box.shadow_color = Color(HudColors.NATO, 0.3)
			box.shadow_size = roundi(HudSize.px(GLOW))
	if pose == &"hover":
		add_theme_stylebox_override(&"normal", get_theme_stylebox(&"hover"))
		add_theme_color_override(&"font_color", get_theme_color(&"font_hover_color"))
	queue_redraw()


func _draw() -> void:
	if pose == &"focus":
		draw_style_box(get_theme_stylebox(&"focus"), Rect2(Vector2.ZERO, size))


func _height() -> float:
	if large:
		return LARGE_HEIGHT
	if choice:
		return CHOICE_HEIGHT
	return COMPACT_HEIGHT if compact else HEIGHT


func _letters() -> int:
	if large:
		return LARGE_FONT_SIZE
	if choice:
		return CHOICE_FONT_SIZE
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
