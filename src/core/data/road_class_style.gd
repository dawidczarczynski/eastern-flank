class_name RoadClassStyle
extends Resource
## One road class of the real-scale road look (TASK-202), a row of RoadStyles (data/visuals/
## road_styles.tres): carriageway width, the surface used when the OSM `surface` tag is missing,
## verge width, centre marking, curve and kerb-return radii and whether a dirt surface shows wheel
## ruts. Look data only.

## SOLID / DASHED = one centre line; EDGE_LINES = a solid line along each edge, no centre line
## (motorway carriageways).
enum Marking { NONE, DASHED, SOLID, EDGE_LINES }

## Class id of the road style byte (low 4 bits, see RoadStyles); 0 = the default look.
@export var class_id: int = 0
@export var display_name: String = ""
## Carriageway width in metres.
@export var width_m: float = 5.0
## Surface id (RoadStyles.SURFACE_*) when the way carries no `surface` tag.
@export var default_surface: int = 2
## Soft verge on each side of the carriageway, in metres.
@export var verge_m: float = 0.0
@export var marking: Marking = Marking.NONE
## Radius in metres of the arcs that round the bends of a road of this class between junctions
## (RoadCurves); a bend gets less when its OSM segments are too short for it.
@export var curve_radius_m: float = 15.0
## Radius in metres of the rounded corners (kerb returns) where a road of this class meets another
## at a junction (RoadJunctions); the corner of two roads takes the lower class's radius.
@export var corner_radius_m: float = 4.0
## A dirt surface of this class has a rut pair (and, on some tiles, a grassy centre).
@export var ruts_on_dirt: bool = false
