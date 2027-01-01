// The card part both GPU grass shaders share (TASK-217b, TASK-244): grass_gpu.gdshader (clumps
// derived from their grid cell in the vertex shader) and grass_compacted.gdshader (the far band's
// clumps, appended by grass_far_cells.glsl): the uniforms of the card kinds, the clump colour and
// the fragment (`mode`: 0 grass, 1 flowers, 2 reeds, 3 water lilies). The vertex shader sets COLOR
// (a = 0: a charred clump) and the varyings height_k and ground_blend.
// The core ring's edge (TASK-249, VegetationRing): over grass_ring's band a core clump sinks into
// the ground and its albedo blends into the ground colour under it (grass_ground_colour, what the
// terrain shader shows there: the grass layers with the satellite hue and its grass tone), while
// a far band tuft grows in over the same band (grass_ring_k).

#include "res://assets/shaders/grass_rules.gdshaderinc"
#include "res://assets/shaders/vegetation_ring.gdshaderinc"
#include "res://assets/shaders/satellite_colour.gdshaderinc"
#include "res://assets/shaders/wind.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/scene_ground.gdshaderinc"

uniform sampler2D card : source_color, filter_linear_mipmap, repeat_disable;
uniform int mode = 0;
uniform float root_darkening = 0.55;
uniform vec3 stem_color : source_color = vec3(0.1, 0.16, 0.04);
// Linear ground colours of the grass and dry-grass layers (TerrainTextures average colours).
uniform vec3 ground_grass = vec3(0.12, 0.2, 0.05);
uniform vec3 ground_dry = vec3(0.3, 0.27, 0.1);
// The reed impostors: cards facing the camera, shaded as a dense belt.
uniform bool reed_impostor = false;
// Albedo factor of a reed impostor: a dense belt shades its own inner stems.
uniform float impostor_shade = 0.7;
// Mip level of the satellite layer read for the clump colour.
uniform float satellite_lod = 2.0;
// A burnt clump (damage field, TASK-238): charred colour, cut down to this share of its height.
uniform vec3 burnt_color : source_color = vec3(0.16, 0.15, 0.14);
uniform float burnt_height = 0.35;

// The core's ring (VegetationRing.uniform: from, to, noise, wavelength; metres; GpuGrassField).
uniform vec4 grass_ring = vec4(30.0, 60.0, 8.0, 40.0);
// The terrain's far grass tone (TerrainGround.set_grass_tone): its colour factor and share, and
// the view distance (metres) over which it ramps in.
uniform vec3 grass_tone_colour = vec3(0.9, 1.06, 0.86);
uniform float grass_tone_mix = 0.5;
uniform vec2 grass_tone_ramp_m = vec2(30.0, 90.0);

varying float height_k;
// The ground colour under the clump (rgb) and how far the clump has blended into it (a).
varying vec4 ground_blend;

// A clump's share of its height at `d_m` (metres) from the camera, standing at `p` (world units):
// the core sinks over its ring's band (VegetationRing.height_factor), a far band tuft grows in
// over the same band (far_factor).
float grass_ring_k(float d_m, vec2 p, bool far) {
	float k = veg_ring_height(shrub_seed, d_m, p * metres_per_unit, grass_ring);
	return far ? 1.0 - k : k;
}

// GpuGrassField.ground_colour: the ground's mean colour at `p` (world units) seen from `d_m`
// metres, as the terrain shader shows it on grass: the grass and dry-grass layers by the dry share,
// the satellite layer's near hue, and the far grass tone's mean (its mottle averages out).
vec3 grass_ground_colour(vec2 p, float dry, float d_m) {
	vec3 base = mix(ground_grass, ground_dry, GRASS_DRY_MAX * dry);
	if (satellite_on) {
		vec2 uv = (p - satellite_rect.xy) * satellite_rect.zw;
		vec2 inside = min(uv, 1.0 - uv) / satellite_edge;
		float coverage = clamp(min(inside.x, inside.y), 0.0, 1.0);
		vec3 layer = textureLod(satellite_map, clamp(uv, vec2(0.0), vec2(1.0)), satellite_lod).rgb;
		layer = mix(vec3(dot(layer, SATELLITE_LUMA)), layer, satellite_saturation) * satellite_gain;
		base = mix(base, satellite_hue(base, layer), satellite_near_tint * coverage);
	}
	float ramp = smoothstep(grass_tone_ramp_m.x, grass_tone_ramp_m.y, d_m);
	return scene_ground(mix(base, base * grass_tone_colour, grass_tone_mix * ramp), p, 1.0);
}

#ifdef SCENE_LOOK
// Reeds of the battle look (SceneWater): in leaf and dry, in stands of one colour; brown heads.
uniform vec3 scene_reed_leaf : source_color = vec3(0.37, 0.42, 0.24);
uniform vec3 scene_reed_dry : source_color = vec3(0.54, 0.49, 0.33);
#endif

// The linear colour of a clump: the ground (grass towards dry by the dry share, per-clump tint,
// the satellite hue of the near ground) pulled towards the kind's colour.
vec3 grass_colour(vec2 p, int kind, float tint, float dry, bool wet) {
	vec3 base = mix(ground_grass, ground_dry, GRASS_DRY_MAX * dry);
	if (satellite_on && !wet) {
		vec2 uv = (p - satellite_rect.xy) * satellite_rect.zw;
		vec2 inside = min(uv, 1.0 - uv) / satellite_edge;
		float coverage = clamp(min(inside.x, inside.y), 0.0, 1.0);
		vec3 layer = textureLod(satellite_map, clamp(uv, vec2(0.0), vec2(1.0)), satellite_lod).rgb;
		layer = mix(vec3(dot(layer, SATELLITE_LUMA)), layer, satellite_saturation) * satellite_gain;
		base = mix(base, satellite_hue(base, layer), satellite_near_tint * coverage);
	}
	base *= mix(0.85, 1.1, tint);
	vec3 target = kind_target[kind];
#ifdef SCENE_LOOK
	if (kind == GRASS_REED) {
		float stand = 0.5 + 0.5 * scene_noise(p * metres_per_unit / 19.0);
		return mix(scene_reed_leaf, scene_reed_dry, clamp(0.55 * dry + 0.5 * stand * stand + 0.25 * (tint - 0.5), 0.0, 1.0)) * mix(0.8, 1.15, tint);
	}
#endif
	if (kind == GRASS_REED) {
		target = mix(target, reed_dry, dry);
	}
	return scene_ground(mix(base, target, kind_mix[kind]), p, 1.0);
}

#ifdef SCENE_LOOK
// Uneven 0 .. 1 along a card, another for every card (`own`).
float grass_foot(float u, float own) {
	return 0.5 + 0.5 * scene_noise(vec2(u * 9.0, own * 700.0));
}
#endif

void fragment() {
	vec4 texel = texture(card, UV);
	if (texel.a < 0.5) {
		discard;
	}
#ifdef SCENE_LOOK
	if (reed_impostor && height_k < 0.34 * grass_foot(UV.x, COLOR.g)) {
		discard; // the stems of a far belt stand in the water one by one: no straight foot
	}
#endif
	if (mode == 3) {
		ALBEDO = texel.rgb;
	} else if (mode == 1) {
		vec3 stem = stem_color * mix(root_darkening, 1.0, height_k);
		ALBEDO = mix(stem, COLOR.rgb, texel.g) * texel.r;
	} else if (mode == 2) {
		float head = clamp((texel.r - texel.b) * 8.0, 0.0, 1.0);
		vec3 blade = texel.rgb * COLOR.rgb;
#ifdef SCENE_LOOK
		texel.rgb = mix(texel.rgb, texel.rgb * 0.5, head);
#endif
		ALBEDO = mix(blade, texel.rgb, head) * mix(root_darkening, 1.0, height_k);
#ifdef SCENE_LOOK
		if (reed_impostor) {
			// One belt, not a row of bright tops: the card's own light and dark are evened out.
			ALBEDO = COLOR.rgb * mix(0.35, 1.0, height_k) * mix(0.62, 1.0, texel.g);
		}
#endif
	} else {
		ALBEDO = texel.rgb * COLOR.rgb * mix(root_darkening, 1.0, height_k);
	}
	if (COLOR.a < 0.5) {
		ALBEDO = COLOR.rgb * mix(0.6, 1.0, texel.g);
	}
	if (reed_impostor) {
		ALBEDO *= impostor_shade;
	}
	// The ring's edge: at its end a core clump is the ground's colour.
	ALBEDO = mix(ALBEDO, ground_blend.rgb, ground_blend.a);
	ALBEDO *= cloud_shadow_factor((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz);
	ROUGHNESS = 0.9;
	// Ground-like lighting on both faces: always the up normal (view space), whatever the face.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
