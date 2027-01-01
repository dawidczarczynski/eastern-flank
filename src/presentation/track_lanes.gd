class_name TrackLanes
extends RefCounted
## The grass and crops a vehicle runs over (TASK-317f, battle look): strips of the damage field's
## lane channel (DamageStamp.lane), laid behind the vehicle as its track marks are revealed, and one
## under a vehicle at rest. Look only.

## Length of one strip of a move, and of the ground a standing vehicle has pressed flat (metres).
const PIECE_M := 25.0
const REST_M := 7.0

var _field: DamageField
var _segments: Array[Dictionary]
var _laid := PackedInt32Array()


## The lanes of the move whose GroundMarks.track_segments are `segments`, into `field`.
func _init(field: DamageField, segments: Array[Dictionary]) -> void:
	_field = field
	_segments = segments
	_laid.resize(segments.size())


## Lays what lies behind the vehicle by now: `fractions` as GroundMarks.reveal_fractions.
func advance(fractions: PackedFloat32Array) -> void:
	for n in _segments.size():
		var mark := _segments[n]
		var length: float = mark["length"]
		var pieces := maxi(1, ceili(length / MapScale.to_units(PIECE_M)))
		var reached := floori(fractions[mark["segment"]] * pieces + 0.001)
		var along := direction(mark["yaw"]) * length
		var center: Vector3 = mark["center"]
		var start := Vector2(center.x, center.z) - along * 0.5
		for k in range(_laid[n], reached):
			_field.add(
				DamageStamp.lane(
					start + along * k / pieces, start + along * (k + 1) / pieces, mark["width"]
				)
			)
		_laid[n] = maxi(_laid[n], reached)


## The flat ground under a vehicle `width` (world units) wide standing at `at`, facing `yaw`.
static func rest(field: DamageField, at: Vector3, yaw: float, width: float) -> void:
	var half := direction(yaw) * MapScale.to_units(REST_M) * 0.5
	var center := Vector2(at.x, at.z)
	field.add(DamageStamp.lane(center - half, center + half, width))


## Unit vector (x, z) of the heading `yaw` (MoveAnimation.facing_yaw).
static func direction(yaw: float) -> Vector2:
	return Vector2(cos(yaw), -sin(yaw))
