class_name BattleFireCard
extends Container
## The forecast beside the target (TASK-346e, docs/design/hud_v4/hud_and_map.html "Fire"): the hit
## chance as a heading, the facts of BattleFireModel in rows, the button that gives the order and
## Back. Words stand on the map without a panel. The owner places it.

signal confirmed
signal back_pressed

const HEADING := 20
const TEXT := 12
const GAP := 5.0

var _heading := HudMapText.new("", HEADING, Color.WHITE, true)
var _rows := GridContainer.new()
var _buttons := HBoxContainer.new()
var _confirm := HudButton.new("", HudButton.Kind.MAIN)
var _back := HudButton.new()
var _shown: Array = []


func _init() -> void:
	name = "FireCard"
	mouse_filter = Control.MOUSE_FILTER_STOP
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_rows.columns = 2
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for part: Control in [_heading, _rows, _buttons]:
		add_child(part)
	for button: HudButton in [_confirm, _back]:
		button.focus_mode = Control.FOCUS_NONE
		_buttons.add_child(button)
	_confirm.pressed.connect(func() -> void: confirmed.emit())
	_back.pressed.connect(func() -> void: back_pressed.emit())
	hide()
	HudSize.track(self)


## Shows a card of BattleFireModel; the same card again costs nothing.
func show_card(card: Dictionary) -> void:
	var key := [card["title"], card["rows"], card["confirm"], HudSize.percent]
	if key != _shown:
		_shown = key
		_heading.text = card["title"]
		_heading.color = Color.WHITE if card["problem"] == "" else HudColors.WARN_TEXT
		_confirm.text = card["confirm"]
		_confirm.visible = card["confirm"] != ""
		_back.text = tr("Back")
		for child in _rows.get_children():
			_rows.remove_child(child)
			child.queue_free()
		for row: Array in card["rows"]:
			_rows.add_child(HudMapText.new(row[0], TEXT, HudColors.ICE))
			_rows.add_child(HudMapText.new(row[1], TEXT, Color.WHITE, true))
		update_minimum_size()
	show()


func words() -> PackedStringArray:
	var out := PackedStringArray([_heading.text])
	for child: HudMapText in _rows.get_children():
		out.append(child.text)
	return out


func buttons() -> Array[BaseButton]:
	return [_confirm, _back]


func apply_hud_size() -> void:
	_rows.add_theme_constant_override(&"h_separation", roundi(HudSize.px(12.0)))
	_rows.add_theme_constant_override(&"v_separation", 0)
	_buttons.add_theme_constant_override(&"separation", roundi(HudSize.px(GAP)))
	update_minimum_size()
	queue_sort()


func _get_minimum_size() -> Vector2:
	var room := Vector2.ZERO
	for part: Control in [_heading, _rows, _buttons]:
		var need := part.get_combined_minimum_size()
		room = Vector2(maxf(room.x, need.x), room.y + need.y)
	return room + Vector2(0.0, HudSize.px(GAP))


func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN:
		return
	var top := 0.0
	for part: Control in [_heading, _rows, _buttons]:
		if part == _buttons:
			top += HudSize.px(GAP)
		var need := part.get_combined_minimum_size()
		fit_child_in_rect(part, Rect2(Vector2(0.0, top), need))
		top += need.y
