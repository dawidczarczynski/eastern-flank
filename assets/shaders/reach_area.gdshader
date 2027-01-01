// The reach of the selected unit (TASK-211, HUD v4 "Battle, move"): the reached navigation cells
// smoothed by a quadratic B-spline over 3 x 3 cells and cut at one half (reference:
// ReachField.coverage), a blue fill and an ice outline of constant width on screen.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled;
stencil_mode read, compare_not_equal, 1;

#include "res://assets/shaders/ground_sheet.gdshaderinc"

uniform sampler2D cells : filter_linear_mipmap, repeat_disable; // 0 = reached, 1 = not
uniform vec2 area_origin; // world XZ of the corner of cell (0, 0)
uniform float cell_size = 0.055;
uniform vec4 fill_colour : source_color = vec4(0.275, 0.62, 1.0, 0.17);
uniform vec4 line_colour : source_color = vec4(0.87, 0.945, 1.0, 0.95);
uniform float line_px = 1.6;

float reached(ivec2 c, ivec2 size) {
	if (any(lessThan(c, ivec2(0))) || any(greaterThanEqual(c, size))) {
		return 0.0;
	}
	return texelFetch(cells, c, 0).r < 1.0 ? 1.0 : 0.0;
}

vec3 weights(float f) {
	return vec3(0.5 * (0.5 - f) * (0.5 - f), 0.75 - f * f, 0.5 * (0.5 + f) * (0.5 + f));
}

void fragment() {
	if (overlay_hidden(SCREEN_UV, VERTEX, world_pos.y, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX)) {
		discard;
	}
	vec2 u = (world_pos.xz - area_origin) / cell_size - 0.5;
	vec2 at = floor(u + 0.5);
	vec2 f = u - at;
	vec3 wx = weights(f.x);
	vec3 wy = weights(f.y);
	ivec2 size = textureSize(cells, 0);
	float value = 0.0;
	for (int j = 0; j < 3; j++) {
		for (int i = 0; i < 3; i++) {
			value += wx[i] * wy[j] * reached(ivec2(at) + ivec2(i - 1, j - 1), size);
		}
	}
	// From afar a cell is smaller than a pixel: the mipmaps' mean keeps the outline smooth.
	float cells_per_px = max(length(dFdx(u)), length(dFdy(u)));
	float far = smoothstep(0.35, 0.8, cells_per_px);
	if (far > 0.0) {
		vec2 uv = (u + 0.5) / vec2(size);
		bool inside = all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)));
		float lod = max(log2(cells_per_px), 0.0) + 1.5;
		value = mix(value, inside ? 1.0 - textureLod(cells, uv, lod).r : 0.0, far);
	}
	float px = (value - 0.5) / max(fwidth(value), 0.00001);
	float mask = ground_mask(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	vec4 colour = vec4(fill_colour.rgb, fill_colour.a * clamp(px + 0.5, 0.0, 1.0) * mask);
	colour = over(colour, vec4(line_colour.rgb, line_colour.a * stroke(px, line_px)));
	ALBEDO = colour.rgb;
	ALPHA = colour.a;
}
