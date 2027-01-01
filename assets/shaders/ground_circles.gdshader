// Circles on the ground (TASK-211): the footprints of targets, the cursor's aim point and the
// allowed band of an order. Each circle is (x, z, radius, style) in world units; a circle smaller
// than min_px on screen is drawn min_px wide so it stays readable from the overview.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled;
stencil_mode read, compare_not_equal, 1;

#include "res://assets/shaders/ground_sheet.gdshaderinc"

const int MAX_CIRCLES = 48;

uniform vec4 circles[MAX_CIRCLES];
uniform int count = 0;
uniform vec4 fills[4] : source_color;
uniform vec4 lines[4] : source_color;
uniform float line_px = 2.0;
uniform float min_px = 9.0;
// The band an order may be aimed in: centre x, z, inner and outer radius (outer 0 = none).
uniform vec4 band = vec4(0.0);
uniform vec4 band_colour : source_color = vec4(0.59, 0.8, 1.0, 1.0);

void fragment() {
	if (overlay_hidden(SCREEN_UV, VERTEX, world_pos.y, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX)) {
		discard;
	}
	float mask = ground_mask(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	float per_px = max(length(vec2(length(dFdx(world_pos.xz)), length(dFdy(world_pos.xz)))) * 0.707, 0.000001);
	vec4 colour = vec4(0.0);
	if (band.w > 0.0) {
		float d = distance(world_pos.xz, band.xy);
		float px_per = max(fwidth(d), 0.000001);
		float inside = clamp((band.w - d) / px_per + 0.5, 0.0, 1.0);
		inside *= clamp((d - band.z) / px_per + 0.5, 0.0, 1.0);
		colour = vec4(band_colour.rgb, 0.09 * inside * mask);
		colour = over(colour, vec4(band_colour.rgb, 0.8 * stroke((d - band.w) / px_per, 1.5)));
		if (band.z > 0.0) {
			colour = over(colour, vec4(band_colour.rgb, 0.8 * stroke((d - band.z) / px_per, 1.5)));
		}
	}
	for (int k = 0; k < count; k++) {
		vec4 c = circles[k];
		float radius = max(c.z, min_px * per_px);
		float px = (radius - distance(world_pos.xz, c.xy)) / per_px;
		if (px < -line_px - 2.0) {
			continue;
		}
		int style = int(c.w + 0.5);
		colour = over(colour, vec4(fills[style].rgb, fills[style].a * clamp(px + 0.5, 0.0, 1.0) * mask));
		colour = over(colour, vec4(0.015, 0.09, 0.17, 0.5 * stroke(px, line_px + 2.0)));
		colour = over(colour, vec4(lines[style].rgb, lines[style].a * stroke(px, line_px)));
	}
	if (colour.a < 0.003) {
		discard;
	}
	ALBEDO = colour.rgb;
	ALPHA = colour.a;
}
