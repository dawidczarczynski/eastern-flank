class_name MotionFxPool
extends Node3D
## The dust and exhaust emitters of all driving vehicles at a fixed cost (TASK-233, ADR 0036
## decision 3): `sets` sets of three GPUParticles3D (two dust, one exhaust) exist for the whole
## battle and MotionFx borrows one while its vehicle moves and is within `max_distance` of the
## camera; a vehicle that stands, or is far away, owns no emitter node. A returned set rests for
## the lifetime of its puffs before it is lent again, so the cloud it left behind is never
## re-tinted or resized under the eye. The puffs live in world space, so they stay where they are
## when the set moves on. View-only.

var max_distance := 30.0
var _sets: Array[Dictionary] = []


## `count` sets; vehicles within `distance` of the camera may borrow one.
func setup(count: int, distance: float) -> void:
	name = "MotionFxPool"
	max_distance = distance
	var configs := MotionFx.configs_for(1.0, Vector2.ZERO)
	for i in maxi(count, 0):
		var dust: Array[GPUParticles3D] = []
		for side in ["L", "R"]:
			var emitter := ParticleFx.puff_emitter(configs["dust"])
			emitter.name = "Dust%d%s" % [i, side]
			add_child(emitter)
			dust.append(emitter)
		var exhaust := ParticleFx.puff_emitter(configs["exhaust"])
		exhaust.name = "Exhaust%d" % i
		add_child(exhaust)
		_sets.append({"dust": dust, "exhaust": exhaust, "leased": false, "free_at": 0})


## Number of emitter sets the pool owns.
func set_count() -> int:
	return _sets.size()


## Sets lent out right now.
func leased_count() -> int:
	var count := 0
	for lent in _sets:
		if lent["leased"]:
			count += 1
	return count


## Whether a vehicle at global `pos` is within the range (a little beyond it when it already
## holds a set, so the border does not flicker).
func in_range(pos: Vector3, holding := false) -> bool:
	var limit := max_distance * (1.2 if holding else 1.0)
	return FxBudget.motion_allowed(true, _distance_to(pos), limit)


## A free set for a vehicle at `pos`, or {} when it is too far or every set is busy.
func lease(pos: Vector3) -> Dictionary:
	if not in_range(pos):
		return {}
	var now := Time.get_ticks_msec()
	for lent in _sets:
		if not lent["leased"] and now >= int(lent["free_at"]):
			lent["leased"] = true
			return lent
	return {}


## Gives a set back; it rests until its puffs are gone.
func release(lent: Dictionary) -> void:
	lent["leased"] = false
	lent["free_at"] = Time.get_ticks_msec() + int(MotionFx.DUST_LIFETIME * 1000.0)


## Puts `node` at the global transform `xf` (the local one while the pool is outside the tree).
static func place(node: Node3D, xf: Transform3D) -> void:
	if node.is_inside_tree():
		node.global_transform = xf
	else:
		node.transform = xf


func _distance_to(pos: Vector3) -> float:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	return 0.0 if camera == null else camera.global_position.distance_to(pos)
