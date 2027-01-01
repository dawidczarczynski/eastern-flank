class_name StaffMapOrderRing
extends RefCounted
## Order ring of the staff map: the arc of orders (StaffMapOrderArc) opened on a hex by a right
## click with an own formation selected. Slots come from StaffMapOrderRingModel (slot 5 INFO shows
## the facts, TASK-151); choosing a slot builds IssueOrderCommand / CancelOrderCommand and hands it
## to `execute` (the staff map's simulation). The arc follows the hex through pan / zoom / tilt
## (`follow`) and stays on screen. Keys 1-4 pick a slot, Esc closes.

## A slot was accepted by the simulation: `action` is a posture id or &"cancel".
signal ordered(action: StringName)
## INFO was chosen (slot 5 / key I): show the facts of that formation (TASK-151).
signal info_requested(formation_id: StringName)
signal closed
signal opened

var _ring := StaffMapOrderArc.new()
var _model: Dictionary = {}  # StaffMapOrderRingModel.build() of the open ring, {} = closed
var _execute: Callable  # (OperationalCommand) -> bool
var _screen_of_hex: Callable  # (Vector2i) -> Vector2
var _still_valid: Callable  # (StringName) -> bool: may that formation still be ordered?
var _clear: Callable  # () -> Rect2: screen part no bar / window covers


func _init(
	parent: Node, execute: Callable, screen_of_hex: Callable, still_valid: Callable, clear: Callable
) -> void:
	_execute = execute
	_screen_of_hex = screen_of_hex
	_still_valid = still_valid
	_clear = clear
	_ring.name = "OrderRing"
	_ring.hide()
	_ring.slot_hovered.connect(func(_slot: int) -> void: follow())
	_ring.slot_pressed.connect(activate)
	_ring.dismissed.connect(close)
	parent.add_child(_ring)


func is_open() -> bool:
	return not _model.is_empty()


## True for a ring opened on a counter (only CANCEL ORDER and INFO), false for a hex ring.
func is_on_counter() -> bool:
	return is_open() and _model.get("on_counter", false)


func hex() -> Vector2i:
	return _model["hex"] if is_open() else StaffMapRoutePreview.OFF


func formation_id() -> StringName:
	return _model["formation_id"] if is_open() else &""


func ring() -> StaffMapOrderArc:
	return _ring


## Slots of the open ring (HudOrderArc format); empty when closed.
func slots() -> Array[Dictionary]:
	return _ring.slots


## The posture of the hovered slot, &"" for none / CANCEL.
func hovered_posture() -> StringName:
	var slot := _ring.hovered
	if not is_open() or slot < 0 or slot >= OperationalPosture.NAMES.size():
		return &""
	return _model["slots"][slot]["action"]


## Opens the ring on `hex` for `formation`. `info_id` = the
## formation INFO is about when it is not `formation` (the hostile counter the ring was opened on).
func open(
	state: OperationalState,
	formation: Formation,
	hex_coord: Vector2i,
	on_counter := false,
	info_id := &""
) -> void:
	_model = StaffMapOrderRingModel.build(state, formation, hex_coord, on_counter)
	_model["info_id"] = info_id  # &"" = INFO is about the ordered formation itself
	var slots: Array[Dictionary] = []
	slots.assign(_model["slots"])
	_ring.slots = slots
	_ring.hovered = -1
	_ring.show()
	_ring.move_to_front()
	follow()
	opened.emit()


func close() -> void:
	if not is_open():
		return
	_model = {}
	_ring.hovered = -1
	_ring.hide()
	closed.emit()


## Keys while the ring is open: Esc closes, I = INFO, 1-6 pick a slot. Returns true when used.
func handle_key(keycode: Key) -> bool:
	if not is_open():
		return false
	if keycode == KEY_ESCAPE:
		close()
		return true
	if keycode == KEY_I:
		activate(StaffMapOrderRingModel.SLOT_INFO)
		return true
	var slot: int = keycode - KEY_1
	if keycode >= KEY_KP_1:
		slot = keycode - KEY_KP_1
	if slot < 0 or slot >= HudOrderArc.SLOT_COUNT:
		return false
	activate(slot)
	return true


## Picks `slot`: an enabled one gives the order and closes the ring, a disabled one shows its
## reason beside it (also for a key press), an empty one does nothing.
func activate(slot: int) -> void:
	if not is_open() or slot < 0 or slot >= (_model["slots"] as Array).size():
		return
	var data: Dictionary = _model["slots"][slot]
	if data["empty"]:
		return
	if not data["enabled"]:
		_ring.hovered = slot
		follow()
		return
	var action: StringName = data["action"]
	if action == StaffMapOrderRingModel.INFO:
		var id: StringName = _model["formation_id"]
		if _model.get("info_id", &"") != &"":
			id = _model["info_id"]
		close()
		info_requested.emit(id)
		return
	var command: OperationalCommand
	if action == StaffMapOrderRingModel.CANCEL:
		command = CancelOrderCommand.new(_model["formation_id"])
	else:
		command = IssueOrderCommand.new(_model["formation_id"], _model["hex"], action)
	close()
	if _execute.call(command):
		ordered.emit(action)


## Keeps the arc at its hex, fully on screen; closes it when its formation may no longer be ordered.
func follow() -> void:
	if not is_open():
		return
	if not _still_valid.call(_model["formation_id"]):
		close()
		return
	_ring.place(_screen_of_hex.call(_model["hex"]), _clear.call())
