class_name CropKind
extends Resource
## One crop kind of the farmland look (TASK-200): its colours, row spacing, harvest-state tone and
## share of the parcels. Instances live in the CropCatalog (data/fields/crops.tres). Look data only:
## the simulation never reads it.

## What the standing plants of the kind are made of (TASK-217d, CropPlantField): no plant at all
## (ploughed, meadow), the three-card row strip with its canopy (STRIP), or one short vertical card
## (SHORT_STRIP: stubble).
enum PlantMesh { NONE, STRIP, SHORT_STRIP }
## The alpha-tested card painting of the plants (CropTexture): ears of cereals, rape pods and
## flowers, broad maize leaves, cut stubble.
enum PlantTexture { EARS, RAPE, LEAVES, STUBBLE }
## The photoscan surface of a parcel up close (TASK-250c; TerrainTextures.CROP_SURFACES order after
## NONE): the plough's furrows, harrowed soil between rows, dry mud under stubble.
enum Surface { NONE, FURROWS, SOIL, DRY_MUD }

## FieldParcels.CROPS name this entry describes (wheat, green, rape, maize, stubble, ploughed,
## meadow).
@export var kind_name: StringName
@export var display_name: String
## Plant colour (sRGB) of the standing crop and the furrow colour between the rows.
@export var colour: Color = Color.WHITE
@export var furrow: Color = Color.WHITE
## Distance between two rows in real metres (0.3-0.75 m); the plant width is a fraction of it.
@export var row_spacing_m: float = 0.5
@export_range(0.05, 1.0) var plant_frac: float = 0.6
## The colour of a parcel in its harvest state (ripe / drying / cut), shown on some parcels.
@export var harvest_tone: Color = Color.WHITE
## Weight of the kind in the region mix (the weights are normalised).
@export var weight: float = 1.0
## Coarse stripes along the rows (tramlines, swaths, furrow bands; TASK-215b): their period in
## real metres (0 = none) and the brightness swing, readable at mid zoom where the rows are not.
@export var stripe_m: float = 0.0
@export_range(0.0, 0.5) var stripe_contrast: float = 0.0
## The parcel keeps the grass ground look instead of a crop colour (meadow / fallow).
@export var ground_look: bool = false
## Grass clump keep factor on the parcel (GrassPlanner): 0 on every crop, 1 on meadow.
@export var grass_keep: float = 0.0

## Mesh kind and card painting of the standing plants.
@export var plant_mesh: PlantMesh = PlantMesh.NONE
@export var plant_texture: PlantTexture = PlantTexture.EARS
## Plant height range in real metres (x lowest, y highest); each row segment varies it by +-10 %.
@export var plant_height_m: Vector2 = Vector2.ZERO
## Share of the row segments that stand (1 = every row full; below 1 a sparser crop).
@export_range(0.0, 1.0) var plant_keep: float = 1.0
## Distance in metres between two tramlines (a pair of empty tractor tracks across the rows;
## 0 = none). The terrain shader darkens the same strips.
@export var tramline_m: float = 0.0
## The terrain's tone under the standing plants (TASK-249; linear factor per channel on the
## parcel's crop colour, near the camera where the plants stand): the measured mean of the canopy
## (cards, row shading and the ground between them) over the terrain's own mean colour of the
## parcel, so the ground meets the canopy at the end of the plants' ring. White = no change.
@export var canopy_tone: Color = Color.WHITE

@export_group("Material (TASK-250c)")
## The surface of the parcel up close (CropMaterial, crop_material.gdshaderinc): which photoscan
## (TerrainTextures.CROP_SURFACES; NONE keeps the ground layers: meadow), its real repeat size in
## metres, how strongly its albedo modulates the crop colour (0-1), how much of it also shows on
## the plant rows (0 = only between them, 1 = everywhere) and whether the scan carries the rows
## itself (the plough's furrows: the procedural rows fade out where it shows).
@export var surface: Surface = Surface.NONE
@export var surface_m: float = 2.0
@export_range(0.0, 1.0) var surface_strength: float = 0.0
@export_range(0.0, 1.0) var surface_on_rows: float = 0.0
@export var scan_rows: bool = false
## The scan's normal strength (0-2), the procedural row relief (ridge height as a share of the row
## spacing) and its asymmetry (0 = symmetric ridges; towards 1 one steep face: a light and a shade
## side under a low sun), and the sheen (the brightness the plant row crests gain, 0-0.3).
@export_range(0.0, 2.0) var normal_strength: float = 1.0
@export_range(0.0, 0.6) var relief: float = 0.0
@export_range(0.0, 0.8) var shade_side: float = 0.0
@export_range(0.0, 0.3) var sheen: float = 0.0
## Raw roughness of the parcel surface (0-1, the terrain remaps it like the ground layers').
@export_range(0.0, 1.0) var roughness: float = 0.9
## Irregularity: the brightness swing of clods / straw / tufts (+-) and their cell size in metres;
## the rows (and straw lines) wander across by this share of the row spacing.
@export_range(0.0, 0.5) var irregularity: float = 0.0
@export var irregularity_m: float = 0.5
## Flower specks (meadow): share of the speck cells holding one, and the two flower colours (sRGB).
@export_range(0.0, 0.3) var flower_share: float = 0.0
@export var flower_colour: Color = Color(0.95, 0.94, 0.9)
@export var flower_colour_2: Color = Color(0.85, 0.55, 0.7)

@export_group("Structure (TASK-350, battle look)")
## What a field shows from 200 m to some kilometres away (FieldStructure). The soil: strength
## (0-1) and size in metres of its moist hollows and dry knolls, and the colour factors (linear per
## channel, above 1 = lighter) of both.
@export_range(0.0, 1.0) var soil_strength: float = 0.0
@export var soil_m: float = 80.0
@export var moist_tone: Color = Color.WHITE
@export var dry_tone: Color = Color.WHITE
## Uneven passes along the rows: brightness contrast (+-), width of a pass and the length over which
## its tone changes, in metres.
@export_range(0.0, 0.6) var pass_contrast: float = 0.0
@export var pass_m: float = 9.0
@export var pass_length_m: float = 160.0
## Spots (lodged grain, gaps, tussocks): the noise value from which they show (1 = none, 0.7 =
## many), their size in metres and their brightness factor.
@export_range(0.5, 1.0) var spot_from: float = 1.0
@export var spot_m: float = 25.0
@export_range(0.4, 1.6) var spot_tone: float = 1.0
