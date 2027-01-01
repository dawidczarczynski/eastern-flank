class_name BattleMood
extends Resource
## Light and air of a battle with the battle look (TASK-317b, ADR 0049): sun, clouds, sky,
## haze, sun shafts and colour grade of one time of day and weather. data/visuals/moods/<name>.tres;
## distances and heights in metres (the view converts them with MapScale), colours sRGB.
## Look data, read by the presentation layer (LookPreset.set_mood, MoodAir).

const DIR := "res://data/visuals/moods/"
const NAMES: Array[StringName] = [&"storm", &"haze", &"clear", &"rain", &"dusk"]
## A battle that names no mood: the terrain viewer, the arena, the frame suite, old recordings.
const DEFAULT_NAME := &"storm"
const ENV := "EF_MOOD"
## What the 12 h periods of an operation may bring (TASK-324).
const DAY_NAMES: Array[StringName] = [&"rain", &"clear", &"haze"]
const NIGHT_NAMES: Array[StringName] = [&"dusk", &"storm"]

@export_group("Sun")
@export var sun_elevation_deg := 15.0
@export var sun_color := Color("#ffc58c")
@export var sun_energy := 2.7
## Apparent size of the sun (degrees): the width of the shadows' soft edge.
@export var sun_angular_deg := 0.4

## Ambient light, taken from the sky's light map: from above, from the horizon and from below.
@export_group("Shade")
@export var ambient_zenith := Color("#4f7480")
@export var ambient_horizon := Color("#9fb0b0")
@export var ambient_ground := Color("#3a4648")
@export var ambient_energy := 1.0
## Extra warm light from the sun's side of the sky.
@export var ambient_sun := 0.15

## A photographed sky (assets/third_party/hdri) in the mood's own colours: its dark, middle and
## bright parts take `cloud_dark`, `sky_mid` and `cloud_light`.
@export_group("Sky")
@export var panorama: Texture2D
## Turn of the panorama (degrees), so that its bright side is the sun's.
@export var panorama_turn_deg := 0.0
## Luminance of the panorama that counts as dark, middle and bright.
@export var panorama_levels := Vector3(0.2, 0.6, 1.5)
## Share of the panorama's own colours.
@export_range(0.0, 1.0) var panorama_color := 0.2
## How much higher than it is a spot of the sky near the horizon reads the panorama: the battle
## camera only sees the lowest degrees, which hold little on a photograph.
@export var panorama_lift := 2.0
## Degrees over its own horizon at which the panorama starts on the horizon.
@export var panorama_base_deg := 0.0
@export var cloud_dark := Color("#34505a")
@export var sky_mid := Color("#8fa6a8")
@export var cloud_light := Color("#f0dfc4")
@export var sky_energy := 1.0
## Height over the horizon at which the clouds have come out of the haze, and the brightness of the
## haze under them (1: that of the land's far end, which melts into the same colour).
@export var horizon_deg := 0.8
@export var horizon_light := 1.0

## The sky lakes and rivers mirror.
@export var water_sky := Color("#8fa0a0")
@export var water_sky_strength := 0.4

## Cloud shadows drifting over the ground with the sky's clouds (CloudShadows): period of the
## pattern, drift (m/s), height, darkness and where the pattern starts.
@export_group("Clouds")
@export var cloud_period_m := 3400.0
@export var cloud_speed_m := 22.0
@export var cloud_height_m := 1300.0
@export var cloud_shadow_strength := 1.0
@export var cloud_start_m := Vector2.ZERO

@export_group("Air")
@export var haze_begin_m := 600.0
@export var haze_end_m := 15000.0
@export var haze_color := Color("#8fa6a8")
@export var haze_curve := 1.0
@export var haze_sun_scatter := 0.1
## Camera height above which the haze thins, so the view from far up is not washed out.
@export var haze_clear_height_m := 700.0
## Sun shafts between the clouds (volumetric fog): brightness (0 = none), thickness per km and
## the height over which the lit air thins out.
@export var shaft_energy := 0.5
@export var shaft_color := Color("#ffd9a8")
@export var shaft_density_per_km := 0.05
@export var shaft_height_m := 500.0

## Units against the ground (TASK-317f, unit_paint.gdshader): far away the paint keeps a little
## light of its own (`unit_light`), more on the edges of the figure (`unit_edge`, `unit_sky_edge`
## without colour), from the first distance on, full at the second; how much stronger its colour is,
## and the brightness of paint that gets no more of it. Pale paint is pulled down like the ground
## (SceneLook.ground_knee) about `unit_paint_mid`, which stays, and the palest keeps only
## `unit_paint_hue` of its colour, or it shines out of the shade.
@export_group("Units")
@export var unit_light := 0.3
@export var unit_edge := 0.35
@export var unit_sky_edge := 0.007
@export var unit_light_from_m := 30.0
@export var unit_light_full_m := 260.0
@export var unit_light_color := 1.35
@export var unit_light_tone := 0.1
@export var unit_paint_knee := 0.06
@export var unit_paint_mid := 0.05
@export_range(0.0, 1.0) var unit_paint_hue := 0.6

## The weather on the ground (TASK-317g): how wet open ground, roads and roofs are, and the share of
## hard ground under puddles. All 0: the shaders are compiled without it.
@export_group("Wet")
@export_range(0.0, 1.0) var wet_ground := 0.0
@export_range(0.0, 1.0) var wet_roads := 0.0
@export_range(0.0, 1.0) var wet_roofs := 0.0
@export_range(0.0, 1.0) var puddles := 0.0

## Lit windows against SceneBuildings.lit_share: none at noon, more in the evening.
@export_group("Windows")
@export var window_light := 1.0

@export_group("Grade")
@export var exposure := 1.15
@export var saturation := 0.95
@export var contrast := 1.04
@export var shadow_tint := Color("#16363f")
@export var shadow_weight := 0.12
@export var highlight_tint := Color("#ffe2b4")
@export var highlight_weight := 0.12
@export var green_shift := -0.01


## One of `names` from a seed and a number, always the same for the same two. Draws from no RNG, so
## a mood never changes the simulation.
static func pick(names: Array[StringName], seed_value: int, number: int) -> StringName:
	return names[posmod(hash([seed_value, number]), names.size())]


## The mood `mood_name`; "" and (with a warning) an unknown name give the default one.
static func load_named(mood_name: String) -> BattleMood:
	var wanted := StringName(mood_name.strip_edges().to_lower())
	if wanted != &"" and not NAMES.has(wanted):
		push_warning("%s: unknown mood '%s', using '%s'" % [ENV, mood_name, DEFAULT_NAME])
	if not NAMES.has(wanted):
		wanted = DEFAULT_NAME
	return load(DIR + String(wanted) + ".tres") as BattleMood


## The values that replace the shipped look's (LookPreset.sun / clouds / air / grade).
func look() -> Dictionary:
	return {
		"sun":
		{
			"elevation_deg": sun_elevation_deg,
			"color": sun_color,
			"energy": sun_energy,
			"angular_distance": sun_angular_deg,
			"ambient_energy": ambient_energy,
		},
		"clouds":
		{
			"strength": cloud_shadow_strength,
			"scale_m": cloud_period_m,
			"speed_m": cloud_speed_m,
			"height_m": cloud_height_m,
			"start_m": cloud_start_m,
		},
		"air":
		{
			"begin_m": haze_begin_m,
			"end_m": haze_end_m,
			"curve": haze_curve,
			"color": haze_color,
			"energy": 1.0,
			"sun_scatter": haze_sun_scatter,
			"aerial_perspective": 0.0,
			"sky_affect": 0.0,
		},
		"grade":
		{
			"saturation": saturation,
			"contrast": contrast,
			"shadow_tint": shadow_tint,
			"shadow_weight": shadow_weight,
			"highlight_tint": highlight_tint,
			"highlight_weight": highlight_weight,
			"green_shift": green_shift,
		},
		"water_sky": {"color": water_sky, "strength": water_sky_strength},
	}


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	var checks := {
		"sun_elevation_deg must be in (0, 90]":
		sun_elevation_deg > 0.0 and sun_elevation_deg <= 90.0,
		"a mood needs a panorama": panorama != null,
		"panorama_levels must rise":
		panorama_levels.x < panorama_levels.y and panorama_levels.y < panorama_levels.z,
		"the haze needs 0 <= haze_begin_m < haze_end_m":
		haze_begin_m >= 0.0 and haze_begin_m < haze_end_m,
		"periods and distances must be positive":
		minf(minf(cloud_period_m, cloud_height_m), haze_clear_height_m) > 0.0,
		"the units' light needs 0 <= unit_light_from_m < unit_light_full_m":
		unit_light_from_m >= 0.0 and unit_light_from_m < unit_light_full_m,
		"unit_paint_knee and unit_light_tone must be positive":
		minf(unit_paint_knee, unit_light_tone) > 0.0,
		"horizon_deg, horizon_light and sky_energy must be positive":
		minf(minf(horizon_deg, horizon_light), sky_energy) > 0.0,
		"window_light must not be negative": window_light >= 0.0,
		"shaft numbers must not be negative, shaft_height_m positive":
		shaft_height_m > 0.0 and shaft_density_per_km >= 0.0 and shaft_energy >= 0.0,
	}
	for text: String in checks:
		if not checks[text]:
			return text
	return ""
