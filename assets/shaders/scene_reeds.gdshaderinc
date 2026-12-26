// The reed belts of ULTRA (TASK-317e; ShoreField.scene_reed_share is the GDScript twin): where reeds
// stand and how densely, for the reed cards (grass_gpu.gdshader, SCENE_LOOK) and for the dark
// floor of stems and old leaves the lake draws under them (water_lake_scene). Needs
// scene_ground.gdshaderinc (scene_noise).

const float SCENE_REED_BAY_M = 90.0;
const float SCENE_REED_CLUMP_M = 13.0;
const float SCENE_REED_FINE_M = 4.3;
// Water depth at which the belt ends: least and most.
const vec2 SCENE_REED_END_M = vec2(0.25, 1.15);
const float SCENE_REED_SLOPE = 0.268;

// Share 0..1 of the cells with a reed at `depth` metres of water on a shore of `slope`, for the
// noises (-1..1) of the bays without reeds, of the clumps and of the single tufts.
float scene_reed_share(float depth, float slope, float bay, float clump, float fine) {
	if (depth <= 0.0 || slope > SCENE_REED_SLOPE) {
		return 0.0;
	}
	float end = mix(SCENE_REED_END_M.x, SCENE_REED_END_M.y, 0.5 + 0.5 * clump) * smoothstep(-0.45, 0.05, bay);
	float inside = 1.0 - smoothstep(0.45, 1.0, depth / max(end, 0.01));
	return inside * smoothstep(-0.9, 0.1, fine + 1.4 * inside - 0.4);
}

float scene_reed_at(float depth, float slope, vec2 p_m) {
	return scene_reed_share(depth, slope, scene_noise(p_m / SCENE_REED_BAY_M), scene_noise(p_m / SCENE_REED_CLUMP_M + 7.0), scene_noise(p_m / SCENE_REED_FINE_M + 3.0));
}
