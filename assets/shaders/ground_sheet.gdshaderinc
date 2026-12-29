// The draped grid of the ground marks (GroundSheet, TASK-211): the patch vertices carry cell
// numbers, the shader puts them on the terrain lattice. Lines are pulled towards the camera (over
// grass, as ground_overlay.gdshader); fills keep to the terrain with ground_mask().
#include "res://assets/shaders/building_flatten.gdshaderinc"

uniform sampler2D heights : filter_nearest, repeat_disable;
uniform vec2 lattice_origin;
uniform float lattice_step = 0.25;
uniform vec4 cover_cells; // min i, j, max i, j
uniform float lift = 0.03;
uniform float depth_pull = 0.0;
uniform float ground_band = 0.015;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

varying vec3 world_pos;

void vertex() {
	vec2 cell = clamp(INSTANCE_CUSTOM.xy + VERTEX.xz, cover_cells.xy, cover_cells.zw);
	vec2 xz = lattice_origin + cell * lattice_step;
	float y = texelFetch(heights, ivec2(cell), 0).r + lift + building_flatten_delta(xz);
	VERTEX = vec3(xz.x, y, xz.y);
	world_pos = VERTEX;
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	v.xyz -= normalize(v.xyz) * depth_pull;
	POSITION = PROJECTION_MATRIX * v;
}

// 1 where the opaque surface behind is the ground, 0 on models and tall grass standing on it.
float ground_mask(vec2 screen_uv, mat4 inv_proj, mat4 inv_view) {
	float d = textureLod(depth_texture, screen_uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, d * 2.0 - 1.0);
#else
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, d);
#endif
	vec4 view = inv_proj * vec4(ndc, 1.0);
	view.xyz /= view.w;
	float below = world_pos.y - (inv_view * vec4(view.xyz, 1.0)).y;
	return smoothstep(0.5 * ground_band, ground_band, below);
}

// Coverage 0..1 of a line `width` px wide at `px` pixels from its middle.
float stroke(float px, float width) {
	return 1.0 - smoothstep(width * 0.5 - 0.5, width * 0.5 + 0.5, abs(px));
}

// `over` blended over `under` (straight alpha).
vec4 over(vec4 under, vec4 top) {
	float a = top.a + under.a * (1.0 - top.a);
	vec3 rgb = (top.rgb * top.a + under.rgb * under.a * (1.0 - top.a)) / max(a, 0.0001);
	return vec4(rgb, a);
}
