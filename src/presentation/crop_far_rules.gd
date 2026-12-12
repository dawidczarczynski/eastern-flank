class_name CropFarRules
extends RefCounted
## The crops' mid band (TASK-251): the GDScript reference of the coarse crop cards that give a
## standing crop its height beyond the near ring (CropFarBand; assets/shaders/crop_far_rules.
## gdshaderinc is the GLSL twin). A card is a pure function of its grid cell (VegetationHash) and
## the map textures; nothing is planned on the CPU.
##
## The band's instances are the cells of a world grid of `cell_m` (2 m). A cell carries one card
## group (the near segment's three cards: CropStripMesh) when its centre lies on a crop interior of
## a standing kind (CropKind.PlantMesh.STRIP: wheat, green cereal, rape, maize; stubble, ploughed
## land and meadow get none), the whole card lies on crop interior, and a roll against `density`
## passes. The card stands on the near plants' row nearest the cell centre (row k at
## (k + 0.5) x the kind's row spacing across the rows, as CropPlantRules lays them), runs along it
## `length_k` x the cell, its canopy is `width_k` x the cell wide, and it is `height_k` x a near
## plant's height (the kind's range +- the height variation).
##
## The hand-over (TASK-249's band, VegetationRing): the card grows in by height while the near
## plants sink (`band_factor` = the ring's far_factor: near + band = 1 at every point), and from
## `end_from` x `reach_m` to `reach_m` it sinks again (`end_factor`) while its colour blends into
## the terrain's (`blend`: CropPlantRules.ground_colour is the target). No card is dropped by a hash
## inside the band: every factor is continuous.
##
## Metres everywhere except the cell grid (world units). tests/unit/test_crop_far_rules.gd fixes
## values and checks the include's constants. Change both together. Cosmetic only: no
## GameState.rng.

const CARD_SALT := 0x5C03
## The parts of a card's hash (VegetationHash.unit).
const PART_KEEP := 0
const PART_HEIGHT := 3
const PART_VARIATION := 4
const PART_LEAN := 5
const PART_MIRROR := 6
const PART_TINT := 7
const PART_PHASE := 8

## The near crops' rules: the parcels, rows, kinds and the ring of the hand-over.
var near: CropPlantRules
var cell_m := 2.0
var cell_units := 1.0
## The band's end (metres): full height up to end_from x reach_m, none from reach_m on.
var reach_m := 250.0
var end_from := 0.8
var height_k := 1.15
var length_k := 1.3
var width_k := 1.1
var density := 1.0
## The cards' albedo factor (the draw shader's card_albedo).
var albedo := 1.0
## The cards' darkening at the root (the draw shader's root_darkening).
var root_darkening := 0.55


## The band over the near crops' `near_rules`, the look values `v` (LookPreset.vegetation()).
func _init(near_rules: CropPlantRules, v: Dictionary = {}) -> void:
	near = near_rules
	var values := v if not v.is_empty() else LookPreset.vegetation()
	cell_m = float(values["crop_far_cell_m"])
	cell_units = MapScale.to_units(cell_m)
	reach_m = float(values["crop_far_range_m"])
	end_from = float(values["crop_far_end_from"])
	height_k = float(values["crop_far_height_k"])
	length_k = float(values["crop_far_length_k"])
	width_k = float(values["crop_far_width_k"])
	density = float(values["crop_far_density"])
	albedo = float(values["crop_far_albedo"])
	root_darkening = float(values["crop_far_root_darkening"])


## The card's length along its row (metres).
func length_m() -> float:
	return length_k * cell_m


## The card's canopy width across the rows (metres).
func width_m() -> float:
	return width_k * cell_m


## Whether a kind (FieldParcels.Kind) carries band cards: the standing crops only.
func is_standing(kind: int) -> bool:
	return near.meshes[kind] == CropKind.PlantMesh.STRIP


## The row a point lies nearest to: the near plants' row k lies at (k + 0.5) x `spacing` across the
## rows (`across` = the point's coordinate along the row normal, metres).
static func row_of(across: float, spacing: float) -> int:
	return floori(across / spacing)


## The cell's centre in metres.
func cell_centre(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * cell_units * MapScale.metres_per_unit


## The card of `cell`, or {} when the cell carries none: {position (metres, on its row), kind, dir,
## normal, row, height_m (full, before the band's factors), lean (+-1), mirror, tint (0..1), phase
## (0..1, wind), pid, length_m, width_m}.
func card(cell: Vector2i) -> Dictionary:
	var q := cell_centre(cell)
	var parcel := near.parcel_at(q)
	if parcel.is_empty():
		return {}
	var kind: int = parcel["kind"]
	if not is_standing(kind):
		return {}
	var h := VegetationHash.cell_hash(near.seed_value(), cell, CARD_SALT)
	if VegetationHash.unit(h, PART_KEEP) >= density:
		return {}
	var normal: Vector2 = parcel["normal"]
	var dir: Vector2 = parcel["dir"]
	var spacing := near.spacings[kind]
	var row := row_of(q.dot(normal), spacing)
	var at := dir * q.dot(dir) + normal * ((row + 0.5) * spacing)
	var half_length := 0.5 * length_m()
	var half_width := 0.5 * width_m()
	for offset: Vector2 in [
		normal * half_width, -normal * half_width, dir * half_length, -dir * half_length
	]:
		if not near.is_crop(at + offset):
			return {}
	# Off the buildings (TASK-195b): the card's centre, world units.
	var centre := at / MapScale.metres_per_unit
	if BuildingMask.blocks(centre.x, centre.y):
		return {}
	var variation := 1.0 + (VegetationHash.unit(h, PART_VARIATION) - 0.5) * 2.0 * near.height_var
	var base := lerpf(
		near.heights_min[kind], near.heights_max[kind], VegetationHash.unit(h, PART_HEIGHT)
	)
	return {
		"position": at,
		"kind": kind,
		"dir": dir,
		"normal": normal,
		"row": row,
		"height_m": base * variation * height_k,
		"lean": 1.0 if VegetationHash.unit(h, PART_LEAN) < 0.5 else -1.0,
		"mirror": VegetationHash.unit(h, PART_MIRROR) < 0.5,
		"tint": VegetationHash.unit(h, PART_TINT),
		"phase": VegetationHash.unit(h, PART_PHASE),
		"pid": parcel["pid"],
		"length_m": length_m(),
		"width_m": width_m(),
	}


## The card's share of its height grown in over the near ring's band at `distance_m` from the
## camera, standing at `p_m` (metres): 0 where the near plants stand full, 1 where they are gone
## (1 - the near plants' height factor).
func band_factor(distance_m: float, p_m: Vector2) -> float:
	return near.ring.far_factor(distance_m, p_m)


## The band's far end: 1 up to end_from x reach_m, 0 from reach_m on, a smoothstep between.
func end_factor(distance_m: float) -> float:
	return 1.0 - smoothstep(end_from * reach_m, reach_m, distance_m)


## A card's share of its height: grown in over the near ring's band, sunk at the far end.
func height_factor(distance_m: float, p_m: Vector2) -> float:
	return band_factor(distance_m, p_m) * end_factor(distance_m)


## How far a card's colour has blended into the terrain colour under it: as the near plants on the
## hand-over band (a card that has just grown in is the ground), and over the far end.
func blend(distance_m: float, p_m: Vector2) -> float:
	return maxf(1.0 - band_factor(distance_m, p_m), 1.0 - end_factor(distance_m))


## The farthest a card can stand (metres).
func far_m() -> float:
	return reach_m


## The shader uniform crop_far (crop_far_rules.gdshaderinc): reach (m), end_from, height_k,
## density.
func uniform() -> Vector4:
	return Vector4(reach_m, end_from, height_k, density)


## The shader uniform crop_far_card: the card's length and width (metres).
func card_uniform() -> Vector2:
	return Vector2(length_m(), width_m())
