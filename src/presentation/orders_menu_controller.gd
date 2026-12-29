# gdlint: disable=max-public-methods
class_name OrdersMenuController
extends Node
## Input and HUD of the radial orders menu (TASK-082, docs/design/hud_v3/README.md §04), kept out
## of BattleController:
## - a RMB click (the camera rig tells a click from a drag) on an own unit opens the six-slot ring
##   (RadialRing) on it with the detail card (RingDetailCard) of the hovered order, or the unit
##   summary; the ring follows the unit's projected position every frame, kept on screen;
## - keys 1–6 and LMB on a segment trigger a slot, Esc / a click elsewhere closes; a click in the
##   hole (labelled UNIT) toggles the unit's full card (UnitPopup) in place of the summary – the
##   own unit's INFO of the target ring (TASK-089b), which the six orders replaced;
## - Move hands the unit to the normal move selection (signal), Dig in / Ambush are sent at once,
##   Blind fire / Smoke / Scoot enter the targeting mode: the map shows where it may be aimed
##   (OrdersMenuModel.targeting), LMB sends
##   the command for the very point or unit under the cursor (TASK-210), RMB / Esc cancels
##   without touching the state.
## Every command goes through GameSimulation.execute(); availability, costs and texts come from
## OrdersMenuModel. Screen projection and the viewport size are injected (tests use fakes).

## The menu opened on `unit_id` (the battle selects it).
signal opened(unit_id: int)
## Move was triggered: the battle selects the unit for the normal move selection.
signal move_requested(unit_id: int)
## The targeting mode started (`plan` = OrdersMenuModel.targeting, bar texts as translation keys) or
## ended (empty `plan`, empty texts).
signal targeting_changed(plan: Dictionary, title: String, unit_text: String, hint: String)
## An order the simulation accepted (the battle plays its cue).
signal order_issued(order: StringName)
## A click or key that could not be used: the reason text (translation key) for a toast.
signal rejected(reason: String)

var _sim: GameSimulation
var _human := 0
var _project: Callable  # (unit_id) -> Vector2 screen position, or null when not on screen
var _viewport_size: Callable  # () -> Vector2
var _input_allowed: Callable  # () -> bool
var _ring: RadialRing
var _card: RingDetailCard
var _info: UnitPopup
var _portrait_of: Callable  # (state, unit) -> Texture2D or null; empty = no portrait
var _info_pinned := false
var _model: Dictionary = {}  # OrdersMenuModel.build() of the open menu, {} = closed
## The targeting mode: {unit_id, order, plan (OrdersMenuModel.targeting)}, {} = off.
var _targeting: Dictionary = {}


## `hud_root` receives the ring and its card. `project` maps a unit id to its screen position (or
## null), `viewport_size` gives the visible viewport size; `input_allowed` () -> bool.
func setup(
	sim: GameSimulation,
	human_player: int,
	hud_root: Control,
	project: Callable,
	viewport_size: Callable,
	input_allowed: Callable,
	portrait_of := Callable()
) -> void:
	name = "OrdersMenu"
	_sim = sim
	_human = human_player
	_project = project
	_viewport_size = viewport_size
	_input_allowed = input_allowed
	_ring = RadialRing.new()
	_ring.name = "OrdersRing"
	_ring.hide()
	_ring.slot_hovered.connect(_on_slot_hovered)
	_ring.slot_pressed.connect(activate)
	_ring.dismissed.connect(close)
	_ring.center_pressed.connect(toggle_info)
	_ring.center_clickable = true
	hud_root.add_child(_ring)
	_card = RingDetailCard.new()
	_card.name = "OrdersDetailCard"
	hud_root.add_child(_card)
	_info = UnitPopup.new()
	_info.name = "OrdersUnitInfo"
	_info.hide()
	hud_root.add_child(_info)
	_portrait_of = portrait_of


func is_open() -> bool:
	return not _model.is_empty()


func is_targeting() -> bool:
	return not _targeting.is_empty()


## The unit of the open menu or of the targeting mode, else -1.
func unit_id() -> int:
	if is_open():
		return _model["unit_id"]
	if is_targeting():
		return _targeting["unit_id"]
	return -1


## What the map shows in the targeting mode (OrdersMenuModel.targeting), {} when off.
func targeting_plan() -> Dictionary:
	return _targeting.get("plan", {})


## Whether the order of the targeting mode may be aimed at metre point `point` / unit `clicked`.
func accepts(point: Vector2, clicked: Unit = null) -> bool:
	return is_targeting() and _aimed(point, clicked).validate(_sim.state) == ""


## The order of the targeting mode, &"" when off.
func targeting_order() -> StringName:
	return _targeting.get("order", &"")


## The open menu's model ({} when closed).
func model() -> Dictionary:
	return _model


func ring() -> RadialRing:
	return _ring


func card() -> RingDetailCard:
	return _card


func info() -> UnitPopup:
	return _info


## The hole of the ring: shows the unit's full card instead of the summary, or hides it again.
func toggle_info() -> void:
	if not is_open():
		return
	_info_pinned = not _info_pinned
	_refresh_card()


## Opens the menu on `unit_id` when it is a living unit of the human and input is allowed (not
## during event playback or the AI's turn). True when it opened.
func open(target_unit: int) -> bool:
	var unit := _sim.state.get_unit(target_unit)
	if unit == null or not unit.is_alive() or unit.owner_id != _human:
		return false
	if not _input_allowed.call():
		return false
	cancel_targeting()
	_model = OrdersMenuModel.build(_sim.state, _human, target_unit)
	var slots: Array[Dictionary] = []
	slots.assign(_model["slots"])
	_ring.slots = slots
	_ring.accent = UiPalette.faction_color(_sim.state, _human)
	_ring.center_text = tr("UNIT").to_upper()
	_ring.hovered = -1
	_info_pinned = false
	_ring.show()
	_ring.move_to_front()
	_card.move_to_front()
	_info.move_to_front()
	_refresh_card()
	opened.emit(target_unit)
	return true


func close() -> void:
	if not is_open():
		return
	_model = {}
	_ring.hovered = -1
	_info_pinned = false
	_ring.hide()
	_card.hide()
	_info.hide()


## Leaves the targeting mode without a command. True when it was on.
func cancel_targeting() -> bool:
	if not is_targeting():
		return false
	_targeting = {}
	targeting_changed.emit({}, "", "", "")
	return true


## Closes the menu and leaves the targeting mode (turn end, other modes).
func reset() -> void:
	close()
	cancel_targeting()


## A click that never became a camera drag at metre point `point` (Vector2, null off the map) on
## unit `clicked` (null: bare ground). Targeting mode: LMB sends the order there or tells why
## not, RMB cancels. Open menu: any click closes it; a RMB on an own unit reopens it there, a RMB on
## another unit is left to the caller (the target ring). Closed: a RMB on an own unit opens it. True
## when the click was used.
func handle_click(button: MouseButton, point: Variant, clicked: Unit) -> bool:
	if is_targeting():
		if button == MOUSE_BUTTON_RIGHT:
			cancel_targeting()
		elif button == MOUSE_BUTTON_LEFT and (point != null or clicked != null):
			fire_at(clicked.position if clicked != null else point, clicked)
		return true
	var on_own := (
		button == MOUSE_BUTTON_RIGHT
		and clicked != null
		and clicked.is_alive()
		and clicked.owner_id == _human
	)
	if is_open():
		close()
		if on_own:
			open(clicked.id)
			return true
		return not (button == MOUSE_BUTTON_RIGHT and clicked != null)
	if on_own:
		return open(clicked.id)
	return false


## Keys: Esc leaves the targeting mode or closes the menu; 1–6 trigger a slot of the open menu.
## True when the key was used.
func handle_key(keycode: Key) -> bool:
	if is_targeting():
		if keycode == KEY_ESCAPE:
			cancel_targeting()
			return true
		return false
	if not is_open():
		return false
	if keycode == KEY_ESCAPE:
		close()
		return true
	var slot := slot_for_key(keycode)
	if slot < 0:
		return false
	activate(slot)
	return true


## The slot of a number key (1–6, also on the keypad), else -1.
static func slot_for_key(keycode: Key) -> int:
	var slot: int = keycode - KEY_1
	if keycode >= KEY_KP_1 and keycode <= KEY_KP_6:
		slot = keycode - KEY_KP_1
	if slot < 0 or slot >= RadialRingGeometry.SLOT_COUNT:
		return -1
	return slot


## Triggers `slot` of the open menu: a disabled slot only shows why (hovered); Move hands over to
## the move selection; a targeted order enters the targeting mode; the others are sent now.
func activate(slot: int) -> void:
	if not is_open() or slot < 0 or slot >= (_model["slots"] as Array).size():
		return
	var data: Dictionary = _model["slots"][slot]
	if data["empty"]:
		return
	if not data["enabled"]:
		_ring.hovered = slot  # a key press shows why it is unavailable (red card, no command)
		_refresh_card()
		return
	var action: StringName = data["action"]
	var id: int = _model["unit_id"]
	close()
	if action == OrdersMenuModel.MOVE:
		move_requested.emit(id)
	elif OrdersMenuModel.is_targeted(action):
		_start_targeting(id, action)
	else:
		_send(OrdersMenuModel.command(action, id), action)


## Targeting mode: sends the order at metre point `point` when the command accepts it, else reports
## why not (its validate() reason). A shot at unit `clicked` is aimed at its middle. True when the
## order was accepted.
func fire_at(point: Vector2, clicked: Unit = null) -> bool:
	if not is_targeting():
		return false
	var action: StringName = _targeting["order"]
	var command := _aimed(point, clicked)
	var reason := command.validate(_sim.state)
	if reason != "":
		rejected.emit(OrdersMenuModel.reason_text(reason, action))
		return false
	cancel_targeting()
	return _send(command, action)


func _aimed(point: Vector2, clicked: Unit) -> Command:
	var at := clicked.position if clicked != null else point
	return OrdersMenuModel.command(_targeting["order"], _targeting["unit_id"], at)


## Keeps the ring and its card on the unit's projected position (clamped inside the viewport);
## closes the menu (and leaves the targeting mode) when the unit is gone, off screen or input
## stops being allowed.
func follow() -> void:
	if is_targeting():
		var aimer := _sim.state.get_unit(_targeting["unit_id"])
		if aimer == null or not aimer.is_alive() or not _input_allowed.call():
			cancel_targeting()
	if not is_open():
		return
	var unit := _sim.state.get_unit(_model["unit_id"])
	var screen: Variant = _project.call(_model["unit_id"])
	if screen == null or unit == null or not unit.is_alive() or not _input_allowed.call():
		close()
		return
	var viewport: Vector2 = _viewport_size.call()
	var center := RadialRingGeometry.clamp_center(screen, viewport)
	_ring.set_center(center)
	if _card.visible:
		_card.position = RadialRingGeometry.card_position(center, viewport, _card.card_size())
	if _info.visible:
		_info.position = RadialRingGeometry.card_position(center, viewport, _info.card_size())


## The ring's centre in viewport pixels.
func ring_center() -> Vector2:
	return _ring.position + _ring.size * 0.5


func _process(_delta: float) -> void:
	follow()


func _start_targeting(id: int, action: StringName) -> void:
	var plan := OrdersMenuModel.targeting(_sim.state, id, action)
	_targeting = {"unit_id": id, "order": action, "plan": plan}
	var unit := _sim.state.get_unit(id)
	targeting_changed.emit(
		plan,
		OrdersMenuModel.title(action),
		unit.definition.display_name if unit != null else "",
		OrdersMenuModel.instruction(action)
	)


func _send(command: Command, action: StringName) -> bool:
	if command == null:
		return false
	if _sim.execute(command):
		order_issued.emit(action)
		return true
	rejected.emit(OrdersMenuModel.reason_text(command.validate(_sim.state), action))
	return false


func _on_slot_hovered(_slot: int) -> void:
	_refresh_card()


## Beside the ring: the hovered order's card, else the unit's full card when the hole was
## clicked, else the unit summary.
func _refresh_card() -> void:
	if not is_open():
		return
	var slot := _ring.hovered
	_card.hide()
	_info.hide()
	if slot == -1 and _info_pinned:
		var unit := _sim.state.get_unit(_model["unit_id"])
		_info.show_model(UnitPopupModel.build(_sim.state, unit, _human))
		_info.set_portrait(_portrait_of.call(_sim.state, unit) if _portrait_of.is_valid() else null)
		_info.show()
		follow()
		return
	var detail: Dictionary = _model["summary"]
	if slot >= 0 and slot < (_model["details"] as Array).size():
		var hovered: Dictionary = _model["details"][slot]
		if not hovered.is_empty():
			detail = hovered
	_card.show_detail(detail, _ring.accent)
	follow()


## Debug only (screenshot hooks, _process is disabled there): opens the menu on `target_unit`
## with `slot` hovered (-1 = none).
func debug_open(target_unit: int, slot: int) -> void:
	reset()
	if not open(target_unit):
		return
	_ring.hovered = slot
	_refresh_card()


## Debug only (screenshot hooks): enters the targeting mode of `slot`'s order directly.
func debug_target(target_unit: int, slot: int) -> void:
	reset()
	if open(target_unit):
		var action: StringName = _model["slots"][slot]["action"]
		close()
		_start_targeting(target_unit, action)
