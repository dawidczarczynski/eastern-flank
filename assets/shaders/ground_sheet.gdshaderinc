// The draped grid of the ground marks (GroundSheet, TASK-211): the patch vertices carry cell
// numbers, the shader puts them on the terrain lattice. Lines show over grass and trees, fills keep
// to the terrain with ground_mask() (overlay_depth.gdshaderinc).
#include "res://assets/shaders/building_flatten.gdshaderinc"
#include "res://assets/shaders/overlay_depth.gdshaderinc"

uniform sampler2D heights : filter_nearest, repeat_disable;
uniform vec2 lattice_origin;
uniform float lattice_step = 0.25;
uniform vec4 cover_cells; // min i, j, max i, j

varying vec3 world_pos;

void vertex() {
	vec2 cell = clamp(INSTANCE_CUSTOM.xy + VERTEX.xz, cover_cells.xy, cover_cells.zw);
	vec2 xz = lattice_origin + cell * lattice_step;
	float y = texelFetch(heights, ivec2(cell), 0).r + building_flatten_delta(xz);
	VERTEX = vec3(xz.x, y, xz.y);
	world_pos = VERTEX;
}

float ground_mask(vec2 screen_uv, mat4 inv_proj, mat4 inv_view) {
	return overlay_ground(screen_uv, world_pos.y, inv_proj, inv_view);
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
