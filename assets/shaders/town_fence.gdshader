shader_type spatial;
render_mode specular_disabled, blend_mix, depth_draw_never;
// The fences of the towns one sees through (TASK-274f): pickets, wire mesh, metal bars
// (town_fence.gdshaderinc). What they cover of a pixel is their alpha, so a pattern finer than a pixel is
// an even tint; they fade out over the last quarter of their range and cast no shadow.
#include "res://assets/shaders/town_fence.gdshaderinc"

varying float v_far;

void vertex() {
	vec3 foot_at;
	float far;
	int part;
	int look;
	vec2 at_m;
	bool stands = fence_vertex(INSTANCE_ID, CAMERA_POSITION_WORLD, VERTEX, NORMAL, UV, foot_at, far, part, look, at_m);
	v_far = far;
	v_part = part;
	v_style = look;
	v_at = at_m;
	v_world = VERTEX;
	if (!stands) {
		VERTEX = vec3(foot_at.x, -1000.0, foot_at.z);
	}
}

void fragment() {
	vec4 colour = fence_colour();
	ALBEDO = colour.rgb * cloud_shadow_factor(v_world.xz);
	ROUGHNESS = 0.8;
	ALPHA = colour.a * (1.0 - smoothstep(0.75, 1.0, v_far));
}
