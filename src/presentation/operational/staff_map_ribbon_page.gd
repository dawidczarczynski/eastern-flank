class_name StaffMapRibbonPage
extends RefCounted
## What one tab of the staff map's ribbon holds (HUD v4, TASK-346h): fills the ribbon while its tab
## is open and names what is left to do at the right end. Subclasses build the slots.

## Another text belongs at the right end of the ribbon.
signal end_changed

var _ribbon: HudRibbon  # null while another tab is open
var _quiet := false  # slots change because the model did


## The tab was opened: the ribbon is empty and this page fills it.
func enter(ribbon: HudRibbon) -> void:
	_ribbon = ribbon
	_build()


func leave() -> void:
	_ribbon = null


func is_shown() -> bool:
	return _ribbon != null


## The words at the right end, before End turn, and their hint.
func end_text() -> String:
	return ""


func end_hint() -> String:
	return ""


## The slot of the ribbon was clicked.
func slot_chosen(_slot: HudRibbonSlot) -> void:
	pass


## Makes everything again (another language).
func rebuild() -> void:
	if _ribbon != null:
		_ribbon.clear_slots()
		_build()


func _build() -> void:
	pass


func _press(slot: HudRibbonSlot, on: bool) -> void:
	if slot.button_pressed == on:
		return
	_quiet = true
	slot.button_pressed = on
	_quiet = false
	if on:
		_ribbon.reveal(slot)


## "Range 290 km": a soft word and a bold value on the ribbon.
static func fact(words: String, bold_words: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(HudLabel.plain(words, 11, HudColors.SOFT))
	var value := HudLabel.plain(bold_words, 12, HudColors.ICE, true)
	value.name = "Value"
	row.add_child(value)
	return row


static func small_button(words: String, hint := "") -> HudButton:
	var button := HudButton.new(words)
	button.compact = true
	button.focus_mode = Control.FOCUS_NONE
	button.tooltip_text = hint
	return button
