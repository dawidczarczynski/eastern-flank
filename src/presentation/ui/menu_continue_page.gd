class_name MenuContinuePage
extends MenuPage
## Main menu, Continue (docs/design/hud_v4/screens.html): the latest saved campaign on the map, with
## date, turn, side and the player's forces, and the button that opens it.

signal continue_requested

## Translation keys of a date, January first.
const DAY_OF_MONTH: Array[String] = [
	"%d January",
	"%d February",
	"%d March",
	"%d April",
	"%d May",
	"%d June",
	"%d July",
	"%d August",
	"%d September",
	"%d October",
	"%d November",
	"%d December",
]
const WIDTH := 300.0
const CLASS_GLYPHS := {
	"mechanised": &"mech_infantry", "armoured": &"tank", "artillery": &"sp_artillery"
}

var overlay: MenuMapOverlay
var button := HudButton.new("", HudButton.Kind.MAIN)
## Text key of a load that failed; "" when nothing did.
var problem := ""
var _summary: CampaignSummary
var _name: HudLabel
var _state: HudLabel
var _saved: HudLabel
var _problem: HudLabel
var _count: HudLabel


func _init(backdrop: MenuBackdrop) -> void:
	super()
	on_map = true
	overlay = MenuMapOverlay.new(backdrop)
	overlay.show_names = true
	add_child(overlay)
	move_child(overlay, 0)
	_name = _title()
	_state = HudLabel.new("", 12, TEXT_INK, false, WIDTH)
	column.add_child(_state)
	_saved = HudLabel.new("", 12, TEXT_INK)
	column.add_child(_saved)
	_problem = HudLabel.new("", 12, HudColors.WARN_TEXT, false, WIDTH)
	column.add_child(_problem)
	button.large = true
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.pressed.connect(continue_requested.emit)
	column.add_child(HudButton.gap_above())
	column.add_child(button)
	_add_ribbon()
	_count = HudLabel.new("", 11, HudColors.SOFT)
	ribbon.add_to_end(_count)


func first_focus() -> Control:
	return button


## Shows the save described by `summary` (null: it cannot be read; opening it says why).
func show_save(summary: CampaignSummary) -> void:
	_summary = summary
	var symbols: Array[HudUnitSymbol] = []
	var places := PackedVector2Array()
	var units := {}
	if summary != null:
		units = summary.units
		for formation in summary.formations:
			symbols.append(_symbol(formation))
			places.append(MenuMapData.world(Vector2i(formation["q"], formation["r"])))
	overlay.show_symbols(symbols, places)
	show_units(ribbon, units, summary == null or summary.side == 0)
	refresh_texts()


func refresh_texts() -> void:
	button.text = tr("MENU_CONTINUE")
	_problem.text = tr(problem) if problem != "" else ""
	_problem.visible = problem != ""
	_name.text = ""
	_state.text = ""
	_saved.text = ""
	_count.text = ""
	overlay.queue_redraw()
	if _summary == null:
		return
	var definition := OperationDefinition.find(_summary.operation_id)
	if definition == null:
		return
	_name.text = tr(definition.display_name)
	var hour := "06:00" if OperationalClock.is_day(_summary.turn) else "18:00"
	var lines: Array[String] = [
		(
			tr("%s, %s. Turn %d of %d.")
			% [
				day_text(OperationalClock.date(_summary.turn, definition.start_date)),
				hour,
				_summary.turn,
				definition.round_limit
			]
		)
	]
	var second := tr("You lead %s.") % tr(definition.sides[_summary.side].display_name)
	if _summary.complete:
		second += " " + tr("MENU_ROAD_OPEN" if _summary.road_open else "MENU_ROAD_CUT")
		_count.text = (
			"%s\n%s"
			% [
				tr("Battalions: %d") % _summary.own_formations(),
				tr("Companies: %d") % _summary.own_units()
			]
		)
	lines.append(second)
	_state.text = "\n".join(lines)
	_saved.text = saved_text(_summary.saved_at)


## "15 June" from an ISO date.
static func day_text(iso_date: String) -> String:
	var parts := iso_date.split("-")
	if parts.size() != 3:
		return iso_date
	return TranslationServer.translate(DAY_OF_MONTH[int(parts[1]) - 1]) % int(parts[2])


## "Saved today, 14:32" or "Saved 28 December, 14:32", in the computer's own time.
static func saved_text(unix_time: int) -> String:
	var local := unix_time + int(Time.get_time_zone_from_system()["bias"]) * 60
	var day := Time.get_date_string_from_unix_time(local)
	var clock := Time.get_time_string_from_unix_time(local).left(5)
	if day == Time.get_date_string_from_system():
		return TranslationServer.translate("Saved today, %s") % clock
	return TranslationServer.translate("Saved %s, %s") % [day_text(day), clock]


func _symbol(formation: Dictionary) -> HudUnitSymbol:
	var glyph: StringName = CLASS_GLYPHS.get(formation["class"], &"")
	var symbol := HudUnitSymbol.new(
		formation["player"] == 0, formation["player"] == _summary.side, glyph
	)
	symbol.set_strength(formation["strength"], StaffMapFormations.SEGMENTS)
	symbol.set_title(formation["name"])
	return symbol
