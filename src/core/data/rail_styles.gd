class_name RailStyles
extends Resource
## Look data of the railways (TASK-219b), kept as data/visuals/rail_styles.tres: the numbers shared
## by all tracks and one RailClassStyle row per class. The planner (RailwayPlanner), the profile
## (RailProfile) and the shader take every width from here. Metres.

const DEFAULT_PATH := "res://data/visuals/rail_styles.tres"
## Rows of the shader's class arrays (RailStyle.Kind fits in it).
const CLASS_SLOTS := 8

@export var classes: Array[RailClassStyle] = []
## Between the centre lines of the two tracks of a double line.
@export var track_spacing_m: float = 4.2
@export var sleeper_pitch_m: float = 0.6
@export var sleeper_width_m: float = 0.26
@export var rail_head_m: float = 0.07
## Averaging length of the height profile, and the most it may leave the terrain (fill or cut).
@export var profile_window_m: float = 80.0
@export var max_earthwork_m: float = 6.0
## Horizontal metres per metre of height of embankment and cutting slopes.
@export var slope: float = 1.5
## Track over road surface under an overbridge (deck included).
@export var road_clearance_m: float = 6.0
## Ground kept clear of trees and crops beyond the bed.
@export var clear_strip_m: float = 3.0
@export var ballast_colour: Color = Color("#a3a29f")
@export var sleeper_colour: Color = Color("#aea99d")
@export var rail_side_colour: Color = Color("#5a4636")
@export var rail_head_colour: Color = Color("#f2f4f6")
@export var paved_colour: Color = Color("#6c6b68")
@export var grass_colour: Color = Color("#6f7047")


static func load_default() -> RailStyles:
	return load(DEFAULT_PATH) as RailStyles


## The row of a RailStyle.Kind; the first row for an unknown one.
func class_style(kind: int) -> RailClassStyle:
	for row in classes:
		if row.kind == kind:
			return row
	return classes[0] if not classes.is_empty() else null


## Half the width of the bed of a track of `kind`; `double` 0..1 as RailLines.Line.double.
func half_bed_m(kind: int, double: float) -> float:
	return class_style(kind).shoulder_m * 0.5 + track_offset_m(kind, double)


## Distance of each track's centre from the line's.
func track_offset_m(kind: int, double: float) -> float:
	return track_spacing_m * 0.5 * double if class_style(kind).may_double else 0.0
