// The land beyond the drawn world (TASK-317b, battle look, FarLand): a coarse ring that carries the
// ground's satellite colours on past the edge, mirrored at it, and melts into the haze before the
// camera's far plane. Without it the sea plane under the map shows as a blue band on the horizon.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_disabled;

#include "res://assets/shaders/satellite_colour.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/scene_ground.gdshaderinc"

// The rectangle the colours are mirrored in: x, z, width, depth (world units).
uniform vec4 mirror_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec3 plain_color : source_color = vec3(0.32, 0.33, 0.2);
uniform vec3 haze : source_color = vec3(0.8);
// Distance from the camera over which the land melts into the haze (FarLand.MELT; world units,
// because it has to end before the camera's far plane).
uniform vec2 melt = vec2(90.0, 200.0);

// How wet the open ground is (x; scene_wet.gdshaderinc, zero in dry moods).
global uniform vec4 scene_wet;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Triangle wave: the land just outside repeats the land just inside.
	vec2 t = abs(mod((world_pos.xz - mirror_rect.xy) / mirror_rect.zw - 1.0, 2.0) - 1.0);
	vec3 land = plain_color;
	if (satellite_on) {
		vec4 layer = satellite_sample(mirror_rect.xy + t * mirror_rect.zw);
		land = mix(land, layer.rgb, layer.a);
	}
	land = scene_ground(land, world_pos.xz, 50.0);
	// As dark after rain as the terrain it goes on from (terrain.gdshader, SCENE_WET).
	float bare = smoothstep(0.02, 0.3, (land.r - land.g * 0.93) / max(land.g, 0.01));
	land *= mix(1.0, 0.55, scene_wet.x * mix(0.35, 1.0, bare));
	float gone = smoothstep(melt.x, melt.y, length(world_pos.xz - CAMERA_POSITION_WORLD.xz));
	ALBEDO = land * cloud_shadow_factor(world_pos.xz) * (1.0 - gone);
	EMISSION = haze * gone;
	ROUGHNESS = 1.0;
}
