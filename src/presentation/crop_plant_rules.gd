class_name CropPlantRules
extends RefCounted
## Where the standing crops of the real-scale farmland grow (TASK-217d, ADR 0033; `true`
## VisualScale preset only): the GDScript reference of the GPU-placed row segments
## (CropPlantField, assets/shaders/crop_plant_rules.gdshaderinc is the GLSL twin). A plant is a pure
## function of its grid cell (VegetationHash) and the map textures, nothing is planned on the CPU.
##
## The layer's instances are the cells of a world grid of `cell_m` (0.6 m). A parcel's rows run
## along `dir` (strip parcels: along x or z, real parcels: their own angle, as the terrain shader
## reads them) at the row spacing of the crop (CropKind.row_spacing_m); row k lies at
## across = (k + 0.5) x spacing, and is cut into segments `segment_m` (1.5 m) long whose starts are
## staggered per row (a hash of k). A cell holds the segment whose centre lies in it (at most
## one), so every row of a parcel is covered without an instance per row. A segment stands when
## its centre lies on a crop parcel interior (the parcels' crop texel, the land cover's flags and
## the keep-off habitat of roads, paths and rivers, as the shrubs read it), the parcel's
## neighbours at `border_m` all are crop interior too (no plant within 1 m of a balk, a road or
## the parcel's end), its row is not a tramline track, and a roll against the crop's `plant_keep`
## passes. The row jitter, height (the kind's range +- 10 %), lean and tint are hashes of the
## segment. The ring's edge (TASK-249, `ring`: VegetationRing): no segment is dropped by distance;
## each sinks into the ground and blends into the terrain colour under it (`ground_colour`) over
## crop_fade_from x crop_range_m .. crop_range_m, moved per point by a low-frequency noise.
##
## Metres everywhere except the cell grid (world units, like every vegetation layer).
## tests/unit/test_crop_plant_rules.gd fixes cells and checks the shader include's constants.
## Change both together. Cosmetic only: no GameState.rng.

const ROW_SALT := 0x5C01
const SEGMENT_SALT := 0x5C02
## The parts of a segment's hash (VegetationHash.unit).
const PART_KEEP := 0
const PART_JITTER := 2
const PART_HEIGHT := 3
const PART_VARIATION := 4
const PART_LEAN := 5
const PART_MIRROR := 6
const PART_TINT := 7
## ParcelMap kinds the segments care about (FieldParcels.Kind).
const PARCEL_NONE := 0
const PARCEL_MEADOW := 7
const PARCEL_BALK := 8
## The row spacing of a tramline's half-track padding (share of the row spacing): a row whose edge
## touches a track stays empty.
const TRACK_PAD := 0.25
## Kinds in the per-kind tables: FieldParcels.CROPS order (10 entries).
const KINDS := 10
## Instances per cell (two segments at most; a 0.6 m cell holds ~0.7 of a narrow-row crop's).
const SLOTS := 2

var cell_units := 1.0
var cell_m := 0.6
var segment_m := 1.5
var border_m := 1.0
## The ring's end in metres (VegetationRing.to_m: the quality's share of crop_range_m).
var range_m := 60.0
## Where the plants sink and blend (TASK-249).
var ring: VegetationRing
var jitter := 0.15
var height_var := 0.1
var track_m := 0.45
var gauge_m := 1.8

## Per FieldParcels.Kind: row spacing (m), mesh (CropKind.PlantMesh), height range (m), share of
## segments kept, tramline period (m).
var spacings := PackedFloat32Array()
var meshes := PackedInt32Array()
var heights_min := PackedFloat32Array()
var heights_max := PackedFloat32Array()
var keeps := PackedFloat32Array()
var trams := PackedFloat32Array()

var _masks: VegetationMasks
var _parcels: ParcelMap
var _seed := 0
var _parcel_bytes := PackedByteArray()
var _parcel_size := Vector2i.ZERO
var _parcel_stride := 2


func _init(
	vegetation_masks: VegetationMasks,
	parcels: ParcelMap,
	seed_value: int,
	v: Dictionary = {},
	catalog: CropCatalog = null,
	quality: Dictionary = {}
) -> void:
	_masks = vegetation_masks
	_parcels = parcels
	_seed = seed_value & 0xFFFFFFFF
	var values := v if not v.is_empty() else LookPreset.vegetation()
	cell_m = float(values["crop_cell_m"])
	cell_units = MapScale.to_units(cell_m)
	segment_m = float(values["crop_segment_m"])
	border_m = float(values["crop_border_m"])
	ring = VegetationRing.of("crop", values, quality, seed_value)
	range_m = ring.to_m
	jitter = float(values["crop_jitter"])
	height_var = float(values["crop_height_var"])
	track_m = float(values["crop_track_m"])
	gauge_m = float(values["crop_gauge_m"])
	_fill_tables(catalog if catalog != null else CropCatalog.load_default())
	if parcels != null:
		_parcel_bytes = parcels.image.get_data()
		_parcel_size = parcels.size_px()
		_parcel_stride = maxi(1, _parcel_bytes.size() / maxi(1, _parcel_size.x * _parcel_size.y))


func _fill_tables(catalog: CropCatalog) -> void:
	spacings.resize(KINDS)
	meshes.resize(KINDS)
	heights_min.resize(KINDS)
	heights_max.resize(KINDS)
	keeps.resize(KINDS)
	trams.resize(KINDS)
	spacings.fill(1000.0)
	for kind in catalog.kinds:
		var index := FieldParcels.CROPS.find(kind.kind_name)
		if index < 0:
			continue
		spacings[index] = kind.row_spacing_m
		meshes[index] = kind.plant_mesh
		heights_min[index] = kind.plant_height_m.x
		heights_max[index] = kind.plant_height_m.y
		keeps[index] = kind.plant_keep
		trams[index] = kind.tramline_m


## The hash seed of the rules (the mid band's cards share it, CropFarRules).
func seed_value() -> int:
	return _seed


## The centre of a cell in metres.
func cell_centre(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * cell_units * MapScale.metres_per_unit


## The crop parcel under `p` (metres): {} off crop interiors (no parcel, balk, meadow, a keep-off
## texel or a parcel the land cover does not carry), else {kind, normal (across the rows), dir
## (along them), pid (0..1 per parcel)}.
func parcel_at(p: Vector2) -> Dictionary:
	if _parcels == null:
		return {}
	var q := Vector2i(((p - _parcels.origin_m) / _parcels.metres_per_pixel).floor())
	if q.x < 0 or q.y < 0 or q.x >= _parcel_size.x or q.y >= _parcel_size.y:
		return {}
	var at := (q.y * _parcel_size.x + q.x) * _parcel_stride
	var kind := _parcel_bytes[at]
	if kind == PARCEL_NONE or kind == PARCEL_MEADOW or kind == PARCEL_BALK:
		return {}
	var green := _parcel_bytes[at + 1]
	var real := _parcel_stride >= 3 and _parcel_bytes[at + 2] > 0
	var flag := VegetationMasks.NO_REAL_PARCEL if real else VegetationMasks.NO_STRIP_PARCEL
	var units := p / MapScale.metres_per_unit
	if (_masks.texel_byte(units.x, units.y) & flag) != 0:
		return {}
	var normal := Vector2(0.0, 1.0) if (green & 1) == 1 else Vector2(1.0, 0.0)
	if real:
		var angle := FieldParcels.code_angle(_parcel_bytes[at + 2])
		normal = Vector2(-sin(angle), cos(angle))
	return {
		"kind": kind,
		"normal": normal,
		"dir": Vector2(normal.y, -normal.x),
		"pid": float(green >> 1) / 127.0,
	}


## Whether `p` (metres) lies on a crop interior.
func is_crop(p: Vector2) -> bool:
	return not parcel_at(p).is_empty()


## The hash phase of row k: where its segments start, as a share of the segment length.
func row_phase(row: int) -> float:
	return VegetationHash.unit(VegetationHash.cell_hash(_seed, Vector2i(row, 0), ROW_SALT), 0)


## Whether row `row` of a kind with row spacing `spacing` is one of the two tracks of a tramline
## (period `tram_m`, 0 = none): its across coordinate `row_across` lies within a track.
func in_track(row_across: float, spacing: float, tram_m: float) -> bool:
	if tram_m <= 0.0:
		return false
	var d := absf(fposmod(row_across + 0.5 * tram_m, tram_m) - 0.5 * tram_m)
	return absf(d - 0.5 * gauge_m) < 0.5 * track_m + TRACK_PAD * spacing


## The `slot`-th (0 .. SLOTS - 1) row segment whose centre lies in `cell` (rows ascending, then
## segments along the row; slots count the cell's geometric hits, so a rejected segment does not
## shift the others), or {} when the cell holds none: {position (metres, centred on its row
## with the jitter), kind, dir, normal, row, segment, height_m, lean (+-1), mirror, tint (0..1),
## phase (0..1, wind), pid, length_m}.
func segment(cell: Vector2i, slot := 0) -> Dictionary:
	var q := cell_centre(cell)
	var parcel := parcel_at(q)
	if parcel.is_empty():
		return {}
	var kind: int = parcel["kind"]
	if meshes[kind] == CropKind.PlantMesh.NONE:
		return {}
	var normal: Vector2 = parcel["normal"]
	var dir: Vector2 = parcel["dir"]
	var spacing := spacings[kind]
	var half := 0.5 * cell_m
	var reach := half * (absf(normal.x) + absf(normal.y))
	var w0 := q.dot(normal)
	var u0 := q.dot(dir)
	var k0 := ceili((w0 - reach) / spacing - 0.5)
	var k1 := floori((w0 + reach) / spacing - 0.5)
	var hits := 0
	for k in range(k0, k1 + 1):
		var w := (k + 0.5) * spacing
		var phase := row_phase(k)
		var m0 := ceili((u0 - reach) / segment_m - 0.5 - phase)
		var m1 := floori((u0 + reach) / segment_m - 0.5 - phase)
		for m in range(m0, m1 + 1):
			var u := (m + 0.5 + phase) * segment_m
			var at := dir * u + normal * w
			if (
				at.x >= q.x - half
				and at.x < q.x + half
				and at.y >= q.y - half
				and at.y < q.y + half
			):
				if hits == slot:
					return _segment_at(kind, parcel, k, m, at, w)
				hits += 1
	return {}


func _segment_at(
	kind: int, parcel: Dictionary, row: int, m: int, at: Vector2, w: float
) -> Dictionary:
	var normal: Vector2 = parcel["normal"]
	var dir: Vector2 = parcel["dir"]
	var spacing := spacings[kind]
	if in_track(w, spacing, trams[kind]):
		return {}
	var h := VegetationHash.cell_hash(_seed, Vector2i(row, m), SEGMENT_SALT)
	if VegetationHash.unit(h, PART_KEEP) >= keeps[kind]:
		return {}
	# Crop interior all round: across the rows and past both ends.
	var end := 0.5 * segment_m + border_m
	for offset: Vector2 in [normal * border_m, -normal * border_m, dir * end, -dir * end]:
		if not is_crop(at + offset):
			return {}
	var across := (VegetationHash.unit(h, PART_JITTER) - 0.5) * 2.0 * jitter * spacing
	# Off the buildings (TASK-195b): the segment's centre, world units.
	var centre := (at + normal * across) / MapScale.metres_per_unit
	if BuildingMask.blocks(centre.x, centre.y):
		return {}
	var variation := 1.0 + (VegetationHash.unit(h, PART_VARIATION) - 0.5) * 2.0 * height_var
	var base := lerpf(heights_min[kind], heights_max[kind], VegetationHash.unit(h, PART_HEIGHT))
	return {
		"position": at + normal * across,
		"kind": kind,
		"dir": dir,
		"normal": normal,
		"row": row,
		"segment": m,
		"height_m": base * variation,
		"lean": 1.0 if VegetationHash.unit(h, PART_LEAN) < 0.5 else -1.0,
		"mirror": VegetationHash.unit(h, PART_MIRROR) < 0.5,
		"tint": VegetationHash.unit(h, PART_TINT),
		"phase": VegetationHash.unit(h, PART_TINT + 1),
		"pid": parcel["pid"],
		"length_m": segment_m,
	}


## A segment's share of its height at `distance_m` from the camera, standing at `p_m` (metres):
## 1 inside the ring's band, 0 at its end (VegetationRing.height_factor).
func height_factor(distance_m: float, p_m: Vector2) -> float:
	return ring.height_factor(distance_m, p_m)


## How far a segment's albedo has blended into the terrain colour under it (0 inside, 1 at the
## ring's end).
func blend(distance_m: float, p_m: Vector2) -> float:
	return ring.blend(distance_m, p_m)


## A segment's albedo blended into the ground: its own `plant` colour (linear) `blend` of the way
## to `ground` (crop_card.gdshaderinc's fragment: at the ring's end the plant is the ground).
static func blended_albedo(plant: Color, ground: Color, weight: float) -> Color:
	return plant.lerp(ground, clampf(weight, 0.0, 1.0))


## The terrain's mean colour of a crop parcel under a plant (linear; crop_card.gdshaderinc
## crop_ground_colour, the blend target): `kind`, the parcel id `pid` (0..1), the point `p_m`
## (metres). `ground` holds the terrain's values (TerrainGround.crop_tables() plus harvest_share,
## saturation, tint, real, parcel_hue, satellite_saturation, satellite_gain), `layer` the satellite
## layer's linear colour at the tint mip level and `coverage` its edge coverage (0: no layer).
## The plant and furrow colours mixed by the row's plant share (the rows' mean), the harvest tone,
## the parcel's tone / saturation shift with the crop saturation, the satellite hue (and on a real
## parcel its extra share), the soil patches and the canopy tone (CropKind.canopy_tone).
static func ground_colour(
	kind: int,
	pid: float,
	p_m: Vector2,
	ground: Dictionary,
	layer: Color,
	coverage: float,
	catalog: CropCatalog
) -> Color:
	var plant: Vector3 = (ground["plant"] as PackedVector3Array)[kind]
	var furrow: Vector3 = (ground["furrow"] as PackedVector3Array)[kind]
	var harvest: Vector3 = (ground["harvest"] as PackedVector3Array)[kind]
	if fposmod(pid * 13.7 + 0.31, 1.0) < float(ground["harvest_share"]):
		plant = plant.lerp(harvest, 0.85)
		furrow = furrow.lerp(harvest * 0.85, 0.85)
	var share := (ground["rows"] as PackedVector2Array)[kind].y
	var mixed := furrow.lerp(plant, share)
	var id := int(pid * 127.0 + 0.5)
	var c := CropLook.apply_shift(
		Color(mixed.x, mixed.y, mixed.z),
		CropLook.parcel_shift(id, catalog),
		float(ground["saturation"])
	)
	if coverage > 0.0:
		c = CropLook.tinted(c, layer, float(ground["tint"]) * coverage)
		if bool(ground["real"]):
			var lum := SatelliteColour.luma(layer)
			var sat := float(ground["satellite_saturation"])
			var gain := float(ground["satellite_gain"])
			var own := Color(
				lerpf(lum, layer.r, sat) * gain,
				lerpf(lum, layer.g, sat) * gain,
				lerpf(lum, layer.b, sat) * gain
			)
			c = CropLook.tinted(c, own, float(ground["parcel_hue"]) * coverage)
	var patch := CropLook.patch_factor(p_m, id, 0.0, catalog)
	var tone: Vector3 = (ground["canopy"] as PackedVector3Array)[kind]
	return Color(c.r * patch * tone.x, c.g * patch * tone.y, c.b * patch * tone.z)
