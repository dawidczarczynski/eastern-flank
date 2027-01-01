class_name ShrubRules
extends RefCounted
## Where the shrubs of the real-scale countryside grow (TASK-217a, ADR 0033): the GDScript reference
## of the GPU-placed shrub layer (ShrubField, assets/shaders/shrub_rules.gdshaderinc). A jittered
## grid of `shrub_cell_m` cells (metres, LookPreset.vegetation(), converted with MapScale) lies over
## the map; every cell holds at most one shrub, a pure function of (seed, cell) and the map textures
## (VegetationMasks, ParcelMap, the drawn lattice height):
##
## - nothing on KEEP_OFF texels (road / river ribbons with their clearance, bridges, built-up land,
##   open water), in water, or inside a crop parcel – but on its edge strip (within
##   PARCEL_STRIP_M of a texel that is not crop) and on the balks;
## - the habitat picks the chance and the kind mix (HABITAT_CHANCE, KIND_SHARES): forest edges and
##   clearings (the blurred forest stand between EDGE_FROM and EDGE_TO; none deeper inside),
##   hedges, river and marsh banks, heath (SCRUB / BARE land cover, noise-driven), field edges
##   (parcel strips, balks, roadsides) and sparse noise-driven scrub on the open meadow;
## - six kinds, each its own colour, silhouette (the source model of KIND_SOURCE) and height
##   range in metres (KIND_HEIGHT_M): low bush, hazel / blackthorn, juniper, willow scrub, and the
##   two trees of the riparian belt (TASK-223g): alder and tall willow.
## - the riparian belt along real water (VegetationMasks RIPARIAN_* codes, RiparianBelt): three
##   zones from the water outwards, a willow-and-reed zone, an alder-and-willow zone and a
##   hazel-scrub-and-alder zone.
## - the ground cover (TASK-275k; until then planned per hex by ScatterPlanner): a cell without a
##   shrub – also deep inside the forest (FOREST_FLOOR) – holds a low bush of COVER_HEIGHT_MIN_M to
##   COVER_HEIGHT_MAX_M with the chance of ScatterPlanner's density, COVER_DRAWS per hex bounding
##   box on the forest (the blurred stand at least FRONT_BELOW), COVER_OPEN_KEEP of that on open
##   land.
##
## No random number generator, no GameState.rng: the same cell gives the same shrub in any order
## and at any MapScale (heights and the grid are metres). Cosmetic only.
## The shader does the same with the same constants (tests/unit/test_shrub_rules.gd compares
## them); the tables (chances, shares, heights, colours) are passed as uniforms by bind().

enum Kind { LOW_BUSH, HAZEL, JUNIPER, WILLOW, ALDER, TALL_WILLOW }
enum Habitat {
	NONE,
	FOREST_EDGE,
	HEDGE,
	BANK,
	HEATH,
	FIELD_EDGE,
	MEADOW,
	RIPARIAN_OUTER,
	RIPARIAN_MID,
	RIPARIAN_NEAR,
	## Alder carr (TASK-223k): flat, wet land within 30 m of a lake (ShoreField.is_carr).
	RIPARIAN_CARR,
}

## ground_at's code deep inside the forest (TASK-275k; no Habitat, habitat_at gives NONE there): no
## shrub, only the ground cover.
const FOREST_FLOOR := 11

const KIND_COUNT := 6
const HABITAT_COUNT := 11
const POINT_SALT := 0x5B01
const VALUE_SALT := 0x5B02
const NOISE_SALT := 0x5B03
const VARIANT_SALT := 0x5B04
const CLUMP_SALT := 0x5B05
## unit() parts of the value hash.
const PART_CHANCE := 0
const PART_KIND := 1
const PART_HEIGHT := 2
const PART_WIDTH := 3
const PART_YAW := 4
const PART_HUE := 5
const PART_VALUE := 6
const PART_PHASE := 7
## The impostors' size floor roll (TASK-253b, SpeckLook.size_floor: a shrub too small to show far
## away grows to the floor and stays when this roll is under the keep share).
const PART_SPECK := 8
## The ground cover's roll (TASK-275k).
const PART_COVER := 9
## Ground cover (TASK-275k): ScatterPlanner's candidates per hex bounding box (sqrt(3) x 2 world
## units) on the forest, the share of them kept on open land, the height range (metres: the
## undergrowth model's 0.8 m x the old scale range).
const COVER_DRAWS := 13.0
const COVER_OPEN_KEEP := 0.3
const COVER_HEIGHT_MIN_M := 0.5
const COVER_HEIGHT_MAX_M := 1.2
const JITTER := 0.8
## Groups (TASK-246): a second, finer value noise (wavelength = CLUMP_WAVELENGTH_SHARE x the scrub
## noise, ~12 m) gathers the open-land shrubs (heath, meadow, field and forest edge) into small
## groups (chance x CLUMP_DENSITY x smoothstep(CLUMP_FROM, CLUMP_TO, noise): mean ~1, ~40 % of
## the land empty) and sets the size of a group: the height position is pow(unit, HEIGHT_SKEW)
## (mostly small, a few large) x lerp(CLUMP_SIZE_MIN, CLUMP_SIZE_MAX, noise), clamped to the
## kind's range.
const CLUMP_WAVELENGTH_SHARE := 0.25
const CLUMP_FROM := 0.45
const CLUMP_TO := 0.65
const CLUMP_DENSITY := 2.4
const CLUMP_SIZE_MIN := 0.5
const CLUMP_SIZE_MAX := 1.5
const HEIGHT_SKEW := 1.7
## Squash / stretch: the crown width of a shrub is its height x the kind's share x
## (WIDTH_MIN + WIDTH_SPAN x unit).
const WIDTH_MIN := 0.7
const WIDTH_SPAN := 0.6
## Blurred forest stand (0-255): from EDGE_FROM to below EDGE_TO a forest edge or clearing, from
## EDGE_TO on the forest interior (no shrubs).
const EDGE_FROM := 8
const EDGE_TO := 247
## The forest edge's open side (TASK-253c): where the blurred stand is below FRONT_BELOW (outside
## the forest, the half of the band that shows) the chance is x FRONT_BOOST – at least one shrub
## per 4 m of edge in front of the mantle – and under the trees (at or above it) x UNDER_SHARE.
const FRONT_BELOW := 128
const FRONT_BOOST := 1.8
const UNDER_SHARE := 0.6
## A crop texel within this many metres of a texel that is not crop is the parcel's edge strip.
const PARCEL_STRIP_M := 3.0
## ParcelMap kinds: NONE, the meadow parcel and the balk; every other kind is a crop.
const PARCEL_NONE := 0
const PARCEL_MEADOW := 7
const PARCEL_BALK := 8
## What _crop_at finds.
const CROP_NONE := 0
const CROP_FIELD := 1
const CROP_BALK := 2
## Scrub noise wavelength (metres) and its use: heath chance x (HEATH_NOISE_MIN + HEATH_NOISE_SPAN
## x noise); meadow chance x smoothstep(MEADOW_NOISE_FROM, MEADOW_NOISE_TO, noise).
const NOISE_WAVELENGTH_M := 50.0
const HEATH_NOISE_MIN := 0.2
const HEATH_NOISE_SPAN := 1.6
const MEADOW_NOISE_FROM := 0.55
const MEADOW_NOISE_TO := 0.85
## Chance of a cell (2.5 m, 1 600 per ha) to hold a shrub, per Habitat: forest edge ~225 / ha,
## hedge ~1 per 2 m of line (the hedge band is one 4 m texel wide), bank ~140 / ha, heath ~80 / ha
## on average, field edge ~130 / ha, meadow at most ~14 / ha inside a scrub patch, the riparian
## zones ~320 / ha (outer, mid) and ~290 / ha (near), about half of them trees.
const HABITAT_CHANCE: Array[float] = [
	0.0, 0.14, 0.78, 0.0875, 0.05, 0.08, 0.009, 0.2, 0.2, 0.18, 0.3
]
## Kind shares per Habitat (low bush, hazel / blackthorn, juniper, willow). Junipers grow on the
## heath only (ShrubField draws the juniper model only in near chunks with heath).
const KIND_SHARES: Array[Vector4] = [
	Vector4(1.0, 0.0, 0.0, 0.0),
	Vector4(0.25, 0.65, 0.0, 0.10),
	Vector4(0.2, 0.75, 0.0, 0.05),
	Vector4(0.1, 0.1, 0.0, 0.8),
	Vector4(0.25, 0.05, 0.7, 0.0),
	Vector4(0.45, 0.5, 0.0, 0.05),
	Vector4(0.6, 0.35, 0.0, 0.05),
	Vector4(0.2, 0.45, 0.0, 0.15),
	Vector4(0.05, 0.15, 0.0, 0.1),
	Vector4(0.05, 0.05, 0.0, 0.2),
	Vector4(0.05, 0.1, 0.0, 0.15),
]
## The shares of the tree kinds (alder, tall willow) per Habitat; with KIND_SHARES they sum to 1.
const TREE_SHARES: Array[Vector2] = [
	Vector2(0.0, 0.0),
	Vector2(0.0, 0.0),
	Vector2(0.0, 0.0),
	Vector2(0.0, 0.0),
	Vector2(0.0, 0.0),
	Vector2(0.0, 0.0),
	Vector2(0.0, 0.0),
	Vector2(0.2, 0.0),
	Vector2(0.5, 0.2),
	Vector2(0.15, 0.55),
	Vector2(0.6, 0.1),
]
## Height range (metres) per Kind.
const KIND_HEIGHT_M: Array[Vector2] = [
	Vector2(0.3, 1.2),
	Vector2(1.2, 3.5),
	Vector2(0.6, 1.8),
	Vector2(1.5, 4.0),
	Vector2(6.0, 13.0),
	Vector2(4.0, 10.0)
]
## Crown width over height per Kind (x WIDTH_MIN..WIDTH_MIN + WIDTH_SPAN per shrub): spreading
## low bushes, upright hazels, columnar junipers, broad willows, rounded alders, spreading tall
## willows.
const KIND_WIDTH_SHARE: Array[float] = [1.3, 0.85, 0.42, 1.15, 0.6, 0.85]
## The model (TreeMeshes species) each Kind is drawn with, and its index in SOURCES.
const SOURCES: Array[StringName] = [&"undergrowth", &"shrub", &"spruce", &"alder"]
const KIND_SOURCE: Array[int] = [0, 1, 2, 1, 3, 3]
## Leaf colour (sRGB) per Kind: fresh low bushes, dark hazel / blackthorn, blue-green juniper,
## silvery willow scrub, dark alder, silvery tall willow.
const KIND_COLORS: Array[Color] = [
	Color("#5f7a38"),
	Color("#43602b"),
	Color("#3a5642"),
	Color("#7b9163"),
	Color("#37552b"),
	Color("#7f9868")
]
## Colour variation per shrub (as TreeSpecies).
const HUE_SHIFT := 0.03
const VALUE_MIN := 0.85
const VALUE_MAX := 1.1

## Grid spacing (world units).
var spacing := 1.0
var masks: VegetationMasks
## The chance of a cell to hold ground cover on the forest (x) and on open land (y).
var cover_chance := Vector2.ZERO
## HABITAT_CHANCE, with the battle look with a denser forest edge (LookPreset vegetation
## `shrub_edge_k`).
var habitat_chance := PackedFloat32Array(HABITAT_CHANCE)
## The town green (TASK-274c; null: none): on its ground `town_shrub` decides, not the habitats.
var green: TownGreenMap

var _lattice := Callable()
var _seed := 0
var _parcels: ParcelMap
var _parcel_bytes := PackedByteArray()
var _parcel_size := Vector2i.ZERO
var _parcel_stride := 1
var _noise_wavelength := 1.0
var _strip := 0.0
var _near_chunk := 1.0


## The rules over `vegetation_masks` (its area is where shrubs may stand); `lattice` is
## Callable(x, z) -> float, the drawn lattice height (MapView.mesh_height_at; the shader's height
## texture); `near_chunk` the mesh layer's chunk size (the model variant is one per near chunk).
func _init(
	vegetation_masks: VegetationMasks,
	lattice: Callable,
	seed_value: int,
	parcels: ParcelMap = null,
	v: Dictionary = {},
	near_chunk: float = 0.25
) -> void:
	masks = vegetation_masks
	_lattice = lattice
	_seed = seed_value & 0xFFFFFFFF
	_parcels = parcels
	var values := v if not v.is_empty() else LookPreset.vegetation()
	spacing = MapScale.to_units(float(values["shrub_cell_m"]))
	_noise_wavelength = MapScale.to_units(NOISE_WAVELENGTH_M)
	_strip = MapScale.to_units(PARCEL_STRIP_M)
	_near_chunk = near_chunk
	cover_chance = cover_chance_of(spacing)
	habitat_chance[Habitat.FOREST_EDGE] *= float(values.get("shrub_edge_k", 1.0))
	if parcels != null:
		_parcel_bytes = parcels.image.get_data()
		_parcel_size = parcels.size_px()
		_parcel_stride = maxi(1, _parcel_bytes.size() / maxi(1, _parcel_size.x * _parcel_size.y))


## The jittered point (world XZ) of a cell.
func point(cell: Vector2i) -> Vector2:
	var h := VegetationHash.cell_hash(_seed, cell, POINT_SALT)
	return VegetationHash.point(h, cell, spacing, JITTER)


## The cells whose centre lies in `rect` (a chunk's cells).
func cells_of(rect: Rect2) -> Rect2i:
	return VegetationHash.cells_of(rect, spacing)


## The shrubs whose point lies in `rect` (end exclusive), in cell order.
func plan_rect(rect: Rect2) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var first := Vector2i((rect.position / spacing).floor()) - Vector2i.ONE
	var last := Vector2i((rect.end / spacing).ceil())
	for j in range(first.y, last.y + 1):
		for i in range(first.x, last.x + 1):
			var p := point(Vector2i(i, j))
			if not rect.has_point(p):
				continue
			var shrub := cell_shrub(Vector2i(i, j))
			if not shrub.is_empty():
				result.append(shrub)
	return result


## The ground cover's chance per cell of `cell_spacing` world units on the forest (x) and on open
## land (y): COVER_DRAWS per hex bounding box.
static func cover_chance_of(cell_spacing: float) -> Vector2:
	var forest := COVER_DRAWS * cell_spacing * cell_spacing / (Hex.SQRT3 * 2.0)
	return Vector2(forest, forest * COVER_OPEN_KEEP)


## The habitat of the shrubs at world point `p` (Habitat.NONE where nothing may stand, deep inside
## the forest too).
func habitat_at(p: Vector2) -> Habitat:
	var ground := ground_at(p)
	return Habitat.NONE if ground == FOREST_FLOOR else ground as Habitat


## The habitat at world point `p` as the ground cover sees it: habitat_at, but FOREST_FLOOR deep
## inside the forest.
func ground_at(p: Vector2) -> int:
	var code := masks.habitat_at(p.x, p.y)
	if code == VegetationMasks.Habitat.KEEP_OFF:
		return Habitat.NONE
	var field_edge := _field_edge(p)
	if field_edge < 0:
		return Habitat.NONE
	var forest := masks.forest_at(p.x, p.y)
	if forest >= EDGE_TO:
		return FOREST_FLOOR
	if forest >= EDGE_FROM:
		return Habitat.FOREST_EDGE
	# The open marsh round a mouth (BANK, TASK-229) carries reeds, not carr.
	if code != VegetationMasks.Habitat.BANK and _carr_at(p):
		return Habitat.RIPARIAN_CARR
	return _open_habitat(code, field_edge > 0)


## Whether `p` (world units) is alder carr ground: flat, wet land within the lake band
## (ShoreField), where the land cover carries no forest and no crop (the caller's checks).
func _carr_at(p: Vector2) -> bool:
	if masks.shore == null:
		return false
	var s := masks.shore.sample(p * MapScale.metres_per_unit)
	return not s.is_empty() and ShoreField.is_carr(s["depth"], s["slope"])


## 1 on a balk or a crop parcel's edge strip (within PARCEL_STRIP_M of a point that is not
## crop), -1 inside a crop parcel, 0 off the parcels.
func _field_edge(p: Vector2) -> int:
	var parcel := _crop_at(p)
	if parcel == CROP_NONE:
		return 0
	if parcel == CROP_BALK:
		return 1
	var offsets: Array[Vector2] = [
		Vector2(_strip, 0.0), Vector2(-_strip, 0.0), Vector2(0.0, _strip), Vector2(0.0, -_strip)
	]
	for offset in offsets:
		if _crop_at(p + offset) != CROP_FIELD:
			return 1
	return -1


## What the parcels hold at `p`: a crop (CROP_FIELD), a balk, or nothing – unpainted, a meadow
## parcel, or a parcel texel where the land cover carries no parcel (VegetationMasks' flags: the
## raw ParcelMap image is not clipped by the cover).
func _crop_at(p: Vector2) -> int:
	if _parcels == null:
		return CROP_NONE
	var m := p * MapScale.metres_per_unit - _parcels.origin_m
	var q := Vector2i((m / _parcels.metres_per_pixel).floor())
	if q.x < 0 or q.y < 0 or q.x >= _parcel_size.x or q.y >= _parcel_size.y:
		return CROP_NONE
	var at := (q.y * _parcel_size.x + q.x) * _parcel_stride
	var kind := _parcel_bytes[at]
	if kind == PARCEL_NONE or kind == PARCEL_MEADOW:
		return CROP_NONE
	var real := _parcel_stride >= 3 and _parcel_bytes[at + 2] > 0
	var flag := VegetationMasks.NO_REAL_PARCEL if real else VegetationMasks.NO_STRIP_PARCEL
	if (masks.texel_byte(p.x, p.y) & flag) != 0:
		return CROP_NONE
	return CROP_BALK if kind == PARCEL_BALK else CROP_FIELD


func _on_crop(p: Vector2) -> bool:
	return _crop_at(p) != CROP_NONE


## The habitat of open land (no forest edge) with mask `code`, `field_edge` on a parcel edge.
static func _open_habitat(code: int, field_edge: bool) -> Habitat:
	match code:
		VegetationMasks.Habitat.HEDGE:
			return Habitat.HEDGE
		VegetationMasks.Habitat.BANK:
			return Habitat.BANK
		VegetationMasks.Habitat.HEATH:
			return Habitat.HEATH
		VegetationMasks.Habitat.RIPARIAN_OUTER:
			return Habitat.RIPARIAN_OUTER
		VegetationMasks.Habitat.RIPARIAN_MID:
			return Habitat.RIPARIAN_MID
		VegetationMasks.Habitat.RIPARIAN_NEAR:
			return Habitat.RIPARIAN_NEAR
	var edge := field_edge or code == VegetationMasks.Habitat.FIELD_EDGE
	return Habitat.FIELD_EDGE if edge else Habitat.MEADOW


## The chance of a cell at `p` in `habitat` (the noise-driven ones vary over the map).
func chance(habitat: Habitat, p: Vector2) -> float:
	var base := habitat_chance[habitat]
	if habitat == Habitat.HEATH or habitat == Habitat.MEADOW:
		var n := VegetationHash.value_noise(_seed, p.x, p.y, _noise_wavelength, NOISE_SALT)
		if habitat == Habitat.HEATH:
			return base * (HEATH_NOISE_MIN + HEATH_NOISE_SPAN * n) * _clump_density(p)
		return base * smoothstep(MEADOW_NOISE_FROM, MEADOW_NOISE_TO, n) * _clump_density(p)
	if habitat == Habitat.FOREST_EDGE:
		var side := FRONT_BOOST if masks.forest_at(p.x, p.y) < FRONT_BELOW else UNDER_SHARE
		return base * _clump_density(p) * side
	if habitat == Habitat.FIELD_EDGE:
		return base * _clump_density(p)
	return base


## The group noise at p (0-1), see CLUMP_WAVELENGTH_SHARE.
func clump_noise(p: Vector2) -> float:
	return VegetationHash.value_noise(
		_seed, p.x, p.y, _noise_wavelength * CLUMP_WAVELENGTH_SHARE, CLUMP_SALT
	)


func _clump_density(p: Vector2) -> float:
	return CLUMP_DENSITY * smoothstep(CLUMP_FROM, CLUMP_TO, clump_noise(p))


## The shrub of a grid cell, {} when it holds none: {cell, position (world, y: lattice height),
## habitat, kind, cover (ground cover, TASK-275k), height_m, width_m, height, width (world units),
## yaw, source (TreeMeshes species), variant, hue, value, phase}. Thread-safe.
func cell_shrub(cell: Vector2i) -> Dictionary:
	var p := point(cell)
	if not masks.area.has_point(p):
		return {}
	var h := VegetationHash.cell_hash(_seed, cell, VALUE_SALT)
	var town := town_shrub(p, VegetationHash.unit(h, PART_CHANCE))
	var ground: int = Habitat.NONE if town >= 0 else ground_at(p)
	if town <= 0 and ground == Habitat.NONE:
		return {}
	var habitat := Habitat.NONE if ground == FOREST_FLOOR else ground as Habitat
	var cover := false
	if town > 0:
		cover = false
	elif ground == FOREST_FLOOR or VegetationHash.unit(h, PART_CHANCE) >= chance(habitat, p):
		# No shrub: the ground cover's own roll (TASK-275k).
		var forest := masks.forest_at(p.x, p.y) >= FRONT_BELOW
		if VegetationHash.unit(h, PART_COVER) >= (cover_chance.x if forest else cover_chance.y):
			return {}
		cover = true
	# Off the buildings (TASK-195b): before the lattice and the shape.
	if BuildingMask.blocks(p.x, p.y):
		return {}
	var y: float = _lattice.call(p.x, p.y)
	if y < ScatterPlanner.MIN_TREE_GROUND:
		return {}
	var pick := VegetationHash.unit(h, PART_KIND)
	var kind := Kind.LOW_BUSH if cover else pick_kind(habitat, pick)
	if town > 0:
		kind = town_kind(green.rules.scrub_kinds_by_habitat[town], pick)
	var height_m := 0.0
	if cover:
		height_m = lerpf(
			COVER_HEIGHT_MIN_M, COVER_HEIGHT_MAX_M, VegetationHash.unit(h, PART_HEIGHT)
		)
	else:
		var range_m: Vector2 = KIND_HEIGHT_M[kind]
		if town > 0 and kind == Kind.JUNIPER:
			range_m = green.rules.thuja_height_m
		var grown := (
			pow(VegetationHash.unit(h, PART_HEIGHT), HEIGHT_SKEW)
			* lerpf(CLUMP_SIZE_MIN, CLUMP_SIZE_MAX, clump_noise(p))
		)
		height_m = lerpf(range_m.x, range_m.y, clampf(grown, 0.0, 1.0))
	var width_m := (
		height_m
		* KIND_WIDTH_SHARE[kind]
		* (WIDTH_MIN + WIDTH_SPAN * VegetationHash.unit(h, PART_WIDTH))
	)
	return {
		"cell": cell,
		"position": Vector3(p.x, y, p.y),
		"habitat": habitat,
		"town": maxi(town, 0),
		"kind": kind,
		"cover": cover,
		"height_m": height_m,
		"width_m": width_m,
		"height": MapScale.to_units(height_m),
		"width": MapScale.to_units(width_m),
		"yaw": VegetationHash.unit(h, PART_YAW) * TAU,
		"source": SOURCES[KIND_SOURCE[kind]],
		"variant": variant_of(cell),
		"hue": (VegetationHash.unit(h, PART_HUE) * 2.0 - 1.0) * HUE_SHIFT,
		"value": lerpf(VALUE_MIN, VALUE_MAX, VegetationHash.unit(h, PART_VALUE)),
		"phase": VegetationHash.unit(h, PART_PHASE),
	}


## The TownGreenRules.Habitat whose shrub stands at `p` for the cell's `roll`; 0: none here; -1:
## the habitats of the open country decide (off the town ground and in the villages, not on a
## sidewalk). Lawns carry the thujas of the gardens alone, close to a house and off the street;
## no town shrub stands on a field parcel; scrub stands in groups (clump_noise).
func town_shrub(p: Vector2, roll: float) -> int:
	if green == null:
		return -1
	var at := green.cell_of(p)
	if at < 0:
		return -1
	if _town_grows(at, p, roll):
		var bare := green.ground_class(at) == 0 and ground_at(p) == Habitat.NONE
		return -1 if bare else green.habitat(at)
	return 0 if green.takes(at) or green.keep(at) >= TownGreenRules.Keep.PAVED else -1


func _town_grows(at: int, p: Vector2, roll: float) -> bool:
	var found := green.habitat(at)
	var garden := found == TownGreenRules.Habitat.GARDEN
	var lawn := green.ground_class(at) == TownGroundRules.Ground.LAWN and not garden
	if found == 0 or (lawn and green.rules.lawn_scrub <= 0.0):
		return false
	if garden and green.house(at) < TownGreenMap.BY_HOUSE:
		return false
	var wild := found in [TownGreenRules.Habitat.WASTE, TownGreenRules.Habitat.ROUGH]
	var density := _clump_density(p) if wild or lawn else 1.0
	if lawn:
		density *= green.rules.lawn_scrub
	var least := TownGreenRules.Keep.TREES if garden else TownGreenRules.Keep.PLANTS
	return (
		roll < green.rules.scrub_chance(found, spacing * MapScale.metres_per_unit) * density
		and green.keep(at) < least
		and not green.by_field(p, _on_crop)
	)


## The Kind for cumulative shares of low bushes, hazels and willow scrub; the rest thujas (the
## juniper's model).
static func town_kind(upto: Vector3, roll: float) -> Kind:
	if roll < upto.x:
		return Kind.LOW_BUSH
	if roll < upto.y:
		return Kind.HAZEL
	return Kind.WILLOW if roll < upto.z else Kind.JUNIPER


## The compute pass's values of the towns (ShrubField.RULES_FIELDS town_*).
func town_values() -> Dictionary:
	var out := TownGreenMap.block_values(green)
	if green == null:
		return out
	var chances := PackedFloat32Array()
	for k in TownGreenRules.Habitat.size():
		chances.append(green.rules.scrub_chance(k, spacing * MapScale.metres_per_unit))
	out[&"town_scrub_chance"] = chances
	out[&"town_lawn_scrub"] = green.rules.lawn_scrub
	out[&"town_scrub_kinds"] = green.rules.scrub_kinds_by_habitat
	var tall := green.rules.thuja_height_m
	out[&"town_thuja_height"] = Vector2(MapScale.to_units(tall.x), MapScale.to_units(tall.y))
	return out


## The size floor roll of the shrub of `cell` (PART_SPECK of its value hash).
func speck_roll(cell: Vector2i) -> float:
	return VegetationHash.unit(VegetationHash.cell_hash(_seed, cell, VALUE_SALT), PART_SPECK)


## The Kind a roll in [0, 1) picks in `habitat`.
static func pick_kind(habitat: Habitat, roll: float) -> Kind:
	var shares: Vector4 = KIND_SHARES[habitat]
	var acc := 0.0
	for k in 4:
		acc += shares[k]
		if roll < acc:
			return k as Kind
	var trees: Vector2 = TREE_SHARES[habitat]
	acc += trees.x
	if roll < acc:
		return Kind.ALDER
	acc += trees.y
	if roll < acc:
		return Kind.TALL_WILLOW
	return Kind.WILLOW


## The model variant of a cell: one per near-layer chunk (one mesh per near chunk; the impostors
## pick the same atlas row).
func variant_of(cell: Vector2i) -> int:
	var centre := (Vector2(cell) + Vector2(0.5, 0.5)) * spacing
	return chunk_variant(Vector2i((centre / _near_chunk).floor()))


## The model variant of a near-layer chunk.
func chunk_variant(chunk: Vector2i) -> int:
	var h := VegetationHash.cell_hash(_seed, chunk, VARIANT_SALT)
	return mini(int(VegetationHash.unit(h, 0) * TreeMeshes.VARIANTS), TreeMeshes.VARIANTS - 1)


## The shader inputs of the rules (shrub_rules.gdshaderinc): seed, grid, tables, masks, parcels.
func bind(material: ShaderMaterial) -> void:
	masks.bind(material)
	material.set_shader_parameter(&"shrub_seed", _seed)
	material.set_shader_parameter(&"spacing", spacing)
	material.set_shader_parameter(&"noise_wavelength", _noise_wavelength)
	material.set_shader_parameter(&"parcel_strip", _strip)
	material.set_shader_parameter(&"near_chunk", _near_chunk)
	material.set_shader_parameter(&"min_ground", ScatterPlanner.MIN_TREE_GROUND)
	material.set_shader_parameter(&"metres_per_unit", MapScale.metres_per_unit)
	material.set_shader_parameter(&"cover_chance", cover_chance)
	material.set_shader_parameter(&"habitat_chance", habitat_chance)
	var shares := PackedVector4Array()
	for s in KIND_SHARES:
		shares.append(s)
	material.set_shader_parameter(&"kind_shares", shares)
	material.set_shader_parameter(&"tree_shares", PackedVector2Array(TREE_SHARES))
	var heights := PackedVector2Array()
	for r in KIND_HEIGHT_M:
		heights.append(Vector2(MapScale.to_units(r.x), MapScale.to_units(r.y)))
	material.set_shader_parameter(&"kind_heights", heights)
	material.set_shader_parameter(&"kind_width_share", PackedFloat32Array(KIND_WIDTH_SHARE))
	var colors := PackedVector3Array()
	var value := float(LookPreset.vegetation()["shrub_value"])
	for c in KIND_COLORS:
		var linear := c.srgb_to_linear() * value
		colors.append(Vector3(linear.r, linear.g, linear.b))
	material.set_shader_parameter(&"kind_colors", colors)
	var has_parcels := _parcels != null
	material.set_shader_parameter(&"use_parcels", has_parcels)
	if has_parcels:
		material.set_shader_parameter(&"parcels", _parcels.texture())
		material.set_shader_parameter(&"parcel_origin_m", _parcels.origin_m)
		material.set_shader_parameter(&"parcel_metres_per_pixel", _parcels.metres_per_pixel)
