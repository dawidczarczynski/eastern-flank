// The trodden paths of the towns (TASK-317c, WornPaths): per 16 m cell (R32F) first entry * 64 +
// count, per entry two texels of `worn_list`: from and to (metres), half width. The battle look
// only.
uniform bool worn_on = false;
uniform sampler2D worn_cells : filter_nearest, repeat_disable, hint_default_black;
uniform sampler2D worn_list : filter_nearest, repeat_disable, hint_default_black;
uniform vec2 worn_corner_m = vec2(0.0);
uniform vec3 worn_color : source_color = vec3(0.6, 0.51, 0.39);

// Share of trodden earth (0 .. 1) at `m` (metres) for a pixel `foot_m` metres wide.
float worn_share(vec2 m, float foot_m) {
	vec2 g = (m - worn_corner_m) / 16.0;
	ivec2 cell = ivec2(floor(g));
	if (any(lessThan(cell, ivec2(0))) || any(greaterThanEqual(cell, textureSize(worn_cells, 0)))) {
		return 0.0;
	}
	int code = int(texelFetch(worn_cells, cell, 0).r + 0.5);
	int count = code % 64;
	int first = code / 64;
	float inside = -1e6;
	for (int k = 0; k < count; k++) {
		int at = (first + k) * 2;
		vec4 e = texelFetch(worn_list, ivec2(at & 2047, at >> 11), 0);
		float half_m = texelFetch(worn_list, ivec2((at + 1) & 2047, (at + 1) >> 11), 0).r;
		vec2 d = e.zw - e.xy;
		vec2 q = m - e.xy;
		float t = clamp(dot(q, d) / max(dot(d, d), 1e-6), 0.0, 1.0);
		inside = max(inside, half_m - length(q - d * t));
	}
	if (inside < -2.0) {
		return 0.0;
	}
	// Grass closes in from the edge in tufts; the middle is bare.
	float ragged = scene_noise(m * 0.9) * 0.16 + scene_noise(m * 3.7) * 0.1 * step(foot_m, 0.3);
	float soft = 0.16 + 0.6 * foot_m;
	return smoothstep(-soft, soft, inside + ragged) * (0.78 + 0.16 * scene_noise(m * 0.31)) * (1.0 - smoothstep(1.5, 4.0, foot_m));
}
