class_name TownHerbs
extends RefCounted
## Goldenrod and weeds on the rough grass and scrub of the towns (TASK-274c): the GDScript reference
## of the herb pass (town_places_cells.glsl `herb`). One candidate per metre, in patches: a value
## noise says where they stand, a second one which patches are goldenrod. Only ground classes 6 and
## 7 carry them, never lawn. Cosmetic only.

const CELL_M := 1.0
const POINT_SALT := 0x7F01
const VALUE_SALT := 0x7F02
const PATCH_SALT := 0x7F03
const KIND_SALT := 0x7F04
const JITTER := 0.9
## A patch thins out between these values of its noise.
const PATCH_FROM := 0.3
const PATCH_FULL := 0.7
const PART_CHANCE := 0
const PART_HEIGHT := 1
const PART_YAW := 2
const PART_TINT := 3
## The kind noise is wider than the patches.
const KIND_WAVES := 2.5

var green: TownGreenMap
var _seed := 0


func _init(map: TownGreenMap, seed_value: int) -> void:
	green = map
	_seed = seed_value & 0xFFFFFFFF


## Whether `rules` ask for any.
static func wanted(rules: TownGreenRules) -> bool:
	return rules.herb_per_m2 > 0.0 and rules.herb_range_m > 0.0


## The chance of a cell inside a patch, per habitat (the patches cover about half of the land).
static func chances(rules: TownGreenRules) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for share in rules.herb_share_by_habitat:
		out.append(rules.herb_per_m2 * share * CELL_M * CELL_M * 2.0)
	return out


## {position (metres), kind (0 goldenrod, 1 weed), height (metres), yaw, tint} or {}.
func cell_herb(cell: Vector2i) -> Dictionary:
	var rules := green.rules
	var mpu := green.ground.metres_per_unit
	var point_hash := VegetationHash.cell_hash(_seed, cell, POINT_SALT)
	var p := VegetationHash.point(point_hash, cell, CELL_M / mpu, JITTER)
	var at := green.cell_of(p)
	if at < 0:
		return {}
	var ground := green.ground_class(at)
	if ground != TownGroundRules.Ground.ROUGH_GRASS and ground != TownGroundRules.Ground.SCRUB:
		return {}
	var h := VegetationHash.cell_hash(_seed, cell, VALUE_SALT)
	var chance := chances(rules)[green.habitat(at)]
	if chance <= 0.0:
		return {}
	if green.keep(at) >= TownGreenRules.Keep.PLANTS:
		return {}
	var wave := rules.herb_patch_m / mpu
	var patch := VegetationHash.value_noise(_seed, p.x, p.y, wave, PATCH_SALT)
	if VegetationHash.unit(h, PART_CHANCE) >= chance * smoothstep(PATCH_FROM, PATCH_FULL, patch):
		return {}
	var roll := VegetationHash.value_noise(_seed, p.x, p.y, wave * KIND_WAVES, KIND_SALT)
	var kind := 0 if roll < rules.herb_goldenrod else 1
	var tall := rules.herb_goldenrod_m if kind == 0 else rules.herb_weed_m
	return {
		"position": p * mpu,
		"kind": kind,
		"height": lerpf(tall.x, tall.y, VegetationHash.unit(h, PART_HEIGHT)),
		"yaw": VegetationHash.unit(h, PART_YAW) * TAU,
		"tint": lerpf(0.8, 1.15, VegetationHash.unit(h, PART_TINT)),
	}
