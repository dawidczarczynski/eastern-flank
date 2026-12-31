class_name StaffMapPoliticsPage
extends StaffMapRibbonPage
## The Politics tab (HUD v4, docs/design/hud_v4/hud_and_map.html "politics"): one slot per political
## decision with its price; the chosen one says what it does, for which country (or which
## support), and has Confirm, or the reason why not. A decision that brings the war to its highest
## level, or ends it, asks once more. Shows StaffMapDecisionsModel.ribbon_rows, reports clicks.

signal decision_picked(id: StringName)
signal choice_stepped(delta: int)
signal confirm_pressed
signal cancel_pressed

const EFFECT_WIDTH := 330.0

var _rows: Array[Dictionary] = []
var _chosen: StringName = &""
var _choices := {}  # StringName -> index of the country / package
var _asking := false
var _left := 0
var _hint := ""
var _details := {}  # StringName -> Details


## Beside the chosen decision: what it does; country, Confirm or the reason.
class Details:
	extends VBoxContainer

	var effect := HudLabel.plain("", 11, HudColors.ICE, false, EFFECT_WIDTH)
	var earlier := StaffMapRibbonPage.small_button("‹")
	var target := HudLabel.plain("", 12, HudColors.ICE, true)
	var later := StaffMapRibbonPage.small_button("›")
	var take := HudButton.new("", HudButton.Kind.MAIN)
	var drop := StaffMapRibbonPage.small_button("")
	var reason := HudLabel.plain("", 11, HudColors.WARN_TEXT)
	var line := HBoxContainer.new()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		alignment = BoxContainer.ALIGNMENT_CENTER
		add_child(effect)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(line)
		take.compact = true
		take.focus_mode = Control.FOCUS_NONE
		for part: Control in [earlier, target, later, take, drop, reason]:
			line.add_child(part)
		HudSize.track(self)

	func apply_hud_size() -> void:
		add_theme_constant_override(&"separation", roundi(HudSize.px(3.0)))
		line.add_theme_constant_override(&"separation", roundi(HudSize.px(7.0)))


## `choices`: the chosen country / package of each decision; `asking`: the chosen decision waits for
## a second Confirm; `left` decisions of this turn.
func show_decisions(
	rows: Array[Dictionary],
	chosen: StringName,
	choices: Dictionary,
	asking: bool,
	left: int,
	hint: String
) -> void:
	var same := _ids(rows) == _ids(_rows)
	_rows = rows
	_chosen = chosen
	_choices = choices
	_asking = asking
	_hint = hint
	if _left != left:
		_left = left
		end_changed.emit()
	if _ribbon == null:
		return
	if same:
		_update()
	else:
		rebuild()


func end_text() -> String:
	return BrigadeBuilderText.counted("DECISIONS_LEFT", _left)


func end_hint() -> String:
	return _hint


func slot(id: StringName) -> StaffMapDecisionSlot:
	if _ribbon != null:
		for found in _ribbon.slots():
			if (found as StaffMapDecisionSlot).decision == id:
				return found
	return null


func details(id: StringName) -> Details:
	return _details.get(id)


func slot_chosen(picked: HudRibbonSlot) -> void:
	if not _quiet:
		decision_picked.emit((picked as StaffMapDecisionSlot).decision)


func _build() -> void:
	_details.clear()
	for row in _rows:
		var made := StaffMapDecisionSlot.new()
		made.focus_mode = Control.FOCUS_NONE
		made.decision = row["id"]
		var beside := Details.new()
		beside.earlier.pressed.connect(func() -> void: choice_stepped.emit(-1))
		beside.later.pressed.connect(func() -> void: choice_stepped.emit(1))
		beside.take.pressed.connect(func() -> void: confirm_pressed.emit())
		beside.drop.pressed.connect(func() -> void: cancel_pressed.emit())
		_details[row["id"]] = beside
		_ribbon.add_slot(made, beside)
	_update()


func _update() -> void:
	for row in _rows:
		var id: StringName = row["id"]
		var options: Array = row["choices"]
		var choice: Dictionary = options[_choices.get(id, 0)]
		var usable := options.any(func(c: Dictionary) -> bool: return c["enabled"])
		var shown := slot(id)
		shown.show_decision(id, row["title"], price(choice), not usable)
		shown.tooltip_text = tr("Key %d") % StaffMapDecisionsModel.hot_key(id)
		_press(shown, id == _chosen)
		_fill(details(id), choice, options.size(), _asking and id == _chosen)


func _fill(beside: Details, choice: Dictionary, options: int, asking: bool) -> void:
	beside.effect.text = choice["confirm"] if asking else choice["effect"]
	var width := HudPaint.text_width(beside.effect.text, 11) / HudSize.factor() + 4.0
	beside.effect.wrap_width = minf(width, EFFECT_WIDTH)
	beside.effect.apply_hud_size()
	var several := options > 1 and not asking
	beside.earlier.visible = several
	beside.later.visible = several
	var stance: String = choice["stance_text"]
	beside.target.text = choice["name"]
	if stance != "" and choice["name"] != "":
		beside.target.text = "%s, %s" % [choice["name"], stance.to_lower()]
	beside.target.visible = beside.target.text != "" and not asking
	beside.take.visible = choice["enabled"]
	var nuclear: bool = asking and choice["id"] == StaffMapDecisionsModel.NUCLEAR
	beside.take.text = tr("Use nuclear weapon") if nuclear else tr("Confirm")
	beside.take.tooltip_text = tr("Key %s") % "Enter"
	beside.take.kind = HudButton.Kind.ALERT if choice["danger"] else HudButton.Kind.MAIN
	beside.take.apply_hud_size()
	beside.drop.visible = asking
	beside.drop.text = tr("Cancel")
	beside.reason.visible = not choice["enabled"]
	beside.reason.text = (
		choice["reason"] if choice["reason"] != "" else choice.get("state_text", "")
	)


## "Level +1", "Level −1", "No cost" (docs/design/hud_v4).
static func price(choice: Dictionary) -> String:
	if choice["cost_kind"] == &"free" and not choice.get("response", false):
		return String(TranslationServer.translate("No cost"))
	return choice["cost_text"]


static func _ids(rows: Array[Dictionary]) -> Array:
	return rows.map(func(row: Dictionary) -> Variant: return row["id"])
