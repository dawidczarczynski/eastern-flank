class_name CasualtyField
extends Node3D
## The fallen soldiers of a vehicle-level battle (TASK-293): every figure a squad loses stays on the
## ground where it stood, as one lying capsule of a shared MultiMesh (ONE draw for all of them, at
## most `capacity`; the oldest are overwritten). View-only: no collision, no rule effect, never
## read by GameState. A child of the WreckField (the Units node's space).

## Figure size in metres (a real soldier, models are real-size since TASK-268): body length and
## radius of the lying capsule.
const LENGTH_M := 1.8
const RADIUS_M := 0.3
## Lift of the capsule over the ground (so it does not sink into the terrain), in radii.
const LIFT := 1.3
## Share of the owner colour in a figure's tint (multiplied onto the khaki uniform).
const OWNER_SHARE := 0.25
const UNIFORM := Color("8a8260")

var capacity := 96
var _multimesh: MultiMesh
var _next := 0
var _count := 0


func _init() -> void:
	name = "Casualties"


func _ready() -> void:
	_ensure()


## Number of figures lying (never more than the capacity).
func figure_count() -> int:
	return _count


## Lays a fallen soldier down at world `at` (feet position), facing `yaw` (radians) and tinted by
## `owner_color`. Returns the instance index it uses.
func add(at: Vector3, yaw: float, owner_color: Color) -> int:
	_ensure()
	var index := _next
	_next = (_next + 1) % capacity
	_count = mini(_count + 1, capacity)
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, PI * 0.5)
	var lift := EffectSizes.units(RADIUS_M) * LIFT
	var local := to_local(at) if is_inside_tree() else at - position
	_multimesh.set_instance_transform(index, Transform3D(basis, local + Vector3.UP * lift))
	_multimesh.set_instance_color(index, Color.WHITE.lerp(owner_color, OWNER_SHARE))
	_multimesh.visible_instance_count = _count
	return index


## World position of figure `index` (tests).
func figure_position(index: int) -> Vector3:
	return to_global(_multimesh.get_instance_transform(index).origin)


func _ensure() -> void:
	if _multimesh != null:
		return
	var mesh := CapsuleMesh.new()
	mesh.radius = EffectSizes.units(RADIUS_M)
	mesh.height = EffectSizes.units(LENGTH_M)
	mesh.radial_segments = 8
	mesh.rings = 2
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.albedo_color = UNIFORM
	material.roughness = 1.0
	mesh.material = material
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = mesh
	_multimesh.instance_count = capacity
	_multimesh.visible_instance_count = 0
	var instance := MultiMeshInstance3D.new()
	instance.name = "Figures"
	instance.multimesh = _multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.custom_aabb = AABB(Vector3(-5000.0, -50.0, -5000.0), Vector3(10000.0, 100.0, 10000.0))
	add_child(instance)
