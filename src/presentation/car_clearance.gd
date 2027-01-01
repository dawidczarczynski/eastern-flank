class_name CarClearance
extends RefCounted
## The parked cars a unit pushes out of its way (battle look, TASK-317f): follows one unit's view, a
## vehicle's or a squad's, where it stands and as it moves, and clears the ground under it and just
## ahead of it (SceneCars.clear_way). Look only.

var _cars: SceneCars
var _life: SceneLife
var _view: UnitView
var _at := Vector2.INF
var _yaw := 0.0


func _init(cars: SceneCars, life: SceneLife, view: UnitView) -> void:
	_cars = cars
	_life = life
	_view = view


## Clears for where the unit is now; nothing while it has hardly moved since the last time.
func update() -> void:
	var at := Vector2(_view.position.x, _view.position.z)
	var yaw := _view.facing_yaw()
	var moved := at.distance_to(_at) if _at.is_finite() else INF
	if (
		moved < MapScale.to_units(_life.clear_step_m)
		and absf(MoveAnimation.wrap_angle(yaw - _yaw)) < deg_to_rad(_life.clear_turn_deg)
	):
		return
	var ahead := TrackLanes.direction(yaw)
	var box := _view.model_box()
	var half := (
		maxf(absf(box.position.z), absf(box.end.z)) + MapScale.to_units(_life.clear_beside_m)
	)
	var nose := at + ahead * (box.end.x + MapScale.to_units(_life.clear_ahead_m))
	_cars.clear_way(at + ahead * box.position.x, nose, half)
	# A quick unit is further on than it is long: what lies between the two places goes too.
	if _at.is_finite() and moved > box.size.x * 0.5:
		_cars.clear_way(_at, at, half)
	_at = at
	_yaw = yaw
