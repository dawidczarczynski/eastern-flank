// The buildings of the chunked world (TASK-195a, BuildingField): masses in their style colours
// with the wall / roof material of TASK-196a on top near the camera. A tile of one LOD is one mesh
// whose vertices carry their building's data: COLOR.rgb the wall / roof target (average) colour,
// COLOR.a the texture array layer of its material (BuildingStyle.NO_LAYER = 255: flat, details and
// the plates), UV metres on the surface (walls: along x height; roofs: in the roof plane),
// CUSTOM0.xyz the building's anchor (its centroid at its base, tile-local, kept inside its LOD0
// tile) and CUSTOM0.w its hand-over phase, UV2.x 1 for a small footprint
// (BuildingLod.SMALL_AREA_M2), UV2.y the height of its top (world units, for the far shadow), at
// LOD0 and LOD1 CUSTOM1 the facade data of TASK-196b (building_facade.gdshaderinc: windows, doors,
// plinth, at LOD0 also curtains, shutters and weathering; the silhouette's wall colour holds their
// average tone, TASK-316). The including shader defines BUILDING_LOD (0, 1, 2) and, for LOD0 /
// LOD1, BUILDING_CASTS; a building another LOD draws collapses to a point here.

float building_facade_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float building_value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = building_facade_hash(i);
	float b = building_facade_hash(i + vec2(1.0, 0.0));
	float c = building_facade_hash(i + vec2(0.0, 1.0));
	float d = building_facade_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/far_shadow.gdshaderinc"
#include "res://assets/shaders/building_lod.gdshaderinc"
#include "res://assets/shaders/chunk_fade.gdshaderinc"
#if BUILDING_LOD < 2 && !defined(SCENE_LOOK)
#include "res://assets/shaders/building_facade.gdshaderinc"
#endif
#ifdef BUILDING_CASTS
#define SHADOW_CASTER_LAYER shadow_caster_buildings
#include "res://assets/shaders/shadow_caster.gdshaderinc"
#endif

// The tile mask (BuildingField): one RGBA8 texel per LOD0 tile, R the BuildingLod.MASK_* bits, G /
// B / A what is left of the fade-in of its LOD0 / LOD1 / silhouette tile (TASK-275n, ChunkFade:
// 0 done, 1 just built).
uniform sampler2D building_mask : filter_nearest, repeat_disable;
// x, z of the mask's first tile corner, tiles per world unit.
uniform vec3 building_mask_rect = vec3(0.0, 0.0, 1.0);
uniform float building_roughness = 0.9;

// The material layers (BuildingTextures): RGB albedo + roughness in A, RG of the normal map; the
// real size of one repeat of each layer (BuildingStyleData.layer_repeat_m, padded to 16).
uniform sampler2DArray building_albedo_rough : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray building_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float building_layer_metres[16];
// The pattern cells of each layer (BuildingStyleData.layer_lattice: x across, y down, 0 = any
// shift; z the shift of a cell row per row down, share of a cell).
uniform vec3 building_layer_lattice[16];
// World units per metre (BuildingSet.units_per_m).
uniform float building_units_per_m = 0.0069;
// The material detail fades between these two camera distances (metres; BuildingStyle.FADE_START_M
// / FADE_END_M, a test compares): full detail below the first, the average colour beyond the
// second.
const vec2 BUILDING_DETAIL_FADE_M = vec2(100.0, 200.0);
// The relief (normal map, roughness texture) fades out nearer, between these two distances: once
// the relief is smaller than a pixel it only darkens the wall on average (playtest 1: the detail
// moved out to 200 m must not make the walls darker).
const vec2 BUILDING_RELIEF_FADE_M = vec2(30.0, 90.0);
// The facade's own fades (TASK-316; BuildingStyle.FACADE_*, a test compares): what tells one window
// from the next (curtains, shutters, sills) eases into its mean before the nearest LOD0 -> LOD1
// hand-over; the window grid itself stays to the first of the second pair and is the even tone of
// the window band beyond the second.
const vec2 BUILDING_FACADE_SMALL_FADE_M = vec2(200.0, 340.0);
const vec2 BUILDING_FACADE_FADE_M = vec2(600.0, 1000.0);
// Share of the texture contrast gone at the end of the fade.
const float BUILDING_FAR_CONTRAST_CUT = 0.4;
// Mip bias at the end of the fade (the texture blurs to its average before it is blended out).
const float BUILDING_FADE_MIP_BIAS = 4.0;
const float BUILDING_NO_LAYER = 15.5;
// The ridge band of a pitched roof (metres below its top) and how much it darkens.
const float BUILDING_RIDGE_M = 0.18;
const float BUILDING_NORMAL_STRENGTH = 0.85;
// Lift of a pitched roof on the sun side.
const float BUILDING_SUN_SIDE_LIFT = 0.1;
// Anti-tiling (TASK-196b playtest 1, after Inigo Quilez's "texture repetition", technique 3): a
// value noise over the surface (BUILDING_TILE_NOISE cycles per repeat) picks one of
// BUILDING_TILE_LEVELS levels; each level shifts the texture by a hashed whole number of the
// layer's pattern cells (bricks, courses, boards, ribs: joints stay continuous), neighbouring
// levels cross-fade over the middle BUILDING_TILE_BLEND of a level.
const float BUILDING_TILE_NOISE = 0.3;
const float BUILDING_TILE_LEVELS = 6.0;
const float BUILDING_TILE_BLEND = 0.4;

varying vec3 v_world;
varying flat float v_top;
varying flat float v_layer;
varying vec2 v_uv;
varying flat float v_seed;
#if BUILDING_LOD < 2
varying flat vec4 v_facade;
#endif
#ifdef SCENE_LOOK
// The camera's distance to the building's anchor (world units).
varying flat float v_camera;
#endif

// The texture shift of anti-tiling level `level` of a layer with the pattern cells `lattice`
// (repeats; whole cells on a patterned axis, any shift on the others).
vec2 building_tile_shift(float level, vec3 lattice) {
	vec2 h = vec2(building_facade_hash(vec2(level, 3.7)), building_facade_hash(vec2(level, 11.3)));
	vec2 cells = max(lattice.xy, vec2(1.0));
	vec2 whole = floor(h * cells);
	vec2 shift = vec2((whole.x + lattice.z * whole.y) / cells.x, whole.y / cells.y);
	return mix(h, shift, step(vec2(0.5), lattice.xy));
}

vec4 building_mask_at(vec2 p) {
	ivec2 size = textureSize(building_mask, 0);
	ivec2 t = ivec2(floor((p - building_mask_rect.xy) * building_mask_rect.z));
	if (t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y) {
		return vec4(0.0);
	}
	return texelFetch(building_mask, t, 0);
}

void vertex() {
	vec3 anchor = (MODEL_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz;
	// The viewport's camera also in the shadow passes (CAMERA_POSITION_WORLD is the light there).
	float d = distance(anchor, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	vec4 texel = building_mask_at(anchor.xz);
	int mask = int(texel.r * 255.0 + 0.5);
	bool small = UV2.x > 0.5;
	int lod = building_lod_drawn(d, CUSTOM0.w, mask, small);
	bool skip = lod != BUILDING_LOD;
	// The fade-in of a tile built after the first frame (TASK-275n, chunk_fade.gdshaderinc): a
	// building no coarser LOD drew before (the next coarser LOD without this tile's bit; the
	// silhouette only where its tile is built) rises from its base; one a coarser LOD drew hands
	// over at once, as at a LOD change.
	float left = lod == 0 ? texel.g : (lod == 1 ? texel.b : texel.a);
	if (!skip && left > 0.0) {
		int before = lod == 2 ? 3 : building_lod_drawn(d, CUSTOM0.w, mask & (lod == 0 ? ~1 : ~2), small);
		bool drawn_before = before == 1 || (before == 2 && (mask & 4) != 0);
		if (!drawn_before) {
			VERTEX.y = CUSTOM0.y + (VERTEX.y - CUSTOM0.y) * chunk_fade_ease(1.0 - left);
		}
	}
#ifdef BUILDING_CASTS
	if (!skip) {
		skip = shadow_caster_skipped(
				anchor, CUSTOM0.w, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
	}
#endif
	if (skip) {
		VERTEX = vec3(0.0);
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_top = UV2.y;
	v_layer = COLOR.a * 255.0;
	v_uv = UV;
	v_seed = CUSTOM0.w;
#if BUILDING_LOD < 2
	v_facade = CUSTOM1;
#endif
#ifdef SCENE_LOOK
	v_camera = d;
#endif
}

#ifdef SCENE_LOOK
// The battle look draws its own walls and roofs (TASK-317d).
#include "res://assets/shaders/building_scene.gdshaderinc"
#else
void fragment() {
	vec3 albedo = COLOR.rgb;
	float roughness = building_roughness;
#if BUILDING_LOD < 2
	// The surface derivatives in metres (outside the branches: derivatives need uniform flow); the
	// anti-tiling shifts would break the implicit ones at a level change.
	vec2 uv_dx = dFdx(v_uv);
	vec2 uv_dy = dFdy(v_uv);
	// The pixel's footprint in wall metres.
	vec2 uv_fw = max(abs(uv_dx) + abs(uv_dy), vec2(1e-4));
#endif
#if BUILDING_LOD < 2
	float layer = floor(v_layer + 0.5);
	float dist_m = length(VERTEX) / building_units_per_m;
	float fade = 1.0 - smoothstep(BUILDING_DETAIL_FADE_M.x, BUILDING_DETAIL_FADE_M.y, dist_m);
	bool textured = layer < BUILDING_NO_LAYER && fade > 0.0;
	float relief = 0.0;
	float repeat_m = 1.0;
	float to_next = 0.0;
	vec2 uv_a = vec2(0.0);
	vec2 uv_b = vec2(0.0);
	vec2 gx = vec2(0.0);
	vec2 gy = vec2(0.0);
	if (textured) {
		int li = int(layer);
		repeat_m = building_layer_metres[li];
		vec2 uv = v_uv / repeat_m;
		// The fade's mip bias through the gradients (textureGrad: one mip for both shifts).
		float grad_scale = exp2((1.0 - fade) * BUILDING_FADE_MIP_BIAS) / repeat_m;
		gx = uv_dx * grad_scale;
		gy = uv_dy * grad_scale;
		float level = building_value_noise(uv * BUILDING_TILE_NOISE + v_seed * vec2(57.0, 23.0))
				* BUILDING_TILE_LEVELS;
		float level_i = floor(level);
		to_next = smoothstep(0.5 - 0.5 * BUILDING_TILE_BLEND, 0.5 + 0.5 * BUILDING_TILE_BLEND,
				fract(level));
		vec3 lattice = building_layer_lattice[li];
		uv_a = uv + building_tile_shift(level_i, lattice);
		uv_b = uv + building_tile_shift(level_i + 1.0, lattice);
		vec4 sampled = textureGrad(building_albedo_rough, vec3(uv_a, layer), gx, gy);
		if (to_next > 0.0) {
			sampled = mix(sampled, textureGrad(building_albedo_rough, vec3(uv_b, layer), gx, gy),
					to_next);
		}
		// The detail is the texture over its own average: the vertex colour stays the colour.
		vec3 average = textureLod(building_albedo_rough, vec3(0.5, 0.5, layer), 10.0).rgb;
		vec3 detail = clamp(sampled.rgb / max(average, vec3(0.04)), 0.0, 3.0);
		// Past the relief the texture contrast eases off (no blotchy walls in the distance).
		float contrast = 1.0 - BUILDING_FAR_CONTRAST_CUT
				* smoothstep(BUILDING_RELIEF_FADE_M.x, BUILDING_DETAIL_FADE_M.y, dist_m);
		albedo *= mix(vec3(1.0), detail, fade * contrast);
		relief = fade * (1.0 - smoothstep(BUILDING_RELIEF_FADE_M.x, BUILDING_RELIEF_FADE_M.y, dist_m));
		roughness = mix(building_roughness, sampled.a, relief);
		vec3 world_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		if (world_normal.y > 0.2) {
			// Roofs: a darker ridge band under the top of a pitched roof, a lighter sun side.
			float pitched = 1.0 - step(0.985, world_normal.y);
			float ridge = pitched * (1.0 - smoothstep(0.5 * BUILDING_RIDGE_M, BUILDING_RIDGE_M,
					(v_top - v_world.y) / building_units_per_m));
			float sun_side = pitched * max(dot(world_normal, far_shadow_sun_dir), 0.0);
			albedo *= mix(1.0, 1.0 + BUILDING_SUN_SIDE_LIFT * sun_side, fade);
			albedo *= 1.0 - 0.25 * ridge * fade;
		}
	}
	float facade_flat = 0.0;
	if (layer < BUILDING_NO_LAYER) {
		float small = 1.0 - smoothstep(
				BUILDING_FACADE_SMALL_FADE_M.x, BUILDING_FACADE_SMALL_FADE_M.y, dist_m);
		float pattern = 1.0 - smoothstep(BUILDING_FACADE_FADE_M.x, BUILDING_FACADE_FADE_M.y, dist_m);
		building_facade(v_facade, v_uv, uv_fw, layer, v_seed, fade, small, pattern, albedo, roughness,
				facade_flat);
	}
#if BUILDING_LOD == 0
	// The relief (none beyond its fade: the normal stays the face's).
	if (relief > 0.0) {
		vec2 packed_normal = textureGrad(building_normal, vec3(uv_a, layer), gx, gy).rg;
		if (to_next > 0.0) {
			packed_normal = mix(packed_normal,
					textureGrad(building_normal, vec3(uv_b, layer), gx, gy).rg, to_next);
		}
		packed_normal = packed_normal * 2.0 - 1.0;
		vec3 map = vec3(packed_normal, sqrt(max(1.0 - dot(packed_normal, packed_normal), 0.0)));
		map = normalize(mix(vec3(0.0, 0.0, 1.0), map,
				relief * BUILDING_NORMAL_STRENGTH * (1.0 - facade_flat)));
		// Tangent frame from the screen derivatives (the meshes carry no tangents).
		vec3 dp1 = dFdx(VERTEX);
		vec3 dp2 = dFdy(VERTEX);
		vec2 duv1 = uv_dx / repeat_m;
		vec2 duv2 = uv_dy / repeat_m;
		vec3 dp2perp = cross(dp2, NORMAL);
		vec3 dp1perp = cross(NORMAL, dp1);
		vec3 tangent = dp2perp * duv1.x + dp1perp * duv2.x;
		vec3 bitangent = dp2perp * duv1.y + dp1perp * duv2.y;
		float inv_max = inversesqrt(max(max(dot(tangent, tangent), dot(bitangent, bitangent)), 1e-20));
		NORMAL = normalize(mat3(tangent * inv_max, bitangent * inv_max, NORMAL) * map);
	}
#endif
#endif
	albedo *= cloud_shadow_factor(v_world.xz);
#if BUILDING_LOD == 2
	// The silhouette shares its corners between faces: flat normals from the derivatives.
	vec3 flat_normal = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = dot(flat_normal, VIEW) < 0.0 ? -flat_normal : flat_normal;
#endif
	ALBEDO = albedo;
	ROUGHNESS = roughness;
	// Baked far sun shadow beyond the real cascades (TASK-234): a building is in it when its top
	// is.
	vec3 receiver = vec3(v_world.x, max(v_world.y, v_top), v_world.z);
	float far_amount = far_shadow_amount(receiver, -VERTEX.z);
	EMISSION = far_shadow_emission(
			far_amount, albedo, NORMAL, VIEW, VIEW_MATRIX, roughness, vec3(0.0));
}
#endif
