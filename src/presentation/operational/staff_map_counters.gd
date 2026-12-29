# gdlint: disable=max-public-methods
class_name StaffMapCounters
extends Control
## The formation counters of the staff map (TASK-092b) in screen space: one StaffMapCounter per
## formation (named after its id), placed at the screen projection of its hex centre on the
## relief. StaffMap calls layout() only when the camera moved, so idle frames cost nothing.
## Declutter (stacks with a count badge) follows StaffMapFormations.stack_leaders; picking is a
## 2D hit test (counter_at). Reads the OperationalState only.

## Symbols glide to a new lean instead of jumping (`ease_heads`).
var animate := false

var _state: OperationalState
var _palette: StaffMapPalette
var _viewer := 0
var _counters := {}  # StringName -> StaffMapCounter
var _order: Array[StringName] = []  # placement order
var _points := {}  # StringName -> Vector2 (screen)
var _shown: Array[StringName] = []  # visible counters, top last
var _hovered: StringName = &""
var _depth := 1.0
var _selected: StringName = &""
var _heads := {}  # HUD v4: StringName -> Vector2, the symbol from its place
var _head_goals := {}  # what the symbols glide to
var _leaders := PackedInt32Array()  # old look: stack leader of each formation
var _title_sides := {}  # StringName -> 1 right, -1 left, 0 none


func _init() -> void:
	name = "Counters"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func build(state: OperationalState, palette: StaffMapPalette, viewer_player: int) -> void:
	_state = state
	_palette = palette
	_viewer = viewer_player
	for formation in state.formations:
		_add(formation)


## Adds counters for formations that joined after build() (TASK-118): they pulse and, when a
## country of origin is known, carry its ISO tag. Returns the new ids in order.
func sync_new(origins: Dictionary) -> Array[StringName]:
	var added: Array[StringName] = []
	for formation in _state.formations:
		if _counters.has(formation.id):
			continue
		var c := _add(formation)
		var definition := CountryDefinition.find(StringName(origins.get(formation.id, &"")))
		if definition != null:
			c.country_tag = definition.iso_code
		c.start_pulse()
		added.append(formation.id)
	return added


func _add(formation: Formation) -> StaffMapCounter:
	var counter := StaffMapSymbol.new() if _palette.hud_v4 else StaffMapCounter.new()
	counter.setup(formation, _viewer, _palette)
	counter.depth = _depth
	add_child(counter)
	_counters[formation.id] = counter
	_order.append(formation.id)
	return counter


## Slab depth of every counter (0 = flat map, 1 = tilted; StaffMapCounter.depth_for_pitch).
func set_depth(value: float) -> void:
	_depth = value
	for id: StringName in _counters:
		counter(id).depth = value


## Formation ids in placement order.
func formation_ids() -> Array[StringName]:
	return _order


func counter(formation_id: StringName) -> StaffMapCounter:
	return _counters.get(formation_id) as StaffMapCounter


func counter_count() -> int:
	return _counters.size()


func viewer() -> int:
	return _viewer


func set_viewer(viewer_player: int) -> void:
	_viewer = viewer_player
	for formation in _state.formations:
		counter(formation.id).set_viewer(formation.owner_id, viewer_player)
	_apply_layout()


## Re-reads strengths (after an event; positions come with layout()).
func refresh() -> void:
	_drop_removed()
	for formation in _state.formations:
		counter(formation.id).set_strength(formation.strength(), formation.max_strength())
		counter(formation.id).has_order = formation.order != null
		counter(formation.id).posture = formation.posture


## HUD v4: the names beside the symbols in the current language; their sides are worked out again.
func refresh_texts() -> void:
	for formation in _state.formations:
		var symbol := counter(formation.id) as StaffMapSymbol
		if symbol != null:
			symbol.refresh_title(formation)
	_apply_layout()


## Shows or hides the posture badges of the own tiles (zoom level 1 and closer, TASK-158).
func set_posture_badges(shown: bool) -> void:
	for id: StringName in _counters:
		counter(id).show_posture = shown


## Moved / in-contact marks (TASK-092e) from the turn view-model.
func apply_marks(marks: StaffMapTurnMarks) -> void:
	for formation in _state.formations:
		var c := counter(formation.id)
		c.moved = marks.is_moved(formation.id)
		c.in_contact = marks.in_contact(formation.id)


## Own formation ids in placement order (Tab cycles them).
func own_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for formation in _state.formations:
		if formation.owner_id == _viewer:
			ids.append(formation.id)
	return ids


## Places the counters: `points` maps every formation id to its screen position.
func layout(points: Dictionary) -> void:
	_points = points
	_apply_layout()


func set_hovered(formation_id: StringName) -> void:
	if formation_id == _hovered:
		return
	if _counters.has(_hovered):
		counter(_hovered).hovered = false
	_hovered = formation_id
	if _counters.has(formation_id):
		counter(formation_id).hovered = true
		_restack()


func hovered() -> StringName:
	return _hovered


func set_selected(formation_id: StringName) -> void:
	if formation_id == _selected:
		return
	if _counters.has(_selected):
		counter(_selected).selected = false
	_selected = formation_id if _counters.has(formation_id) else &""
	if _selected != &"":
		counter(_selected).selected = true
	_apply_layout()


func selected() -> StringName:
	return _selected


## The topmost visible counter under a screen point, or &"".
func counter_at(screen: Vector2) -> StringName:
	for i in range(_shown.size() - 1, -1, -1):
		var c := counter(_shown[i])
		if c.hits(screen - c.position):
			return _shown[i]
	return &""


## Ids of the counters drawn now (stack members and off-screen ones excluded).
func shown_ids() -> Array[StringName]:
	return _shown


## HUD v4: only the frames with their dots, on the screen.
func frame_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for id in _shown:
		var symbol := counter(id) as StaffMapSymbol
		var frame := symbol.frame_rect()
		rects.append(Rect2(symbol.position + frame.position, frame.size))
	return rects


## Screen rects of the counters drawn now (frame plus room for the designation text).
func screen_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for id in _shown:
		if _palette.hud_v4:
			rects.append_array((counter(id) as StaffMapSymbol).covered_rects())
			continue
		var c := counter(id)
		var body := c.body_rect()
		rects.append(Rect2(c.position + body.position, body.size).grow(18.0))
	return rects


func _apply_layout() -> void:
	if _points.is_empty():
		return
	if _palette.hud_v4:
		_layout_symbols()
		return
	var points: Array[Vector2] = []
	var owners: Array[int] = []
	for formation in _state.formations:
		points.append(_points.get(formation.id, Vector2(-1e6, -1e6)))
		owners.append(formation.owner_id)
	var leaders := _leaders
	if leaders.size() != points.size():
		leaders = StaffMapFormations.stack_leaders(points, owners)
	var counts := {}
	var shown_of := {}  # leader index -> index of the member shown
	for i in leaders.size():
		counts[leaders[i]] = int(counts.get(leaders[i], 0)) + 1
		if not shown_of.has(leaders[i]) or _order[i] == _selected:
			shown_of[leaders[i]] = i
	var view_rect := Rect2(-1e5, -1e5, 2e5, 2e5)  # no culling outside the tree (tests)
	if is_inside_tree():
		view_rect = get_viewport_rect().grow(StaffMapCounter.OWN_SIZE.x * 2.0)
	_shown.clear()
	for i in leaders.size():
		var c := counter(_order[i])
		var visible_now: bool = shown_of[leaders[i]] == i and view_rect.has_point(points[i])
		c.visible = visible_now
		if not visible_now:
			continue
		c.position = points[i].round()
		c.stack_count = counts[leaders[i]]
		_shown.append(_order[i])
	_restack()


## Chooses on plans of the whole map how the counters share their room: `plans` = formation id ->
## place, `blocked` / `tags` per plan = marks of other layers / words the names keep clear of too.
## Old look: which ones form a stack (on the first plan). HUD v4: every formation keeps its own
## symbol, close ones lean aside on longer stems.
func plan(plans: Array[Dictionary], blocked: Array, tags: Array) -> void:
	var places: Array[PackedVector2Array] = []
	for points in plans:
		var row := PackedVector2Array()
		for formation in _state.formations:
			row.append(points.get(formation.id, Vector2(-1e6, -1e6)))
		places.append(row)
	if not _palette.hud_v4:
		var owners: Array[int] = []
		for formation in _state.formations:
			owners.append(formation.owner_id)
		var points: Array[Vector2] = []
		points.assign(places[0])
		_leaders = StaffMapFormations.stack_leaders(points, owners)
		return
	var factor := HudSize.factor()
	var heads := StaffMapSymbolSpread.steady_heads(places, factor, blocked)
	var widths := PackedFloat32Array()
	for formation in _state.formations:
		widths.append((counter(formation.id) as StaffMapSymbol).title_width())
	var marks: Array = []
	for k in plans.size():
		marks.append(blocked[k] + tags[k])
	var sides := StaffMapSymbolSpread.steady_title_sides(places, heads, widths, factor, marks)
	for i in heads.size():
		var id := _state.formations[i].id
		_head_goals[id] = heads[i]
		_title_sides[id] = sides[i]
		if not animate or not _heads.has(id):
			_heads[id] = heads[i]


## The room the counters take on a plan (`points` = formation id -> place), for the place names.
func room_on(points: Dictionary) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var k := HudSize.factor()
	for formation in _state.formations:
		var at: Vector2 = points[formation.id]
		if not _palette.hud_v4:
			var body := counter(formation.id).body_rect()
			rects.append(Rect2(at + body.position, body.size).grow(18.0))
			continue
		var head: Vector2 = _head_goals[formation.id]
		var cell := StaffMapSymbolSpread.CELL * k
		rects.append(Rect2(at + head - cell * 0.5, cell))
		var side: int = _title_sides[formation.id]
		if formation.owner_id == _viewer and side != 0:
			var width := (counter(formation.id) as StaffMapSymbol).title_width()
			var title := StaffMapSymbolSpread.title_rect(head, width, side, k)
			rects.append(Rect2(at + title.position, title.size).grow(2.0))
	return rects


## HUD v4: leans the symbols on towards the plan; true while one still moves.
func ease_heads(share: float) -> bool:
	var moving := false
	for id: StringName in _head_goals:
		var next := StaffMapSymbolSpread.nearer(_heads[id], _head_goals[id], share)
		moving = moving or next != _heads[id]
		_heads[id] = next
	return moving


func _layout_symbols() -> void:
	var view_rect := Rect2(-1e5, -1e5, 2e5, 2e5)  # no culling outside the tree (tests)
	if is_inside_tree():
		view_rect = get_viewport_rect().grow(HudSize.px(80.0))
	_shown.clear()
	for formation in _state.formations:
		var id := formation.id
		var symbol := counter(id) as StaffMapSymbol
		var at: Vector2 = _points.get(id, Vector2(-1e6, -1e6))
		symbol.visible = view_rect.has_point(at)
		if not symbol.visible:
			continue
		symbol.position = at.round()
		symbol.head = _heads.get(id, Vector2(0.0, -StaffMapSymbolSpread.LIFT * HudSize.factor()))
		symbol.title_side = _title_sides.get(id, 1)
		_shown.append(id)
	_restack()


## Draw and pick order of the shown counters: enemy, own, then the hovered and the selected one
## on top (so a clicked tile is never covered by its neighbours).
func _restack() -> void:
	var ordered: Array[StringName] = []
	for rank in 4:
		for id in _shown:
			if _stack_rank(id) == rank:
				ordered.append(id)
	_shown = ordered
	for id in _shown:
		move_child(counter(id), -1)


func _stack_rank(id: StringName) -> int:
	if id == _selected:
		return 3
	if id == _hovered:
		return 2
	return 1 if counter(id).is_own() else 0


## Removes the counters of formations that left the state (destroyed by a strike, TASK-097a).
func _drop_removed() -> void:
	if _counters.size() == _state.formations.size():
		return
	var alive := {}
	for formation in _state.formations:
		alive[formation.id] = true
	for id in _order.duplicate():
		if alive.has(id):
			continue
		_counters[id].queue_free()
		_counters.erase(id)
		_order.erase(id)
		_heads.erase(id)
		_head_goals.erase(id)
		_title_sides.erase(id)
		_points.erase(id)
		_shown.erase(id)
		if _hovered == id:
			_hovered = &""
		if _selected == id:
			_selected = &""
