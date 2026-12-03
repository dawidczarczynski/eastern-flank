// Far macro texture bake (TASK-235, ADR 0036 decision 5; TerrainMacro): one terrain chunk drawn
// from straight above by an orthographic camera into a SubViewport, one texel per pixel, running
// the very ground material of the drawn terrain (terrain_material.gdshaderinc, ground_surface) as
// seen from beyond the hand-over band (`bake_distance`). Two passes (`bake_part`, an instance
// uniform of the two bake meshes): 0 = linear albedo (the viewport stores it sRGB-coded) + crop
// cover code in alpha; 1 = tangent normal x, y, raw roughness and AO, pre-coded so the viewport's
// linear-to-sRGB step stores them as they are. Premultiplied blending over a transparent black
// clear writes rgb and alpha unchanged. TerrainMacro copies the result into its slot and builds
// the mipmaps. Not drawn in the game world.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
#include "res://assets/shaders/forest_hash.gdshaderinc"
#include "res://assets/shaders/satellite_colour.gdshaderinc"
#include "res://assets/shaders/terrain_material.gdshaderinc"

instance uniform int bake_part = 0;
// The view distance the material is evaluated at (world units): beyond the band's far pattern and
// crop rows.
uniform float bake_distance = 1000.0;
// TERRAIN_MACRO_VERIFY: the slot's corner texel carries known values (TerrainMacro.PROBE).
uniform bool bake_probe = false;
uniform vec4 probe_value = vec4(0.25, 0.5, 0.75, 0.6);
// TerrainMacro.COVER_MID.
const float COVER_MID = 128.0 / 255.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying vec4 weights_a;
varying vec3 weights_b;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	weights_a = COLOR;
	weights_b = CUSTOM0.xyz;
}

// The value whose linear-to-sRGB coding is `c` (the viewport codes the colour it stores).
vec3 uncode(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void fragment() {
	vec3 dpx = dFdx(world_pos);
	vec3 dpy = dFdy(world_pos);
	vec4 satellite = vec4(0.0);
	if (satellite_on) {
		satellite = satellite_sample(world_pos.xz);
	}
	GroundSurface ground = ground_surface(
			world_pos, normalize(world_normal), dpx, dpy, weights_a, weights_b, bake_distance,
			satellite, VIEW_MATRIX, TANGENT, BINORMAL, NORMAL);
	vec4 value;
	if (bake_part == 0) {
		// TerrainMacro.encode_cover.
		float code = ground.parcel_keep > 0.0
				? COVER_MID + ground.parcel_keep * (1.0 - COVER_MID)
				: COVER_MID - ground.crop_cover * COVER_MID;
		value = vec4(clamp(ground.albedo, 0.0, 1.0), code);
	} else {
		value = vec4(uncode(vec3(ground.n.xy * 0.5 + 0.5, ground.rough_ao.x)), ground.rough_ao.y);
	}
	if (bake_probe && FRAGCOORD.x < 1.0 && FRAGCOORD.y < 1.0) {
		value = vec4(uncode(probe_value.rgb), probe_value.a);
	}
	ALBEDO = value.rgb;
	ALPHA = value.a;
}
