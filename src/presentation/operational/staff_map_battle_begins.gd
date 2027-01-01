class_name StaffMapBattleBegins
extends HudScreen
## "Battle begins" (TASK-346k, docs/design/hud_v4/screens.html "Battle begins"): the first waiting
## battle over the darkened map, both forces, the odds, and the choice to fight it or have it
## resolved; under the buttons the other battles that wait. It can be put aside to look at the
## map. Shows a StaffMapContactModel; emits what was clicked.

signal play_pressed
signal auto_pressed
signal resolve_pressed
signal aside_pressed

const WIDTH := 900.0
const BRIGHTNESS := 0.42
const STRIP_SHRINK := 0.85
const LEAST_SHRINK := 0.36
const SIDE_GAP := 40
const MOST_ROWS := 4
const QUEUE_WIDTH := 420.0

var play := HudButton.new("", HudButton.Kind.MAIN)
var auto := HudButton.new()
var aside := HudButton.new()
var resolve := HudButton.new()  # --debug only
var strips: Array[BattleFleetStrip] = []
var bar := HudValueBar.new(0.5, HudColors.BLUE, Vector2(10, 4))
var _title := HudLabel.new("", 22, Color.WHITE, true)
var _line := HudLabel.new("", 13, HudColors.ICE)
var _order := HudLabel.new("", 12, HudColors.SOFT)
var _odds := HudLabel.new("", 12, HudColors.ICE, true)
var _sides := HBoxContainer.new()
var _labels: Array[Dictionary] = []  # per side: words by key
var _buttons := HBoxContainer.new()
var _queue := VBoxContainer.new()
var _model := {}


func _init() -> void:
	super(WIDTH, BRIGHTNESS)
	name = "BattleBegins"
	for label: HudLabel in [_title, _line]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(label)
	_sides.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_sides)
	for i in 2:
		_build_side(i == 1)
	bar.size_flags_horizontal = Control.SIZE_FILL
	body.add_child(bar)
	for label: HudLabel in [_odds, _order]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(label)
	_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_child(HudButton.gap_above())
	footer.add_child(_buttons)
	var signals := {play: play_pressed, auto: auto_pressed, aside: aside_pressed}
	signals[resolve] = resolve_pressed
	for button: HudButton in signals:
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_answer.bind(signals[button]))
		_buttons.add_child(button)
	play.large = true
	resolve.hide()
	_queue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_queue.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	footer.add_child(_queue)
	HudSize.track(self)


func apply_hud_size() -> void:
	_sides.add_theme_constant_override(&"separation", roundi(HudSize.px(SIDE_GAP)))
	_buttons.add_theme_constant_override(&"separation", roundi(HudSize.px(6.0)))
	body.add_theme_constant_override(&"separation", roundi(HudSize.px(5.0)))
	footer.add_theme_constant_override(&"separation", roundi(HudSize.px(8.0)))
	_queue.custom_minimum_size.x = HudSize.px(QUEUE_WIDTH)
	place()


func set_debug(enabled: bool) -> void:
	resolve.visible = enabled


## Shows `model` (StaffMapContactModel.build) and the waiting battles (its `queue`); `anew` for
## another battle than the one shown: the answer for the last one must not count for it.
func present(model: Dictionary, waiting: Array[Dictionary], anew: bool) -> void:
	_model = model
	_title.text = model["title"]
	_line.text = model["line"]
	_odds.text = model["odds"]
	_order.text = model["order"]
	var sides: Array = model["sides"]
	for i in 2:
		_fill_side(i, sides[i])
	var total: int = sides[0]["total"] + sides[1]["total"]
	bar.value = float(sides[0]["total"]) / maxi(total, 1)
	bar.color = HudColors.BLUE if sides[0]["nato"] else HudColors.RUSSIA
	bar.track = HudColors.BLUE if sides[1]["nato"] else HudColors.RUSSIA
	bar.queue_redraw()
	play.text = tr("Fight this battle")
	play.tooltip_text = tr("Key %s") % "B"
	auto.text = tr("Resolve now")
	aside.text = tr("Look at the map")
	aside.tooltip_text = tr("Key %s") % "Esc"
	resolve.text = tr("CONTACT_RESOLVE_DEBUG")
	_fill_queue(waiting)
	appear(anew)


func model() -> Dictionary:
	return _model


func title_text() -> String:
	return _title.text


## The words of side `i` (0 = own): "name", "strength", "who", "units", "posture", "support".
func side_text(i: int, key: String) -> String:
	return (_labels[i][key] as HudLabel).text


func queue_texts() -> Array[String]:
	var found: Array[String] = []
	for label: Label in _queue.find_children("*", "Label", true, false):
		found.append(label.text)
	return found


## B: like a click on Fight this battle.
func press_play() -> void:
	play.pressed.emit()


func press_auto() -> void:
	auto.pressed.emit()


func press_aside() -> void:
	aside.pressed.emit()


## Low windows get smaller drawings before anything has to scroll.
func place() -> void:
	if strips.size() == 2 and size.x > 0.0 and visible:
		settle()
		var wanted := body.get_combined_minimum_size().y - strips[0].custom_minimum_size.y
		var left := (room() - wanted) / HudSize.px(BattleFleetStrip.HEIGHT + 1.0)
		var shrink := clampf(left, LEAST_SHRINK, STRIP_SHRINK)
		for strip in strips:
			if not is_equal_approx(strip.custom_minimum_size.y, _strip_height(shrink)):
				strip.set_shrink(shrink)
	super()


func _strip_height(shrink: float) -> float:
	return HudSize.px(BattleFleetStrip.HEIGHT + 1.0) * shrink


func _answer(answer: Signal) -> void:
	if hears():
		answer.emit()


func _build_side(enemy: bool) -> void:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_stretch_ratio = 1.0
	box.custom_minimum_size.x = 1.0
	box.add_theme_constant_override(&"separation", 1)
	_sides.add_child(box)
	var strip := BattleFleetStrip.new()
	strip.labelled = false
	box.add_child(strip)
	strips.append(strip)
	var words := {
		"name": HudLabel.new("", 15, Color.WHITE, true),
		"strength": HudLabel.new("", 13, HudColors.ICE, true),
	}
	for key: String in ["who", "units", "posture", "support"]:
		words[key] = HudLabel.new("", 12, HudColors.SOFT)
	_labels.append(words)
	box.add_child(line(words["name"], words["strength"], enemy))
	box.add_child(line(words["who"], words["units"], enemy))
	box.add_child(line(words["posture"], words["support"], enemy))


func _fill_side(i: int, side: Dictionary) -> void:
	for key: String in _labels[i]:
		(_labels[i][key] as HudLabel).text = side[key]
	(_labels[i]["support"] as HudLabel).set_ink(
		HudColors.WARN_TEXT if side["reduced"] else HudColors.SOFT
	)
	strips[i].show_types(side["types"], side["nato"], i == 1)


func _fill_queue(waiting: Array[Dictionary]) -> void:
	for child in _queue.get_children():
		_queue.remove_child(child)
		child.queue_free()
	_queue.visible = waiting.size() > 1
	if waiting.size() <= 1:
		return
	_queue.add_child(HudLabel.new(tr("%d battles wait") % waiting.size(), 12, HudColors.ICE, true))
	for i in mini(waiting.size(), MOST_ROWS):
		var ink := Color.WHITE if i == 0 else HudColors.SOFT
		_queue.add_child(
			line(
				HudLabel.new(waiting[i]["place"], 12, ink),
				HudLabel.new(waiting[i]["when"], 12, HudColors.WARN if i == 0 else ink)
			)
		)
	if waiting.size() > MOST_ROWS:
		var more := tr("%d more") % (waiting.size() - MOST_ROWS)
		_queue.add_child(HudLabel.new(more, 12, HudColors.SOFT))
