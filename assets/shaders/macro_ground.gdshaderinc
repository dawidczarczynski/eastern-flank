// The colour of the terrain at a world point for shaders of things that stand on it (TASK-219b:
// railway embankments and cuttings): the albedo TerrainMacro baked from the ground material, with
// the satellite colour and the far grass tone on top as terrain.gdshader adds them. Two texture
// reads for the ground (ten near the camera), one for the satellite layer. The uniforms carry the names they have in
// terrain.gdshader; TerrainMacro.follow and Railways copy their values.
#include "res://assets/shaders/satellite_colour.gdshaderinc"

uniform bool macro_on = false;
uniform sampler2DArray macro_albedo : filter_linear_mipmap_anisotropic, repeat_disable, hint_default_black;
uniform sampler2D macro_slots : filter_nearest, repeat_disable, hint_default_black;
uniform vec4 macro_frame = vec4(0.0, 0.0, 1.0, 0.0);
uniform vec4 macro_layout = vec4(0.0, 1.0, 1.0, 0.0);
uniform sampler2DArray macro_albedo_far : filter_linear_mipmap_anisotropic, repeat_disable, hint_default_black;
uniform vec4 macro_layout_far = vec4(0.0, 1.0, 1.0, 0.0);
uniform int macro_far_first = 254;
uniform vec4 macro_band = vec4(1e9, 2e9, 0.0, 1.0);
uniform float metres_per_unit = 144.0;
uniform bool grass_tone_on = false;
uniform vec2 grass_tone_ramp = vec2(10.0, 50.0);
uniform vec3 grass_tone_colour = vec3(0.9, 1.06, 0.86);
uniform float grass_tone_mix = 0.5;
uniform float parcel_satellite_hue = 0.0;

vec3 macro_ground_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

// One read of the bake: linear albedo and the crop cover code; a < 0 where the chunk has none.
vec4 macro_texel(vec2 xz, vec2 dx, vec2 dy) {
	vec2 cf = (xz - macro_frame.xy) * macro_frame.z;
	ivec2 ci = ivec2(floor(cf));
	if (any(lessThan(ci, ivec2(0))) || any(greaterThanEqual(ci, textureSize(macro_slots, 0)))) {
		return vec4(-1.0);
	}
	int slot = int(texelFetch(macro_slots, ci, 0).r * 255.0 + 0.5) - 1;
	if (slot < 0) {
		return vec4(-1.0);
	}
	bool far_tier = slot >= macro_far_first;
	vec4 tier_layout = far_tier ? macro_layout_far : macro_layout;
	float scale = macro_frame.z * tier_layout.y * tier_layout.z;
	vec3 uv = vec3(
			(tier_layout.x + (cf - vec2(ci)) * tier_layout.y) * tier_layout.z,
			float(far_tier ? slot - macro_far_first : slot));
	vec4 texel = far_tier ? textureGrad(macro_albedo_far, uv, dx * scale, dy * scale)
			: textureGrad(macro_albedo, uv, dx * scale, dy * scale);
	return vec4(macro_ground_linear(texel.rgb), texel.a);
}

// The ground's albedo at world (x, z), `view_distance` from the camera; `fallback` where the chunk
// has no bake (LOW, the first moments of a battle). `dx`, `dy`: screen derivatives of xz.
// The bake holds the ground's far pattern, whose patches are stronger than what the terrain draws
// near the camera: before the hand-over band this is the mean of the ground around instead (four
// reads of 16 m texels), except on a crop parcel, whose colour must not mix with its neighbours'.
vec3 macro_ground(vec2 xz, vec2 dx, vec2 dy, float view_distance, vec3 fallback) {
	vec4 satellite = vec4(0.0);
	if (satellite_on) {
		satellite = satellite_sample(xz);
	}
	if (!macro_on) {
		return fallback;
	}
	vec4 texel = macro_texel(xz, dx, dy);
	if (texel.a < 0.0) {
		return fallback;
	}
	// The alpha codes the crop cover: above the middle a real parcel (terrain.gdshader).
	const float mid = 128.0 / 255.0;
	float keep = max(texel.a - mid, 0.0) / (1.0 - mid);
	float crop = texel.a >= mid ? keep : (mid - texel.a) / mid;
	vec3 albedo = texel.rgb;
	float near = (1.0 - smoothstep(macro_band.x, macro_band.y, view_distance * metres_per_unit)) * (1.0 - crop);
	if (near > 0.01) {
		vec2 reach = vec2(20.0, 0.0) / metres_per_unit;
		vec2 gx = vec2(16.0, 0.0) / metres_per_unit;
		vec3 sum = vec3(0.0);
		float count = 0.0;
		for (int i = 0; i < 4; i++) {
			vec2 at = i < 2 ? reach.xy : reach.yx;
			vec4 other = macro_texel(xz + (i % 2 == 0 ? at : -at), gx, gx.yx);
			if (other.a >= 0.0) {
				sum += other.rgb;
				count += 1.0;
			}
		}
		albedo = mix(albedo, count > 0.0 ? sum / count : albedo, near);
	}
	if (satellite_on) {
		vec3 own = mix(albedo, satellite_hue(albedo, satellite.rgb), parcel_satellite_hue * satellite.a);
		albedo = mix(satellite_ground(albedo, satellite, view_distance), own, keep);
	}
	if (grass_tone_on) {
		float ramp = smoothstep(grass_tone_ramp.x, grass_tone_ramp.y, view_distance);
		albedo *= mix(vec3(1.0), grass_tone_colour, grass_tone_mix * ramp * (1.0 - crop));
	}
	return albedo;
}
