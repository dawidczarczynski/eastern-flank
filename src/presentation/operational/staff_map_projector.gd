class_name StaffMapProjector
extends RefCounted
## One view of the staff map's perspective camera, worked out once and used for the many points the
## screen-space layers place on every camera move (StaffMapCameraMath has the conventions).

## Least depth a point is projected with (share of the eye distance): behind the eye it stays far
## below the screen instead of flipping over.
const MIN_DEPTH := 0.05
## Most pixels from the screen centre a point is put at: shapes drawn far outside keep enough
## precision to be valid.
const FARTHEST := 10000.0

var viewport: Vector2
var target: Vector3
var scale: float
var pitch: float
var _right: Vector3
var _up: Vector3
var _back: Vector3
var _eye: float
var _least: float
var _is_plan := false


func _init(
	view_size: Vector2, ground_target: Vector3, view_scale: float, pitch_degrees: float
) -> void:
	viewport = view_size
	target = ground_target
	scale = view_scale
	pitch = pitch_degrees
	var basis := StaffMapCameraMath.camera_basis(pitch)
	_right = basis.x
	_up = basis.y
	_back = basis.z
	_eye = StaffMapCameraMath.eye_distance(viewport, scale)
	_least = _eye * MIN_DEPTH


## The whole map laid out without perspective, `view_scale` px per hex unit everywhere: what the
## layers work out on it (which way a symbol leans, which names fit) does not depend on where the
## camera looks, so nothing jumps while the map is dragged.
static func plan(view_scale: float, pitch_degrees: float) -> StaffMapProjector:
	var out := StaffMapProjector.new(Vector2.ZERO, Vector3.ZERO, view_scale, pitch_degrees)
	out._is_plan = true
	return out


## True when it still shows this view.
func fits(view_size: Vector2, ground_target: Vector3, view_scale: float, degrees: float) -> bool:
	return (
		viewport == view_size
		and target == ground_target
		and scale == view_scale
		and pitch == degrees
	)


func project(point: Vector3) -> Vector2:
	var d := point - target
	if _is_plan:
		return Vector2(d.dot(_right), -d.dot(_up)) * scale
	var k := scale * _eye / maxf(_eye - d.dot(_back), _least)
	return viewport * 0.5 + Vector2(d.dot(_right) * k, -d.dot(_up) * k).limit_length(FARTHEST)


## How large things at `point` are drawn compared with the screen centre.
func nearness(point: Vector3) -> float:
	return _eye / maxf(_eye - (point - target).dot(_back), _least)
