class_name StaffMapLevelsWindow
extends StaffMapWindow
## The levels of the war in the HUD v4 look (docs/design/hud_v4/map_windows.html): one line per
## level with its box of the time line, the current one amber. Opened by a click on the level at
## the time line. Pointing at a line says what may be struck there. Only reads the state.

const GLASS_WIDTH := 300.0
const BOX := Vector2(12, 6)
const PAST_ALPHA := 0.6

var _column := VBoxContainer.new()


class LevelBox:
	extends Control
	var filled := false

	func _init(is_filled: bool) -> void:
		filled = is_filled
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		HudSize.track(self)

	func apply_hud_size() -> void:
		custom_minimum_size = BOX * HudSize.factor()
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), HudColors.WARN, filled, -1.0 if filled else 1.0)


func _init() -> void:
	super()
	name = "LevelsWindow"
	tab_text = tr("Levels of the war")
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override(&"separation", 0)
	add_child(_column)
	use_glass(GLASS_WIDTH)


## Fills the lines from the ladder of `state`.
func show_state(state: OperationalState) -> void:
	for row in _column.get_children():
		_column.remove_child(row)
		row.queue_free()
	for level in state.ladder.levels.size():
		var now := level == state.escalation_level
		var row := HudRow.new(StaffMapEscalation.level_name(state, level), tr("Now") if now else "")
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.tooltip_text = (tr("May be struck: %s") % StaffMapEscalation.roe_text(state, level))
		if now:
			row.caption.bold = true
			row.caption.apply_hud_size()
			row.caption.set_ink(HudColors.WARN)
		elif level < state.escalation_level:
			row.caption.set_ink(Color(HudColors.SOFT, PAST_ALPHA))
		var box := LevelBox.new(level <= state.escalation_level)
		row.add_child(box)
		row.move_child(box, 0)
		_column.add_child(row)


func row_count() -> int:
	return _column.get_child_count()


## The line that says "Now" (-1 = none).
func current_row() -> int:
	for i in _column.get_child_count():
		if (_column.get_child(i) as HudRow).value.text != "":
			return i
	return -1
