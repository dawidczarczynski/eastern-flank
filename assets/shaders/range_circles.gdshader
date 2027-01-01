// The range of a unit (TASK-211, HUD v4 "Battle, fire"): circles in metres round it - effective
// (bright), maximum (paler), minimum (dashed, the inside dimmed) and thin dashed rings every
// kilometre; for direct fire the ground it can see is light and the blocked parts are dimmed, from
// the polar shape of RangeSight (x = distance, y = direction).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled;
stencil_mode read, compare_not_equal, 1;

#include "res://assets/shaders/ground_sheet.gdshaderinc"

uniform vec2 centre;
uniform float r_min = 0.0;
uniform float r_effective = 0.0;
uniform float r_max = 1.0;
uniform float rings[5];
uniform int ring_count = 0;
uniform sampler2D sight : filter_linear, repeat_enable;
uniform bool use_sight = false;
uniform float sight_reach = 1.0;
uniform vec4 line_colour : source_color = vec4(0.87, 0.945, 1.0, 1.0);
uniform vec4 seen_colour : source_color = vec4(0.59, 0.8, 1.0, 0.08);
uniform vec4 edge_colour : source_color = vec4(0.56, 0.78, 1.0, 0.55);
uniform vec4 blocked_colour : source_color = vec4(0.02, 0.06, 0.12, 0.38);

void fragment() {
	if (overlay_hidden(SCREEN_UV, VERTEX, world_pos.y, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX)) {
		discard;
	}
	vec2 to = world_pos.xz - centre;
	float d = length(to);
	float per_px = max(fwidth(d), 0.000001);
	float mask = ground_mask(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	float inside = clamp((r_max - d) / per_px + 0.5, 0.0, 1.0);
	float past_min = r_min > 0.0 ? clamp((d - r_min) / per_px + 0.5, 0.0, 1.0) : 1.0;
	float in_band = inside * past_min;
	vec4 colour = vec4(0.0);
	float dash = step(0.45, fract(atan(to.y, to.x) * d / (per_px * 14.0)));
	if (use_sight) {
		float n = float(textureSize(sight, 0).y);
		float across = float(textureSize(sight, 0).x);
		float u = clamp(d / sight_reach, 0.5 / across, 1.0 - 0.5 / across);
		float v = atan(to.y, to.x) / TAU + 0.5 / n;
		float seen = textureLod(sight, vec2(u, v), 0.0).r;
		float px = (seen - 0.5) / max(fwidth(seen), 0.00001);
		float lit = clamp(px + 0.5, 0.0, 1.0);
		float pale = r_effective > 0.0 && d > r_effective ? 0.55 : 1.0;
		colour = vec4(seen_colour.rgb, seen_colour.a * lit * pale * in_band * mask);
		colour = over(colour, vec4(blocked_colour.rgb, blocked_colour.a * (1.0 - lit) * in_band * mask));
		colour = over(colour, vec4(edge_colour.rgb, edge_colour.a * stroke(px, 1.5) * in_band));
	}
	if (r_min > 0.0) {
		float near = (1.0 - past_min) * mask;
		colour = over(colour, vec4(blocked_colour.rgb, blocked_colour.a * near));
		float line = stroke((d - r_min) / per_px, 1.5) * dash;
		colour = over(colour, vec4(line_colour.rgb, 0.7 * line));
	}
	for (int k = 0; k < ring_count; k++) {
		float line = stroke((d - rings[k]) / per_px, 1.0) * dash;
		colour = over(colour, vec4(line_colour.rgb, 0.45 * line));
	}
	if (r_effective > 0.0) {
		colour = over(colour, vec4(line_colour.rgb, 0.85 * stroke((d - r_effective) / per_px, 1.4)));
		colour = over(colour, vec4(line_colour.rgb, 0.45 * stroke((d - r_max) / per_px, 1.2)));
	} else {
		colour = over(colour, vec4(line_colour.rgb, 0.85 * stroke((d - r_max) / per_px, 1.4)));
	}
	if (colour.a < 0.003) {
		discard;
	}
	ALBEDO = colour.rgb;
	ALPHA = colour.a;
}
