shader_type spatial;
render_mode specular_disabled;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// Heating pipes, transformer stations and the poles of the power lines (TASK-274f): one mesh per chunk
// (TownFenceMeshes.supply) that holds every thing, UV.x naming each vertex's (TownFences.Supply); an item
// draws the one of its stretch. VERTEX is in metres, UV.y the share of the stretch's step added along
// the line. Pipes and portals follow the line vertex by vertex, poles and stations stand upright.
#include "res://assets/shaders/town_line.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"

// The first thing that stands on one point (TownFences.Supply.POLE_CONCRETE) and the first station.
const int FIRST_UPRIGHT = 3;
const int FIRST_STATION = 5;

uniform float pole_range_m = 800.0;
uniform float supply_range_m = 500.0;

varying vec3 v_world;

void vertex() {
	vec4 head;
	vec4 steps;
	int thing;
	bool stands = town_slice(INSTANCE_ID, head, steps, thing) && int(UV.x + 0.5) == thing;
	if (stands) {
		float s = steps.x + float(INSTANCE_ID - int(head.z)) * steps.y;
		vec2 dir;
		vec3 origin = town_point(head, s, dir);
		bool pole = thing >= FIRST_UPRIGHT && thing < FIRST_STATION;
		stands = distance(origin, CAMERA_POSITION_WORLD) < (pole ? pole_range_m : supply_range_m) * units_per_m;
		float x = VERTEX.x + UV.y * steps.y;
		if (thing < FIRST_UPRIGHT) {
			origin = town_point(head, s + x, dir);
			x = 0.0;
		}
		vec3 ahead = vec3(dir.x, 0.0, dir.y);
		vec3 right = vec3(-dir.y, 0.0, dir.x);
		VERTEX = origin + (ahead * x + right * VERTEX.z + vec3(0.0, VERTEX.y, 0.0)) * units_per_m;
		NORMAL = normalize(ahead * NORMAL.x + vec3(0.0, NORMAL.y, 0.0) + right * NORMAL.z);
	}
	if (!stands) {
		VERTEX = vec3(0.0, -1000.0, 0.0);
	}
	v_world = VERTEX;
}

void fragment() {
	ALBEDO = COLOR.rgb * cloud_shadow_factor(v_world.xz);
	ROUGHNESS = 0.8;
}
