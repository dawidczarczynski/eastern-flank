class_name StaffMapSupportWindow
extends StaffMapWindow
## Outside support beside the Politics tab (TASK-121, HUD v4: TASK-346h; no mock-up of its own,
## built like docs/design/hud_v4/map_windows.html): who can help, what each package brings and
## asks for, and what the other bloc has requested. A click on a package chooses it in the ribbon.
## Shows StaffMapSupportModel.

signal package_picked(package: StringName)

const GLASS_WIDTH := 340.0
const INNER := GLASS_WIDTH - 24.0

var _column := VBoxContainer.new()
var _packages := {}  # StringName -> HudRowButton


func _init() -> void:
	super()
	name = "SupportWindow"
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override(&"separation", 1)
	add_child(_column)
	use_glass(GLASS_WIDTH)


## `chosen`: the package whose facts are shown.
func show_state(state: OperationalState, viewer: int, chosen: StringName) -> void:
	tab_text = tr("Support from abroad")
	_packages.clear()
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	var supporters := StaffMapSupportModel.supporters(state, viewer)
	if supporters.is_empty():
		_words(tr("No supporter can help this side."), HudColors.SOFT)
	for supporter in supporters:
		_column.add_child(HudRow.new(supporter["name"], supporter["status_text"]))
		for package: Dictionary in supporter["packages"]:
			_add_package(package, package["package"] == chosen)
	var requests := StaffMapSupportModel.other_bloc(state, viewer)
	_gap()
	if requests.is_empty():
		_words(tr("The other bloc has requested no support."), HudColors.SOFT)
	for request in requests:
		_words("%s, %s" % [request["text"], request["turns_text"]], HudColors.WARN_TEXT)
		for answer: Dictionary in request["responses"]:
			_add_package(answer, answer["package"] == chosen)
	var stock := StaffMapSupportModel.means_stock_text(state, viewer)
	if stock != "":
		_gap()
		_words(tr("Your weapons: %s") % stock, HudColors.SOFT)
	show()
	reset_size()


func package_ids() -> Array:
	return _packages.keys()


## Every text of the window (tests).
func texts() -> Array[String]:
	var found: Array[String] = []
	for label: Label in _column.find_children("*", "Label", true, false):
		found.append(label.text)
	return found


func _add_package(package: Dictionary, chosen: bool) -> void:
	var row := HudRowButton.new(package["title"])
	var id: StringName = package["package"]
	row.pressed.connect(func() -> void: package_picked.emit(id))
	row.words.set_ink(HudColors.ICE)
	row.state.text = package["state_text"]
	row.held = chosen
	row.apply_hud_size()
	_packages[id] = row
	_column.add_child(row)
	if not chosen:
		return
	for key: String in ["what", "entry", "delay", "band", "conditions"]:
		if package[key] != "":
			_words(package[key], HudColors.SOFT)
	if package["reason"] != "":
		_words(package["reason"], HudColors.WARN_TEXT)


func _words(words: String, ink: Color) -> void:
	_column.add_child(HudLabel.plain(words, 11, ink, false, INNER))


func _gap() -> void:
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gap.custom_minimum_size.y = HudSize.px(6.0)
	_column.add_child(gap)
