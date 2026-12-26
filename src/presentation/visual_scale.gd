class_name VisualScale
extends RefCounted
## Real size of units, trees, bushes, rocks and grass (TASK-059, TASK-110, ADR 0021; the only
## scale since TASK-268). Every multiplier turns its model's size at scale 1 into the real size of
## TRUE_HEIGHTS_M through the current MapScale, so they stand at 1:1 of the map; unit models and
## tree species are then sized one by one (UnitModels.model_scale, tree_size). The values follow
## MapScale.metres_per_unit (recomputed when it changes).

## Model units per real metre of a unit model built at scale 1 (the shared nominal of the model
## files' `K`, tools/render_unit.gd and RocketVolley.MODEL_UNITS_PER_METRE): effects that follow
## unit_model_scale() (muzzle flash, tracks, rockets) are real-size with 1 / (m * this).
const NOMINAL_MODEL_UNITS_PER_METRE := 0.078
## Real sizes, metres: tree species and scrub heights (mature trees of the Suwalki region's
## forests), `tree` = the mixed-forest mean (backdrop canopy, tree_scale()), a bush's height, a
## field boulder's diameter and a grass clump's height.
const TRUE_HEIGHTS_M := {
	&"pine": 25.0,
	&"spruce": 28.0,
	&"birch": 20.0,
	&"oak": 22.0,
	&"alder": 18.0,
	&"shrub": 3.0,
	&"undergrowth": 0.8,
	&"tree": 24.0,
	&"bush": 2.5,
	&"rock": 1.2,
	&"grass": 0.5,
}

## Values set by apply_values (tests, experiments) over the computed ones.
static var _overrides: Dictionary = {}
## The computed values and the MapScale they were computed for.
static var _values: Dictionary = {}
static var _values_scale := -1.0

## Model height (world units, scale 1) of a tree species' LOD0 variant, cached.
static var _tree_heights: Dictionary = {}


## The current multipliers {unit_model_scale, tree_scale, bush_scale, rock_scale, grass_scale}
## (a copy).
static func values() -> Dictionary:
	var merged := _computed().duplicate()
	merged.merge(_overrides, true)
	return merged


## Overrides single values (tests, experiments) until reset().
static func apply_values(overrides: Dictionary) -> void:
	_overrides.merge(overrides, true)


## Drops the overrides of apply_values.
static func reset() -> void:
	_overrides.clear()


static func unit_model_scale() -> float:
	return _value("unit_model_scale")


static func tree_scale() -> float:
	return _value("tree_scale")


static func bush_scale() -> float:
	return _value("bush_scale")


static func rock_scale() -> float:
	return _value("rock_scale")


## Grass clump size multiplier (TASK-057).
static func grass_scale() -> float:
	return _value("grass_scale")


## Drops the cached tree heights (SceneTrees.use).
static func reset_tree_heights() -> void:
	_tree_heights.clear()


## Size multiplier of one planned tree of `species` / `variant` (TreeField.tree_transform): its
## model height becomes the species' real height (tree_scale() for a species without one).
static func tree_size(species: StringName, variant: int) -> float:
	if not TRUE_HEIGHTS_M.has(species):
		return tree_scale()
	var key := "%s:%d" % [species, variant]
	if not _tree_heights.has(key):
		_tree_heights[key] = TreeMeshes.lod0(species, variant).get_aabb().size.y
	return TRUE_HEIGHTS_M[species] / MapScale.metres_per_unit / _tree_heights[key]


static func _value(key: String) -> float:
	if _overrides.has(key):
		return _overrides[key]
	return _computed()[key]


## The multipliers from the current MapScale: every one turns its model's size at scale 1 into
## the real size of TRUE_HEIGHTS_M.
static func _computed() -> Dictionary:
	var m := MapScale.metres_per_unit
	if m == _values_scale:
		return _values
	var bush_height := FoliageMeshes.bush().get_aabb().size.y * ScatterPlanner.BUSH_HEIGHT
	_values = {
		"unit_model_scale": 1.0 / (m * NOMINAL_MODEL_UNITS_PER_METRE),
		"tree_scale": TRUE_HEIGHTS_M[&"tree"] / m / TreeMeshes.TREE_HEIGHT,
		"bush_scale": TRUE_HEIGHTS_M[&"bush"] / m / bush_height,
		"rock_scale": TRUE_HEIGHTS_M[&"rock"] / m / FoliageMeshes.rock().get_aabb().size.x,
		"grass_scale": TRUE_HEIGHTS_M[&"grass"] / m / GpuGrassField.CARD_HEIGHT,
	}
	_values_scale = m
	return _values
