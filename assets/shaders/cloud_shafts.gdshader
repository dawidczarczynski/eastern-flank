// Sun shafts between the clouds of a BattleMood (TASK-317b, battle look, volumetric fog): thin air
// that is lit only where the line towards the sun misses the clouds, read from the noise of the
// cloud shadows on the ground, so a shaft ends on the sunlit patch under it. Parameters: MoodAir.
shader_type fog;

global uniform sampler2D cloud_noise : repeat_enable, filter_linear;
global uniform float cloud_scale;
global uniform float cloud_speed;
global uniform vec2 cloud_drift;
global uniform vec2 cloud_sun_offset;
global uniform vec3 mood_camera;

uniform vec3 shaft_color : source_color = vec3(1.0, 0.85, 0.65);
uniform float shaft_energy = 0.5;
uniform float density = 0.01;
// Height over which the lit air thins out (world units).
uniform float height = 3.5;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);

void fog() {
	float y = max(WORLD_POSITION.y, 0.0);
	float air = density * exp(-y / height);
	// cloud_shadow_factor's lookup, the way up to the cloud shortened by the point's own height.
	vec2 toward = sun_dir.xz / max(sun_dir.y, 0.2);
	vec2 p = (WORLD_POSITION.xz + cloud_sun_offset - toward * y + cloud_drift * (TIME * cloud_speed)) / cloud_scale;
	float lit = 1.0 - smoothstep(0.38, 0.50, texture(cloud_noise, p).r);
	// More light towards the sun (Henyey-Greenstein, g = 0.5), scaled to 1 across it.
	float mu = dot(normalize(WORLD_POSITION - mood_camera), sun_dir);
	float phase = 1.4 / pow(1.25 - mu, 1.5);
	DENSITY = air;
	ALBEDO = vec3(0.0);
	EMISSION = shaft_color * shaft_energy * lit * phase;
}
