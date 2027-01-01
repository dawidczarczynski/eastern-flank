class_name TownLawn
extends RefCounted
## Short grass on the lawns and the rough grass of the towns with the battle look (TASK-317c): the
## GDScript reference of the lawn pass (town_places_cells.glsl `lawn`, town_places.gdshaderinc
## `lawn_at`). One candidate tuft per cell round the camera; none on roads, rails and paving, in
## houses or on a trodden path (WornPaths). Cosmetic only.

const CELL_M := 0.35
const POINT_SALT := 0x7F05
const VALUE_SALT := 0x7F06
const JITTER := 0.95
const PART_CHANCE := 0
const PART_HEIGHT := 1
const PART_YAW := 2
const PART_TINT := 3
## Bare spots: tufts thin out where a noise of this wavelength (metres) is low.
const BARE_SALT := 0x7F07
const BARE_M := 3.0
const BARE_KEEP := 0.45

var green: TownGreenMap
var paths: WornPaths
## Callable(x, z) -> bool, world units: whether a building stands there.
var blocked: Callable = BuildingMask.blocks
var _seed := 0


func _init(map: TownGreenMap, seed_value: int, worn: WornPaths = null) -> void:
	green = map
	paths = worn
	_seed = seed_value & 0xFFFFFFFF


## Whether `rules` ask for any.
static func wanted(rules: TownGreenRules) -> bool:
	return rules.lawn_per_m2 > 0.0 and rules.lawn_range_m > 0.0


static func chance(rules: TownGreenRules) -> float:
	return minf(rules.lawn_per_m2 * CELL_M * CELL_M, 1.0)


## {position (metres), rough (0 lawn, 1 rough grass), height (metres), yaw, tint} or {}.
func cell_tuft(cell: Vector2i) -> Dictionary:
	var rules := green.rules
	var mpu := green.ground.metres_per_unit
	var point_hash := VegetationHash.cell_hash(_seed, cell, POINT_SALT)
	var p := VegetationHash.point(point_hash, cell, CELL_M / mpu, JITTER)
	var at := green.cell_of(p)
	if at < 0 or not _grows(cell, p, at):
		return {}
	var h := VegetationHash.cell_hash(_seed, cell, VALUE_SALT)
	var ground := green.ground_class(at)
	var rough := 1 if ground == TownGroundRules.Ground.ROUGH_GRASS else 0
	var tall := rules.lawn_rough_m if rough == 1 else rules.lawn_height_m
	return {
		"position": p * mpu,
		"rough": rough,
		"height": lerpf(tall.x, tall.y, VegetationHash.unit(h, PART_HEIGHT)),
		"yaw": VegetationHash.unit(h, PART_YAW) * TAU,
		"tint": lerpf(0.8, 1.2, VegetationHash.unit(h, PART_TINT)),
	}


## Whether the tuft of `cell` stands at its point `p` (world units) on the map cell `at`.
func _grows(cell: Vector2i, p: Vector2, at: int) -> bool:
	var ground := green.ground_class(at)
	if ground != TownGroundRules.Ground.LAWN and ground != TownGroundRules.Ground.ROUGH_GRASS:
		return false
	# Roads, sidewalks and rail beds are stamped PLANTS.
	if green.keep(at) >= TownGreenRules.Keep.PLANTS:
		return false
	var mpu := green.ground.metres_per_unit
	var h := VegetationHash.cell_hash(_seed, cell, VALUE_SALT)
	var bare := VegetationHash.value_noise(_seed, p.x, p.y, BARE_M / mpu, BARE_SALT)
	if VegetationHash.unit(h, PART_CHANCE) >= chance(green.rules) * lerpf(BARE_KEEP, 1.0, bare):
		return false
	if paths != null and paths.inside(p * mpu) > 0.0:
		return false
	return not blocked.call(p.x, p.y)
