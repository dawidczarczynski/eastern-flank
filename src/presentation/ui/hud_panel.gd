class_name HudPanel
extends MarginContainer
## The panel of the HUD v4 look (docs/design/hud_v4/map_windows.html): blue and see-through, no
## frame, `tab_text` as a plain heading; its lengths follow HudSize. Children are laid out inside it
## like in a MarginContainer. `lay_out` sets its width and padding.

const PADDING := Vector2(12, 10)
const RADIUS := 3.0
const TITLE_SIZE := 13
const TITLE_HEIGHT := 24.0

## The heading, already translated; "" = none.
var tab_text := "":
	set(value):
		tab_text = value
		_update_margins()
var title_ink := HudColors.ICE:
	set(value):
		title_ink = value
		queue_redraw()
## A panel that asks a question darkens everything behind it.
var dims := false
var _width := 0.0
var _padding := PADDING


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudSize.track(self)


## `width` and `padding` in design pixels; a width of 0 = as wide as the content.
func lay_out(width := 0.0, padding := PADDING) -> void:
	_width = width
	_padding = padding
	apply_hud_size()


func apply_hud_size() -> void:
	custom_minimum_size.x = HudSize.px(_width)
	_update_margins()


func _update_margins() -> void:
	var pad := HudSize.px(1.0) * _padding
	var title := HudSize.px(TITLE_HEIGHT) if tab_text.strip_edges() != "" else 0.0
	add_theme_constant_override(&"margin_left", roundi(pad.x))
	add_theme_constant_override(&"margin_right", roundi(pad.x))
	add_theme_constant_override(&"margin_top", roundi(pad.y + title))
	add_theme_constant_override(&"margin_bottom", roundi(pad.y))
	queue_redraw()
	update_minimum_size()


func _draw() -> void:
	if dims:
		draw_rect(Rect2(-global_position, get_viewport_rect().size), HudColors.DIM)
	var box := StyleBoxFlat.new()
	box.bg_color = HudColors.PANEL
	box.set_corner_radius_all(roundi(HudSize.px(RADIUS)))
	draw_style_box(box, Rect2(Vector2.ZERO, size))
	if tab_text.strip_edges() == "":
		return
	var pad := HudSize.px(1.0) * _padding
	var baseline := HudPaint.centred_baseline(pad.y + HudSize.px(8.0), TITLE_SIZE, true)
	HudPaint.text(
		self,
		Vector2(pad.x, baseline),
		tab_text,
		TITLE_SIZE,
		title_ink,
		true,
		HudPaint.Align.LEFT,
		false
	)
