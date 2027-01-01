// Sky of a BattleMood (TASK-317b, battle look): a photographed cloud sky whose dark, middle and
// bright parts take the mood's colours, drifting with the wind of the cloud shadows on the ground.
// The drift moves each spot of the panorama as a point on the cloud layer, in two copies half a
// cycle apart that fade into each other, so nothing jumps back.
// The light map pass draws the mood's ambient light instead (from above, from the horizon, from
// below and from the sun's side): that is what lights the shade.
// The drift is a global set by MoodAir: TIME or a changed parameter would make Godot render the
// light map anew in every frame.
shader_type sky;

#include "res://assets/shaders/mood_clouds.gdshaderinc"

uniform vec3 sun_color : source_color;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 ambient_zenith : source_color;
uniform vec3 ambient_horizon : source_color;
uniform vec3 ambient_ground : source_color;
uniform float ambient_energy = 1.0;
uniform float ambient_sun = 0.15;

global uniform vec3 mood_camera;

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
		COLOR = mood_sky_colour(vec3(EYEDIR.x, up, EYEDIR.z));
	}
}
