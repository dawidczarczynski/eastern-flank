class_name StaffMapBattleResult
extends HudScreen
## The end of a battle on the staff map (TASK-094c, HUD v4: TASK-346k, built from the parts of the
## battle's own result screen, docs/design/hud_v4/screens.html result()): shown after "Back to the
## map" and after Resolve now. Victory, Defeat or Draw, both sides with the lost companies pale,
## strength, readiness, retreat and the losses of every company. Shows a
## StaffMapBattleResultModel. Enter, Esc or the button closes it.

signal closed

const WIDTH := 940.0
const SIDE_GAP := 56.0
const STRIP_SHRINK := 0.8
const LEAST_SHRINK := 0.5
const NUMBER_WIDTH := 52.0

var back := HudButton.new("", HudButton.Kind.MAIN)
var strips: Array[BattleFleetStrip] = []
var _title := HudLabel.new("", 26, Color.WHITE, true)
var _line := HudLabel.new("", 12, HudColors.ICE)
var _sides := HBoxContainer.new()
var _labels: Array[Dictionary] = []  # per side: words by key
var _bars: Array[HudValueBar] = []
var _tables: Array[GridContainer] = []
var _model := {}


func _init() -> void:
	super(WIDTH)
	name = "BattleResultNotice"
	for label: HudLabel in [_title, _line]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(label)
	_sides.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_sides)
	for i in 2:
		_build_side(i == 1)
	back.large = true
	back.name = "BackToTheMap"
	back.focus_mode = Control.FOCUS_NONE
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(answer)
	footer.add_child(HudButton.gap_above())
	footer.add_child(back)
	HudSize.track(self)


func apply_hud_size() -> void:
	_sides.add_theme_constant_override(&"separation", roundi(HudSize.px(SIDE_GAP)))
	body.add_theme_constant_override(&"separation", roundi(HudSize.px(6.0)))
	for table in _tables:
		table.add_theme_constant_override(&"h_separation", roundi(HudSize.px(8.0)))
		table.add_theme_constant_override(&"v_separation", 0)
	for label: Label in find_children("Number*", "Label", true, false):
		label.custom_minimum_size.x = HudSize.px(NUMBER_WIDTH)
	place()


## Shows `model` (StaffMapBattleResultModel.build); `anew` false only for new words of the same
## result.
func present(model: Dictionary, anew := true) -> void:
	_model = model
	_title.text = model["outcome"]
	_line.text = model["line"]
	var sides: Array = model["sides"]
	for i in 2:
		var side: Dictionary = sides[i]
		for key: String in _labels[i]:
			(_labels[i][key] as HudLabel).text = side[key]
		(_labels[i]["fate"] as HudLabel).set_ink(
			HudColors.WARN_TEXT if side["lost"] else HudColors.SOFT
		)
		_bars[i].value = side["share"]
		_bars[i].color = HudColors.BLUE if side["nato"] else HudColors.RUSSIA
		strips[i].show_types(side["types"], side["nato"], i == 1)
		_fill_table(i, side)
	back.text = tr("Back to the map")
	back.tooltip_text = tr("Key %s") % "Enter"
	apply_hud_size()
	appear(anew)


func model() -> Dictionary:
	return _model


func title_text() -> String:
	return _title.text


func line_text() -> String:
	return _line.text


## The words of side `i` (0 = own): "name", "fate", "strength", "readiness".
func side_text(i: int, key: String) -> String:
	return (_labels[i][key] as HudLabel).text


## Rows of side `i`'s table without the head and the total.
func company_count(i: int) -> int:
	return (_model["sides"][i]["companies"] as Array).size()


## Enter, Esc and the button; the moment after it appeared does not count.
func answer() -> void:
	if hears():
		close()


func close() -> void:
	if visible:
		hide()
		closed.emit()


func place() -> void:
	if strips.size() == 2:
		var tight := room() < HudSize.px(420.0)
		for strip in strips:
			if strip.labelled != tight and is_equal_approx(strip.shrink(), _shrink(tight)):
				continue
			strip.labelled = not tight  # too small to read; the table has the numbers
			strip.set_shrink(_shrink(tight))
	super()


func _shrink(tight: bool) -> float:
	return LEAST_SHRINK if tight else STRIP_SHRINK


func _build_side(enemy: bool) -> void:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size.x = 1.0
	box.add_theme_constant_override(&"separation", 3)
	_sides.add_child(box)
	var strip := BattleFleetStrip.new()
	box.add_child(strip)
	strips.append(strip)
	var words := {
		"name": HudLabel.new("", 15, Color.WHITE, true),
		"fate": HudLabel.new("", 12, HudColors.SOFT),
		"strength": HudLabel.new("", 12, HudColors.ICE),
		"readiness": HudLabel.new("", 12, HudColors.SOFT),
	}
	_labels.append(words)
	box.add_child(words["name"])
	box.add_child(words["fate"])
	var bar := HudValueBar.new(1.0, HudColors.BLUE, Vector2(10, 5))
	bar.track = Color(HudColors.SOFT, 0.25)
	bar.from_right = enemy
	bar.size_flags_horizontal = Control.SIZE_FILL
	_bars.append(bar)
	box.add_child(bar)
	box.add_child(line(words["strength"], words["readiness"], enemy))
	if enemy:
		for key: String in ["name", "fate"]:
			(words[key] as HudLabel).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for key: String in ["name", "fate"]:
		(words[key] as HudLabel).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var table := GridContainer.new()
	table.columns = 4
	table.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tables.append(table)
	box.add_child(table)


func _fill_table(i: int, side: Dictionary) -> void:
	var table := _tables[i]
	for child in table.get_children():
		table.remove_child(child)
		child.queue_free()
	_add_row(
		table,
		[
			tr("BATTLE_RESULT_COL_UNIT"),
			tr("BATTLE_RESULT_COL_START"),
			tr("BATTLE_RESULT_COL_LEFT"),
			tr("BATTLE_RESULT_COL_LOST")
		],
		HudColors.SOFT
	)
	for company: Dictionary in side["companies"]:
		var before: int = company["before"]
		var after: int = company["after"]
		var gone := after <= 0 and before > 0
		var words: String = company["name"]
		if gone:
			words += ", " + tr("BATTLE_RESULT_DESTROYED").to_lower()
		_add_row(
			table,
			[words, str(before), str(after), str(before - after)],
			HudColors.WARN_TEXT if gone else HudColors.ICE
		)
	var lost: int = side["before"] - side["after"]
	_add_row(
		table,
		[tr("BATTLE_RESULT_COL_TOTAL"), str(side["before"]), str(side["after"]), str(lost)],
		Color.WHITE,
		true
	)


func _add_row(table: GridContainer, cells: Array, ink: Color, bold := false) -> void:
	for i in cells.size():
		var label := HudLabel.new(cells[i], 11, ink, bold)
		if i == 0:
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		else:
			label.name = "Number"
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		table.add_child(label, true)
