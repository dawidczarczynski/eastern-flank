class_name StaffMapAimBlock
extends VBoxContainer
## The words beside a target in the strike mode (HUD v4, docs/design/hud_v4/hud_and_map.html
## "strike"): the chance or the reason large, facts under it, the price in amber and, once the
## target is chosen, Launch. Text on the map without a panel. Shows a StaffMapStrikeAim.build.

signal launch_pressed
signal cancel_pressed

const OFFSET := Vector2(34, -140)  # from the target to the top left corner, design px
const WIDTH := 230.0
## Tried heights of the block over or under the place of the design.
const PLACES_Y: Array[float] = [0.0, 40.0, 80.0, 130.0, 180.0, 230.0, 300.0, 380.0, -50.0, -100.0]
const NEAR := 0.2  # px² of a covered symbol one px nearer is worth
const CAPTION_WIDTH := 84.0
const EDGE := 14.0

var launch := HudButton.new("", HudButton.Kind.MAIN)
var drop := HudButton.new()
var _title := HudLabel.new("", 21, HudColors.ICE, true, WIDTH)
var _facts := VBoxContainer.new()
var _buttons := HBoxContainer.new()
var _model := {}
var _offset := Vector2.ZERO  # from the target to the top left corner, as last chosen


func _init() -> void:
	name = "AimBlock"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_title)
	_facts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_facts)
	_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_buttons)
	for button: HudButton in [launch, drop]:
		button.focus_mode = Control.FOCUS_NONE
		_buttons.add_child(button)
	launch.name = "Launch"
	launch.pressed.connect(func() -> void: launch_pressed.emit())
	drop.pressed.connect(func() -> void: cancel_pressed.emit())
	HudSize.track(self)
	hide()


func apply_hud_size() -> void:
	add_theme_constant_override(&"separation", roundi(HudSize.px(3.0)))
	_facts.add_theme_constant_override(&"separation", 0)
	_buttons.add_theme_constant_override(&"separation", roundi(HudSize.px(6.0)))
	for row in _facts.get_children():
		if row is HBoxContainer:
			(row.get_child(0) as Control).custom_minimum_size.x = HudSize.px(CAPTION_WIDTH)


## `chosen`: the target is fixed, the buttons ask for the strike; else it is only pointed at.
func present(model: Dictionary, chosen: bool) -> void:
	_model = model
	_title.text = model["title"]
	_title.set_ink(HudColors.ICE if model["ok"] else HudColors.WARN_TEXT)
	for row in _facts.get_children():
		_facts.remove_child(row)
		row.queue_free()
	for pair: Array in model["rows"]:
		_facts.add_child(_row(pair[0], pair[1]))
	for words: String in model["warnings"]:
		_facts.add_child(HudLabel.new(words, 11, HudColors.WARN_TEXT, false, WIDTH))
	_buttons.visible = chosen and model["ok"]
	launch.text = tr("Raise the level and launch") if model["raise"] else tr("Launch")
	launch.tooltip_text = tr("Key %s") % "Enter"
	drop.text = tr("Cancel")
	drop.tooltip_text = tr("Key %s") % "Esc"
	apply_hud_size()
	show()


func model() -> Dictionary:
	return _model if visible else {}


func title_text() -> String:
	return _title.text if visible else ""


## Beside the point `target`, whole inside `clear`: at the upper right as in the design, or the
## nearest place where it covers less of `taken` (symbols and goals).
func place(target: Vector2, clear: Rect2, taken: Array[Rect2]) -> void:
	reset_size()
	var k := HudSize.factor()
	var room := clear.grow(-EDGE * k)
	var gap := OFFSET.x * k
	var best := INF
	var first := target + OFFSET * k
	for away: float in [1.0, 2.0, 3.5, 5.0, 7.0]:
		for y: float in PLACES_Y:
			for x: float in [gap * away, -gap * away - size.x, gap * away - size.x * 0.5]:
				var wanted := Vector2(target.x + x, target.y + OFFSET.y * k + y * k)
				var at := wanted.clamp(room.position, (room.end - size).max(room.position))
				var rect := Rect2(at, size)
				var cost := at.distance_to(first) * NEAR
				for other in taken:
					cost += rect.grow(5.0 * k).intersection(other).get_area()
				if rect.grow(gap * 0.5).has_point(target):
					cost += size.x * size.y
				if cost < best:
					best = cost
					_offset = at - target
	follow(target)


## The target slid on the screen: the words go along.
func follow(target: Vector2) -> void:
	position = (target + _offset).round()


## The buttons only: the words let the mouse through to the map.
func covers(point: Vector2) -> bool:
	return visible and _buttons.visible and _buttons.get_global_rect().has_point(point)


func _row(words: String, value: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 0)
	var caption := HudLabel.new(words, 11, HudColors.SOFT)
	caption.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(caption)
	row.add_child(HudLabel.new(value, 11, HudColors.ICE, false, WIDTH - CAPTION_WIDTH))
	return row
