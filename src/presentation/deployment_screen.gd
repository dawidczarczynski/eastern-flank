class_name DeploymentScreen
extends Node
## The deployment phase before turn 1 (TASK-210, docs/design/hud_v3/README.md §10, variant A "pick
## on the map"), kept out of BattleController: the area on the ground and the minimap, picking an
## own unit (click or Tab), its ghost at the cursor with the verdict in words, turning it by
## dragging, and START BATTLE. Every change goes through GameSimulation.execute()
## (DeployUnitCommand, ResetDeploymentCommand, EndDeploymentCommand); Deployment decides what is
## legal. The enemy is hidden meanwhile: BattleController conceals its views and marks, this screen
## shows nothing of it.

const PROMPT := "Click to place, hold and drag to turn"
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
var _close_menu: Callable  # () -> bool: closed the open menu, which uses up the click
var _area: DeploymentAreaView
var _marks := DeploymentMarks.new()
var _tag := PlacementTag.new()
var _active := false
var _picked := -1
var _point := Vector2.ZERO  # where the ghost stands
var _facing := 0.0
var _legal := false
var _holding := false  # the left button is down on a legal place: dragging turns the unit
var _press := Vector2.ZERO  # where it went down (screen)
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
	open: Callable,
	close_menu: Callable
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
	_close_menu = close_menu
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
	var colour := UiPalette.faction_color(_sim.state, _player)
	_area = DeploymentAreaView.new()
	add_child(_area)
	_area.show_area(area, colour, _place)
	var outline := PackedVector2Array()
	for p in area.outline():
		var world: Vector3 = world_of.call(p)
		outline.append(Vector2(world.x, world.z))
	_hud.minimap().set_outline(outline, colour)
	_refresh_hud()


## The phase is over (deployment_ended): the area fades out, the HUD is the battle's again.
func finish() -> void:
	if not _active:
		return
	_unpick()
	_active = false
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


## Tab = the next unit, Enter = start, Esc = put the picked unit back. True when the key was used.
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


## A click that was no camera drag: LMB on an own unit picks it, RMB puts the picked one back.
func handle_click(button: MouseButton, clicked: Unit) -> void:
	if button == MOUSE_BUTTON_RIGHT:
		put_back()
	elif clicked != null:
		pick(clicked)


## Takes `unit` (an own one) up; one already picked goes back first.
func pick(unit: Unit) -> void:
	if not _active or unit.owner_id != _player or not _views.has(unit.id):
		return
	put_back()
	_picked = unit.id
	_point = unit.position
	_facing = unit.facing
	_rig.left_is_tool = true
	var words := PackedStringArray(
		[tr("Deploy"), tr(unit.definition.display_name), tr(PROMPT), tr("Esc back")]
	)
	_hud.show_prompt(BattleOrdersModel.JOIN.join(words))
	_refresh_ghost()
	_refresh_hud()


## The next own unit; the camera goes to it.
func pick_next() -> void:
	var unit := DeploymentModel.next_unit(_sim.state, _player, _picked)
	if unit == null:
		return
	pick(unit)
	var at: Vector3 = _place.call(unit.position)
	_rig.ease_to(Vector2(at.x, at.z))
	_mouse = _project(at)


## The picked unit returns to where it stood. False when none was picked.
func put_back() -> bool:
	if _picked < 0:
		return false
	_unpick()
	return true


## All own units back to the places of the setup.
func reset() -> void:
	put_back()
	_sim.execute(ResetDeploymentCommand.new())


## START BATTLE.
func start() -> void:
	put_back()
	_sim.execute(EndDeploymentCommand.new())


## The cursor is at `mouse` over metre point `point` (null off the map): the ghost follows, or turns
## to it while the button is held.
func hover(point: Variant, mouse: Vector2) -> void:
	if _picked < 0 or point == null or not _open.call():
		return
	_mouse = mouse
	if _holding:
		if CameraMath.is_drag(_press, mouse) and _point.distance_to(point) > 1.0:
			_facing = TacticalSpace.facing_of(_point, point)
	else:
		_point = point
	_refresh_ghost()


func _process(delta: float) -> void:
	if not _active:
		return
	# A release eaten by a HUD control: the unit is placed as it stands.
	if _holding and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_on_released(_mouse)
	if _picked >= 0:
		_marks.queue_redraw()  # the camera may have moved
		_shake = maxf(0.0, _shake - delta)
		_place_tag()


func _on_pressed(at: Vector2) -> void:
	if _picked < 0 or _close_menu.call() or not _open.call():
		return
	var under: Dictionary = _pick.call(at)
	var other := _other_unit(under)
	if other != null:
		pick(other)
		return
	hover(under["point"], at)
	if not _legal:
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
	return unit if unit != null and unit.owner_id == _player and unit.id != _picked else null


func _on_released(_at: Vector2) -> void:
	if not _holding:
		return
	_holding = false
	var command := DeployUnitCommand.new(_picked, _point, _facing)
	_unpick()
	_sim.execute(command)


func _unpick() -> void:
	if _picked < 0:
		return
	var unit := _sim.state.get_unit(_picked)
	var view: UnitView = _views.get(_picked)
	_picked = -1
	_holding = false
	_shake = 0.0
	_rig.left_is_tool = false
	if view != null and unit != null:
		view.set_ghost(false)
		view.set_place(_place.call(unit.position), BattleCursor.yaw_of(unit.facing))
	_marks.clear()
	_tag.hide()
	_hud.show_prompt("")
	_refresh_hud()


func _refresh_ghost() -> void:
	var unit := _sim.state.get_unit(_picked)
	var verdict := DeploymentModel.tag(_sim.state, unit, _point)
	_legal = verdict["ok"]
	var colour := UiPalette.faction_color(_sim.state, _player)
	var view: UnitView = _views[_picked]
	view.set_ghost(true, Color(0, 0, 0, 0) if _legal else Color(UiPalette.HP_LOW, 0.45))
	view.set_place(_place.call(_point), BattleCursor.yaw_of(_facing))
	_marks.show_ghost(
		unit.position, unit.facing, _point, _facing, _sim.state.radius_of(unit), _legal, colour
	)
	_tag.show_status(
		_legal, tr(verdict["title"] as String), DeploymentModel.detail_text(verdict, tr)
	)
	_tag.show()
	_place_tag()


func _place_tag() -> void:
	if not is_inside_tree():  # headless tests
		return
	var viewport := get_viewport().get_visible_rect().size
	var at := PlacementTag.placement(_mouse, viewport, _tag.tag_size())
	at.x += sin(_shake / SHAKE_SECONDS * TAU * SHAKE_WAVES) * SHAKE_PX
	_tag.position = at.round()
	_tag.visible = get_viewport().gui_get_hovered_control() == null


func _refresh_hud() -> void:
	if _active:
		_hud.set_deployment(DeploymentModel.hud_view(_sim.state, _player, _picked))


func _project(point: Vector3) -> Vector2:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or camera.is_position_behind(point):
		return Vector2.INF
	return camera.unproject_position(point)


## Screenshot hook (tools/screenshot.gd `deploy:` shots): the phase with a unit in hand, the cursor
## where it stands: "area" = nobody picked, "clear" = a legal place, else the nearest point refused
## with that Deployment problem.
func debug_show(kind: String) -> void:
	put_back()
	if kind == "area":
		return
	var state := _sim.state
	var wanted := "" if kind == "clear" else kind
	for unit in DeploymentModel.units(state, _player):
		for ring in range(5, 100):
			for i in 24:
				var p := unit.position + Vector2.from_angle(TAU * i / 24.0) * ring * 20.0
				if state.map.in_bounds(p) and Deployment.problem(state, unit, p) == wanted:
					pick(unit)
					_facing += 0.6
					hover(p, _project(_place.call(p)))
					return
	push_error("DeploymentScreen.debug_show: no '%s' point" % kind)
