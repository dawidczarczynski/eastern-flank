class_name StaffMapStrikeReport
extends StaffMapWindow
## What a strike did (HUD v4, TASK-346h; no mock-up of its own, built like the windows of
## docs/design/hud_v4/map_windows.html): weapon, target, hits, the target's condition, who shot
## missiles down, the level of the war and what is left. Shows a StaffMapStrikeText.report_model
## given by StaffMapStrikeReports.

signal browse_requested(delta: int)
signal log_requested

const GLASS_WIDTH := 330.0
const INNER := GLASS_WIDTH - 24.0

var _column := VBoxContainer.new()


func _init() -> void:
	super()
	name = "StrikeReport"
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override(&"separation", 0)
	add_child(_column)
	use_glass(GLASS_WIDTH)


## Shows report `index` of `total`.
func present(model: Dictionary, index := 0, total := 1) -> void:
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	var own: bool = model["own"]
	tab_text = tr("Your strike") if own else tr("Enemy strike")
	title_ink = HudColors.side(int(model["striker"]) == 0)
	tooltip_text = model["fallback"]
	_row(tr("Weapon"), "%d × %s" % [model["count"], model["name"]])
	var place: String = model["target_place"]
	_row(tr("Target"), model["target_name"])
	if place != "":
		_row(tr("Country"), place)
	for part: Array in [
		["Hit", &"hits"], ["Shot down", &"intercepted"], ["Missed the target", &"misses"]
	]:
		if int(model[part[1]]) > 0:
			_row(tr(part[0]), tr("%d of %d") % [model[part[1]], model["count"]])
	_target_rows(model["target"])
	if model.get("suppressed_line", "") != "":
		_words(model["suppressed_line"], HudColors.ICE)
	for site: Dictionary in model["interceptors"]:
		_row(tr("Shot down by"), "%s, %d" % [site["name"], site["count"]])
	_level_rows(model["escalation"])
	if own:
		var stock: Dictionary = model["stock"]
		_row(tr("Weapons left"), "%d → %d" % [stock["before"], stock["after"]])
		_row(tr("Strikes left"), tr("%d of %d") % [model["strikes_left"], model["strikes_max"]])
	_column.add_child(_footer(index, total))
	show()
	reset_size()


## Every text of the window (tests).
func texts() -> Array[String]:
	var found: Array[String] = [tab_text]
	for label: Label in _column.find_children("*", "Label", true, false):
		found.append(label.text)
	return found


## The bold value beside `words` (translated); "" when there is no such line.
func value_of(words: String) -> String:
	for child in _column.get_children():
		var row := child as HudRow
		if row != null and row.caption.text == words:
			return row.value.text
	return ""


func _target_rows(target: Dictionary) -> void:
	var words := tr("Condition") if target["kind"] == &"integrity" else tr("Strength")
	if target["no_damage"]:
		_row(words, tr("No damage"))
		return
	_row(words, "%d → %d" % [target["before"], target["after"]])
	if target["destroyed"]:
		_words(tr("Destroyed"), HudColors.WARN_TEXT, true)


func _level_rows(escalation: Dictionary) -> void:
	if not escalation["changed"]:
		_row(tr("Level of the war"), tr("No change"))
	else:
		_row(tr("Level of the war"), escalation["level_name"], HudColors.WARN)
	for line: Dictionary in escalation["lines"]:
		_words(line["text"], HudColors.RUSSIA if line["danger"] else HudColors.WARN_TEXT)


## Which report this is and the way to the journal.
func _footer(index: int, total: int) -> Control:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", roundi(HudSize.px(6.0)))
	var log_button := StaffMapRibbonPage.small_button(tr("Show in the journal"), tr("Key Enter"))
	log_button.pressed.connect(func() -> void: log_requested.emit())
	row.add_child(log_button)
	if total > 1:
		var gap := Control.new()
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(gap)
		StaffMapStrikeReport.add_browser(row, index, total, browse_requested.emit)
	return row


## "‹ 1 of 3 ›" added to `row`; `browse` takes -1 or 1.
static func add_browser(row: Container, index: int, total: int, browse: Callable) -> void:
	var earlier := StaffMapRibbonPage.small_button("‹")
	earlier.disabled = index <= 0
	earlier.pressed.connect(func() -> void: browse.call(-1))
	var later := StaffMapRibbonPage.small_button("›")
	later.disabled = index >= total - 1
	later.pressed.connect(func() -> void: browse.call(1))
	var place := HudLabel.plain(
		String(TranslationServer.translate("%d of %d")) % [index + 1, total], 11, HudColors.SOFT
	)
	for part: Control in [earlier, place, later]:
		row.add_child(part)


func _row(words: String, value: String, ink := HudColors.ICE) -> void:
	var row := HudRow.new(words, value)
	row.value.set_ink(ink)
	_column.add_child(row)


func _words(words: String, ink: Color, bold := false) -> void:
	_column.add_child(HudLabel.plain(words, 11, ink, bold, INNER))
