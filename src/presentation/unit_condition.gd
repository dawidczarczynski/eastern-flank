class_name UnitCondition
extends RefCounted
## The damage look of one unit in a vehicle-level battle (TASK-293), owned by its UnitView
## (`view.condition`, null = a company-level battle, which looks as before): a squad shows soldiers
## in proportion to its HP and lays the fallen on the CasualtyField, a damaged vehicle gets a thin
## DamageSmoke. View-only; the numbers are CasualtyPlan's.

var _field: CasualtyField
var _pool: WreckSmokePool
var _host: Node3D  # the UnitView (not typed: UnitView holds this class)
var _model: Node3D
var _unit_id := 0
var _owner_color := Color.WHITE
var _top := Vector3.INF  # where the smoke rises, in the host's space
var _definition: UnitDefinition
var _figures := UnitModels.SQUAD_SIZE
var _smoke: DamageSmoke


## `field` takes the fallen soldiers, `pool` lends the smoke (either may be null).
func _init(field: CasualtyField = null, pool: WreckSmokePool = null) -> void:
	_field = field
	_pool = pool


## Soldiers of the squad shown right now.
func shown_figures() -> int:
	return _figures


## The thin smoke of a damaged vehicle, or null.
func damage_smoke() -> DamageSmoke:
	return _smoke


## Binds the condition to its `host` view (model `model`, owner colour, `top` = the model's top
## centre in the host's space or Vector3.INF) and shows the unit at `hp`.
func setup(
	host: Node3D, model: Node3D, unit: Unit, owner_color: Color, top: Vector3, hp: int
) -> void:
	_host = host
	_model = model
	_unit_id = unit.id
	_definition = unit.definition
	_owner_color = owner_color
	_top = top
	show(hp, false)


## Shows the unit at `hp`: a squad's soldiers (the ones that go lie down where they stood when
## `drop`), a vehicle's damage smoke.
func show(hp: int, drop: bool) -> void:
	if CasualtyPlan.shows_losses(_definition, true):
		_set_figures(CasualtyPlan.figures(hp, _definition.element_hp), drop)
	elif UnitModels.is_vehicle(_definition):
		var smoking := CasualtyPlan.smokes(_definition, hp, true)
		if smoking and _smoke == null and _pool != null and _top != Vector3.INF:
			_smoke = DamageSmoke.new()
			_host.add_child(_smoke)
			_smoke.setup(_top, _pool)
		if _smoke != null:
			_smoke.set_on(smoking)


## The unit dies: no more damage smoke (a wreck's own takes over), the rest of a squad falls.
func die() -> void:
	if _smoke != null:
		_smoke.set_on(false)
	if CasualtyPlan.shows_losses(_definition, true):
		_set_figures(0, true)


func _set_figures(count: int, drop: bool) -> void:
	if count == _figures:
		return
	for slot in CasualtyPlan.fallen_slots(_figures, count):
		var soldier := _model.get_node_or_null("Soldier%d" % slot) as Node3D
		if soldier == null:
			continue
		if drop and _field != null:
			var at := soldier.global_position if soldier.is_inside_tree() else soldier.position
			var lie := float(("lie:%d:%d" % [_unit_id, slot]).hash() % 100) / 99.0
			var facing := _model.global_rotation.y if _model.is_inside_tree() else _model.rotation.y
			_field.add(at, facing + PI * 0.5 + lerpf(-1.0, 1.0, lie), _owner_color)
		soldier.visible = false
	_figures = count
	ModelMerge.sync(_model)
