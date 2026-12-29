class_name HudSlider
extends HSlider
## A slider of the HUD v4 look: a thin track, blue up to the round knob. 190 x 14 px at 100 %.

const BOX := Vector2(190, 14)
const TRACK_HEIGHT := 6.0
const KNOB_RADIUS := 7.0


func _init(share := 1.0) -> void:
	min_value = 0.0
	max_value = 1.0
	step = 0.05
	value = share
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var none := StyleBoxEmpty.new()
	for style: StringName in [&"slider", &"grabber_area", &"grabber_area_highlight"]:
		add_theme_stylebox_override(style, none)
	var clear := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
	for icon: StringName in [&"grabber", &"grabber_highlight", &"grabber_disabled"]:
		add_theme_icon_override(icon, clear)
	value_changed.connect(func(_value: float) -> void: queue_redraw())
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = BOX * HudSize.factor()
	queue_redraw()


func _draw() -> void:
	var radius := HudSize.px(KNOB_RADIUS)
	var height := HudSize.px(TRACK_HEIGHT)
	var middle := size.y * 0.5
	var knob := Vector2(lerpf(radius, size.x - radius, ratio), middle)
	_bar(0.0, size.x, middle, height, Color(HudColors.SOFT, 0.25))
	_bar(0.0, knob.x, middle, height, HudColors.NATO)
	draw_circle(knob, radius, HudColors.ICE if has_focus() else HudColors.NATO, true, -1.0, true)
	if has_focus():
		HudPaint.ring(self, knob, radius + HudSize.px(2.5), HudColors.ICE, 1.0)


func _bar(from: float, to: float, middle: float, height: float, color: Color) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(roundi(height * 0.5))
	draw_style_box(box, Rect2(from, middle - height * 0.5, to - from, height))
