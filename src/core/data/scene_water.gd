class_name SceneWater
extends Resource
## The water and its shores on the ULTRA quality level (TASK-317e, ADR 0052; its rivers TASK-331,
## ADR 0054): colours, mirror, flow, bank, reeds, stones and jetties.
## data/visuals/scene_water.tres, part of SceneLook; lengths in metres, colours sRGB. Look data,
## read by the presentation layer (WaterSurfaces, WaterMirror, ShoreProps, TerrainGround,
## GpuGrassField); the outline, level and rules of the water are the map's.

## Deep water, water over the shallows and the bed seen through it.
@export_group("Water")
@export var deep_color := Color("#121c1b")
@export var shallow_color := Color("#2c3324")
@export var pond_color := Color("#1a2316")
## Distance from the shore over which the bed disappears: least and most (it wanders).
@export var clear_m := Vector2(2.0, 8.0)
## Mirror at a steep view and the power of its rise towards flat angles.
@export var mirror_base := 0.03
@export var mirror_power := 4.5
## The mirrored clouds: how dark their masses are (0: as the panorama) and their size.
@export_range(0.0, 1.0) var sky_contrast := 0.85
@export var cloud_mass_m := 900.0
## Strength of the ripples (tangent of their tilt) in the lee and in a gust, at full detail.
@export var ripple_calm := 0.012
@export var ripple_wind := 0.07
## Size of the wind patches and how far up-wind trees keep the water calm.
@export var gust_m := 140.0
@export var lee_m := 90.0
## Specular strength of the sun's path.
@export var sun_glint := 1.0

## Rivers and streams (TASK-331): the lakes' water. Distance from the edge over which their bed
## disappears; tilt of the ripples in slack water and at `river_fast_mps` and faster; the width up
## to which a stream is calmer and its share of the ripples; over how many metres before a lake its
## ripples and colour turn into the lake's; how far behind the edge the mirrored trees are full;
## the share of that tree line a narrow river mirrors, and the width from which it is whole.
@export_group("Rivers")
@export var river_clear_m := Vector2(0.5, 1.6)
@export var river_ripple_calm := 0.03
@export var river_ripple_fast := 0.07
@export var river_fast_mps := 0.6
@export var river_calm_width_m := 6.0
@export_range(0.0, 1.0) var river_calm_share := 0.5
@export var river_mouth_m := 30.0
@export var river_tree_back_m := 3.0
@export_range(0.0, 1.0) var river_tree_share := 0.6
@export var river_open_m := 25.0
## What grows on a river's banks hides the pale low sky from it: its height and how much of it.
@export var river_bank_m := 4.5
@export_range(0.0, 1.0) var river_bank_share := 0.8
## Ends of a strip: metres it runs on under a lake, from where to where into the lake it fades,
## the share of the half width of a river it joins over which it fades, and the soft tip of
## a source.
@export var river_overlap_m := 10.0
@export var river_lake_fade_m := Vector2(1.0, 4.0)
@export_range(0.0, 1.0) var river_join_share := 0.8
@export var river_tip_m := 2.0
## The sky that far painted water mirrors: share of the lit cloud edges in the bright gaps and
## the light left in the dark masses.
@export_range(0.0, 1.0) var paint_sky_light := 0.3
@export_range(0.0, 1.0) var paint_sky_dark := 0.6
## Reeds in the river: share of its half width a belt takes and its least and most width (metres);
## the half width up to which reeds stay low, and their height there (share).
@export_range(0.0, 1.0) var river_reed_share := 0.3
@export var river_reed_m := Vector2(0.5, 2.4)
## Stones: share of the lakes' chance; no stone is wider than this share of the river's half width.
@export_range(0.0, 1.0) var river_stone_share := 0.6
@export_range(0.0, 1.0) var river_stone_size := 0.25
## They lie closer to the edge than a lake's (share of its distances).
@export_range(0.0, 1.0) var river_stone_off := 0.6
## No river reeds where this many of the 9 places at and 12 m around a point are built-up: a town's
## bank, not the single built-up cells the land cover strews over open banks.
@export_range(1, 9) var river_built_up_places := 5
## Reeds and stones keep this far from roads, railways, bridges and fords (metres).
@export var river_clear_of_ways_m := 3.0

## Planar mirror of the nearest lake (WaterMirror): size of its picture (share of the screen; 0:
## off, as shipped; 0.33 is the size it was tuned for, see ADR 0052 on the sampler heap), farthest
## thing it shows, farthest camera distance and smallest lake it works for, and the light on what
## it shows (its picture has colours without light).
@export_group("Mirror")
@export var mirror_scale := 0.0
@export var mirror_far_m := 900.0
@export var mirror_reach_m := 900.0
@export var mirror_min_area_m2 := 3000.0
@export var mirror_light := Color(0.55, 0.6, 0.6)

## The shore: radius of its rounded corners, swing of its line, width of the wet dark band and the
## colours of wet mud and of sand (linear mixes over the ground).
@export_group("Bank")
@export var round_m := 5.0
@export var swing_m := 0.8
@export var wet_m := Vector2(0.5, 2.0)
@export var mud_color := Color("#2b241b")
@export var sand_color := Color("#6b5e47")

## The floor of stems and old leaves under a reed belt.
@export_group("Reeds")
@export var reed_floor_color := Color("#2e2d1d")
## Reeds in leaf and dry ones.
@export var reed_color := Color("#5f6a3c")
@export var reed_dry_color := Color("#8a7c55")

## Jetties and stones on the shores (ShoreProps): least size of a lake (its bounds), jetties per
## lake, their length, the gap between two and how near a way must be; share of the places with a
## stone on a stony stretch and their size.
@export_group("Shore props")
@export var jetty_min_lake_m2 := 60000.0
@export var jetties_per_lake := 7
@export var jetty_m := Vector2(10.0, 19.0)
@export var jetty_gap_m := 150.0
@export var jetty_way_m := 35.0
@export var stone_min_lake_m2 := 5000.0
@export var stone_share := 0.7
@export var stone_m := Vector2(0.3, 1.5)


func problem() -> String:
	if clear_m.x <= 0.0 or clear_m.y < clear_m.x or clear_m.y > 8.0:
		return "clear_m must satisfy 0 < x <= y <= 8 (the range of the water field)"
	var spans := {"wet_m": wet_m, "river_clear_m": river_clear_m, "river_reed_m": river_reed_m}
	spans["river_lake_fade_m"] = river_lake_fade_m
	for key: String in spans:
		var span: Vector2 = spans[key]
		if span.x <= 0.0 or span.y < span.x:
			return key + " must satisfy 0 < x <= y"
	if [river_fast_mps, river_mouth_m, river_open_m, river_tip_m].min() <= 0.0:
		return "river_fast_mps, river_mouth_m, river_open_m and river_tip_m must be positive"
	if river_overlap_m < river_lake_fade_m.y:
		return "river_overlap_m must reach river_lake_fade_m.y"
	if mirror_scale < 0.0 or mirror_scale > 1.0:
		return "mirror_scale must be in [0, 1]"
	return ""
