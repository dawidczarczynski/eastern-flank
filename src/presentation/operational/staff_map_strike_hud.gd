# gdlint: disable=max-public-methods
class_name StaffMapStrikeHud
extends RefCounted
## The strike mode of the staff map (TASK-097b, GDD "Deep strikes") behind a few calls so StaffMap
## stays small: opens / closes the mode (key S, the Strikes tab, Esc), keeps the picked weapon
## and salvo (StaffMapStrikePage in the ribbon), shows which targets can be struck and the words
## beside the one pointed at or chosen (StaffMapAimBlock, HUD v4, TASK-346h) and issues the commands
## (`StrikeCommand`, and `EscalateCommand` first for raise-and-strike) through the simulation; it
## also feeds the strike trail (arcs, bursts, interception marks) from the events. It only reads the
## state; every change goes through a command (rule 3).

signal open_changed(open: bool)
## The words beside a target came, went or moved: the place names give way.
signal aim_moved
## The strike mode is open with a weapon picked (the staff map then shows the air defence cover).
signal cover_wanted_changed(wanted: bool)

## Events that may follow `strike_resolved` within its command (the report keeps collecting).
const TAIL_EVENTS: Array[StringName] = [
	&"installation_changed",
	&"installation_suppressed",
	&"formation_damaged",
	&"formation_destroyed",
	&"sanctuary_breached",
	&"escalation_changed",
	&"country_stance_changed",
	&"casus_belli_gained",
	&"operation_ended",
]
## Escalation causes of a strike itself (a decision or calm decay is another command).
const STRIKE_CAUSES: Array[StringName] = [&"sanctuary_breach", &"urban_strike"]

var _simulation: OperationalSimulation
var _palette: StaffMapPalette
var _viewer: Callable  # () -> int
var _toast: Callable  # (message: String, colour: Color)
var _page := StaffMapStrikePage.new()
var _aim := StaffMapAimBlock.new()
var _layer: StaffMapStrikeLayer
var _trail := StaffMapStrikeTrail.new()
var _open := false
var _means: StringName = &""
var _salvo := 1
var _hovered: StringName = &""
var _chosen: StringName = &""  # the target Launch strikes
var _clear := Rect2(0, 0, 1280, 720)  # where the words beside a target may stand
var _taken: Array[Rect2] = []  # symbols and goals the words beside a target keep clear of
var _cover_wanted := false
var _last_reject := ""
var _reports: StaffMapStrikeReports
var _pending := {}  # the strike_resolved being completed by the events of its command
var _stock_event := {}
var _launched := {}
var _reported_seq := 0  # the trail's strike sequence when the last report was made
var _names := {}  # formation id -> {name, max}: a destroyed formation is gone from the state


func _init(
	simulation: OperationalSimulation,
	palette: StaffMapPalette,
	hud: CanvasLayer,
	map_layer: Node,
	screen_of_hex: Callable,
	viewer: Callable,
	toast: Callable
) -> void:
	_simulation = simulation
	_palette = palette
	_viewer = viewer
	_toast = toast
	_page.weapon_picked.connect(pick_means)
	_page.salvo_stepped.connect(step_salvo)
	_aim.launch_pressed.connect(confirm)
	_aim.cancel_pressed.connect(cancel)
	hud.add_child(_aim)
	_reports = StaffMapStrikeReports.new()
	_reports.attach(hud)
	_layer = StaffMapStrikeLayer.new()
	_layer.setup(palette, screen_of_hex, _trail)
	map_layer.add_child(_layer)
	simulation.command_rejected.connect(_on_rejected)
	_snapshot_names()


func page() -> StaffMapStrikePage:
	return _page


func aim_block() -> StaffMapAimBlock:
	return _aim


func reports() -> StaffMapStrikeReports:
	return _reports


func layer() -> StaffMapStrikeLayer:
	return _layer


func trail() -> StaffMapStrikeTrail:
	return _trail


func is_open() -> bool:
	return _open


## True while the mode is open with a weapon picked: the air defence cover is wanted on the map.
func wants_cover() -> bool:
	return _open and _means != &""


func _sync_cover() -> void:
	var wanted := wants_cover()
	if wanted != _cover_wanted:
		_cover_wanted = wanted
		cover_wanted_changed.emit(wanted)


func picked_means() -> StringName:
	return _means


func salvo() -> int:
	return _salvo


## True while a target is chosen: Launch strikes it.
func is_confirming() -> bool:
	return _chosen != &""


## S / the Strikes tab: opens the mode with the first weapon that can be used, or closes it. When
## it cannot open (not the viewer's turn, battle pending, operation over) a toast says why.
## Returns whether it is open afterwards.
func toggle() -> bool:
	if _open:
		close()
		return false
	var problem := StaffMapStrike.open_problem(_simulation.state, _viewer.call())
	if problem != "":
		_toast.call(StaffMapStrike.problem_text(problem), _palette.ui_alert)
		return false
	_open = true
	_means = _first_weapon()
	_salvo = 1
	_hovered = &""
	_chosen = &""
	refresh()
	open_changed.emit(true)
	_sync_cover()
	return true


## The side's first weapon with stock (the list puts them first); &"" when it has no weapon.
func _first_weapon() -> StringName:
	var list := StaffMapStrike.means_list(_simulation.state, _viewer.call())
	return list[0]["id"] if not list.is_empty() else &""


## Closes the mode; true when it was open.
func close() -> bool:
	var was_open := _open
	_open = false
	_chosen = &""
	_hovered = &""
	_sync_cursor()
	_layer.set_targets([] as Array[Dictionary], _viewer.call())
	_show_aim()
	_sync_cover()
	if was_open:
		open_changed.emit(false)
	return was_open


## A weapon with none left can be picked too: it says why it can not be used.
func pick_means(id: StringName) -> void:
	var means: StrikeMeansDefinition = _simulation.state.strike_means.get(id)
	if not _open or means == null or not means.usable_by(_viewer.call()):
		return
	_means = id
	refresh()
	_sync_cover()


## The salvo: 1 .. the largest one of the picked weapon.
func set_salvo(count: int) -> void:
	if _means == &"":
		return
	_salvo = count
	refresh()


func step_salvo(delta: int) -> void:
	set_salvo(_salvo + delta)


## Re-reads the state (after every event): closes the mode when it cannot stay open, clamps the
## salvo to the stock, drops a chosen target that can no longer be struck and updates the ribbon,
## the words beside the target and the corners.
func refresh() -> void:
	if not _open:
		return
	var state := _simulation.state
	var viewer: int = _viewer.call()
	if StaffMapStrike.open_problem(state, viewer) != "":
		close()
		return
	var limit := StaffMapStrike.salvo_max(state, viewer, _means)
	_salvo = clampi(_salvo, 1, maxi(limit, 1))
	if _chosen != &"" and not aim_model(_chosen)["ok"]:
		_chosen = &""
	_sync_cursor()
	_page.show_weapons(
		StaffMapStrike.means_list(state, viewer),
		_means,
		_salvo,
		limit,
		state.strikes_left,
		viewer == 0
	)
	_layer.set_targets(_target_marks(), viewer)
	_show_aim()


## Where the words beside a target stand, for the place names to keep clear of.
func covered_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if _aim.visible:
		rects.append(_aim.get_global_rect())
	return rects


## StaffMapStrikeAim.build of `target_id` for the picked weapon and salvo.
func aim_model(target_id: StringName) -> Dictionary:
	return StaffMapStrikeAim.build(_simulation.state, _viewer.call(), target_id, _means, _salvo)


## The words and the planned flight for the chosen target, else the one pointed at.
func _show_aim() -> void:
	var target := _shown_target()
	if target.is_empty():
		_aim.hide()
		_layer.set_aim({})
		aim_moved.emit()
		return
	var state := _simulation.state
	var viewer: int = _viewer.call()
	var model := aim_model(target["id"])
	_aim.present(model, _chosen != &"")
	if not model["ok"] and model["code"] != "out_of_range":
		_layer.set_aim({})  # nothing can fly
		_place_aim()
		return
	var means: StrikeMeansDefinition = state.strike_means[_means]
	var coord: Vector2i = target["coord"]
	var from := (
		StrikeLaunch.origin(state, viewer, coord)
		if model["code"] == "out_of_range"
		else StrikeRules.launch_origin(state, viewer, _means, coord)
	)
	(
		_layer
		. set_aim(
			{
				"from": from,
				"target": _mark(target, &""),
				"range_hexes": means.range_hexes,
				"ok": model["ok"],
			}
		)
	)
	_place_aim()


func _shown_target() -> Dictionary:
	var id := _chosen if _chosen != &"" else _hovered
	if not _open or _means == &"" or id == &"":
		return {}
	return StrikeRules.find_target(_simulation.state, _viewer.call(), id)


## Beside the target, clear of the symbols.
func _place_aim() -> void:
	var target := _shown_target()
	if _aim.visible and not target.is_empty():
		var taken := _taken.duplicate()
		taken.append_array(_layer.aim_rects())
		_aim.place(_layer.target_box(_mark(target, &"")).get_center(), _clear, taken)
		aim_moved.emit()


## The target a click / hover points at: the enemy formation of a counter, the enemy installation
## of a marker, else the first enemy target on the hex; &"" for none.
func target_at(counter_id: StringName, marker_id: StringName, hex: Vector2i) -> StringName:
	var player: int = _viewer.call()
	var state := _simulation.state
	for id: StringName in [counter_id, marker_id]:
		if id != &"" and not StrikeRules.find_target(state, player, id).is_empty():
			return id
	for target in StrikeRules.targets(state, player):
		if target["coord"] == hex:
			return target["id"]
	return &""


## A click on the map while the mode is open (the caller found the target under the cursor, &""
## for none): chooses the target, or says why it can not be struck; beside a target it lets the
## chosen one go. Always consumes the click; true when the mode is open.
func click(target_id: StringName) -> bool:
	if not _open:
		return false
	if target_id == &"" or _means == &"":
		cancel()
		return true
	var model := aim_model(target_id)
	if model["ok"]:
		_chosen = target_id
	else:
		_chosen = &""
		_toast.call(model["reason"], _palette.ui_alert)
	refresh()
	return true


## Launch: raise-and-strike executes Escalate first, then the strike. A rejection is told by the
## map's message; a strike rejected after a successful Escalate says that the
## level was raised. A strike that went through closes the mode (S opens it again); a rejected
## one keeps it open.
func confirm() -> void:
	if _chosen == &"":
		return
	var target := _chosen
	var raised: bool = _aim.model().get("raise", false)  # what the player read
	_chosen = &""
	var ok := true
	if raised:
		ok = _simulation.execute(EscalateCommand.new())
	var struck := false
	if ok:
		_last_reject = ""
		struck = _simulation.execute(StrikeCommand.new(_means, target, _salvo))
		if not struck and raised:
			_toast.call(StaffMapStrike.failed_after_raise_text(_last_reject), _palette.ui_alert)
	flush_report()
	if struck:
		close()
		return
	refresh()


## Cancel / Esc while a target is chosen: back to the mode.
func cancel() -> void:
	_chosen = &""
	refresh()


## A key for the result report (J, Enter, Esc, ◂ ▸); false when it is not for the report.
func handle_report_key(keycode: Key) -> bool:
	return _reports.handle_key(keycode)


## Per frame: completes a pending report, runs the report timers (nothing while idle) and keeps the
## words beside the target, whose symbol may still slide.
func tick(delta: float) -> void:
	var target := _shown_target() if _aim.visible else {}
	if not target.is_empty():
		_aim.follow(_layer.target_box(_mark(target, &"")).get_center())
	if not _pending.is_empty():
		flush_report()
	_reports.tick(delta)


## Turns the collected strike (and what its command caused) into a report card.
func flush_report() -> void:
	if _pending.is_empty():
		return
	var event := _pending
	_pending = {}
	_reports.add(StaffMapStrikeText.report_model(_simulation.state, event, _trail), _reveal_delay())
	_snapshot_names()


## A key while the mode is open: Esc lets the chosen target go, then leaves the mode; Enter
## launches. False when the key is not used.
func handle_key(keycode: Key) -> bool:
	if not _open:
		return false
	if keycode == KEY_ESCAPE:
		if is_confirming():
			cancel()
		else:
			close()
		return true
	if keycode in [KEY_ENTER, KEY_KP_ENTER] and is_confirming():
		confirm()
		return true
	return false


## The hovered target (from the map).
func set_hover(target_id: StringName) -> void:
	if target_id == _hovered:
		return
	_hovered = target_id
	_sync_cursor()
	if _open:
		_layer.set_targets(_target_marks(), _viewer.call())
		_show_aim()


## True when the hovered target can be picked now (legal, or legal once confirmed): the cursor
## then turns into the crosshair.
func aiming() -> bool:
	if not _open or _means == &"" or _hovered == &"":
		return false
	return aim_model(_hovered)["ok"]


func _sync_cursor() -> void:
	CrosshairCursor.set_active(aiming())


func _exit_tree() -> void:
	CrosshairCursor.set_active(false)


## True when `point` (screen) is on a button beside the target or on the report.
func covers(point: Vector2) -> bool:
	return _aim.covers(point) or _reports.covers(point)


## Camera moved or the window resized: redraw the layer and place the words and the report; `clear`
## = the part of the screen the words beside a target may use.
func layout(viewport: Vector2, clear: Rect2, taken: Array[Rect2]) -> void:
	_clear = clear
	_taken = taken
	_layer.layout()
	_reports.layout(viewport)
	_place_aim()


## Feeds the trail and the result report; call it for every operational event.
func on_event(event: Dictionary) -> void:
	var state := _simulation.state
	_collect_report(event)
	if _trail.on_event(state, _viewer.call(), event):
		_layer.layout()
	match event.get("type"):
		&"operational_turn_started", &"operational_turn_ended", &"operation_ended":
			refresh()
	if event.get("type") == &"operational_turn_started":
		if int(event.get("player", -1)) == _viewer.call():
			_snapshot_names()
		else:
			_reports.clear()  # the enemy's turn starts: old reports go, its own strikes follow
	if _open and event.get("type") in [&"strike_stock_changed", &"installation_changed"]:
		refresh()


## Gathers a strike for its report: the stock change and the launch come first, `strike_resolved`
## opens the report, the escalation events of the same command complete it.
func _collect_report(event: Dictionary) -> void:
	var type: StringName = event.get("type", &"")
	match type:
		&"strike_stock_changed":
			if event.get("source") == &"strike":
				_stock_event = event
		&"strike_launched":
			_launched = event
		&"strike_resolved":
			flush_report()
			_pending = event.duplicate()
			_pending["viewer"] = _viewer.call()
			_pending["escalation"] = []
			if _launched.get("target") == event["target"]:
				_pending["coord"] = _launched["coord"]
			var after := _stock_event.get("total", -1) as int
			if _stock_event.get("player") == event["player"] and after >= 0:
				_pending["stock_after"] = after
				_pending["stock_before"] = after - int(_stock_event["count"])
			if _names.has(event["target"]):
				_pending["target_name"] = _names[event["target"]]["name"]
				_pending["target_max"] = _names[event["target"]]["max"]
		_:
			if _pending.is_empty():
				return
			if type == &"escalation_changed" and not event.get("cause") in STRIKE_CAUSES:
				flush_report()
			elif type == &"escalation_changed" or type == &"operation_ended":
				_pending["escalation"].append(event)
			elif type == &"installation_suppressed":
				if event.get("id") == _pending.get("target"):
					_pending["suppression"] = event
			elif not type in TAIL_EVENTS:
				flush_report()


## The card waits until the strike's last impact was seen on the map (TASK-147); a strike the
## trail did not draw (fog) uses the default delay.
func _reveal_delay() -> float:
	var delay := StaffMapStrikeReports.REVEAL_DELAY
	if _trail.strike_sequence() > _reported_seq:
		_reported_seq = _trail.strike_sequence()
		delay = _trail.seconds_to_last_impact() + StaffMapStrikeReports.IMPACT_REVEAL_SECONDS
	return delay


func _snapshot_names() -> void:
	_names.clear()
	for formation in _simulation.state.formations:
		_names[formation.id] = {
			"name": TranslationServer.translate(formation.display_name),
			"max": formation.max_strength(),
		}


## The corners of every enemy target for the picked weapon.
func _target_marks() -> Array[Dictionary]:
	var marks: Array[Dictionary] = []
	if _means == &"":
		return marks
	var state := _simulation.state
	var player: int = _viewer.call()
	var usable := StrikeRules.stock(state, player, _means) > 0 and state.strikes_left > 0
	for target in StrikeRules.targets(state, player):
		var view := StaffMapStrike.target_view(state, player, target["id"], _means)
		var status := &"illegal"
		if usable and view["legal"]:
			status = &"legal"
		elif usable and view["conditional"]:
			status = &"conditional"
		marks.append(_mark(target, status))
	return marks


func _mark(target: Dictionary, status: StringName) -> Dictionary:
	return {
		"id": target["id"],
		"coord": target["coord"],
		"installation": target["kind"] == &"installation",
		"status": status,
		"hovered": target["id"] == _hovered or target["id"] == _chosen,
	}


func _on_rejected(command: OperationalCommand, reason: String) -> void:
	if command is StrikeCommand:
		_last_reject = reason
