class_name MenuPage
extends Control
## A page of the main menu (TASK-346c): it opens beside the menu, over the same background. Its
## texts and controls stand in `column`; a page may add a ribbon and drawings on the map.
## Pages hold no rules and change no scene: they emit signals, MainMenu acts.

## Left edge of the column and the share of its height above the middle of the screen (mock-up).
const LEFT := 310.0
const ABOVE_MIDDLE := 0.58
const EDGE := 8.0
const TITLE_SIZE := 18
const TITLE_INK := Color.WHITE
const TEXT_INK := Color("#cfe4f7")

## Shown behind the page: the map (true) or the blurred battle.
var on_map := false
var column := VBoxContainer.new()
var ribbon: HudRibbon
var _left := LEFT


func _init(separation := 10.0, left := LEFT) -> void:
	_left = left
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.set_meta(&"separation_100", separation)
	column.minimum_size_changed.connect(_place)
	resized.connect(_place)
	add_child(column)
	HudSize.track(self)


func apply_hud_size() -> void:
	var separation: float = column.get_meta(&"separation_100")
	column.add_theme_constant_override(&"separation", roundi(HudSize.px(separation)))
	_place()


## Sets every text in the current language.
func refresh_texts() -> void:
	pass


## The page was opened: read what it shows (saves, operation) now, not when the menu starts.
func opened() -> void:
	pass


## The control that takes the keyboard when the page opens; null when there is none.
func first_focus() -> Control:
	return null


## Puts `box` at `left` (design pixels) with its middle a little above that of the screen; it stays
## clear of the lower `keep_free` pixels.
static func place(box: Control, left: float, view: Vector2, keep_free := 0.0) -> void:
	var needed := box.get_combined_minimum_size()
	var lowest := maxf(EDGE, view.y - keep_free - needed.y - EDGE)
	var top := clampf(view.y * 0.5 - needed.y * ABOVE_MIDDLE, EDGE, lowest)
	box.size = needed
	box.position = Vector2(HudSize.px(left), top).round()


func _place() -> void:
	place(column, _left, size, HudSize.px(HudRibbon.HEIGHT) if ribbon != null else 0.0)


## Adds the ribbon along the bottom edge of the page.
func _add_ribbon() -> HudRibbon:
	ribbon = HudRibbon.new()
	add_child(ribbon)
	return ribbon


func _title(parent: Control = column) -> HudLabel:
	var title := HudLabel.new("", TITLE_SIZE, TITLE_INK, true)
	parent.add_child(title)
	return title


## A drawing in the ribbon that only shows what there is: no hover, no click.
static func show_units(into: HudRibbon, counts: Dictionary, nato: bool) -> void:
	for slot in into.slots():
		slot.get_parent().remove_child(slot)
		slot.queue_free()
	for unit_id: StringName in counts:
		var words := "%d %s" % [counts[unit_id], UnitDrawings.short_name(unit_id)]
		var slot := HudRibbonSlot.for_unit(words, unit_id, nato)
		slot.copies = mini(counts[unit_id], HudRibbonSlot.MAX_COPIES)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.focus_mode = Control.FOCUS_NONE
		into.add_slot(slot)
