// The far look of small vegetation items (TASK-253b): the GLSL twin of SpeckLook
// (src/presentation/speck_look.gd; tests/unit/test_speck_look.gd checks the formulas). The shrub
// and tree-line impostors are lit volumes from 300 m on, never black dots: a lighter sunlit top
// over a shaded underside with a luminance floor, and a size floor that thins the far items
// instead of shrinking them to dots. A compute pass declares speck_min_angle in its block itself.
#ifndef SPECK_LOOK_INC
#define SPECK_LOOK_INC

#ifndef SCATTER_COMPUTE
// LookPreset.vegetation(): albedo factor at the crown top / at the base, the least albedo
// luminance, the least angle (radians) an item spans on screen.
uniform float speck_top = 1.15;
uniform float speck_under = 0.7;
uniform float speck_min_luma = 0.06;
uniform float speck_min_angle = 0.0026;
#endif

const vec3 SPECK_LUMA = vec3(0.2126, 0.7152, 0.0722);

// SpeckLook.height_share: the share of the tree height at picture height uv_y of an impostor.
float speck_height_share(float uv_y, float span, float below) {
	return clamp((1.0 - uv_y) * span - below, 0.0, 1.0);
}

// SpeckLook.size_floor: (scale >= 1 to reach speck_min_angle x distance, share to keep) for
// items along a line (dims 1) or scattered (dims 2).
vec2 speck_size_floor(float size, float distance_to, float min_angle, int dims) {
	float least = min_angle * distance_to;
	float scale = max(1.0, least / max(size, 1.0e-6));
	return vec2(scale, 1.0 / pow(scale, float(dims)));
}

#ifndef SCATTER_COMPUTE
// SpeckLook.albedo: lighter towards the top, at least speck_min_luma luminance.
vec3 speck_albedo(vec3 color, float share) {
	vec3 c = color * mix(speck_under, speck_top, clamp(share, 0.0, 1.0));
	float luma = dot(c, SPECK_LUMA);
	if (luma < speck_min_luma) {
		if (luma <= 1.0e-6) {
			c = vec3(0.8, 1.0, 0.7) * (speck_min_luma / dot(vec3(0.8, 1.0, 0.7), SPECK_LUMA));
		} else {
			c *= speck_min_luma / luma;
		}
	}
	return c;
}
#endif

#endif
