shader_type canvas_item;
// Battle minimap terrain (TASK-280): the land-cover raster (one R8 texel = one LandCover.Kind) is
// coloured through a palette, so the "bake" at load is a texture upload, not a per-pixel loop.
// The raster is far finer than the 292 px minimap: each output pixel averages a 4 x 4 grid of
// taps over its footprint (anti-aliased borders instead of nearest-texel speckle).

uniform sampler2D cover : filter_nearest, repeat_disable;
uniform vec4 palette[10];
uniform vec2 out_size = vec2(292.0, 202.0);

void fragment() {
	vec2 pixel = 1.0 / out_size;
	vec4 sum = vec4(0.0);
	for (int j = 0; j < 4; j++) {
		for (int i = 0; i < 4; i++) {
			vec2 uv = UV + (vec2(float(i), float(j)) / 4.0 - 0.375) * pixel;
			int kind = clamp(int(round(texture(cover, uv).r * 255.0)), 0, 9);
			sum += palette[kind];
		}
	}
	COLOR = sum / 16.0;
}
