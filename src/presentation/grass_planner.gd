class_name GrassPlanner
extends RefCounted
## The shared numbers and helpers of the grass (TASK-057, TASK-070, TASK-108e): clump kinds, slope
## and shore limits, the random scale range and the kind heights read by GrassRules (the GDScript
## reference of the GPU grass, GpuGrassField) and the riparian planner's position hash. The grass
## itself is placed on the GPU (TASK-217b); the old CPU clump planner is gone (TASK-268).

## Grass clump kinds (TASK-070): short lawn, tall unmown grass, dry straw stalks, nettle tufts;
## reeds (TASK-108e) on marshes and river banks.
enum Kind { SHORT, TALL, DRY_STALK, NETTLE, REED }

## Clumps per world unit² at density 1.0 (the flower density's reference).
const PLAINS_DENSITY := 90.0
## Hills steeper than this (height change per world unit) stay bare.
const MAX_SLOPE := 0.5
## Ground at most this far above the water level is shore: no grass.
const SHORE_BAND := 0.06
const SCALE_MIN := 0.7
const SCALE_RANGE := 0.6
const _SLOPE_STEP := 0.1


## Steepness at (x, z): the length of the ground height gradient (rise per world unit).
static func slope(surface: TerrainSurface, x: float, z: float) -> float:
	var s := _SLOPE_STEP
	var dx := surface.ground_height(x + s, z) - surface.ground_height(x - s, z)
	var dz := surface.ground_height(x, z + s) - surface.ground_height(x, z - s)
	return Vector2(dx, dz).length() / (2.0 * s)


## Deterministic hash of a 2D position in [0, 1) (the sin-hash of TreeSpecies on x, z).
static func hash01(x: float, z: float, salt: int) -> float:
	var s := sin(x * 127.1 + z * 311.7 + salt * 183.31 + salt * salt * 0.37) * 43758.5453
	return s - floor(s)


## Vertical multiplier of a clump kind.
static func kind_height(kind: int, meadow: Dictionary) -> float:
	match kind:
		Kind.TALL:
			return meadow["tall_height"]
		Kind.DRY_STALK:
			return meadow["dry_stalk_height"]
		Kind.NETTLE:
			return meadow["nettle_height"]
		Kind.REED:
			return meadow["reed_height"]
	return 1.0
