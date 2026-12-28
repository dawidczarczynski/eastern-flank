// The deployment area on the ground (docs/design/hud_v3/README.md §10): a faint fill, a hatched band
// along the inside of the edge and the edge line, all of constant width in pixels. UV.x carries the
// distance to the edge in metres (positive inside); the outline comes from its screen derivative, so
// the mesh may be coarse.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://assets/shaders/building_flatten.gdshaderinc"

uniform vec4 colour : source_color = vec4(1.0);
uniform float fade = 1.0;
uniform float depth_pull = 0.0;
uniform float line_px = 2.0;
uniform float hatch_px = 14.0;
uniform float hatch_alpha = 0.35;
uniform float fill_alpha = 0.06;
// The hatch: stripes 2 px wide every 6 px, as in the HUD.
uniform float stripe_px = 2.0;
uniform float pitch_px = 6.0;

void vertex() {
	VERTEX.y += building_flatten_delta((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz);
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	v.xyz -= normalize(v.xyz) * depth_pull;
	POSITION = PROJECTION_MATRIX * v;
}

void fragment() {
	float per_px = max(length(vec2(dFdx(UV.x), dFdy(UV.x))), 0.0001);
	float px = UV.x / per_px;
	float inside = clamp(px + 0.5, 0.0, 1.0);
	float edge = inside * (1.0 - smoothstep(line_px - 0.5, line_px + 0.5, px));
	float stripe = step(mod(FRAGCOORD.x + FRAGCOORD.y, pitch_px), stripe_px);
	float band = stripe * (1.0 - smoothstep(hatch_px - 0.5, hatch_px + 0.5, px)) * hatch_alpha;
	ALBEDO = colour.rgb;
	ALPHA = inside * max(max(fill_alpha, band), edge) * fade;
}
