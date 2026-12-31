class_name StaffMapContacts
extends RefCounted
## The contact view of the staff map (TASK-094a, HUD v4: TASK-346k): keeps the queue of pending
## battles from the `battle_pending` / `battle_resolved` events, rings the battle hex and shows the
## "battle begins" screen. Put aside, the screen gives way to a line that says a battle waits; its
## button or key B brings the screen back. Pure view: the debug button sends a
## ResolveBattleCommand through `execute`; Fight this battle and Resolve now are forwarded
## (`play_requested`, `auto_requested`), nothing here changes the state.

signal play_requested
signal auto_requested
signal screen_changed  ## the screen came up, went away or was put aside

const ALERT := Color("#e07c5e")
const RING_INNER := 44.0
const RING_OUTER := 56.0

var screen: StaffMapBattleBegins
var waiting: StaffMapWaitingNotice
var ring: Control
## (Vector2i) -> String: a place-based name of a hex, set by the owner; "" = use the hex number.
var place_namer: Callable

var _entries: Array[Dictionary] = []  # {attacker_id, defender_id, at}
var _shown := false
var _aside := false  # the player looks at the map
var _key := ""  # attacker>defender of the battle shown, to centre once per battle
var _setup: BattleSetup  # the first pending battle as shown
var _execute: Callable  # (OperationalCommand) -> bool
var _locate: Callable  # (Vector2i) -> Vector2 screen position of a hex


func _init(
	map_layer: CanvasLayer, hud: CanvasLayer, execute: Callable, locate: Callable, debug: bool
) -> void:
	_execute = execute
	_locate = locate
	ring = _Ring.new()
	ring.name = "ContactRing"
	ring.hide()
	map_layer.add_child(ring)
	map_layer.move_child(ring, 0)
	screen = StaffMapBattleBegins.new()
	screen.set_debug(debug)
	screen.resolve_pressed.connect(resolve_as_draw)
	screen.play_pressed.connect(func() -> void: play_requested.emit())
	screen.auto_pressed.connect(func() -> void: auto_requested.emit())
	screen.aside_pressed.connect(put_aside)
	hud.add_child(screen)
	waiting = StaffMapWaitingNotice.new("BattleWaits", "B")
	waiting.show_pressed.connect(reopen)
	hud.add_child(waiting)


## Result of a battle nobody fought: no winner, every company at its start strength.
static func draw_result(setup: BattleSetup) -> BattleResult:
	var result := BattleResult.new()
	result.winner = -1
	result.reason = &"turn_limit"
	result.turns = 0
	for company in setup.companies:
		var reported := BattleResult.Company.new()
		reported.player = company.player
		reported.unit_type = company.unit_type
		reported.ref = company.ref
		reported.strength_start = company.strength
		reported.strength_end = company.strength
		result.companies.append(reported)
	result.settle(setup)
	return result


## Keeps the queue of `battle_pending` / `battle_resolved`; other events are ignored.
func on_event(event: Dictionary) -> void:
	match event.get("type"):
		&"battle_pending":
			(
				_entries
				. append(
					{
						"attacker_id": event["attacker_id"],
						"defender_id": event["defender_id"],
						"at": event["at"],
					}
				)
			)
		&"battle_resolved":
			if not _entries.is_empty():
				_entries.pop_front()


## Rebuilds the queue from the state's pending battles (a staff map coming back from a battle
## missed their events): attacker / defender from the company refs, the defender's hex.
func sync(state: OperationalState) -> void:
	_entries.clear()
	_key = ""
	for setup in state.pending_battles:
		var ids := ContactBattle.formation_ids(setup)
		var defender := state.get_formation(ids[1])
		(
			_entries
			. append(
				{
					"attacker_id": ids[0],
					"defender_id": ids[1],
					"at": defender.coord if defender != null else Vector2i.ZERO,
				}
			)
		)


## Axial hex of the battle shown now (the defender's).
func active_hex() -> Vector2i:
	return _entries[0]["at"] if not _entries.is_empty() else Vector2i.ZERO


func pending_count() -> int:
	return _entries.size()


## A battle waits for its answer, on the screen or put aside.
func is_active() -> bool:
	return _shown


func is_screen_up() -> bool:
	return screen.visible


## Look at the map: the screen goes, the line under the time line stays.
func put_aside() -> void:
	if not _shown or _aside:
		return
	_aside = true
	_show_parts()


func reopen() -> void:
	if not _shown or not _aside:
		return
	_aside = false
	_show_parts()


## Shows or hides everything from the queue and the state. `allowed` is false while the counters
## slide or another screen is up (the battle waits). Returns true when a new battle became the
## active one, so the owner can centre the camera on its hex.
func refresh(state: OperationalState, viewer: int, allowed: bool) -> bool:
	var ready := allowed and not _entries.is_empty() and not state.pending_battles.is_empty()
	var first := _entries[0] if ready else {}
	var attacker := state.get_formation(first.get("attacker_id", &"")) if ready else null
	var defender := state.get_formation(first.get("defender_id", &"")) if ready else null
	if attacker == null or defender == null:
		ready = false
	var key := "%s>%s" % [first["attacker_id"], first["defender_id"]] if ready else ""
	var appeared := ready and key != _key
	_key = key
	_setup = state.pending_battles[0] if ready else null
	_shown = ready
	if appeared or not ready:
		_aside = false
	if ready:
		var places: Array[Vector2i] = []
		for entry in _entries:
			places.append(entry["at"])
		var model := StaffMapContactModel.build(
			state, _setup, attacker, defender, first["at"], viewer, place_namer
		)
		screen.present(model, StaffMapContactModel.queue(places, place_namer), appeared)
		var words := String(TranslationServer.translate("Battle waits: %s"))
		waiting.present(
			words % BattleNameText.place_line(place_namer, first["at"]),
			TranslationServer.translate("JOIN_SHOW")
		)
	_show_parts()
	layout()
	return appeared


func _show_parts() -> void:
	if _shown and not _aside:
		screen.appear()
	else:
		screen.hide()
	waiting.visible = _shown and _aside
	ring.visible = _shown and _aside
	screen_changed.emit()


## Puts the ring at the projected battle hex (call when the camera moved).
func layout() -> void:
	if _shown and not _entries.is_empty():
		ring.position = _locate.call(_entries[0]["at"])


## Debug button: sends the draw for the first pending battle.
func resolve_as_draw() -> bool:
	if _execute.is_null() or _setup == null:
		return false
	return _execute.call(ResolveBattleCommand.new(draw_result(_setup)))


## The dashed alert ring around the battle hex .
class _Ring:
	extends Control

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var colour := StaffMapContacts.ALERT
		var dashes := 28
		for i in dashes:
			var a := TAU * i / dashes
			draw_arc(Vector2.ZERO, RING_INNER, a, a + TAU / dashes * 0.6, 6, colour, 2.0, true)
		draw_arc(Vector2.ZERO, RING_OUTER, 0.0, TAU, 48, Color(colour, 0.5), 1.0, true)
