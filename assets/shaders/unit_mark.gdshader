// The mark of a unit on the ground (TASK-211, UnitMark): the footprint circle, a faint fill and a
// wedge where the unit faces. UV is in footprint radii from the centre, east and south; lines have
// a constant width on screen. Pulled over the grass; the fill keeps to the terrain.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

#include "res://assets/shaders/building_flatten.gdshaderinc"

uniform vec4 line_colour : source_color = vec4(1.0);
uniform vec4 fill_colour : source_color = vec4(1.0, 1.0, 1.0, 0.07);
uniform float line_px = 2.0;
uniform vec2 ahead = vec2(1.0, 0.0);
uniform float depth_pull = 0.0;
uniform float ground_band = 0.015;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

varying vec3 world_pos;

void vertex() {
	VERTEX.y += building_flatten_delta((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	v.xyz -= normalize(v.xyz) * depth_pull;
	POSITION = PROJECTION_MATRIX * v;
}

float scene_world_y(vec2 screen_uv, mat4 inv_proj, mat4 inv_view) {
	float d = textureLod(depth_texture, screen_uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, d * 2.0 - 1.0);
#else
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, d);
#endif
	vec4 view = inv_proj * vec4(ndc, 1.0);
	view.xyz /= view.w;
	return (inv_view * vec4(view.xyz, 1.0)).y;
}

void fragment() {
	float r = length(UV);
	float per_px = max(fwidth(r), 0.00001);
	float px = (r - 1.0) / per_px;
	float below = world_pos.y - scene_world_y(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	float mask = smoothstep(0.5 * ground_band, ground_band, below);
	float fill = fill_colour.a * clamp(0.5 - px, 0.0, 1.0) * mask;
	float ring = line_colour.a * (1.0 - smoothstep(line_px * 0.5 - 0.5, line_px * 0.5 + 0.5, abs(px)));
	// The wedge: a triangle from the ring (half width 0.2 rad) to its tip at 1.32 radii.
	float along = dot(UV, ahead);
	float side = abs(dot(UV, vec2(-ahead.y, ahead.x)));
	float wedge = 0.0;
	if (along > 0.0) {
		float room = (1.32 - along) * 0.62 - side;
		wedge = clamp(room / per_px + 0.5, 0.0, 1.0) * clamp(px + 0.5, 0.0, 1.0);
	}
	float top = max(ring, wedge * line_colour.a);
	float alpha = top + fill * (1.0 - top);
	if (alpha < 0.003) {
		discard;
	}
	ALBEDO = (line_colour.rgb * top + fill_colour.rgb * fill * (1.0 - top)) / alpha;
	ALPHA = alpha;
}
