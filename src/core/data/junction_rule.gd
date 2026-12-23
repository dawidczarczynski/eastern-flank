class_name JunctionRule
extends Resource
## One row of the junction table of the road furniture (TASK-218b, data/visuals/
## road_furniture_rules.tres, `junction_rows`): which junctions of the real roads get a roundabout
## or a set of traffic lights, and how big the parts are. Look data only; RoadJunctionSites picks
## the junctions, RoadJunctionMesh builds the parts.

enum Type { ROUNDABOUT, SIGNAL }

@export var type: Type = Type.ROUNDABOUT
## Arms of a road class up to `max_class` count as links; the junction needs at least this many.
@export var min_links: int = 4
@export var max_class: int = 3
## The best (lowest) road class among the links lies within [best_class_min, best_class_max].
@export var best_class_min: int = 1
@export var best_class_max: int = 6
## Only junctions inside a settlement (built-up land).
@export var settlement_only: bool = true
## ROUNDABOUT: radius of the central island and width of the ring around it, metres.
@export var island_radius_m: float = 8.0
@export var ring_width_m: float = 5.0
## Heights over the ground, metres: the ring over the ribbons, the island curb over the ring.
@export var ring_lift_m: float = 0.14
@export var island_lift_m: float = 0.3
## ROUNDABOUT: yield signs on this many arms (the first ones by angle).
@export var sign_count: int = 4
## Distance of a sign / signal pole from the node's clear zone (island + ring), along the arm,
## and from the carriageway edge across it, metres.
@export var arm_offset_m: float = 4.0
@export var side_offset_m: float = 1.2
## Height of a sign pole (ROUNDABOUT) or the signal head's centre (SIGNAL), metres.
@export var pole_height_m: float = 2.4
## SIGNAL: distance of the pole from the node along the arm, metres.
@export var signal_distance_m: float = 9.0
## No second junction prop set within this distance (metres) of the node.
@export var min_spacing_m: float = 40.0
## Parts keep this far (metres) from other ribbons.
@export var clearance_m: float = 1.0
