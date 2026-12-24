shader_type spatial;
render_mode cull_disabled, shadows_disabled, depth_draw_never, blend_mix;
// Wires and fences of the railways (TASK-219c, RailwayFurnitureMesh). COLOR.a 0: a wire, widened across
// the view to `min_px` and faded by what it was widened, so it does not break up into dots. 1: a fence,
// its posts and wires painted by the metre (UV = metres along, metres up).
#include "res://assets/shaders/railway_ground.gdshaderinc"

uniform float wire_radius_m = 0.012;
uniform float min_px = 1.3;
uniform float post_pitch_m = 3.0;
uniform float fade_from_m = 300.0;
uniform float fade_to_m = 600.0;
varying vec3 world_pos;
varying vec4 track;
varying vec2 cut;
varying float strength;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	track = CUSTOM0;
	cut = CUSTOM1.xy;
	vec3 view = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	strength = 1.0;
	if (COLOR.a < 0.5) {
		vec3 way = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		vec3 across = cross(way, normalize(view));
		across /= max(length(across), 0.001);
		float pixel = max(-view.z, 0.01) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y * 0.5);
		float real = wire_radius_m * units_per_m;
		float wide = max(real, 0.5 * min_px * pixel);
		strength = clamp(pow(real / wide, 0.35), 0.0, 1.0);
		view += across * UV.x * wide;
	}
	vec3 to_camera = CAMERA_POSITION_WORLD - world_pos;
	strength *= 1.0 - smoothstep(fade_from_m, fade_to_m, length(to_camera) / units_per_m);
	POSITION = PROJECTION_MATRIX * vec4(railway_pull(view, to_camera, track.z, 0.0), 1.0);
}

float band(float d, float w, float aa) {
	return clamp((w - abs(d)) / aa + 0.5, 0.0, 1.0) * min(1.0, 2.0 * w / aa);
}

void fragment() {
	if (railway_hidden(normalize(CAMERA_POSITION_WORLD - world_pos), track.xy, track.z, track.w, cut)) {
		discard;
	}
	float alpha = strength;
	if (COLOR.a > 0.5) {
		vec2 aa = max(fwidth(UV), vec2(0.002));
		float post = band(mod(UV.x + post_pitch_m * 0.5, post_pitch_m) - post_pitch_m * 0.5, 0.045, aa.x);
		float wire = band(mod(UV.y, 0.35) - 0.3, 0.012, aa.y);
		alpha *= max(post, wire);
	}
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.7;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ALPHA = alpha;
}
