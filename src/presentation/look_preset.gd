class_name LookPreset
extends RefCounted
## Colour look of the battlefield (TASK-071): ground tints, tree leaf colours, species mix,
## colour grade, water and fog/exposure. The active preset is `muted_summer` (the human's
## choice, 2026-10-23; `current` is the pre-TASK-071 look, no overrides). Global presentation
## state like VisualScale: switch it before the battle is built (today only
## tools/screenshot.gd does, from SCREENSHOT_LOOK). Tinted values are sRGB for leaves and linear
## albedo multipliers for ground layers (TerrainGround.LAYER_TINTS order).

const DEFAULT_PRESET := &"muted_summer"
## Farmland look (TASK-108f): per crop the share of parcels (FieldParcels.CROPS order), the plant
## and furrow colours (sRGB; the shader mixes them by the row pattern), the row spacing in metres
## (exaggerated so rows read at the default zoom), the plant width as a fraction of the spacing
## and the grass clump keep factor on the parcel (GrassPlanner). A preset's "fields" entry is
## merged over it by fields().
const FIELDS_DEFAULT := {
	"crops":
	{
		&"wheat":
		{
			"share": 0.24,
			"plant": Color("#b8984a"),
			"furrow": Color("#a48a46"),
			"spacing_m": 7.0,
			"plant_frac": 0.7,
			"grass_keep": 0.0,
		},
		&"maize":
		{
			"share": 0.10,
			"plant": Color("#3f5530"),
			"furrow": Color("#47472d"),
			"spacing_m": 10.0,
			"plant_frac": 0.6,
			"grass_keep": 0.0,
		},
		&"potato":
		{
			"share": 0.10,
			"plant": Color("#5a7a50"),
			"furrow": Color("#4b6743"),
			"spacing_m": 8.0,
			"plant_frac": 0.6,
			"grass_keep": 0.0,
		},
		&"green":
		{
			"share": 0.16,
			"plant": Color("#7a8c4c"),
			"furrow": Color("#6b7d42"),
			"spacing_m": 7.0,
			"plant_frac": 0.7,
			"grass_keep": 0.0,
		},
		&"stubble":
		{
			"share": 0.15,
			"plant": Color("#b3a272"),
			"furrow": Color("#a39465"),
			"spacing_m": 8.0,
			"plant_frac": 0.6,
			"grass_keep": 0.0,
		},
		&"ploughed":
		{
			"share": 0.16,
			"plant": Color("#6a4c34"),
			"furrow": Color("#53392a"),
			"spacing_m": 10.0,
			"plant_frac": 0.5,
			"grass_keep": 0.0,
		},
		&"meadow":
		{
			"share": 0.09,
			"plant": Color("#66803f"),
			"furrow": Color("#5e7a3b"),
			"spacing_m": 30.0,
			"plant_frac": 0.5,
			"grass_keep": 1.0,
		},
		# Rape (TASK-200) has no share here: the real-scale look (CropCatalog) grows it.
		&"rape":
		{
			"share": 0.0,
			"plant": Color("#c8b030"),
			"furrow": Color("#8a8a2a"),
			"spacing_m": 8.0,
			"plant_frac": 0.6,
			"grass_keep": 0.0,
		},
	},
	"balk": {"plant": Color("#4b6230"), "furrow": Color("#4b6230")},
	# Per-parcel brightness variation (+- fraction) and hue shift (+- fraction of red / blue).
	"parcel_brightness": 0.14,
	"parcel_hue": 0.1,
	# Row stripes fade to the crop's average colour as one row spans this many screen pixels.
	"row_fade_from": 0.3,
	"row_fade_to": 0.8,
}

## Real-scale farmland look (TASK-200), merged over FIELDS_DEFAULT by fields() together with the
## crops of the CropCatalog (colours, row spacing, harvest tone, shares). Distances in metres
## (MapScale converts them):
## - distinct_neighbours: no two parcels sharing an edge get the same crop (FieldParcels).
## - tint: how far the parcel colour is taken towards the satellite colour layer's hue (luminance
##   kept); tint_blur_m: the layer is read over this size (about a parcel, a mip level) so the
##   whole parcel gets one tint.
## - saturation: crop colour saturation factor (1.0 since TASK-250a: the CropCatalog colours carry
##   the saturation measured from regional photos, docs/design/reference/). The variation inside
##   and between parcels, the headland and its margin are CropCatalog data (TASK-250b).
## - row_full_m / row_zero_m: the crop rows are at full strength below the first camera distance
##   and gone at the second (no moiré beyond); harvest_share: share of the parcels of a kind drawn
##   in their harvest-state tone.
const REAL_SIZE_FIELDS := {
	"distinct_neighbours": true,
	"tint": 0.5,
	"tint_blur_m": 160.0,
	"saturation": 1.0,
	"row_full_m": 50.0,
	"row_zero_m": 150.0,
	"harvest_share": 0.3,
	# The balk is a pale dry-grass strip, lighter than every crop.
	"balk": {"plant": Color("#d4cd8c"), "furrow": Color("#c4bd7c")},
}

## Real-scale vegetation (TASK-135, ADR 0026). Sizes and distances in metres (MapScale converts
## them), so they hold at any map scale. A preset's "vegetation" entry is merged over it by
## vegetation().
## - forest_trees_per_ha: visual tree density of a forest tile (planned trees + ForestFill),
##   370 / ha ≈ 2 000 per 250 m hex; forest_clearing_m: the fill keeps the tile centre clear
##   (where the unit stands); forest_water_margin_m: how far the forest keeps off the real rivers
##   and lake shores (ADR 0034); forest_crown_width_m: crown width of the dense fill trees (closed
##   stands grow narrow crowns; the models are open-grown, ~17-24 m wide at real height).
## - Ranges (VegetationRanges) for a tree reference_height_m tall, scaled by each species' real
##   height: full 3D trees to full_range_m, impostors to impostor_range_m (then the canopy shell
##   on forest tiles), floors min_full_range_m / min_impostor_range_m for small scrub; off-forest
##   items keep their impostor until they are under vanish_angle (radians, ~2 px at 720p);
##   band_share: half width of the per-tree hand-over band as a share of its distance.
## - full_tree_range_m: the most the GPU-placed full trees of the dense forest (TASK-221) are drawn
##   from the camera (each tree at its own point of the band_share band; the impostors take over).
##   The range follows the far edge of the viewport (ForestField.set_full_range), at least 45 m,
##   so a tree switches to its impostor at the edge of the screen or beyond; this caps it (the GPU
##   cost limit: the trees really in range are drawn).
##   full_tree_lite_from_m (TASK-248): beyond this camera distance a full tree is drawn by its
##   species' lite mesh (TreeMeshes.lite: half the leaf cards, each twice the area; same density and
##   silhouette), each tree at its own point of the band_share band. The full trees' vertices were
##   the cost inside a forest (in_forest: 3.0 ms with every tree LOD0, 1.6 ms all lite).
## - tree_sink_m / scrub_sink_m: how far a trunk / a shrub base sinks into the drawn ground;
##   impostor_sink_m: how much deeper the GPU-placed forest impostors sink (they stand on the
##   coarser lattice, TASK-189); impostor_thin_from_m / impostor_thin_widen: beyond this camera
##   distance the impostors keep every other tree, crowns this much wider.
## - crop_*: the GPU-placed standing crops of TASK-217d (CropPlantRules, CropPlantField); see the
##   comment on the values below.
## - grass_range_m / grass_cell_m: the GPU-placed near grass (GpuGrassField, TASK-217b) within this
##   ring of the camera (60 m, TASK-249; beyond it the terrain shader's grass tone), one clump at
##   most per grid cell of grass_cell_m (0.8 m: ~110-156 clumps per 100 m² of meadow); over
##   grass_fade_from..1 x the ring every clump sinks and blends into the ground colour
##   (VegetationRing, the band moved by ring_noise_m). Beyond that full-
##   density core a far band (TASK-224) follows the view like the forest: ordinary crossed tufts
##   on a grid of grass_far_cell_m, grass_far_size_k x the near clump's width (TASK-244: not wide
##   single cards, which read as long strokes at a grazing angle), compute-compacted
##   (CompactedScatterLayer: only the tufts standing in view are drawn), growing in (TASK-249: by
##   height, none dropped) over the same band while the core sinks, out to the
##   distance to the top of the picture (RealScaleVegetation.far_view_distance_of) clamped to
##   grass_far_min_m..grass_far_max_m, thinning out again over grass_far_fade_from..1 x that
##   distance (then the terrain's grass tone). The lake reed impostors keep their own coarse grid
##   (reed_impostor_cell_m, reed_impostor_size_k x wider cards).
## - reed_width_k: horizontal widening of every reed clump (thicker stems, a denser belt).
##   reed_near_max_m / reed_near_fade_from: the lake reed band (the core's dense reeds, only in
##   lake water) reaches as far as the view (to the top of the picture, at least the core ring, at
##   most reed_near_max_m), thinning out over reed_near_fade_from..1 x that reach, so its
##   hand-over to the impostors is off screen.
##   reed_impostor_range_m / reed_impostor_fade_from: the far reed band (GpuGrassField reed
##   impostors: camera-facing cards of a solid reed belt on their own coarse grid, only on chunks
##   with reed-depth lake water; the far band draws no lake reeds) thins in as the lake reed band
##   thins out
##   and thins out over reed_impostor_fade_from..1 x its range.
## - shell_fade: the canopy shell fades in over (from, to) x the reference impostor range;
##   shell_height_share: shell lift as a share of the mean tree height; shell_crown_m: crown
##   pattern cell of the shell; shell_brightness: its albedo factor (to meet the impostors' tone);
##   shell_view_share: how far its crown normals lean towards the camera (as the visible half of
##   an impostor's crown does, TASK-191).
## - impostor_albedo: albedo factor of the lit impostors against the full trees (TASK-191; a full
##   crown shades its own inner leaves, the picture does not); impostor_slope_share: how far the
##   impostors' and the shell's normals turn with the ground's slope (0 upright .. 1 the slope).
## - far_shadow_canopy_share: the forest's caster height in the baked far sun shadow (TASK-234,
##   FarSunShadow) as a share of the mean tree height: the fill's mean real tree height (height
##   scale 1.05), so a baked forest edge is as long as the cascades' (TASK-243: 1.3 was ~35 % long).
const VEGETATION_DEFAULT := {
	"forest_trees_per_ha": TreeTrunks.TREES_PER_HA,
	"forest_clearing_m": TreeTrunks.CLEARING_M,
	"forest_water_margin_m": 3.0,
	"forest_crown_width_m": 7.0,
	"reference_height_m": 24.0,
	"full_range_m": 250.0,
	"impostor_range_m": 1400.0,
	"min_full_range_m": 30.0,
	"min_impostor_range_m": 100.0,
	"vanish_angle": 0.002,
	"band_share": 0.08,
	"full_tree_range_m": 250.0,
	"full_tree_lite_from_m": 50.0,
	"tree_sink_m": 0.3,
	"scrub_sink_m": 0.05,
	"impostor_sink_m": 0.5,
	"impostor_thin_from_m": 900.0,
	"impostor_thin_widen": 1.4,
	"grass_range_m": 60.0,
	"grass_cell_m": 0.8,
	# GPU-placed standing crops (TASK-217d, CropPlantField): row segments within crop_range_m of the
	# camera (sinking into the ground and blending into the terrain colour from crop_fade_from x
	# that, TASK-249: VegetationRing), found on a grid of crop_cell_m (a cell holds the
	# segment whose centre lies in it), crop_segment_m long, none within crop_border_m of a parcel
	# border; plants jitter across the row by crop_jitter of the row spacing, heights vary by
	# crop_height_var; a tramline is a pair of crop_track_m wide tracks crop_gauge_m apart.
	"crop_range_m": 60.0,
	"crop_fade_from": 0.5,
	# The near rings' edge (TASK-249, VegetationRing): a world-space value noise of this wavelength
	# moves the sink / blend band of the crops and the near grass by up to +-ring_noise_m.
	"ring_noise_m": 8.0,
	"ring_noise_wavelength_m": 40.0,
	"crop_cell_m": 0.6,
	"crop_segment_m": 1.5,
	"crop_border_m": 1.0,
	"crop_jitter": 0.15,
	"crop_height_var": 0.1,
	"crop_track_m": 0.45,
	"crop_gauge_m": 1.8,
	"crop_canopy_height": 0.92,
	"crop_canopy_width": 1.7,
	"crop_lean": 0.364,
	"crop_tram_dark": 0.78,
	# The crops' mid band (TASK-251, CropFarBand): beyond the near ring one coarse card group (the
	# near segment's three cards, crop_far_length_k / crop_far_width_k x the cell long / wide) per
	# crop_far_cell_m cell of a standing crop, crop_far_height_k x the near plant's height, on the
	# near rows; it grows in over the near ring's band (crop_fade_from, VegetationRing.far_factor)
	# and sinks / blends into the terrain colour over crop_far_end_from..1 x crop_far_range_m.
	# crop_far_density: the share of the cells that carry a card.
	"crop_far_range_m": 250.0,
	"crop_far_end_from": 0.8,
	"crop_far_cell_m": 2.0,
	"crop_far_height_k": 1.15,
	"crop_far_length_k": 1.3,
	"crop_far_width_k": 1.1,
	"crop_far_density": 1.0,
	# The terrain's canopy tone under the crops (TerrainGround.canopy_ramp_m) stays full out to the
	# band's reach and fades out by this many times it.
	"crop_far_tone_end_k": 1.6,
	# The band cards' albedo factor (crop_card.gdshaderinc card_albedo) and their darkening at the
	# root (root_darkening; the near plants' 0.55): measured so the band's field mean meets the
	# toned ground (TASK-251 Implementation notes).
	"crop_far_albedo": 1.55,
	"crop_far_root_darkening": 0.85,
	"grass_fade_from": 0.5,
	"grass_far_cell_m": 2.0,
	"grass_far_size_k": 1.5,
	"reed_impostor_cell_m": 4.0,
	"reed_impostor_size_k": 4.0,
	"grass_far_min_m": 100.0,
	"grass_far_max_m": 120.0,
	"grass_far_fade_from": 0.7,
	"reed_width_k": 1.4,
	"reed_near_max_m": 250.0,
	"reed_near_fade_from": 0.85,
	"reed_impostor_range_m": 700.0,
	"reed_impostor_fade_from": 0.75,
	"shell_fade": Vector2(0.72, 0.95),
	"shell_height_share": 0.8,
	"far_shadow_canopy_share": 1.05,
	"shell_crown_m": 9.0,
	"shell_brightness": 1.55,
	"shell_view_share": 0.55,
	"impostor_albedo": 1.08,
	"impostor_slope_share": 0.6,
	# GPU-placed shrubs (TASK-217a, ADR 0033): grid cell (one shrub at most), the real mesh up to
	# shrub_mesh_range_m, impostors from there to shrub_impostor_range_m (capped by the quality's
	# shrub_range_m), nothing beyond; the base sinks shrub_sink_m into the lattice ground.
	"shrub_cell_m": 2.5,
	"shrub_mesh_range_m": 40.0,
	"shrub_impostor_range_m": 600.0,
	"shrub_sink_m": 0.1,
	# Brightness factor of the shrubs' colours (ShrubRules.KIND_COLORS); the battle look's are
	# darker.
	"shrub_value": 1.0,
	# Factor on the chance of a shrub along the forest edges.
	"shrub_edge_k": 1.0,
	# Tree lines and hedgerows (TASK-253b, TreeLines, ADR 0041): trees hash-placed on the GPU along
	# the hedge balks, the OSM tree rows and the roadside lines, one slot every
	# tree_line_spacing_m (x hedge balk, y OSM row, z roadside) moved along the line by at most
	# tree_line_jitter / 2 of it (so no gap is longer than 1.5 x the spacing) and across it within
	# tree_line_width_m; sized tree_line_size_min..max of the species' real height, times an uneven
	# top (a value noise of tree_line_noise_m wavelength along the line, +- tree_line_noise_share);
	# crowns tree_line_crown_m wide at most (the models are open-grown); species birch / oak / alder
	# by the cumulative shares tree_line_birch / tree_line_oak per kind (the rest alder). Full trees
	# near (the forest's full-tree lists), impostors from the full range to tree_line_far_m.
	"tree_line_spacing_m": Vector3(4.0, 5.5, 7.0),
	"tree_line_width_m": Vector3(3.0, 1.2, 1.0),
	"tree_line_size_min": Vector3(0.4, 0.6, 0.65),
	"tree_line_size_max": Vector3(0.85, 1.0, 1.0),
	"tree_line_jitter": 0.5,
	"tree_line_noise_m": 35.0,
	"tree_line_noise_share": 0.3,
	"tree_line_crown_m": 9.0,
	"tree_line_birch": Vector3(0.3, 0.35, 0.3),
	"tree_line_oak": Vector3(0.55, 0.75, 0.8),
	# The belts of the open land (TASK-350, FieldBelts), the same numbers: x old wide trees apart
	# (also along roads), y a mixed belt, z a low thicket; tree_belt_crown widens the crowns over
	# tree_line_crown_m.
	"tree_belt_spacing_m": Vector3(15.0, 6.5, 3.8),
	"tree_belt_width_m": Vector3(2.0, 5.5, 7.0),
	"tree_belt_size_min": Vector3(0.7, 0.4, 0.2),
	"tree_belt_size_max": Vector3(1.05, 1.0, 0.45),
	"tree_belt_jitter": Vector3(0.95, 0.95, 0.9),
	"tree_belt_crown": Vector3(1.8, 1.4, 1.6),
	"tree_belt_birch": Vector3(0.12, 0.35, 0.25),
	"tree_belt_oak": Vector3(0.75, 0.6, 0.45),
	"tree_line_far_m": 4000.0,
	# Far specks (TASK-253b): the shrub and tree-line impostors are lit volumes, never black dots:
	# the picture is speck_under x its colour at the base and speck_top x at the crown top (the
	# sunlit top lighter), its albedo luminance at least speck_min_luma; and an item never shrinks
	# below speck_min_angle (radians, ~2 px at 720p): a smaller one grows to it and is kept with
	# the share that keeps the covered length (lines) or area (shrubs) – thinned, not dotted.
	"speck_top": 1.15,
	"speck_under": 0.7,
	"speck_min_luma": 0.06,
	"speck_min_angle": 0.0026,
	# The forest edge mantle (TASK-253c, ForestMantle): the outer band of a
	# forest is lighter and ragged instead of one dark wall. The band is mantle_band_m deep, its
	# inner boundary moved by +- mantle_jitter_m with a value noise of mantle_noise_m wavelength
	# (mantle_soft_m blends the border). Trees in the band get: value x mantle_value (lighter),
	# hue + mantle_hue (yellower), size x mantle_scale (a stepped silhouette), the conifer chance
	# cut by mantle_conifer_cut and mantle_birch more birch (the lightest species). The mantle
	# stops mantle_margin_m beyond the playable map (the ring forest of the backdrop is untouched).
	"mantle_band_m": 12.0,
	"mantle_jitter_m": 5.0,
	"mantle_soft_m": 1.5,
	"mantle_noise_m": 26.0,
	"mantle_value": 1.3,
	"mantle_hue": 0.012,
	"mantle_scale": 0.86,
	"mantle_conifer_cut": 0.8,
	"mantle_birch": 0.4,
	"mantle_margin_m": 400.0,
}

## Leaf colours, for every look (TASK-135 playtest): at real
## size thousands of crowns show them, and the looks' yellowed greens (muted_summer's birch) and
## autumn share read as a beige forest. Close, dark summer greens (a forest reads as one canopy
## from above, look reference 2026-11-21), birch only a little lighter; few autumn trees.
const REAL_SIZE_LEAF_COLORS := {
	&"pine": Color("#34502f"),
	&"spruce": Color("#2a422e"),
	&"birch": Color("#56743a"),
	&"oak": Color("#47652f"),
	&"alder": Color("#42602e"),
	&"shrub": Color("#4b6832"),
	&"undergrowth": Color("#587437"),
}
const REAL_SIZE_AUTUMN_SHARE := 0.015

## Aerial perspective (look reference 2026-11-21): the
## distance fades into a bluish haze from ~1 km, so the real-size landscape reads deep (distances
## in metres, through MapScale). Depth fog, so it costs no frame time.
const REAL_SIZE_AIR := {
	"begin_m": 700.0,
	"end_m": 9000.0,
	"curve": 1.0,
	"color": Color("#c2d0dc"),
	"energy": 1.0,
	"sun_scatter": 0.18,
	"aerial_perspective": 0.4,
	"sky_affect": 0.35,
}

## The sun and the ambient light (TASK-201a, ADR 0030). SUN_DEFAULT is the battle scene's Sun
## node and its environment's ambient energy; a preset's "sun" entry is merged over it, and
## REAL_SIZE_SUN over that. Direction: elevation above the horizon and azimuth of the side the sun
## is on (atan2(x, -z) of the toward-sun vector, as the HDRI sun in test_battle_look), degrees.
## color (sRGB), energy, angular_distance (degrees, the PCSS penumbra), shadow_blur / shadow_bias /
## shadow_normal_bias as on DirectionalLight3D, ambient_energy = Environment.ambient_light_energy
## (the floor that keeps the shaded side from going black).
const SUN_DEFAULT := {
	"elevation_deg": 37.901,
	"azimuth_deg": -127.893,
	"color": Color("#ffeedd"),
	"energy": 1.1,
	"angular_distance": 0.3,
	"shadow_blur": 0.8,
	"shadow_bias": 0.03,
	"shadow_normal_bias": 1.0,
	"ambient_energy": 0.65,
}

## The real-size sun (look reference: Arma 3 / Reforger aerial views, TASK-190): a lower, warmer
## late-afternoon sun from the HDRI sun's side, so hillsides facing away from it read darker and
## forests throw long shadows over the fields; more energy keeps the flats as bright as before,
## less ambient deepens the shaded side without crushing it.
const REAL_SIZE_SUN := {
	"elevation_deg": 24.0,
	"color": Color("#ffdcb8"),
	"energy": 1.6,
	"ambient_energy": 0.44,
}

## Moving cloud shadows (TASK-201b, CloudShadows): strength 0 = off, the
## cloud pattern's period scale_m and drift speed_m (m/s) in metres (MapScale converts them), and
## height_m, the cloud height that shifts the shadow away from the sun, start_m where the pattern
## starts. A preset's "clouds" entry
## is merged over CLOUDS_DEFAULT, and REAL_SIZE_CLOUDS over that (patches a few km wide, as on
## the aerial look reference).
const CLOUDS_DEFAULT := {
	"strength": 0.0,
	"scale_m": 2600.0,
	"speed_m": 22.0,
	"height_m": 2000.0,
}
const REAL_SIZE_CLOUDS := {"strength": 0.55}

## Satellite colour layer blend (TASK-192b, ADR 0031; SatelliteColour): near the camera the ground
## keeps its splat / parcel textures with a luminance-preserving tint of `near_tint` towards the
## layer's colour; the layer takes over between blend_start_m and blend_end_m of view distance
## (metres, through MapScale). edge_m: the layer fades out over this width inside its raster's edge
## (beyond it the textured look shows). gain / saturation: applied to the layer's linear colour
## before the blend. canopy_hue: share of the layer's hue the forest canopy shells take (their own
## brightness and dome lighting stay). A preset's "satellite" entry is merged over it by
## satellite().
const SATELLITE_DEFAULT := {
	"near_tint": 0.25,
	"blend_start_m": 300.0,
	"blend_end_m": 1500.0,
	"edge_m": 150.0,
	"gain": 1.15,
	"saturation": 1.25,
	"canopy_hue": 1.0,
}

## The colour grade (look reference: Arma 3 / Reforger aerial
## views, TASK-190): fuller colour than the muted looks, a little more contrast, cool blue-ish
## shadows and warm highlights (the late-afternoon sun), the greens kept natural. Merged over the
## active look's grade.
const REAL_SIZE_GRADE := {
	"saturation": 1.05,
	"contrast": 1.3,
	"shadow_tint": Color("#1c2b3d"),
	"shadow_weight": 0.11,
	"highlight_tint": Color("#ffeacc"),
	"highlight_weight": 0.08,
	"green_shift": -0.01,
}

## Open-ground vegetation (TASK-070). MEADOW_OFF turns every feature off (the `current` look =
## TASK-057/061 output); a preset's "meadow" entry is merged over it by meadow().
const MEADOW_OFF := {
	"patch_frequency": 0.45,
	"patch_seed": 131.0,
	"tall_from": 2.0,
	"tall_to": 3.0,
	"hills_tall_factor": 1.0,
	"edge_band": 1.15,
	"edge_tall_bonus": 0.0,
	"bare_thinning": 0.0,
	"dry_stalk_share": 0.0,
	"nettle_share": 0.0,
	"centre_clear": 0.4,
	"tall_height": 1.0,
	"dry_stalk_height": 1.0,
	"nettle_height": 1.0,
	"tall_color": Color.WHITE,
	"tall_mix": 0.0,
	"dry_stalk_color": Color.WHITE,
	"dry_stalk_mix": 0.0,
	"nettle_color": Color.WHITE,
	"nettle_mix": 0.0,
	# Reeds (TASK-108e): off = no marsh reeds, no bank reeds, marsh as dense as plains.
	"marsh_density": 1.0,
	"reed_share": 0.0,
	"reed_from": 0.35,
	"reed_seed": 151.0,
	"bank_reeds": 0.0,
	"reed_band_m": 10.0,
	"reed_height": 1.0,
	"reed_color": Color.WHITE,
	"reed_dry_color": Color.WHITE,
	"reed_mix": 0.0,
	"flower_density": 0.0,
	"flower_frequency": 0.9,
	"flower_seed": 137.0,
	"flower_from": 0.55,
	"flower_to": 0.7,
	"flower_cell": 1.2,
	"flower_dominance": 0.75,
	"flower_height": Vector2(1.0, 1.0),
	"flower_stem_color": Color("#5d6f36"),
	"flowers": [],
	"scrub_chance_plains": 0.0,
	"scrub_chance_hills": 0.0,
	"scrub_radius": Vector2(0.55, 0.92),
	"scrub_shrub_scale": Vector2(0.6, 1.0),
	"scrub_companions": 2,
	"scrub_companion_offset": Vector2(0.06, 0.14),
	"scrub_companion_scale": Vector2(0.7, 1.1),
}
const MEADOW_SUMMER := {
	# Patches
	"patch_frequency": 0.45,
	"patch_seed": 131.0,
	"tall_from": 0.56,
	"tall_to": 0.68,
	"hills_tall_factor": 0.5,
	"edge_band": 1.15,
	"edge_tall_bonus": 0.6,
	"bare_thinning": 0.8,
	"dry_stalk_share": 0.3,
	"nettle_share": 0.25,
	"centre_clear": 0.4,
	# Heights (vertical multiplier on the clump, on top of the 0.7-1.3 scale)
	"tall_height": 1.5,
	"dry_stalk_height": 1.3,
	"nettle_height": 1.35,
	# Colours (sRGB) and how strongly they replace the ground colour
	"tall_color": Color("#a3a25e"),
	"tall_mix": 0.3,
	"dry_stalk_color": Color("#b8a46a"),
	"dry_stalk_mix": 0.7,
	"nettle_color": Color("#4e6a34"),
	"nettle_mix": 0.6,
	"marsh_density": 1.3,
	"reed_share": 1.0,
	"bank_reeds": 0.7,
	"reed_height": 1.5,
	"reed_color": Color("#6f7a45"),
	"reed_dry_color": Color("#a39466"),
	"reed_mix": 0.85,
	# Flowers
	"flower_density": 20.0,
	"flower_frequency": 0.9,
	"flower_seed": 137.0,
	"flower_from": 0.55,
	"flower_to": 0.7,
	"flower_cell": 1.2,
	"flower_dominance": 0.75,
	"flower_height": Vector2(1.1, 1.4),
	"flower_stem_color": Color("#5d6f36"),
	"flowers":
	[
		{"name": &"white", "color": Color("#e4e0cf"), "share": 0.38},
		{"name": &"yellow", "color": Color("#d2ad3a"), "share": 0.27},
		{"name": &"violet", "color": Color("#8c5d8f"), "share": 0.25},
		{"name": &"blue", "color": Color("#5f78b2"), "share": 0.10},
	],
	# Scrub clumps on open ground
	"scrub_chance_plains": 0.35,
	"scrub_chance_hills": 0.2,
	"scrub_radius": Vector2(0.55, 0.92),
	"scrub_shrub_scale": Vector2(0.6, 1.0),
	"scrub_companions": 2,
	"scrub_companion_offset": Vector2(0.06, 0.14),
	"scrub_companion_scale": Vector2(0.7, 1.1),
}
const MEADOW_AUTUMN := {
	# Patches
	"patch_frequency": 0.45,
	"patch_seed": 131.0,
	"tall_from": 0.56,
	"tall_to": 0.68,
	"hills_tall_factor": 0.5,
	"edge_band": 1.15,
	"edge_tall_bonus": 0.6,
	"bare_thinning": 0.8,
	"dry_stalk_share": 0.5,
	"nettle_share": 0.25,
	"centre_clear": 0.4,
	# Heights (vertical multiplier on the clump, on top of the 0.7-1.3 scale)
	"tall_height": 1.5,
	"dry_stalk_height": 1.3,
	"nettle_height": 1.35,
	# Colours (sRGB) and how strongly they replace the ground colour
	"tall_color": Color("#b09a55"),
	"tall_mix": 0.3,
	"dry_stalk_color": Color("#b8a46a"),
	"dry_stalk_mix": 0.7,
	"nettle_color": Color("#4e6a34"),
	"nettle_mix": 0.6,
	"marsh_density": 1.3,
	"reed_share": 1.0,
	"bank_reeds": 0.7,
	"reed_height": 1.5,
	"reed_color": Color("#6f7a45"),
	"reed_dry_color": Color("#a39466"),
	"reed_mix": 0.85,
	# Flowers
	"flower_density": 12.0,
	"flower_frequency": 0.9,
	"flower_seed": 137.0,
	"flower_from": 0.55,
	"flower_to": 0.7,
	"flower_cell": 1.2,
	"flower_dominance": 0.75,
	"flower_height": Vector2(1.1, 1.4),
	"flower_stem_color": Color("#5d6f36"),
	"flowers":
	[
		{"name": &"white", "color": Color("#e4e0cf"), "share": 0.30},
		{"name": &"yellow", "color": Color("#d2ad3a"), "share": 0.45},
		{"name": &"violet", "color": Color("#8c5d8f"), "share": 0.20},
		{"name": &"blue", "color": Color("#5f78b2"), "share": 0.05},
	],
	# Scrub clumps on open ground
	"scrub_chance_plains": 0.35,
	"scrub_chance_hills": 0.2,
	"scrub_radius": Vector2(0.55, 0.92),
	"scrub_shrub_scale": Vector2(0.6, 1.0),
	"scrub_companions": 2,
	"scrub_companion_offset": Vector2(0.06, 0.14),
	"scrub_companion_scale": Vector2(0.7, 1.1),
}

const PRESETS := {
	&"current": {},
	# B: muted late summer – yellowed greens, sandy soil, more pine and birch, darker conifers.
	&"muted_summer":
	{
		"layer_tints":
		[
			Vector3(0.95, 0.97, 0.66),
			Vector3(1.0, 0.9, 0.58),
			Vector3(0.58, 0.52, 0.42),
			Vector3(1.0, 0.98, 0.92),
			Vector3(0.95, 0.97, 1.02),
			Vector3(1.0, 1.1, 1.25),
			Vector3(0.9, 0.82, 0.7),
		],
		"leaf_colors":
		{
			&"pine": Color("#38573a"),
			&"spruce": Color("#294539"),
			&"birch": Color("#a5a85a"),
			&"oak": Color("#718040"),
			&"alder": Color("#5b723e"),
			&"shrub": Color("#6f8040"),
			&"undergrowth": Color("#8f9446"),
		},
		"shares": {&"pine": 0.78, &"spruce": 0.22, &"birch": 0.5, &"oak": 0.2, &"alder": 0.3},
		"water":
		{
			"shallow_color": Color("#506239"),
			"deep_color": Color("#1b2e22"),
			"shallow_alpha": 0.82,
			"deep_alpha": 0.97,
			"deep_distance": 0.25,
		},
		"meadow": MEADOW_SUMMER,
		"grade":
		{
			"saturation": 0.8,
			"green_shift": -0.04,
			"highlight_tint": Color("#fff0d4"),
			"highlight_weight": 0.07,
		},
	},
	# C: early autumn – ochre grass, yellow birches, brown oaks, warm low light.
	&"early_autumn":
	{
		"layer_tints":
		[
			Vector3(1.0, 0.92, 0.55),
			Vector3(1.05, 0.85, 0.45),
			Vector3(0.58, 0.47, 0.36),
			Vector3(1.0, 0.97, 0.9),
			Vector3(0.95, 0.97, 1.02),
			Vector3(1.0, 1.1, 1.25),
			Vector3(0.9, 0.82, 0.7),
		],
		"leaf_colors":
		{
			&"pine": Color("#3a5238"),
			&"spruce": Color("#2b4636"),
			&"birch": Color("#d2a63c"),
			&"oak": Color("#a0702e"),
			&"alder": Color("#7f7b36"),
			&"shrub": Color("#8b7a35"),
			&"undergrowth": Color("#a18b3c"),
		},
		"shares": {&"pine": 0.78, &"spruce": 0.22, &"birch": 0.5, &"oak": 0.2, &"alder": 0.3},
		"water":
		{
			"shallow_color": Color("#5c6238"),
			"deep_color": Color("#232e20"),
			"shallow_alpha": 0.82,
			"deep_alpha": 0.97,
			"deep_distance": 0.25,
		},
		"meadow": MEADOW_AUTUMN,
		"grade":
		{
			"saturation": 0.88,
			"green_shift": -0.07,
			"highlight_tint": Color("#ffe8c4"),
			"highlight_weight": 0.09,
		},
	},
	# D: B under an overcast, hazy sky – grey-brown grade, closer grey fog, lower exposure.
	&"overcast":
	{
		"layer_tints":
		[
			Vector3(0.95, 0.97, 0.66),
			Vector3(1.0, 0.9, 0.58),
			Vector3(0.58, 0.52, 0.42),
			Vector3(1.0, 0.98, 0.92),
			Vector3(0.95, 0.97, 1.02),
			Vector3(1.0, 1.1, 1.25),
			Vector3(0.9, 0.82, 0.7),
		],
		"leaf_colors":
		{
			&"pine": Color("#38573a"),
			&"spruce": Color("#294539"),
			&"birch": Color("#a5a85a"),
			&"oak": Color("#718040"),
			&"alder": Color("#5b723e"),
			&"shrub": Color("#6f8040"),
			&"undergrowth": Color("#8f9446"),
		},
		"shares": {&"pine": 0.78, &"spruce": 0.22, &"birch": 0.5, &"oak": 0.2, &"alder": 0.3},
		"water":
		{
			"shallow_color": Color("#4b5a3c"),
			"deep_color": Color("#1c2a22"),
			"shallow_alpha": 0.85,
			"deep_alpha": 0.97,
			"deep_distance": 0.25,
		},
		"meadow": MEADOW_SUMMER,
		"grade":
		{
			"saturation": 0.68,
			"contrast": 1.02,
			"green_shift": -0.04,
			"shadow_tint": Color("#2a2f31"),
			"shadow_weight": 0.1,
			"highlight_tint": Color("#e8e6e0"),
			"highlight_weight": 0.08,
		},
		"fog_color": Color("#a2a6a6"),
		"fog_depth_begin": 18.0,
		"fog_depth_end": 100.0,
		"exposure": 1.15,
	},
}

static var _active: Dictionary = PRESETS[DEFAULT_PRESET]
## Study overrides (TASK-317a, tools/look_study.gd), merged over everything below including the
## REAL_SIZE_* values: {"sun" / "grade" / "clouds" / "air" / "leaf_colors" / "satellite" /
## "vegetation" / "fields": Dictionary, "layer_tints": Array}. Empty in the game: only the dev
## tools set it, reset() clears it.
static var _study := {}
## The light and air of the running battle's BattleMood (battle look, TASK-317b), merged over the
## REAL_SIZE_* values and under the study: "sun", "clouds", "air", "grade", "water_sky";
## with the ground and plants of SceneLook (TASK-317c): "leaf_colors", "vegetation". Empty on LOW.
static var _mood := {}


## The values of a preset (a copy); an unknown name warns and returns the default.
static func preset(preset_name: StringName) -> Dictionary:
	if not PRESETS.has(preset_name):
		push_warning("LookPreset: unknown preset '%s', using '%s'" % [preset_name, DEFAULT_PRESET])
		return (PRESETS[DEFAULT_PRESET] as Dictionary).duplicate(true)
	return (PRESETS[preset_name] as Dictionary).duplicate(true)


## Makes a preset the active one (unknown name -> the default) and drops the baked grade.
static func apply(preset_name: StringName) -> void:
	_active = preset(preset_name)
	ColorGrade.reset_cache()


static func reset() -> void:
	_study = {}
	_mood = {}
	apply(DEFAULT_PRESET)


## Sets the study overrides (a copy) and drops the baked grade.
static func set_study(values: Dictionary) -> void:
	_study = values.duplicate(true)
	ColorGrade.reset_cache()


## Sets the light and air of a BattleMood (BattleMood.look(); {} = the shipped look) and drops the
## baked grade. The mood that is already set changes nothing, so LOW keeps its baked grade.
static func set_mood(values: Dictionary) -> void:
	if values == _mood:
		return
	_mood = values.duplicate(true)
	ColorGrade.reset_cache()


## `merged` with the mood's and then the study's `key` entry merged in (nothing on LOW).
static func _with_overrides(merged: Dictionary, key: String) -> Dictionary:
	for overrides: Dictionary in [_mood, _study]:
		if overrides.has(key):
			merged.merge((overrides[key] as Dictionary).duplicate(true), true)
	return merged


static func layer_tints(base: Array[Vector3]) -> Array[Vector3]:
	var tints: Array = _study.get("layer_tints", _active.get("layer_tints", base))
	var result: Array[Vector3] = []
	result.assign(tints)
	return result


static func leaf_color(species: StringName, base: Color) -> Color:
	if _mood.has("leaf_colors") and not _study.has("leaf_colors"):
		var own: Dictionary = _mood["leaf_colors"]
		if own.has(species):
			return own[species]
	if _study.has("leaf_colors"):
		return (_study["leaf_colors"] as Dictionary).get(species, base)
	if REAL_SIZE_LEAF_COLORS.has(species):
		return REAL_SIZE_LEAF_COLORS[species]
	return (_active.get("leaf_colors", {}) as Dictionary).get(species, base)


static func share(species: StringName, base: float) -> float:
	return (_active.get("shares", {}) as Dictionary).get(species, base)


## Share of the odd yellower deciduous trees (TreeSpecies).
static func autumn_share() -> float:
	return REAL_SIZE_AUTUMN_SHARE


## Aerial perspective values (a copy): REAL_SIZE_AIR.
static func air() -> Dictionary:
	return _with_overrides(REAL_SIZE_AIR.duplicate(true), "air")


static func _apply_real_size_air(env: Environment) -> void:
	var values := air()
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = MapScale.to_units(values["begin_m"])
	env.fog_depth_end = MapScale.to_units(values["end_m"])
	env.fog_depth_curve = values["curve"]
	env.fog_light_color = values["color"]
	env.fog_light_energy = values["energy"]
	env.fog_sun_scatter = values["sun_scatter"]
	env.fog_aerial_perspective = values["aerial_perspective"]
	env.fog_sky_affect = values["sky_affect"]


## Open-ground vegetation values of the active preset (a copy): MEADOW_OFF with the preset's
## "meadow" entry merged in.
static func meadow() -> Dictionary:
	var merged := MEADOW_OFF.duplicate(true)
	merged.merge((_active.get("meadow", {}) as Dictionary).duplicate(true), true)
	return merged


## Real-scale vegetation values of the active preset (a copy): VEGETATION_DEFAULT with the
## preset's "vegetation" entry merged in.
static func vegetation() -> Dictionary:
	var merged := VEGETATION_DEFAULT.duplicate(true)
	merged.merge((_active.get("vegetation", {}) as Dictionary).duplicate(true), true)
	return _with_overrides(merged, "vegetation")


## Sun and ambient values of the active preset (a copy): SUN_DEFAULT with the preset's "sun"
## entry merged in and REAL_SIZE_SUN.
static func sun() -> Dictionary:
	var merged := SUN_DEFAULT.duplicate(true)
	merged.merge((_active.get("sun", {}) as Dictionary).duplicate(true), true)
	merged.merge(REAL_SIZE_SUN.duplicate(true), true)
	return _with_overrides(merged, "sun")


## The unit vector towards the sun of `values` (sun()).
static func sun_toward(values: Dictionary) -> Vector3:
	var elevation := deg_to_rad(values["elevation_deg"])
	var azimuth := deg_to_rad(values["azimuth_deg"])
	return Vector3(sin(azimuth) * cos(elevation), sin(elevation), -cos(azimuth) * cos(elevation))


## The active sun on the battle's light and environment (BattleController, after
## GraphicsQuality.apply_sun): direction, colour, energy, penumbra, shadow filter / bias and the
## ambient energy.
static func apply_to_sun(light: DirectionalLight3D, env: Environment) -> void:
	var values := sun()
	var toward := sun_toward(values)
	light.basis = Basis.looking_at(-toward, Vector3.UP)
	light.light_color = values["color"]
	light.light_energy = values["energy"]
	light.light_angular_distance = values["angular_distance"]
	light.shadow_blur = values["shadow_blur"]
	light.shadow_bias = values["shadow_bias"]
	light.shadow_normal_bias = values["shadow_normal_bias"]
	env.ambient_light_energy = values["ambient_energy"]


## Farmland look values of the active preset (a copy): FIELDS_DEFAULT with the preset's "fields"
## entry merged in.
static func fields() -> Dictionary:
	var merged := FIELDS_DEFAULT.duplicate(true)
	merged.merge((_active.get("fields", {}) as Dictionary).duplicate(true), true)
	merged.merge(REAL_SIZE_FIELDS.duplicate(true), true)
	_merge_catalog(merged["crops"])
	return _with_overrides(merged, "fields")


## The shares and colours of the CropCatalog over `crops`; the older kinds the catalog does not
## list (potato) get share 0.
static func _merge_catalog(crops: Dictionary) -> void:
	for name: StringName in crops:
		(crops[name] as Dictionary)["share"] = 0.0
	for kind in CropCatalog.load_default().kinds:
		crops[kind.kind_name] = {
			"share": kind.weight,
			"plant": kind.colour,
			"furrow": kind.furrow,
			"spacing_m": kind.row_spacing_m,
			"plant_frac": kind.plant_frac,
			"grass_keep": kind.grass_keep,
			"harvest": kind.harvest_tone,
			"ground_look": kind.ground_look,
			"stripe_m": kind.stripe_m,
			"stripe_contrast": kind.stripe_contrast,
			"tramline_m": kind.tramline_m,
		}


## Satellite colour blend values of the active preset (a copy): SATELLITE_DEFAULT with the
## preset's "satellite" entry merged in.
static func satellite() -> Dictionary:
	var merged := SATELLITE_DEFAULT.duplicate(true)
	merged.merge((_active.get("satellite", {}) as Dictionary).duplicate(true), true)
	return _with_overrides(merged, "satellite")


## Cloud shadow values of the active preset (a copy): CLOUDS_DEFAULT with the preset's "clouds"
## entry merged in and REAL_SIZE_CLOUDS.
static func clouds() -> Dictionary:
	var merged := CLOUDS_DEFAULT.duplicate(true)
	merged.merge((_active.get("clouds", {}) as Dictionary).duplicate(true), true)
	merged.merge(REAL_SIZE_CLOUDS.duplicate(true), true)
	return _with_overrides(merged, "clouds")


## `base` with the active preset's overrides and REAL_SIZE_GRADE merged in.
static func grade(base: Dictionary) -> Dictionary:
	var merged := base.duplicate()
	merged.merge(_active.get("grade", {}), true)
	merged.merge(REAL_SIZE_GRADE, true)
	return _with_overrides(merged, "grade")


## Water shader parameters of the active preset (empty for `current`).
static func water_params() -> Dictionary:
	return (_active.get("water", {}) as Dictionary).duplicate()


## The sky colour lakes and rivers mirror under the battle's mood ({} on LOW: the shaders' own):
## {"color": Color, "strength": float}.
static func water_sky() -> Dictionary:
	return (_mood.get("water_sky", {}) as Dictionary).duplicate()


## Fog / exposure overrides of the active preset (nothing for `current`).
static func apply_to_environment(env: Environment) -> void:
	if _active.has("fog_color"):
		env.fog_light_color = _active["fog_color"]
	if _active.has("fog_depth_begin"):
		env.fog_depth_begin = _active["fog_depth_begin"]
	if _active.has("fog_depth_end"):
		env.fog_depth_end = _active["fog_depth_end"]
	_apply_real_size_air(env)
	if _active.has("exposure"):
		env.tonemap_exposure = _active["exposure"]
