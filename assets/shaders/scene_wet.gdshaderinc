// Ground, roads and roofs on the morning after rain (TASK-317g, BattleMood group "Wet"): darker,
// smoother, with puddles on hard ground. Only in shaders compiled with SCENE_WET
// (SceneGround.WET_SHADERS); no texture. Needs scene_ground.gdshaderinc (scene_noise).

// How wet open ground, roads and roofs are; w share of hard ground under puddles.
global uniform vec4 scene_wet;

// Share 0..1 of a puddle at `p` (metres) for a pixel `px` metres wide: pools of 1 to 8 m in the dips.
// Three noises: call it only where the ground is hard.
float scene_puddle(vec2 p, float px) {
	if (px >= 12.0 || scene_wet.w < 0.001) {
		return 0.0;
	}
	float dip = 0.62 * scene_noise(p / 9.7) + 0.28 * scene_noise(p / 3.1 + 7.0) + 0.1 * scene_noise(p / 0.9 + 3.0);
	float level = 0.62 - 0.75 * scene_wet.w;
	float pool = smoothstep(level, level + 0.05 + 0.04 * px, dip) * (1.0 - smoothstep(3.0, 12.0, px));
	return pool;
}
