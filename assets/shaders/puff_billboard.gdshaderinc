// Shared billboard of the smoke / fire puffs (TASK-075): a camera-facing quad of the particle's size,
// turned by INSTANCE_CUSTOM.x, its colour and opacity = particle COLOR x the layer's ramp over the
// particle's life (INSTANCE_CUSTOM.y), faded where it meets the ground (soft particles).

uniform sampler2D puff_texture : filter_linear_mipmap, repeat_disable;
uniform sampler2D ramp : source_color, filter_linear, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
// Distance (world units) over which a puff fades in front of the geometry behind it.
uniform float soft_distance = 0.3;
// Pixel floor (TASK-302, EffectSizes.pixel_floor on the GPU): a layer whose grown puff (floor_size,
// world units) projects below min_pixels is drawn larger by one factor for all its puffs, at most
// max_growth, so they keep their growth over life. 0 = off.
uniform float min_pixels = 0.0;
uniform float floor_size = 1.0;
uniform float max_growth = 40.0;
// Height over the ground (world units) at which the layer's puffs start, when a floored puff grows
// from the ground up: its start height and its rise since (smoke_particles.gdshader keeps the rise
// in MODEL_MATRIX[1].x) are scaled with it, so a smoke column stays a column (TASK-307). < 0 = off.
uniform float lift_from = -1.0;

varying vec2 corner;
varying float life_t;
varying float growth;

void vertex() {
	float a = INSTANCE_CUSTOM.x;
	vec2 c = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy;
	corner = c;
	life_t = INSTANCE_CUSTOM.y;
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 centre = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	growth = 1.0;
	if (min_pixels > 0.0) {
		float pixels_per_unit =
				VIEWPORT_SIZE.y * 0.5 * abs(PROJECTION_MATRIX[1][1]) / max(-centre.z, 0.001);
		growth = clamp(min_pixels / (pixels_per_unit * floor_size), 1.0, max_growth);
		size *= growth;
		if (lift_from >= 0.0) {
			at.y += (growth - 1.0) * max(lift_from + MODEL_MATRIX[1].x, 0.0);
			centre = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
		}
	}
	VERTEX = centre + vec3(c * size, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

vec4 puff_color(vec4 vertex_color) {
	return vertex_color * texture(ramp, vec2(life_t, 0.5));
}

float soft_fade(vec2 screen_uv, vec3 view_vertex, mat4 inv_projection) {
	float depth = textureLod(depth_texture, screen_uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(screen_uv, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, depth);
#endif
	vec4 scene = inv_projection * vec4(ndc, 1.0);
	float scene_z = -scene.z / scene.w;
	return clamp((scene_z + view_vertex.z) / (soft_distance * growth), 0.0, 1.0);
}
