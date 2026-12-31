class_name SceneLook
extends Resource
## The ground and the plants of the ULTRA quality level (TASK-317c): what replaces the shipped look
## besides the light and air of the BattleMood. data/visuals/scene_look.tres; lengths in metres,
## colours sRGB. Look data, read by the presentation layer (SceneGround, LookPreset, TownGreen).

const PATH := "res://data/visuals/scene_look.tres"

## Ground colours (assets/shaders/scene_ground.gdshaderinc): brightness factor, the luminance at
## which that factor has halved (bright ground is darkened most), share of the ground's own hue.
@export_group("Ground")
@export var ground_gain := 0.6
@export var ground_knee := 0.3
@export_range(0.0, 1.0) var ground_own_hue := 0.25
## The same three for field parcels (TASK-350): fields keep their crop's colour and brightness, so
## the patchwork reads from far away.
@export var crop_gain := 0.45
@export var crop_knee := 0.9
@export_range(0.0, 1.0) var crop_own_hue := 0.6
## What yellow ground is pulled to: growing ground, bare and dry ground.
@export var ground_green := Color("#4a5a30")
@export var ground_earth := Color("#5c4c36")
## Brightness swing of the soft tones that wander over 20 to 170 m.
@export var ground_swing := 0.3
## Specular of the ground: against a low sun the shipped value shines pale.
@export var ground_specular := 0.1

## Streets: brightness factors of asphalt and of paving, strength of the wear (cracks, patches, the
## dirt band along the kerbs) and the width of that band.
@export_group("Streets")
@export var asphalt_gain := 0.8
@export var paving_gain := 0.6
@export var street_wear := 1.0
@export var kerb_dirt_m := 0.45
## Width of the border between paving and grass (TownLookSettings.edge_m on HIGH).
@export var paving_edge_m := 0.25
## How far lanes and paths without a kerb run out at an open end.
@export var end_fade_m := 2.5

## Trodden paths of the towns (WornPaths): narrowest and widest (0: none), farthest house a path
## across a yard leads to.
@export_group("Paths")
@export var path_width_m := Vector2(0.5, 1.5)
@export var path_reach_m := 60.0

@export_group("Plants")
## Specular of the leaves (0.5 on HIGH): how much of the blue sky shaded crowns mirror.
@export var leaf_specular := 0.2
## Leaf colours by species (sRGB) and overrides of LookPreset.VEGETATION_DEFAULT.
@export var leaf_colours: Dictionary[StringName, Color] = {}
@export var vegetation: Dictionary[String, Variant] = {}
## The trees and shrubs of the towns (null: the shipped table).
@export var town_green: TownGreenRules

## Facades, roofs and their parts (TASK-317d).
@export_group("Buildings")
@export var buildings: SceneBuildings

## Lakes and shores (TASK-317e).
@export_group("Water")
@export var water: SceneWater

## Parked cars, things on balconies and in yards, boats (TASK-317f).
@export_group("Life")
@export var life: SceneLife


static func shipped() -> SceneLook:
	return load(PATH) as SceneLook


## `buildings` with its patterns listed (SceneBuildings.prepare).
func facades() -> SceneBuildings:
	if buildings != null and buildings.patterns.is_empty():
		buildings.prepare()
	return buildings


## The values that replace the shipped look's, beside BattleMood.look (LookPreset.set_mood).
func look() -> Dictionary:
	return {"leaf_colors": leaf_colours, "vegetation": vegetation}


## The colour of ground of `albedo` (linear) without the wandering tones: the twin of
## scene_ground_colour in scene_ground.gdshaderinc. `crop` 0 .. 1: share of a field parcel.
func ground_tone(albedo: Color, crop := 0.0) -> Color:
	var gain := lerpf(ground_gain, crop_gain, crop)
	var knee := lerpf(ground_knee, crop_knee, crop)
	var own_hue := lerpf(ground_own_hue, crop_own_hue, crop)
	var lum := maxf(_luma(albedo), 1e-4)
	var chroma := (
		maxf(albedo.r, maxf(albedo.g, albedo.b)) - minf(albedo.r, minf(albedo.g, albedo.b))
	)
	var pull := smoothstep(0.15, 0.6, chroma / lum) * (1.0 - own_hue)
	var green := clampf(0.5 + (albedo.g - albedo.r) / lum * 1.6, 0.0, 1.0)
	var target := ground_earth.srgb_to_linear().lerp(ground_green.srgb_to_linear(), green)
	target = target * (1.0 / maxf(_luma(target), 1e-4))
	var hue := (albedo * (1.0 / lum)).lerp(target, pull)
	var result := hue * (lum * gain / (1.0 + lum / knee))
	result.a = albedo.a
	return result


static func _luma(c: Color) -> float:
	return c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
