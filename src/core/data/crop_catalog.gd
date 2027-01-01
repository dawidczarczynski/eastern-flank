class_name CropCatalog
extends Resource
## The crop kinds of the farmland look (TASK-200), kept as data/fields/crops.tres: wheat, green
## cereal, rape, maize, stubble, ploughed and fallow / meadow, each a CropKind. Also the per-parcel
## variation of the real-scale look (TASK-250b; CropLook twins of assets/shaders/
## parcel_variation.gdshaderinc and the headland of terrain_material.gdshaderinc) and the per-crop
## materials and ground variants (TASK-250c; CropMaterial twins of crop_material.gdshaderinc).
## Look data only.

const DEFAULT_PATH := "res://data/fields/crops.tres"

@export var kinds: Array[CropKind] = []

@export_group("Per-parcel variation")
## Bound of the hashed per-parcel tone shift: the parcel colour's brightness factor varies by
## +-tone_shift around 1.
@export_range(0.0, 0.5) var tone_shift: float = 0.1
## Bound of the hashed per-parcel saturation shift (factor +-saturation_shift around 1).
@export_range(0.0, 0.5) var saturation_shift: float = 0.15
## Soil / moisture patches inside a parcel: brightness amplitude (+-), the periods (metres) of the
## fine and the coarse noise octave (both within 5-50 m) and the coarse octave's share.
@export_range(0.0, 0.5) var patch_amplitude: float = 0.2
@export var patch_periods_m: Vector2 = Vector2(11.0, 37.0)
@export_range(0.0, 1.0) var patch_coarse_share: float = 0.6

@export_group("Headland")
## Width (metres from the parcel edge, beyond its balk) of the headland strip, whose rows run along
## the edge (turned 90 degrees to rows that end on it); it includes the grass margin.
@export var headland_m: float = 6.0
## Brightness factor of the headland strip (turned, compacted soil).
@export_range(0.5, 1.5) var headland_tone: float = 0.82
## Width (metres) of the grass margin along the parcel edge and its colour (sRGB).
@export var margin_m: float = 1.2
@export var margin_colour: Color = Color(0.56, 0.58, 0.33)
## Tractor entrance gaps across the margin and headland next to a track edge: gap width
## and the length of edge per possible gap (metres), the chance a stretch has one, and the colour
## (sRGB) of the bare, driven soil.
@export var entrance_m: float = 7.0
@export var entrance_cell_m: float = 220.0
@export_range(0.0, 1.0) var entrance_chance: float = 0.7
@export var entrance_colour: Color = Color(0.55, 0.47, 0.37)

@export_group("Structure (TASK-350, battle look)")
## How much a meadow parcel keeps its own colour far away, where other grass takes the satellite
## layer's (0-1); the rest of the structure is per kind (CropKind).
@export_range(0.0, 1.0) var meadow_own_colour: float = 0.7
## The share of the ground's tiled detail map that stays on a field (0-1): its 9 m repeat shows as
## a weave on a field seen from 200 to 600 m.
@export_range(0.0, 1.0) var field_detail_share: float = 0.25

@export_group("Materials (TASK-250c)")
## The crop surface scans (CropKind.surface) show fully below x and are gone from y (camera
## distance in metres): beyond, the palette colour with its patches carries the parcel (a 2-3 m
## scan repeats as a grid over 25 m).
@export var surface_fade_m: Vector2 = Vector2(40.0, 80.0)
## The fine detail (row wander, clods, tufts, flowers) shows fully below x and is skipped from y
## (camera distance in metres; its mean stays, as the far macro bake shows it).
@export var detail_fade_m: Vector2 = Vector2(60.0, 90.0)
## Ground variants: the two photoscans of each ground layer (and the two samples of a crop surface)
## mix by a value noise of this period in metres (5-50 m), crossing over between these noise
## values.
@export var variant_period_m: float = 19.0
@export var variant_band: Vector2 = Vector2(0.45, 0.55)


## The shipped catalog.
static func load_default() -> CropCatalog:
	return load(DEFAULT_PATH) as CropCatalog


## The entry named `kind_name` (FieldParcels.CROPS), or null.
func get_kind(kind_name: StringName) -> CropKind:
	for k in kinds:
		if k.kind_name == kind_name:
			return k
	return null
