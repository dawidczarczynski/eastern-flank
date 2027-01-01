# gdlint: disable=max-public-methods,max-returns
class_name BattleOrdersController
extends Node
## Input and HUD of the orders of the selected unit (TASK-346e, docs/design/hud_v4/README.md
## "Battle, move" and "Battle, fire"), kept out of BattleController:
## - the arc of five orders beside the unit (BattleOrderArc, keys 1-5); Move is in use until another
##   order is chosen, Dig in and Ambush are given at once;
## - the move to the cursor: track, metres, ground and the parts known enemies see;
## - Fire, Blind fire, Smoke screen and Fire support wait for a target: a click aims and shows the
##   forecast (BattleFireCard), the button, Enter or a second click on the same target gives the
##   order. A single click never fires: the first one on the enemy that Fire took up by itself only
##   takes it over. Scoot is a move and needs one click.
## Esc, Back and the right button go one step back.
## Several units (a platoon or vehicles of it, TASK-361) only move and fire: the cursor shows where
## each would stand (planned on a worker thread) or who would fire, and one click gives the order.
## What can be done and all numbers come from
## BattleOrdersModel, BattleFireModel and MovePreviewModel; every command goes through
## GameSimulation.execute(). Nothing is computed while nothing changes: `follow` only looks at the
## camera, and the rays of a track run on a worker thread.

## The order in use or the state changed: everything on the map has to follow.
signal changed
## Only the target changed, the order is the same.
signal aim_changed
## Only the order the cursor points at in the arc changed.
signal pointed
## The places of a group were planned for the point under the cursor.
signal group_planned
## The right button on the arc: the same as on the map under it.
signal right_clicked
## An order the simulation accepted (the battle plays its cue).
signal order_issued(order: StringName)
## A click or key that could not be used: the reason (translation key) for a toast.
signal rejected(reason: String)

## A second click this close to the aimed point (design px) or this near (metres) is on the same.
const SAME_PX := 12.0
const SAME_M := 10.0


## What the controller asks the battle scene.
class Stage:
	extends RefCounted
	## (Vector2 metres) -> Vector3 on the ground.
	var ground: Callable
	## (Vector3) -> Vector2 on the screen, or null behind the camera.
	var project: Callable
	## () -> Transform3D of the camera.
	var view: Callable
	## () -> Dictionary unit id -> Rect2 of its tag on the screen.
	var tags: Callable
	## () -> Rect2, the part of the screen the HUD leaves free.
	var clear_area: Callable
	## () -> Array[Rect2] of the HUD inside that part.
	var panels: Callable
	## () -> bool: the player may give orders now.
	var input_allowed: Callable
	## The map the rays of a track are traced on, used by no other thread; null = the state's own.
	var sight_map: TacticalMap


var _sim: GameSimulation
var _knowledge: BattleKnowledge
var _stage: Stage
var _names: BattleNames
var _names_for := 0  # the player they are for
var _arc := BattleOrderArc.new()
var _card := BattleFireCard.new()
var _marks: BattleOrderMarks
var _unit_id := -1  # the only unit that takes the orders, -1 = none or several
var _ids: Array[int] = []  # all that take them
var _order := &""  # the order in use, &"" without a unit
var _aim := {}  # {"unit": id} or {"point": metres}, {} = nothing aimed at
var _aim_clicked := false  # a click aimed there, so the next one on the same target gives the order
var _told_order := &""  # the order `changed` was last emitted for
var _card_model := {}
var _hover_point: Variant = null
var _hover_unit := -1
var _can_hit := false  # the enemy under the cursor can be aimed at
var _preview := {}  # MovePreviewModel.build of the point under the cursor
var _plans := GroupPlanJob.new()
var _group_move := {}  # GroupOrderModel.move of the point under the cursor
var _group_fire := {}  # GroupOrderModel.fire at the enemy under the cursor
var _exposure: TrackExposure
var _job := -1
var _job_exposure: TrackExposure
var _shown := false
var _dirty := true
var _camera := Transform3D()
var _screen := Vector2.ZERO


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_end_job()


## `hud_root` receives the arc, the card and the marks (these under the other panels).
func setup(
	sim: GameSimulation, knowledge: BattleKnowledge, hud_root: Control, stage: Stage
) -> void:
	name = "BattleOrders"
	_sim = sim
	_knowledge = knowledge
	_stage = stage
	_names = BattleNames.new(sim.state, knowledge.viewer)
	_names_for = knowledge.viewer
	_marks = BattleOrderMarks.new(stage.project)
	hud_root.add_child(_marks)
	hud_root.move_child(_marks, 0)
	_arc.name = "OrderArc"
	_arc.hide()
	_arc.slot_pressed.connect(activate)
	_arc.slot_hovered.connect(func(_slot: int) -> void: pointed.emit())
	_arc.dismissed.connect(func() -> void: right_clicked.emit())
	hud_root.add_child(_arc)
	_card.confirmed.connect(confirm)
	_card.back_pressed.connect(back)
	hud_root.add_child(_card)


# --- what is going on -----------------------------------------------------------------------------


func unit_id() -> int:
	return _unit_id


## All units that take the orders.
func unit_ids() -> Array[int]:
	return _ids


## Several units take the orders: only Move and Fire, each with one click.
func is_group() -> bool:
	return _ids.size() > 1


## Where the units of a group would stand (GroupOrderModel.move), {} = not planned.
func group_move() -> Dictionary:
	return _group_move


## Who of a group would fire (GroupOrderModel.fire), {} = no enemy is pointed at.
func group_fire() -> Dictionary:
	return _group_fire


## The order in use: MOVE for a selected unit, &"" without one.
func order() -> StringName:
	return _order


## Whether an order waits for its target (Esc and the right button leave it first).
func is_waiting() -> bool:
	return BattleOrdersModel.WAITING.has(_order)


## Id of the unit aimed at, -1 = none.
func aimed_unit() -> int:
	return _aim.get("unit", -1)


## Metre point aimed at or null.
func aimed_point() -> Variant:
	if _aim.has("unit"):
		return _sim.state.get_unit(_aim["unit"]).position
	return _aim.get("point")


## The order the cursor points at in the arc, &"" = none.
func pointed_order() -> StringName:
	var slot := _arc.hovered
	if not _arc.visible or slot < 0 or slot >= _arc.slots.size():
		return &""
	return _arc.slots[slot]["action"]


## The planned move under the cursor, {} = none.
func preview() -> Dictionary:
	return _preview


## Under everything else of `hud_root` (the unit tags were added after the marks).
func lower_marks() -> void:
	_marks.get_parent().move_child(_marks, 0)


func arc() -> BattleOrderArc:
	return _arc


func card() -> BattleFireCard:
	return _card


func marks() -> BattleOrderMarks:
	return _marks


## The card's model, {} = no card.
func card_model() -> Dictionary:
	return _card_model


## Whether the waiting order may be given at metre point `point` / to `target`.
func accepts(point: Vector2, target: Unit = null) -> bool:
	if BattleOrdersModel.AT_UNITS.has(_order) and target == null:
		return false
	return is_waiting() and _command(point, target).validate(_sim.state) == ""


## Screen boxes the arc, the card and the words take.
func covered() -> Array[Rect2]:
	var boxes := _marks.boxes()
	if _arc.visible:
		boxes.append_array(_arc.covered_rects())
	if _card.visible:
		boxes.append(Rect2(_card.position, _card.size))
	return boxes


# --- choosing -------------------------------------------------------------------------------------


## The selected unit changed (-1 = none): its move is planned unless an order is chosen.
func select(id: int) -> void:
	select_units([id])


## The units `ids` of the player take the orders together; one alone has all its orders.
func select_units(ids: Array[int]) -> void:
	_ids = ids.filter(_is_own)
	_unit_id = _ids[0] if _ids.size() == 1 else -1
	_order = BattleOrdersModel.MOVE if not _ids.is_empty() else &""
	_aim = {}
	_arc.hovered = -1
	refresh()


## The state changed or the player may act (again): everything is read anew.
func refresh() -> void:
	_plans.forget()
	_shown = _is_open()
	if _names_for != _knowledge.viewer:  # the arena's human plays both sides
		_names_for = _knowledge.viewer
		_names = BattleNames.new(_sim.state, _names_for)
		_aim = {}
		if is_waiting():
			_order = BattleOrdersModel.MOVE
	_ids = _ids.filter(_is_own)
	_unit_id = _ids[0] if _ids.size() == 1 else -1
	if _ids.is_empty():
		_order = _order if _order == BattleOrdersModel.SUPPORT else &""
	if not _shown:
		_aim = {}
		if is_waiting():
			_order = BattleOrdersModel.MOVE if not _ids.is_empty() else &""
	var target := _sim.state.get_unit(aimed_unit())
	if _aim.has("unit") and (target == null or not target.is_alive()):
		_aim = {}
	var unit := _unit()
	var none: Array[Dictionary] = []
	if unit == null:
		_arc.slots = none
	elif _shown:  # hidden: read when it opens
		_arc.slots = BattleOrdersModel.slots(_sim.state, _knowledge, unit)
	_arc.active = _order
	_find_hit()
	_plan_move()
	_refresh_view()
	_told_order = _order
	changed.emit()


## Takes up `action` for the selected unit (or Fire support, which needs none).
func choose(action: StringName) -> void:
	_order = action
	_aim = {}
	_aim_clicked = false
	if action == BattleOrdersModel.FIRE:  # the nearest one it can hit; another click aims elsewhere
		var ids := BattleOrdersModel.targets(_sim.state, _knowledge, _unit_id, action)
		if not ids.is_empty():
			_aim = {"unit": ids[0]}
	_use()


## Esc, Back, right button: from a target back to the move. True when there was something to
## leave.
func back() -> bool:
	if not is_waiting():
		return false
	_order = BattleOrdersModel.MOVE if not _ids.is_empty() else &""
	_aim = {}
	_use()
	return true


## Triggers `slot` of the arc: an order that is not possible only says why.
func activate(slot: int) -> void:
	if not _shown or slot < 0 or slot >= _arc.slots.size() or _arc.slots[slot]["empty"]:
		return
	var action: StringName = _arc.slots[slot]["action"]
	if not _arc.slots[slot]["enabled"]:
		_arc.hovered = slot
		rejected.emit(_arc.slots[slot]["reason"])
		pointed.emit()
	elif action == BattleOrdersModel.MOVE or BattleOrdersModel.WAITING.has(action):
		choose(action)
	else:
		_send(BattleOrdersModel.command(action, _unit_id), action)


## Aims the order in use at `target`, or at metre point `point` when it is no order at units. An
## enemy that cannot be hit can still be aimed at: the card says why.
func aim(point: Variant, target: Unit) -> void:
	if BattleOrdersModel.AT_UNITS.has(_order):
		if target != null and target.owner_id != _knowledge.viewer and _knowledge.knows(target):
			_aim = {"unit": target.id}
			_aim_clicked = true
			_use()
		elif _order != BattleOrdersModel.FIRE:
			var reason := "no_unit_at_target" if target == null else "not_an_enemy"
			rejected.emit(BattleOrdersModel.reason_text(reason, _order))
		return
	var at: Variant = target.position if target != null else point
	if at == null:
		return
	var problem := _command(at, null).validate(_sim.state)
	if problem != "":
		rejected.emit(BattleOrdersModel.reason_text(problem, _order))
		return
	_aim = {"point": TacticalSpace.snap(at)}
	_aim_clicked = true
	_use()


## Gives the order at what is aimed at. True when the simulation took it.
func confirm() -> bool:
	if not is_waiting() or _aim.is_empty():
		return false
	var command := _command(aimed_point(), _sim.state.get_unit(aimed_unit()))
	var problem := command.validate(_sim.state)
	if problem != "":
		rejected.emit(BattleOrdersModel.reason_text(problem, _order))
		return false
	var action := _order
	back()
	return _send(command, action)


# --- input ----------------------------------------------------------------------------------------


## A click that never became a camera drag at metre point `point` (null off the map) on unit
## `clicked` (null: bare ground). False when it is the caller's: selecting and deselecting.
func handle_click(button: MouseButton, point: Variant, clicked: Unit) -> bool:
	if button == MOUSE_BUTTON_RIGHT:
		return back()
	if button != MOUSE_BUTTON_LEFT or _order == &"":
		return false
	var own := clicked != null and clicked.owner_id == _knowledge.viewer
	if _order == BattleOrdersModel.MOVE and is_group():
		return not own and _order_group(point, clicked)
	if _order == BattleOrdersModel.MOVE:
		if clicked != null and not own and _knowledge.knows(clicked):
			_order = BattleOrdersModel.FIRE
			aim(point, clicked)
			return true
		if clicked == null and point != null:
			_send(MoveUnitCommand.new(_unit_id, point), _order)
			return true
		return false
	if _order == BattleOrdersModel.FIRE and own:
		return false
	if _order == OrderRules.SCOOT:
		if own or point == null:
			return true
		var command := _command(point, null)
		var problem := command.validate(_sim.state)
		if problem != "":
			rejected.emit(BattleOrdersModel.reason_text(problem, _order))
		else:
			back()
			_send(command, OrderRules.SCOOT)
		return true
	if _aim_clicked and _is_same(point, clicked):
		confirm()
	else:
		aim(point, clicked)
	return true


## Sends the group to `point` or lets all that can fire at the enemy `target`.
func _order_group(point: Variant, target: Unit) -> bool:
	if target != null and _knowledge.knows(target):
		var fire := GroupOrderModel.fire(_sim.state, _ids, target)
		if fire["ok"]:
			_send(AttackGroupCommand.new(_ids, target.id), BattleOrdersModel.FIRE)
		else:
			rejected.emit(fire["title"])
		return true
	if target == null and point != null:
		_send(MoveGroupCommand.new(_ids, point), BattleOrdersModel.MOVE)
		return true
	return false


## Esc goes back, Enter gives the aimed order (and never ends the turn while one waits), 1-5 choose.
## True when the key was used.
func handle_key(keycode: Key) -> bool:
	if is_waiting():
		if keycode == KEY_ESCAPE:
			return back()
		if keycode == KEY_ENTER or keycode == KEY_KP_ENTER:
			confirm()
			return true
	var slot := slot_for_key(keycode)
	if slot < 0 or not _shown or _unit_id < 0:  # a group has no arc: Move and Fire need no key
		return false
	activate(slot)
	return true


## The slot of a number key (1-5, also on the keypad), else -1.
static func slot_for_key(keycode: Key) -> int:
	var slot: int = keycode - KEY_1
	if keycode >= KEY_KP_0:
		slot = keycode - KEY_KP_1
	return slot if slot >= 0 and slot < BattleOrdersModel.SLOT_COUNT else -1


## The cursor is over metre point `point` (null off the map) and unit `unit` (null: none).
func hover(point: Variant, unit: Unit) -> void:
	var id := unit.id if unit != null else -1
	var other := id != _hover_unit
	_hover_point = point
	_hover_unit = id
	if other:
		_find_hit()
	var follows := _order == BattleOrdersModel.MOVE or _order == OrderRules.SCOOT
	if _order == OrderRules.SMOKE:
		follows = _aim.is_empty()
	elif _order == OrderRules.BLIND_FIRE:
		follows = other
	if _shown and follows:
		_plan_move()
		_refresh_view()


# --- the view -------------------------------------------------------------------------------------


## Once per frame, before it is drawn: hides everything while the player may not act, takes over a
## finished ray job, and finds the places on the screen anew when the camera moved. True when the
## places changed.
func follow() -> bool:
	if _is_open() != _shown:
		refresh()
	_take_plan(_plans.take())
	_step_job()
	_refresh_cursor()
	if not _shown:
		return false
	var camera: Transform3D = _stage.view.call()
	var clear: Rect2 = _stage.clear_area.call()
	if not _dirty and camera == _camera and clear.size == _screen:
		return false
	_dirty = false
	_camera = camera
	_screen = clear.size
	_lay_out(clear)
	return true


## Traces what is left of the track at once (tests, screenshots).
func finish_track() -> void:
	_take_plan(_plans.finish())
	_end_job()
	if _exposure != null and not _exposure.is_done():
		_exposure.stop = false
		_exposure.advance()
		_take_exposure()


## The crosshair while a click would aim at the enemy under the cursor and it can be hit; not over a
## button (the unit under the cursor stays the last one there).
func _refresh_cursor() -> void:
	var over := _shown and _can_hit and get_viewport().gui_get_hovered_control() == null
	CrosshairCursor.set_active(over)


func _exit_tree() -> void:
	CrosshairCursor.set_active(false)


func _is_open() -> bool:
	var possible := _ids.any(_is_own) or _order == BattleOrdersModel.SUPPORT
	return possible and _stage.input_allowed.call()


## The selected unit while it lives and belongs to the player on turn here, else null.
func _unit() -> Unit:
	return _sim.state.get_unit(_unit_id) if _is_own(_unit_id) else null


func _is_own(id: int) -> bool:
	var unit := _sim.state.get_unit(id)
	return unit != null and unit.owner_id == _knowledge.viewer and unit.is_alive()


func _command(at: Vector2, target: Unit) -> Command:
	return BattleOrdersModel.command(_order, _unit_id, at, target, _knowledge.viewer)


func _send(command: Command, action: StringName) -> bool:
	_plans.forget()
	if not _sim.execute(command):  # the battle says why (command_rejected)
		return false
	order_issued.emit(action)
	return true


func _is_same(point: Variant, clicked: Unit) -> bool:
	if _aim.has("unit"):
		return clicked != null and clicked.id == _aim["unit"]
	if not _aim.has("point") or point == null:
		return false
	var at: Vector2 = clicked.position if clicked != null else point
	if at.distance_to(_aim["point"]) <= SAME_M:
		return true
	var here: Variant = _stage.project.call(_stage.ground.call(at))
	var there: Variant = _stage.project.call(_stage.ground.call(_aim["point"]))
	if here == null or there == null:
		return false
	return (here as Vector2).distance_to(there) <= HudSize.px(SAME_PX)


func _use() -> void:
	_plans.forget()
	_arc.hovered = -1
	_arc.active = _order
	_find_hit()
	_plan_move()
	_refresh_view()
	if _order == _told_order:
		aim_changed.emit()
		return
	_told_order = _order
	changed.emit()


## Whether a click on the unit under the cursor would aim at an enemy that can be hit.
func _find_hit() -> void:
	var action := BattleOrdersModel.FIRE if _order == BattleOrdersModel.MOVE else _order
	var unit := _sim.state.get_unit(_hover_unit)
	_group_fire = {}
	if is_group() and action == BattleOrdersModel.FIRE:
		var enemy := unit != null and unit.owner_id != _knowledge.viewer and unit.is_alive()
		if _shown and enemy and _knowledge.knows(unit):
			_group_fire = GroupOrderModel.fire(_sim.state, _ids, unit)
		_can_hit = _group_fire.get("ok", false)
		return
	_can_hit = (
		_shown
		and unit != null
		and BattleOrdersModel.AT_UNITS.has(action)
		and _knowledge.knows(unit)
		and (
			(
				BattleOrdersModel
				. command(action, _unit_id, unit.position, unit, _knowledge.viewer)
				. validate(_sim.state)
			)
			== ""
		)
	)


## The track to the point under the cursor, for Move and Scoot over bare ground.
func _plan_move() -> void:
	_preview = {}
	_exposure = null
	var scoot := _order == OrderRules.SCOOT
	if not _shown or _hover_point == null or _hover_unit >= 0:
		_group_move = {}
		return
	if is_group() and _order == BattleOrdersModel.MOVE:
		_plans.ask(_sim.state, _ids, _hover_point)  # the last one stays until the new one is ready
		return
	_group_move = {}
	if _order != BattleOrdersModel.MOVE and not scoot:
		return
	_preview = MovePreviewModel.build(_sim.state, _unit(), _hover_point, scoot)
	if _preview["ok"]:
		var state := _sim.state
		var map := _stage.sight_map if _stage.sight_map != null else state.map
		_exposure = TrackExposure.new(
			SightLines.new(map, state.smoke_zones(), state.ignore_line_of_sight),
			MovePreviewModel.track(_preview["path"]),
			BattleOrdersModel.enemies(state, _knowledge)
		)


## The plan of a group has come from the worker.
func _take_plan(plan: GroupMovePlan) -> void:
	if plan == null or not is_group() or _hover_unit >= 0 or not _shown:
		return
	_group_move = GroupOrderModel.move(_sim.state, _ids, plan)
	_group_move["at"] = _hover_point
	_refresh_view()
	group_planned.emit()


## Waits for the worker that plans a group's move: nothing else may search routes meanwhile.
func settle() -> void:
	_plans.settle()


## Writes everything the map shows into the marks and the card.
func _refresh_view() -> void:
	_dirty = true
	_marks.clear()
	_card_model = {}
	_marks.visible = _shown
	if _shown:
		if not _preview.is_empty():
			_show_move()
		if is_group() and not is_waiting():
			_show_group()
		else:
			_show_targets()
		if _order == OrderRules.SMOKE:
			_show_smoke()
	if _card_model.is_empty():
		_card.hide()
	else:
		_card.show_card(_card_model)
	if not _shown:
		_arc.hide()


func _show_move() -> void:
	var lines := []
	var at: Vector2 = _preview["target"]
	if _preview["ok"]:
		for p in _exposure.points:
			_marks.track.append(_stage.ground.call(p))
		if _exposure.is_done():
			_marks.seen = _exposure.seen
		var cost := tr("%d m of %d m") % [_preview["cost_m"], _preview["left_m"]]
		lines.append(BattleOrderMarks.line(cost, Color.WHITE, true))
		lines.append(_ground_line(at))
	elif _preview["text"] != "":
		var why := tr(_preview["text"])
		lines.append(BattleOrderMarks.line(why, HudColors.RUSSIA_TEXT, true, 11))
	if not lines.is_empty():
		_add_words(at, BattleOrderMarks.AROUND_POINT, lines, true)


## The ways of the group to the places the plan gives them, or the shots of those that would fire.
func _show_group() -> void:
	var told := _group_fire
	var at: Variant = null
	if not _group_fire.is_empty():
		at = _sim.state.get_unit(_hover_unit).position
		for id: int in _group_fire["shooters"]:
			var from := _sim.state.get_unit(id).position
			_add_line(PackedVector2Array([from, at]), HudColors.WARN)
	elif not _group_move.is_empty():
		told = _group_move
		at = _group_move["at"]
		for step: Dictionary in _group_move["steps"]:
			_add_line(MovePreviewModel.track(step["path"]), Color(HudColors.ICE, 0.7))
	if at == null:
		return
	var ink := HudColors.WARN_TEXT if not _group_fire.is_empty() else Color.WHITE
	if not told["ok"]:
		ink = HudColors.RUSSIA_TEXT
	var lines := [BattleOrderMarks.line(told["title"], ink, true)]
	if told["detail"] != "":
		lines.append(BattleOrderMarks.line(told["detail"], HudColors.ICE, false, 11))
	_add_words(at, BattleOrderMarks.AROUND_UNIT, lines, true)


func _add_line(points: PackedVector2Array, ink: Color) -> void:
	var line := PackedVector3Array()
	for p in points:
		line.append(_stage.ground.call(p))
	_marks.lines.append({"points": line, "ink": ink})


## "Forest, cover +1, seen by T-72B3"; the last part once the rays are traced.
func _ground_line(at: Vector2) -> Array:
	var words := MovePreviewModel.ground_text(_sim.state.map, at)
	var ink := HudColors.ICE
	if _exposure.is_done():
		if _exposure.watchers.is_empty():
			words += ", " + tr("out of sight")
		else:
			words += ", " + tr("seen by %s") % watchers_text(_exposure.watchers)
			ink = HudColors.RUSSIA_TEXT
	return BattleOrderMarks.line(words, ink, false, 11)


## "T-72B3, BTR-82A": each type once, at most two and how many more units there are.
func watchers_text(ids: Array[int]) -> String:
	var types: Array[String] = []
	var told := 0
	for id in ids:
		var words := _names.unit_name(_sim.state.get_unit(id))
		if types.has(words):
			told += 1
		elif types.size() < 2:
			types.append(words)
			told += 1
	var text := ", ".join(PackedStringArray(types))
	return text if told == ids.size() else tr("%s and %d more") % [text, ids.size() - told]


## The shot at the aimed target with its card, and a few words at the other enemies: at all of them
## while an order at units waits, else at the one under the cursor.
func _show_targets() -> void:
	var state := _sim.state
	var waits := BattleOrdersModel.AT_UNITS.has(_order)
	var order_shown := _order if waits else BattleOrdersModel.FIRE
	var shooter := null if _order == BattleOrdersModel.SUPPORT else _unit()
	var player := _knowledge.viewer
	if not waits and _order != BattleOrdersModel.MOVE:
		return
	var aimed := state.get_unit(aimed_unit())
	if aimed != null:
		_card_model = BattleFireModel.shot(state, _names, _order, shooter, aimed, player)
		var blocked := {}
		if _card_model["problem"] == "no_line_of_sight":
			blocked = BattleFireModel.blocked(state, shooter, aimed)
		_marks.shot = {
			"from": _stage.ground.call(shooter.position) if shooter != null else null,
			"to": _stage.ground.call(aimed.position),
			"blocked": _stage.ground.call(blocked["at"]) if not blocked.is_empty() else null,
			"hit": _card_model["hit"],
		}
		if not blocked.is_empty():
			var why := BattleOrderMarks.line(blocked["text"], Color.WHITE, true, 11)
			_add_words(blocked["at"], BattleOrderMarks.AROUND_POINT, [why], true)
	for enemy in BattleOrdersModel.enemies(state, _knowledge):
		if enemy.id == aimed_unit() or not (waits or enemy.id == _hover_unit):
			continue
		var words := BattleFireModel.words_at(state, order_shown, shooter, enemy, player)
		# Blind fire reaches few of them: only those, and the one pointed at.
		if _order == OrderRules.BLIND_FIRE and not words["ok"] and enemy.id != _hover_unit:
			continue
		var ink := HudColors.RUSSIA_TEXT if words["ok"] else HudColors.SOFT
		var size_100 := 12 if words["ok"] else 11
		var line := BattleOrderMarks.line(words["text"], ink, words["ok"], size_100)
		_add_words(enemy.position, BattleOrderMarks.AROUND_UNIT, [line], false)


## The aimed cloud with its card, else the distance (or why not) at the cursor.
func _show_smoke() -> void:
	var unit := _unit()
	if _aim.has("point"):
		_card_model = BattleFireModel.smoke(_sim.state, unit, _aim["point"])
	elif _hover_point != null:
		var model := BattleFireModel.smoke(_sim.state, unit, _hover_point)
		var ok: bool = model["problem"] == ""
		var lines := [BattleOrderMarks.line(model["rows"][0][1], Color.WHITE, true)]
		if not ok:
			lines.append(BattleOrderMarks.line(model["title"], HudColors.RUSSIA_TEXT, false, 11))
		_add_words(_hover_point, BattleOrderMarks.AROUND_POINT, lines, true)


func _add_words(at: Vector2, half: Vector2, lines: Array, must: bool) -> void:
	_marks.words.append({"at": _stage.ground.call(at), "half": half, "lines": lines, "must": must})


## Places the arc, then the card, then the words, each off what stands already.
func _lay_out(clear: Rect2) -> void:
	var panels: Array[Rect2] = _stage.panels.call()
	var tags: Dictionary = _stage.tags.call()
	var taken := panels.duplicate()
	for id: int in tags:
		taken.append(tags[id])
	var unit := _unit()
	var at: Variant = null
	if unit != null:
		at = _stage.project.call(_stage.ground.call(unit.position))
	if at != null:
		var half := BattleOrderMarks.AROUND_POINT * HudSize.factor()
		taken.append(Rect2(at - half, half * 2.0))
	taken.append_array(_unit_places())
	_place_arc(at, clear, panels, tags)
	if _arc.visible:
		taken.append_array(_arc.covered_rects())
	if not _card_model.is_empty():
		_place_card(clear, taken)
		taken.append(Rect2(_card.position, _card.size))
	_marks.lay_out(clear, taken)


## The ground round every other known unit, which no word covers.
func _unit_places() -> Array[Rect2]:
	var boxes: Array[Rect2] = []
	var half := BattleOrderMarks.AROUND_POINT * HudSize.factor()
	for other in _knowledge.units(_sim.state):
		var at: Variant = _stage.project.call(_stage.ground.call(other.position))
		if at != null and other.id != _unit_id:
			boxes.append(Rect2(at - half, half * 2.0))
	return boxes


## The arc stands beside the unit while its move is planned; an order that waits for a target needs
## the room for the target.
func _place_arc(at: Variant, clear: Rect2, panels: Array[Rect2], tags: Dictionary) -> void:
	var possible := _arc.slots.any(func(slot: Dictionary) -> bool: return slot["enabled"])
	if at == null or not possible or _order != BattleOrdersModel.MOVE:
		_arc.hide()
		return
	var others: Array[Rect2] = []
	for id: int in tags:
		if id != _unit_id:
			others.append(tags[id])
	var place := BattleHudPlaces.place_arc(at, _arc.box(), clear, panels, others)
	if not place.is_empty():
		_arc.place(at, place)
	_arc.visible = not place.is_empty()


## The card beside the target, off its ring; a target off the screen leaves it at the edge.
func _place_card(clear: Rect2, taken: Array[Rect2]) -> void:
	var aimed: Vector2 = aimed_point()
	var at: Variant = _stage.project.call(_stage.ground.call(aimed))
	var ring := Vector2.ONE * HudSize.px(BattleOrderMarks.TARGET_RING + 6.0)
	var room := _card.get_combined_minimum_size()
	var middle: Vector2 = at if at != null else clear.get_center()
	var box := BattleHudPlaces.place_box(
		middle, ring, room, BattleHudPlaces.CARD, clear, taken, true
	)
	_card.position = box.position.round()
	_card.size = room


# --- the rays of the track ------------------------------------------------------------------------


func _step_job() -> void:
	if _job >= 0:
		_job_exposure.stop = _job_exposure != _exposure  # the cursor went on
		if not WorkerThreadPool.is_task_completed(_job):
			return
		_end_job()
		if _exposure != null and _exposure.is_done():
			_take_exposure()
	if _exposure != null and not _exposure.is_done():
		_exposure.stop = false
		_job_exposure = _exposure
		_job = WorkerThreadPool.add_task(_exposure.advance, false, "Track exposure")


func _take_exposure() -> void:
	if not _preview.is_empty():
		_refresh_view()


func _end_job() -> void:
	if _job < 0:
		return
	_job_exposure.stop = true
	WorkerThreadPool.wait_for_task_completion(_job)
	_job = -1
	_job_exposure = null
