class_name DeploymentScreen
extends Node
## The deployment phase before turn 1 (TASK-210, TASK-359, docs/design/hud_v4/deployment.html),
## kept out of BattleController: the area on the ground and the minimap, taking a platoon (its slot
## in the list, its symbol, Tab) or one vehicle of it (a click on the vehicle), the ghosts at the
## cursor with the verdict in words, turning them by dragging, "Place the rest for me" and Start
## battle. A unit not placed yet is not on the map at all. Every change goes through
## GameSimulation.execute() (DeployPlatoonCommand, DeployUnitCommand, PlaceRemainingCommand,
## ResetDeploymentCommand, EndDeploymentCommand); PlatoonPlan and Deployment decide what is legal.
## The enemy is hidden meanwhile: BattleController conceals its views and marks, this screen shows
## nothing of it.

const LEFT_TEXT := "Still to place: %d"
const SHAKE_SECONDS := 0.2
const SHAKE_PX := 5.0
const SHAKE_WAVES := 3.0
const DEBUG_DISTANCE := 9.0  # camera of debug_show

var _sim: GameSimulation
var _player := 0
var _hud: BattleHud
var _rig: CameraRig
var _views: Dictionary  # unit id -> UnitView (shared with BattleController)
var _place: Callable  # (Vector2 metres) -> Vector3 on the ground
var _pick: Callable  # (Vector2 screen) -> {"point", "unit"}
var _open: Callable  # () -> bool: the map takes input (no menu or briefing over it)
var _area: DeploymentAreaView
var _marks := DeploymentMarks.new()
var _tag := PlacementTag.new()
var _symbols := DeploymentSymbols.new()
var _names: BattleNames
var _slots: Array[Dictionary] = []  # DeploymentModel.slots
var _active := false
var _hand := ""  # key of the slot in hand, or of the one whose vehicle is; "" = nothing
var _picked := -1  # the single unit in hand; -1 = none, or a whole platoon
var _pointed := ""  # key of the slot under the cursor
var _dragging := false  # from the list, its button still down
var _plan: PlatoonPlan  # of the platoon in hand, made for _plan_at
var _plan_at := Vector3.INF  # point and facing
var _point := Vector2.ZERO  # where the ghost stands
## A unit not placed yet has no ghost until the cursor is over the map.
var _has_point := false
var _cursor_point: Variant = null  # the last metre point under the cursor
var _over_hud := false
var _facing := 0.0
var _legal := false
## Shift + left button is down on a legal place: dragging turns what is in hand.
var _holding := false
var _press := Vector2.ZERO  # where it went down (screen)
var _released_at := Vector2.INF  # where it went up last: the next ghost waits for a move
var _mouse := Vector2.ZERO
var _shake := 0.0  # seconds left


func setup(
	sim: GameSimulation,
	player: int,
	hud: BattleHud,
	rig: CameraRig,
	views: Dictionary,
	place: Callable,
	pick: Callable,
	open: Callable
) -> void:
	name = "DeploymentScreen"
	_sim = sim
	_player = player
	_hud = hud
	_rig = rig
	_views = views
	_place = place
	_pick = pick
	_open = open
	_marks.setup(place, _project)
	hud.get_parent().add_child(_marks)
	hud.get_parent().move_child(_marks, 0)  # over the map, below the unit labels' panels
	_names = BattleNames.new(sim.state, player)
	_symbols.setup(BattleKnowledge.is_nato(sim.state, player), _project)
	hud.get_parent().add_child(_symbols)
	hud.get_parent().move_child(_symbols, 1)
	hud.deployment_list.slot_grabbed.connect(_on_slot_grabbed)
	hud.deployment_list.slot_dragged.connect(_on_slot_dragged)
	hud.deployment_list.slot_dropped.connect(_on_slot_dropped)
	hud.deployment_list.slot_pointed_at.connect(_on_slot_pointed_at)
	_tag.name = "DeploymentTag"
	hud.get_parent().add_child(_tag)
	rig.tool_pressed.connect(_on_pressed)
	rig.tool_released.connect(_on_released)


## Shows the phase; the simulation runs it already (deployment_started). `world_of` = metres ->
## world without the height, for the minimap.
func begin(world_of: Callable) -> void:
	_active = true
	var area: DeploymentArea = _sim.state.deployment_areas[_player]
	var colour := HudColors.side(BattleKnowledge.is_nato(_sim.state, _player))
	_area = DeploymentAreaView.new()
	add_child(_area)
	_area.show_area(area, colour, _place)
	var outline := PackedVector2Array()
	for p in area.outline():
		var world: Vector3 = world_of.call(p)
		outline.append(Vector2(world.x, world.z))
	_hud.minimap().set_outline(outline, colour)
	# The units to place are not on the map: the camera shows where they may go.
	var box := Rect2(outline[0], Vector2.ZERO)
	for p in outline:
		box = box.expand(p)
	refresh_views()
	_refresh_hud()
	_rig.set_target(_beside_list(box.get_center()))


## The phase is over (deployment_ended): the area fades out, the HUD is the battle's again.
func finish() -> void:
	if not _active:
		return
	_unpick()
	_active = false
	refresh_views()
	for view: UnitView in _views.values():
		view.in_platoon = false
	_symbols.show_marks([] as Array[Dictionary])
	_hud.set_deployment({})
	_hud.minimap().set_outline(PackedVector2Array())
	if _area != null:
		_area.finish()
		_area = null


func is_active() -> bool:
	return _active


## The unit being placed, of a platoon its first; -1 = none.
func picked_id() -> int:
	return -1 if _hand == "" else _held()[0]


## The platoon being placed as a whole; "" = none.
func picked_platoon() -> String:
	return "" if _picked >= 0 else _hand


## Tab = the next one still to place, Enter = start, Esc = put back what is in hand. True when the
## key was used.
func handle_key(keycode: Key) -> bool:
	match keycode:
		KEY_TAB:
			pick_next()
		KEY_ENTER, KEY_KP_ENTER:
			start()
		KEY_ESCAPE:
			return put_back()
		_:
			return false
	return true


## A click at `at` (screen) that was no camera drag: LMB places what is in hand, else takes the
## platoon whose symbol or the own unit that is under it; RMB puts back what is in hand.
func handle_click(button: MouseButton, clicked: Unit, at := Vector2.INF) -> void:
	if button == MOUSE_BUTTON_RIGHT:
		put_back()
		return
	if _hand != "" and at.is_finite():
		_on_pressed(at)
		_on_released(at)
		return
	var symbol := _symbols.hit(at) if at.is_finite() else ""
	if symbol != "":
		pick_slot(symbol)
	elif clicked != null:
		pick(clicked)


## Takes `unit` (an own one) up alone; one not placed yet comes with its platoon. What is in hand
## goes back first.
func pick(unit: Unit) -> void:
	if not _active or unit.owner_id != _player or not _views.has(unit.id):
		return
	var slot := DeploymentModel.slot_of(_slots, unit.id)
	if slot.is_empty():
		return
	put_back()
	_hand = slot["key"]
	if slot["platoon"] == "" or _sim.state.is_placed(unit.id):
		_picked = unit.id
	_facing = unit.facing
	_take()


## Takes the whole platoon (or the single unit) of a slot of the list.
func pick_slot(key: String) -> void:
	var slot := DeploymentModel.slot_by_key(_slots, key)
	if not _active or slot.is_empty():
		return
	var first := _sim.state.get_unit(slot["ids"][0])
	if slot["platoon"] == "":
		pick(first)
		return
	put_back()
	_hand = key
	_facing = first.facing
	_take()


## Takes what the slot of `unit` is: its platoon, or the unit without one (the minimap).
func pick_slot_of(unit: Unit) -> void:
	pick_slot(DeploymentModel.slot_of(_slots, unit.id).get("key", ""))


## The ghosts start where the units stand, else at the cursor.
func _take() -> void:
	var middle: Variant = _middle(_held())
	_has_point = middle != null or _cursor_point != null
	if _has_point:
		_point = middle if middle != null else _cursor_point
	_rig.left_is_tool = true
	_refresh_ghost()
	_refresh_hud()


## The ids in hand.
func _held() -> Array:
	if _picked >= 0:
		return [_picked]
	return DeploymentModel.slot_by_key(_slots, _hand).get("ids", [])


## The middle (metres) of those of `ids` that are placed; null without any.
func _middle(ids: Array) -> Variant:
	var sum := Vector2.ZERO
	var count := 0
	for id: int in ids:
		if _sim.state.is_placed(id):
			sum += _sim.state.get_unit(id).position
			count += 1
	return sum / count if count > 0 else null


## The next one still to place (all placed: the next one); the camera goes to a placed one.
func pick_next() -> void:
	var slot := DeploymentModel.next_slot(_slots, _hand)
	if slot.is_empty():
		return
	pick_slot(slot["key"])
	_look_at_hand()


## The camera glides to what is in hand when it stands on the map.
func _look_at_hand() -> void:
	var middle: Variant = _middle(_held())
	if middle == null:
		return
	var at: Vector3 = _place.call(middle)
	_rig.ease_to(_beside_list(Vector2(at.x, at.z)))
	_mouse = _project(at)


## The camera target that shows world point `at` in the middle of the map beside the list.
func _beside_list(at: Vector2) -> Vector2:
	var aside := Vector2(HudSize.px(DeploymentList.WIDTH) * 0.5, 0.0)
	return at + CameraMath.pan_delta(aside, _rig.yaw(), _rig.distance())


## What is in hand returns to where it stood (not placed yet: to the list). False when nothing was.
func put_back() -> bool:
	if _hand == "":
		return false
	_unpick()
	return true


## All own units off the map again (without the placing by hand: back to the setup's places).
func reset() -> void:
	put_back()
	_sim.execute(ResetDeploymentCommand.new())
	refresh_views()
	_refresh_hud()


## "Place the rest for me": the game places every unit not placed yet.
func place_rest() -> void:
	put_back()
	_sim.execute(PlaceRemainingCommand.new())
	refresh_views()
	_refresh_hud()


## Start battle; says how many are missing while some are not placed.
func start() -> void:
	put_back()
	var left := _sim.state.unplaced_units(_player).size()
	if left > 0:
		_hud.show_toast(tr(LEFT_TEXT) % left)
		return
	_sim.execute(EndDeploymentCommand.new())


## Puts the own units on the map or takes them off it, as the state has them; those in hand
## stand at the cursor.
func refresh_views() -> void:
	var held := _held() if _has_point and not _over_hud else []
	for id: int in _views:
		var unit := _sim.state.get_unit(id)
		if unit == null or unit.owner_id != _player:
			continue
		var ghost := held.has(id)
		var view: UnitView = _views[id]
		var off := not ghost and not _sim.state.is_placed(id)
		if view.off_map and not off and not ghost:  # just placed: there before it is seen
			view.set_place(_place.call(unit.position), BattleCursor.yaw_of(unit.facing))
		view.set_off_map(off)


## The cursor is at `mouse` over metre point `point` (null off the map): the ghost follows, or turns
## to it while the button is held.
func hover(point: Variant, mouse: Vector2) -> void:
	_cursor_point = point
	if _hand == "" or point == null or not _open.call():
		return
	if not _has_point and mouse == _released_at:
		return  # what was just put down stands under the cursor
	_mouse = mouse
	if _holding:
		if CameraMath.is_drag(_press, mouse) and _point.distance_to(point) > 1.0:
			_facing = TacticalSpace.facing_of(_point, point)
	else:
		_point = point
		_has_point = true
	_refresh_ghost()


func _process(delta: float) -> void:
	if not _active:
		return
	# A release eaten by a HUD control: the unit is placed as it stands.
	if _holding and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_on_released(_mouse)
	_symbols.queue_redraw()  # the camera may have moved
	if _hand == "":
		return
	if not _dragging:  # else the slot keeps the mouse
		_set_over_hud(get_viewport().gui_get_hovered_control() != null)
	_marks.queue_redraw()
	_shake = maxf(0.0, _shake - delta)
	_place_tag()


func _set_over_hud(on: bool) -> void:
	if on != _over_hud:
		_over_hud = on
		_refresh_ghost()


func _on_slot_grabbed(key: String) -> void:
	if not _active or not _open.call():
		return
	_over_hud = true
	pick_slot(key)
	_dragging = _hand != ""
	_look_at_hand()


func _on_slot_dragged(at: Vector2) -> void:
	if not _dragging or not _open.call():
		return
	_set_over_hud(_hud.covers_point(at))
	if not _over_hud:
		hover(_pick.call(at)["point"], at)


## Let go over the map the platoon is put down there, over the list it stays in hand.
func _on_slot_dropped(at: Vector2) -> void:
	if not _dragging:
		return
	_dragging = false
	if _hud.covers_point(at):
		return
	_over_hud = false
	_on_pressed(at)
	_on_released(at)


func _on_slot_pointed_at(key: String, on: bool) -> void:
	if not _active or (not on and key != _pointed):
		return
	_light(_pointed, false)
	_pointed = key if on else ""
	_light(_pointed, true)
	_show_symbols()


func _light(key: String, on: bool) -> void:
	for id: int in DeploymentModel.slot_by_key(_slots, key).get("ids", []):
		(_views[id] as UnitView).set_hovered(on)


func _on_pressed(at: Vector2) -> void:
	if _hand == "" or not _open.call():
		return
	var under: Dictionary = _pick.call(at)
	var other := _other_unit(under) if _picked >= 0 else null
	if other != null:
		pick(other)
		return
	hover(under["point"], at)
	if not _has_point or not _legal:
		_shake = SHAKE_SECONDS
		return
	_holding = true
	_press = at


## The own unit under the cursor (a _pick result) that is not the one in hand, whose ghost is there
## too; null when there is none.
func _other_unit(under: Dictionary) -> Unit:
	var unit: Unit = under["unit"]
	if (unit == null or unit.id == _picked) and under["point"] != null:
		unit = BattleCursor.footprint_unit(_sim.state, under["point"], _player)
	if unit == null or unit.owner_id != _player or unit.id == _picked:
		return null
	return unit if _sim.state.is_placed(unit.id) else null


func _on_released(at: Vector2) -> void:
	if not _holding:
		return
	_holding = false
	var command: Command = DeployUnitCommand.new(_picked, _point, _facing)
	if _picked < 0:
		command = DeployPlatoonCommand.new(_hand, _point, _facing)
	var slot := DeploymentModel.slot_by_key(_slots, _hand)
	var corrected: bool = _picked >= 0 and slot["platoon"] != ""
	_unpick()
	if not _sim.execute(command):
		return
	refresh_views()
	_refresh_hud()
	# After one vehicle of a platoon was moved nothing else is taken.
	var next := {} if corrected else DeploymentModel.next_unplaced(_slots, slot["key"])
	if not next.is_empty():
		# Its ghosts appear once the cursor moves: what was just put down stands under it now.
		_cursor_point = null
		_released_at = at
		pick_slot(next["key"])


func _unpick() -> void:
	if _hand == "":
		return
	var held := _held()
	_hand = ""
	_picked = -1
	_plan = null
	_holding = false
	_dragging = false
	_has_point = false
	_shake = 0.0
	_rig.left_is_tool = false
	_settle(held)
	refresh_views()
	_marks.clear()
	_tag.hide()
	_symbols.words_box = Rect2()
	_refresh_hud()


## No ghosts any more: the units `ids` are shown where the state has them.
func _settle(ids: Array) -> void:
	for id: int in ids:
		var view: UnitView = _views.get(id)
		var unit := _sim.state.get_unit(id)
		if view != null and unit != null:
			view.set_ghost(false)
			view.set_place(_place.call(unit.position), BattleCursor.yaw_of(unit.facing))


func _refresh_ghost() -> void:
	if _hand == "":
		refresh_views()
		return
	if not _has_point or _over_hud:
		_settle(_held())
		refresh_views()
		_marks.clear()
		_tag.hide()
		_show_symbols()
		return
	refresh_views()
	var words: String
	if _picked >= 0:
		words = _show_unit(_sim.state.get_unit(_picked))
	else:
		words = _show_platoon()
	_tag.show_status(_legal, _hand_name(), words)
	_tag.show()
	_place_tag()
	_show_symbols()


## The ghost and the circle of the single unit in hand; returns the verdict in words.
func _show_unit(unit: Unit) -> String:
	var verdict := DeploymentModel.tag(_sim.state, unit, _point)
	_legal = verdict["ok"]
	_show_view(unit.id, _point)
	var from: Variant = unit.position if _sim.state.is_placed(unit.id) else null
	_marks.show_ghost(from, unit.facing, _point, _facing, _sim.state.radius_of(unit), _legal)
	return DeploymentModel.words(verdict, tr)


## The same for the platoon in hand. Its plan is only made anew when the point or facing changed.
func _show_platoon() -> String:
	var at := Vector3(_point.x, _point.y, _facing)
	if _plan == null or _plan_at != at:
		_plan_at = at
		_plan = PlatoonPlan.make(_sim.state, _player, _hand, _point, _facing)
	_legal = _plan.problem == ""
	var radii: Array[float] = []
	for i in _plan.units.size():
		_show_view(_plan.units[i].id, _plan.positions[i])
		radii.append(_sim.state.radius_of(_plan.units[i]))
	_marks.show_platoon(_plan.positions, _facing, radii, _legal)
	return DeploymentModel.words(DeploymentModel.platoon_tag(_sim.state, _plan, _point), tr)


func _show_view(id: int, at: Vector2) -> void:
	var view: UnitView = _views[id]
	view.set_ghost(true, Color(0, 0, 0, 0) if _legal else Color(HudColors.RUSSIA, 0.45))
	view.set_place(_place.call(at), BattleCursor.yaw_of(_facing))


func _hand_name() -> String:
	if _picked >= 0:
		return _names.unit_name(_sim.state.get_unit(_picked))
	return _names.platoon_name(_hand)


## The symbol of each platoon on the map, over its ghosts for the one in hand.
func _show_symbols() -> void:
	var marks: Array[Dictionary] = []
	for slot in _slots:
		if slot["platoon"] == "":
			continue
		var at: Variant = _middle(slot["ids"])
		var held: bool = slot["key"] == picked_platoon()
		if held and _has_point and not _over_hud:
			at = _point
		if at == null:
			continue
		var mark := {
			"key": slot["key"], "glyph": _glyph(slot), "name": "" if held else slot["name"]
		}
		mark["at"] = _place.call(at)
		mark["lit"] = held or slot["key"] == _pointed
		marks.append(mark)
	_symbols.show_marks(marks)


## The class drawn for a platoon: that of the type it is named after.
func _glyph(slot: Dictionary) -> StringName:
	for id: int in slot["ids"]:
		var definition := _sim.state.get_unit(id).definition
		if definition.id == slot["type"]:
			return definition.unit_class
	return &""


func _place_tag() -> void:
	if not _mouse.is_finite():  # behind the camera; an infinite position spoils the tag's size
		_tag.hide()
		return
	if not is_inside_tree():  # headless tests
		return
	var viewport := get_viewport().get_visible_rect().size
	var at := PlacementTag.placement(_mouse, viewport, _tag.tag_size())
	at.x += sin(_shake / SHAKE_SECONDS * TAU * SHAKE_WAVES) * SHAKE_PX
	_tag.position = at.round()
	_tag.visible = _has_point and not _over_hud
	_symbols.words_box = Rect2(_tag.position, _tag.tag_size()) if _tag.visible else Rect2()


func _refresh_hud() -> void:
	if not _active:
		return
	_slots = DeploymentModel.slots(_sim.state, _player, _names)
	for slot in _slots:
		for id: int in slot["ids"]:
			var view: UnitView = _views.get(id)
			if view != null and view.in_platoon != (slot["platoon"] != ""):
				view.in_platoon = slot["platoon"] != ""
	_hud.set_deployment(DeploymentModel.hud_view(_sim.state, _player, _names, _hand, _picked))
	_show_symbols()


func _project(point: Vector3) -> Vector2:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or camera.is_position_behind(point):
		return Vector2.INF
	return camera.unproject_position(point)


## Screenshot hook (tools/screenshot.gd `deploy:` shots): the phase with a platoon in hand, the
## cursor where it stands: "area" = nothing in hand, "clear" = a legal place, "partial" = half the
## platoons placed and the next one in hand, "moved" = a place where some vehicles stand aside,
## "placed" = all placed by the game, "vehicle" = then one of them in hand, "too_close" = that one
## beside another, else the nearest point refused with that Deployment problem.
func debug_show(kind: String) -> void:
	put_back()
	if kind in ["placed", "vehicle", "too_close"]:
		place_rest()
	if kind in ["area", "placed"]:
		return
	if kind == "partial":
		for slot in _slots.slice(0, ceili(_slots.size() / 2.0)):
			_debug_place(slot)
	if kind in ["vehicle", "too_close"]:
		pick(_sim.state.get_unit(_slots[0]["ids"][0]))
	else:
		pick_slot(DeploymentModel.next_slot(_slots, "")["key"])
	var places := _sim.state.deployment_places
	var origin: Vector2 = places[_held()[0]]["position"]
	for ring in range(1 if kind == "too_close" else 5, 100):
		for i in 24:
			var p := origin + Vector2.from_angle(TAU * i / 24.0) * ring * 20.0
			if _sim.state.map.in_bounds(p) and _debug_suits(kind, p):
				var at: Vector3 = _place.call(p)
				_rig.set_view(Vector2(at.x, at.z), _rig.yaw(), DEBUG_DISTANCE)
				_rig.set_target(_beside_list(_rig.target()))
				_debug_point(p)
				return
	push_error("DeploymentScreen.debug_show: no '%s' point" % kind)


func _debug_suits(kind: String, p: Vector2) -> bool:
	var wanted := "" if kind in ["clear", "partial", "moved", "vehicle"] else kind
	var unit := _sim.state.get_unit(_held()[0])
	if _picked >= 0:
		return Deployment.problem(_sim.state, unit, p) == wanted
	var plan := PlatoonPlan.make(_sim.state, _player, _hand, p, _facing)
	return plan.problem == wanted and (plan.moved > 0) == (kind == "moved")


## Not hover(): the units just deployed are still being played, input is closed.
func _debug_point(p: Vector2) -> void:
	_cursor_point = p
	_point = p
	_has_point = true
	_over_hud = false
	_mouse = _project(_place.call(p))
	_refresh_ghost()


## Puts a slot near where the setup had it.
func _debug_place(slot: Dictionary) -> void:
	pick_slot(slot["key"])
	var origin: Vector2 = _sim.state.deployment_places[slot["ids"][0]]["position"]
	for ring in 60:
		for i in 12:
			_debug_point(origin + Vector2.from_angle(TAU * i / 12.0) * ring * 20.0)
			if _legal:
				_holding = true
				_on_released(Vector2.INF)
				put_back()
				_settle(slot["ids"])
				refresh_views()
				return
