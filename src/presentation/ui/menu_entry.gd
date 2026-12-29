class_name MenuEntry
extends Button
## One entry of the main menu in the HUD v4 look: `large` while the menu stands alone
## (docs/design/hud_v4/main_menu.html), else 28 px high beside a page (screens.html). Ice fill while
## its page is open.

const HEIGHT := 28.0
const WIDTH := 190.0
const PAD := 10.0
const FONT_SIZE := 14
const LARGE_HEIGHT := 34.0
const LARGE_WIDTH := 230.0
const LARGE_PAD := 12.0
const LARGE_FONT_SIZE := 16
const TEXT := Color("#cfe4f7")
const HOVER := Color(111 / 255.0, 182 / 255.0, 1.0, 0.25)
const DISABLED_ALPHA := 0.45

## Its page is open.
var chosen := false:
	set(value):
		chosen = value
		apply_hud_size()

## The menu stands alone, without a page.
var large := false:
	set(value):
		large = value
		apply_hud_size()


func _init() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = (
		(Vector2(LARGE_WIDTH, LARGE_HEIGHT) if large else Vector2(WIDTH, HEIGHT)) * HudSize.factor()
	)
	add_theme_font_override(&"font", HudPaint.font(chosen))
	add_theme_font_size_override(
		&"font_size", HudSize.font_px(LARGE_FONT_SIZE if large else FONT_SIZE)
	)
	var clear := Color(0, 0, 0, 0)
	var rest := HudColors.ICE if chosen else clear
	var over := HudColors.ICE if chosen else HOVER
	for state: StringName in [&"normal", &"disabled"]:
		add_theme_stylebox_override(state, _box(rest))
	for state: StringName in [&"hover", &"pressed", &"hover_pressed"]:
		add_theme_stylebox_override(state, _box(over))
	var focus := _box(clear)
	focus.border_color = HudColors.ICE
	focus.set_border_width_all(1)
	focus.set_expand_margin_all(HudSize.px(2.0) + 1.0)
	add_theme_stylebox_override(&"focus", focus)
	var ink := HudColors.INK if chosen else TEXT
	var over_ink := HudColors.INK if chosen else Color.WHITE
	add_theme_color_override(&"font_color", ink)
	add_theme_color_override(&"font_focus_color", ink)
	for state: String in ["hover", "pressed", "hover_pressed"]:
		add_theme_color_override("font_%s_color" % state, over_ink)
	add_theme_color_override(&"font_disabled_color", Color(TEXT, DISABLED_ALPHA))


func _box(fill: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.draw_center = fill.a > 0.0
	box.set_corner_radius_all(roundi(HudSize.px(HudButton.RADIUS)))
	var pad := LARGE_PAD if large else PAD
	box.content_margin_left = HudSize.px(pad)
	box.content_margin_right = HudSize.px(pad)
	return box
