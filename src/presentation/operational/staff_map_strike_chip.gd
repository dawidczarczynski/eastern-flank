class_name StaffMapStrikeChip
extends FramedPanel
## The strike report as one line (HUD v4, TASK-346h): what was fired and what it did. A click opens
## the journal at the strike, ‹ › leaf through several reports, X drops the report. Pure view fed
## by StaffMapStrikeReports.

signal toggle_requested
signal browse_requested(delta: int)
signal close_requested

var _row := HBoxContainer.new()
var _summary := HudRowButton.new()
var _browser := HBoxContainer.new()
var _close := StaffMapCloseButton.new()


func _init() -> void:
	super()
	name = "StrikeChip"
	mouse_filter = Control.MOUSE_FILTER_STOP
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_row)
	_summary.pressed.connect(func() -> void: toggle_requested.emit())
	_row.add_child(_summary)
	_row.add_child(_browser)
	_close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_close.pressed.connect(func() -> void: close_requested.emit())
	_close.use_glass()
	_row.add_child(_close)
	use_glass(0.0, Vector2(12, 5))
	hide()


func apply_hud_size() -> void:
	super()
	_row.add_theme_constant_override(&"separation", roundi(HudSize.px(10.0)))
	_browser.add_theme_constant_override(&"separation", roundi(HudSize.px(5.0)))
	_fit()


func close_button() -> StaffMapCloseButton:
	return _close


## "Your strike 3 × JASSM-ER, 1 hit" (tests).
func text_of() -> String:
	return "%s %s" % [_summary.words.text, _summary.key.text]


func present(model: Dictionary, index: int, total: int) -> void:
	_summary.words.text = tr("Your strike") if model["own"] else tr("Enemy strike")
	_summary.words.set_ink(HudColors.side(int(model["striker"]) == 0))
	_summary.key.text = model["chip"]
	_summary.key.set_ink(HudColors.ICE)
	_summary.tooltip_text = tr("Show in the journal")
	for child in _browser.get_children():
		_browser.remove_child(child)
		child.queue_free()
	if total > 1:
		StaffMapStrikeReport.add_browser(_browser, index, total, browse_requested.emit)
	show()
	_fit()


## A button does not grow with the labels in it.
func _fit() -> void:
	var gap := HudSize.px(HudRowButton.GAP)
	_summary.custom_minimum_size.x = ceilf(
		(
			_summary.words.get_combined_minimum_size().x
			+ _summary.key.get_combined_minimum_size().x
			+ gap * 2.0
		)
	)
	reset_size()
