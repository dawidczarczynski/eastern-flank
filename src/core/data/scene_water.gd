class_name SceneWater
extends Resource
## The lakes and their shores on the ULTRA quality level (TASK-317e, ADR 0052): water, mirror, bank,
## reeds, stones and jetties. data/visuals/scene_water.tres, part of SceneLook; lengths in metres,
## colours sRGB. Look data, read by the presentation layer (WaterSurfaces, WaterMirror, ShoreProps,
## TerrainGround, GpuGrassField); the outline, level and rules of the water are the map's.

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
## Rivers and streams (mesh and ground paint): the sky they mirror.
@export var river_sky_strength := 0.2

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
	if wet_m.x <= 0.0 or wet_m.y < wet_m.x:
		return "wet_m must satisfy 0 < x <= y"
	if mirror_scale < 0.0 or mirror_scale > 1.0:
		return "mirror_scale must be in [0, 1]"
	return ""
