class_name UnitFooting
extends RefCounted
## How a unit's model stands on the ground the player sees (battle look, TASK-317f): a vehicle with
## its own wheelbase, every soldier of a squad at his own height. `ground`: Callable(x, z) -> height
## (MapView.unit_ground_height). World units.

## A squad whose soldiers all stand this near to one level stays one mesh (ModelMerge): a soldier
## moved off his place is drawn by himself. Metres.
const LEVEL_M := 0.05

var ground: Callable
## Half wheelbase and half width of a vehicle; zero for a squad.
var stance := Vector2.ZERO
## Per soldier his place in the squad (x, z) and what one unit of his model measures (y).
var spots := PackedVector3Array()


## Measures the vehicle or squad `model` in the space of its ancestor `pivot` (unscaled).
func _init(ground_height: Callable, model: Node3D, pivot: Node3D, is_vehicle: bool) -> void:
	ground = ground_height
	if is_vehicle:
		stance = UnitModels.stance(model, pivot)
	else:
		spots = UnitModels.soldier_spots(model, pivot)


## `p` on the ground, the unit facing `yaw`.
func point(p: Vector3, yaw: float) -> Vector3:
	p.y = Locomotion.stand_height(ground, p, yaw, stance.x, stance.y, slope(p, yaw))
	return p


## The lean of a hull at `p` (Locomotion.slope_tilt).
func slope(p: Vector3, yaw: float) -> Vector2:
	if stance.x <= 0.0:
		return Vector2.ZERO
	return Locomotion.slope_tilt(ground, p, yaw, stance.x, stance.y)


## Per soldier how far he stands above the squad's origin at `p`, in units of his own model; empty
## on level ground.
func steps(p: Vector3, yaw: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var most := 0.0
	var turn := Basis(Vector3.UP, yaw)
	for spot in spots:
		var at := p + turn * Vector3(spot.x, 0.0, spot.z)
		var step := float(ground.call(at.x, at.z)) - p.y
		most = maxf(most, absf(step))
		out.append(step / spot.y)
	return out if most > MapScale.to_units(LEVEL_M) else PackedFloat32Array()


## `steps` of `footing`; empty without one.
static func steps_of(footing: UnitFooting, p: Vector3, yaw: float) -> PackedFloat32Array:
	return footing.steps(p, yaw) if footing != null else PackedFloat32Array()
