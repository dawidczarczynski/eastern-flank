// The reed belts of the battle look (TASK-317e; ShoreField.scene_reed_share is the GDScript twin):
// where reeds stand and how densely, for the reed cards (grass_gpu.gdshader, SCENE_LOOK) and for
// the dark floor of stems and old leaves the lake draws under them (water_lake_scene). Needs
// scene_ground.gdshaderinc (scene_noise).

const float SCENE_REED_BAY_M = 90.0;
const float SCENE_REED_CLUMP_M = 13.0;
const float SCENE_REED_FINE_M = 4.3;
// Water depth at which the belt ends: least and most.
const vec2 SCENE_REED_END_M = vec2(0.25, 1.15);
const float SCENE_REED_SLOPE = 0.268;
// Rivers (TASK-331; ShoreField.scene_river_reed_share and river_at are the twins).
const float SCENE_RIVER_RANGE_M = 8.0;
const float SCENE_RIVER_HALF_STEP_M = 0.1;
const float SCENE_RIVER_REED_LAND_M = 0.6;
// The belt in a river: share of its half width, least and most width (metres).
uniform vec3 scene_reed_belt = vec3(0.3, 0.5, 2.4);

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

// Metres to the river's edge for a distance code of channel B.
float scene_river_metres(float code) {
	return (code - 1.0) * 2.0 * SCENE_RIVER_RANGE_M / 254.0 - SCENE_RIVER_RANGE_M;
}

// Share of a lake's reeds left `d` metres from the edge of a river that runs into it.
float scene_reed_opening(float d) {
	return smoothstep(3.0, 6.0, d);
}

// Share 0..1 of the cells with a reed `d` metres from the edge (negative in the water) of a river
// `half_m` metres to each side.
float scene_river_reed_share(float d, float half_m, vec3 belt, float bay, float clump, float fine) {
	if (d >= SCENE_RIVER_REED_LAND_M || half_m <= 0.0) {
		return 0.0;
	}
	float grows = smoothstep(-0.25, 0.25, bay);
	float wide = clamp(belt.x * half_m, belt.y, belt.z) * mix(0.35, 1.0, 0.5 + 0.5 * clump) * grows;
	float inside = 1.0 - smoothstep(0.45, 1.0, max(-d, 0.0) / max(wide, 0.01));
	inside *= smoothstep(0.0, 0.3, grows) * (1.0 - smoothstep(0.0, SCENE_RIVER_REED_LAND_M, d));
	return inside * smoothstep(-0.9, 0.1, fine + 1.4 * inside - 0.4);
}

float scene_river_reed_at(vec2 shore, vec2 p_m) {
	return scene_river_reed_share(shore.x, shore.y, scene_reed_belt, scene_noise(p_m / SCENE_REED_BAY_M), scene_noise(p_m / SCENE_REED_CLUMP_M + 7.0), scene_noise(p_m / SCENE_REED_FINE_M + 3.0));
}

// The river's shore at `p` in the blue and alpha channel of the shore map (`rect` x0, z0, x1, z1
// and `texel` in world units): x signed distance to the edge (metres), y half width
// (0 in a lake); x = 100: none.
vec2 scene_river_shore(sampler2D map, vec4 rect, float texel, vec2 p) {
	vec2 f = (p - rect.xy) / texel - vec2(0.5);
	ivec2 i = ivec2(floor(f));
	ivec2 last = textureSize(map, 0) - ivec2(1);
	if (i.x < 0 || i.y < 0 || i.x >= last.x || i.y >= last.y) {
		return vec2(100.0, 0.0);
	}
	vec2 a = texelFetch(map, i, 0).ba;
	if (a.x < 0.002) {
		return vec2(100.0, 0.0); // most of the map: one fetch
	}
	vec2 b = texelFetch(map, i + ivec2(1, 0), 0).ba;
	vec2 c = texelFetch(map, i + ivec2(0, 1), 0).ba;
	vec2 d = texelFetch(map, i + ivec2(1, 1), 0).ba;
	if (min(b.x, min(c.x, d.x)) < 0.002) {
		return vec2(100.0, 0.0);
	}
	vec2 u = f - vec2(i);
	vec2 code = mix(mix(a, b, u.x), mix(c, d, u.x), u.y) * 255.0;
	return vec2(scene_river_metres(code.x), code.y * SCENE_RIVER_HALF_STEP_M);
}

// scene_reed_opening at a point inside the map, 1 where no river is near: even at the end of its
// data.
float scene_river_opening(sampler2D map, vec4 rect, float texel, vec2 p) {
	vec2 f = (p - rect.xy) / texel - vec2(0.5);
	ivec2 i = ivec2(floor(f));
	vec4 codes = vec4(texelFetch(map, i, 0).b, texelFetch(map, i + ivec2(1, 0), 0).b, texelFetch(map, i + ivec2(0, 1), 0).b, texelFetch(map, i + ivec2(1, 1), 0).b) * 255.0;
	vec4 left = smoothstep(vec4(3.0), vec4(6.0), (codes - 1.0) * 2.0 * SCENE_RIVER_RANGE_M / 254.0 - SCENE_RIVER_RANGE_M);
	left = max(left, step(codes, vec4(0.5)));
	vec2 u = f - vec2(i);
	return mix(mix(left.x, left.y, u.x), mix(left.z, left.w, u.x), u.y);
}
