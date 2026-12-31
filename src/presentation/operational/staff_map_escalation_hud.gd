class_name StaffMapEscalationHud
extends RefCounted
## Everything about the escalation ladder on the staff map (TASK-115) behind a few calls, so
## StaffMap stays small: the toast of every change (with who joined at Regional
## war) and the end notice. Only reads the state / events; the chip lives in the turn bar.

signal menu_requested
signal screen_changed  ## the end of the campaign came up or was put aside

var _simulation: OperationalSimulation
var _palette: StaffMapPalette
var _toast: Callable  # (message: String, colour: Color)
var _viewer := Callable()  # () -> int, the human's player
var _end: StaffMapEndNotice
var _over: StaffMapWaitingNotice  # while the player looks at the map after the end
var _ended := {}  # the operation_ended event
var _changed_text := ""
var _changed_colour := Color.WHITE
var _joined: Array[String] = []


func _init(
	simulation: OperationalSimulation,
	palette: StaffMapPalette,
	hud: CanvasLayer,
	toast: Callable,
	viewer := Callable()
) -> void:
	_simulation = simulation
	_palette = palette
	_toast = toast
	_viewer = viewer
	_end = StaffMapEndNotice.new()
	_end.menu_pressed.connect(func() -> void: menu_requested.emit())
	_end.aside_pressed.connect(put_aside)
	hud.add_child(_end)
	_over = StaffMapWaitingNotice.new("WarIsOver", "Enter")
	_over.show_pressed.connect(reopen)
	hud.add_child(_over)
	# A resumed operation may already be over.
	if not simulation.state.result.is_empty():
		_show_end(_ended_event(simulation.state))


func end_notice() -> StaffMapEndNotice:
	return _end


## The line that brings the end of the campaign back.
func over_notice() -> StaffMapWaitingNotice:
	return _over


## Look at the map: the end gives way to a line under the time line.
func put_aside() -> void:
	if not _end.visible or _end.is_nuclear():
		return
	_end.hide()
	_show_over_line()
	screen_changed.emit()


func reopen() -> void:
	if _over.visible:
		_over.hide()
		_show_end(_ended)


## Another viewer or language: the words change, what is open stays open.
func refresh() -> void:
	if _end.visible:
		_show_end(_ended)
	elif _over.visible:
		_show_over_line()


func _show_over_line() -> void:
	var headline := StaffMapEndModel.headline(_simulation.state, _ended, _viewer_now())
	_over.present(
		"%s %s." % [TranslationServer.translate("The war is over."), headline],
		TranslationServer.translate("Show the result")
	)


func _viewer_now() -> int:
	return _viewer.call() if _viewer.is_valid() else 0


## Reacts to one operational event: a toast per change, the joiners, the end notice.
func on_event(event: Dictionary) -> void:
	var state := _simulation.state
	match event.get("type"):
		&"escalation_changed":
			_joined.clear()
			_changed_text = StaffMapEscalation.change_text(state, event)
			var level: int = event["level"]
			_changed_colour = (
				_palette.ui_alert
				if level > int(event["previous"])
				else StaffMapEscalation.CALM_COLOUR
			)
			_toast.call(_changed_text, _changed_colour)
		&"country_stance_changed":
			if event.get("cause") == &"ladder" and event.get("stance") != &"neutral":
				var definition := CountryDefinition.find(StringName(event["country"]))
				if definition != null:
					_joined.append(TranslationServer.translate(definition.display_name))
					var text := (
						"%s · %s"
						% [
							_changed_text,
							TranslationServer.translate("joins: %s") % ", ".join(_joined)
						]
					)
					_toast.call(text, _changed_colour)
		&"operation_ended":
			_show_end(event)
			if event.get("reason") == &"nuclear_use":
				_end.play()  # grey, black, then the notice


func _show_end(event: Dictionary) -> void:
	_ended = event
	var state := _simulation.state
	var viewer := _viewer_now()
	var headline := StaffMapEndModel.headline(state, event, viewer)
	if event.get("reason") == &"nuclear_use":
		_end.present_nuclear(headline, StaffMapEscalation.end_lines(state, event))
	else:
		var lines: Array[String] = [
			StaffMapEndModel.reason_line(state, event, viewer),
			StaffMapEndModel.detail_line(state, event, viewer)
		]
		_end.present_result(
			headline, lines, StaffMapEndModel.table_rows(state, event, viewer), viewer != 0
		)
	screen_changed.emit()


static func _ended_event(state: OperationalState) -> Dictionary:
	return {
		"winner": state.result.get("winner", -1),
		"by": state.result.get("by", 0),
		"reason": state.result.get("reason", &""),
	}
