// The card part both GPU grass shaders share (TASK-217b, TASK-244): grass_gpu.gdshader (clumps
// derived from their grid cell in the vertex shader) and grass_compacted.gdshader (the far band's
// clumps, appended by grass_far_cells.glsl): the uniforms of the card kinds, the clump colour and
// the fragment (`mode`: 0 grass, 1 flowers, 2 reeds, 3 water lilies). The vertex shader sets COLOR
// (a = 0: a charred clump) and the varying height_k.

#include "res://assets/shaders/grass_rules.gdshaderinc"
#include "res://assets/shaders/satellite_colour.gdshaderinc"
#include "res://assets/shaders/wind.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"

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

varying float height_k;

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
	if (kind == GRASS_REED) {
		target = mix(target, reed_dry, dry);
	}
	return mix(base, target, kind_mix[kind]);
}

void fragment() {
	vec4 texel = texture(card, UV);
	if (texel.a < 0.5) {
		discard;
	}
	if (mode == 3) {
		ALBEDO = texel.rgb;
	} else if (mode == 1) {
		vec3 stem = stem_color * mix(root_darkening, 1.0, height_k);
		ALBEDO = mix(stem, COLOR.rgb, texel.g) * texel.r;
	} else if (mode == 2) {
		float head = clamp((texel.r - texel.b) * 8.0, 0.0, 1.0);
		vec3 blade = texel.rgb * COLOR.rgb;
		ALBEDO = mix(blade, texel.rgb, head) * mix(root_darkening, 1.0, height_k);
	} else {
		ALBEDO = texel.rgb * COLOR.rgb * mix(root_darkening, 1.0, height_k);
	}
	if (COLOR.a < 0.5) {
		ALBEDO = COLOR.rgb * mix(0.6, 1.0, texel.g);
	}
	if (reed_impostor) {
		ALBEDO *= impostor_shade;
	}
	ALBEDO *= cloud_shadow_factor((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz);
	ROUGHNESS = 0.9;
	// Ground-like lighting on both faces: always the up normal (view space), whatever the face.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
