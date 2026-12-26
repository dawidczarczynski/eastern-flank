// The surface of an embankment (rail_bank.gdshader, road_bank.gdshader): the colour of the ground it
// stands on (macro_ground.gdshaderinc) with the grain of the embankment grass; the foot runs out
// into the terrain over a ragged metre or two (dithered: the bank stays opaque).
// Per vertex UV = (metres up the slope from its foot, length of the slope there), COLOR = the grass
// tint used where the ground has no baked colour.

#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/scene_ground.gdshaderinc"
#include "res://assets/shaders/macro_ground.gdshaderinc"

uniform sampler2D earth_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform float earth_tile_m = 6.0;
// Mean linear colour of earth_albedo.
uniform vec3 earth_mean = vec3(0.22);
uniform float units_per_m = 0.0069;
uniform float foot_fade_m = 1.8;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = NORMAL;
}

float bank_hash(vec2 p) {
	// Wrapped: kilometres from the origin the products below would run out of float precision.
	p = mod(p, 251.0);
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float bank_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(bank_hash(i), bank_hash(i + vec2(1.0, 0.0)), f.x),
			mix(bank_hash(i + vec2(0.0, 1.0)), bank_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 xz = world_pos.xz;
	vec2 m = xz / units_per_m;
	vec3 grass = texture(earth_albedo, m / earth_tile_m).rgb;
	vec3 ground = macro_ground(
			xz, dFdx(xz), dFdy(xz), length(world_pos - CAMERA_POSITION_WORLD), COLOR.rgb * earth_mean);
	float grain = clamp(dot(grass, vec3(0.2126, 0.7152, 0.0722)) / dot(earth_mean, vec3(0.2126, 0.7152, 0.0722)), 0.4, 1.8);
	// A low bank fades over most of its slope, so it never ends as a step.
	float fade = max(min(foot_fade_m, 0.6 * UV.y), 0.05);
	float up = clamp(UV.x / fade, 0.0, 1.0);
	float ragged = (bank_noise(m * 1.3) - 0.5) * 0.7;
	if (up + ragged * (1.0 - up) < fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) * 0.9) {
		discard;
	}
	// The light turns from the flat ground's to the slope's on the way up.
	vec3 n = normalize(mix(vec3(0.0, 1.0, 0.0), world_normal, 0.25 + 0.75 * smoothstep(0.0, 2.0, up + 0.5 * UV.x / max(UV.y, 0.1))));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = scene_ground(ground, xz, 10.0) * mix(1.0, grain, 0.6) * cloud_shadow_factor(xz);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
