class_name RailClassStyle
extends Resource
## One railway class of the track look (TASK-219b), a row of RailStyles (data/visuals/
## rail_styles.tres): gauge, sleepers, bed widths and the steepest gradient. Metres. Look data only.

## BALLAST = gravel bed with sleepers and rails, PAVED = rails set in a paved strip (tram),
## GRASS = the grassy strip of a dismantled line (no rails).
enum Surface { BALLAST, PAVED, GRASS }

## RailStyle.Kind of the row.
@export var kind: int = 0
@export var display_name: String = ""
## Between the inner faces of the rail heads.
@export var gauge_m: float = 1.435
@export var sleeper_length_m: float = 2.6
## Width of the ballast (or paved / grass) of a single track.
@export var ballast_m: float = 4.2
## Width of the whole bed of a single track with its shoulders: the ribbon and the embankment top.
@export var shoulder_m: float = 4.2
@export var surface: Surface = Surface.BALLAST
## Steepest gradient of the track (rise over run).
@export var max_grade: float = 0.04
## Whether the class is ever drawn with two tracks (sidings and dismantled lines are not).
@export var may_double: bool = true
