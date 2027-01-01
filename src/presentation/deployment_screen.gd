class_name DeploymentScreen
extends Node
## The deployment phase before turn 1 (TASK-210, TASK-346f, docs/design/hud_v4/screens.html), kept
## out of BattleController: the area on the ground and the minimap, taking an own unit (ribbon,
## click or Tab), its ghost at the cursor with the verdict in words, turning it by dragging, "Place
## for me" and Start battle. A unit not placed yet is not on the map at all. Every change goes
## through GameSimulation.execute() (DeployUnitCommand, PlaceRemainingCommand,
## ResetDeploymentCommand, EndDeploymentCommand); Deployment decides what is legal. The enemy is
## hidden meanwhile: BattleController conceals its views and marks, this screen shows nothing of it.

## Where the ghost stands (null: no ghost on the map), for the light area of what the unit sees.
signal ghost_moved(unit: Unit, at: Variant)

const PROMPT := "Click to place, Shift + drag to turn"
const IDLE_PROMPT := "Choose a unit below or press Tab"
const LEFT_TEXT := "Still to place: %d"
const SHAKE_SECONDS := 0.2
const SHAKE_PX := 5.0
const SHAKE_WAVES := 3.0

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
var _active := false
var _picked := -1
var _point := Vector2.ZERO  # where the ghost stands
## A unit not placed yet has no ghost until the cursor is over the map.
var _has_point := false
var _cursor_point: Variant = null  # the last metre point under the cursor
var _over_hud := false
var _facing := 0.0
var _legal := false
var _holding := false  # Shift + left button is down on a legal place: dragging turns the unit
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
	_rig.set_target(box.get_center())
	refresh_views()
	_show_prompt()
	_refresh_hud()


## The phase is over (deployment_ended): the area fades out, the HUD is the battle's again.
func finish() -> void:
	if not _active:
		return
	_unpick()
	_active = false
	_hud.show_prompt("")
	refresh_views()
	_hud.set_deployment({})
	_hud.minimap().set_outline(PackedVector2Array())
	if _area != null:
		_area.finish()
		_area = null


func is_active() -> bool:
	return _active


## The unit being placed, -1 = none.
func picked_id() -> int:
	return _picked


## Tab = the next unit still to place, Enter = start, Esc = put the unit in hand back. True when the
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


## A click at `at` (screen) that was no camera drag: LMB places the unit in hand or takes the own
## one under it, RMB puts the one in hand back.
func handle_click(button: MouseButton, clicked: Unit, at := Vector2.INF) -> void:
	if button == MOUSE_BUTTON_RIGHT:
		put_back()
	elif _picked >= 0 and at.is_finite():
		_on_pressed(at)
		_on_released(at)
	elif clicked != null:
		pick(clicked)


## Takes `unit` (an own one) up; one already in hand goes back first.
func pick(unit: Unit) -> void:
	if not _active or unit.owner_id != _player or not _views.has(unit.id):
		return
	put_back()
	_picked = unit.id
	_facing = unit.facing
	if _sim.state.is_placed(unit.id):
		_point = unit.position
		_has_point = true
	else:
		_has_point = _cursor_point != null
		if _has_point:
			_point = _cursor_point
	_rig.left_is_tool = true
	_show_prompt()
	_refresh_ghost()
	_refresh_hud()


## The next unit still to place (all placed: the next one); the camera goes to a placed one.
func pick_next() -> void:
	var unit := DeploymentModel.next_unit(_sim.state, _player, _picked)
	if unit == null:
		return
	pick(unit)
	if not _sim.state.is_placed(unit.id):
		return
	var at: Vector3 = _place.call(unit.position)
	_rig.ease_to(Vector2(at.x, at.z))
	_mouse = _project(at)


## The unit in hand returns to where it stood (one not placed yet: to the ribbon). False when none
## was in hand.
func put_back() -> bool:
	if _picked < 0:
		return false
	_unpick()
	return true


## All own units off the map again (without the placing by hand: back to the setup's places).
func reset() -> void:
	put_back()
	_sim.execute(ResetDeploymentCommand.new())
	refresh_views()
	_refresh_hud()


## "Place for me": the game places every unit not placed yet.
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


## Puts the own units on the map or takes them off it, as the state has them; the one in hand stands
## at the cursor.
func refresh_views() -> void:
	for id: int in _views:
		var unit := _sim.state.get_unit(id)
		if unit == null or unit.owner_id != _player:
			continue
		var ghost := id == _picked and _has_point and not _over_hud
		var view: UnitView = _views[id]
		var off := not ghost and not _sim.state.is_placed(id)
		if view.off_map and not off and not ghost:  # just placed: there before it is seen
			view.set_place(_place.call(unit.position), BattleCursor.yaw_of(unit.facing))
		view.set_off_map(off)


## The cursor is at `mouse` over metre point `point` (null off the map): the ghost follows, or turns
## to it while the button is held.
func hover(point: Variant, mouse: Vector2) -> void:
	_cursor_point = point
	if _picked < 0 or point == null or not _open.call():
		return
	if not _has_point and mouse == _released_at:
		return  # the unit just put down stands under the cursor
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
	if _picked < 0:
		return
	var over_hud := get_viewport().gui_get_hovered_control() != null
	if over_hud != _over_hud:
		_over_hud = over_hud
		_refresh_ghost()
	_marks.queue_redraw()  # the camera may have moved
	_shake = maxf(0.0, _shake - delta)
	_place_tag()


func _on_pressed(at: Vector2) -> void:
	if _picked < 0 or not _open.call():
		return
	var under: Dictionary = _pick.call(at)
	var other := _other_unit(under)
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
	var command := DeployUnitCommand.new(_picked, _point, _facing)
	var placed := _picked
	_unpick()
	if not _sim.execute(command):
		return
	refresh_views()
	var next := DeploymentModel.next_unplaced(_sim.state, _player, placed)
	if next != null:
		# Its ghost appears once the cursor moves: the unit just put down stands under it now.
		_cursor_point = null
		_released_at = at
		pick(next)
	else:
		_refresh_hud()


func _unpick() -> void:
	if _picked < 0:
		return
	var unit := _sim.state.get_unit(_picked)
	var view: UnitView = _views.get(_picked)
	_picked = -1
	_holding = false
	_has_point = false
	_shake = 0.0
	_rig.left_is_tool = false
	if view != null and unit != null:
		view.set_ghost(false)
		view.set_place(_place.call(unit.position), BattleCursor.yaw_of(unit.facing))
	refresh_views()
	_marks.clear()
	_tag.hide()
	ghost_moved.emit(unit, null)
	_show_prompt()
	_refresh_hud()


func _show_prompt() -> void:
	if not _active:
		return
	var unit := _sim.state.get_unit(_picked)
	if unit == null:
		_hud.show_prompt(tr(IDLE_PROMPT) if _sim.state.deploy_by_hand else "")
		return
	var words := PackedStringArray(
		[tr("Deploy"), tr(unit.definition.display_name), tr(PROMPT), tr("Esc back")]
	)
	_hud.show_prompt(BattleOrdersModel.JOIN.join(words))


func _refresh_ghost() -> void:
	refresh_views()
	var unit := _sim.state.get_unit(_picked)
	if unit == null:
		return
	if not _has_point or _over_hud:
		_marks.clear()
		_tag.hide()
		ghost_moved.emit(unit, null)
		return
	var verdict := DeploymentModel.tag(_sim.state, unit, _point)
	_legal = verdict["ok"]
	var view: UnitView = _views[_picked]
	view.set_ghost(true, Color(0, 0, 0, 0) if _legal else Color(HudColors.RUSSIA, 0.45))
	view.set_place(_place.call(_point), BattleCursor.yaw_of(_facing))
	var from: Variant = unit.position if _sim.state.is_placed(unit.id) else null
	_marks.show_ghost(from, unit.facing, _point, _facing, _sim.state.radius_of(unit), _legal)
	_tag.show_status(
		_legal, UnitDrawings.short_name(unit.definition.id), DeploymentModel.words(verdict, tr)
	)
	_tag.show()
	_place_tag()
	ghost_moved.emit(unit, _point if _legal else null)


func _place_tag() -> void:
	if not is_inside_tree():  # headless tests
		return
	var viewport := get_viewport().get_visible_rect().size
	var at := PlacementTag.placement(_mouse, viewport, _tag.tag_size())
	at.x += sin(_shake / SHAKE_SECONDS * TAU * SHAKE_WAVES) * SHAKE_PX
	_tag.position = at.round()
	_tag.visible = _has_point and not _over_hud


func _refresh_hud() -> void:
	if _active:
		_hud.set_deployment(DeploymentModel.hud_view(_sim.state, _player, _picked))


func _project(point: Vector3) -> Vector2:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or camera.is_position_behind(point):
		return Vector2.INF
	return camera.unproject_position(point)


## Screenshot hook (tools/screenshot.gd `deploy:` shots): the phase with a unit in hand, the cursor
## where it stands: "area" = nobody in hand, "clear" = a legal place, "partial" = half the units
## placed and the next one in hand, "placed" = all placed by the game, else the nearest point
## refused with that Deployment problem.
func debug_show(kind: String) -> void:
	put_back()
	var state := _sim.state
	match kind:
		"area":
			return
		"placed":
			place_rest()
			return
	var own := DeploymentModel.units(state, _player)
	var wanted := "" if kind in ["clear", "partial"] else kind
	if kind == "partial" or wanted == "too_close":
		var count := ceili(own.size() / 2.0) if kind == "partial" else 1
		for unit in own.slice(0, count):
			var at: Variant = Deployment.nearest_valid(
				state, unit, state.deployment_places[unit.id]["position"]
			)
			if at != null:
				_sim.execute(DeployUnitCommand.new(unit.id, at, unit.facing))
				(_views[unit.id] as UnitView).set_place(
					_place.call(at), BattleCursor.yaw_of(unit.facing)
				)
		refresh_views()
	var waiting := own.filter(func(u: Unit) -> bool: return not state.is_placed(u.id))
	for unit: Unit in waiting if not waiting.is_empty() else own:
		for ring in range(5, 100):
			for i in 24:
				var p: Vector2 = unit.position + Vector2.from_angle(TAU * i / 24.0) * ring * 20.0
				if state.map.in_bounds(p) and Deployment.problem(state, unit, p) == wanted:
					pick(unit)
					_facing += 0.6
					# Not hover(): the units just deployed are still being played, input is closed.
					_cursor_point = p
					_point = p
					_has_point = true
					_mouse = _project(_place.call(p))
					_refresh_ghost()
					return
	push_error("DeploymentScreen.debug_show: no '%s' point" % kind)
