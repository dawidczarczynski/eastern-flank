shader_type canvas_item;
// Background of the HUD v4 ribbon (HudRibbon): vertical gradient, the 1 px line the drawings stand
// on, and optionally the picture behind it blurred (gaussian of 9 px at 100 %). HudRibbon copies
// only the ribbon's own strip of the screen, so the copy has no mipmaps: sample level 0 only.

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear;
uniform bool blurred = false;
// No source_color: the canvas is drawn in sRGB, as the design gives the colours.
uniform vec4 top_color;
uniform vec4 bottom_color;
uniform vec4 line_color;
uniform float line_at = 0.66;
uniform float height_px = 88.0;
uniform float spread = 1.0;

const float SIGMA = 9.0;
const int TAPS = 96;

vec3 blur(vec2 uv, vec2 pixel) {
	vec3 sum = vec3(0.0);
	float weights = 0.0;
	for (int i = 0; i < TAPS; i++) {
		// Golden-angle spiral over a disc of 2 sigma.
		float reach = 2.0 * sqrt((float(i) + 0.5) / float(TAPS));
		float angle = float(i) * 2.3999632;
		vec2 offset = vec2(cos(angle), sin(angle)) * reach * SIGMA * spread * pixel;
		float weight = exp(-0.5 * reach * reach);
		sum += textureLod(screen, uv + offset, 0.0).rgb * weight;
		weights += weight;
	}
	return sum / weights;
}

void fragment() {
	vec4 tint = mix(top_color, bottom_color, UV.y);
	float line = step(abs(UV.y * height_px - floor(line_at * height_px) - 0.5), 0.5);
	tint.rgb = mix(tint.rgb, line_color.rgb, line * line_color.a);
	tint.a = mix(tint.a, 1.0, line * line_color.a);
	if (blurred) {
		COLOR = vec4(mix(blur(SCREEN_UV, SCREEN_PIXEL_SIZE), tint.rgb, tint.a), 1.0);
	} else {
		COLOR = tint;
	}
}
