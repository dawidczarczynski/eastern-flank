class_name RoadStyles
extends Resource
## Look data of the road classes (TASK-202), kept as data/visuals/road_styles.tres. A "style" is a
## byte: class id (low 4 bits: 1 motorway / trunk, 2 primary, 3 secondary / tertiary,
## 4 residential / unclassified, 5 service / track, 6 path / footway / cycleway) and surface id
## (high 4 bits: 1 asphalt, 2 gravel, 3 dirt); 0 in either half = unknown. RoadGeometry.style(run)
## builds it from a run; style 0 resolves to the class row 0 with today's look (5 m gravel, no
## verge, no marking).
## Pure lookups, no randomness: the grassy centre of a track is a hash of the way id and position.

const DEFAULT_PATH := "res://data/visuals/road_styles.tres"

const SURFACE_ASPHALT := 1
const SURFACE_GRAVEL := 2
const SURFACE_DIRT := 3

## Share of dirt-track stretches with a grassy centre strip ("little used" tracks).
const GRASSY_CENTRE_SHARE := 0.4
## Length in metres of one stretch of a way that is grassy or not as a whole.
const GRASSY_STRETCH_M := 80.0

## Rows by `class_id`; the row with id 0 is the default look (also used for an unknown class id).
@export var classes: Array[RoadClassStyle] = []
## Surface colours (sRGB) indexed by surface id (index 0 = unused / default).
@export var surface_colours: PackedColorArray = PackedColorArray()
## Rut pair of a dirt track: offset of each rut from the centre as a share of the width.
@export var rut_offset: float = 0.3
## Width in metres of the grassy centre strip of a little-used track.
@export var grassy_centre_m: float = 0.8
## Dashed centre line: dash and gap length in metres.
@export var dash_m: float = 3.0
@export var gap_m: float = 6.0

## Drawn width of a street (TASK-314, RoadDrawnWidths; look only). Runs that carry each other on
## with a turn of at most `street_turn_deg` are one street. Widths less than `lane_m` apart are the
## same; a piece shorter than `short_piece_m` takes its neighbours' unless it is `extra_lane_m`
## wider.
@export var street_turn_deg: float = 45.0
@export var lane_m: float = 3.5
@export var extra_lane_m: float = 3.0
@export var short_piece_m: float = 40.0
## A real change of width runs over `taper_m`, in cross sections at most `taper_step_m` (whole
## width) apart.
@export var taper_m: float = 30.0
@export var taper_step_m: float = 0.15


static func load_default() -> RoadStyles:
	return load(DEFAULT_PATH) as RoadStyles


static func make_style(class_id: int, surface_id: int) -> int:
	return (class_id & 15) | ((surface_id & 15) << 4)


static func class_of(style: int) -> int:
	return style & 15


static func surface_of(style: int) -> int:
	return (style >> 4) & 15


## The row of the style's class; the default row (id 0) for an unknown class.
func class_style(style: int) -> RoadClassStyle:
	var wanted := class_of(style)
	var fallback: RoadClassStyle = null
	for row in classes:
		if row.class_id == wanted:
			return row
		if row.class_id == 0:
			fallback = row
	return fallback


## Carriageway width in metres.
func width_m(style: int) -> float:
	return class_style(style).width_m


## Surface id: the style's own surface tag, else the class default.
func surface(style: int) -> int:
	var tagged := surface_of(style)
	return tagged if tagged != 0 else class_style(style).default_surface


func surface_colour(surface_id: int) -> Color:
	if surface_id <= 0 or surface_id >= surface_colours.size():
		return (
			surface_colours[SURFACE_GRAVEL]
			if surface_colours.size() > SURFACE_GRAVEL
			else Color.GRAY
		)
	return surface_colours[surface_id]


## Colour of the style's surface.
func colour(style: int) -> Color:
	return surface_colour(surface(style))


## Verge width in metres on each side.
func verge_m(style: int) -> float:
	return class_style(style).verge_m


## Radius in metres of the bends between junctions (RoadCurves).
func curve_radius_m(style: int) -> float:
	return class_style(style).curve_radius_m


## Radius in metres of the kerb returns at junctions (RoadJunctions).
func corner_radius_m(style: int) -> float:
	return class_style(style).corner_radius_m


func marking(style: int) -> RoadClassStyle.Marking:
	return class_style(style).marking


## Whether the style is a dirt surface that shows a rut pair.
func has_ruts(style: int) -> bool:
	return surface(style) == SURFACE_DIRT and class_style(style).ruts_on_dirt


## Whether the rut-pair track of way `way_id` has a grassy centre strip along the stretch that
## contains `along_m` (metres from the way's first vertex): "little used" stretches, a hash of the
## way id and the stretch index (GRASSY_STRETCH_M long) below GRASSY_CENTRE_SHARE.
func has_grassy_centre(style: int, way_id: int, along_m: float) -> bool:
	return (
		has_ruts(style)
		and grassy_hash(way_id, floori(along_m / GRASSY_STRETCH_M)) < GRASSY_CENTRE_SHARE
	)


## Deterministic hash of a way id and a stretch index in [0, 1); no GameState.rng.
static func grassy_hash(way_id: int, stretch: int) -> float:
	var h := (way_id * 73856093) ^ (stretch * 19349663)
	h = ((h >> 16) ^ h) * 0x45D9F3B & 0xFFFFFFFF
	h = ((h >> 16) ^ h) * 0x45D9F3B & 0xFFFFFFFF
	h = (h >> 16) ^ h
	return float(h & 0xFFFFFF) / 16777216.0
