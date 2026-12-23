class_name SmokeSource
extends Node3D
## Something WreckSmokePool lends smoke to (TASK-293: a wreck, or a damaged vehicle): the pool
## asks it where the smoke rises and how strongly. Subclasses override these.


## Where the smoke rises (global).
func smoke_point() -> Vector3:
	return global_position if is_inside_tree() else position


## Smoke rate factor, 0 = none (WreckSmokePool skips such a source).
func smoke_factor() -> float:
	return 0.0


func is_hidden() -> bool:
	return false


## Puff sizes of the billboard column against a wreck's (1.0).
func smoke_scale() -> float:
	return 1.0


## Puff heights of the billboard column against a wreck's (1.0).
func smoke_rise() -> float:
	return 1.0


## Whether a pooled particle emitter may be lent (a wreck); false = billboard column only.
func uses_emitter() -> bool:
	return true
