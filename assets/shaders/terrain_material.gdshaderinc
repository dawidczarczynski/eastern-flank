// The terrain ground material (TASK-055, farmland parcels TASK-108f, real-size repeats and detail
// TASK-134, crops TASK-200), shared by terrain.gdshader (the drawn ground) and
// terrain_macro_bake.gdshader (TASK-235, ADR 0036 decision 5: the same material baked per chunk
// into the far macro texture, TerrainMacro). Seven CC0 PBR layers (TerrainTextures, TerrainSplat
// order: grass, dry_grass, dirt, mud, gravel, rock, soil) blended by per-vertex weights – layers
// 0-3 in COLOR, 4-6 in CUSTOM0.xyz (CUSTOM0.w is free for TASK-035). Layers are sampled in world
// space (x, z) / layer_repeat; with anti_tiling a second, larger and rotated sample is mixed in by
// a low-frequency noise; weights are sharpened by the layer heights (height blending); with
// triplanar the rock layer is projected on three axes on steep slopes.
//
// Three stages, in this order:
//   ground_surface – layers, parcels and crops, macro brightness: what the macro texture bakes
//                    (TerrainMacro: albedo, tangent normal, roughness / AO, crop cover);
//   ground_detail  – the detail texture close to the camera (view distance);
//   ground_tone    – satellite colour and far grass tone (view distance).
// The last two always run per pixel, so a pixel drawn from the macro texture is the same.
// The including shader includes forest_hash.gdshaderinc and satellite_colour.gdshaderinc first.

#include "res://assets/shaders/parcel_variation.gdshaderinc"
#include "res://assets/shaders/field_structure.gdshaderinc"

const int LAYER_COUNT = 7;
const int ROCK = 5;
// Farmland parcels (TASK-108f): kinds of FieldParcels.Kind, 10 entries (none, 7 crops, balk, rape).
const int PARCEL_KINDS = 10;
// Layers below this weight are not sampled.
const float WEIGHT_EPSILON = 0.004;

uniform sampler2DArray albedo_height : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// Normal x, y (OpenGL, z is rebuilt) in RG, roughness in B, ambient occlusion in A. Trilinear:
// anisotropic filtering only pays on the albedo (~0.35 ms on the target GPU for no visible gain).
uniform sampler2DArray normal_rough_ao : hint_default_white, filter_linear_mipmap, repeat_enable;
// World units per texture repeat, and a linear albedo tint, per layer. layer_repeat is the layer's
// real size (TASK-134), shown close up; farther than scale_fade (view distance, world units) it
// cross-fades to layer_repeat_far, the larger pattern that still reads from the default zoom.
uniform float layer_repeat[7];
uniform float layer_repeat_far[7];
uniform vec2 scale_fade = vec2(2.5, 6.0);
uniform vec3 layer_tint[7];
// Second sample: repeat * far_scale, rotated by far_rotation (radians), mixed by a noise of
// this frequency (per world unit).
uniform bool anti_tiling = true;
uniform float far_scale = 3.7;
uniform float far_rotation = 0.6458;
uniform float anti_tiling_frequency = 0.35;
// Height blending: layers within this margin of the strongest weight + height survive.
uniform float height_blend = 0.2;
// Triplanar rock above this slope (1 - normal.y), cross-faded over +-triplanar_band.
uniform bool triplanar = true;
uniform float triplanar_slope = 0.3;
uniform float triplanar_band = 0.06;
uniform float normal_strength = 1.5;
// Source roughness is remapped into [roughness_min, 1] (grass scans are too glossy at this scale).
uniform float roughness_min = 0.7;
// Dielectric specular (0.5 = 4 % reflectance); lower keeps grazing sun glare off dry ground.
uniform float specular = 0.25;
uniform float ao_strength = 0.8;
// Low-frequency world-space brightness variation (+-macro_brightness).
uniform float macro_brightness = 0.08;
uniform float macro_frequency = 0.08;
// Ground detail (TASK-134, TerrainGround.detail_texture): normal (RGB) + height (A), one repeat per
// detail_repeat world units plus a rotated sample at detail_second x that size; faded in by view
// distance: full below detail_fade.x, none beyond detail_fade.y (world units).
uniform bool detail_on = true;
uniform sampler2D detail_map : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform float detail_repeat = 0.0624;
uniform float detail_second = 0.27;
uniform vec2 detail_fade = vec2(4.0, 6.0);
// Albedo brightness +- detail_albedo, a drier tint where the second sample is high, and the
// normal tilt of the detail at full strength.
uniform float detail_albedo = 0.3;
uniform vec3 detail_dry = vec3(1.1, 1.0, 0.78);
uniform float detail_normal = 0.7;
// Grass tone (TASK-217b, TerrainGround.set_grass_tone, off otherwise): on grass
// ground (grass and dry-grass layers, no crop) beyond the GPU grass ring a cheap grass-coloured
// mottle replaces the clumps: it ramps in over grass_tone_ramp (view distance, world units: none
// below x, full beyond y), the mottle pulls the colour towards grass_tone_colour by grass_tone_mix
// and varies the brightness by +-grass_tone_contrast at two scales (grass_tone_cells, metres),
// each faded out once a pixel covers half of its cell.
uniform bool grass_tone_on = false;
uniform vec2 grass_tone_ramp = vec2(10.0, 50.0);
uniform vec3 grass_tone_colour = vec3(0.9, 1.06, 0.86);
uniform float grass_tone_mix = 0.5;
uniform float grass_tone_contrast = 0.18;
uniform vec2 grass_tone_cells = vec2(1.2, 6.0);

// Farmland parcel map (FieldParcels.bake, RG8): kind in red, parcel id * 2 + row orientation
// (1 = rows run along x) in green. With real parcels (TASK-215b, RGB8) blue > 0 marks a real
// parcel: blue - 1 is its row direction (FieldParcels.angle_code) and the land cover masks it by
// COVER_PARCEL_MASK instead of the FIELD outline. parcel_rect = (x, z, 1 / width, 1 / height) in
// world units. Off (the default battle) when the map has no fields.
uniform bool parcels_on = false;
// Riparian belt (TASK-223g): L8 signed distance to the belt's outer edge in metres (code =
// 127.5 + m / belt_range_m x 127.5, VegetationMasks.bind_belt), bilinear. belt_rect = (x, z,
// 1 / width, 1 / height) in world units. A parcel ends where the margin is below a noise value x
// belt_jitter_m (RiparianBelt.cuts_field): a smooth jittered field edge at any parcel pixel size.
uniform bool belt_on = false;
uniform sampler2D belt_margin : filter_linear, repeat_disable, hint_default_white;
uniform vec4 belt_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float belt_range_m = 8.0;
uniform float belt_jitter_m = 5.0;
// Noise frequency per world unit (RiparianBelt.FIELD_JITTER_WAVELENGTH_M).
uniform float belt_noise_freq = 1.0;
// Real parcels (TASK-215b): the exact edges (RealParcels.edge_image, RGB8 like parcel_map): per
// texel near an edge its line (red: 1 + angle code, green: signed distance of the texel centre,
// +-PARCEL_EDGE_RANGE_M metres over the coarser PARCEL_EDGE_TEXEL texels, blue: 1 + edge kind), so
// edges are the straight polygon edges at every zoom instead of 5 m texel steps; balk half width
// (metres) per blue code.
uniform bool parcel_edges_on = false;
uniform sampler2D parcel_edges : filter_nearest, repeat_disable, hint_default_black;
uniform vec4 parcel_balk_half_m = vec4(0.0, 0.0, 3.5, 5.0);
// Real parcels (TASK-215b) show: on a real parcel the satellite layer only lends this share of its
// hue (at the crop's own luminance) at every distance instead of taking over far away, so the
// parcels keep their edges and contrast (RealParcelLook.satellite_hue).
uniform bool parcel_real = false;
uniform float parcel_satellite_hue = 0.15;
// Per kind: coarse stripes along the rows (period in m, brightness swing; CropKind.stripe_m).
uniform vec2 crop_stripe[10];
// Per kind: the tramline period in metres (0 = none; TASK-217d, set on HIGH only), the pair of
// tracks (gauge, track width in metres) and the brightness factor of a track.
uniform float crop_tram[10];
// TASK-249 (CropKind.canopy_tone, TerrainGround.set_parcels; `true` + "gpu_crops" only): near the
// camera, where the standing crops stand, the parcel takes the measured tone of their canopy
// (linear factor per kind), full up to crop_canopy_ramp.x and none beyond .y (view distance,
// metres), so the ground meets the plants at the end of their ring.
uniform bool crop_canopy_on = false;
uniform vec3 crop_canopy[10];
uniform vec2 crop_canopy_ramp = vec2(70.0, 150.0);
uniform vec2 crop_tram_geometry = vec2(1.8, 0.45);
uniform float crop_tram_dark = 0.78;
// RealParcels.EDGE_TEXEL / EDGE_RANGE_M.
const float PARCEL_EDGE_TEXEL = 2.0;
const float PARCEL_EDGE_RANGE_M = 15.0;
uniform sampler2D parcel_map : filter_nearest, repeat_disable, hint_default_black;
uniform vec4 parcel_rect = vec4(0.0, 0.0, 1.0, 1.0);
// Metres per parcel map texel.
uniform float parcel_mpp = 5.0;
uniform float metres_per_unit = 144.34;
// Per kind: plant and furrow colour (linear) and (row spacing in m, plant width fraction).
uniform vec3 crop_plant[10];
uniform vec3 crop_furrow[10];
uniform vec2 crop_row[10];
uniform float parcel_brightness = 0.12;
uniform float parcel_hue = 0.07;
// Rows fade to the average colour as one row spans this many pixels (from .. to).
uniform vec2 row_fade = vec2(0.3, 0.8);
// Parcels fade out on ground steeper than this slope (1 - normal.y), from .. to.
uniform vec2 parcel_slope = vec2(0.08, 0.14);
// `true` farmland look (TASK-200, CropLook twins; off for `balanced`: nothing below runs). Per kind
// the harvest-state colour (linear) and whether the parcel keeps the ground (grass) look.
uniform bool crop_true = false;
// the battle look: the fields' structure (field_structure.gdshaderinc) in place of the patches and
// stripes.
uniform bool fs_on = false;
// The balks of the open land are grass, drawn as the meadow (no tracks run on them).
uniform bool fs_grass_balk = false;
// x: how much of its own colour a meadow has near and far, y: the share of the ground's tiled
// detail map (ground_detail) left on a field, whose 9 m repeat showed as a weave.
uniform vec2 fs_ground = vec2(0.7, 0.25);
uniform vec3 crop_harvest[10];
uniform float crop_ground[10];
// Satellite tint share and the mip level that reads the layer over about one parcel.
uniform float crop_tint = 0.5;
uniform float crop_tint_lod = 4.0;
uniform float crop_saturation = 1.2;
uniform float harvest_share = 0.3;
// Rows full below .x and gone from .y (camera distance in metres).
uniform vec2 row_distance_m = vec2(50.0, 150.0);
// Headland (TASK-250b, CropCatalog; CropLook.headland_factor / edge_zone): width in parcel-map uv
// (x, z; procedural parcels: next to a balk) and in metres (real parcels: from the exact edge),
// its brightness factor; on real parcels the grass margin (width in metres, linear colour) along
// the edge and the bare soil (linear) of the tractor entrance gaps on track edges.
uniform vec2 headland_uv = vec2(0.0);
uniform float headland_m = 6.0;
uniform float headland_tone = 0.82;
uniform float headland_margin_m = 1.2;
uniform vec3 margin_colour = vec3(0.27, 0.3, 0.09);
uniform vec3 entrance_colour = vec3(0.26, 0.19, 0.11);

// Town ground (TASK-274e, ADR 0048, TownGroundMap): town_classes holds a TownGroundRules.Ground per
// 4 m cell (R8, 0 = none) from the world corner town_origin on. Where a class shows it replaces the
// splat layers. Per class (TownLookSettings, data/map/town_look.tres): the ground texture layer and
// a second one (-1: none), their colour factors, town_scale = (repeats per metre of both, patches
// of the second per metre, noise threshold of its patches), town_shows = (brightness swing, share
// of the procedural detail, share of the far grass tone). Off on maps without town data.
uniform bool town_on = false;
uniform sampler2D town_classes : filter_nearest, repeat_disable, hint_default_black;
// TownGroundMap.near: 0 only where no class lies within 16 m; NEAR_CELLS cells a texel.
uniform sampler2D town_near : filter_linear, repeat_disable, hint_default_black;
uniform vec2 town_origin = vec2(0.0);
uniform vec2 town_layers[9];
uniform vec3 town_tint[9];
uniform vec3 town_mix_tint[9];
uniform vec4 town_scale[9];
uniform vec3 town_shows[9];
// Border width in metres: between two classes, two soft (green) ones, a green one and trodden
// ground; w: how much more than its share trodden ground counts.
uniform vec4 town_edge_m = vec4(1.0, 4.0, 1.6, 1.08);
// The borders wander by x metres, y waves per metre.
uniform vec2 town_warp = vec2(1.1, 0.167);
const float TOWN_CELL_M = 4.0;
const float TOWN_NEAR_CELLS = 8.0;
const int TOWN_CLASSES = 9;
const int TOWN_HARD_LAST = 4;
const int TOWN_TRODDEN = 8;

// Land-cover raster (TASK-108g, ADR 0028; CoverLook): with cover_on the crops show only inside the
// noisy outline of the FIELD cover, the GLSL twin of CoverLook.has_kind(FIELD) (same integer
// hashes, ScatterPlanner.tile_seed via forest_hash.gdshaderinc). land_cover holds the raw Kind
// codes (R8); cover_frame = (x, z of the centre of cell (0, 0), cell size, unused).
uniform bool cover_on = false;
uniform sampler2D land_cover : filter_nearest, repeat_disable, hint_default_black;
uniform vec4 cover_frame = vec4(0.0, 0.0, 1.0, 0.0);
// CoverLook constants (tests/unit/test_cover_look.gd compares them).
const int COVER_FIELD = 2;
// CoverLook.PARCEL_KINDS_MASK: the kinds a real parcel (TASK-215b) shows on.
const int COVER_PARCEL_MASK = 903;
const float COVER_NOISE_CELLS = 2.5;
const float COVER_NOISE_FINE_CELLS = 0.9;
const float COVER_NOISE_AMPLITUDE = 0.6;
const float COVER_NOISE_FINE_AMPLITUDE = 0.3;
const uint COVER_NOISE_SALT = 4234u; // 0x108A
const uint COVER_FINE_SALT = 4235u; // 0x108B

#include "res://assets/shaders/crop_material.gdshaderinc"

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// CoverLook._lattice / _value_noise: integer-hashed lattice values, smoothly interpolated.
float cover_lattice(ivec2 c, uint salt) {
	uint h = forest_tile_seed(salt, c, COVER_NOISE_SALT);
	return float(h & 16777215u) / 16777216.0;
}

float cover_value_noise(vec2 p, float spacing, uint salt) {
	vec2 q = p / spacing;
	vec2 i = floor(q);
	vec2 f = q - i;
	f = f * f * (3.0 - 2.0 * f);
	ivec2 c = ivec2(i);
	float a = mix(cover_lattice(c, salt), cover_lattice(c + ivec2(1, 0), salt), f.x);
	float b = mix(cover_lattice(c + ivec2(0, 1), salt), cover_lattice(c + ivec2(1, 1), salt), f.x);
	return mix(a, b, f.y);
}

// CoverLook.kinds_weight / has_kind for the cover Kinds whose bits (1 << Kind) are set in `mask`:
// inside their noisy outline. Beyond the raster the OPEN bit decides (CoverLook.world_rect).
bool in_cover(vec2 xz, int mask) {
	ivec2 size = textureSize(land_cover, 0);
	float cell = cover_frame.z;
	vec2 raw = (xz - cover_frame.xy) / cell;
	if (any(lessThan(raw, vec2(-0.5))) || any(greaterThanEqual(raw, vec2(size) - 0.5))) {
		return (mask & 1) != 0;
	}
	vec2 uv = clamp(raw, vec2(0.0), vec2(size - 1));
	ivec2 i = min(ivec2(floor(uv)), size - 1);
	vec2 f = uv - vec2(i);
	ivec2 j = min(i + 1, size - 1);
	float w = 0.0;
	w += ((mask >> int(texelFetch(land_cover, i, 0).r * 255.0 + 0.5)) & 1) != 0 ? (1.0 - f.x) * (1.0 - f.y) : 0.0;
	w += ((mask >> int(texelFetch(land_cover, ivec2(j.x, i.y), 0).r * 255.0 + 0.5)) & 1) != 0 ? f.x * (1.0 - f.y) : 0.0;
	w += ((mask >> int(texelFetch(land_cover, ivec2(i.x, j.y), 0).r * 255.0 + 0.5)) & 1) != 0 ? (1.0 - f.x) * f.y : 0.0;
	w += ((mask >> int(texelFetch(land_cover, j, 0).r * 255.0 + 0.5)) & 1) != 0 ? f.x * f.y : 0.0;
	if (w <= 0.0 || w >= 1.0) {
		return w > 0.5;
	}
	float noise = (cover_value_noise(xz, cell * COVER_NOISE_CELLS, COVER_NOISE_SALT) - 0.5) * COVER_NOISE_AMPLITUDE
		+ (cover_value_noise(xz, cell * COVER_NOISE_FINE_CELLS, COVER_FINE_SALT) - 0.5) * COVER_NOISE_FINE_AMPLITUDE;
	return w + noise > 0.5;
}

// CoverLook.has_kind(FIELD, x, z).
bool in_field_cover(vec2 xz) {
	return in_cover(xz, 1 << COVER_FIELD);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

ivec4 town_quad(ivec2 i, ivec2 size) {
	// Outside the texture is no town ground (texelFetch there is undefined).
	ivec2 j = i + 1;
	bvec4 inside = bvec4(i.x >= 0, j.x < size.x, i.y >= 0, j.y < size.y);
	int a = inside.x && inside.z ? int(texelFetch(town_classes, i, 0).r * 255.0 + 0.5) : 0;
	int b = inside.y && inside.z ? int(texelFetch(town_classes, ivec2(j.x, i.y), 0).r * 255.0 + 0.5) : 0;
	int c = inside.x && inside.w ? int(texelFetch(town_classes, ivec2(i.x, j.y), 0).r * 255.0 + 0.5) : 0;
	int d = inside.y && inside.w ? int(texelFetch(town_classes, j, 0).r * 255.0 + 0.5) : 0;
	return min(ivec4(a, b, c, d), ivec4(TOWN_CLASSES - 1));
}

// TownGroundMap.lookup: the class that shows at `xz` (cls.x), the class next to it (cls.y) and the
// share of the first (0.5 .. 1), from the bilinear weights of the four nearest cells at a slightly
// wandering point. (0, 0) and 1 off the towns.
void town_lookup(vec2 xz, float foot_m, out ivec2 cls, out float share) {
	cls = ivec2(0);
	share = 1.0;
	vec2 m = (xz - town_origin) * metres_per_unit;
	vec2 g = m / TOWN_CELL_M;
	ivec2 size = textureSize(town_classes, 0);
	if (any(lessThan(g, vec2(0.0))) || any(greaterThan(g, vec2(size)))) {
		return;
	}
	if (textureLod(town_near, g / (TOWN_NEAR_CELLS * vec2(textureSize(town_near, 0))), 0.0).r <= 0.0) {
		return;
	}
	if (town_quad(ivec2(floor(g - 0.5)), size) == ivec4(0)) {
		return;
	}
	vec2 q = m * town_warp.y;
	vec2 wander = vec2(value_noise(q), value_noise(q + vec2(31.7, 11.3))) * 2.0 - 1.0;
	g += wander * town_warp.x * 0.70710678 / TOWN_CELL_M - 0.5;
	ivec4 c = town_quad(ivec2(floor(g)), size);
	if (c.x == c.y && c.x == c.z && c.x == c.w) {
		cls = c.xx;
		return;
	}
	vec2 f = g - floor(g);
	vec4 w = vec4((1.0 - f.x) * (1.0 - f.y), f.x * (1.0 - f.y), (1.0 - f.x) * f.y, f.x * f.y);
	// A trodden path is one cell wide: it counts more, so its line stays whole.
	w *= mix(vec4(1.0), vec4(town_edge_m.w), vec4(equal(c, ivec4(TOWN_TRODDEN))));
	vec4 sums = vec4(
			dot(w, vec4(equal(c, c.xxxx))), dot(w, vec4(equal(c, c.yyyy))),
			dot(w, vec4(equal(c, c.zzzz))), dot(w, vec4(equal(c, c.wwww))));
	float first = -1.0;
	float second = 0.0;
	for (int i = 0; i < 4; i++) {
		if (sums[i] > first) {
			first = sums[i];
			cls.x = c[i];
		}
	}
	cls.y = cls.x;
	for (int i = 0; i < 4; i++) {
		if (c[i] != cls.x && sums[i] > second) {
			second = sums[i];
			cls.y = c[i];
		}
	}
	if (second <= 0.0) {
		return;
	}
	bool soft = cls.x > TOWN_HARD_LAST && cls.y > TOWN_HARD_LAST;
	float border = soft ? (cls.x == TOWN_TRODDEN || cls.y == TOWN_TRODDEN ? town_edge_m.z : town_edge_m.y) : town_edge_m.x;
	float width = min(max(border, foot_m), TOWN_CELL_M);
	share = 0.5 + 0.5 * clamp((first - second) * TOWN_CELL_M / width, 0.0, 1.0);
}

// Whether the cell at `xz` is not paved: no class, lawn, rough grass or trodden earth.
bool town_is_soft(vec2 xz) {
	if (!town_on) {
		return true;
	}
	ivec2 i = ivec2(floor((xz - town_origin) * metres_per_unit / TOWN_CELL_M));
	if (any(lessThan(i, ivec2(0))) || any(greaterThanEqual(i, textureSize(town_classes, 0)))) {
		return true;
	}
	int c = int(texelFetch(town_classes, i, 0).r * 255.0 + 0.5);
	return c == 0 || c > TOWN_HARD_LAST;
}

// The share of the procedural detail (ground_detail) at `xz`: the nearest cell's class.
float town_detail(vec2 xz) {
	ivec2 i = ivec2(floor((xz - town_origin) * metres_per_unit / TOWN_CELL_M));
	ivec2 size = textureSize(town_classes, 0);
	if (any(lessThan(i, ivec2(0))) || any(greaterThanEqual(i, size))) {
		return 1.0;
	}
	int c = min(int(texelFetch(town_classes, i, 0).r * 255.0 + 0.5), TOWN_CLASSES - 1);
	return c == 0 ? 1.0 : town_shows[c].y;
}

// Planar texture coordinates of one sample: the near scale, and with anti-tiling the larger,
// rotated second one (far_rot rotates world (x, z) into its frame).
// With ground_variants (TASK-250c) the second sample is the layer's second photoscan instead,
// rotated at far_scale x its own real size (`variant_rep`: the coarse mip the old second sample
// read, so it costs no more) and brought to the base layer's mean by `gain`.
struct Planar {
	vec3 near;
	vec2 near_dx;
	vec2 near_dy;
	vec3 far;
	vec2 far_dx;
	vec2 far_dy;
	vec3 gain;
};

Planar planar_coords(int layer, float repeat, float variant_rep, vec2 xz, vec2 dx, vec2 dy, mat2 far_rot) {
	float inv = 1.0 / repeat;
	float far_inv = inv / far_scale;
	int far_layer = layer;
	vec3 gain = vec3(1.0);
	if (ground_variants) {
		far_inv = 1.0 / (variant_rep * far_scale);
		far_layer = layer + LAYER_COUNT;
		gain = variant_gain[layer];
	}
	Planar c;
	c.near = vec3(xz * inv, float(layer));
	c.near_dx = dx * inv;
	c.near_dy = dy * inv;
	c.far = vec3(far_rot * xz * far_inv, float(far_layer));
	c.far_dx = far_rot * dx * far_inv;
	c.far_dy = far_rot * dy * far_inv;
	c.gain = gain;
	return c;
}

// Tangent-space normal (xyz) and roughness / AO (out) of one fetch of normal_rough_ao.
vec3 unpack_normal(vec4 texel, out vec2 ra) {
	vec2 xy = texel.rg * 2.0 - 1.0;
	ra = texel.ba;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}

// Albedo / height of a planar sample; far_mix 0 = only the near scale, 1 = only the far one
// (the scale that does not show is not fetched).
vec4 planar_albedo(Planar c, float far_mix) {
	vec4 ah = vec4(0.0);
	if (far_mix < 1.0) {
		ah = textureGrad(albedo_height, c.near, c.near_dx, c.near_dy);
	}
	if (far_mix > 0.0) {
		vec4 second = textureGrad(albedo_height, c.far, c.far_dx, c.far_dy);
		second.rgb *= c.gain;
		ah = mix(ah, second, far_mix);
	}
	return ah;
}

// Normal and roughness / AO of a planar sample, as planar_albedo.
vec3 planar_detail(Planar c, float far_mix, mat2 far_rot, out vec2 ra) {
	vec3 n = vec3(0.0);
	ra = vec2(0.0);
	if (far_mix < 1.0) {
		n = unpack_normal(textureGrad(normal_rough_ao, c.near, c.near_dx, c.near_dy), ra);
	}
	if (far_mix > 0.0) {
		vec2 ra2;
		vec3 n2 = unpack_normal(textureGrad(normal_rough_ao, c.far, c.far_dx, c.far_dy), ra2);
		// The far sample's tangent frame is rotated by far_rotation: rotate its normal back into
		// the planar frame (x, -z). Undoing rot in world (x, z) is transpose(rot); with green
		// along -v on both sides (F = diag(1, -1)) that becomes F * transpose(rot) * F = rot.
		n2.xy = far_rot * n2.xy;
		n = mix(n, n2, far_mix);
		ra = mix(ra, ra2, far_mix);
	}
	return n;
}

// The flat ground of town class `c` (> 0) at `m` metres (derivatives `dx`, `dy`, metres): its
// texture tinted to the class's colour, with patches of the second one; `patches` = the soft
// brightness noise (-1 .. 1), height in ah.a.
void town_surface(int c, vec2 m, vec2 dx, vec2 dy, mat2 far_rot, float patches, out vec4 ah, out vec3 n, out vec2 ra) {
	vec4 scale = town_scale[c];
	float mixed = 0.0;
	if (town_layers[c].y >= 0.0) {
		mixed = smoothstep(scale.w - 0.18, scale.w + 0.18, value_noise(m * scale.z) * 0.7 + value_noise(m * scale.z * 3.1) * 0.3);
	}
	ah = vec4(0.0);
	n = vec3(0.0);
	ra = vec2(0.0);
	if (mixed < 1.0) {
		vec3 uv = vec3(m * scale.x, town_layers[c].x);
		ah = textureGrad(albedo_height, uv, dx * scale.x, dy * scale.x) * vec4(town_tint[c], 1.0);
		n = unpack_normal(textureGrad(normal_rough_ao, uv, dx * scale.x, dy * scale.x), ra);
	}
	if (mixed > 0.0) {
		// Rotated, so the two textures do not repeat on the same lines (normal: planar_detail).
		vec3 uv = vec3(far_rot * m * scale.y, town_layers[c].y);
		vec2 dx2 = far_rot * dx * scale.y;
		vec2 dy2 = far_rot * dy * scale.y;
		vec2 ra2;
		vec3 n2 = unpack_normal(textureGrad(normal_rough_ao, uv, dx2, dy2), ra2);
		n2.xy = far_rot * n2.xy;
		ah = mix(ah, textureGrad(albedo_height, uv, dx2, dy2) * vec4(town_mix_tint[c], 1.0), mixed);
		n = mix(n, n2, mixed);
		ra = mix(ra, ra2, mixed);
	}
	ah.rgb *= 1.0 + town_shows[c].x * patches;
}

// Triplanar blend weights of the three projections (x, y, z) for the world normal `wn`.
vec3 triplanar_blend(vec3 wn) {
	vec3 blend = pow(abs(wn), vec3(4.0));
	return blend / (blend.x + blend.y + blend.z);
}

// Triplanar rock: albedo / height blended over the three projections.
vec4 triplanar_albedo(float repeat, vec3 pos, vec3 dpx, vec3 dpy, vec3 wn) {
	float inv = 1.0 / repeat;
	vec3 blend = triplanar_blend(wn);
	float l = float(ROCK);
	return textureGrad(albedo_height, vec3(pos.zy * inv, l), dpx.zy * inv, dpy.zy * inv) * blend.x
		+ textureGrad(albedo_height, vec3(pos.xz * inv, l), dpx.xz * inv, dpy.xz * inv) * blend.y
		+ textureGrad(albedo_height, vec3(pos.xy * inv, l), dpx.xy * inv, dpy.xy * inv) * blend.z;
}

// Triplanar rock: the world-space normal (whiteout blend per projection) and roughness / AO.
vec3 triplanar_detail(float repeat, vec3 pos, vec3 dpx, vec3 dpy, vec3 wn, out vec2 ra) {
	float inv = 1.0 / repeat;
	vec3 blend = triplanar_blend(wn);
	float l = float(ROCK);
	vec2 rax;
	vec2 ray;
	vec2 raz;
	vec3 nx = unpack_normal(textureGrad(normal_rough_ao, vec3(pos.zy * inv, l), dpx.zy * inv, dpy.zy * inv), rax);
	vec3 ny = unpack_normal(textureGrad(normal_rough_ao, vec3(pos.xz * inv, l), dpx.xz * inv, dpy.xz * inv), ray);
	vec3 nz = unpack_normal(textureGrad(normal_rough_ao, vec3(pos.xy * inv, l), dpx.xy * inv, dpy.xy * inv), raz);
	// OpenGL green points to -v. The planar (x, z) frame has its binormal along -z, so green
	// must point to -z on the y projection; on the x (zy) and z (xy) projections v runs along
	// world +y, so green must point to +y: flip it there.
	// Simplification: the projections ignore the face sign (no mirroring for faces pointing to
	// -x / -z); the rock detail is irregular enough that the mirrored relief does not show.
	ny.y = -ny.y;
	nx.y = -nx.y;
	nz.y = -nz.y;
	nx = vec3(nx.xy + wn.zy, abs(nx.z) * wn.x);
	ny = vec3(ny.xy + wn.xz, abs(ny.z) * wn.y);
	nz = vec3(nz.xy + wn.xy, abs(nz.z) * wn.z);
	ra = rax * blend.x + ray * blend.y + raz * blend.z;
	return normalize(nx.zyx * blend.x + ny.xzy * blend.y + nz.xyz * blend.z);
}

// ParcelMap.label_at_metres: the parcel map's texel at `puv` (`pm`, already sampled), or next to
// a real parcel edge the texel 1.5 texels beyond the exact edge line on the point's side, BALK
// within the balk half width of a track / hedge edge. `edge_m`: metres from the edge (beyond its
// balk), large when no edge is near; `edge` = (metres along the edge line, its edge kind code
// (1 + PARCEL_EDGE_*), its direction code (FieldParcels.angle_code), unused), zero without one.
vec4 parcel_label(vec2 puv, vec4 pm, out float edge_m, out vec4 edge) {
	edge_m = 1e6;
	edge = vec4(0.0);
	ivec2 size = textureSize(parcel_map, 0);
	ivec2 e_size = textureSize(parcel_edges, 0);
	vec2 p = clamp(puv, vec2(0.0), vec2(0.9999)) * vec2(size) * parcel_mpp;
	float edge_mpp = parcel_mpp * PARCEL_EDGE_TEXEL;
	ivec2 i = clamp(ivec2(floor(p / edge_mpp)), ivec2(0), e_size - 1);
	vec4 e = texelFetch(parcel_edges, i, 0);
	float code = floor(e.r * 255.0 + 0.5);
	if (code < 0.5) {
		return pm;
	}
	float a = (code - 0.5) / 254.0 * PI;
	vec2 normal_dir = vec2(-sin(a), cos(a));
	float d = dot(p - (vec2(i) + 0.5) * edge_mpp, normal_dir) + (e.g * 2.0 - 1.0) * PARCEL_EDGE_RANGE_M;
	float side = d >= 0.0 ? 1.0 : -1.0;
	vec2 q_m = p - normal_dir * d + normal_dir * side * 1.5 * parcel_mpp;
	ivec2 q = clamp(ivec2(floor(q_m / parcel_mpp)), ivec2(0), size - 1);
	vec4 label = texelFetch(parcel_map, q, 0);
	int kind = int(e.b * 255.0 + 0.5);
	float half_m = parcel_balk_half_m[clamp(kind, 0, 3)];
	edge_m = abs(d) - half_m;
	edge = vec4(dot(p + parcel_rect.xy * metres_per_unit, vec2(cos(a), sin(a))), float(kind), code, 0.0);
	if (abs(d) < half_m) {
		label = vec4(8.0 / 255.0, label.g, max(label.b, 1.0 / 255.0), label.a);
	}
	return label;
}

// 1 when the parcel map holds a balk (kind 8) at `puv`, else 0 (the headland lies next to it).
float parcel_balk(vec2 puv) {
	float k = textureLod(parcel_map, clamp(puv, vec2(0.0), vec2(0.9999)), 0.0).r * 255.0;
	return step(7.5, k) * step(k, 8.5);
}
// What ground_surface returns: linear albedo, tangent-space normal (normal_strength applied,
// unit length), raw roughness / AO of the layers, how much a crop parcel covers the ground (the
// grass tone stays off it) and how much of the colour is a real parcel's own
// (parcel_satellite_hue applies there).
struct GroundSurface {
	vec3 albedo;
	vec3 n;
	vec2 rough_ao;
	float crop_cover;
	float parcel_keep;
	// Share of ground_detail (less on the paving of a town, TASK-274e).
	float detail;
};

// The direction of rows from their angle code (FieldParcels.code_angle), the same vector as
// vec2(cos(a), sin(a)). Written so that the compiler cannot reuse the sine and cosine taken at the
// start of a parcel: holding them until the field structure needs them takes two more registers
// through the whole shader, and on the target GPU that alone cost 1.2 ms a frame (TASK-351).
vec2 rows_direction(float code) {
	float a = (code - 0.5) / 254.0 * PI;
	return vec2(sin(a + 0.5 * PI), cos(a - 0.5 * PI));
}

// The rotation of the anti-tiling second sample (world x, z into its frame).
mat2 ground_far_rot() {
	float far_c = cos(far_rotation);
	float far_s = sin(far_rotation);
	return mat2(vec2(far_c, far_s), vec2(-far_s, far_c));
}

// The ground at world point `pos` with world normal `wn`, the screen derivatives `dpx` / `dpy`
// of the position (taken in uniform control flow by the caller), the per-vertex layer weights
// `wa` (0-3) / `wb` (4-6), the view distance `view_distance` (world units; the bake passes its
// own), the satellite sample `satellite` (satellite_sample) and the view matrix / view-space
// tangent frame of the fragment (the triplanar rock's normal). No implicit derivatives: callable
// from a non-uniform branch.
GroundSurface ground_surface(
		vec3 pos, vec3 wn, vec3 dpx, vec3 dpy, vec4 wa, vec3 wb, float view_distance,
		vec4 satellite, mat4 view_matrix, vec3 tangent, vec3 binormal, vec3 normal_v) {
	vec2 xz = pos.xz;
	float w[7] = float[7](wa.r, wa.g, wa.b, wa.a, wb.x, wb.y, wb.z);
	// The town ground (TASK-274e): inside a class the splat layers get no weight at all.
	ivec2 town = ivec2(0);
	float town_share = 1.0;
	if (town_on) {
		town_lookup(xz, max(length(dpx.xz), length(dpy.xz)) * metres_per_unit, town, town_share);
	}
	if (town.x > 0 && (town.y > 0 || town_share >= 1.0)) {
		w = float[7](0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0);
	}
	float far_mix = 0.0;
	if (anti_tiling) {
		if (ground_variants) {
			// The two photoscans of each layer (TASK-250c, CropMaterial.variant_weights).
			far_mix = cm_variant_weight(xz * metres_per_unit, CM_VARIANT_SALT);
		} else {
			far_mix = smoothstep(0.3, 0.7, value_noise(xz * anti_tiling_frequency));
		}
	}
	mat2 far_rot = ground_far_rot();
	float tri = 0.0;
	if (triplanar) {
		tri = smoothstep(triplanar_slope - triplanar_band, triplanar_slope + triplanar_band, 1.0 - wn.y);
	}
	// Real-size texture close up, the far pattern beyond (both only inside the cross-fade band).
	float scale_far = smoothstep(scale_fade.x, scale_fade.y, view_distance);

	// First the albedo / height of every layer with a weight: the heights decide which layers
	// survive the height blending.
	vec4 ah[7];
	float best = -1.0;
	for (int i = 0; i < LAYER_COUNT; i++) {
		ah[i] = vec4(0.0);
		if (w[i] > WEIGHT_EPSILON) {
			for (int s = 0; s < 2; s++) {
				float f = s == 0 ? 1.0 - scale_far : scale_far;
				if (f > 0.0) {
					float repeat = s == 0 ? layer_repeat[i] : layer_repeat_far[i];
					float v_repeat = s == 0 ? variant_repeat[i] : variant_repeat_far[i];
					vec4 one = vec4(0.0);
					if (i != ROCK || tri < 1.0) {
						one = planar_albedo(planar_coords(i, repeat, v_repeat, xz, dpx.xz, dpy.xz, far_rot), far_mix);
					}
					if (i == ROCK && tri > 0.0) {
						one = mix(one, triplanar_albedo(repeat, pos, dpx, dpy, wn), tri);
					}
					ah[i] += one * f;
				}
			}
			best = max(best, w[i] + ah[i].a);
		}
	}

	// Height blending: sharp edges where the higher material pokes through. Only the surviving
	// layers (most pixels: one) fetch their normal and roughness / AO.
	vec3 albedo = vec3(0.0);
	vec3 n = vec3(0.0);
	vec2 rough_ao = vec2(0.0);
	float total = 0.0;
	for (int i = 0; i < LAYER_COUNT; i++) {
		if (w[i] > WEIGHT_EPSILON) {
			float hw = max(0.0, w[i] + ah[i].a - best + height_blend);
			if (hw > 0.0) {
				vec3 nt = vec3(0.0);
				vec2 ra = vec2(0.0);
				for (int s = 0; s < 2; s++) {
					float f = s == 0 ? 1.0 - scale_far : scale_far;
					if (f > 0.0) {
						float repeat = s == 0 ? layer_repeat[i] : layer_repeat_far[i];
					float v_repeat = s == 0 ? variant_repeat[i] : variant_repeat_far[i];
						vec3 one = vec3(0.0, 0.0, 1.0);
						vec2 one_ra = vec2(1.0);
						if (i != ROCK || tri < 1.0) {
							one = planar_detail(planar_coords(i, repeat, v_repeat, xz, dpx.xz, dpy.xz, far_rot), far_mix, far_rot, one_ra);
						}
						if (i == ROCK && tri > 0.0) {
							vec2 tra;
							vec3 twn = triplanar_detail(repeat, pos, dpx, dpy, wn, tra);
							// World normal -> tangent space of this fragment (view-space TBN).
							vec3 v = (view_matrix * vec4(twn, 0.0)).xyz;
							one = mix(one, vec3(dot(v, tangent), dot(v, binormal), dot(v, normal_v)), tri);
							one_ra = mix(one_ra, tra, tri);
						}
						nt += one * f;
						ra += one_ra * f;
					}
				}
				albedo += ah[i].rgb * layer_tint[i] * hw;
				n += nt * hw;
				rough_ao += ra * hw;
				total += hw;
			}
		}
	}
	total = max(total, 1e-5);
	albedo /= total;
	rough_ao /= total;
	float detail_share = 1.0;
	// How much the ground is paved: the far grass tone stays off it, as off the crops.
	float paved = 0.0;
	if (max(town.x, town.y) > 0) {
		n /= total;
		vec2 m = (xz - town_origin) * metres_per_unit;
		vec2 dx = dpx.xz * metres_per_unit;
		vec2 dy = dpy.xz * metres_per_unit;
		float patches = value_noise(m * 0.045) * 1.2 + value_noise(m * 0.21) * 0.8 - 1.0;
		vec4 ah1 = vec4(albedo, 0.5);
		vec3 n1 = n;
		vec2 ra1 = rough_ao;
		vec3 shows1 = vec3(0.0, 1.0, 1.0);
		if (town.x > 0) {
			town_surface(town.x, m, dx, dy, far_rot, patches, ah1, n1, ra1);
			shows1 = town_shows[town.x];
		}
		if (town_share < 1.0) {
			vec4 ah2 = vec4(albedo, 0.5);
			vec3 n2 = n;
			vec2 ra2 = rough_ao;
			vec3 shows2 = vec3(0.0, 1.0, 1.0);
			if (town.y > 0) {
				town_surface(town.y, m, dx, dy, far_rot, patches, ah2, n2, ra2);
				shows2 = town_shows[town.y];
			}
			// The higher material pokes through along the border.
			float k = 1.0 - town_share;
			k = clamp(k + (ah2.a - ah1.a) * 2.0 * k * (1.0 - k), 0.0, 1.0);
			ah1 = mix(ah1, ah2, k);
			n1 = mix(n1, n2, k);
			ra1 = mix(ra1, ra2, k);
			shows1 = mix(shows1, shows2, k);
		}
		albedo = ah1.rgb;
		n = n1;
		rough_ao = ra1;
		detail_share = shows1.y;
		paved = 1.0 - shows1.z;
	}
	n = normalize(vec3(n.xy * normal_strength, max(n.z, 1e-3)));

	// How much of the colour is a real parcel's own (parcel_satellite_hue applies there).
	float parcel_keep = 0.0;
	// How much a crop parcel covers the grass ground here (the grass tone stays off it).
	float crop_cover = 0.0;
	if (parcels_on) {
		vec2 xz_m = xz * metres_per_unit;
		// fwidth(xz_m), from the caller's derivatives.
		vec2 fw_m = (abs(dpx.xz) + abs(dpy.xz)) * metres_per_unit;
		vec2 puv = (xz - parcel_rect.xy) * parcel_rect.zw;
		vec4 pm = textureLod(parcel_map, clamp(puv, vec2(0.0), vec2(0.9999)), 0.0);
		float edge_m = 1e6;
		vec4 edge_line = vec4(0.0);
		if (parcel_edges_on) {
			pm = parcel_label(puv, pm, edge_m, edge_line);
		}
		int kind = int(pm.r * 255.0 + 0.5);
		if (fs_grass_balk && kind == 8) {
			kind = 7;
		}
		if (belt_on && kind > 0) {
			vec2 belt_uv = (xz - belt_rect.xy) * belt_rect.zw;
			float margin_m = (textureLod(belt_margin, clamp(belt_uv, vec2(0.0), vec2(1.0)), 0.0).r - 0.5) * 2.0 * belt_range_m;
			if (margin_m < value_noise(xz * belt_noise_freq) * belt_jitter_m) {
				kind = 0;
			}
		}
		float angle_code = floor(pm.b * 255.0 + 0.5);
		bool real_parcel = angle_code > 0.5;
		if (cover_on && kind > 0 && !(real_parcel ? in_cover(xz, COVER_PARCEL_MASK) : in_field_cover(xz))) {
			kind = 0;
		}
		if (kind > 0 && kind < PARCEL_KINDS && puv.x >= 0.0 && puv.y >= 0.0 && puv.x < 1.0 && puv.y < 1.0) {
			float g = pm.g * 255.0 + 0.5;
			float rows_along_x = mod(floor(g), 2.0);
			int parcel_id = int(floor(g * 0.5));
			float pid = float(parcel_id) / 127.0;
			float across = mix(xz_m.x, xz_m.y, rows_along_x);
			float across_px = mix(fw_m.x, fw_m.y, rows_along_x);
			// Along the rows (metres) and the rows' world (x, z) direction (TASK-250c materials).
			float along = mix(xz_m.y, xz_m.x, rows_along_x);
			vec2 row_dir = rows_along_x > 0.5 ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
			if (real_parcel) {
				// FieldParcels.code_angle: rows along (cos a, sin a), measured across them.
				float a = (angle_code - 0.5) / 254.0 * PI;
				vec2 normal_dir = vec2(-sin(a), cos(a));
				across = dot(xz_m, normal_dir);
				across_px = abs(normal_dir.x) * fw_m.x + abs(normal_dir.y) * fw_m.y;
				row_dir = vec2(cos(a), sin(a));
				along = dot(xz_m, row_dir);
			}
			// The rows' angle code, 0.5 along x and 127.5 along z on a parcel without one; without
			// the headland's turn, which the structure leaves out (one more register,
			// rows_direction).
			float field_code = real_parcel ? angle_code : 127.5 - 127.0 * rows_along_x;
			float view_m = view_distance * metres_per_unit;
			bool is_balk = kind == 8;
			// The pixel footprint in metres (the far macro bake: its 2 m texels).
			float foot_m = max(fw_m.x, fw_m.y);
			// TASK-250b (parcel_variation.gdshaderinc, CropLook twins): next to a real parcel's
			// exact edge the grass margin, then the headland whose rows run along the edge; a
			// tractor entrance gap cuts both next to a track edge (bare, driven soil).
			float margin_k = 0.0;
			float headland_k = 0.0;
			float entrance_k = 0.0;
			if (crop_true && real_parcel && edge_line.y > 0.5 && !is_balk) {
				entrance_k = pv_entrance_weight(
						parcel_id, int(edge_line.z + 0.5), edge_line.x, edge_line.y, edge_m, foot_m, headland_m);
				headland_k = pv_headland_weight(edge_m, foot_m, headland_m) * (1.0 - entrance_k);
				margin_k = pv_margin_weight(edge_m, foot_m, headland_margin_m) * (1.0 - entrance_k);
				if (pv_headland_rows(edge_m, headland_margin_m, headland_m) && entrance_k < 1.0) {
					float ea = (edge_line.z - 0.5) / 254.0 * PI;
					across = edge_m;
					across_px = abs(sin(ea)) * fw_m.x + abs(cos(ea)) * fw_m.y;
					along = edge_line.x;
					row_dir = vec2(cos(ea), sin(ea));
				}
			}
			vec2 row = crop_row[kind];
			// The kind's material (TASK-250c, crop_material.gdshaderinc): the rows wander across by
			// its irregularity while they show.
			bool material_on = crop_true && crop_material_on && !is_balk;
			vec4 surf = crop_surface[kind];
			vec4 relief = crop_relief[kind];
			vec4 grain = crop_grain[kind];
			// The fine detail (row wander, clods, tufts, flowers) only inside the near band: beyond
			// it the work is skipped and its mean (what the macro bake shows) stays.
			float detail_k = material_on ? cm_detail_keep(view_m) : 0.0;
			float row_across = across;
			// Only where the rows still show (a row over ~1 px).
			if (detail_k > 0.0 && grain.y > 0.0 && across_px < row_fade.y * row.x) {
				row_across += cm_row_jitter(along, across, row.x, grain.y * detail_k);
			}
			float ft = across_px / row.x;
			// Rows under a pixel (row_fade) or beyond row_distance_m are their mean: not evaluated
			// (TASK-242, the same result).
			float plant = row.y;
			bool rows_show = ft < row_fade.y && (!crop_true || view_m < row_distance_m.y);
			if (rows_show) {
				float t = row_across / row.x;
				float dist = abs(fract(t) - 0.5) * 2.0;
				float edge = clamp(ft * 2.0, 0.03, 0.5);
				plant = 1.0 - smoothstep(row.y - edge, row.y + edge, dist);
				plant = mix(plant, row.y, smoothstep(row_fade.x, row_fade.y, ft));
			}
			vec3 plant_colour = crop_plant[kind];
			vec3 furrow_colour = crop_furrow[kind];
			if (crop_true) {
				// Rows only up to row_distance_m (no moire), the harvest-state tone on a share of
				// the parcels of each kind.
				plant = mix(row.y, plant, 1.0 - smoothstep(row_distance_m.x, row_distance_m.y, view_m));
				if (!is_balk && fract(pid * 13.7 + 0.31) < harvest_share) {
					plant_colour = mix(plant_colour, crop_harvest[kind], 0.85);
					furrow_colour = mix(furrow_colour, crop_harvest[kind] * 0.85, 0.85);
				}
			}
			// The crop surface scan up close (faded out by camera distance; its albedo over its
			// mean keeps the parcel's mean colour): between the rows, and by its share on them.
			float near_k = 0.0;
			CropScan scan;
			scan.albedo_k = vec3(1.0);
			scan.tilt = vec2(0.0);
			scan.rough_ao = vec2(grain.x, 1.0);
			if (material_on) {
				near_k = 1.0 - smoothstep(crop_surface_fade_m.x, crop_surface_fade_m.y, view_m);
				if (surf.x >= 0.0 && near_k > 0.0) {
					int scan_layer = int(surf.x + 0.5);
					vec2 n_dir = vec2(-row_dir.y, row_dir.x);
					vec2 dx_m = vec2(dot(dpx.xz, row_dir), dot(dpx.xz, n_dir)) * metres_per_unit;
					vec2 dy_m = vec2(dot(dpy.xz, row_dir), dot(dpy.xz, n_dir)) * metres_per_unit;
					scan = cm_scan(scan_layer, scan_layer - 2 * LAYER_COUNT, surf.y, vec2(along, across), dx_m, dy_m, xz_m);
					vec3 soil_k = mix(vec3(1.0), scan.albedo_k, near_k * surf.z);
					furrow_colour *= soil_k;
					plant_colour *= mix(vec3(1.0), soil_k, surf.w);
				} else {
					near_k = 0.0;
				}
				// The plough's scan carries its furrows: the procedural rows give way to it.
				plant = mix(plant, row.y, near_k * crop_scan_rows[kind]);
			}
			vec3 crop = mix(furrow_colour, plant_colour, plant);
			if (material_on) {
				crop *= cm_sheen(plant, row.y, relief.w);
			}
			if (crop_true) {
				// The parcel's hashed tone and saturation shift (TASK-250b) with the crop
				// saturation, the stripes and tramlines along the rows (not in the headland), the
				// satellite layer's hue at the parcel's own scale, the 5-50 m soil / moisture
				// patches, the headland, the grass margin and the entrance gaps.
				vec2 shift = is_balk ? vec2(0.0) : pv_parcel_shift(parcel_id);
				crop = pv_apply_shift(crop, shift, crop_saturation);
				vec2 stripe = crop_stripe[kind];
				float stripe_w = across_px / max(stripe.x, 1e-3);
				if (!fs_on && stripe.x > 0.0 && !is_balk && stripe_w < 0.5 && headland_k < 1.0) {
					// Coarse stripes along the rows (tramlines, swaths), faded where under ~2 px.
					float wave = abs(fract(across / stripe.x) - 0.5) * 2.0;
					float band = smoothstep(0.55 - stripe_w, 0.55 + stripe_w, wave);
					float keep = (1.0 - smoothstep(0.25, 0.5, stripe_w)) * (1.0 - headland_k);
					crop *= 1.0 + stripe.y * (2.0 * band - 1.0) * keep;
				}
				float tram = crop_tram[kind];
				if (tram > 0.0 && !is_balk) {
					// Tramlines (CropPlantRules.in_track's strips; CropLook.tram_factor).
					float tram_k = pv_tram_factor(across, tram, row.x, crop_tram_geometry, crop_tram_dark, across_px);
					crop *= mix(tram_k, 1.0, headland_k);
				}
				if (satellite_on && !is_balk) {
					vec2 suv = (xz - satellite_rect.xy) * satellite_rect.zw;
					vec3 layer = textureLod(satellite_map, clamp(suv, vec2(0.0), vec2(1.0)), crop_tint_lod).rgb;
					crop = mix(crop, satellite_hue(crop, layer), crop_tint * satellite.a);
				}
				vec3 patch_k = fs_on && !is_balk
						? fs_factor(xz_m, rows_direction(field_code), kind, parcel_id, foot_m)
						: vec3(pv_patch_factor(xz_m, parcel_id, foot_m));
				crop *= patch_k;
				if (crop_canopy_on && !is_balk) {
					float canopy_k = 1.0 - smoothstep(crop_canopy_ramp.x, crop_canopy_ramp.y, view_m);
					crop *= mix(vec3(1.0), crop_canopy[kind], canopy_k);
				}
				if (detail_k > 0.0) {
					// Clods, straw density, canopy unevenness (TASK-250c).
					crop *= cm_clod_factor(xz_m, grain.z, grain.y * detail_k, foot_m);
				}
				// CropLook.headland_factor: kept while a pixel covers under half the strip.
				float headland_keep = pv_headland_keep(foot_m, headland_m);
				if (real_parcel) {
					crop *= mix(1.0, headland_tone, headland_k * headland_keep);
				} else if (!is_balk) {
					float next_to_balk = max(
							max(parcel_balk(puv + vec2(headland_uv.x, 0.0)), parcel_balk(puv - vec2(headland_uv.x, 0.0))),
							max(parcel_balk(puv + vec2(0.0, headland_uv.y)), parcel_balk(puv - vec2(0.0, headland_uv.y))));
					crop *= mix(1.0, headland_tone, next_to_balk * headland_keep);
				}
				crop = mix(crop, margin_colour * patch_k, margin_k);
				crop = mix(crop, entrance_colour * patch_k, entrance_k);
			} else {
				// Per-parcel brightness / hue variation and a soft patchiness inside the parcel.
				float hue = (fract(pid * 7.31 + 0.17) * 2.0 - 1.0) * parcel_hue;
				crop *= (1.0 + (pid * 2.0 - 1.0) * parcel_brightness) * vec3(1.0 + hue, 1.0, 1.0 - hue);
				crop *= 1.0 + 0.12 * (value_noise(xz * 9.0) - 0.5);
			}
			// Not on steep, rocky or muddy ground.
			float cover = 1.0 - smoothstep(parcel_slope.x, parcel_slope.y, 1.0 - wn.y);
			cover *= 1.0 - smoothstep(0.2, 0.6, w[3]);
			cover *= 1.0 - smoothstep(0.1, 0.4, w[ROCK]);
			float meadow_keep = 0.0;
			// Meadow / fallow keep the grass ground look under the `true` look.
			if (crop_true && crop_ground[kind] > 0.5) {
				if (crop_material_on && !is_balk) {
					// The meadow (TASK-250c): olive / ochre tufts with darker hollows and flower
					// specks over the grass ground layers; their means beyond the near band.
					float meadow_k = cm_detail_keep(view_m);
					vec3 tuft = cm_tuft_mean();
					vec2 flower = cm_flower_mean(grain.w);
					if (meadow_k > 0.0) {
						tuft = mix(tuft, cm_tuft(xz_m, grain.z, grain.y, foot_m), meadow_k);
						flower = mix(flower, cm_flower(xz_m, grain.w, foot_m), meadow_k);
					}
					vec3 flower_colour = mix(crop_flower[kind], crop_flower_2[kind], flower.y);
					albedo = mix(albedo, mix(albedo * tuft, flower_colour, flower.x), cover);
					rough_ao.x = mix(rough_ao.x, grain.x, cover);
				}
				if (fs_on && !is_balk) {
					// the battle look: a mown share of the meadows, the parcel's shift and the
					// structure, and far away its own colour instead of the satellite layer's.
					vec3 own = mix(albedo, crop_plant[kind], fs_ground.x);
					if (fract(pid * 13.7 + 0.31) < harvest_share) {
						own *= crop_harvest[kind] / max(crop_plant[kind], vec3(1e-3));
					}
					own = pv_apply_shift(own, pv_parcel_shift(parcel_id), 1.0);
					own *= fs_factor(xz_m, rows_direction(field_code), kind, parcel_id, foot_m);
					albedo = mix(albedo, own, cover);
					meadow_keep = cover * fs_ground.x;
				}
				cover = 0.0;
			}
			albedo = mix(albedo, crop, cover);
			if (material_on && cover > 0.0) {
				// Relief (TASK-250c): the row ridges' slope and, up close, the scan's normal
				// replace the ground layers' normal on the parcel; the parcel's roughness / AO.
				vec2 n_dir = vec2(-row_dir.y, row_dir.x);
				float row_k = 1.0 - smoothstep(row_distance_m.x, row_distance_m.y, view_m);
				float slope = 0.0;
				if (row_k > 0.0 && ft < row_fade.y) {
					slope = cm_row_slope(row_across, row.x, relief.y, relief.z, ft, row_fade) * row_k;
				}
				vec2 scan_lean = (scan.tilt.x * row_dir + scan.tilt.y * n_dir) * relief.x;
				// World (x, z) leans -> the planar tangent frame (x, -z).
				vec2 proc_t = -slope * vec2(n_dir.x, -n_dir.y);
				vec2 scan_t = vec2(scan_lean.x, -scan_lean.y);
				n.xy = mix(n.xy, scan_t, cover * near_k) + proc_t * cover;
				n = normalize(vec3(n.xy, max(n.z, 1e-3)));
				vec2 crop_ra = mix(vec2(grain.x, 1.0), scan.rough_ao, near_k);
				rough_ao = mix(rough_ao, crop_ra, cover);
			}
			crop_cover = max(cover, meadow_keep);
			if (real_parcel && parcel_real) {
				parcel_keep = crop_cover;
			}
		}
	}

	// Macro brightness (low frequency; a factor, so it commutes with the detail stage).
	float macro = value_noise(xz * macro_frequency) * 0.65 + value_noise(xz * macro_frequency * 2.7 + 17.0) * 0.35;
	albedo *= 1.0 + macro_brightness * (2.0 * macro - 1.0);

	GroundSurface ground;
	ground.albedo = albedo;
	ground.n = n;
	ground.rough_ao = rough_ao;
	ground.crop_cover = max(crop_cover, paved);
	ground.parcel_keep = parcel_keep;
	ground.detail = mix(detail_share, fs_on ? fs_ground.y : 1.0, crop_cover);
	return ground;
}

// Ground detail close to the camera (explicit gradients: callable from a non-uniform branch):
// brightens / darkens and dries `albedo` and tilts the tangent normal `n`, by `share`.
void ground_detail(vec2 xz, vec3 dpx, vec3 dpy, float view_distance, float share, inout vec3 albedo, inout vec3 n) {
	if (!detail_on) {
		return;
	}
	float detail = share * (1.0 - smoothstep(detail_fade.x, detail_fade.y, view_distance));
	if (detail <= 0.0) {
		return;
	}
	mat2 far_rot = ground_far_rot();
	float inv = 1.0 / detail_repeat;
	float inv2 = inv / detail_second;
	vec4 d1 = textureGrad(detail_map, xz * inv, dpx.xz * inv, dpy.xz * inv);
	vec4 d2 = textureGrad(detail_map, far_rot * xz * inv2, far_rot * dpx.xz * inv2, far_rot * dpy.xz * inv2);
	float h = (d1.a + d2.a) * 0.5;
	albedo *= 1.0 + detail_albedo * detail * (2.0 * h - 1.0);
	albedo *= mix(vec3(1.0), detail_dry, smoothstep(0.45, 0.85, d2.a) * detail);
	vec2 tilt = (d1.rg * 2.0 - 1.0) + far_rot * (d2.rg * 2.0 - 1.0);
	n = normalize(vec3(n.xy + tilt * detail_normal * detail, n.z));
}

// The satellite colour (a luminance-preserving tint near the camera, the layer itself far away;
// a real parcel keeps its own colour) and the far grass tone on grass ground (`grassy`: the grass
// and dry-grass weights; the crop cover is taken off here). `foot_m`: the pixel footprint in
// metres (length(fwidth(xz)) x metres_per_unit, from the caller).
vec3 ground_tone(
		vec3 albedo, vec2 xz, float view_distance, vec4 satellite, float grassy, float crop_cover,
		float parcel_keep, float foot_m) {
	if (satellite_on) {
		vec3 ground_colour = satellite_ground(albedo, satellite, view_distance);
		if (parcel_keep > 0.0) {
			// A real parcel keeps its own colour and edges; the 10 m layer would blur them.
			vec3 own = mix(albedo, satellite_hue(albedo, satellite.rgb), parcel_satellite_hue * satellite.a);
			albedo = mix(ground_colour, own, parcel_keep);
		} else {
			albedo = ground_colour;
		}
	}
	if (grass_tone_on) {
		float ramp = smoothstep(grass_tone_ramp.x, grass_tone_ramp.y, view_distance);
		float grass = clamp(grassy, 0.0, 1.0) * (1.0 - crop_cover);
		vec2 cells_u = grass_tone_cells / metres_per_unit;
		float coarse = value_noise(xz / cells_u.y);
		float fine = value_noise(xz / cells_u.x);
		float fine_k = 1.0 - smoothstep(0.25, 0.5, foot_m / grass_tone_cells.x);
		float coarse_k = 1.0 - smoothstep(0.25, 0.5, foot_m / grass_tone_cells.y);
		float mottle = (2.0 * coarse - 1.0) * coarse_k * 0.6 + (2.0 * fine - 1.0) * fine_k * 0.4;
		vec3 toned = albedo * (1.0 + grass_tone_contrast * mottle);
		toned = mix(toned, toned * grass_tone_colour, grass_tone_mix);
		albedo = mix(albedo, toned, ramp * grass);
	}
	return albedo;
}
