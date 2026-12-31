class_name StaffMapRightDock
extends RefCounted
## Pure model of the right-hand dock of the staff map (TASK-174a, variant B of
## docs/design/operational_map/slide_in_panels.html): a 420 px dock with the journal. Strikes and
## politics left it for the ribbon (HUD v4, TASK-346h). A selection closes it and it then stays
## closed until a key or a button opens it. No node.
enum Tab { JOURNAL }

const WIDTH := 420.0

var _open := false
var _tab := Tab.JOURNAL


func is_open() -> bool:
	return _open


## The open tab (meaningful while open).
func tab() -> Tab:
	return _tab


func is_tab_open(tab_id: Tab) -> bool:
	return _open and _tab == tab_id


func open(tab_id: Tab) -> void:
	_tab = tab_id
	_open = true


## Closes the dock; true when it was open.
func close() -> bool:
	var was_open := _open
	_open = false
	return was_open


## Screen px the dock covers on the right: 420 open, 0 closed.
func inset() -> float:
	return WIDTH if _open else 0.0
