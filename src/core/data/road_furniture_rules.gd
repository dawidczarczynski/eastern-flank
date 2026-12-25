class_name RoadFurnitureRules
extends Resource
## Rules of the road furniture of the real scale (TASK-218a),
## data/visuals/road_furniture_rules.tres: per road class and kind a RoadFurnitureRule row
## (spacing, offset from the carriageway edge, context, ...), plus the distances the rules share.
## TASK-218b adds its rows (roundabouts, traffic lights, overpasses) to the same table. No number
## of the planner lives in code.

enum Kind {
	GUARDRAIL,
	MEDIAN,
	SCREEN,
	SIGN,
	LIGHT,
	DELINEATOR,
	ZEBRA,
	## TASK-274d, the town furniture (TownFurniture): no rows here, data/visuals/town_furniture.tres.
	LANTERN,
	STREET_SET,
	SHELTER,
	BIN_SHELTER,
	YARD,
}

## Tile ids of the sign atlas (RoadSignAtlas draws them).
enum SignType {
	SPEED_30,
	SPEED_50,
	SPEED_70,
	SPEED_90,
	SPEED_120,
	GIVE_WAY,
	STOP,
	PEDESTRIAN,
	WARNING,
	TOWN,
	DIRECTION,
}

const DEFAULT_PATH := "res://data/visuals/road_furniture_rules.tres"

const KIND_COUNT := 12
## The kinds the rows of this table plan; the rest are the town's.
const ROW_KINDS := 7
## Names of the kinds (stats keys, node names).
const KIND_NAMES: Array[StringName] = [
	&"guardrail",
	&"median",
	&"screen",
	&"sign",
	&"light",
	&"delineator",
	&"zebra",
	&"lantern",
	&"street_set",
	&"bus_shelter",
	&"bin_shelter",
	&"yard",
]

@export var rows: Array[RoadFurnitureRule] = []
## TASK-218b: the junctions that get a roundabout or traffic lights.
@export var junction_rows: Array[JunctionRule] = []
## Classes that get a solid line along each edge of the carriageway (besides their centre marking).
@export var edge_line_classes: PackedInt32Array = PackedInt32Array()
## A tile (or its neighbour at this distance, metres) of built-up land makes a settlement.
@export var settlement_radius_m: float = 30.0
## No guardrail, light or post this far (metres) from a junction node along a road.
@export var junction_gap_m: float = 14.0
## No guardrail over a bridge deck and this far beyond its ends, metres.
@export var bridge_gap_m: float = 4.0
## How far before and after a bridge the NEAR_BRIDGE / RISK rows reach, metres.
@export var bridge_approach_m: float = 60.0
## Another class-1 carriageway this close (metres, centre to centre) makes a median barrier.
@export var median_gap_m: float = 30.0
## A building this close to the carriageway edge (metres) gets a noise screen ...
@export var screen_building_m: float = 80.0
## ... over its span plus this much at each end (metres).
@export var screen_extra_m: float = 20.0
## The probe steps this far (metres) across the land beside the road looking for a building.
@export var screen_probe_m: float = 12.0
## Bends tighter than this radius (metres) count as bends.
@export var bend_radius_m: float = 250.0
## A ground that falls this much (metres) within `embankment_probe_m` beside the road is an
## embankment.
@export var embankment_drop_m: float = 1.5
@export var embankment_probe_m: float = 6.0
## Furniture stands on slopes up to this (rise over run, 0.35 = 35 %).
@export var max_slope: float = 0.35
## Other ribbons keep this much (metres) free beyond their carriageway and verge.
@export var ribbon_clearance_m: float = 0.3
## Share of the give-way signs that are stop signs where the major road is class 2 or better.
@export var stop_share: float = 0.2
## Width of a zebra crossing along the road (metres) and the stripe period of its marking.
@export var zebra_width_m: float = 3.0
## Distance between the vertices the shader walks along a stretch (metres): the ground height of an
## item is interpolated between them.
@export var vertex_step_m: float = 8.0
## Distance at which the planner samples a road for context (settlement, building), metres.
@export var sample_m: float = 10.0
## The ground, water and neighbouring-ribbon tests of a stretch run every this many metres along
## the road (the slots between take the answer of the samples around them).
@export var placeable_sample_m: float = 24.0
## A noise screen's building probe runs every this many metres along the road (the stretch is
## widened to fill the gap between probes).
@export var screen_probe_every_m: float = 12.0
## The median barrier looks for the other carriageway every this many metres.
@export var parallel_sample_m: float = 32.0
## A slot's stretch reaches this far (metres) beyond its chunk rectangle plus the item offset.
@export var reach_margin_m: float = 2.0
## Hash salt of the layer (per kind: salt + kind).
@export var salt: int = 0x7D10
## Visibility range in metres per kind (RoadFurnitureField: node `visibility_range_end`).
@export var visibility_m: PackedFloat32Array = PackedFloat32Array()


static func load_default() -> RoadFurnitureRules:
	# A fresh instance (not the shared cache): callers and tests may edit the rows.
	return (
		ResourceLoader.load(DEFAULT_PATH, "", ResourceLoader.CACHE_MODE_IGNORE)
		as RoadFurnitureRules
	)


## The rows of `kind` for road class `road_class`.
func rows_for(kind: Kind, road_class: int) -> Array[RoadFurnitureRule]:
	var result: Array[RoadFurnitureRule] = []
	for row in rows:
		if (
			row.kind == kind
			and row.road_class == road_class
			and row.mode != RoadFurnitureRule.Mode.NONE
		):
			result.append(row)
	return result


## The junction rows of `type`.
func junction_rows_of(type: JunctionRule.Type) -> Array[JunctionRule]:
	var result: Array[JunctionRule] = []
	for row in junction_rows:
		if row.type == type:
			result.append(row)
	return result


func has_edge_lines(road_class: int) -> bool:
	return road_class in edge_line_classes


func visibility_for(kind: Kind) -> float:
	return visibility_m[kind] if kind < visibility_m.size() else 0.0


## The largest `offset_m` of any row, metres: the planner's neighbourhood of a road.
func max_offset_m() -> float:
	var result := 0.0
	for row in rows:
		result = maxf(result, row.offset_m)
	return result


## "" when the table is usable, else what is wrong (every kind has a row, offsets lie outside the
## class's verge: `verge_m` is the verge of the class, RoadStyles).
func problem(styles: RoadStyles) -> String:
	for kind in ROW_KINDS:
		var any := false
		for row in rows:
			any = any or row.kind == kind
		if not any:
			return "no row of kind %s" % KIND_NAMES[kind]
	for row in rows:
		if row.mode == RoadFurnitureRule.Mode.NONE or row.kind == Kind.ZEBRA:
			continue
		var verge := styles.verge_m(RoadStyles.make_style(row.road_class, 0))
		if row.offset_m < verge:
			return (
				"%s of class %d stands inside the verge (%.1f < %.1f m)"
				% [KIND_NAMES[row.kind], row.road_class, row.offset_m, verge]
			)
	return ""
