class_name DamageSmoke
extends SmokeSource
## The thin smoke of a damaged vehicle (TASK-293): a child of its UnitView, lent a pooled emitter
## or billboard column by the WreckSmokePool like a wreck's smoke, at CasualtyPlan.SMOKE_FACTOR of
## the rate. View-only, no rule effect. It goes with the view (the wreck's own smoke takes over).

var _pool: WreckSmokePool
var _on := false


## `local_point` is where the smoke rises, in the parent's space; `pool` may be null (no smoke).
func setup(local_point: Vector3, pool: WreckSmokePool) -> void:
	name = "DamageSmoke"
	position = local_point
	_pool = pool
	if _pool != null:
		_pool.register(self)


func set_on(on: bool) -> void:
	if on == _on:
		return
	_on = on
	if _pool != null:
		_pool.invalidate()


func is_on() -> bool:
	return _on


func smoke_factor() -> float:
	return CasualtyPlan.SMOKE_FACTOR if _on else 0.0


## A low trail: a small billboard column, never a pooled particle emitter.
func smoke_scale() -> float:
	return CasualtyPlan.SMOKE_SCALE


func smoke_rise() -> float:
	return CasualtyPlan.SMOKE_RISE


func uses_emitter() -> bool:
	return false


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if _pool != null and is_instance_valid(_pool):
			_pool.unregister(self)
