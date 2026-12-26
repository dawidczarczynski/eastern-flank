// Sky of a BattleMood (TASK-317b, ULTRA): a photographed cloud sky whose dark, middle and bright
// parts take the mood's colours, drifting with the wind of the cloud shadows on the ground. The
// drift moves each spot of the panorama as a point on the cloud layer, in two copies half a cycle
// apart that fade into each other, so nothing jumps back.
// The light map pass draws the mood's ambient light instead (from above, from the horizon, from
// below and from the sun's side): that is what lights the shade.
// The drift is a global set by MoodAir: TIME or a changed parameter would make Godot render the
// light map anew in every frame.
shader_type sky;

uniform sampler2D panorama : filter_linear, repeat_enable;
// Turn of the panorama (share of a full circle).
uniform float turn = 0.0;
uniform vec3 levels = vec3(0.2, 0.6, 1.5);
uniform float own_color = 0.2;
// The battle camera sees only the first degrees of the sky: `lift` stretches the panorama's lower
// part into them, starting `base` (radians) over its own horizon.
uniform float lift = 2.0;
uniform float base = 0.0;
uniform vec3 cloud_dark : source_color;
uniform vec3 sky_mid : source_color;
uniform vec3 cloud_light : source_color;
uniform vec3 haze : source_color;
uniform float energy = 1.0;
// World units.
uniform float cloud_height = 9.0;
uniform vec3 sun_color : source_color;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 ambient_zenith : source_color;
uniform vec3 ambient_horizon : source_color;
uniform vec3 ambient_ground : source_color;
uniform float ambient_energy = 1.0;
uniform float ambient_sun = 0.15;

global uniform vec2 mood_cloud_shift;
global uniform vec3 mood_camera;

// Drift of one copy before it starts over, in cloud heights.
const float DRIFT_CYCLE = 2.4;

vec3 look_up(vec3 dir) {
	float elevation = asin(clamp(dir.y, 0.0, 1.0));
	elevation = mix(elevation * lift + base, elevation, smoothstep(0.0, 1.2, elevation));
	return textureLod(panorama, vec2(atan(dir.x, -dir.z) / TAU + 0.5 + turn, 0.5 - elevation / PI), 0.0).rgb;
}

vec3 clouds(vec3 dir) {
	vec2 drift = mood_cloud_shift / cloud_height;
	float way = length(drift);
	vec2 along = way > 0.0 ? drift / way : vec2(0.0);
	float phase = fract(way / DRIFT_CYCLE);
	float other = fract(phase + 0.5);
	// The clouds move along the drift: a spot shows what was up-wind of it.
	float flat_y = dir.y + 0.02;
	vec2 a = along * (0.5 - phase) * DRIFT_CYCLE * flat_y;
	vec2 b = along * (0.5 - other) * DRIFT_CYCLE * flat_y;
	return mix(look_up(normalize(dir + vec3(a.x, 0.0, a.y))), look_up(normalize(dir + vec3(b.x, 0.0, b.y))), abs(2.0 * phase - 1.0));
}

// Where the land has melted into the haze (FarLand.MELT; world units): the sky starts there, a
// little under the level of a high camera.
uniform float land_end = 200.0;

void sky() {
	float up = EYEDIR.y;
	if (AT_CUBEMAP_PASS) {
		vec3 c = up > 0.0 ? mix(ambient_horizon, ambient_zenith, sqrt(up)) : mix(ambient_horizon, ambient_ground, sqrt(min(-up * 2.0, 1.0)));
		c += sun_color * ambient_sun * pow(max(dot(EYEDIR, sun_dir), 0.0), 4.0);
		COLOR = c * ambient_energy;
	} else {
		up += max(mood_camera.y, 0.0) / land_end;
		vec3 photo = up > 0.0 ? min(clouds(normalize(vec3(EYEDIR.x, up, EYEDIR.z))), vec3(levels.z * 2.0)) : vec3(levels.y);
		float light = dot(photo, vec3(0.2126, 0.7152, 0.0722));
		vec3 c = mix(cloud_dark, sky_mid, smoothstep(levels.x, levels.y, light));
		c = mix(c, cloud_light, smoothstep(levels.y, levels.z, light));
		vec3 own = photo / max(light, 0.001) * dot(c, vec3(0.2126, 0.7152, 0.0722));
		c = mix(c, own, own_color);
		// The ground ends in the haze's colour: the sky starts with it.
		c = mix(haze, c, smoothstep(-0.002, 0.014, up));
		COLOR = c * energy;
	}
}
