# gdlint: disable=max-line-length
# (shader source quoted line for line)
extends RefCounted
## Graphics study (TASK-317a): whole looks and single switches for the dev tools, never used by the
## game. EF_LOOK_STUDY=<name>[+<name>...] (tools/screenshot.sh, tools/perf.sh --suite) picks parts
## of PARTS or whole LOOKS, merged left to right; an unknown name warns and gives the shipped look.
## Everything the study changes is kept here: LookPreset overrides ("look"), Environment properties
## ("environment"), the study sky ("sky"), colours of the cached data resources ("crops", "town",
## "water", ...) and edits of the shader sources in memory ("shader_edits": [path, old, new]), so
## no shipped shader or data file changes. apply() runs before the battle is built. Delete this
## file, its sky shader, its test and LookPreset.set_study when the study is over.

const ENV := "EF_LOOK_STUDY"
const TERRAIN := "res://assets/shaders/terrain_material.gdshaderinc"
const TERRAIN_DRAWN := "res://assets/shaders/terrain.gdshader"
const PARCELS := "res://assets/shaders/parcel_variation.gdshaderinc"
const WATER := "res://assets/shaders/water_surface.gdshader"
const ROAD := "res://assets/shaders/road.gdshader"
const BUILDING := "res://assets/shaders/building_body.gdshaderinc"
const SKY := "res://tools/look_study_sky.gdshader"
const ENVIRONMENT := "res://assets/environments/battle_environment.tres"

## Camera height from which the haze thins (_follow_height).
const AIR_HEIGHT_M := 700.0

## Ground variant "soft" (soft_patch below): tones wandering over tens to hundreds of metres. Three
## noise octaves whose periods share no common multiple, each turned by its own angle, read at a
## point that another noise moves by up to 60 m, and shifted per parcel: no lattice, no tile.
const SOFT_PATCH := """
uniform float soft_amplitude = 0.3;
uniform float soft_streaks = 0.0;

float soft_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float soft_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(soft_hash(i), soft_hash(i + vec2(1.0, 0.0)), f.x),
			mix(soft_hash(i + vec2(0.0, 1.0)), soft_hash(i + vec2(1.0, 1.0)), f.x), f.y) * 2.0 - 1.0;
}

// Uneven growth and clods, 7 m to 0.7 m, each octave gone before it is smaller than two pixels.
float soft_grain(vec2 p, float foot_m) {
	float sum = 0.1 * soft_noise(mat2(vec2(0.545, 0.839), vec2(-0.839, 0.545)) * p / 7.3) * (1.0 - smoothstep(1.5, 3.5, foot_m));
	if (foot_m < 1.0) {
		sum += 0.09 * soft_noise(mat2(vec2(0.956, 0.292), vec2(-0.292, 0.956)) * p / 2.1) * (1.0 - smoothstep(0.4, 1.0, foot_m));
		sum += 0.08 * soft_noise(mat2(vec2(-0.259, 0.966), vec2(-0.966, -0.259)) * p / 0.71) * (1.0 - smoothstep(0.12, 0.35, foot_m));
	}
	return 1.0 + sum;
}

float soft_patch(vec2 p_m, int id, float foot_m) {
	vec2 p = p_m + vec2(pv_hash01(uint(id), 9821u), pv_hash01(uint(id), 9822u)) * 4000.0;
	vec2 q = p + vec2(soft_noise(p / 113.0), soft_noise(p / 113.0 + 41.3)) * 60.0;
	float wide = soft_noise(mat2(vec2(0.891, 0.454), vec2(-0.454, 0.891)) * q / 173.0);
	float mid = soft_noise(mat2(vec2(0.407, 0.914), vec2(-0.914, 0.407)) * q / 67.0);
	float fine = soft_noise(mat2(vec2(-0.669, 0.743), vec2(-0.743, -0.669)) * q / 23.0);
	fine *= 1.0 - smoothstep(PV_PATCH_FADE_FROM, PV_PATCH_FADE_TO, foot_m / 23.0);
	return (1.0 + soft_amplitude * (0.55 * wide + 0.35 * mid + 0.22 * fine)) * soft_grain(p_m, foot_m);
}
"""

const PARTS := {
	# Shade: with the sky contributing all of the ambient light Godot ignores ambient_light_energy, so
	# only the sky's own brightness lifts it; under the dark skies ("storm", "dusk") a colour does.
	# Look b, "storm": low warm sun under a storm sky with a clear gap at the horizon.
	"storm_light":
	{
		"look":
		{
			"sun":
			{
				"elevation_deg": 15.0,
				"color": Color("#ffc58c"),
				"energy": 2.7,
				"ambient_energy": 0.75,
			},
			"clouds": {"strength": 0.6, "scale_m": 3400.0},
			"air":
			{
				"begin_m": 600.0,
				"end_m": 15000.0,
				"color": Color("#8fa6a8"),
				"sun_scatter": 0.3,
				"aerial_perspective": 0.0,
				"sky_affect": 0.12,
			},
			"grade":
			{
				"saturation": 0.95,
				"contrast": 1.04,
				"shadow_tint": Color("#16363f"),
				"shadow_weight": 0.12,
				"highlight_tint": Color("#ffe2b4"),
				"highlight_weight": 0.12,
			},
		},
		"environment":
		{
			"background_energy_multiplier": 0.75,
			"ambient_light_sky_contribution": 0.3,
			"ambient_light_color": Color("#7fa6b8"),
		},
		"sky":
		{
			"zenith": Color("#4f7480"),
			"horizon": Color("#d8dcd0"),
			"below": Color("#3a4648"),
			"cloud_dark": Color("#34505a"),
			"cloud_light": Color("#a9b9b8"),
			"cover": 0.85,
			"cloud_size": 1.3,
			"gap": Vector2(0.015, 0.09),
			"glow": 0.12,
		},
		"water": {"sky": Color("#9fb0b0"), "sky_strength": 0.3, "dark": 0.45},
	},
	# Look d, "soft": late day in a soft lilac haze, long pale shadows.
	"haze_light":
	{
		"look":
		{
			"sun":
			{
				"elevation_deg": 21.0,
				"color": Color("#ffdcb4"),
				"energy": 2.15,
			},
			"clouds": {"strength": 0.25, "scale_m": 3400.0},
			"air":
			{
				"begin_m": 250.0,
				"end_m": 11000.0,
				"color": Color("#b7b8d2"),
				"sun_scatter": 0.12,
				"aerial_perspective": 0.0,
				"sky_affect": 0.3,
			},
			"grade":
			{
				"saturation": 0.92,
				"contrast": 1.02,
				"shadow_tint": Color("#343a52"),
				"shadow_weight": 0.14,
				"highlight_tint": Color("#ffe9d2"),
				"highlight_weight": 0.1,
			},
		},
		"environment": {"background_energy_multiplier": 0.85},
		"sky":
		{
			"zenith": Color("#7f8cc4"),
			"horizon": Color("#cdc6de"),
			"below": Color("#6d6c74"),
			"cloud_dark": Color("#9a9cb2"),
			"cloud_light": Color("#d5d0da"),
			"cover": 0.45,
			"cloud_size": 2.2,
			"glow": 0.12,
		},
		"water": {"sky": Color("#b4b9cc"), "sky_strength": 0.4, "dark": 0.7},
	},
	# Look a, "clear": high sun, clean air, pale blue sky.
	"clear_light":
	{
		"look":
		{
			"sun":
			{
				"elevation_deg": 40.0,
				"color": Color("#fff0d8"),
				"energy": 2.0,
			},
			"clouds": {"strength": 0.2, "scale_m": 3400.0},
			"air":
			{
				"begin_m": 1300.0,
				"end_m": 20000.0,
				"color": Color("#a4c2d2"),
				"sun_scatter": 0.05,
				"aerial_perspective": 0.0,
				"sky_affect": 0.15,
			},
			"grade":
			{
				"saturation": 1.05,
				"contrast": 1.06,
				"shadow_tint": Color("#1f2f42"),
				"shadow_weight": 0.12,
				"highlight_tint": Color("#fff3e2"),
				"highlight_weight": 0.07,
			},
		},
		"environment": {"background_energy_multiplier": 0.8},
		"sky":
		{
			"zenith": Color("#5f9cc0"),
			"horizon": Color("#c3dce6"),
			"below": Color("#6b7470"),
			"cloud_dark": Color("#a9bcc8"),
			"cloud_light": Color("#eef2f3"),
			"cover": 0.22,
			"cloud_size": 1.6,
			"glow": 0.1,
		},
		"water": {"sky": Color("#8fb4c6"), "sky_strength": 0.22, "dark": 0.3},
	},
	# Mood c, "dusk": overcast brown evening.
	"dusk_light":
	{
		"look":
		{
			"sun":
			{
				"elevation_deg": 11.0,
				"color": Color("#ffbf84"),
				"energy": 2.6,
				"ambient_energy": 0.8,
			},
			"clouds": {"strength": 0.35, "scale_m": 3400.0},
			"air":
			{
				"begin_m": 400.0,
				"end_m": 11000.0,
				"color": Color("#83705a"),
				"sun_scatter": 0.2,
				"aerial_perspective": 0.0,
				"sky_affect": 0.3,
			},
			"grade":
			{
				"saturation": 0.68,
				"contrast": 1.02,
				"shadow_tint": Color("#30271f"),
				"shadow_weight": 0.2,
				"highlight_tint": Color("#f0cda0"),
				"highlight_weight": 0.2,
			},
		},
		"environment":
		{
			"background_energy_multiplier": 0.6,
			"ambient_light_sky_contribution": 0.3,
			"ambient_light_color": Color("#b39a80"),
		},
		"sky":
		{
			"zenith": Color("#75685a"),
			"horizon": Color("#a8917a"),
			"below": Color("#40382f"),
			"cloud_dark": Color("#5a4f45"),
			"cloud_light": Color("#93826f"),
			"cover": 0.8,
			"cloud_size": 2.0,
			"glow": 0.15,
		},
		"water": {"sky": Color("#94836f"), "sky_strength": 0.3, "dark": 0.5},
	},
	# Ground colours of the stills: dull straw, olive and brown earth, no pure yellow or orange.
	"earth":
	{
		"look":
		{
			"layer_tints":
			[
				Vector3(0.62, 0.62, 0.45),
				Vector3(0.66, 0.58, 0.42),
				Vector3(0.45, 0.4, 0.33),
				Vector3(0.7, 0.68, 0.64),
				Vector3(0.66, 0.67, 0.7),
				Vector3(0.75, 0.82, 0.92),
				Vector3(0.6, 0.54, 0.46),
			],
			"leaf_colors":
			{
				&"pine": Color("#3a4a2c"),
				&"spruce": Color("#31402c"),
				&"birch": Color("#5c6536"),
				&"oak": Color("#515a2e"),
				&"alder": Color("#49562d"),
				&"shrub": Color("#4d5830"),
				&"undergrowth": Color("#565f35"),
			},
			"satellite": {"gain": 0.85, "saturation": 0.95},
			"fields": {"balk": {"plant": Color("#77744f"), "furrow": Color("#6c6a47")}},
		},
		"crops":
		{
			"palette":
			{
				&"wheat": [Color("#8d7a52"), Color("#6c5a3b"), Color("#97855f")],
				&"green": [Color("#676c42"), Color("#494d2f"), Color("#77744c")],
				&"rape": [Color("#7f7a42"), Color("#57552f"), Color("#69663c")],
				&"maize": [Color("#424f2a"), Color("#323c20"), Color("#695e40")],
				&"stubble": [Color("#8c7d62"), Color("#75674e"), Color("#837355")],
				&"ploughed": [Color("#5f4c3b"), Color("#46382c"), Color("#6c5a48")],
				&"meadow": [Color("#565c33"), Color("#4b522d"), Color("#67643f")],
			},
			"margin_colour": Color("#66653f"),
			"entrance_colour": Color("#5e4f3d"),
		},
		"parcels": {"crop_saturation": 1.0},
		"town": 0.72,
		"tracks": 0.6,
	},
	# Our own look "rain" (morning after rain) in the order of its step series: tonal order of the
	# materials (still today's light), then "soft", "wet", "morning" and "rain_grade".
	"tonal":
	{
		"look":
		{
			"layer_tints":
			[
				Vector3(0.52, 0.56, 0.4),
				Vector3(0.55, 0.5, 0.36),
				Vector3(0.38, 0.34, 0.28),
				Vector3(0.58, 0.56, 0.53),
				Vector3(0.6, 0.62, 0.66),
				Vector3(0.7, 0.77, 0.88),
				Vector3(0.48, 0.43, 0.37),
			],
			"leaf_colors":
			{
				&"pine": Color("#36492d"),
				&"spruce": Color("#2d3f2d"),
				&"birch": Color("#546335"),
				&"oak": Color("#4a582e"),
				&"alder": Color("#43542d"),
				&"shrub": Color("#48572f"),
				&"undergrowth": Color("#515f34"),
			},
			"satellite": {"gain": 0.75, "saturation": 0.95},
			"fields": {"balk": {"plant": Color("#69694a"), "furrow": Color("#5e6042")}},
		},
		"crops":
		{
			"palette":
			{
				&"wheat": [Color("#84744f"), Color("#625338"), Color("#8c7c59")],
				&"green": [Color("#5a643c"), Color("#40482b"), Color("#6a6b45")],
				&"rape": [Color("#74723e"), Color("#4f502c"), Color("#5f5e38")],
				&"maize": [Color("#3a4928"), Color("#2c371e"), Color("#5f563b")],
				&"stubble": [Color("#7f735b"), Color("#695e48"), Color("#776a4f")],
				&"ploughed": [Color("#524235"), Color("#3c3027"), Color("#5e4f41")],
				&"meadow": [Color("#4b5530"), Color("#414b2a"), Color("#5b5b3a")],
			},
			"margin_colour": Color("#5a5c3b"),
			"entrance_colour": Color("#524536"),
		},
		"parcels": {"crop_saturation": 1.0},
		"town": 0.66,
		"tracks": 0.55,
	},
	# After rain: bare soil, asphalt and roofs darker and smoother, so a low sun glints on them;
	# grass and crops keep most of their roughness. No puddles.
	"wet":
	{
		"shader_edits":
		[
			[
				TERRAIN_DRAWN,
				"\tROUGHNESS = roughness;",
				"""	// Bare ground (no grass layer, no green crop) holds the water on its surface.
	float wet_soil = (1.0 - water_cover) * smoothstep(0.02, 0.12, albedo.r - albedo.g * 0.93);
	ALBEDO *= mix(0.94, 0.8, wet_soil);
	roughness *= mix(0.9, 0.62, wet_soil);
	ROUGHNESS = roughness;""",
			],
			[TERRAIN_DRAWN, "\tSPECULAR = specular;", "\tSPECULAR = mix(specular, 0.5, wet_soil);"],
			[
				ROAD,
				"\t\tROUGHNESS = real_roughness;",
				"""		float road_grey = 1.0 - smoothstep(0.12, 0.3, max(real.r, max(real.g, real.b)) - min(real.r, min(real.g, real.b)));
		ALBEDO *= 0.68;
		ROUGHNESS = real_roughness * mix(0.75, 0.42, road_grey);""",
			],
			[
				BUILDING,
				"\tROUGHNESS = roughness;",
				"""	float wet_roof = smoothstep(0.3, 0.7, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y);
	ALBEDO *= mix(1.0, 0.8, wet_roof);
	roughness *= mix(1.0, 0.5, wet_roof);
	ROUGHNESS = roughness;""",
			],
		]
	},
	"morning":
	{
		"look":
		{
			"sun":
			{
				"elevation_deg": 16.0,
				"color": Color("#ffd096"),
				"energy": 2.6,
			},
			"clouds": {"strength": 0.2, "scale_m": 3800.0},
			"air":
			{
				"begin_m": 700.0,
				"end_m": 15000.0,
				"color": Color("#a3b8c8"),
				"sun_scatter": 0.25,
				"aerial_perspective": 0.0,
				"sky_affect": 0.2,
			},
		},
		"environment": {"background_energy_multiplier": 0.8},
		"mist": {"top_m": 8.0, "density": 0.0035},
		"sky":
		{
			"zenith": Color("#6f98b8"),
			"horizon": Color("#dfe0da"),
			"below": Color("#6a7070"),
			"cloud_dark": Color("#94a6b4"),
			"cloud_light": Color("#f0e9de"),
			"cover": 0.35,
			"cloud_size": 1.8,
			"glow": 0.25,
		},
		"water":
		{
			"sky": Color("#cdd6da"),
			"sky_strength": 0.55,
			"dark": 0.3,
			"fresnel_max": 0.55,
			"calm": 0.35
		},
	},
	"rain_grade":
	{
		"look":
		{
			"grade":
			{
				"saturation": 0.96,
				"contrast": 1.03,
				"shadow_tint": Color("#24364a"),
				"shadow_weight": 0.14,
				"highlight_tint": Color("#ffeccb"),
				"highlight_weight": 0.1,
			},
		}
	},
	# Sources of the ground pattern switched off one at a time (repetition score).
	"off_second": {"shader_edits": [[TERRAIN, "\tif (anti_tiling) {", "\tif (false) {"]]},
	"off_far_scale":
	{
		"shader_edits":
		[
			[
				TERRAIN,
				"float scale_far = smoothstep(scale_fade.x, scale_fade.y, view_distance);",
				"float scale_far = 0.0;",
			]
		]
	},
	"off_macro": {"os_environment": {"TERRAIN_MACRO_OFF": "1"}},
	"off_rows":
	{
		"shader_edits":
		[
			[TERRAIN, "bool rows_show = ft", "bool rows_show = false && ft"],
			[TERRAIN, "if (stripe.x > 0.0 &&", "if (false && stripe.x > 0.0 &&"],
			[TERRAIN, "if (tram > 0.0 &&", "if (false && tram > 0.0 &&"],
		]
	},
	"off_patches":
	{
		"shader_edits":
		[
			[
				TERRAIN,
				"float patch_k = pv_patch_factor(xz_m, parcel_id, foot_m);",
				"float patch_k = 1.0;"
			]
		]
	},
	"off_detail": {"shader_edits": [[TERRAIN, "\tif (!detail_on) {", "\tif (true) {"]]},
	# Ground variants. "soft": large soft tones in place of the lattice blotches, the tiled 24 m / 7 m
	# relief texture kept off the ground beyond its close range, the coarse stripes and tramlines
	# weaker. "streaks": the same plus uneven working streaks along the rows.
	"soft":
	{
		"shader_edits":
		[
			[
				PARCELS,
				"// CropLook.patch_factor: the brightness",
				SOFT_PATCH + "\n// CropLook.patch_factor: the brightness",
			],
			[
				PARCELS,
				"\tuint salt = PV_PATCH_SALT + uint(id) * 2u;",
				"\treturn soft_patch(p_m, id, foot_m);\n\tuint salt = PV_PATCH_SALT + uint(id) * 2u;",
			],
			[
				TERRAIN,
				"smoothstep(detail_fade.x, detail_fade.y, view_distance));",
				"smoothstep(0.35, 1.0, view_distance));",
			],
			# The 1.3-3 m photoscans are a visible lattice from ~100 m on: the large pattern takes over.
			[
				TERRAIN,
				"smoothstep(scale_fade.x, scale_fade.y, view_distance);",
				"""smoothstep(0.4, 1.5, view_distance);
	// The large pattern is a photoscan blown up 75 times: its cracks and stalks would be metres
	// long, so it is never read finer than SOFT_GRAIN_M.
	const float SOFT_GRAIN_M = 5.0;
	vec2 soft_dx = dpx.xz * max(1.0, SOFT_GRAIN_M / (length(dpx.xz) * metres_per_unit + 1e-5));
	vec2 soft_dy = dpy.xz * max(1.0, SOFT_GRAIN_M / (length(dpy.xz) * metres_per_unit + 1e-5));""",
			],
			[
				TERRAIN,
				"v_repeat, xz, dpx.xz, dpy.xz, far_rot)",
				"v_repeat, xz, s == 0 ? dpx.xz : soft_dx, s == 0 ? dpy.xz : soft_dy, far_rot)",
			],
			# Relief of the scans fades with distance, where it only draws the lattice in a low sun.
			[
				TERRAIN,
				"n = normalize(vec3(n.xy * normal_strength, max(n.z, 1e-3)));",
				"n = normalize(vec3(n.xy * normal_strength * mix(1.0, 0.4, smoothstep(0.4, 1.5, view_distance)), max(n.z, 1e-3)));\n\talbedo *= soft_grain(xz * metres_per_unit, max(length(dpx.xz), length(dpy.xz)) * metres_per_unit);",
			],
		],
		"crops": {"stripe_contrast_k": 0.22, "tone_shift": 0.16},
	},
	"streaks":
	{
		"shader_edits":
		[
			[
				TERRAIN,
				"\t\t\t\tcrop *= patch_k;",
				"""				if (!is_balk) {
					// Long uneven streaks of the machines' work: 60-90 m along, 3-8 m across the rows.
					float streak_foot = 1.0 - smoothstep(0.3, 0.7, across_px / 6.0);
					vec2 work = vec2(along / 83.0, across / 5.3) + pid * 37.0;
					work.y += soft_noise(vec2(along / 131.0, across / 61.0)) * 1.7;
					float streak = 0.6 * soft_noise(work) + 0.4 * soft_noise(vec2(work.x * 1.9 + 7.0, work.y * 0.37));
					patch_k *= 1.0 + 0.2 * streak * streak_foot * (1.0 - headland_k);
				}
				crop *= patch_k;""",
			]
		]
	},
	"off_relief":
	{
		"shader_edits":
		[
			[
				TERRAIN,
				"n = normalize(vec3(n.xy * normal_strength, max(n.z, 1e-3)));",
				"n = vec3(0.0, 0.0, 1.0);",
			]
		]
	},
}
const LOOKS := {
	"storm": ["earth", "soft", "streaks", "storm_light"],
	"haze": ["earth", "soft", "streaks", "haze_light"],
	"clear": ["earth", "soft", "streaks", "clear_light"],
	"dusk": ["earth", "soft", "streaks", "dusk_light"],
	"rain": ["tonal", "soft", "streaks", "wet", "morning", "rain_grade"],
	"off_all":
	[
		"off_second",
		"off_far_scale",
		"off_macro",
		"off_rows",
		"off_patches",
		"off_detail",
		"off_relief",
	],
}

## The changed resources stay referenced, or the cache would drop them and load the shipped ones.
static var _kept: Array[Resource] = []
## [object, property, shipped value] of everything apply changed, for reset().
static var _undo: Array[Array] = []
static var _environment_undo := {}
## The textures' cache directory before the first study, null while none is applied.
static var _cache_dir_undo: Variant = null


## The merged values of `spec`, {} for "" and (with a warning) for an unknown name.
static func resolve(spec: String) -> Dictionary:
	var merged := {}
	for study_name in spec.split("+", false):
		var parts: Array = LOOKS.get(study_name, [study_name])
		for part: String in parts:
			if not PARTS.has(part):
				push_warning("%s: unknown study '%s', using the shipped look" % [ENV, part])
				return {}
			_merge(merged, PARTS[part])
	return merged


static func _merge(into: Dictionary, from: Dictionary) -> void:
	for key: Variant in from:
		var value: Variant = from[key]
		if value is Dictionary and into.get(key) is Dictionary:
			_merge(into[key], value)
		elif key is String and key == "shader_edits" and into.has(key):
			into[key] = (into[key] as Array) + (value as Array)
		else:
			into[key] = value.duplicate(true) if value is Dictionary or value is Array else value


## Applies the study named by the environment variable; call it before the battle scene is loaded.
static func apply_from_environment() -> void:
	var spec := OS.get_environment(ENV)
	if spec == "":
		return
	var values := resolve(spec)
	print("Look study: %s" % (spec if not values.is_empty() else "none (unknown name)"))
	if not values.is_empty():
		apply(values)


## Applies resolved study values (resolve()); reset() takes them back.
static func apply(values: Dictionary) -> void:
	var look: Dictionary = values.get("look", {})
	LookPreset.set_study(look)
	if look.has("layer_tints"):
		# The packed textures' cache holds one look: the study keeps its own next to the game's.
		if _cache_dir_undo == null:
			_cache_dir_undo = TerrainTextures.cache_dir
		TerrainTextures.cache_dir = "user://look_study/%d" % hash(look["layer_tints"])
	var os_environment: Dictionary = values.get("os_environment", {})
	for key: String in os_environment:
		if not _environment_undo.has(key):
			_environment_undo[key] = OS.get_environment(key)
		OS.set_environment(key, os_environment[key])
	_edit_shaders(values.get("shader_edits", []))
	_apply_air(values)
	_apply_ground_colours(values)
	if values.has("water"):
		_apply_water(values["water"])


## Puts back everything apply() changed: the look, the cached resources, the shader sources.
static func reset() -> void:
	LookPreset.reset()
	for i in range(_undo.size() - 1, -1, -1):
		(_undo[i][0] as Object).set(_undo[i][1], _undo[i][2])
	_undo.clear()
	_kept.clear()
	for key: String in _environment_undo:
		OS.set_environment(key, _environment_undo[key])
	_environment_undo.clear()
	if _cache_dir_undo != null:
		TerrainTextures.cache_dir = _cache_dir_undo
		_cache_dir_undo = null


## Sets a property of a cached resource and remembers the value it had.
static func _change(object: Object, property: String, value: Variant) -> void:
	_undo.append([object, property, object.get(property)])
	object.set(property, value)


static func _apply_air(values: Dictionary) -> void:
	var environment := load(ENVIRONMENT) as Environment
	_kept.append(environment)
	var properties: Dictionary = values.get("environment", {})
	for key: String in properties:
		_change(environment, key, properties[key])
	if values.has("sky"):
		var material := ShaderMaterial.new()
		material.shader = load(SKY)
		for key: String in values["sky"]:
			material.set_shader_parameter(key, values["sky"][key])
		_change(environment.sky, "sky_material", material)


## Height fog lying up to `top_m` metres above the lakes ("mist": {"top_m", "density" per metre}):
## call it once the battle is built. The lakes lie at different heights and height fog has one
## level, so it takes the level that half of the lake area lies at or below; higher lakes stay
## clear.
static func add_mist(battle: Node) -> void:
	_follow_height(battle)
	var mist: Dictionary = resolve(OS.get_environment(ENV)).get("mist", {})
	var lakes := battle.find_child("Lakes", true, false) as MeshInstance3D
	if mist.is_empty() or lakes == null:
		return
	var material := lakes.mesh.surface_get_material(0) as ShaderMaterial
	var y_per_m: float = material.get_shader_parameter(&"y_per_m")
	var faces := lakes.mesh.get_faces()
	var areas := {}
	var total := 0.0
	for i in range(0, faces.size(), 3):
		var area := (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).length()
		areas[faces[i].y] = float(areas.get(faces[i].y, 0.0)) + area
		total += area
	var levels := areas.keys()
	levels.sort()
	var level := 0.0
	var below := 0.0
	for y: float in levels:
		level = y
		below += areas[y]
		if below >= 0.5 * total:
			break
	var environment := (battle.find_child("WorldEnvironment") as WorldEnvironment).environment
	environment.fog_height = level + float(mist["top_m"]) * y_per_m
	environment.fog_height_density = float(mist["density"]) / y_per_m
	print("Look study: mist up to y %.3f (lakes %.3f)" % [environment.fog_height, level])


## The haze thins as the camera climbs: from AIR_HEIGHT_M up both fog distances grow with the
## camera's height, or the view from 5 km would only show fog.
static func _follow_height(battle: Node) -> void:
	if not resolve(OS.get_environment(ENV)).get("look", {}).has("air"):
		return
	var environment := (battle.find_child("WorldEnvironment") as WorldEnvironment).environment
	var near := Vector2(environment.fog_depth_begin, environment.fog_depth_end)
	var tree := battle.get_tree()
	tree.process_frame.connect(
		func() -> void:
			var camera := tree.root.get_camera_3d()
			if camera != null:
				var climb := maxf(1.0, camera.global_position.y / MapScale.to_units(AIR_HEIGHT_M))
				var k := pow(climb, 0.7)
				environment.fog_depth_begin = near.x * k
				environment.fog_depth_end = near.y * k
	)


static func _apply_ground_colours(values: Dictionary) -> void:
	var crops: Dictionary = values.get("crops", {})
	var catalog := CropCatalog.load_default()
	_kept.append(catalog)
	for key: String in crops:
		if key == "palette":
			for kind_name: StringName in crops["palette"]:
				var kind := catalog.get_kind(kind_name)
				_change(kind, "colour", crops["palette"][kind_name][0])
				_change(kind, "furrow", crops["palette"][kind_name][1])
				_change(kind, "harvest_tone", crops["palette"][kind_name][2])
		elif key == "stripe_contrast_k":
			for kind in catalog.kinds:
				_change(kind, "stripe_contrast", kind.stripe_contrast * float(crops[key]))
		else:
			_change(catalog, key, crops[key])
	var parcels: Dictionary = values.get("parcels", {})
	var parcel_look := RealParcelLook.load_default()
	_kept.append(parcel_look)
	for key: String in parcels:
		_change(parcel_look, key, parcels[key])
	if values.has("town"):
		var town := load("res://data/map/town_look.tres") as TownLookSettings
		_kept.append(town)
		_change(town, "colours", _darker(town.colours, values["town"], 5))
		_change(town, "mix_colours", _darker(town.mix_colours, values["town"], 5))
	if values.has("tracks"):
		var roads := load("res://data/visuals/road_styles.tres") as RoadStyles
		_kept.append(roads)
		_change(roads, "surface_colours", _darker(roads.surface_colours, values["tracks"], 2))


## The colours from index `from` on (the green and earthy ones; paving stays) times `factor`.
static func _darker(colours: PackedColorArray, factor: float, from: int) -> PackedColorArray:
	var result := colours.duplicate()
	for i in range(from, result.size()):
		var c := result[i]
		result[i] = Color(c.r * factor, c.g * factor, c.b * factor, c.a)
	return result


## "sky": the colour the water mirrors, "sky_strength" and "fresnel_max" how much of it, "dark":
## factor of the water's own colours, "calm": factor of the ripples.
static func _apply_water(water: Dictionary) -> void:
	var look := load("res://data/map/water_look.tres") as WaterLookSettings
	_kept.append(look)
	for key: String in ["river_shallow", "river_deep", "lake_shallow", "lake_deep"]:
		var c: Color = look.get(key)
		var k := float(water["dark"])
		_change(look, key, Color(c.r * k, c.g * k, c.b * k, c.a))
	var sky: Color = water["sky"] as Color
	var defaults := {
		"sky_color": "vec4(%f, %f, %f, 1.0)" % [sky.r, sky.g, sky.b],
		"sky_strength": "%f" % water["sky_strength"],
		"fresnel_max": "%f" % water.get("fresnel_max", 0.3),
		"normal_scale": "%f" % (0.3 * float(water.get("calm", 1.0))),
	}
	_edit_uniforms(WATER, defaults)
	defaults.erase("normal_scale")
	defaults["water_sky_color"] = "vec3(%f, %f, %f)" % [sky.r, sky.g, sky.b]
	defaults["water_sky_strength"] = defaults["sky_strength"]
	defaults["water_fresnel_max"] = defaults["fresnel_max"]
	for key: String in ["sky_color", "sky_strength", "fresnel_max"]:
		defaults.erase(key)
	_edit_uniforms(TERRAIN_DRAWN, defaults)


## Sets the default values of uniforms no material sets ({name: GLSL value}).
static func _edit_uniforms(path: String, defaults: Dictionary) -> void:
	var source := load(path)
	_kept.append(source)
	var code: String = source.get("code")
	for uniform_name: String in defaults:
		var edited := with_default(code, uniform_name, defaults[uniform_name])
		if edited == "":
			push_error("LookStudy: no uniform %s in %s" % [uniform_name, path])
		else:
			code = edited
	_change(source, "code", code)


## `code` with another default value of the uniform `uniform_name`, "" when it has none.
static func with_default(code: String, uniform_name: String, value: String) -> String:
	var pattern := RegEx.create_from_string("(uniform \\w+ %s\\b[^=;]*= )[^;]+;" % uniform_name)
	if pattern.search(code) == null:
		return ""
	return pattern.sub(code, "${1}%s;" % value)


static func _edit_shaders(edits: Array) -> void:
	var codes := {}
	for edit: Array in edits:
		var path: String = edit[0]
		if not codes.has(path):
			var source := load(path)
			_kept.append(source)
			codes[path] = source.get("code")
		var code: String = codes[path]
		if not code.contains(edit[1]):
			push_error("LookStudy: '%s' is not in %s" % [edit[1], path])
		codes[path] = code.replace(edit[1], edit[2])
	for path: String in codes:
		_change(load(path), "code", codes[path])
