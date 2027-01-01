class_name TownGreenRules
extends Resource
## The numbers of the town plants and places (TASK-274c): which cells of the town ground (ADR 0048)
## grow what, how dense, and how far from houses and paving. data/visuals/town_green.tres. Look
## only: no game rule reads it. Lengths are metres, densities are items per hectare of free ground.
## Arrays named `*_by_habitat` have one entry per Habitat.

## What grows on a cell.
enum Habitat { NONE, ESTATE, PARK, GARDEN, WASTE, ROUGH }
## What the polygon of an area makes of its cells; DEFAULT: the zone and class decide.
enum Place { DEFAULT, PARK, CEMETERY, ALLOTMENT, SQUARE, PLAIN, SCRUB }
## The keep-off levels of TownGreenMap, each includes the ones before: only estate trees keep off,
## all trees, every plant of the towns (a carriageway or path, the room for a sidewalk), also the
## plants of the open country (a sidewalk or bay that is really there).
enum Keep { FREE, ESTATE, TREES, PLANTS, PAVED }

const PATH := "res://data/visuals/town_green.tres"
## Rows of `habitat_by_zone`: the classes 5 (lawn), 6 (rough grass) and 7 (scrub).
const SOFT_FIRST := 5
const SOFT_COUNT := 3
## `habitat_by_place`: the zone and class decide.
const BY_ZONE := -1

static var _shipped: TownGreenRules
static var _active: TownGreenRules
static var _load_mutex := Mutex.new()

## Habitat per zone (rows, TownGroundRules.Zone) and soft class (three a row).
@export var habitat_by_zone: PackedInt32Array
## Zones where the plants of the open country grow on as they were (1: none and the villages);
## elsewhere the town's own take their place.
@export var open_by_zone: PackedByteArray
## Gardens lie round the houses: trees stand within `garden_house_m` of a footprint, thujas within
## `thuja_house_m`; lawn further out is an open meadow.
@export var garden_house_m := 25.0
@export var thuja_house_m := 14.0
## Clearance of the towns' trees and shrubs to a field parcel.
@export var field_edge_m := 8.0
## Habitat per Place, BY_ZONE = the table above.
@export var habitat_by_place: PackedInt32Array
@export var park_tags: PackedStringArray
@export var cemetery_tags: PackedStringArray
@export var allotment_tags: PackedStringArray
@export var square_tags: PackedStringArray
## Areas without trees and shrubs.
@export var plain_tags: PackedStringArray
@export var scrub_tags: PackedStringArray

@export_group("Trees")
## Side of a cell of the tree grid: at most one tree each.
@export var tree_cell_m := 10.0
@export var trees_by_habitat: PackedFloat32Array
## 1 where trees stand in clumps (the half of the land where a noise of `clump_wave_m` is high).
@export var clumps_by_habitat: PackedByteArray
@export var clump_wave_m := 60.0
## Lowest and highest tree, and the cumulative shares of birch, oak (oak, lime, maple), alder and
## spruce (the rest is pine).
@export var tree_height_by_habitat: PackedVector2Array
@export var tree_shares_by_habitat: PackedVector4Array
## Free ground between a tree and a footprint, on estates and elsewhere; between a tree and any
## paving.
@export var estate_footprint_m := 6.0
@export var footprint_m := 4.0
@export var paving_m := 3.0
## No tree on a strip with hard ground within this distance on two opposite sides: the lane between
## two car parks (battle look only; 0: only off the hard ground itself).
@export var tree_hard_m := 0.0
## Street trees on the green strip: zones, spacing, distance from other streets, height (share of
## the species' height), cumulative shares of birch and oak.
@export var street_tree_by_zone: PackedByteArray
@export var street_spacing_m := 10.0
@export var street_junction_m := 6.0
@export var street_size := Vector2(0.45, 0.65)
@export var street_shares := Vector2(0.1, 0.9)
## Shift of a tree along its slot (share of the spacing).
@export var street_jitter := 0.05
## The narrowest green strip that holds a tree.
@export var street_strip_m := 1.4
## Fruit trees of the allotments, as the street trees; two per plot.
@export var orchard_spacing_m := 7.5
@export var orchard_width_m := 2.0
@export var orchard_jitter := 0.3
@export var orchard_size := Vector2(0.24, 0.36)

@export_group("Shrubs")
## Shrubs per hectare (thujas in the gardens) and the cumulative shares of low bushes, hazels and
## willow scrub; the rest are thujas.
@export var scrub_by_habitat: PackedFloat32Array
@export var scrub_kinds_by_habitat: PackedVector3Array
## Share of `scrub_by_habitat` that grows on mown lawns too, in groups; 0: none there.
@export var lawn_scrub := 0.0
@export var thuja_height_m := Vector2(1.5, 4.5)

@export_group("Hedges")
## Clipped hedges behind the sidewalks of these zones and of the parks: share of the stretches,
## their length, the gap at each end, size and distance from the sidewalk.
@export var hedge_by_zone: PackedByteArray
@export var hedge_share := 0.2
@export var hedge_stretch_m := 24.0
@export var hedge_gap_m := 2.0
@export var hedge_size_m := Vector2(0.7, 1.0)
@export var hedge_off_m := 0.5
@export var hedge_house_m := 1.5

@export_group("Weeds")
## Goldenrod and weeds on rough grass and scrub (HIGH only): clumps per square metre and how far
## they are drawn; 0 for either: none at all.
@export var herb_per_m2 := 0.4
@export var herb_range_m := 120.0
## Share of the density per habitat; they stand in patches of about `herb_patch_m`.
@export var herb_share_by_habitat: PackedFloat32Array
@export var herb_patch_m := 18.0
## Share of the patches that is goldenrod, heights (lowest, highest) of goldenrod and weeds.
@export var herb_goldenrod := 0.45
@export var herb_goldenrod_m := Vector2(0.8, 1.4)
@export var herb_weed_m := Vector2(0.4, 0.9)

@export_group("Lawns")
## Short tufts on lawns and rough grass (battle look only): tufts per square metre and how far they
## are drawn; 0 for either: none. Their heights (lowest, highest) on a lawn and on rough grass.
@export var lawn_per_m2 := 0.0
@export var lawn_range_m := 0.0
@export var lawn_height_m := Vector2(0.06, 0.14)
@export var lawn_rough_m := Vector2(0.14, 0.34)

@export_group("Flower beds")
## Clumps of flowers per square metre of a bed and how far they are drawn (HIGH only); 0 for
## either: none.
@export var flower_per_m2 := 6.0
@export var flower_range_m := 100.0
@export var flower_height_m := Vector2(0.25, 0.5)
## Beds in parks and squares: at most one per cell of this side, in this share of the cells.
@export var bed_cell_m := 40.0
@export var bed_share := 0.5
@export var bed_size_m := Vector2(4.4, 2.2)
## A concrete planter on paved squares: length, width, height.
@export var planter_size_m := Vector3(2.0, 0.9, 0.5)
@export var bed_house_m := 3.0

@export_group("Places")
## How far graves, sheds, hedges, playgrounds and goals are drawn.
@export var place_range_m := 250.0
## Beyond this a grave is only its stone.
@export var grave_lite_m := 110.0
@export var grave_row_m := 2.5
@export var grave_step_m := 1.5
@export var grave_share := 0.85
@export var grave_cross_share := 0.25
## Distance from the edge of the cemetery; graves in a row between two aisles, spots an aisle takes.
@export var grave_edge_m := 1.5
@export var grave_block := 18
@export var grave_aisle := 2
## Allotments: plots (width, depth) in pairs of rows with a lane between the pairs.
@export var plot_m := Vector2(15.0, 20.0)
@export var plot_lane_m := 3.0
@export var playground_min_m2 := 100.0
@export var playground_pieces := Vector2i(3, 5)
@export var playground_gap_m := 4.5
@export var playground_edge_m := 2.0
@export var pitch_tags: PackedStringArray
@export var playground_tags: PackedStringArray
@export var pitch_min_m2 := 400.0
@export var pitch_edge_m := 1.0
@export var pitch_line_m := 0.2
## Pitches at least this long have full-size goals.
@export var pitch_big_m := 60.0


static func shipped() -> TownGreenRules:
	if _shipped == null:
		# Loaded outside the lock: a load on a worker may wait for the main thread.
		var made := load(PATH) as TownGreenRules
		_load_mutex.lock()
		if _shipped == null:
			_shipped = made
		_load_mutex.unlock()
	return _shipped


## The table the next towns are built from: the shipped one, or the one of the running battle's look
## (SceneLook.town_green, battle look, TASK-317c).
static func active() -> TownGreenRules:
	return _active if _active != null else shipped()


## Makes `table` the active one (null: the shipped one). Main thread, before a map is built.
static func use(table: TownGreenRules) -> void:
	_active = table


## Habitat of a cell of ground `ground` in `zone` under an area of `place`. Hard ground and trodden
## paths carry nothing; ground without a town class (0) only what a polygon says.
func habitat(zone: int, ground: int, place: int) -> int:
	if ground != 0 and (ground < SOFT_FIRST or ground >= SOFT_FIRST + SOFT_COUNT):
		return Habitat.NONE
	var by_place := habitat_by_place[place]
	if by_place != BY_ZONE:
		return by_place
	if ground == 0:
		return Habitat.NONE
	return habitat_by_zone[zone * SOFT_COUNT + ground - SOFT_FIRST]


## Chance of a cell of `cell_m` to hold an item at `per_ha` items per hectare.
static func chance(per_ha: float, cell_m: float) -> float:
	return per_ha * cell_m * cell_m / 10000.0


## Chance of a shrub cell of `cell_m` in habitat `k`.
func scrub_chance(k: int, cell_m: float) -> float:
	return chance(scrub_by_habitat[k], cell_m)


## Place per area kind (index into TownGroundRules.area_tags).
func places() -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(TownGroundRules.shipped().area_tags.size())
	var lists := {
		Place.PARK: park_tags,
		Place.CEMETERY: cemetery_tags,
		Place.ALLOTMENT: allotment_tags,
		Place.SQUARE: square_tags,
		Place.PLAIN: plain_tags,
		Place.SCRUB: scrub_tags,
	}
	for place: int in lists:
		for kind in TownPavingRules.kinds_of(lists[place]):
			out[kind] = place
	return out


## "" when every table is complete, else what is wrong.
func problem() -> String:
	if habitat_by_zone.size() != TownGroundRules.Zone.size() * SOFT_COUNT:
		return "habitat_by_zone: %d entries" % habitat_by_zone.size()
	if habitat_by_place.size() != Place.size():
		return "habitat_by_place: %d entries" % habitat_by_place.size()
	if street_tree_by_zone.size() != TownGroundRules.Zone.size():
		return "street_tree_by_zone: %d entries" % street_tree_by_zone.size()
	for column: StringName in [&"hedge_by_zone", &"open_by_zone"]:
		if len(get(column)) != TownGroundRules.Zone.size():
			return "%s: %d entries" % [column, len(get(column))]
	for column: StringName in [
		&"trees_by_habitat",
		&"clumps_by_habitat",
		&"tree_height_by_habitat",
		&"tree_shares_by_habitat",
		&"scrub_by_habitat",
		&"scrub_kinds_by_habitat",
		&"herb_share_by_habitat"
	]:
		if len(get(column)) != Habitat.size():
			return "%s: %d rows" % [column, len(get(column))]
	var problem_of_tags := _tags_problem()
	return problem_of_tags if not problem_of_tags.is_empty() else _density_problem()


func _tags_problem() -> String:
	for tags: PackedStringArray in [
		park_tags,
		cemetery_tags,
		allotment_tags,
		square_tags,
		plain_tags,
		scrub_tags,
		pitch_tags,
		playground_tags
	]:
		if tags.is_empty() or TownPavingRules.kinds_of(tags).size() != tags.size():
			return "unknown area tag in %s" % [tags]
	return ""


func _density_problem() -> String:
	for k in Habitat.size():
		var clumped := 2.0 if clumps_by_habitat[k] != 0 else 1.0
		if chance(trees_by_habitat[k], tree_cell_m) * clumped > 1.0:
			return "more trees than cells in habitat %d" % k
		if herb_per_m2 * herb_share_by_habitat[k] * 2.0 > 1.0:
			return "more weeds than cells in habitat %d" % k
	return ""
