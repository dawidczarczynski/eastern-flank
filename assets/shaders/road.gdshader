shader_type spatial;
render_mode cull_disabled, specular_disabled, shadows_disabled;
// Road ribbon (TASK-108b): a gravel carriageway with two darker wheel ruts and worn verges that
// fade into the terrain. `UV.y` is the across value (-1 / +1 on the outer verge edges, 0 on the
// centreline, 0.5 at the carriageway edge) and `CUSTOM0.xy` the world XZ direction a vertex moves
// outwards. The vertex shader widens the ribbon so the carriageway is never narrower than
// `min_px` pixels on screen (a 5 m road is below one pixel zoomed out and would shimmer).
// Uses only what the Compatibility renderer has (sampler2DArray, no compute, no screen reads).

#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/scene_ground.gdshaderinc"
#include "res://assets/shaders/building_flatten.gdshaderinc"
#ifdef SCENE_WET
#include "res://assets/shaders/scene_wet.gdshaderinc"
// The sky the wet road mirrors (BattleMood.water_sky).
uniform vec3 wet_sky : source_color = vec3(0.6);
#endif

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
// code = surface + 4 * marking + 16 * ruts + 32 * rank + 256 * edge lines, 1 on a junction patch).
// The carriageway keeps the surface colour of the class, with markings (1 dashed, 2 solid centre
// line, 3 edge lines), a rut pair at +- rut_offset x width on dirt, a grassy middle strip, and
// fades to nothing at the verge's edge.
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

// Town paving (TASK-274b, TownPavingMesh): the code is + 512 * ext, ext = 1 clean edge + 2 * walk
// surface + 8 kerb + 16 sidewalk + 32 * paint + 256 / 512 earth verge on the left / right side
// after all. On a paved side CUSTOM0.z = where the sidewalk begins, CUSTOM1.y = where it ends
// (metres from the carriageway), CUSTOM0.w = 1 + how far the kerb is lowered, CUSTOM1.w = - the
// bays' depth. On a cycle path (paint 1) CUSTOM0.z = metres along from its painted bicycle (not on
// a junction patch: 0 there).
// Per sidewalk surface: layer of `albedo_height`, metres per repeat, tint to its mean colour, kerb.
uniform float walk_layer[4];
uniform float walk_repeat_m[4];
uniform vec3 walk_tint[4];
uniform vec3 kerb_colour[4];
uniform vec3 cycle_path_colour = vec3(0.19);
// The bicycle painted on a cycle path (TASK-314): metres across and along.
uniform vec2 cycle_symbol_m = vec2(1.0, 1.7);
uniform vec3 town_gravel_colour = vec3(0.18, 0.16, 0.12);
uniform float kerb_m = 0.15;
uniform float street_bay_m = 6.0;
uniform float parking_bay_m = 2.5;
uniform float bay_line_m = 0.1;
const float CLEAN_EDGE_M = 0.3;
const int PAVERS = 2;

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
		extra_pull = floor(mod(CUSTOM1.z, 512.0) / 32.0 + 0.5) * pull_per_rank;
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

// Share of a pixel `px` metres wide at `d` that lies in [lo, hi] (a thin line fades, never
// flickers).
float cover(float d, float lo, float hi, float px) {
	return clamp((min(hi, d + 0.5 * px) - max(lo, d - 0.5 * px)) / px, 0.0, 1.0);
}

// Distance from `p` to the line a - b.
float to_line(vec2 p, vec2 a, vec2 b) {
	vec2 along = b - a;
	vec2 from = p - a;
	return length(from - along * clamp(dot(from, along) / dot(along, along), 0.0, 1.0));
}

// Distance (metres, about) from `p` to the rim of an ellipse with the radii `r`.
float to_rim(vec2 p, vec2 r) {
	vec2 q = p / r;
	float k = length(q);
	return abs(k * (k - 1.0)) / max(length(q / r), 0.0001);
}

// Distance from `p` (metres from the middle: right, forward) to the strokes of a bicycle seen from
// its right side, its wheels towards the rider who reads it: P-23 of the Polish road markings.
float bicycle(vec2 p) {
	vec2 u = p / cycle_symbol_m * vec2(1.0, 1.7);
	const vec2 REAR = vec2(-0.26, -0.44);
	const vec2 FRONT = vec2(0.26, -0.44);
	const vec2 PEDALS = vec2(-0.03, -0.44);
	const vec2 SEAT = vec2(-0.12, 0.3);
	const vec2 HEAD = vec2(0.16, 0.36);
	const vec2 RADII = vec2(0.19, 0.36);
	float d = min(to_rim(u - REAR, RADII), to_rim(u - FRONT, RADII));
	d = min(d, to_line(u, REAR, PEDALS));
	d = min(d, to_line(u, REAR, SEAT));
	d = min(d, to_line(u, PEDALS, vec2(-0.14, 0.5)));
	d = min(d, to_line(u, PEDALS, HEAD));
	d = min(d, to_line(u, SEAT, HEAD));
	d = min(d, to_line(u, FRONT, vec2(0.13, 0.66)));
	d = min(d, to_line(u, vec2(-0.23, 0.52), vec2(-0.04, 0.52)));
	d = min(d, to_line(u, vec2(0.13, 0.66), vec2(0.27, 0.74)));
	return d;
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

// The wear of a street with the battle look (TASK-317c, scene_street.z > 0): repair patches with a
// sealed seam, cracks, oil down the middle of the lanes and dirt washed against the edge `d` metres
// away (< 0 on the carriageway) over scene_street.w metres. `street` = metres along and across;
// `px` metres a pixel.
vec3 street_wear(vec3 road, vec2 m_xz, vec2 street, float d, float px) {
	float wear = scene_street.z;
	// Tones over tens of metres: laid and patched in different years.
	road *= 1.0 + 0.22 * wear * (vnoise(m_xz * 0.045) + 0.6 * vnoise(m_xz * 0.16) - 0.8);
	// Repair patches: one cell in four of a 7 x 1.8 m grid along the street holds a cut rectangle.
	vec2 cell = floor(street / vec2(7.0, 1.8));
	float roll = hash21(cell + 17.3);
	if (roll < 0.26 && px < 1.5) {
		vec2 at = (street / vec2(7.0, 1.8) - cell - 0.5) * vec2(7.0, 1.8);
		vec2 half_size = vec2(0.6 + 2.6 * hash21(cell + 3.1), 0.35 + 0.5 * hash21(cell + 5.7));
		float rim = max(abs(at.x) - half_size.x, abs(at.y) - half_size.y);
		float inside = 1.0 - smoothstep(-px, px, rim);
		float seam = (1.0 - smoothstep(0.02, 0.05 + px, abs(rim))) * min(0.05 / px, 1.0);
		road *= mix(1.0, roll < 0.17 ? 0.68 : 1.22, inside * wear);
		road *= 1.0 - 0.45 * seam * wear;
	}
	// Cracks: the zero lines of a wandering noise, only on worn stretches.
	float fine = (1.0 - smoothstep(0.1, 0.35, px)) * wear;
	if (fine > 0.0) {
		vec2 q = m_xz + 0.5 * vec2(vnoise(m_xz * 2.3), vnoise(m_xz * 2.3 + 9.0));
		float worn = smoothstep(0.42, 0.7, vnoise(m_xz * 0.11 + 5.0));
		float line = min(abs(vnoise(q * 0.42) - 0.5), abs(vnoise(q * 0.83 + 21.0) - 0.5) * 1.4);
		road *= 1.0 - 0.55 * worn * fine * (1.0 - smoothstep(0.004, 0.016 + 0.05 * px, line));
	}
	// Dirt and sand along the edge, thinner and thicker, never a clean line.
	float band = scene_street.w * (0.45 + 1.1 * vnoise(vec2(street.x * 0.35, d > 0.0 ? 3.0 : 8.0)));
	float dirt = 1.0 - smoothstep(0.25 * band, band + px, abs(d));
	dirt *= 0.55 + 0.45 * vnoise(m_xz * 3.7);
	vec3 soil = scene_ground_earth.rgb * 0.62 * (0.8 + 0.4 * vnoise(m_xz * 6.0));
	return mix(road, soil, clamp(dirt * wear, 0.0, 0.85));
}

// Colour (rgb) and opacity (a) of a real road at this fragment; `roughness` out, `tilt` = how far
// the normal leans towards the carriageway (the kerb's edge).
vec4 real_colour(float view_distance, out float roughness, out float tilt) {
	vec2 xz = world_pos.xz;
	vec2 m_xz = xz / units_per_m;
	float half_m = road_b.x;
	float verge_m = max(road_b.y, 0.05);
	int code = int(floor(road_b.z + 0.5));
	int ext = code / 512;
	code = code % 512;
	tilt = 0.0;
	int surface = code % 4;
	int marking = (code / 4) % 4;
	bool ruts = ((code / 16) % 2) == 1;
	bool edge_lines = ((code / 256) % 2) == 1;
	bool paved = surface == 1;
	float a = abs(across_m);
	bool raw_side = ((ext / (across_m < 0.0 ? 256 : 512)) % 2) == 1;
	bool clean = (ext % 2) == 1 && !raw_side;
	bool kerbed = ((ext / 8) % 2) == 1 && !raw_side;
	int walk = (ext / 2) % 4;
	int paint_kind = (ext / 32) % 8;
	// Beside the carriageway of a clean side: metres from its edge.
	float d = a - half_m;
	bool beside = clean && d > 0.0;
	bool has_walk = ((ext / 16) % 2) == 1 && road_b.y > CLEAN_EDGE_M + 0.1;
	bool walk_lane = beside && has_walk;
	// Ragged edge: the distance from the centre is perturbed by noise (a little on asphalt, a lot
	// on earth tracks, where grass creeps in).
	float rag = paved ? 0.12 : 0.45;
	float a_edge = a + (vnoise(m_xz * 1.3) * 0.65 + vnoise(m_xz * 4.1) * 0.35 - 0.5) * rag * verge_m * 2.0;
	// Surface: the ground scans' grain over the class's own earth colour (no terrain tint).
	// One fetch: the gravel's grain, or the paving of a sidewalk or path, laid along the street.
	bool pavers = paint_kind == 2;
	int paved_as = walk_lane ? walk : PAVERS;
	bool paving = walk_lane || pavers;
	vec2 street = vec2(along_m, a) / walk_repeat_m[paved_as];
	vec2 ground_uv = xz / layer_repeat[GRAVEL];
	vec2 street_dx = dFdx(m_xz) / walk_repeat_m[paved_as];
	vec2 street_dy = dFdy(m_xz) / walk_repeat_m[paved_as];
	vec3 scan_a = textureGrad(albedo_height,
			vec3(paving ? street : ground_uv, paving ? walk_layer[paved_as] : float(GRAVEL)),
			paving ? street_dx : dFdx(ground_uv), paving ? street_dy : dFdy(ground_uv)).rgb;
	float grain_gravel = dot(scan_a, vec3(0.3333));
	float px = max(length(vec2(dFdx(across_m), dFdy(across_m))), 0.001);
	float grain_dirt = dot(texture(albedo_height, vec3(xz / layer_repeat[DIRT], float(DIRT))).rgb, vec3(0.3333));
	vec3 base = surface_colour[surface];
	if (paint_kind == 1) {
		base = cycle_path_colour;
		paved = true;
	} else if (paint_kind == 6) {
		base = surface_colour[1];
		paved = true;
	} else if (paint_kind == 3) {
		base = town_gravel_colour;
		paved = false;
		surface = 2;
	}
	vec3 road;
	roughness = 1.0;
	if (paved) {
		float ratio = 1.0;
		if (asphalt_on) {
			// The scanned asphalt's brightness over its mean, tinted by the class colour; flat far
			// away.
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
		road *= 1.0 + 0.22 * wheels * (1.0 - max(road_b.w, 0.0)) * vnoise(vec2(along_m * 0.4, a * 2.0));
		float patch_noise = smoothstep(0.66, 0.7, vnoise(m_xz * 0.17));
		road *= 1.0 - 0.28 * patch_noise;
	} else {
		float grain = surface == 3 ? grain_dirt : grain_gravel;
		road = base * clamp(grain / 0.35, 0.55, 1.6) * (paint_kind == 3 ? 1.7 : 1.0);
		road *= 0.9 + 0.2 * vnoise(m_xz * 2.3);
	}
	if (scene_street.z > 0.0 && !paved) {
		road = scene_ground(road, xz, px);
#ifdef SCENE_LOOK
		// Close up: grit, small stones and trodden hollows the scan is too coarse for.
		float grit = 1.0 - smoothstep(0.03, 0.12, px);
		if (grit > 0.0) {
			float stones = smoothstep(0.62, 0.8, vnoise(m_xz * 17.0)) * vnoise(m_xz * 5.0);
			road *= 1.0 + grit * (0.3 * (vnoise(m_xz * 31.0) - 0.5) + 0.22 * (vnoise(m_xz * 7.0) - 0.5) + 0.8 * stones);
		}
#endif
	}
	if (ruts) {
		float offset = rut_offset * 2.0 * half_m;
		float wobble = (vnoise(vec2(along_m * 0.3, 1.0)) - 0.5) * 0.3;
		float rut_mask = max(stripe(across_m - offset + wobble, rut_m), stripe(across_m + offset + wobble, rut_m));
		road = mix(road, road * 0.55, rut_mask * 0.85);
		// A little-used track: a grassy strip between the ruts.
		float grass_mask = road_a.z * stripe(across_m, grassy_centre_m * 0.5 + 0.15 * (vnoise(m_xz * 3.0) - 0.5)) * 0.9;
		vec3 grass = scene_ground(texture(albedo_height, vec3(xz / layer_repeat[0], 0.0)).rgb * vec3(0.8, 0.9, 0.5), xz, px);
		road = mix(road, grass, grass_mask);
	}
	if (scene_street.z > 0.0 && paved) {
		road = street_wear(road * scene_street.x, m_xz, vec2(along_m, across_m), min(d, 0.0), max(px, length(dFdx(m_xz))));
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
#ifdef SCENE_LOOK
		// the battle look: a line narrower than a pixel is as faint as its share of it.
		m *= clamp(2.0 * marking_m / px, 0.0, 1.0);
#endif
		road = mix(road, paint, m * 0.75 * (0.7 + 0.3 * vnoise(m_xz * 5.0)));
	}
	if (paint_kind == 1 && road_b.w < 0.5 && abs(road_a.z) < 0.55 * cycle_symbol_m.y) {
		// The bicycle fades out before its strokes are thinner than a pixel.
		const float STROKE_M = 0.11;
		float symbol_px = max(length(vec2(length(dFdx(m_xz)), length(dFdy(m_xz)))) * 0.7071, 0.001);
		float shape = clamp((0.5 * STROKE_M - bicycle(vec2(across_m, road_a.z))) / symbol_px + 0.5, 0.0, 1.0);
		shape *= 1.0 - smoothstep(0.65, 1.0, symbol_px / STROKE_M);
		road = mix(road, vec3(0.8, 0.8, 0.77), shape * (0.85 + 0.15 * vnoise(m_xz * 5.0)));
	}
	if (pavers) {
		road = scan_a * walk_tint[PAVERS] * scene_street.y;
		road *= 0.92 + 0.16 * vnoise(m_xz * 0.4);
		roughness = 0.9;
	}
	if (paint_kind == 4) {
		// The bays of a car park: a line between two bays and one along their heads.
		float bay_px = max(fwidth(along_m), 0.001);
		float beside_line = abs(mod(along_m + 0.5 * parking_bay_m, parking_bay_m) - 0.5 * parking_bay_m);
		float lines = cover(beside_line, -bay_line_m * 0.5, bay_line_m * 0.5, bay_px);
		lines = max(lines, cover(across_m, half_m - bay_line_m, half_m + 1.0, px));
		vec3 line_colour = vec3(0.62, 0.62, 0.59) * (0.85 + 0.15 * vnoise(m_xz * 3.0));
		return vec4(line_colour * mix(1.0, scene_street.y, 0.8) * cloud_shadow_factor(xz), lines * 0.75 * step(a, half_m));
	}
	if (paint_kind == 5) {
		// The kerb round a square or a car park, or a white line of a pitch (CUSTOM1.y = 1); the
		// vertex shader keeps it wide enough to fade.
		vec3 line_rgb = mix(kerb_colour[1] * 0.9, vec3(0.8, 0.8, 0.76), clamp(road_b.y, 0.0, 1.0));
		float line_px = max(length(vec2(length(dFdx(m_xz)), length(dFdy(m_xz)))), 0.001);
		return vec4(line_rgb * mix(1.0, scene_street.y, 0.8) * cloud_shadow_factor(xz), step(a, half_m) * clamp(2.0 * half_m / line_px, 0.0, 1.0));
	}
	if (clean) {
		float shown = min(road_a.w, 1.0);
		if (scene_street.z > 0.0 && !kerbed && paint_kind != 1 && paint_kind != 2 && !has_walk) {
			// the battle look: a soft edge that wanders over metres, gone before the ribbon ends;
			// an open end (TownPavingMesh.end_fade_m) narrows to a rounded tip that runs out in
			// patches.
			float wander = vnoise(m_xz * 0.5) * 0.55 + vnoise(m_xz * 1.7) * 0.3 + vnoise(m_xz * 6.1) * 0.15;
			float gone = 1.0 - shown;
			float rim = d + (paved ? 0.25 : 0.6) * wander + gone * gone * half_m;
			shown = smoothstep(0.0, 0.5, shown - 0.5 * gone * vnoise(m_xz * 2.1));
			shown *= 1.0 - smoothstep(paved ? 0.0 : -0.1, 0.95 * CLEAN_EDGE_M, rim);
			return vec4(road * cloud_shadow_factor(xz), shown);
		}
		if (!beside) {
			// The gutter in front of the kerb is darker.
			float gutter = kerbed ? cover(d, -0.14, 1.0, px) * clamp(2.0 - road_a.w, 0.0, 1.0) : 0.0;
			return vec4(road * (1.0 - 0.4 * gutter) * cloud_shadow_factor(xz), shown);
		}
		if (!kerbed || (!has_walk && ((ext / 16) % 2) == 1)) {
			if (paint_kind == 1) {
				// The asphalt of a cycle path is laid between edgings: a straight, sharp edge.
				return vec4(road * cloud_shadow_factor(xz), shown * cover(d, -1.0, 0.0, px));
			}
			// No kerb: the carriageway's edge crumbles into the ground.
			float worn = d + (vnoise(m_xz * 2.1) - 0.5) * 0.24;
			return vec4(road * cloud_shadow_factor(xz), shown * (1.0 - smoothstep(0.0, 0.7 * CLEAN_EDGE_M, worn)));
		}
		float low = clamp(road_a.w - 1.0, 0.0, 1.0);
		float bay = max(-road_b.w, 0.0);
		vec3 kerb = kerb_colour[walk] * scene_street.y * (0.9 + 0.2 * vnoise(m_xz * 1.7));
		// A lowered kerb is worn and lies flush: no bright edge.
		kerb = mix(kerb, kerb * 0.72, low);
		float on_bay = bay > 0.05 ? cover(d, -1.0, bay, px) : 0.0;
		float on_kerb = cover(d, bay > 0.05 ? bay : -1.0, bay + kerb_m, px);
		vec3 sum = kerb * on_kerb;
		float total = on_kerb;
		if (has_walk) {
			float from = max(road_a.z, bay + kerb_m);
			float on_walk = cover(d, from, road_b.y + 1.0, px);
			vec3 slab = scan_a * walk_tint[walk] * scene_street.y * (0.93 + 0.14 * vnoise(m_xz * 0.35));
			// The edging stones along the green strip and the outer edge.
			float edging = cover(d, road_b.y - 0.08, road_b.y + 1.0, px);
			if (road_a.z > bay + kerb_m + 0.05) {
				edging = max(edging, cover(d, from, from + 0.08, px));
			}
			slab = mix(slab, kerb_colour[walk] * scene_street.y * 0.8, 0.6 * edging);
			// Grime where the sidewalk meets the kerb.
			slab *= 1.0 - 0.18 * cover(d, from, from + 0.05, px);
			sum += slab * on_walk;
			total += on_walk;
		}
		if (on_bay > 0.0) {
			float bay_px = max(fwidth(along_m), 0.001);
			float at = abs(mod(along_m + 0.5 * street_bay_m, street_bay_m) - 0.5 * street_bay_m);
			float lines = cover(at, -bay_line_m * 0.5, bay_line_m * 0.5, bay_px);
			lines = max(lines, cover(d, 0.0, bay_line_m, px));
			sum += mix(road * 1.12, vec3(0.6), 0.7 * lines) * on_bay;
			total += on_bay;
		}
		if (scene_street.z > 0.0 && has_walk && road_a.z > bay + kerb_m + 0.2) {
			// Trodden, driven-over earth on the green strip behind the kerb.
			float strip = d - bay - kerb_m;
			float reach = scene_street.w * (0.4 + 1.6 * vnoise(vec2(along_m * 0.27, 4.0)));
			float bare = cover(strip, 0.0, reach, max(px, 0.1)) * (1.0 - total) * (0.5 + 0.5 * vnoise(m_xz * 2.9));
			sum += scene_ground_earth.rgb * 0.6 * bare;
			total += bare;
		}
		roughness = 0.9;
		tilt = 0.6 * on_kerb * (1.0 - low);
		return vec4(sum / max(total, 0.001) * cloud_shadow_factor(xz), shown * min(total, 1.0));
	}
	// Shoulder: gravel next to the carriageway, going over to grass; earth tracks go to grass at
	// once. Opaque for the first part of the verge, then it breaks up into the terrain.
	float t = clamp((a_edge - half_m) / verge_m, 0.0, 1.5);
	vec3 grass_ground = texture(albedo_height, vec3(xz / layer_repeat[DRY_GRASS], float(DRY_GRASS))).rgb * layer_tint[DRY_GRASS];
	vec3 gravel_shoulder = surface_colour[2] * clamp(grain_gravel / 0.35, 0.55, 1.5) * 0.95;
	vec3 shoulder = mix(gravel_shoulder, grass_ground, smoothstep(paved ? 0.35 : 0.0, paved ? 0.9 : 0.6, t));
	if (scene_street.z > 0.0) {
		shoulder = scene_ground(shoulder, xz, px);
	}
	float edge = smoothstep(-0.06, 0.1, (a_edge - half_m) / max(verge_m, 0.2) * (paved ? 1.0 : 0.6));
	float fade_from = paved ? 0.55 : 0.25;
	float alpha = 1.0 - smoothstep(fade_from, 1.0, t);
	roughness = mix(roughness, 1.0, edge);
	return vec4(mix(road, shoulder, edge) * cloud_shadow_factor(xz), alpha * min(road_a.w, 1.0));
}

void fragment() {
	vec2 xz = world_pos.xz;
	if (real_roads) {
		float real_roughness;
		float tilt;
		vec4 real = real_colour(length(CAMERA_POSITION_WORLD - world_pos), real_roughness, tilt);
		if (tilt > 0.0) {
			vec3 lean = normalize(vec3(-road_a.x * tilt, 1.0, -road_a.y * tilt));
			NORMAL = normalize((VIEW_MATRIX * vec4(lean, 0.0)).xyz);
		}
		ALBEDO = real.rgb;
		ROUGHNESS = real_roughness;
#ifdef SCENE_WET
		vec2 wet_m = xz / units_per_m;
		float wet_px = max(length(dFdx(wet_m)), length(dFdy(wet_m)));
		float pool = 0.0;
		if (tilt <= 0.0 && abs(across_m) <= road_b.x && scene_wet.y >= 0.001) {
			pool = scene_puddle(wet_m, wet_px);
		}
		float film = scene_wet.y * (0.75 + 0.25 * scene_noise(wet_m / 5.3));
		ALBEDO *= mix(1.0, 0.5, film) * mix(1.0, 0.6, pool);
		// The sky in the water by hand: with Godot's specular this shader takes a minute to
		// compile.
		float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float mirrored = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
		EMISSION = wet_sky * mirrored * mix(0.3 * film, 1.0, pool);
#endif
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
