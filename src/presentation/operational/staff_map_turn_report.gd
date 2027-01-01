class_name StaffMapTurnReport
extends HudPanel
## Turn report of the staff map (TASK-092e): one row per
## ordered formation of the viewed side after its move – arrived / halted on contact / order
## dropped (with the reason in words) / still on the way – and the hex. Clicking a row emits
## `entry_chosen` (the staff map centres on the formation and selects it). Closable (close button or
## key R, reopened with R).

signal entry_chosen(formation_id: StringName, coord: Vector2i)
signal closed

const WIDTH := 360.0
const NAME_WIDTH := 96.0

## (Vector2i) -> String: a place-based name of a hex ("Suwałki, 5 km east"), set by the owner;
## "" = no place is named.
var place_namer: Callable

var _column: VBoxContainer
var _rows: Array[HudReportRow] = []
var _close_button: StaffMapCloseButton


func _init() -> void:
	super()
	name = "TurnReport"
	mouse_filter = Control.MOUSE_FILTER_STOP
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_column = VBoxContainer.new()
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override(&"separation", 0)
	add_child(_column)
	_close_button = StaffMapCloseButton.attach(self)
	_close_button.pressed.connect(close)
	lay_out(WIDTH)
	hide()


## Words for an entry kind (`reason` refines an interruption).
static func kind_text(kind: StringName, reason: StringName) -> String:
	if kind == StaffMapTurnMarks.INTERRUPTED:
		return TranslationServer.translate("REPORT_INTERRUPTED_" + String(reason).to_upper())
	return TranslationServer.translate("REPORT_" + String(kind).to_upper())


## The words of a report entry; a contact the border rule forbids names the country (TASK-116).
static func entry_text(entry: Dictionary, state: OperationalState) -> String:
	if entry["kind"] == StaffMapTurnMarks.HALTED and entry["reason"] == &"forbidden":
		return StaffMapBorders.forbidden_text(state, entry["country"])
	return kind_text(entry["kind"], entry["reason"])


## Fills the rows from `entries` (StaffMapTurnMarks.report_of); formation names come from `state`.
## Does not change the visibility.
func show_report(
	state: OperationalState, entries: Array[Dictionary], decision_lines: Array[String] = []
) -> void:
	for row in _rows:
		row.queue_free()
	_rows.clear()
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	tab_text = tr("Report")
	for entry in entries:
		var formation := state.get_formation(entry["id"])
		if formation == null:
			continue
		var named := StaffMapPlaceName.named(place_namer, entry["at"])
		var words := entry_text(entry, state)
		if named != "":
			words += ", " + named
		var row := HudReportRow.new(
			StaffMapForcesModel.short_name(formation), words, _is_trouble(entry["kind"])
		)
		row.name = String(entry["id"])
		row.pressed.connect(entry_chosen.emit.bind(entry["id"], entry["at"]))
		_column.add_child(row)
		_rows.append(row)
	var width := WIDTH - 24.0
	if not decision_lines.is_empty():
		var heading := HudLabel.plain(tr("DECISIONS"), 12, HudColors.ICE, true)
		heading.name = "DecisionsHeading"
		_column.add_child(heading)
	for line in decision_lines:
		var log_label := HudLabel.plain(line, 12, HudColors.SOFT, false, width)
		log_label.name = "DecisionLog"
		_column.add_child(log_label)
	if entries.is_empty() and decision_lines.is_empty():
		var empty := HudLabel.plain(tr("REPORT_EMPTY"), 12, HudColors.SOFT)
		empty.name = "Empty"
		_column.add_child(empty)
	reset_size()


static func _is_trouble(kind: StringName) -> bool:
	return kind in [StaffMapTurnMarks.HALTED, StaffMapTurnMarks.INTERRUPTED]


func entry_count() -> int:
	return _rows.size()


## Text of row `index`.
func row_text(index: int) -> String:
	return _rows[index].full_text()


func click_row(index: int) -> void:
	_rows[index].pressed.emit()


func close() -> void:
	if visible:
		hide()
		closed.emit()


## A clickable line of the report; the words wrap and make it higher.
class HudReportRow:
	extends HudRowButton

	func _init(who: String, what: String, trouble: bool) -> void:
		super(who)
		state.text = what
		state.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		state.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		state.set_ink(HudColors.WARN_TEXT if trouble else HudColors.ICE)
		apply_hud_size()

	func apply_hud_size() -> void:
		super()
		var width := HudSize.px(WIDTH - 24.0 - NAME_WIDTH)
		words.custom_minimum_size.x = HudSize.px(NAME_WIDTH - 2.0 * HudRowButton.GAP)
		var lines := HudPaint.font(true).get_multiline_string_size(
			state.text, HORIZONTAL_ALIGNMENT_LEFT, width, HudSize.font_px(state.font_size)
		)
		custom_minimum_size.y = maxf(custom_minimum_size.y, lines.y + HudSize.px(6.0))

	func full_text() -> String:
		return "%s  %s" % [words.text, state.text]
