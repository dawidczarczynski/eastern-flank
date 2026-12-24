class_name UnitCondition
extends RefCounted
## The damage look of one unit in a vehicle-level battle (TASK-293), owned by its UnitView
## (`view.condition`, null = a company-level battle, which looks as before): a squad shows soldiers
## in proportion to its HP (lost soldiers simply vanish and a dead squad leaves nothing behind: only
## vehicles leave wrecks – the human's review 2026-12-24), a damaged vehicle gets a thin
## DamageSmoke. View-only; the numbers are CasualtyPlan's.

var _pool: WreckSmokePool
var _host: Node3D  # the UnitView (not typed: UnitView holds this class)
var _model: Node3D
var _top := Vector3.INF  # where the smoke rises, in the host's space
var _definition: UnitDefinition
var _figures := UnitModels.SQUAD_SIZE
var _smoke: DamageSmoke


## `pool` lends the damage smoke (may be null).
func _init(pool: WreckSmokePool = null) -> void:
	_pool = pool


## Soldiers of the squad shown right now.
func shown_figures() -> int:
	return _figures


## The thin smoke of a damaged vehicle, or null.
func damage_smoke() -> DamageSmoke:
	return _smoke


## Binds the condition to its `host` view (model `model`, `top` = the model's top centre in the
## host's space or Vector3.INF) and shows the unit at `hp`.
func setup(host: Node3D, model: Node3D, unit: Unit, top: Vector3, hp: int) -> void:
	_host = host
	_model = model
	_definition = unit.definition
	_top = top
	show(hp)


## Shows the unit at `hp`: a squad's soldiers, a vehicle's damage smoke.
func show(hp: int) -> void:
	if CasualtyPlan.shows_losses(_definition, true):
		_set_figures(CasualtyPlan.figures(hp, _definition.element_hp))
	elif UnitModels.is_vehicle(_definition):
		var smoking := CasualtyPlan.smokes(_definition, hp, true)
		if smoking and _smoke == null and _pool != null and _top != Vector3.INF:
			_smoke = DamageSmoke.new()
			_host.add_child(_smoke)
			_smoke.setup(_top, _pool)
		if _smoke != null:
			_smoke.set_on(smoking)


## The unit dies: no more damage smoke (a wreck's own takes over; a squad just fades away with its
## view and leaves nothing behind).
func die() -> void:
	if _smoke != null:
		_smoke.set_on(false)


func _set_figures(count: int) -> void:
	if count == _figures:
		return
	for slot in CasualtyPlan.fallen_slots(_figures, count):
		var soldier := _model.get_node_or_null("Soldier%d" % slot) as Node3D
		if soldier == null:
			continue
		soldier.visible = false
	_figures = count
	ModelMerge.sync(_model)
