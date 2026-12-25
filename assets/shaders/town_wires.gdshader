shader_type spatial;
render_mode cull_disabled, shadows_disabled, depth_draw_never, blend_mix;
// The wires of the village power lines (TASK-274f, TownWireMesh), as the railway's
// (railway_lines.gdshader): NORMAL is the wire's direction, UV.x -1 / 1 its two edges, UV.y the metres to
// the next wire (0: an outer one). A wire is widened across the view to `min_px` and faded by what it was
// widened, so it never breaks into dots; four side by side are drawn as two where they would run into a band.

uniform float wire_radius_m = 0.012;
uniform float min_px = 1.3;
uniform float range_m = 400.0;
uniform float units_per_m = 1.0;
varying float v_strength;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 view = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 way = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 across = cross(way, normalize(view));
	across /= max(length(across), 0.001);
	float pixel = max(-view.z, 0.01) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y * 0.5);
	float real = wire_radius_m * units_per_m;
	float wide = max(real, 0.5 * min_px * pixel);
	v_strength = clamp(pow(real / wide, 0.45), 0.0, 1.0);
	if (UV.y > 0.0) {
		v_strength *= smoothstep(3.0, 7.0, UV.y * units_per_m / pixel);
	}
	v_strength *= 1.0 - smoothstep(0.6, 1.0, distance(CAMERA_POSITION_WORLD, world) / (range_m * units_per_m));
	POSITION = PROJECTION_MATRIX * vec4(view + across * UV.x * wide, 1.0);
}

void fragment() {
	ALBEDO = vec3(0.03, 0.03, 0.035);
	ROUGHNESS = 0.7;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ALPHA = v_strength;
}
