class_name StaffMapJournalWindow
extends StaffMapScrollWindow
## The operational journal (TASK-148b, HUD v4: TASK-346k, docs/design/hud_v4/screens.html
## journal()): a glass window at the left with the filters All / Strikes / Battles / Moves /
## Politics and what happened, newest turn first. The heading of the turn stays at the top while
## its lines scroll. A line has the sign of its kind in the side's colour, the sentence and the
## place; a click emits `entry_chosen(coord)` and the line stays lit. Lines added since the window
## was last closed carry an amber bar until the mouse was on them. Reads only
## `state.journal.entries_for(viewer)`; the words come from StaffMapJournalText. Lines are built a
## page at a time and only on `show_journal` / `refresh`, so a long operation opens at once.

signal entry_chosen(coord: Vector2i)

const GLASS_WIDTH := 360.0
const INNER := GLASS_WIDTH - 24.0
const PAGE := 20
const SIGN_SIZE := 14.0
const TEXT_WIDTH := INNER - SIGN_SIZE - 22.0

## (Vector2i) -> String place namer, set by the owner; "" = the hex number.
var place_namer: Callable

var _state: OperationalState
var _viewer := 0
var _filter: StringName = &""
var _chips: Dictionary = {}  # filter id -> HudButton
var _sticky: Control
var _sticky_turn := -1
var _items: Array[Dictionary] = []  # {header: turn} or {entry: Entry, index: int}, newest first
var _built := 0
var _headers: Array[Control] = []
var _rows: Array[JournalRow] = []
var _seen: Dictionary = {}  # viewer -> entries_for(viewer).size() at the last close
var _chosen: OperationalJournal.Entry


## One line: hover light, unseen bar, click.
class JournalRow:
	extends PanelContainer

	signal picked(entry: OperationalJournal.Entry)

	var entry: OperationalJournal.Entry
	var sentence := ""
	var unseen := false
	var lit := false
	var _hover := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		mouse_entered.connect(_on_enter)
		mouse_exited.connect(_on_exit)
		gui_input.connect(_on_input)

	func set_lit(value: bool) -> void:
		lit = value
		restyle()

	func _on_enter() -> void:
		_hover = true
		unseen = false
		restyle()

	func _on_exit() -> void:
		_hover = false
		restyle()

	func _on_input(event: InputEvent) -> void:
		var button := event as InputEventMouseButton
		if button != null and button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
			picked.emit(entry)
			accept_event()

	func restyle() -> void:
		var box := StyleBoxFlat.new()
		box.bg_color = HudColors.CHOSEN if lit else Color(HudColors.BLUE, 0.12 if _hover else 0.0)
		if unseen:
			box.border_width_left = roundi(HudSize.px(3.0))
			box.border_color = HudColors.WARN
		box.set_corner_radius_all(roundi(HudSize.px(2.0)))
		box.content_margin_top = HudSize.px(3.0)
		box.content_margin_bottom = HudSize.px(3.0)
		box.content_margin_left = HudSize.px(6.0)
		box.content_margin_right = HudSize.px(2.0)
		add_theme_stylebox_override(&"panel", box)


func _init() -> void:
	super(GLASS_WIDTH)
	name = "JournalWindow"
	_head.add_child(_build_filters())
	_scroll.get_v_scroll_bar().value_changed.connect(_on_scrolled)
	# Over the scrolled lines, not one of them.
	_sticky = PanelContainer.new()
	_sticky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sticky.top_level = true
	_sticky.hide()
	add_child(_sticky)


# --- API -------------------------------------------------------------------------------------


## Opens the list for `viewer` (rebuilt from the state) at the current turn; `focus` (an entry of
## the journal) is lit and scrolled into view instead.
func show_journal(
	state: OperationalState, viewer: int, focus: OperationalJournal.Entry = null
) -> void:
	_state = state
	_viewer = viewer
	_chosen = focus
	_rebuild(true)


## Rebuilds the open list after new events (keeps the scroll position).
func refresh() -> void:
	if _state != null and visible:
		_rebuild(false)


func apply_hud_size() -> void:
	super()
	refresh()


## Hides the window; remembers what has been seen. True when it was open.
func close() -> bool:
	var was_open := visible
	if was_open:
		mark_seen()
	hide()
	return was_open


## Everything now in the journal of `viewer` (both sides when -1) counts as seen.
func mark_seen(viewer := -1) -> void:
	if _state == null:
		return
	for side in [viewer] if viewer >= 0 else [0, 1]:
		_seen[side] = _state.journal.entries_for(side).size()


func set_filter(id: StringName) -> void:
	if not StaffMapJournalText.FILTERS.has(id):
		return
	_filter = id
	if _state != null:
		_rebuild(true)
	else:
		_sync_filters()


func filter() -> StringName:
	return _filter


func chip(id: StringName) -> HudButton:
	return _chips.get(id) as HudButton


## Lines built so far (the first PAGE entries at least).
func row_count() -> int:
	return _rows.size()


## Entries the current filter lists (built or not).
func entry_count() -> int:
	return _items.filter(func(item: Dictionary) -> bool: return item.has("entry")).size()


func row(index: int) -> JournalRow:
	return _rows[index]


func row_text(index: int) -> String:
	return _rows[index].sentence


func header_count() -> int:
	return _headers.size()


func header_text(index: int) -> String:
	return String(_headers[index].get_meta(&"text", ""))


## The words shown instead of the list ("" while there are entries).
func empty_text() -> String:
	var label := _column.get_node_or_null("Empty") as Label
	return label.text if label != null else ""


func unseen_count() -> int:
	return _rows.filter(func(r: JournalRow) -> bool: return r.unseen).size()


func click_row(index: int) -> void:
	_rows[index].picked.emit(_rows[index].entry)


## Whether a line is lit whose place the map shows.
func place_chosen() -> bool:
	return visible and _chosen != null and _chosen.has_coord


# --- building --------------------------------------------------------------------------------


func _build_filters() -> Control:
	var box := HFlowContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for id in StaffMapJournalText.FILTERS:
		var button := HudButton.new("", HudButton.Kind.PLAIN, true)
		button.compact = true
		button.focus_mode = Control.FOCUS_NONE
		button.name = "Filter_" + (String(id) if id != &"" else "all")
		button.pressed.connect(set_filter.bind(id))
		box.add_child(button)
		_chips[id] = button
	_sync_filters()
	return box


func _sync_filters() -> void:
	for id: StringName in _chips:
		var button := chip(id)
		button.text = tr(StaffMapJournalText.FILTER_LABELS[id])
		button.set_pressed_no_signal(id == _filter)
	var gap := roundi(HudSize.px(4.0))
	var box := chip(&"").get_parent()
	box.add_theme_constant_override(&"h_separation", gap)
	box.add_theme_constant_override(&"v_separation", gap)


func _rebuild(reset_scroll: bool) -> void:
	var keep := _scroll.scroll_vertical
	_clear_lines()
	_headers.clear()
	_rows.clear()
	_items.clear()
	_built = 0
	_sticky.hide()
	_sticky_turn = -1
	tab_text = tr("Journal")
	_sync_filters()
	_collect_items()
	if _items.is_empty():
		_show_empty()
	else:
		_build_until(PAGE, _chosen_item())
	_measure()
	_scroll.scroll_vertical = 0 if reset_scroll else keep
	if reset_scroll and _chosen != null:
		_reveal_chosen()


func _collect_items() -> void:
	var all := _state.journal.entries_for(_viewer)
	var seen_from: int = _seen.get(_viewer, all.size())
	var groups: Array = []  # [[turn, [items]]], oldest first
	for i in all.size():
		var e := all[i]
		if not StaffMapJournalText.matches(e, _filter):
			continue
		if not StaffMapJournalText.shown(e, _viewer, _state):
			continue
		if groups.is_empty() or groups[groups.size() - 1][0] != e.turn:
			groups.append([e.turn, []])
		groups[groups.size() - 1][1].append({"entry": e, "index": i, "unseen": i >= seen_from})
	groups.reverse()
	for group in groups:
		_items.append({"header": group[0]})
		_items.append_array(group[1])


func _chosen_item() -> int:
	if _chosen == null:
		return -1
	for i in _items.size():
		if _items[i].get("entry") == _chosen:
			return i
	return -1


## Builds items until `count` are built and the item `need` (when >= 0) is among them.
func _build_until(count: int, need := -1) -> void:
	var target := maxi(count, need + 1)
	while _built < _items.size() and _built < target:
		_build_item(_items[_built])
		_built += 1
	# A page never ends on a header without its rows.
	while _built < _items.size() and _items[_built - 1].has("header"):
		_build_item(_items[_built])
		_built += 1


func _build_item(item: Dictionary) -> void:
	if item.has("header"):
		var header := _heading(int(item["header"]), not _headers.is_empty())
		_column.add_child(header)
		_headers.append(header)
		return
	var entry: OperationalJournal.Entry = item["entry"]
	var model := StaffMapJournalText.line(entry, _viewer, _state, place_namer)
	var r := JournalRow.new()
	r.entry = entry
	r.sentence = StaffMapJournalText.plain(model["parts"])
	r.unseen = item["unseen"]
	r.set_lit(entry == _chosen)
	if entry.has_coord:
		r.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		r.tooltip_text = tr("Click: show the place on the map")
	r.picked.connect(_on_row_picked)
	r.add_child(_row_content(model))
	_column.add_child(r)
	_rows.append(r)


func _row_content(model: Dictionary) -> Control:
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override(&"separation", roundi(HudSize.px(7.0)))
	var ink := HudColors.SOFT
	if model["side"] != StaffMapJournalText.NEUTRAL:
		ink = HudColors.side((model["side"] == StaffMapJournalText.OWN) == (_viewer == 0))
	var drawing := StaffMapJournalSign.new(model["category"], ink)
	drawing.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(drawing)
	var text := VBoxContainer.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.add_theme_constant_override(&"separation", 0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(text)
	text.add_child(_sentence(model["parts"]))
	if model["place"] != "":
		var place := HudLabel.plain(model["place"], 11, HudColors.SOFT, false, TEXT_WIDTH)
		place.name = "Place"
		text.add_child(place)
	return h


func _sentence(parts: Array) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.name = "Sentence"
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.custom_minimum_size = Vector2(HudSize.px(TEXT_WIDTH), 0)
	label.size = label.custom_minimum_size  # wraps at once, before the first layout
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_override(&"normal_font", HudPaint.font(false))
	label.add_theme_font_size_override(&"normal_font_size", HudSize.font_px(12))
	label.add_theme_color_override(&"default_color", HudColors.ICE)
	label.text = (
		StaffMapJournalText
		. bbcode(
			parts,
			{
				StaffMapJournalText.HIT: HudColors.WARN,
				StaffMapJournalText.ICPT: HudColors.SOFT,
				StaffMapJournalText.BAD: HudColors.WARN_TEXT,
			}
		)
	)
	return label


func _heading(turn: int, spaced: bool) -> Control:
	var box := MarginContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"margin_top", roundi(HudSize.px(8.0 if spaced else 5.0)))
	box.add_theme_constant_override(&"margin_bottom", roundi(HudSize.px(2.0)))
	var words := StaffMapJournalText.heading(turn, _state)
	box.set_meta(&"turn", turn)
	box.set_meta(&"text", words)
	box.add_child(HudLabel.plain(words, 12, HudColors.WARN))
	return box


func _show_empty() -> void:
	var words := (
		StaffMapJournalText.empty_text()
		if _filter == &""
		else StaffMapJournalText.filtered_empty_text()
	)
	var label := HudLabel.plain(words, 12, HudColors.SOFT, false, INNER)
	label.name = "Empty"
	_gap(8.0)
	_column.add_child(label)


func _reveal_chosen() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	for r in _rows:
		if is_instance_valid(r) and r.entry == _chosen:
			_reveal(r)
			return


func _on_row_picked(entry: OperationalJournal.Entry) -> void:
	if not entry.has_coord:
		return
	_chosen = entry
	for r in _rows:
		r.set_lit(r.entry == entry)
	entry_chosen.emit(entry.coord)


func _on_scrolled(value: float) -> void:
	var bar := _scroll.get_v_scroll_bar()
	if _built < _items.size() and value + bar.page > bar.max_value - HudSize.px(240.0):
		_build_until(_built + PAGE)
		_scroll.scroll_vertical = int(value)
	_update_sticky(value)


## Shows a copy of the heading of the turn at the top of the lines once the heading itself is gone.
func _update_sticky(value: float) -> void:
	var current: Control = null
	for header in _headers:
		if header.position.y <= value + 0.5:
			current = header
		else:
			break
	if current == null or absf(current.position.y - value) < 1.0:
		_sticky.hide()
		_sticky_turn = -1
		return
	var turn: int = current.get_meta(&"turn")
	if _sticky_turn != turn:
		for child in _sticky.get_children():
			_sticky.remove_child(child)
			child.queue_free()
		_sticky.add_child(_heading(turn, false))
		_sticky_turn = turn
		var box := StyleBoxFlat.new()
		box.bg_color = Color(HudColors.PANEL, 1.0)
		_sticky.add_theme_stylebox_override(&"panel", box)
	_sticky.show()
	_sticky.size = Vector2(_column.size.x, 0.0)
	_sticky.global_position = _scroll.global_position
