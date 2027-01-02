class_name PlatoonSymbols
extends Control
## One symbol per platoon over the battlefield (TASK-361), own and enemy, at every zoom: the unit's
## symbol (UnitLabel) over the middle of its vehicles, with their strength together. The vehicles
## have only their marks on the ground then (UnitView.in_platoon). Single units keep their own
## symbol. Also writes the numbers of the vehicles picked on the map under them. Follows the views,
## not the state: these show what was played so far. Ignores the mouse; the owner asks `hit`.

const NUMBER_SIZE := 11
const NUMBER_BELOW := 15.0  # px under the vehicle's place
## The symbol stands above the models of vehicles this close to its foot (px).
const CLEAR_PX := 40.0
## A symbol whose foot is this far (px) off the screen cannot reach it with its name or stem.
const OFF_SCREEN_PX := 320.0

var _symbols := {}  # key -> Symbol
var _numbers: Array[Dictionary] = []  # {"id", "text"}
var _written: Array[Dictionary] = []  # {"at", "text"} as drawn


class Symbol:
	extends RefCounted
	var label := UnitLabel.new()
	var members: Array[UnitView] = []  # those with a place on the map now
	var key := ""
	var hp := -1
	var hp_max := 0
	var state := Vector2i(-1, -1)  # selected, hovered
	var done := false
	var foot := Vector3.ZERO
	var model_top := INF

	## Middle of the vehicles; the top of the models that stand where the symbol would. False when
	## it is off the screen.
	func find_place(camera: Camera3D) -> bool:
		foot = Vector3.ZERO
		for view in members:
			foot += view.ground_point() / members.size()
		model_top = INF
		if camera.is_position_behind(foot):
			return false
		var middle := camera.unproject_position(foot)
		var screen := camera.get_viewport().get_visible_rect().grow(HudSize.px(OFF_SCREEN_PX))
		if not screen.has_point(middle):
			return false
		for view in members:
			var at := view.ground_point()
			if camera.is_position_behind(at):
				continue
			if absf(camera.unproject_position(at).x - middle.x) < HudSize.px(CLEAR_PX):
				model_top = minf(model_top, view.model_top(camera))
		return true


func _init() -> void:
	name = "PlatoonSymbols"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	set_anchors_preset(Control.PRESET_FULL_RECT)


## Takes the platoons of `groups` from the unit views (unit id -> UnitView) and places their symbols
## for `camera`; `words` = (Group) -> String names a new one. `on` off: every vehicle has its own
## symbol again (deployment).
func follow(
	camera: Camera3D, groups: BattleGroups, views: Dictionary, words: Callable, on := true
) -> void:
	for group in groups.all():
		if group.platoon == "":
			continue
		var members: Array[UnitView] = []
		for id in group.ids:
			var view: UnitView = views.get(id)
			if view == null:
				continue
			if on and not view.in_platoon:
				view.in_platoon = true
			if on and view.has_marker():
				members.append(view)
		_follow_group(camera, group, members, words)
	_place_numbers(camera, views)


func _follow_group(
	camera: Camera3D, group: BattleGroups.Group, members: Array[UnitView], words: Callable
) -> void:
	var symbol: Symbol = _symbols.get(group.key)
	if members.is_empty() or camera == null:
		if symbol != null:
			symbol.members = members
			symbol.label.visible = false
		return
	if symbol == null:
		symbol = Symbol.new()
		symbol.key = group.key
		_symbols[group.key] = symbol
		add_child(symbol.label)
		var first := members[0]
		symbol.hp_max = group.full_hp
		symbol.label.setup(
			words.call(group), first.nato, first.own, 0, symbol.hp_max, group.unit_class
		)
	symbol.members = members
	var hp := 0
	var done := true
	for view in members:
		hp += view.shown_hp()
		done = done and view.is_done()
	if hp != symbol.hp:
		symbol.hp = hp
		symbol.label.set_hp(hp, symbol.hp_max)
	if done != symbol.done:
		symbol.done = done
		symbol.label.set_done(done)
	if symbol.find_place(camera):
		symbol.label.place(camera, symbol.foot, symbol.model_top)
	else:
		symbol.label.visible = false


## The platoons chosen as a whole and the one pointed at (keys, "" = none).
func mark(selected: Array[String], hovered: String) -> void:
	for symbol: Symbol in _symbols.values():
		var state := Vector2i(int(selected.has(symbol.key)), int(symbol.key == hovered))
		if state != symbol.state:
			symbol.state = state
			symbol.label.set_state(state.x == 1, state.y == 1)


## The vehicles that carry a number: [{"id", "text"}].
func show_numbers(numbers: Array[Dictionary]) -> void:
	_numbers = numbers


## The platoon whose symbol or name is at screen point `at`, the nearest to the camera; "" = none.
func hit(at: Vector2) -> String:
	var best := ""
	var nearest := INF
	for symbol in _shown():
		var distance := _distance(symbol)
		if symbol.label.covers(at) and distance < nearest:
			nearest = distance
			best = symbol.key
	return best


## For the layout of all symbols (UnitLabel.overlap_shifts): adds the unshifted rectangles and the
## distances to the camera, and returns whom they belong to for `shift`.
func add_rects(rects: Array[Rect2], depths: Array[float]) -> Array[Symbol]:
	var shown := _shown()
	for symbol in shown:
		rects.append(symbol.label.layout_rect_at(_anchor(symbol)))
		depths.append(_distance(symbol))
	return shown


func shift(symbol: Symbol, pixels: float) -> void:
	symbol.label.shift = pixels
	symbol.label.place(_camera(), symbol.foot, symbol.model_top)


## Unit id (the first vehicle on the map) -> rectangle of the platoon's symbol with its name.
func rects() -> Dictionary:
	var result := {}
	for symbol in _shown():
		result[symbol.members[0].unit_id] = symbol.label.full_rect_at(_anchor(symbol))
	return result


func label_of(key: String) -> UnitLabel:
	var symbol: Symbol = _symbols.get(key)
	return symbol.label if symbol != null else null


func _shown() -> Array[Symbol]:
	var shown: Array[Symbol] = []
	for symbol: Symbol in _symbols.values():
		if symbol.label.visible and not symbol.members.is_empty():
			shown.append(symbol)
	return shown


func _anchor(symbol: Symbol) -> Vector2:
	return UnitLabel.anchor(_camera().unproject_position(symbol.foot), symbol.model_top)


func _distance(symbol: Symbol) -> float:
	return _camera().global_position.distance_to(symbol.foot)


func _camera() -> Camera3D:
	return get_viewport().get_camera_3d()


func _place_numbers(camera: Camera3D, views: Dictionary) -> void:
	var written: Array[Dictionary] = []
	for number in _numbers:
		var view: UnitView = views.get(number["id"])
		if view == null or camera == null or camera.is_position_behind(view.ground_point()):
			continue
		var at := camera.unproject_position(view.ground_point()).round()
		written.append({"at": at, "text": number["text"]})
	if written != _written:
		_written = written
		queue_redraw()


func _draw() -> void:
	for number in _written:
		var middle: float = number["at"].y + HudSize.px(NUMBER_BELOW)
		var at := Vector2(number["at"].x, HudPaint.centred_baseline(middle, NUMBER_SIZE, true))
		HudPaint.text(
			self, at, number["text"], NUMBER_SIZE, Color.WHITE, true, HudPaint.Align.CENTER
		)
