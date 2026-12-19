class_name BuildingLod
extends RefCounted
## Which level of detail draws a building (TASK-195a, ADR 0043; GPU_SCATTER_PATTERNS sections 4-5):
## the full mass (LOD0, BuildingMass lod 0) to ~400 m, the box and roof (LOD1, lod 1) to ~2 km and
## the merged per-tile silhouette (LOD2) to ~5 km. Every building hands over at its own point of a
## band around each range (its `phase`, a hash of its id: band_share x the range either side, like
## the trees), and the silhouette ends at its own point between 4.5 and 5 km (a per-building
## dither, no line). One expression decides it in the vertex shaders of all three LODs
## (assets/shaders/building_lod.gdshaderinc, the text of SHADER_FUNCTIONS; a test compares them),
## judged by the same quantity in each: the main camera's distance to the building's anchor.
##
## A finer LOD draws a building only where its tile is built: the tiles' build state is a mask (one
## byte per LOD0 tile, MASK_NEAR / MASK_MID bits) the shaders read, and a building whose wanted
## tile is not built is drawn by the next coarser one (never by none while the coarser tile is
## built, never by two). Buildings under SMALL_AREA_M2 are dropped by the silhouette beyond the
## mid range. Pure and static: the reference of the shaders, used by tests.

## Ranges (metres): LOD0 to NEAR_M, LOD1 to MID_M, the silhouette to FAR_FROM_M .. FAR_TO_M.
const NEAR_M := 400.0
const MID_M := 2000.0
const FAR_FROM_M := 4500.0
const FAR_TO_M := 5000.0
## Half width of the hand-over band as a share of its range.
const BAND_SHARE := 0.1
## Smaller footprints are not drawn by the silhouette beyond MID_M.
const SMALL_AREA_M2 := 40.0
## Hash salt of the phase (BuildingMass.hash01).
const SALT_PHASE := 20
## Tile sizes in world units: LOD0 tiles (3 x 3 terrain_near chunks, 433 m on Suwalki), LOD1 tiles
## (2 x 2 LOD0 tiles: a fourth of the draws to 2 km) and the silhouette tiles (12 x 12). Nested:
## a building's tile at every LOD follows from its centroid on the same origin.
const TILE_UNITS := 3.0
const MID_TILE_UNITS := 6.0
const FAR_TILE_UNITS := 12.0
## Mask bits of a LOD0-sized tile: its LOD0 / LOD1 tile is built.
const MASK_NEAR := 1
const MASK_MID := 2
## Its silhouette tile is built (TASK-275n: a tile fading in lets a building rise only where no
## coarser LOD drew it).
const MASK_FAR := 4
## No LOD draws the building.
const NONE := 3

## The shader functions (assets/shaders/building_lod.gdshaderinc holds this very text).
const SHADER_FUNCTIONS := """int building_lod_wanted(float d, float phase) {
	float k = 1.0 + building_band_share * (2.0 * phase - 1.0);
	if (d < building_lod_ranges.x * k) {
		return 0;
	}
	if (d < building_lod_ranges.y * k) {
		return 1;
	}
	if (d < mix(building_lod_ranges.z, building_lod_ranges.w, phase)) {
		return 2;
	}
	return 3;
}

int building_lod_drawn(float d, float phase, int mask, bool small) {
	int lod = building_lod_wanted(d, phase);
	if (lod == 0 && (mask & 1) == 0) {
		lod = 1;
	}
	if (lod == 1 && (mask & 2) == 0) {
		lod = 2;
	}
	if (lod == 2 && small && d >= building_lod_ranges.y) {
		lod = 3;
	}
	return lod;
}"""


## The tile size (world units) of LOD `lod` (0, 1, 2).
static func tile_units(lod: int) -> float:
	return [TILE_UNITS, MID_TILE_UNITS, FAR_TILE_UNITS][clampi(lod, 0, 2)]


## The hand-over phase of building `id` (0..1).
static func phase(id: int) -> float:
	return BuildingMass.hash01(id, SALT_PHASE)


## The ranges in world units (near, mid, far from, far to) at the current MapScale; `low` (LOW
## quality) shortens them by the rings' LOW factor.
static func ranges(low := false) -> Vector4:
	var k := ChunkRings.load_default().low_quality_factor if low else 1.0
	return (
		Vector4(
			MapScale.to_units(NEAR_M),
			MapScale.to_units(MID_M),
			MapScale.to_units(FAR_FROM_M),
			MapScale.to_units(FAR_TO_M)
		)
		* k
	)


## building_lod_wanted: the LOD a building of `building_phase` wants at camera distance `d`.
static func wanted(d: float, building_phase: float, lod_ranges: Vector4) -> int:
	var k := 1.0 + BAND_SHARE * (2.0 * building_phase - 1.0)
	if d < lod_ranges.x * k:
		return 0
	if d < lod_ranges.y * k:
		return 1
	if d < lerpf(lod_ranges.z, lod_ranges.w, building_phase):
		return 2
	return NONE


## building_lod_drawn: the LOD that draws it with tile `mask` (MASK_* bits) built.
static func drawn(
	d: float, building_phase: float, mask: int, small: bool, lod_ranges: Vector4
) -> int:
	var lod := wanted(d, building_phase, lod_ranges)
	if lod == 0 and mask & MASK_NEAR == 0:
		lod = 1
	if lod == 1 and mask & MASK_MID == 0:
		lod = 2
	if lod == 2 and small and d >= lod_ranges.y:
		lod = NONE
	return lod


## The LOD building `id` wants at camera distance `distance` (world units, current MapScale).
static func level_at(distance: float, id: int) -> int:
	return wanted(distance, phase(id), ranges())


## Whether a footprint of `area_m2` is dropped by the silhouette beyond the mid range.
static func is_small(area_m2: float) -> bool:
	return area_m2 < SMALL_AREA_M2
