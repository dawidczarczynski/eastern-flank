class_name GraphicsQuality
extends RefCounted
## Graphics quality levels (TASK-050, ADR 0056). HIGH is the look of the game and what a real
## graphics card gets: at least 45 FPS on the RX 580, aiming at 60. PERFORMANCE (TASK-343) is the
## same picture without the light effects of `_cut_for_performance`, 60 FPS on the RX 580. LOW only
## serves slow renderers (software rasteriser, Compatibility): no look of its own to maintain.
## `features()` is the single place the realism features read their switches from.
## Usage: GraphicsQuality.features(GraphicsQuality.detect(method, adapter, adapter_type))

enum Level { LOW, PERFORMANCE, HIGH }

const OPTION_PREFIX := "--quality="
## Godot's PSSM split defaults (a sun without the metre distance keeps them).
const DEFAULT_SHADOW_SPLITS := Vector3(0.1, 0.2, 0.5)
## Godot's directional shadow fade start (share of the max distance).
const DEFAULT_SHADOW_FADE_START := 0.8
## Marks a sun whose cascades apply_sun cut for the baked far shadow (TASK-234).
const FAR_BAKED_META := &"far_shadow_baked"
## Antialiasing / upscaling candidates of HIGH (TASK-231, ADR 0036 decision 2), picked for the
## frame suite and the screenshot sets by `--aa=<mode>` or the EF_AA environment variable; no
## options menu. The human picked `fsr2_quality` (2026-12-03: `mid` 22.9 -> 19.3 ms on the RX 580,
## smoother leaf / reed cards than 4x MSAA); `msaa4` is the look before TASK-231 and the key of the
## older docs/perf/history.csv rows (AA_HISTORY_BASE).
const AA_OPTION_PREFIX := "--aa="
const AA_ENV := "EF_AA"
const AA_DEFAULT := &"fsr2_quality"
const AA_HISTORY_BASE := &"msaa4"
const AA_MODES: Array[StringName] = [
	&"msaa4", &"taa", &"fsr2_quality", &"fsr2_balanced", &"msaa2_fxaa"
]
## Optional dynamic resolution (TASK-231, HIGH only, off by default): `--dynres` or EF_DYNRES=1.
const DYNRES_OPTION := "--dynres"
const DYNRES_ENV := "EF_DYNRES"
const SLOW_ADAPTERS: Array[String] = [
	"llvmpipe", "softpipe", "swiftshader", "microsoft basic render"
]

## The level the player picked in the menu's settings (GameSettings, set by MainMenu), -1 = Auto.
## Scenes started without the menu (tests, screenshots, the frame suite) never see the stored
## choice, so their quality depends on their arguments alone.
static var player_choice := -1

## What apply_renderer set last ({}: nothing yet, the project's settings).
static var _renderer_state: Dictionary = {}


## LOW for the Compatibility renderer or a software adapter, PERFORMANCE for graphics built into the
## processor, otherwise HIGH.
static func detect(
	rendering_method: String,
	adapter_name: String,
	adapter_type := RenderingDevice.DEVICE_TYPE_DISCRETE_GPU
) -> Level:
	if rendering_method == "gl_compatibility":
		return Level.LOW
	var adapter := adapter_name.to_lower()
	for slow in SLOW_ADAPTERS:
		if adapter.contains(slow):
			return Level.LOW
	if adapter_type == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		return Level.PERFORMANCE
	return Level.HIGH


## `detect` for the renderer and the card of this computer.
static func detect_here() -> Level:
	return detect(
		RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name(),
		RenderingServer.get_video_adapter_type()
	)


## Level from a `--quality=low|performance|high` user argument (case-insensitive), -1 = no
## override. `ultra`, the name HIGH's picture had until TASK-344, still leads to it.
static func parse_override(args: PackedStringArray) -> int:
	for arg in args:
		if not arg.to_lower().begins_with(OPTION_PREFIX):
			continue
		match arg.substr(OPTION_PREFIX.length()).to_lower():
			"low":
				return Level.LOW
			"performance":
				return Level.PERFORMANCE
			"high", "ultra":
				return Level.HIGH
	return -1


## The level a scene draws with: `--quality=` in `args`, else the player's choice, else `detected`.
static func pick(args: PackedStringArray, detected: Level) -> Level:
	var wanted := parse_override(args)
	if wanted < 0:
		wanted = player_choice
	return (wanted if wanted >= 0 else int(detected)) as Level


## AA mode from a `--aa=<mode>` user argument, else from the EF_AA value `env`; "" = none given
## or not one of AA_MODES (the caller keeps AA_DEFAULT).
static func parse_aa(args: PackedStringArray, env: String) -> StringName:
	var wanted := env.strip_edges().to_lower()
	for arg in args:
		if arg.to_lower().begins_with(AA_OPTION_PREFIX):
			wanted = arg.substr(AA_OPTION_PREFIX.length()).to_lower()
	return StringName(wanted) if AA_MODES.has(StringName(wanted)) else &""


## True when `--dynres` is among the user arguments or EF_DYNRES is "1".
static func parse_dynres(args: PackedStringArray, env: String) -> bool:
	return args.has(DYNRES_OPTION) or env.strip_edges() == "1"


## The viewport switches of one AA mode: msaa_3d, use_taa, screen_space_aa, scaling_3d_mode and
## render_scale. FSR2 does its own temporal AA (no TAA, no MSAA on top); TAA and FSR2 need motion
## vectors, which Godot derives by running every vertex shader a second time with the previous
## frame's camera, transforms and TIME (see TASK-231 notes on shader-moved geometry).
static func aa_settings(mode: StringName) -> Dictionary:
	var settings := {
		"aa": mode,
		"msaa_3d": Viewport.MSAA_4X,
		"use_taa": false,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_DISABLED,
		"scaling_3d_mode": Viewport.SCALING_3D_MODE_BILINEAR,
		"render_scale": 1.0,
	}
	match mode:
		&"taa":
			settings["msaa_3d"] = Viewport.MSAA_DISABLED
			settings["use_taa"] = true
		&"fsr2_quality", &"fsr2_balanced":
			settings["msaa_3d"] = Viewport.MSAA_DISABLED
			settings["scaling_3d_mode"] = Viewport.SCALING_3D_MODE_FSR2
			settings["render_scale"] = 0.67 if mode == &"fsr2_quality" else 0.59
		&"msaa2_fxaa":
			settings["msaa_3d"] = Viewport.MSAA_2X
			settings["screen_space_aa"] = Viewport.SCREEN_SPACE_AA_FXAA
	return settings


static func level_name(level: Level) -> String:
	return ["LOW", "PERFORMANCE", "HIGH"][level]


## The switches of `level`. `aa` (one of AA_MODES) and `dynamic_resolution` do not change
## LOW: it keeps no MSAA, no temporal AA and its half-resolution bilinear 3D.
static func features(
	level: Level, aa: StringName = AA_DEFAULT, dynamic_resolution: bool = false
) -> Dictionary:
	var high := level != Level.LOW
	var result := _base_features(high)
	# LOW starts from plain MSAA settings (bilinear scaling, no temporal AA) and turns MSAA off below.
	var mode := (aa if AA_MODES.has(aa) else AA_DEFAULT) if high else AA_HISTORY_BASE
	result.merge(aa_settings(mode), true)
	if not high:
		result["aa"] = &"off"
		result["msaa_3d"] = Viewport.MSAA_DISABLED
		result["render_scale"] = 0.5
	result["dynamic_resolution"] = high and dynamic_resolution
	if high:
		result.merge(_look_features(), true)
	if level == Level.PERFORMANCE:
		_cut_for_performance(result)
	return result


## What PERFORMANCE leaves out of HIGH (TASK-343). Only light effects: every tree, house, reed and
## colour stays. Measured on the RX 580 in a forest, at a shore and at a lake.
static func _cut_for_performance(result: Dictionary) -> void:
	# 3.4 to 3.6 ms together, but only 0.4 to 0.5 ms each: both read the same extra picture of the
	# surfaces' directions, so one of them alone saves next to nothing.
	result["ssao"] = false
	result["ssil"] = false
	# Two cascades in the near range: 0.2 to 2.5 ms (a forest), 180 to 790 draws.
	result.erase("shadow_near_splits_true")
	# 0.6 ms.
	result["air_shafts"] = false


## The look of the battle on HIGH and PERFORMANCE (TASK-317b to 317g): ranges in metres, MapScale
## converts them. LOW has none of these keys; a reader asks with `quality.get(key, <without it>)`.
static func _look_features() -> Dictionary:
	return {
		# Light, clouds, air and grade come from a BattleMood instead of the shipped look.
		"mood": true,
		# The ground, streets and plants of data/visuals/scene_look.tres (TASK-317c, SceneLook).
		"scene_look": true,
		# The river paint of the far ground (terrain.gdshader water_footprint_cap_m): without it the
		# land beyond ~2 km is painted as water.
		"water_footprint_cap": 0.4,
		# Land to the horizon instead of the sea plane under the map (FarLand).
		"far_land": true,
		# Ambient occlusion and bounced light at the size of doors and balconies (a radius
		# of 1 world unit is 144 m, which only darkens the picture evenly).
		"ssao_radius_m": 4.5,
		"ssao_intensity": 3.0,
		"ssao_quality": RenderingServer.ENV_SSAO_QUALITY_HIGH,
		"ssil_radius_m": 15.0,
		"ssil_intensity": 1.5,
		"ssil_quality": RenderingServer.ENV_SSIL_QUALITY_LOW,
		# Sun shadows: four cascades in the near range instead of two and more samples. An 8192 atlas
		# looks the same with four cascades and costs 0.8 to 6 ms (alpha-tested trees in a forest).
		# Godot's SHADOW_QUALITY_SOFT_ULTRA (5) breaks every material on D3D12 (Godot 4.5.1).
		"shadow_filter_quality": RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		"shadow_near_splits_true": Vector3(0.06, 0.18, 0.45),
		# Sun shafts between the clouds: volumetric fog, its voxels (sides, depth) and its reach.
		"air_shafts": true,
		"air_shaft_voxels": Vector2i(96, 64),
		"air_shaft_range_m": 9000.0,
	}


static func _base_features(high: bool) -> Dictionary:
	var result := {
		"ssao": high,
		"ssil": high,
		"ssr": high,
		"glow": high,
		"color_grade": high,
		"shadows": high,
		"shadow_atlas_size": 4096 if high else 2048,
		"shadow_max_distance": 80.0 if high else 40.0,
		# Real-scale sun shadows (TASK-201a, ADR 0030): the far end
		# of the last cascade in metres (MapScale converts it; 80 units = 11.5 km at 250 m hexes)
		# and the three PSSM split fractions, tighter near the camera than Godot's 0.1 / 0.2 / 0.5
		# so that the first cascade keeps trunk and tank detail. 0 = keep shadow_max_distance (LOW
		# has no shadows at all).
		"shadow_max_distance_true_m": 14000.0 if high else 0.0,
		"shadow_splits_true": Vector3(0.04, 0.12, 0.35),
		# Baked far sun shadow (TASK-234, ADR 0036 decision 4, ADR 0030 amendment;
		# a RenderingDevice): the relief and the forest beyond the real cascades are shadowed from
		# a light-height map baked once per battle (FarSunShadow); the real cascades then reach
		# only `shadow_near_distance_true_m`, handing over to the baked map over Godot's own
		# shadow fade from `shadow_near_fade_start_true` of the range on: 975 .. 1500 m, so the
		# baked forest shadow is in where the canopy shell starts to stand in for the impostors
		# (shell_fade 0.72 x the 1400 m impostor range; the shell then no longer casts) and
		# single trees off the forest keep a real shadow that fades out to 1.5 km.
		# Two splits (Godot has 1, 2 or 4): the atlas in halves, the first a quarter of the range.
		# Without the bake (no GPU compute, Compatibility, headless) the far cascade above stays.
		"far_shadow": high,
		"shadow_near_distance_true_m": 1500.0,
		"shadow_near_fade_start_true": 0.65,
		"shadow_near_split_true": 0.25,
		# Texel sizes of the bake (metres): the playable mesh and the ring's tree band beyond it.
		"far_shadow_texel_m": 4.0,
		"far_shadow_ring_texel_m": 16.0,
		# Shadow caster rules of the heavy vegetation layers with the far bake (TASK-241,
		# ShadowCasterRules, shadow_caster.gdshaderinc): per layer (metres) the camera distance up
		# to which a caster is drawn into the first cascade (x) and into the second (y), and the
		# height bound of its casters (z: how far its shadow can reach in view depth). Beyond
		# that a caster is collapsed in the shadow pass; a caster whose shadow cannot reach a
		# cascade's depths is left out of it whatever the reach. Only with the far bake. Forest
		# impostors use a fixed hand-over phase (0.5), not a per-item one: give them a hash phase
		# before setting a finite reach.
		"shadow_casters":
		{
			&"shrubs": Vector3(ShadowCasterRules.UNLIMITED, ShadowCasterRules.UNLIMITED, 15.0),
			&"full_trees": Vector3(ShadowCasterRules.UNLIMITED, ShadowCasterRules.UNLIMITED, 50.0),
			&"forest_impostors":
			Vector3(ShadowCasterRules.UNLIMITED, ShadowCasterRules.UNLIMITED, 50.0),
			&"map_trees": Vector3(ShadowCasterRules.UNLIMITED, ShadowCasterRules.UNLIMITED, 50.0),
			# TASK-195a: LOD0 / LOD1 buildings (towers and stacks up to ~40 m, BuildingExtras).
			&"buildings": Vector3(ShadowCasterRules.UNLIMITED, ShadowCasterRules.UNLIMITED, 45.0),
			# TASK-274f: the walls of the towns, near only.
			&"town_walls": Vector3(250.0, 0.0, 2.5),
		},
		# Far macro texture of the terrain (TASK-235, ADR 0036 decision 5, ADR 0038; a
		# RenderingDevice): per fine terrain chunk the ground material is baked on the
		# GPU into a slot of `terrain_macro_texel_m` metres a texel (TerrainMacro), a strip of
		# `terrain_macro_strip_texels` rows a frame; beyond the hand-over band (metres from the
		# camera, shifted per pixel by `terrain_macro_phase` x its width) the ground reads it
		# instead of running the full material. The slots and the loading's bake viewports stay
		# within `terrain_macro_vram_mb`; chunks beyond it keep the full material. LOW: off.
		# Texel tiers (TASK-242): `terrain_macro_texel_m` per tier, nearest first (at most two);
		# the nearest tier wants `terrain_macro_tier_slots` slots, the last tier takes every other
		# chunk of the map; when that does not fit the budget the near tier gets fewer
		# (TerrainMacroSlots.tier_capacities: on Suwalki 21 chunks at 2 m, the other 42 at 4 m).
		"terrain_macro": high,
		"terrain_macro_texel_m": PackedFloat32Array([2.0, 4.0]),
		"terrain_macro_tier_slots": PackedInt32Array([32]),
		"terrain_macro_strip_texels": 152,
		"terrain_macro_band_m": Vector2(450.0, 600.0),
		"terrain_macro_phase": 0.6,
		"terrain_macro_vram_mb": 128.0,
		# Lake bed (TASK-242; TerrainGround.set_cheap_ground): a ground pixel more
		# than this many metres inside a lake's outline (beyond the shoreline blend; the water
		# paint covers 94 % of it) reads the macro texture or a two-read bed material instead of
		# the layer blend. < 0: off (LOW).
		"terrain_bed_inset_m": 2.0 if high else -1.0,
		# Water past the map edge (TASK-226b): the water terrain is built over the map and its
		# ring (WaterTerrain.for_ring), so off-map rivers and lakes are real water on a carved ring
		# ground. LOW keeps the map's own water (the old view, no extra load).
		"ring_water": high,
		# MSAA, temporal AA, FXAA, 3D scaling mode and render scale come from aa_settings (HIGH:
		# FSR2 quality by default; project.godot keeps 4x MSAA for scenes without a preset);
		# LOW has no MSAA and half resolution.
		# The software rasteriser (llvmpipe) is geometry- and fill-bound: the trees, bushes and rocks
		# are most of the frame's triangles, so LOW drops them (forest shows by terrain colour) and
		# renders 3D at half resolution.
		"foliage": high,
		# TASK-274d: the town's small street things (benches, bins, bollards, columns, frames);
		# LOW keeps lamps, bus shelters and bin shelters.
		"town_furniture_small": high,
		# TASK-274f: LOW keeps the walls, concrete panels and poles; the other fences, the pipes,
		# transformer stations and wires are left out.
		"town_fences_small": high,
		"decals_max": 64 if high else 16,
		"particles": high,
		"wind": high,
		# Moving cloud shadows (TASK-201b): a noise lookup per pixel in the world shaders.
		"clouds": high,
		"backdrop_scatter": high,
		# GPU-placed shrubs (TASK-217a): how far shrubs are drawn
		# (metres; LookPreset.vegetation() shrub_impostor_range_m caps it). LOW keeps them close.
		"shrub_range_m": 600.0 if high else 150.0,
		# GPU-placed near grass (TASK-217b): the clump layer within
		# LookPreset.vegetation() grass_range_m of the camera. LOW builds none (there is no MEDIUM
		# level); the terrain shader's far grass tone stays on every level.
		"gpu_grass": high,
		# The far band of the GPU grass (TASK-224): coarser, wider clumps out to the top of the
		# picture. HIGH only.
		"gpu_grass_far": high,
		# GPU-placed standing crops (TASK-217d): row segments of
		# plants within LookPreset.vegetation() crop_range_m of the camera, and the terrain's
		# tramline strips that go with them. LOW keeps the shader rows alone.
		"gpu_crops": high,
		# The crops' mid band (TASK-251): coarse crop cards beyond the near ring out to
		# LookPreset.vegetation() crop_far_range_m, so a field keeps its height at the middle zoom.
		# HIGH only (and only with a RenderingDevice: a compute pass).
		"gpu_crops_far": high,
		# Farmland rows of the terrain shader (TASK-217c): HIGH follows LookPreset.fields()
		# (0 = no cap), LOW draws none beyond this many metres (plain parcel colour). Crops are
		# shader-only: no level builds a crop instance.
		"crop_rows_max_m": 0.0 if high else 50.0,
		# Chunked world (TASK-072b): LOW builds within smaller rings (ChunkRings.low_quality_factor).
		"small_chunk_rings": not high,
		# Terrain shader (TASK-055): the rotated second texture scale against tiling, the
		# triplanar rock on steep slopes, and the ground texture array size in texels per side
		# (1024: ~84 MB of uncompressed arrays, packed in the background during the mesh build).
		"terrain_anti_tiling": high,
		# TASK-134: the near terrain LOD (LOW keeps the lattice mesh only).
		"terrain_lod": high,
		# TASK-134: the ground detail texture close to the camera.
		"terrain_detail": high,
		"terrain_triplanar": high,
		"terrain_texture_size": 1024 if high else 512,
		# HDRI sky (TASK-054): the sky is static, so HIGH bakes the radiance map once at full
		# quality (256 px per cube face); LOW converges it incrementally at a small size.
		"sky_process_mode": Sky.PROCESS_MODE_QUALITY if high else Sky.PROCESS_MODE_INCREMENTAL,
		"sky_radiance_size": Sky.RADIANCE_SIZE_256 if high else Sky.RADIANCE_SIZE_64,
		# Soldiers' uniform cloth (TASK-085): the crease / weave bump and sheen of the camo shader
		# (a few noise lookups and screen derivatives per pixel); LOW keeps the plain camo.
		"fabric": high,
		# Short OmniLight3D pulses of a rocket salvo (TASK-075): launcher flash and impact flash.
		"fx_lights": high,
		# Ripples drifting downstream on real-terrain rivers (TASK-108c); LOW keeps them still.
		"river_flow": high,
		# Dark tree-line reflection along the shores of lakes and rivers (TASK-223i); LOW keeps
		# the sky-only look.
		"water_reflections": high,
	}
	# Pooled wreck / motion effects (TASK-233, ADR 0036 decision 3): pool sizes and ranges come
	# from FxBudget.DEFAULTS (one source of truth, see there); LOW has no particles and keeps two
	# fire / death-flash lights.
	result.merge(FxBudget.DEFAULTS)
	if not high:
		result["fire_lights_max"] = 2
	return result


## LOW forces all four off. HIGH enables SSAO and leaves ssil/ssr/glow to the resource
## (configured by the realism tasks; HIGH must not switch on unconfigured effects).
static func apply_environment(env: Environment, feature_set: Dictionary) -> void:
	var ssao: bool = feature_set["ssao"]
	var ssil: bool = feature_set["ssil"]
	var ssr: bool = feature_set["ssr"]
	var glow: bool = feature_set["glow"]
	env.ssao_enabled = ssao
	env.ssil_enabled = env.ssil_enabled and ssil
	env.ssr_enabled = env.ssr_enabled and ssr
	env.glow_enabled = env.glow_enabled and glow
	if feature_set.has("ssao_radius_m"):
		env.ssao_radius = MapScale.to_units(feature_set["ssao_radius_m"])
		env.ssao_intensity = feature_set["ssao_intensity"]
		env.ssil_radius = MapScale.to_units(feature_set["ssil_radius_m"])
		env.ssil_intensity = feature_set["ssil_intensity"]
	if env.sky != null:
		# Own Sky: a shallow Environment.duplicate() shares the Sky resource with the cached .tres.
		env.sky = env.sky.duplicate() as Sky
		env.sky.process_mode = feature_set["sky_process_mode"]
		env.sky.radiance_size = feature_set["sky_radiance_size"]
	LookPreset.apply_to_environment(env)
	if feature_set["color_grade"]:
		ColorGrade.apply_to(env)
	else:
		env.adjustment_enabled = false


## The sun's shadow setup. `far_baked` (TASK-234): the baked far shadow is live (FarSunShadow), so
## the real cascades cover only the near range in two splits.
static func apply_sun(sun: DirectionalLight3D, feature_set: Dictionary, far_baked := false) -> void:
	sun.shadow_enabled = feature_set["shadows"]
	var true_distance_m: float = feature_set["shadow_max_distance_true_m"]
	var splits := DEFAULT_SHADOW_SPLITS
	if sun.has_meta(FAR_BAKED_META):
		# Undo an earlier bake's cascade shape; a sun never baked keeps its own mode and fade.
		sun.remove_meta(FAR_BAKED_META)
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_fade_start = DEFAULT_SHADOW_FADE_START
	if far_baked and feature_set["far_shadow"]:
		sun.set_meta(FAR_BAKED_META, true)
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_fade_start = feature_set["shadow_near_fade_start_true"]
		sun.directional_shadow_max_distance = MapScale.to_units(
			feature_set["shadow_near_distance_true_m"]
		)
		splits = Vector3(
			feature_set["shadow_near_split_true"], DEFAULT_SHADOW_SPLITS.y, DEFAULT_SHADOW_SPLITS.z
		)
		if feature_set.has("shadow_near_splits_true"):
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			splits = feature_set["shadow_near_splits_true"]
	elif true_distance_m > 0.0:
		sun.directional_shadow_max_distance = MapScale.to_units(true_distance_m)
		splits = feature_set["shadow_splits_true"]
	else:
		sun.directional_shadow_max_distance = feature_set["shadow_max_distance"]
	sun.directional_shadow_split_1 = splits.x
	sun.directional_shadow_split_2 = splits.y
	sun.directional_shadow_split_3 = splits.z


## Shared unit materials: the uniform camo's fabric term on or off (ModelParts.set_fabric; also for
## materials made later).
static func apply_materials(feature_set: Dictionary) -> void:
	ModelParts.set_fabric(feature_set["fabric"])


## Shadow atlas (global), MSAA, temporal / screen-space AA, 3D scaling mode and render scale (per
## viewport; the 2D canvas, i.e. the HUD, always stays native); also the shared unit materials
## (`apply_materials`), which every scene with a viewport to set up needs too.
static func apply_viewport(viewport: Viewport, feature_set: Dictionary) -> void:
	apply_materials(feature_set)
	RenderingServer.directional_shadow_atlas_set_size(feature_set["shadow_atlas_size"], true)
	apply_renderer(feature_set)
	viewport.msaa_3d = feature_set["msaa_3d"]
	viewport.use_taa = feature_set.get("use_taa", false)
	viewport.screen_space_aa = feature_set.get("screen_space_aa", Viewport.SCREEN_SPACE_AA_DISABLED)
	viewport.scaling_3d_mode = feature_set.get("scaling_3d_mode", Viewport.SCALING_3D_MODE_BILINEAR)
	viewport.scaling_3d_scale = feature_set["render_scale"]


## The settings Godot keeps for the whole renderer, not per viewport or environment: those of
## `feature_set` where it has them, else the project's. {} = the project's own.
static func renderer_settings(feature_set: Dictionary) -> Dictionary:
	var env := "rendering/environment/"
	var fog_sides: int = ProjectSettings.get_setting(env + "volumetric_fog/volume_size")
	var fog_depth: int = ProjectSettings.get_setting(env + "volumetric_fog/volume_depth")
	return {
		"shadow_filter":
		feature_set.get(
			"shadow_filter_quality",
			ProjectSettings.get_setting(
				"rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"
			)
		),
		"ssao": feature_set.get("ssao_quality", ProjectSettings.get_setting(env + "ssao/quality")),
		# The battle samples the occlusion at full resolution: at half size the thin bands of a few
		# metres crawl when the camera moves.
		"ssao_half_size":
		(
			not feature_set.has("ssao_quality")
			and bool(ProjectSettings.get_setting(env + "ssao/half_size"))
		),
		"ssil": feature_set.get("ssil_quality", ProjectSettings.get_setting(env + "ssil/quality")),
		"fog_voxels": feature_set.get("air_shaft_voxels", Vector2i(fog_sides, fog_depth)),
	}


## Sets the renderer-wide settings of `feature_set`; one without them (LOW, {}) puts the project's
## back if a battle left its own, and otherwise sets nothing.
static func apply_renderer(feature_set: Dictionary) -> void:
	var wanted := renderer_settings(feature_set)
	if wanted == renderer_state():
		return
	_renderer_state = wanted
	var env := "rendering/environment/"
	RenderingServer.directional_soft_shadow_filter_set_quality(wanted["shadow_filter"])
	RenderingServer.environment_set_ssao_quality(
		wanted["ssao"],
		wanted["ssao_half_size"],
		ProjectSettings.get_setting(env + "ssao/adaptive_target"),
		ProjectSettings.get_setting(env + "ssao/blur_passes"),
		ProjectSettings.get_setting(env + "ssao/fadeout_from"),
		ProjectSettings.get_setting(env + "ssao/fadeout_to")
	)
	RenderingServer.environment_set_ssil_quality(
		wanted["ssil"],
		ProjectSettings.get_setting(env + "ssil/half_size"),
		ProjectSettings.get_setting(env + "ssil/adaptive_target"),
		ProjectSettings.get_setting(env + "ssil/blur_passes"),
		ProjectSettings.get_setting(env + "ssil/fadeout_from"),
		ProjectSettings.get_setting(env + "ssil/fadeout_to")
	)
	var voxels: Vector2i = wanted["fog_voxels"]
	RenderingServer.environment_set_volumetric_fog_volume_size(voxels.x, voxels.y)


## The renderer-wide settings in force (the RenderingServer has no getters for them).
static func renderer_state() -> Dictionary:
	return renderer_settings({}) if _renderer_state.is_empty() else _renderer_state
