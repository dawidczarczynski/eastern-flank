class_name BattlePause
extends Control
## The pause of a battle (TASK-346f, docs/design/hud_v4/screens.html `.ps`): a small panel under the
## Menu button with Resume, Save (only where a match record can be written), Settings and Leave the
## battle, and one sentence saying what leaving loses. Leaving asks once more in the same panel.
## Settings opens the settings page of the main menu beside the panel. While it is open nothing
## behind it takes the mouse; the owner holds the keys and the camera back. Holds no rules: emits
## `save_pressed` and `leave_confirmed`, the owner acts.

signal save_pressed
signal leave_confirmed
signal opened
signal closed

const CAMPAIGN_LOSS := (
	"The battle is finished automatically from the positions reached and its result goes to "
	+ "the operation."
)
const SINGLE_LOSS := "This battle cannot be continued later: leaving ends it."
const RECORD_NOTE := "Save only writes a record for bug reports."
const SETTINGS_NOTE := (
	"Language and graphics are set in the main menu" + " and count from the next battle."
)

const EDGE := Vector2(14, 12)
const PANEL_AT := Vector2(14, 46)
const WIDTH := 210.0
const PADDING := 8.0
const TEXT_SIDE := 10.0
const RADIUS := 3.0
## The map behind is a little darker, and more so behind the settings.
const DIM_SHARE := 0.6

var menu_button := HudButton.new("", HudButton.Kind.PLAIN, true)
var resume := HudRowButton.new("", "Esc", true)
var save := HudRowButton.new("", "F5", true)
var settings := HudRowButton.new("", "", true)
var leave := HudRowButton.new("", "", true)
var leave_yes := HudButton.new("", HudButton.Kind.ALERT)
var stay := HudRowButton.new("", "Esc", true)
var page: MenuSettingsPage  # made when Settings is first opened
var _campaign: bool
var _can_save: bool
var _settings_path: String
var _dim := ColorRect.new()
var _panel := PanelContainer.new()
var _column := VBoxContainer.new()
var _text_frame := MarginContainer.new()
var _loss := HudLabel.plain("", 11, HudColors.ICE, false, WIDTH - 2.0 * (PADDING + TEXT_SIDE))


func _init(campaign := false, can_save := false, settings_path := GameSettings.PATH) -> void:
	_campaign = campaign
	_can_save = can_save
	_settings_path = settings_path
	name = "BattlePause"
	z_index = 20
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)
	_column.add_theme_constant_override(&"separation", 0)
	_panel.add_child(_column)
	for row: Control in [resume, save, settings, leave, leave_yes, stay]:
		_column.add_child(row)
	leave_yes.focus_mode = Control.FOCUS_NONE
	leave_yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text_frame.add_child(_loss)
	_column.add_child(_text_frame)
	add_child(_panel)
	menu_button.focus_mode = Control.FOCUS_NONE
	add_child(menu_button)
	menu_button.pressed.connect(close)
	resume.pressed.connect(close)
	save.pressed.connect(func() -> void: save_pressed.emit())
	settings.pressed.connect(toggle_settings)
	leave.pressed.connect(ask_leave)
	leave_yes.pressed.connect(func() -> void: leave_confirmed.emit())
	stay.pressed.connect(cancel_leave)
	save.visible = can_save
	_ask(false)
	hide()
	HudSize.track(self)


func _ready() -> void:
	refresh_texts()


func apply_hud_size() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = HudColors.PANEL
	box.set_corner_radius_all(roundi(HudSize.px(RADIUS)))
	box.set_content_margin_all(HudSize.px(PADDING))
	_panel.add_theme_stylebox_override(&"panel", box)
	_panel.custom_minimum_size.x = HudSize.px(WIDTH)
	_panel.position = PANEL_AT * HudSize.factor()
	_panel.reset_size()
	menu_button.position = EDGE * HudSize.factor()
	menu_button.reset_size()
	for side: StringName in [&"margin_left", &"margin_right"]:
		_text_frame.add_theme_constant_override(side, roundi(HudSize.px(TEXT_SIDE)))
	_text_frame.add_theme_constant_override(&"margin_top", roundi(HudSize.px(6.0)))
	_text_frame.add_theme_constant_override(&"margin_bottom", roundi(HudSize.px(4.0)))


func refresh_texts() -> void:
	menu_button.text = tr("Menu")
	menu_button.set_pressed_no_signal(true)
	resume.words.text = tr("Resume")
	save.words.text = tr("Save record")
	settings.words.text = tr("Settings")
	leave.words.text = tr("Leave the battle")
	leave_yes.text = tr("Yes, leave")
	stay.words.text = tr("Stay")
	_loss.text = loss_text()
	_panel.reset_size()


## What leaving this battle loses, translated.
func loss_text() -> String:
	if _campaign:
		return tr(CAMPAIGN_LOSS)
	return "%s %s" % [tr(SINGLE_LOSS), tr(RECORD_NOTE)] if _can_save else tr(SINGLE_LOSS)


func shown_text() -> String:
	return _loss.text


func is_open() -> bool:
	return visible


func is_asking() -> bool:
	return leave_yes.visible


func is_in_settings() -> bool:
	return page != null and page.visible


## The Menu button, or Esc with nothing to cancel.
func toggle() -> void:
	if visible:
		close()
	else:
		open()


func open() -> void:
	if visible:
		return
	refresh_texts()
	_ask(false)
	_show_settings(false)
	show()
	opened.emit()


## True when it was open.
func close() -> bool:
	if not visible:
		return false
	_show_settings(false)
	hide()
	closed.emit()
	return true


## Esc: the settings, the question, then the panel; true when something was closed.
func close_topmost() -> bool:
	if not visible:
		return false
	if is_in_settings():
		_show_settings(false)
	elif is_asking():
		cancel_leave()
	else:
		close()
	return true


func ask_leave() -> void:
	_show_settings(false)
	_ask(true)


func cancel_leave() -> void:
	_ask(false)


func toggle_settings() -> void:
	_show_settings(not is_in_settings())


func _ask(on: bool) -> void:
	for row: Control in [resume, settings, leave]:
		row.visible = not on
	save.visible = _can_save and not on
	leave_yes.visible = on
	stay.visible = on
	_panel.reset_size()


func _show_settings(on: bool) -> void:
	if on and page == null:
		var sound := GameSettings.load_sound(_settings_path)
		page = MenuSettingsPage.new(_settings_path, sound, true)
		add_child(page)
		page.refresh_texts()
	if page != null:
		if on:
			page.refresh_texts()
		page.visible = on
	settings.held = on
	_dim.color = Color(HudColors.DIM, 0.75 if on else HudColors.DIM.a * DIM_SHARE)
