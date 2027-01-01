// The deployment area on the ground (docs/design/hud_v3/README.md §10): a faint fill, a hatched band
// along the inside of the edge and the edge line, all of constant width in pixels. UV.x carries the
// distance to the edge in metres (positive inside); the outline comes from its screen derivative, so
// the mesh may be coarse. It shows through what stands on the ground (trees, buildings): only ground
// more than see_through above the point hides it, so the far side of a hill stays hidden.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled;

#include "res://assets/shaders/building_flatten.gdshaderinc"

uniform vec4 colour : source_color = vec4(1.0);
uniform float fade = 1.0;
// World units; DeploymentAreaView.SEE_THROUGH_M.
uniform float see_through = 0.28;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform float line_px = 2.0;
uniform float hatch_px = 14.0;
uniform float hatch_alpha = 0.35;
uniform float fill_alpha = 0.06;
// The hatch: stripes 2 px wide every 6 px, as in the HUD.
uniform float stripe_px = 2.0;
uniform float pitch_px = 6.0;

varying vec3 world_pos;

void vertex() {
	VERTEX.y += building_flatten_delta((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Whether what is drawn at this pixel is nearer than the point and stands too high above it.
bool behind_a_hill(vec2 screen_uv, vec3 point, mat4 inv_proj, mat4 inv_view) {
	float d = textureLod(depth_texture, screen_uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, d * 2.0 - 1.0);
#else
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, d);
#endif
	vec4 view = inv_proj * vec4(ndc, 1.0);
	view.xyz /= view.w;
	float above = (inv_view * vec4(view.xyz, 1.0)).y - world_pos.y;
	return view.z > point.z && above > see_through;
}

void fragment() {
	if (behind_a_hill(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX)) {
		discard;
	}
	float per_px = max(length(vec2(dFdx(UV.x), dFdy(UV.x))), 0.0001);
	float px = UV.x / per_px;
	float inside = clamp(px + 0.5, 0.0, 1.0);
	float edge = inside * (1.0 - smoothstep(line_px - 0.5, line_px + 0.5, px));
	float stripe = step(mod(FRAGCOORD.x + FRAGCOORD.y, pitch_px), stripe_px);
	float band = stripe * (1.0 - smoothstep(hatch_px - 0.5, hatch_px + 0.5, px)) * hatch_alpha;
	ALBEDO = colour.rgb;
	ALPHA = inside * max(max(fill_alpha, band), edge) * fade;
}
