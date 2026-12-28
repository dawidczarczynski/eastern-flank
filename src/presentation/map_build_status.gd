class_name MapBuildStatus
extends RefCounted
## The loading screen's status line during MapView.build: MapView emits `build_stage` with a
## stage id at the start of each group of build stages, and the battle shows that group's text
## (a translation key in assets/i18n/strings.csv) and moves the bar a step, so the line changes
## every few seconds instead of one "BUILDING THE TERRAIN" for the whole build.

## [stage id, status key] in build order.
const STAGES: Array[Array] = [
	[&"start_jobs", "READING THE MAP DATA"],
	[&"water_terrain", "SHAPING RIVERS AND LAKES"],
	[&"surface", "PAINTING THE GROUND"],
	[&"lattice", "MEASURING THE GROUND HEIGHTS"],
	[&"terrain_mesh", "BUILDING THE TERRAIN MESH"],
	[&"buildings", "RAISING THE BUILDINGS"],
	[&"backdrop", "DRAWING THE HORIZON"],
	[&"ribbons", "LAYING ROADS AND RAILWAYS"],
	[&"parcels", "MARKING OUT THE FIELDS"],
	[&"vegetation", "PLANTING FORESTS AND HEDGES"],
	[&"water_plane", "FILLING THE WATER"],
	[&"grass", "SOWING GRASS AND CROPS"],
	[&"furniture", "SETTING OUT THE ROADSIDE"],
]
## Shown while the battle waits for the far shadow bake after the build.
const FAR_SHADOW := "CASTING DISTANT SHADOWS"


## The status key of `stage`, "" for an unknown one.
static func status_of(stage: StringName) -> String:
	for entry: Array in STAGES:
		if entry[0] == stage:
			return entry[1]
	return ""


## The bar position at the start of `stage`: evenly between `from` and `to` in build order;
## -1.0 for an unknown stage.
static func progress_of(stage: StringName, from: float, to: float) -> float:
	for i in STAGES.size():
		if STAGES[i][0] == stage:
			return lerpf(from, to, float(i) / STAGES.size())
	return -1.0
