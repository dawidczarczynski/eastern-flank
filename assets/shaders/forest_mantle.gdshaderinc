// The ragged, lighter mantle of a forest edge (TASK-253c; `true` preset only): the GLSL twin of
// ForestMantle (src/presentation/forest_mantle.gd, which documents the idea) and of
// ForestFill.mantle_weight. The caller includes forest_hash and vegetation_hash first (a compute
// pass after scatter_compute.gdshaderinc, which defines SCATTER_COMPUTE). tests/unit/
// test_forest_mantle.gd checks the constants below against the GDScript ones. Change both
// together.
#ifndef FOREST_MANTLE_INC
#define FOREST_MANTLE_INC

// ForestMantle.SOLID
const float MANTLE_SOLID = 0.998;
// ForestMantle.NOISE_SALT
const uint MANTLE_NOISE_SALT = 19777u; // 0x4D41

// ForestMantle.cover_at: the bilinear cover (texel centres at (i + 0.5) / per_unit from origin).
float mantle_cover_at(sampler2D cover, vec2 origin, vec2 p, float per_unit) {
	ivec2 size = textureSize(cover, 0);
	vec2 f = (p - origin) * per_unit - vec2(0.5);
	vec2 fl = floor(f);
	vec2 t = f - fl;
	ivec2 i0 = ivec2(fl);
	ivec2 lo = ivec2(0);
	ivec2 hi = size - ivec2(1);
	float a = texelFetch(cover, clamp(i0, lo, hi), 0).r;
	float b = texelFetch(cover, clamp(i0 + ivec2(1, 0), lo, hi), 0).r;
	float c = texelFetch(cover, clamp(i0 + ivec2(0, 1), lo, hi), 0).r;
	float d = texelFetch(cover, clamp(i0 + ivec2(1, 1), lo, hi), 0).r;
	return mix(mix(a, b, t.x), mix(c, d, t.x), t.y);
}

// ForestFill.mantle_weight: `a` = (band, jitter, soft, wavelength), `c` = (birch, half block, on,
// cover texels per unit), `rect` = (x0, z0, x1, z1) where it applies, `origin` the cover's corner.
float mantle_weight_at(
		vec2 p, sampler2D cover, vec2 origin, vec4 a, vec4 c, vec4 rect, uint seed) {
	if (c.z < 0.5 || p.x < rect.x || p.y < rect.y || p.x >= rect.z || p.y >= rect.w) {
		return 0.0;
	}
	float cv = mantle_cover_at(cover, origin, p, c.w);
	if (cv >= MANTLE_SOLID) {
		return 0.0;
	}
	float depth = max(cv - 0.5, 0.0) * 2.0 * c.y;
	float n = veg_value_noise(seed, p, a.w, MANTLE_NOISE_SALT);
	float edge = a.x + a.y * (2.0 * n - 1.0);
	return 1.0 - smoothstep(edge - a.z, edge + a.z, depth);
}
#endif
