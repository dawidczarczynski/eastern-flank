class_name AiGround
extends RefCounted
## What the battle AI remembers about one map (TASK-209): the cover of the lattice points it samples
## and, on a coarse navigation grid, how far every place is from a goal along the ground, so units
## go around a lake instead of stopping at its shore. Terrain only – units are not in it. Pure; no
## randomness.

## Goals whose distances are kept (all dropped when full).
const _MAX_FIELDS := 32
## Weights that order cover: a point of defence bonus before woods or buildings before any height.
const _BONUS_RANK := 100000.0
const _HIDDEN_RANK := 10000.0

var map: TacticalMap
var _pitch: float
var _cell_m: float
## Lattice index -> cover rank.
var _cover := {}
## Point and clearance -> where a unit may stand there, or null (standing_point).
var _standing := {}
var _coarse: NavGrid
## Coarse cell of a goal -> NavArea searched from it.
var _fields := {}


func _init(p_map: TacticalMap, profile: AiProfile) -> void:
	map = p_map
	_pitch = profile.sample_pitch_m
	_cell_m = profile.approach_cell_m


## Metre position of lattice point `i`.
func lattice_point(i: Vector2i) -> Vector2:
	return TacticalSpace.snap(Vector2(i) * _pitch)


## `p`, or the nearest place beside it clear of trees, water and buildings for a unit of
## `definition` in a vehicle-level battle (PlacementRules.settled without the other units, which
## the caller checks); null when there is none. Remembered: ask it for points that many units
## weigh.
func standing_point(p: Vector2, definition: UnitDefinition) -> Variant:
	var clearance := PlacementRules.clearance_m(definition)
	var key := Vector3(p.x, p.y, clearance)
	if not _standing.has(key):
		var fits := func(q: Vector2) -> bool:
			return map.passable_at(q) and PlacementRules.ground_blocker(map, q, clearance) == &""
		var q := p if fits.call(p) else PlacementRules.ring_search(p, fits)
		_standing[key] = q if fits.call(q) else null
	return _standing[key]


## How good the cover at lattice point `i` is: defence bonus of the terrain, then woods or buildings
## of the land cover, then height.
func cover_rank(i: Vector2i) -> float:
	if not _cover.has(i):
		var p := lattice_point(i)
		var rank := map.defense_bonus_at(p) * _BONUS_RANK + map.ground_m_at(p)
		_cover[i] = rank + (_HIDDEN_RANK if map.obstacle_m_at(p) > 0.0 else 0.0)
	return _cover[i]


## The coarse area searched from `goal`: its cost_at(p) is the way from `p` to `goal` in cost units
## (units ignored), -1 where there is none.
func ways_to(goal: Vector2) -> NavArea:
	if _coarse == null:
		var settings := NavigationSettings.new()
		settings.cell_size_m = _cell_m
		settings.river_crossing_m = NavigationSettings.default().river_crossing_m
		_coarse = NavGrid.build(map, settings)
	var cell := _coarse.cell_of(goal)
	if not _fields.has(cell):
		if _fields.size() >= _MAX_FIELDS:
			_fields.clear()
		_fields[cell] = _coarse.reachable_area(goal, NavArea.UNREACHED - 1)
	return _fields[cell]
