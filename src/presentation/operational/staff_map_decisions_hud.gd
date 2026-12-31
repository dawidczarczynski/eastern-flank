class_name StaffMapDecisionsHud
extends RefCounted
## The Politics tab of the ribbon (TASK-117, HUD v4: TASK-346h) behind a few calls: which decision
## and which country are chosen, the keys, the support window beside it and the command. Only
## reads the state; changes happen by commands.

signal open_changed(open: bool)
## Request support was chosen (or left): the owner gives its window the place at the left.
signal support_wanted(wanted: bool)
## The chosen decision, country or side changed: the map marks the country.
signal choice_changed
## A decision went through that no other message tells about.
signal taken(words: String)

const OPEN_KEY := KEY_H
const NUMBER_KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7]
const KEYPAD_KEYS := [KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4, KEY_KP_5, KEY_KP_6, KEY_KP_7]
const RULES_TEXT := (
	"You take one decision each turn. " + "After standing down you can not escalate for %d turns."
)

## A second Confirm this soon after the question is still the first click (a double click).
const ASK_PAUSE_MSEC := 500

## Milliseconds of now; the tests put their own clock here.
var clock := Time.get_ticks_msec
var _simulation: OperationalSimulation
var _viewer: Callable  # () -> int
var _page := StaffMapPoliticsPage.new()
var _support := StaffMapSupportWindow.new()
var _open := false
var _rows: Array[Dictionary] = []
var _chosen: StringName = &""
var _choices := {}  # StringName -> index
var _asking := false
var _asked_at := 0


func _init(simulation: OperationalSimulation, viewer: Callable) -> void:
	_simulation = simulation
	_viewer = viewer
	_page.decision_picked.connect(pick)
	_page.choice_stepped.connect(step_choice)
	_page.confirm_pressed.connect(confirm)
	_page.cancel_pressed.connect(cancel)
	_support.package_picked.connect(pick_package)
	_support.close_requested.connect(func() -> void: _support.close())


func page() -> StaffMapPoliticsPage:
	return _page


func support_window() -> StaffMapSupportWindow:
	return _support


func is_open() -> bool:
	return _open


func open() -> void:
	if _open:
		return
	_open = true
	_chosen = &""
	_choices.clear()
	_asking = false
	refresh()
	open_changed.emit(true)


## True when it was open.
func close() -> bool:
	if not _open:
		return false
	_open = false
	_asking = false
	_support.close()
	open_changed.emit(false)
	return true


func refresh() -> void:
	if not _open:
		return
	var state := _simulation.state
	var viewer: int = _viewer.call()
	_rows = StaffMapDecisionsModel.ribbon_rows(state, viewer)
	for row in _rows:
		var options: Array = row["choices"]
		if not _choices.has(row["id"]):  # the first country that can be chosen
			_choices[row["id"]] = maxi(options.find_custom(_can_be_taken), 0)
		_choices[row["id"]] = clampi(_choices[row["id"]], 0, options.size() - 1)
	if _asking and not choice().get("enabled", false):
		_asking = false
	_page.show_decisions(
		_rows,
		_chosen,
		_choices,
		_asking,
		StaffMapDecisionsModel.left(state, viewer),
		String(TranslationServer.translate(RULES_TEXT)) % state.ladder.stand_down_cooldown_turns
	)
	if _support.visible:
		_support.show_state(state, viewer, choice().get("package", &""))
	choice_changed.emit()


func _can_be_taken(option: Dictionary) -> bool:
	return option["enabled"]


## The chosen decision, &"" for none.
func chosen() -> StringName:
	return _chosen


func is_asking() -> bool:
	return _asking


## The chosen country or package of the chosen decision (StaffMapDecisionsModel.choice); {} when
## no decision is chosen.
func choice() -> Dictionary:
	return choice_of(_chosen)


func choice_of(id: StringName) -> Dictionary:
	for row in _rows:
		if row["id"] == id:
			return row["choices"][_choices.get(id, 0)]
	return {}


## The country the chosen decision is about, &"" for none.
func target_country() -> StringName:
	if not _open or _chosen == StaffMapSupportModel.DECISION:
		return &""
	return choice().get("country", &"")


func pick(id: StringName) -> void:
	if not _open or choice_of(id).is_empty():
		return
	_chosen = id
	_asking = false
	var support := id == StaffMapSupportModel.DECISION
	if support:
		_support.show_state(_simulation.state, _viewer.call(), choice().get("package", &""))
	else:
		_support.close()
	refresh()
	support_wanted.emit(support)


func pick_package(package: StringName) -> void:
	pick_choice(StaffMapSupportModel.DECISION, package)


## Chooses `country` (or a package) of decision `id`.
func pick_choice(id: StringName, country: StringName) -> void:
	for row in _rows:
		if row["id"] != id:
			continue
		for i in (row["choices"] as Array).size():
			if row["choices"][i]["country"] == country:
				_choices[id] = i
				pick(id)


func step_choice(delta: int) -> void:
	if _chosen == &"":
		return
	for row in _rows:
		if row["id"] == _chosen:  # after the last country comes the first
			var count := (row["choices"] as Array).size()
			_choices[_chosen] = posmod(int(_choices.get(_chosen, 0)) + delta, count)
	_asking = false
	refresh()


## Confirm / Enter: takes the chosen decision; one that is a danger asks once more and does not
## hear the answer for a moment.
func confirm() -> void:
	var taking := choice()
	if not _open or not taking.get("enabled", false):
		return
	if taking["danger"] and not _asking:
		_asking = true
		_asked_at = clock.call()
		refresh()
		return
	if _asking and clock.call() - _asked_at < ASK_PAUSE_MSEC:
		return
	_asking = false
	var state := _simulation.state
	var level := state.escalation_level
	var id := _chosen
	var done := _simulation.execute(StaffMapDecisionsModel.command(id, taking["country"]))
	if done and state.escalation_level == level and id != StaffMapSupportModel.DECISION:
		taken.emit(StaffMapDecisionsModel.taken_text(state, _viewer.call(), taking))
	refresh()


func cancel() -> void:
	_asking = false
	refresh()


## A key while the tab is open: 1-7 choose, left / right the country, Enter takes, Esc goes one
## step back. False when it is closed or the key is not the tab's.
func handle_key(keycode: Key) -> bool:
	if not _open:
		return false
	var number := maxi(NUMBER_KEYS.find(keycode), KEYPAD_KEYS.find(keycode)) + 1
	if number > 0:
		for row in _rows:
			if StaffMapDecisionsModel.hot_key(row["id"]) == number:
				pick(row["id"])
		return true
	match keycode:
		KEY_LEFT, KEY_RIGHT:
			if _chosen == &"":
				return false  # the map moves
			step_choice(-1 if keycode == KEY_LEFT else 1)
		KEY_ENTER, KEY_KP_ENTER:
			confirm()
		KEY_ESCAPE:
			if _asking:
				cancel()
			else:
				close()
		OPEN_KEY:
			close()
		_:
			return false
	return true
