// Terrain ground (TASK-055; the material itself is terrain_material.gdshaderinc, shared with the
// far macro bake of TASK-235). UV2 carries the per-vertex value / saturation factors (darkened
// off-map margin, muted backdrop).
//
// Far macro texture (TASK-235, ADR 0036 decision 5, TerrainMacro): per terrain chunk the result
// of ground_surface is baked on the GPU into a slot of two texture arrays. Beyond the hand-over
// band (macro_band, metres from the camera, shifted per pixel by a world-space noise phase so no
// line shows) a pixel reads its chunk's slot instead of running ground_surface; inside it the full
// material runs as before. A chunk without a slot yet (macro_slots 0) always runs the full
// material. Detail, satellite tone, grass tone, water, clouds and the far shadow run per pixel in
// both cases.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
stencil_mode write, compare_always, 0; // overlay_depth.gdshaderinc
#include "res://assets/shaders/forest_hash.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/scene_ground.gdshaderinc"
#include "res://assets/shaders/worn_paths.gdshaderinc"
#include "res://assets/shaders/satellite_colour.gdshaderinc"
#include "res://assets/shaders/far_shadow.gdshaderinc"
#include "res://assets/shaders/terrain_material.gdshaderinc"
#include "res://assets/shaders/damage_field.gdshaderinc"
#include "res://assets/shaders/building_flatten.gdshaderinc"
#include "res://assets/shaders/chunk_fade.gdshaderinc"
#ifdef SCENE_WET
#include "res://assets/shaders/scene_wet.gdshaderinc"
#endif

// Fade-in of a fine / near chunk built after the first frame (TASK-275n, ChunkFade,
// chunk_fade.gdshaderinc): below 1 its vertices morph from the coarser surface it replaces – UV.x
// that surface's height, UV.y its packed normal (TerrainChunks.morph_uv; negative: keep the
// normal) – to their own; 1 (the default) draws the mesh as it is.
instance uniform float chunk_fade = 1.0;

// Damage field (TASK-238, damage_field.gdshaderinc): scorch darkens the ground to char, a crater
// shows fresh earth and tilts the normal by the slope of its bowl; it is read after the far macro
// texture, so baked far chunks show it too. The near terrain (TerrainNear sets damage_sink = 1 on
// its chunks; 4.5 m vertices) also lowers its vertices by the crater depth – what
// NearHeightCache's readers subtract as well; the coarse lattice (36 m) only shades the bowl.
instance uniform float damage_sink = 0.0;
uniform vec3 damage_char_dark : source_color = vec3(0.08, 0.072, 0.065);
uniform vec3 damage_char_light : source_color = vec3(0.19, 0.17, 0.15);
uniform vec3 damage_earth : source_color = vec3(0.36, 0.27, 0.19);
uniform float damage_earth_share = 0.75;
// The bowl's slope shades x this (the coarse lattice is not lowered, only shaded).
uniform float damage_tilt_gain = 2.0;
uniform float damage_scorch_share = 0.96;

// Lake and river beds darken with depth below the water level.
uniform float water_level = 0.0;
uniform float bed_darkening = 0.6;
uniform float bed_depth = 0.6;

// Water distance field (WaterField): two R8 planes, `water_river` = signed distance to the nearest
// river edge, `water_lake` = signed distance to the nearest lake shore (negative inside the
// outline), both in +-water_field_range metres around 0.5, over `water_field_rect` (x, z, w, h in
// world units), and `water_levels` (RF, nearest) = the surface of the nearest river in metres. The
// ground draws a river a coarse mesh would bury itself where the field says it is, but only where
// the drawn ground lies at the river's level (within water_tol: base metres + per metre of pixel
// footprint; the mesh is carved into a trough there, WaterTerrain.drawn_height_at): water never
// climbs a bank. A lake is drawn inside its smooth outline wherever the coarse mesh stands above
// the level, so the shore is the outline and not the mesh's facets. A dark wet band runs along
// every shore.
uniform bool water_field_on = false;
uniform sampler2D water_river : filter_linear, repeat_disable, hint_default_white;
uniform sampler2D water_lake : filter_linear, repeat_disable, hint_default_white;
uniform sampler2D water_levels : filter_nearest, repeat_disable;
// x, z, width, depth of the field (world units).
uniform vec4 water_field_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float water_field_range = 8.0;
// Largest pixel footprint (metres) the water paint is widened for. The field only knows distances
// up to water_field_range: a wider pixel, as on all ground seen flat from ~2 km on, takes every
// spot for water and turns the far land blue. The battle look caps it
// (TerrainGround.set_water_footprint_cap); the default leaves the shipped picture as it is.
uniform float water_footprint_cap_m = 1e9;
uniform float water_units_per_m = 0.0069;
// World y = metres * x + y.
uniform vec2 water_vertical = vec2(0.0104, 0.0);
uniform vec2 water_tol = vec2(0.3, 3.0);
uniform vec3 water_deep_color : source_color = vec3(0.13, 0.34, 0.47);
uniform vec3 water_shallow_color : source_color = vec3(0.28, 0.52, 0.58);
uniform vec3 water_lake_color : source_color = vec3(0.1, 0.25, 0.3);
// Mouths of the reaches at the lakes (WaterField.mouth_image, TASK-229), over water_mouth_rect
// (x, z, w, h in world units): R = the lake's share of the water colour x G, G = the weight of the
// mouths there, B = marsh strength (the land pulled towards water_marsh_color, mottled).
uniform sampler2D water_mouths : filter_linear, repeat_disable, hint_default_black;
uniform vec4 water_mouth_rect = vec4(0.0, 0.0, 1.0, 1.0);
// The sky the water surfaces mirror (water_surface.gdshader sky_color, sky_strength, fresnel_max,
// reach_sky_share): where the coarse mesh stands above a lake inside its outline the lake mesh is
// hidden and this paint stands in for it, so it mirrors the same sky (no darker patch).
uniform vec3 water_sky_color : source_color = vec3(0.62, 0.76, 0.88);
uniform float water_sky_strength = 0.4;
uniform float water_fresnel_max = 0.3;
uniform float water_reach_sky_share = 0.2;
uniform vec3 water_marsh_color : source_color = vec3(0.25, 0.26, 0.1);
uniform float water_marsh_strength = 0.75;
uniform float water_wet_band_m = 0.7;
uniform float water_wet_darkening = 0.5;
// Lake bed (TASK-242, GraphicsQuality "terrain_bed_inset_m", TerrainGround.set_cheap_ground): a
// pixel more than this many metres inside a lake's outline (beyond the shoreline blend, where the
// water paint covers 94 % of the ground and its normal) runs no ground layer blend: it reads the
// chunk's macro texture, or without one the mean colour / AO of its strongest layer (two reads),
// and skips the detail stage. < 0: off (LOW, board scale), the full material everywhere.
uniform float bed_inset_m = -1.0;

// Far macro texture (TASK-235, TerrainMacro.bind): albedo (sRGB-coded rgb) + crop cover code (a),
// and tangent normal x, y (rg) + roughness / AO (ba), one array layer per slot, mipmapped.
uniform bool macro_on = false;
uniform sampler2DArray macro_albedo : filter_linear_mipmap_anisotropic, repeat_disable, hint_default_black;
uniform sampler2DArray macro_normal : filter_linear_mipmap, repeat_disable, hint_default_black;
// Per terrain chunk its slot + 1 (R8, 0 = not baked).
uniform sampler2D macro_slots : filter_nearest, repeat_disable, hint_default_black;
// x, z of chunk (0, 0)'s corner and 1 / the chunk size (world units).
uniform vec4 macro_frame = vec4(0.0, 0.0, 1.0, 0.0);
// Border texels, inner texels (the chunk) and 1 / texels of a slot side.
uniform vec4 macro_layout = vec4(0.0, 1.0, 1.0, 0.0);
// The far texel tier (TASK-242, TerrainMacroSlots tiers): slots from macro_far_first on live in
// these arrays (layer = slot - macro_far_first), coarser texels, their own layout.
uniform sampler2DArray macro_albedo_far : filter_linear_mipmap_anisotropic, repeat_disable, hint_default_black;
uniform sampler2DArray macro_normal_far : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform vec4 macro_layout_far = vec4(0.0, 1.0, 1.0, 0.0);
uniform int macro_far_first = 254;
// Hand-over band from x to y metres from the camera, the phase share z of the band and the phase
// noise frequency w (per world unit) – TerrainMacro.share is the twin.
uniform vec4 macro_band = vec4(1e9, 2e9, 0.0, 1.0);
// TerrainMacro.COVER_MID: the crop cover code's middle (alpha of macro_albedo).
const float MACRO_COVER_MID = 128.0 / 255.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying vec4 weights_a;
varying vec3 weights_b;
varying vec2 vertex_tint;

#ifdef SCENE_LOOK
// The lake shores of the battle look (TASK-317e, SceneWater): the ground under a lake is its bed,
// seen through the shallows; far off, where coarse ground covers the lake's own surface, it is dark
// water.
#include "res://assets/shaders/scene_shore.gdshaderinc"
uniform vec3 scene_mud : source_color = vec3(0.17, 0.14, 0.1);
uniform vec3 scene_sand : source_color = vec3(0.42, 0.37, 0.28);
uniform vec3 scene_lake_water : source_color = vec3(0.07, 0.1, 0.1);
// Width of a river's wet band, share of the lakes'.
uniform float scene_wet_river = 0.7;
uniform vec3 scene_lake_sky : source_color = vec3(0.4, 0.45, 0.45);
// The bed is drawn this much lower (metres), so that coarse facets do not rise through the water.
uniform float scene_bed_drop_m = 1.5;
// World height of the lake whose mirror is drawn (WaterMirror), and the visual layer its camera
// does not see: for it the ground below the water is a flat lid, seen from beneath and culled.
global uniform float scene_mirror_level;
const uint SCENE_WATER_LAYER = 1024u;
#endif

void vertex() {
	if (chunk_fade < 1.0) {
		float f = chunk_fade_ease(chunk_fade);
		VERTEX.y = mix(UV.x, VERTEX.y, f);
		if (UV.y >= 0.0) {
			NORMAL = normalize(mix(chunk_fade_normal(UV.y), NORMAL, f));
		}
	}
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (damage_sink > 0.5) {
		// The ground under the buildings (TASK-195a): only the near mesh is flattened.
		// damage_sink > 0.5 is the near-mesh flag (TerrainNear sets it); flattening relies on it.
		float flat_y = building_flatten(world_pos.y, world_pos.xz);
		VERTEX.y += flat_y - world_pos.y;
		world_pos.y = flat_y;
		float sink = damage_depth(damage_sample(world_pos.xz));
		VERTEX.y -= sink;
		world_pos.y -= sink;
	}
#ifdef SCENE_LOOK
	if (water_field_on) {
		float bed_d = (textureLod(water_lake, (world_pos.xz - water_field_rect.xy) / water_field_rect.zw, 0.0).r - 0.5) * 2.0 * water_field_range;
		VERTEX.y -= scene_bed_drop_m * water_vertical.x * smoothstep(0.5, 4.0, -bed_d);
	}
	if (!IN_SHADOW_PASS && (CAMERA_VISIBLE_LAYERS & SCENE_WATER_LAYER) == 0u) {
		VERTEX.y += max(scene_mirror_level - world_pos.y, 0.0);
	}
#endif
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	weights_a = COLOR;
	weights_b = CUSTOM0.xyz;
	vertex_tint = UV2;
}

// The macro texture's share of a pixel `view_m` metres from the camera with phase noise `noise`
// (0..1): 0 inside the band's start, 1 beyond its end (TerrainMacro.share).
float macro_share(float view_m, float noise) {
	float t = (view_m - macro_band.x) / max(macro_band.y - macro_band.x, 1e-3) + (noise - 0.5) * macro_band.z;
	return smoothstep(0.0, 1.0, t);
}

vec3 macro_srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

// One macro texel pair as the GroundSurface the bake rendered (TerrainMacro.decode_cover).
GroundSurface macro_surface(vec4 a, vec4 b) {
	GroundSurface m;
	m.albedo = macro_srgb_to_linear(a.rgb);
	vec2 xy = b.rg * 2.0 - 1.0;
	m.n = vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
	m.rough_ao = b.ba;
	m.parcel_keep = max(a.a - MACRO_COVER_MID, 0.0) / (1.0 - MACRO_COVER_MID);
	m.detail = fs_on ? mix(1.0, fs_ground.y, m.parcel_keep) : 1.0;
	m.crop_cover = a.a >= MACRO_COVER_MID ? m.parcel_keep : (MACRO_COVER_MID - a.a) / MACRO_COVER_MID;
	return m;
}

// The baked GroundSurface at `uv` of the near or the far tier's arrays (explicit gradients).
GroundSurface macro_read(bool far_tier, vec3 uv, vec2 dx, vec2 dy) {
	if (far_tier) {
		return macro_surface(textureGrad(macro_albedo_far, uv, dx, dy), textureGrad(macro_normal_far, uv, dx, dy));
	}
	return macro_surface(textureGrad(macro_albedo, uv, dx, dy), textureGrad(macro_normal, uv, dx, dy));
}

// The lake bed without a macro texture: the mean albedo (the last mip) and the mean roughness /
// AO of the strongest ground layer, flat (the water paint covers the rest).
GroundSurface bed_surface(vec4 wa, vec3 wb) {
	float w[7] = float[7](wa.r, wa.g, wa.b, wa.a, wb.x, wb.y, wb.z);
	int best = 0;
	for (int i = 1; i < LAYER_COUNT; i++) {
		if (w[i] > w[best]) {
			best = i;
		}
	}
	vec3 c = vec3(0.5, 0.5, float(best));
	GroundSurface g;
	g.albedo = textureLod(albedo_height, c, 16.0).rgb * layer_tint[best];
	g.n = vec3(0.0, 0.0, 1.0);
	g.rough_ao = textureLod(normal_rough_ao, c, 16.0).ba;
	g.crop_cover = 0.0;
	g.parcel_keep = 0.0;
	g.detail = 1.0;
	return g;
}

void fragment() {
	vec2 xz = world_pos.xz;
	vec3 dpx = dFdx(world_pos);
	vec3 dpy = dFdy(world_pos);
	vec3 wn = normalize(world_normal);
	float view_distance = length(world_pos - CAMERA_POSITION_WORLD);
	// Satellite colour layer (TASK-192b): sampled here, in uniform control flow.
	vec4 satellite = vec4(0.0);
	if (satellite_on) {
		satellite = satellite_sample(xz);
	}
	// The far macro texture: this pixel's chunk slot and its share (explicit gradients from the
	// position's derivatives: no seam where the slot changes at a chunk border).
	float share = 0.0;
	bool macro_baked = false;
	bool macro_far = false;
	vec3 macro_uv = vec3(0.0);
	vec2 macro_dx = vec2(0.0);
	vec2 macro_dy = vec2(0.0);
	if (macro_on) {
		vec2 cf = (xz - macro_frame.xy) * macro_frame.z;
		ivec2 ci = ivec2(floor(cf));
		ivec2 counts = textureSize(macro_slots, 0);
		if (all(greaterThanEqual(ci, ivec2(0))) && all(lessThan(ci, counts))) {
			int slot = int(texelFetch(macro_slots, ci, 0).r * 255.0 + 0.5) - 1;
			if (slot >= 0) {
				macro_baked = true;
				share = macro_share(view_distance * metres_per_unit, value_noise(xz * macro_band.w));
				// The same share for both tiers: no seam where the texel tier changes.
				macro_far = slot >= macro_far_first;
				vec4 tier_layout = macro_far ? macro_layout_far : macro_layout;
				float layer = float(macro_far ? slot - macro_far_first : slot);
				float scale = macro_frame.z * tier_layout.y * tier_layout.z;
				macro_uv = vec3((tier_layout.x + (cf - vec2(ci)) * tier_layout.y) * tier_layout.z, layer);
				macro_dx = dpx.xz * scale;
				macro_dy = dpy.xz * scale;
			}
		}
	}
	// The water field, read once here (the lake bed decides the ground's path) and below.
	vec2 fuv = (xz - water_field_rect.xy) / water_field_rect.zw;
	float d_lake = water_field_range;
	// Metres per pixel along the longer screen axis.
	float px_m = max(length(dpx.xz), length(dpy.xz)) / max(water_units_per_m, 1e-6);
	bool bed = false;
	if (water_field_on) {
#ifdef SCENE_LOOK
		d_lake = scene_shore_m(water_lake, fuv, water_units_per_m / water_field_rect.zw, water_field_range, xz / water_units_per_m, px_m);
#else
		d_lake = (texture(water_lake, fuv).r - 0.5) * 2.0 * water_field_range;
#endif
		bed = bed_inset_m >= 0.0 && d_lake < -(max(0.5 * px_m, 0.1) + bed_inset_m);
	}
	if (bed && macro_baked) {
		share = 1.0;
	}
	GroundSurface ground;
	if (bed && !macro_baked) {
		ground = bed_surface(weights_a, weights_b);
	} else if (share < 1.0) {
		ground = ground_surface(
				world_pos, wn, dpx, dpy, weights_a, weights_b, view_distance, satellite, VIEW_MATRIX,
				TANGENT, BINORMAL, NORMAL);
	}
	if (share > 0.0) {
		GroundSurface baked = macro_read(macro_far, macro_uv, macro_dx, macro_dy);
		if (town_on && detail_on && view_distance < detail_fade.y) {
			baked.detail = town_detail(xz);  // not in the bake
		}
		if (share >= 1.0) {
			ground = baked;
		} else {
			ground.albedo = mix(ground.albedo, baked.albedo, share);
			ground.n = normalize(mix(ground.n, baked.n, share));
			ground.rough_ao = mix(ground.rough_ao, baked.rough_ao, share);
			ground.crop_cover = mix(ground.crop_cover, baked.crop_cover, share);
			ground.parcel_keep = mix(ground.parcel_keep, baked.parcel_keep, share);
			ground.detail = mix(ground.detail, baked.detail, share);
		}
	}
	vec3 albedo = ground.albedo;
	vec3 n = ground.n;
	vec2 rough_ao = ground.rough_ao;
	if (!bed) {
		ground_detail(xz, dpx, dpy, view_distance, ground.detail, albedo, n);
	}
	// Satellite colour, then the far grass tone (pixel footprint = length(fwidth(xz)) in metres).
	float foot_m = length(abs(dpx.xz) + abs(dpy.xz)) * metres_per_unit;
	albedo = ground_tone(
			albedo, xz, view_distance, satellite, weights_a.r + weights_a.g, ground.crop_cover,
			ground.parcel_keep, foot_m);
	// The damage field (TASK-238): fresh earth in a crater, then char.
	vec4 damage = damage_sample(xz);
	vec3 damage_tilt = vec3(0.0);
	if (damage.r + damage.g > 0.0) {
		float mottle = value_noise(xz * damage_rect.z * 0.6);
		float fresh = smoothstep(0.0, 0.12, damage.g) * damage_earth_share;
		albedo = mix(albedo, damage_earth * (0.75 + 0.5 * mottle), fresh);
		float scorch = clamp(damage.r * (0.8 + 0.4 * mottle), 0.0, 1.0) * damage_scorch_share;
		albedo = mix(albedo, mix(damage_char_dark, damage_char_light, mottle), scorch);
		if (damage.g > 0.0) {
			float e = damage_rect.w;
			float gx = damage_sample(xz + vec2(e, 0.0)).g - damage_sample(xz - vec2(e, 0.0)).g;
			float gz = damage_sample(xz + vec2(0.0, e)).g - damage_sample(xz - vec2(0.0, e)).g;
			// The ground is the surface minus the depth: its normal leans up the bowl's slope.
			damage_tilt = vec3(gx, 0.0, gz) * damage_depth_max / (2.0 * e) * damage_tilt_gain;
		}
	}
	// The per-vertex value / saturation (off-map margin, backdrop).
	float lum = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
	albedo = mix(vec3(lum), albedo, vertex_tint.y) * vertex_tint.x;
	albedo *= mix(1.0, 1.0 - bed_darkening, smoothstep(0.0, bed_depth, water_level - world_pos.y));

	// The trodden paths of the towns, on soft ground (TASK-317c, battle look).
	if (worn_on && foot_m < 4.0 && town_is_soft(xz)) {
		float worn = worn_share(xz * metres_per_unit, foot_m);
		albedo = mix(albedo, worn_color * (0.6 + 0.8 * dot(albedo, vec3(1.0))), worn);
	}
	// the battle look's ground colours (TASK-317c); off (as it is) on LOW.
	albedo = scene_field_ground(albedo, xz, foot_m, ground.parcel_keep);

	float water_cover = 0.0;
	vec3 water_sky = vec3(0.0);
	if (water_field_on) {
		float water_px_m = min(px_m, water_footprint_cap_m);
		float d_river = (texture(water_river, fuv).r - 0.5) * 2.0 * water_field_range;
		// The river is at least 1.5 px wide.
		float half_px = 0.75 * water_px_m;
		// Only where the drawn ground lies at the river's level (a texel with no level paints).
		float ground_m = (world_pos.y - water_vertical.y) / water_vertical.x;
		float tol = water_tol.x + water_tol.y * px_m;
		float at_level = 1.0 - smoothstep(tol, tol + 0.25, ground_m - texture(water_levels, fuv).r);
		float river_cover = (1.0 - smoothstep(half_px - 0.5 * water_px_m, half_px + 0.5 * water_px_m, d_river)) * at_level;
		// A lake: inside its smooth outline, whatever the mesh does (its own surface draws over
		// it).
		float lake_half = max(0.5 * water_px_m, 0.1);
		float lake_cover = 1.0 - smoothstep(-lake_half, lake_half, d_lake);
		water_cover = max(river_cover, lake_cover);
		// Wet ground along the shore: 0 at the waterline, up to the band width (never thinner than
		// a pixel).
		float band = max(water_wet_band_m, water_px_m);
		float shore = min(max(d_river - half_px, 0.0), abs(d_lake));
		float wet = (1.0 - smoothstep(0.0, band, shore)) * (1.0 - water_cover);
		albedo *= 1.0 - water_wet_darkening * wet;
		float across = smoothstep(0.0, 1.5, -d_river);
		vec4 mouth = texture(water_mouths, (xz - water_mouth_rect.xy) / water_mouth_rect.zw);
		// Marsh round a mouth: wet, muddy, mottled ground on the land.
		float marsh_noise = value_noise(xz * (water_units_per_m > 0.0 ? 0.11 / water_units_per_m : 1.0));
		float marsh = smoothstep(0.15, 0.85, mouth.b + 0.35 * (marsh_noise - 0.5)) * (1.0 - water_cover);
		// Sedge tussocks and dark wet mud between them.
		float tussock = smoothstep(0.35, 0.65, value_noise(xz * (water_units_per_m > 0.0 ? 0.45 / water_units_per_m : 1.0)));
		vec3 marsh_colour = mix(water_marsh_color * vec3(0.5, 0.42, 0.38), water_marsh_color, tussock) * (0.85 + 0.3 * marsh_noise);
		albedo = mix(albedo, marsh_colour, marsh * water_marsh_strength);
		vec3 water_colour = mix(water_shallow_color, water_deep_color, across);
		// The lake's share of the colour: inside a mouth's funnel it rises from the tip to the
		// shore.
		float lake_share = step(river_cover, lake_cover);
		if (mouth.g > 0.002) {
			lake_share = mix(lake_share, clamp(mouth.r / mouth.g, 0.0, 1.0), clamp(mouth.g, 0.0, 1.0));
		}
		water_colour = mix(water_colour, water_lake_color, lake_share);
#ifdef SCENE_LOOK
		vec2 shore_p = xz / water_units_per_m;
		float least_wet = 0.7 * water_px_m;
		// Most ground is far from any water: no bank to work out there.
		if (min(d_lake, d_river) < max(scene_shore.w, least_wet) + 0.25) {
			float wet_m = scene_wet_m(shore_p);
			float bank = 1.0 - smoothstep(0.35, 1.0, d_lake / max(wet_m, least_wet));
			float sandy = smoothstep(0.1, 0.5, scene_noise(shore_p / 37.0 + 11.0)) * step(-1.0, d_lake);
			vec3 bank_colour = mix(scene_mud, mix(scene_mud, scene_sand, 0.75), sandy) * (0.85 + 0.3 * scene_noise(shore_p / 0.9) * (1.0 - smoothstep(0.3, 1.0, px_m)));
			albedo = mix(albedo, bank_colour * (d_lake < 0.0 ? 0.6 : 0.8), 0.85 * bank);
			// The banks of the rivers (TASK-331) are the lakes', narrower.
			float river_bank = 1.0 - smoothstep(0.35, 1.0, (d_river + 0.25 * scene_noise(shore_p / 2.9 + 17.0)) / max(scene_wet_river * wet_m, least_wet));
			albedo = mix(albedo, bank_colour * (d_river < 0.0 ? 0.6 : 0.8), 0.85 * river_bank * (1.0 - bank) * at_level);
		}
		// The water's own surface lies over its bed; only coarse ground that covers it, near or
		// far, shows itself as water.
		float as_water = smoothstep(0.8, 2.5, px_m);
		float buries = smoothstep(0.1, 0.35, ground_m - texture(water_levels, fuv).r);
		water_colour = scene_lake_water;
		water_cover = max(river_cover * max(as_water, buries), lake_cover * as_water);
#endif
		albedo = mix(albedo, water_colour, water_cover * 0.94);
		vec3 up_view = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
		float fresnel = min(pow(1.0 - clamp(dot(up_view, VIEW), 0.0, 1.0), 3.0), water_fresnel_max);
		water_sky = water_sky_color * (0.12 + fresnel) * water_sky_strength * mix(water_reach_sky_share, 1.0, lake_share) * water_cover;
#ifdef SCENE_LOOK
		float flat_view = 1.0 - clamp(dot(up_view, VIEW), 0.0, 1.0);
		water_sky = scene_lake_sky * (0.05 + 0.95 * pow(flat_view, 4.0)) * water_cover;
#endif
	}

	albedo *= cloud_shadow_factor(xz);
	ALBEDO = albedo;
	EMISSION = water_sky;
	float roughness = mix(mix(roughness_min, 1.0, rough_ao.x), 0.08, water_cover);
#ifdef SCENE_WET
	// After rain: grass holds little of it, bare soil and yards are dark and shine, with puddles.
	float wet_grey = town_on ? 1.0 - smoothstep(0.12, 0.3, (max(albedo.r, albedo.g) - albedo.b) / max(albedo.g, 0.01)) : 0.0;
	float wet_bare = max(wet_grey, smoothstep(0.02, 0.3, (albedo.r - albedo.g * 0.93) / max(albedo.g, 0.01)));
	float wet_film = scene_wet.x * mix(0.35, 1.0, wet_bare) * (1.0 - water_cover);
	// Gloss and puddles must not read the colour: the depth pass draws ROUGHNESS and NORMAL too and
	// would work out the whole colour for them (1.5 ms).
	float wet_gloss = scene_wet.x * mix(1.0, 0.35, clamp(weights_a.r + weights_a.g, 0.0, 1.0)) * (1.0 - water_cover);
	float wet_pool = 0.0;
	if (town_on && !town_is_soft(xz)) {
		wet_pool = scene_puddle(xz * metres_per_unit, foot_m) * (1.0 - water_cover);
	}
	ALBEDO *= mix(1.0, 0.55, wet_film) * mix(1.0, 0.6, wet_pool * wet_grey);
	roughness = mix(mix(roughness, 0.45, wet_gloss), 0.07, wet_pool);
	n = normalize(mix(n, vec3(0.0, 0.0, 1.0), wet_pool));
	ROUGHNESS = roughness;
	SPECULAR = mix(mix(specular, 0.2, wet_film * wet_bare), 0.5, wet_pool);
#else
	ROUGHNESS = roughness;
	SPECULAR = specular;
#endif
	AO = mix(1.0, rough_ao.y, ao_strength);
	n = normalize(mix(n, vec3(0.0, 0.0, 1.0), water_cover));
	vec3 normal = normalize(TANGENT * n.x + BINORMAL * n.y + NORMAL * n.z);
	normal = normalize(normal + (VIEW_MATRIX * vec4(damage_tilt, 0.0)).xyz);
	NORMAL = normal;
	// Baked far sun shadow beyond the real cascades (TASK-234, far_shadow.gdshaderinc).
	float far_amount = far_shadow_amount(world_pos, -VERTEX.z);
	EMISSION += far_shadow_emission(far_amount, albedo, normal, VIEW, VIEW_MATRIX, roughness, vec3(0.0));
}
