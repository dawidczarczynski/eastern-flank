class_name NavigationSettings
extends Resource
## Numbers of the continuous-space navigation grid (TASK-206, ADR 0029 decision 3). One instance:
## data/terrain/navigation.tres, loaded by NavigationSettings.default().

const _PATH := "res://data/terrain/navigation.tres"

static var _default: NavigationSettings

## Side (metres) of one hidden navigation cell.
@export var cell_size_m: float = 8.0
## Extra cost, in metres of cost-1 ground, of stepping into a river cell from a non-river cell
## (one crossing). A road cell over a river is a bridge: no extra cost. The default matches the
## hex rule (TerrainFeatures.river_extra_cost = 1 movement point = one 250 m hex of plains).
@export var river_crossing_m: float = 250.0


## The shared settings (data/terrain/navigation.tres), loaded once.
static func default() -> NavigationSettings:
	if _default == null:
		_default = load(_PATH) as NavigationSettings
	return _default
