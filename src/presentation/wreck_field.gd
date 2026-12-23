class_name WreckField
extends Node3D
## Owner of all wrecks of a battle (TASK-065), a child of the Units node (same space as the unit
## views). It takes over a destroyed vehicle's body from its UnitView and relays the events that
## age or hide wrecks. View-only: it never reads or writes GameState.

## Graphics quality switches (GraphicsQuality.features), set by BattleController before use.
var quality: Dictionary = {}
var _wrecks: Array[WreckView] = []
var _light_pool: FireLightPool
var _smoke_pool: WreckSmokePool
var _motion_pool: MotionFxPool
var _casualties: CasualtyField


func _ready() -> void:
	_ensure_pools()


## The pooled glow of fires and death flashes (TASK-233); UnitView borrows it for its flash.
func light_pool() -> FireLightPool:
	_ensure_pools()
	return _light_pool


## The fallen soldiers of squads (TASK-293, vehicle-level battles); created on first use.
func casualties() -> CasualtyField:
	if _casualties == null:
		_casualties = CasualtyField.new()
		add_child(_casualties)
	return _casualties


func smoke_pool() -> WreckSmokePool:
	_ensure_pools()
	return _smoke_pool


## The pooled dust / exhaust emitters of driving vehicles; null without `particles`.
func motion_pool() -> MotionFxPool:
	_ensure_pools()
	return _motion_pool


## Runs every pool's selection and fades to completion at once (tests, screenshot hooks).
func settle() -> void:
	_ensure_pools()
	for _pass in 2:  # the first pass lends, the second one fades the lent ones up
		for pool: Node in [_smoke_pool, _light_pool]:
			if pool != null:
				pool.call("refresh", 100.0)


## Builds the effect pools once `quality` is known (sizes and ranges are FxBudget data).
func _ensure_pools() -> void:
	if _light_pool != null:
		return
	_light_pool = FireLightPool.new()
	_light_pool.setup(
		int(FxBudget.limit(quality, "fire_lights_max")),
		float(FxBudget.limit(quality, "fire_light_range"))
	)
	add_child(_light_pool)
	if not quality.get("particles", false):
		return
	_smoke_pool = WreckSmokePool.new()
	_smoke_pool.setup(
		int(FxBudget.limit(quality, "wreck_smoke_emitters")),
		float(FxBudget.limit(quality, "wreck_smoke_range")),
		float(FxBudget.limit(quality, "wreck_billboard_range")),
		int(FxBudget.limit(quality, "wreck_billboards_max"))
	)
	add_child(_smoke_pool)
	_motion_pool = MotionFxPool.new()
	_motion_pool.setup(
		int(FxBudget.limit(quality, "motion_fx_sets")),
		float(FxBudget.limit(quality, "motion_fx_range"))
	)
	add_child(_motion_pool)


## Moves the dying `view`'s body into a new WreckView at the same place, on tile `coord`.
func adopt(view: UnitView, coord: Vector2i) -> WreckView:
	var body := view.take_body()
	if body == null:
		return null
	var wreck := WreckView.new()
	wreck.name = "Wreck%d" % view.unit_id
	wreck.position = view.position
	add_child(wreck)
	_ensure_pools()
	wreck.setup(view.unit_id, coord, body, quality, _smoke_pool, _light_pool)
	_wrecks.append(wreck)
	return wreck


func wrecks() -> Array[WreckView]:
	return _wrecks


## The wreck standing on `coord` that is still shown, or null.
func visible_wreck_at(coord: Vector2i) -> WreckView:
	for wreck in _wrecks:
		if wreck.coord() == coord and not wreck.is_hidden():
			return wreck
	return null


## A unit finished a move on `to`.
func on_unit_moved(to: Vector2i) -> void:
	for wreck in _wrecks:
		wreck.on_unit_moved(to)


func on_turn_started() -> void:
	for wreck in _wrecks:
		wreck.on_turn_started()
