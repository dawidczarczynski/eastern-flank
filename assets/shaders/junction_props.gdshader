shader_type spatial;
render_mode cull_disabled;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// Roundabouts and traffic lights (TASK-218b, RoadJunctionProps). Vertex colour is the albedo
// (linear). COLOR.a is the part's level: 1 stands up (poles, signs, heads), 0.5 is the ring and
// 0.25 the island: the road ribbons are pulled towards the camera along the view ray (road.gdshader,
// so the coarse ground never covers them), so a flat part on the road must be pulled as much
// and a bit more to be seen over the ribbons.
uniform float pull_base = 0.003;
uniform float pull_per_distance = 0.004;
uniform float ring_extra = 0.0035;
uniform float island_extra = 0.007;
uniform float roughness_value = 0.85;

void vertex() {
	float level = COLOR.a;
	if (level < 0.9) {
		float extra = level < 0.4 ? island_extra : ring_extra;
		vec4 pulled = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
		float dist = length(pulled.xyz);
		pulled.xyz -= pulled.xyz / max(dist, 0.001) * (pull_base + extra + pull_per_distance * dist);
		POSITION = PROJECTION_MATRIX * pulled;
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = roughness_value;
	METALLIC = 0.0;
}
