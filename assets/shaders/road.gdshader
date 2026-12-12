shader_type spatial;
render_mode cull_disabled, specular_disabled, shadows_disabled;
// Road ribbon (TASK-108b): a gravel carriageway with two darker wheel ruts and worn verges that
// fade into the terrain. `UV.y` is the across value (-1 / +1 on the outer verge edges, 0 on the
// centreline, 0.5 at the carriageway edge) and `CUSTOM0.xy` the world XZ direction a vertex moves
// outwards. The vertex shader widens the ribbon so the carriageway is never narrower than
// `min_px` pixels on screen (a 5 m road is below one pixel zoomed out and would shimmer).
// Uses only what the Compatibility renderer has (sampler2DArray, no compute, no screen reads).

#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/building_flatten.gdshaderinc"

uniform sampler2DArray albedo_height : source_color, filter_linear_mipmap, repeat_enable;
// Same layer indices, repeat and tints as terrain.gdshader (TerrainGround).
uniform float layer_repeat[6];
uniform vec3 layer_tint[6];
// Half width of the whole ribbon (world units) and the carriageway's share of it.
uniform float half_width = 0.035;
uniform float carriageway = 0.5;
uniform float min_px = 1.5;
// Depth pull towards the camera along the view ray (world units): a base plus a share of the
// distance. The ribbon lies on the exact ground, the coarse far terrain mesh can be above it.
uniform float pull_base = 0.003;
uniform float pull_per_distance = 0.004;
uniform float rut_across = 0.25;
uniform float rut_width = 0.09;
uniform float rut_darkening = 0.45;
uniform vec2 verge_fade = vec2(0.6, 1.0);

// Real roads (TASK-202, RoadRibbons; `real_roads` on): per vertex UV = (metres along, signed metres
// across), CUSTOM0 = (outward xz, grassy centre, end fade), CUSTOM1 = (half carriageway m, verge m,
// code = surface + 4 * marking + 16 * ruts + 32 * rank + 256 * edge lines, 1 on a junction patch). The carriageway keeps the surface colour of
// the class, with markings (1 dashed, 2 solid centre line, 3 edge lines), a rut pair at
// +- rut_offset x width on dirt, a grassy middle strip, and fades to nothing at the verge's edge.
uniform bool real_roads = false;
uniform float units_per_m = 0.0069;
uniform vec3 surface_colour[4];
uniform float dash_m = 3.0;
uniform float gap_m = 6.0;
uniform float rut_offset = 0.3;
uniform float grassy_centre_m = 0.8;
uniform float marking_m = 0.12;
uniform float edge_line_inset_m = 0.3;
uniform float rut_m = 0.22;
uniform float pull_per_rank = 0.0003;
// Asphalt albedo (RoadAsphalt, 4 m a repeat): world units per repeat, its linear mean, and the view
// distance band (world units) over which it cross-fades to the flat class colour.
uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool asphalt_on = false;
uniform float asphalt_repeat = 0.0277;
uniform vec3 asphalt_mean = vec3(0.2);
uniform vec2 asphalt_fade = vec2(2.5, 6.0);
uniform sampler2D asphalt_roughness : hint_roughness_g, filter_linear_mipmap, repeat_enable;

varying vec4 road_a;
varying vec4 road_b;
varying float across_m;
varying float along_m;

const int DIRT = 2;
const int GRAVEL = 4;
const int DRY_GRASS = 1;

varying vec3 world_pos;
varying float across;

void vertex() {
	// On the buildings' flattened near ground (TASK-195b): the ribbon moves as the mesh under it.
	VERTEX.y += building_flatten_delta((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz);
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float pixels_per_unit = PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y * 0.5 / max(-view.z, 0.01);
	float wanted = 0.5 * min_px / pixels_per_unit;
	float extra_pull = 0.0;
	if (real_roads) {
		float half_units = max(CUSTOM1.x * units_per_m, 0.00001);
		float widen_real = max(1.0, wanted / half_units);
		VERTEX.xz += CUSTOM0.xy * abs(UV.y) * units_per_m * (widen_real - 1.0);
		road_a = CUSTOM0;
		road_b = CUSTOM1;
		across_m = UV.y;
		along_m = UV.x;
		extra_pull = floor(CUSTOM1.z / 32.0 + 0.5) * pull_per_rank;
	} else {
		float widen = max(1.0, wanted / (half_width * carriageway));
		VERTEX.xz += CUSTOM0.xy * abs(UV.y) * half_width * (widen - 1.0);
	}
	across = UV.y;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Pull towards the camera along the view ray: same screen position, nearer depth.
	vec4 pulled = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float dist = length(pulled.xyz);
	pulled.xyz -= pulled.xyz / max(dist, 0.001) * (pull_base + extra_pull + pull_per_distance * dist);
	POSITION = PROJECTION_MATRIX * pulled;
}

vec3 ground(int layer, vec2 xz) {
	return texture(albedo_height, vec3(xz / layer_repeat[layer], float(layer))).rgb * layer_tint[layer];
}

// Anti-aliased line of half width `w` metres at distance `d` metres from it.
float stripe(float d, float w) {
	float aa = max(fwidth(d), 0.001);
	return 1.0 - smoothstep(w - aa, w + aa, abs(d));
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Smooth value noise in [0, 1].
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
			mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Colour (rgb) and opacity (a) of a real road at this fragment; `roughness` out.
vec4 real_colour(float view_distance, out float roughness) {
	vec2 xz = world_pos.xz;
	vec2 m_xz = xz / units_per_m;
	float half_m = road_b.x;
	float verge_m = max(road_b.y, 0.05);
	int code = int(floor(road_b.z + 0.5));
	int surface = code % 4;
	int marking = (code / 4) % 4;
	bool ruts = ((code / 16) % 2) == 1;
	bool edge_lines = ((code / 256) % 2) == 1;
	bool paved = surface == 1;
	float a = abs(across_m);
	// Ragged edge: the distance from the centre is perturbed by noise (a little on asphalt, a lot
	// on earth tracks, where grass creeps in).
	float rag = paved ? 0.12 : 0.45;
	float a_edge = a + (vnoise(m_xz * 1.3) * 0.65 + vnoise(m_xz * 4.1) * 0.35 - 0.5) * rag * verge_m * 2.0;
	// Surface: the ground scans' grain over the class's own earth colour (no terrain tint).
	float grain_gravel = dot(texture(albedo_height, vec3(xz / layer_repeat[GRAVEL], float(GRAVEL))).rgb, vec3(0.3333));
	float grain_dirt = dot(texture(albedo_height, vec3(xz / layer_repeat[DIRT], float(DIRT))).rgb, vec3(0.3333));
	vec3 base = surface_colour[surface];
	vec3 road;
	roughness = 1.0;
	if (paved) {
		float ratio = 1.0;
		if (asphalt_on) {
			// The scanned asphalt's brightness over its mean, tinted by the class colour; flat far away.
			vec3 scan = texture(asphalt_albedo, xz / asphalt_repeat).rgb;
			ratio = dot(scan, vec3(0.3333)) / max(dot(asphalt_mean, vec3(0.3333)), 0.001);
			ratio = mix(clamp(ratio, 0.35, 2.2), 1.0, smoothstep(asphalt_fade.x, asphalt_fade.y, view_distance));
			roughness = mix(texture(asphalt_roughness, xz / asphalt_repeat).r, 0.9, smoothstep(asphalt_fade.x, asphalt_fade.y, view_distance));
		}
		road = base * ratio;
		// Worn lighter in the wheel paths, darker repair patches.
		float lane = half_m * 0.5;
		float wheels = max(stripe(a - (lane - 0.75), 0.4), stripe(a - (lane + 0.75), 0.4));
		// Junction patches (CUSTOM1.w = 1, RoadJunctions) have no wheel paths.
		road *= 1.0 + 0.22 * wheels * (1.0 - road_b.w) * vnoise(vec2(along_m * 0.4, a * 2.0));
		float patch_noise = smoothstep(0.66, 0.7, vnoise(m_xz * 0.17));
		road *= 1.0 - 0.28 * patch_noise;
	} else {
		float grain = surface == 3 ? grain_dirt : grain_gravel;
		road = base * clamp(grain / 0.35, 0.55, 1.6);
		road *= 0.9 + 0.2 * vnoise(m_xz * 2.3);
	}
	if (ruts) {
		float offset = rut_offset * 2.0 * half_m;
		float wobble = (vnoise(vec2(along_m * 0.3, 1.0)) - 0.5) * 0.3;
		float rut_mask = max(stripe(across_m - offset + wobble, rut_m), stripe(across_m + offset + wobble, rut_m));
		road = mix(road, road * 0.55, rut_mask * 0.85);
		// A little-used track: a grassy strip between the ruts.
		float grass_mask = road_a.z * stripe(across_m, grassy_centre_m * 0.5 + 0.15 * (vnoise(m_xz * 3.0) - 0.5)) * 0.9;
		vec3 grass = texture(albedo_height, vec3(xz / layer_repeat[0], 0.0)).rgb * vec3(0.8, 0.9, 0.5);
		road = mix(road, grass, grass_mask);
	}
	if (paved) {
		vec3 paint = vec3(0.7, 0.7, 0.66);
		float m = 0.0;
		if (marking == 1) {
			float period = dash_m + gap_m;
			float on = 1.0 - smoothstep(dash_m - 0.1, dash_m + 0.1, mod(along_m, period));
			m = stripe(across_m, marking_m) * on;
		} else if (marking == 2) {
			m = stripe(across_m, marking_m);
		}
		if (marking == 3 || edge_lines) {
			m = max(m, stripe(a - (half_m - edge_line_inset_m), marking_m));
		}
		road = mix(road, paint, m * 0.75 * (0.7 + 0.3 * vnoise(m_xz * 5.0)));
	}
	// Shoulder: gravel next to the carriageway, going over to grass; earth tracks go to grass at
	// once. Opaque for the first part of the verge, then it breaks up into the terrain.
	float t = clamp((a_edge - half_m) / verge_m, 0.0, 1.5);
	vec3 grass_ground = texture(albedo_height, vec3(xz / layer_repeat[DRY_GRASS], float(DRY_GRASS))).rgb * layer_tint[DRY_GRASS];
	vec3 gravel_shoulder = surface_colour[2] * clamp(grain_gravel / 0.35, 0.55, 1.5) * 0.95;
	vec3 shoulder = mix(gravel_shoulder, grass_ground, smoothstep(paved ? 0.35 : 0.0, paved ? 0.9 : 0.6, t));
	float edge = smoothstep(-0.06, 0.1, (a_edge - half_m) / max(verge_m, 0.2) * (paved ? 1.0 : 0.6));
	float fade_from = paved ? 0.55 : 0.25;
	float alpha = 1.0 - smoothstep(fade_from, 1.0, t);
	roughness = mix(roughness, 1.0, edge);
	return vec4(mix(road, shoulder, edge) * cloud_shadow_factor(xz), alpha * road_a.w);
}

void fragment() {
	vec2 xz = world_pos.xz;
	if (real_roads) {
		float real_roughness;
		vec4 real = real_colour(length(CAMERA_POSITION_WORLD - world_pos), real_roughness);
		ALBEDO = real.rgb;
		ROUGHNESS = real_roughness;
		ALPHA = real.a;
	} else {
		float a = abs(across);
		vec3 gravel = ground(GRAVEL, xz);
		vec3 dirt = ground(DIRT, xz);
		vec3 dry = ground(DRY_GRASS, xz);
		float rut = exp(-pow((a - rut_across) / rut_width, 2.0));
		vec3 road = mix(gravel, gravel * dirt * 2.0, rut * rut_darkening * 2.0);
		vec3 verge = mix(dirt, dry, 0.45);
		float edge = smoothstep(carriageway - 0.04, carriageway + 0.04, a);
		ALBEDO = mix(road, verge, edge) * cloud_shadow_factor(xz);
		ROUGHNESS = 1.0;
		ALPHA = 1.0 - smoothstep(verge_fade.x, verge_fade.y, a);
	}
}
