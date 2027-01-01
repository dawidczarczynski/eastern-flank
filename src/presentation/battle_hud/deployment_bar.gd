class_name DeploymentBar
extends Control
## The ribbon while the units are placed (TASK-359, docs/design/hud_v4/deployment.html), 56 px at
## 100 %: how many stand, Reset places, Place the rest for me and Start battle.

const HEIGHT := 56.0
const SIDE := 16.0

var place_rest := HudButton.new("", HudButton.Kind.PLAIN)
var start := HudButton.new("", HudButton.Kind.MAIN)
var _count := HudMapText.new("", 12, HudColors.ICE)
var _row := HBoxContainer.new()


## `reset` is the owner's button "Reset places".
func _init(reset: HudButton) -> void:
	name = "DeploymentBar"
	mouse_filter = Control.MOUSE_FILTER_STOP
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_row)
	_count.outlined = false
	_row.add_child(_count)
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row.add_child(space)
	for button: HudButton in [reset, place_rest, start]:
		button.focus_mode = Control.FOCUS_NONE
		_row.add_child(button)
	resized.connect(queue_redraw)
	HudSize.track(self)


func apply_hud_size() -> void:
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	offset_top = -HudSize.px(HEIGHT)
	_row.offset_left = HudSize.px(SIDE)
	_row.offset_right = -HudSize.px(SIDE)
	_row.add_theme_constant_override(&"separation", roundi(HudSize.px(10.0)))
	queue_redraw()


func refresh_texts() -> void:
	place_rest.text = tr("Place the rest for me")
	start.text = tr("Start battle")


## `view` = DeploymentModel.hud_view.
func show_view(view: Dictionary) -> void:
	var total := (view["slots"] as Array).size()
	var words := "%d of %d platoons placed" if view["platoons"] else "%d of %d units placed"
	_count.text = tr(words) % [total - view["left"], total]
	place_rest.visible = view["left"] > 0


func count_text() -> String:
	return _count.text


## The plate of the bar and of the list: the colours of the ribbon, without its blur.
static func paint_plate(item: Control) -> void:
	BrigadeSlot.paint_gradient(
		item,
		Rect2(Vector2.ZERO, item.size),
		Color(HudColors.RIBBON_TOP, HudRibbon.PLAIN_ALPHA),
		Color(HudColors.RIBBON_BOTTOM, HudRibbon.PLAIN_ALPHA)
	)


func _draw() -> void:
	paint_plate(self)
	draw_rect(Rect2(0.0, 0.0, size.x, 1.0), HudColors.LINE)
