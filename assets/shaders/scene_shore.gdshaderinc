// The shore line of the battle look (TASK-317e, SceneWater), one function for the lakes
// (water_lake_scene) and the ground (terrain, SCENE_LOOK): the distance to the lake outline of the
// water field with rounded corners and a softly wandering line. Look only: the map's outline and
// level stay. Needs scene_ground.gdshaderinc (scene_noise).

// x radius of the rounded corners, y swing of the line, z and w narrowest and widest wet band;
// metres.
uniform vec4 scene_shore = vec4(5.0, 0.8, 0.5, 2.0);

// Signed distance to the shore (metres, negative in the water) at `uv` of `field` (+-`range` metres
// around 0.5; `uv_per_m` its size of a metre), `p` the point in metres, for a pixel `px_m` metres
// wide.
float scene_shore_m(sampler2D field, vec2 uv, vec2 uv_per_m, float range, vec2 p, float px_m) {
	float d = (texture(field, uv).r - 0.5) * 2.0 * range;
	if (abs(d) > range - 0.2) {
		return d;
	}
	vec2 r = uv_per_m * scene_shore.x * 0.7;
	float around = texture(field, uv + r).r + texture(field, uv - r).r + texture(field, uv + vec2(r.x, -r.y)).r + texture(field, uv + vec2(-r.x, r.y)).r;
	d = 0.3 * d + 0.7 * (around * 0.25 - 0.5) * 2.0 * range;
	if (px_m < 4.0) {
		d += scene_shore.y * (0.65 * scene_noise(p / 8.3) + 0.35 * scene_noise(p / 2.9 + 17.0));
	}
	return d;
}

// Width of the wet band at `p` (metres).
float scene_wet_m(vec2 p) {
	return mix(scene_shore.z, scene_shore.w, 0.5 + 0.5 * scene_noise(p / 12.7 + 5.0));
}
