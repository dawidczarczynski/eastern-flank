class_name AreaTreeRules
extends RefCounted
## Where the scattered trees of the real-scale countryside stand (TASK-275k): the GDScript reference
## of the GPU-placed area trees (AreaTreeField, assets/shaders/area_trees.gdshaderinc). Until
## TASK-275k ScatterPlanner planned them per hex on the CPU (its `trees` – the odd tree on open land
## and the planned trees on the forest – and `young_trees` along the forest outline); this rule
## puts the same density on a jittered grid in world space, one candidate per cell, a pure function
## of (seed, cell) and the map textures the shrubs read (VegetationMasks, ParcelMap, the drawn
## lattice height) – no plan, no random number generator:
##
## - a cell is a tree candidate (TREE_SHARE of the cells, like ScatterPlanner's COVER_TREE_DRAWS)
##   or an edge candidate (the rest, COVER_EDGE_DRAWS);
## - a tree candidate stands on the forest (the blurred stand at least FOREST_FROM) and on open
##   land with OPEN_KEEP, never within CLEARING_RADIUS of a hex centre (the unit's clearing);
## - an edge candidate is a young tree when the forest test differs EDGE_REACH away along one of
##   the axes (a keep-off texel there counts as forest: no outline along the ribbons cut through
##   a stand), on the forest side, with EDGE_TREE_SHARE;
## - nothing on KEEP_OFF texels (road / river ribbons with their clearance, bridges, built-up land,
##   open water), on a crop, ploughed or meadow parcel, on a building (BuildingMask), or below the
##   shore (MIN_GROUND);
## - conifer by the height (ScatterPlanner's HIGH_GROUND rule), species by LookPreset's shares,
##   size, yaw and colour as TreeSpecies.
##
## The shader does the same with the same constants (tests/unit/test_area_trees.gd compares them
## and fixes the values of a few cells). Cosmetic only: nothing in the game state reads it.

enum Kind { NONE, FOREST, OPEN, YOUNG }

const POINT_SALT := TreeTrunks.AREA_SALT
const VALUE_SALT := TreeTrunks.AREA_VALUE_SALT
## unit() parts of the value hash.
const PART_ROLE := TreeTrunks.PART_ROLE
const PART_KEEP := TreeTrunks.PART_KEEP
const PART_SIZE := 2
const PART_HEIGHT := 3
const PART_CONIFER := 4
const PART_SPECIES := 5
const PART_VARIANT := 6
const PART_YAW := 7
const PART_HUE := 8
const PART_VALUE := 9
const PART_SATURATION := 10
const PART_PHASE := 11
const PART_AUTUMN := 12
const PART_AUTUMN_HUE := 13
const JITTER := TreeTrunks.JITTER
## ScatterPlanner's candidates per hex bounding box (sqrt(3) x 2 world units): COVER_TREE_DRAWS
## tree candidates and COVER_EDGE_DRAWS edge candidates.
const TREE_DRAWS := TreeTrunks.AREA_TREE_DRAWS
const EDGE_DRAWS := TreeTrunks.AREA_EDGE_DRAWS
const TREE_SHARE := TreeTrunks.AREA_TREE_SHARE
## ScatterPlanner: PLAINS_TREES / FOREST_TREES x PLAINS_TREE_CHANCE.
const OPEN_KEEP := TreeTrunks.AREA_OPEN_KEEP
const EDGE_TREE_SHARE := TreeTrunks.AREA_EDGE_SHARE
## World units (hexes): ScatterPlanner.CLEARING_RADIUS, COVER_EDGE_REACH.
const CLEARING_RADIUS := TreeTrunks.AREA_CLEARING
const EDGE_REACH := 0.12
## The blurred forest stand (VegetationMasks, 0-255) from which a point is forest.
const FOREST_FROM := 128
const KEEP_OFF := 255
## ParcelMap kinds a tree may stand on: none and the balk (ParcelMap.blocks_standing_exact).
const PARCEL_NONE := 0
const PARCEL_BALK := 8
const MIN_GROUND := 0.05
const HIGH_GROUND := 0.6
## Conifer chance on high (x) and low (y) ground (ScatterPlanner).
const CONIFER_CHANCE := Vector2(0.8, 0.35)
## Scale (min, span) of a tree and of a young tree (ScatterPlanner), height factor min and span.
const TREE_SCALE := Vector2(0.7, 0.6)
const YOUNG_SCALE := Vector2(0.4, 0.2)
const HEIGHT_MIN := 0.9
const HEIGHT_SPAN := 0.3

## Grid spacing (world units): one candidate per cell at ScatterPlanner's density per hex.
var spacing := 1.0
var masks: VegetationMasks
## Cumulative shares: x pine among the conifers, y birch and z birch + oak among the deciduous
## trees, w the autumn share.
var shares := Vector4.ZERO

## The town ground (TASK-274c; null: none): its cells belong to TownTreeRules.
var green: TownGreenMap

var _lattice := Callable()
var _seed := 0
var _parcels: ParcelMap
var _parcel_bytes := PackedByteArray()
var _parcel_size := Vector2i.ZERO
var _parcel_stride := 1


## The rules over `vegetation_masks` (its area is where trees may stand); `lattice` is
## Callable(x, z) -> float, the drawn lattice height (the shader's height texture).
func _init(
	vegetation_masks: VegetationMasks, lattice: Callable, seed_value: int, parcels: ParcelMap = null
) -> void:
	masks = vegetation_masks
	_lattice = lattice
	_seed = seed_value & 0xFFFFFFFF
	_parcels = parcels
	spacing = spacing_of()
	if parcels != null:
		_parcel_bytes = parcels.image.get_data()
		_parcel_size = parcels.size_px()
		_parcel_stride = maxi(1, _parcel_bytes.size() / maxi(1, _parcel_size.x * _parcel_size.y))
	var pine := LookPreset.share(&"pine", TreeSpecies.SHARES[&"pine"])
	var spruce := LookPreset.share(&"spruce", TreeSpecies.SHARES[&"spruce"])
	var birch := LookPreset.share(&"birch", TreeSpecies.SHARES[&"birch"])
	var oak := LookPreset.share(&"oak", TreeSpecies.SHARES[&"oak"])
	var alder := LookPreset.share(&"alder", TreeSpecies.SHARES[&"alder"])
	var deciduous := maxf(birch + oak + alder, 1.0e-6)
	shares = Vector4(
		pine / maxf(pine + spruce, 1.0e-6),
		birch / deciduous,
		(birch + oak) / deciduous,
		LookPreset.autumn_share()
	)


## The grid spacing (world units): (TREE_DRAWS + EDGE_DRAWS) candidates per hex bounding box.
static func spacing_of() -> float:
	var box := Hex.SQRT3 * Hex.SIZE * 2.0 * Hex.SIZE
	return sqrt(box / float(TREE_DRAWS + EDGE_DRAWS))


## The jittered point (world XZ) of a cell.
func point(cell: Vector2i) -> Vector2:
	return VegetationHash.point(
		VegetationHash.cell_hash(_seed, cell, POINT_SALT), cell, spacing, JITTER
	)


## The trees whose point lies in `rect` (end exclusive), in cell order.
func plan_rect(rect: Rect2) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var first := Vector2i((rect.position / spacing).floor()) - Vector2i.ONE
	var last := Vector2i((rect.end / spacing).ceil())
	for j in range(first.y, last.y + 1):
		for i in range(first.x, last.x + 1):
			var p := point(Vector2i(i, j))
			if not rect.has_point(p):
				continue
			var tree := cell_tree(Vector2i(i, j))
			if not tree.is_empty():
				result.append(tree)
	return result


## Whether the point is forest (the blurred stand).
func is_forest(p: Vector2) -> bool:
	return masks.forest_at(p.x, p.y) >= FOREST_FROM


## Distance (world units) from `p` to the nearest hex centre.
static func hex_centre_distance(p: Vector2) -> float:
	var c := Hex.to_world(Hex.from_world(Vector3(p.x, 0.0, p.y), Hex.SIZE), Hex.SIZE)
	return p.distance_to(Vector2(c.x, c.z))


## Whether a parcel keeps a tree off `p`: a crop, ploughed or meadow parcel where the land cover
## carries parcels (the habitat texel's flags, as ShrubRules._crop_at).
func parcel_blocks(p: Vector2) -> bool:
	if _parcels == null:
		return false
	var m := p * MapScale.metres_per_unit - _parcels.origin_m
	var q := Vector2i((m / _parcels.metres_per_pixel).floor())
	if q.x < 0 or q.y < 0 or q.x >= _parcel_size.x or q.y >= _parcel_size.y:
		return false
	var at := (q.y * _parcel_size.x + q.x) * _parcel_stride
	var kind := _parcel_bytes[at]
	if kind == PARCEL_NONE or kind == PARCEL_BALK:
		return false
	var real := _parcel_stride >= 3 and _parcel_bytes[at + 2] > 0
	var flag := VegetationMasks.NO_REAL_PARCEL if real else VegetationMasks.NO_STRIP_PARCEL
	return (masks.texel_byte(p.x, p.y) & flag) == 0


## The kind of tree a cell holds by the map (before the building, parcel and shore tests), and
## whether its point is forest.
func kind_at(cell: Vector2i, p: Vector2) -> Kind:
	if not masks.area.has_point(p) or masks.texel_byte(p.x, p.y) == KEEP_OFF or _on_town_ground(p):
		return Kind.NONE
	var h := VegetationHash.cell_hash(_seed, cell, VALUE_SALT)
	var forest := is_forest(p)
	if VegetationHash.unit(h, PART_ROLE) < TREE_SHARE:
		if hex_centre_distance(p) < CLEARING_RADIUS:
			return Kind.NONE
		if forest:
			return Kind.FOREST
		return Kind.OPEN if VegetationHash.unit(h, PART_KEEP) < OPEN_KEEP else Kind.NONE
	if not forest or VegetationHash.unit(h, PART_KEEP) >= EDGE_TREE_SHARE:
		return Kind.NONE
	var r := EDGE_REACH
	var inside := (
		_beyond_is_stand(p + Vector2(r, 0.0))
		and _beyond_is_stand(p - Vector2(r, 0.0))
		and _beyond_is_stand(p + Vector2(0.0, r))
		and _beyond_is_stand(p - Vector2(0.0, r))
	)
	return Kind.NONE if inside else Kind.YOUNG


## Whether the towns' own trees decide at `p` (TownTreeRules) or a sidewalk is there.
func _on_town_ground(p: Vector2) -> bool:
	var at := green.cell_of(p) if green != null else -1
	return at >= 0 and (green.takes(at) or green.keep(at) >= TownGreenRules.Keep.PAVED)


## The edge test's neighbour point: forest, or keep-off (a road or river ribbon cut through the
## stand is no forest outline: ScatterPlanner read the land cover there, forest on both sides).
func _beyond_is_stand(p: Vector2) -> bool:
	return is_forest(p) or masks.texel_byte(p.x, p.y) == KEEP_OFF


## The tree of a grid cell, {} when it holds none: {cell, position (world, y: lattice height),
## kind (Kind), conifer, species (TreeSpecies.all() index), variant, scale, height_scale, yaw,
## custom (hue shift, value, saturation, phase: TreeSpecies' INSTANCE_CUSTOM)}. Thread-safe.
func cell_tree(cell: Vector2i) -> Dictionary:
	var p := point(cell)
	var kind := kind_at(cell, p)
	if kind == Kind.NONE or parcel_blocks(p) or BuildingMask.blocks(p.x, p.y):
		return {}
	var y: float = _lattice.call(p.x, p.y)
	if y < MIN_GROUND:
		return {}
	var h := VegetationHash.cell_hash(_seed, cell, VALUE_SALT)
	var conifer_chance := CONIFER_CHANCE.x if y > HIGH_GROUND else CONIFER_CHANCE.y
	var conifer := VegetationHash.unit(h, PART_CONIFER) < conifer_chance
	var roll := VegetationHash.unit(h, PART_SPECIES)
	var species := 0
	if conifer:
		species = 0 if roll < shares.x else 1
	else:
		species = 2 if roll < shares.y else (3 if roll < shares.z else 4)
	var range_of := YOUNG_SCALE if kind == Kind.YOUNG else TREE_SCALE
	var s := range_of.x + range_of.y * VegetationHash.unit(h, PART_SIZE)
	var hue := (VegetationHash.unit(h, PART_HUE) * 2.0 - 1.0) * TreeSpecies.HUE_SHIFT
	if not conifer and VegetationHash.unit(h, PART_AUTUMN) < shares.w:
		hue = lerpf(
			TreeSpecies.AUTUMN_HUE_MIN,
			TreeSpecies.AUTUMN_HUE_MAX,
			VegetationHash.unit(h, PART_AUTUMN_HUE)
		)
	return {
		"cell": cell,
		"position": Vector3(p.x, y, p.y),
		"kind": kind,
		"conifer": conifer,
		"species": species,
		"variant":
		mini(
			int(VegetationHash.unit(h, PART_VARIANT) * TreeMeshes.VARIANTS), TreeMeshes.VARIANTS - 1
		),
		"scale": s,
		"height_scale": s * (HEIGHT_MIN + HEIGHT_SPAN * VegetationHash.unit(h, PART_HEIGHT)),
		"yaw": VegetationHash.unit(h, PART_YAW) * TAU,
		"custom":
		Color(
			hue,
			lerpf(TreeSpecies.VALUE_MIN, TreeSpecies.VALUE_MAX, VegetationHash.unit(h, PART_VALUE)),
			lerpf(
				TreeSpecies.SATURATION_MIN,
				TreeSpecies.SATURATION_MAX,
				VegetationHash.unit(h, PART_SATURATION)
			),
			VegetationHash.unit(h, PART_PHASE)
		),
	}


## The shader inputs of the rules (area_trees.gdshaderinc) as {uniform name: value}.
func values() -> Dictionary:
	var result := {
		&"area_seed": _seed,
		&"area_spacing": spacing,
		&"area_shares": shares,
		&"use_parcels": _parcels != null,
		&"metres_per_unit": MapScale.metres_per_unit,
		&"mask_area":
		Vector4(masks.area.position.x, masks.area.position.y, masks.area.end.x, masks.area.end.y),
		&"mask_per_unit": masks.per_unit,
	}
	if _parcels != null:
		result[&"parcel_origin_m"] = _parcels.origin_m
		result[&"parcel_metres_per_pixel"] = _parcels.metres_per_pixel
	return result
