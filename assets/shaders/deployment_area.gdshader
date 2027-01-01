// The deployment area on the ground (docs/design/hud_v3/README.md §10): a faint fill, a hatched band
// along the inside of the edge and the edge line, all of constant width in pixels. UV.x carries the
// distance to the edge in metres (positive inside); the outline comes from its screen derivative, so
// the mesh may be coarse.
// It shows over trees and behind units and buildings (overlay_depth.gdshaderinc), whose outlines
// deployment_outline.gdshader draws.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled;
stencil_mode read, compare_not_equal, 1;

#include "res://assets/shaders/building_flatten.gdshaderinc"
#include "res://assets/shaders/overlay_depth.gdshaderinc"

uniform vec4 colour : source_color = vec4(1.0);
uniform float fade = 1.0;
uniform float line_px = 2.0;
uniform float hatch_px = 14.0;
uniform float hatch_alpha = 0.35;
uniform float fill_alpha = 0.06;
uniform float fill_alpha_trees = 0.02; // over what stands on the ground
// The hatch: stripes 2 px wide every 6 px, as in the HUD.
uniform float stripe_px = 2.0;
uniform float pitch_px = 6.0;

varying vec3 world_pos;

void vertex() {
	VERTEX.y += building_flatten_delta((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (overlay_hidden(SCREEN_UV, VERTEX, world_pos.y, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX)) {
		discard;
	}
	float per_px = max(length(vec2(dFdx(UV.x), dFdy(UV.x))), 0.0001);
	float px = UV.x / per_px;
	float inside = clamp(px + 0.5, 0.0, 1.0);
	float edge = inside * (1.0 - smoothstep(line_px - 0.5, line_px + 0.5, px));
	float stripe = step(mod(FRAGCOORD.x + FRAGCOORD.y, pitch_px), stripe_px);
	float band = stripe * (1.0 - smoothstep(hatch_px - 0.5, hatch_px + 0.5, px)) * hatch_alpha;
	float ground = overlay_ground(SCREEN_UV, world_pos.y, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	float fill = mix(fill_alpha_trees, fill_alpha, ground);
	ALBEDO = colour.rgb;
	ALPHA = inside * max(max(fill, band), edge) * fade;
}
