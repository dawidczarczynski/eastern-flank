shader_type spatial;
render_mode specular_disabled;
// Distant forest (backdrop canopy): a thin shell over the backdrop ground, drawn instead of
// individual trees. Vertex colour r = forest cover (0 open ground .. 1 forest, already faded in
// with the distance from the playable map). The fragment shader paints closed crowns as a
// jittered Voronoi pattern in world space: each crown is a dome in a species leaf colour, and a
// crown is dropped when its hash exceeds the cover, so forest edges and the fade-in towards the
// real trees are ragged instead of hard.
// The real-scale forest shell (TASK-135, ForestShell) uses it over the map's forest tiles too: it
// fades in crown by crown with the camera distance over `near_fade`, where the tree impostors end.

#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/satellite_colour.gdshaderinc"
#include "res://assets/shaders/far_shadow.gdshaderinc"
#include "res://assets/shaders/forest_stand.gdshaderinc"
#include "res://assets/shaders/scene_ground.gdshaderinc"
#include "res://assets/shaders/scene_leaf.gdshaderinc"

uniform vec3 pine_color : source_color = vec3(0.25, 0.38, 0.25);
uniform vec3 spruce_color : source_color = vec3(0.19, 0.31, 0.23);
uniform vec3 birch_color : source_color = vec3(0.56, 0.66, 0.31);
uniform vec3 oak_color : source_color = vec3(0.38, 0.52, 0.22);
uniform vec3 alder_color : source_color = vec3(0.33, 0.49, 0.21);
// Species shares (pine, spruce, birch, oak; the rest is alder).
uniform vec4 shares = vec4(0.35, 0.25, 0.1, 0.15);
// Crown spacing in world units.
uniform float crown_cell = 0.34;
// Camera distance (from, to; world units) over which the shell fades in crown by crown; the
// default keeps it always on (the backdrop).
uniform vec2 near_fade = vec2(-2.0, -1.0);
// Albedo factor (the real-scale shell meets the tree impostors' tone with it).
uniform float brightness = 1.0;
// 1: the crowns are lit as domes (a normal from the dome's slope, so the sun picks out single
// crowns) and the species mix by stands rather than crown by crown – the real-scale forest shell,
// which is seen from low cameras. 0: the flat painted look of the backdrop. The real-scale shell's
// colours are the impostors' unlit albedo (TASK-191) and the domes stand on the ground's normal
// turned by `slope_share` (as the impostors' pictures), so the same sun lights both.
uniform float lit_domes = 0.0;
uniform float slope_share = 1.0;
// The real-scale shell: how far the crowns' normals lean towards the camera (0..1). The visible
// half of a crown faces the viewer, so the impostors' baked normals do (sunlit crowns with the sun
// behind the camera, shaded ones against it); the shell leans the same way to meet them.
uniform float view_share = 0.0;
// The real-scale shell (ForestField coverage mask): where `coverage` is dark – tree impostors not
// built yet there – the shell ignores `near_fade` and stands in for them.
uniform float use_coverage = 0.0;
uniform sampler2D coverage : filter_nearest, repeat_disable;
uniform vec2 coverage_origin = vec2(0.0);
uniform vec2 coverage_extent = vec2(1.0);
// The real-scale shell's footprint and edges (TASK-245). Over the forest's fill area a crown stands
// only where the fill's tree at its centre may stand (forest_stand.gdshaderinc: the stand mask and
// the field parcels, ForestField.bind_shell), not by the land cover's soft share: the cover alone
// put crowns over the fields and clearings next to a stand, where no tree is (beyond the area, the
// ring's shell: the cover, as before). The mesh lifts a vertex by `shell_lift` x its cover
// (ForestShell.lift_units), so a soft edge slopes from the canopy to the ground over a cell or two;
// crowns kept one by one there hung over the fields as tilted cards. A face tilted more than
// `edge_steep` (the sine of its tilt against the ground) is the stand's side: drawn whole where a
// tree may stand (beyond the area: down to the cover `edge_wall`; in the fade-in band from its
// middle on). Every point of the shell reads the baked far shadow at the canopy's height, as its
// top does (a slope read at its own height was in the stand's own shadow: dark shards).
// shell_lift = 0 (the backdrop): all off.
uniform float shell_lift = 0.0;
uniform float edge_steep = 0.4;
uniform float edge_wall = 0.35;
uniform bool use_stands = false;
uniform sampler2D stand_mask : filter_nearest, repeat_disable;
uniform vec4 stand_area = vec4(0.0);
uniform float stand_per_unit = 1.0;
uniform bool stand_parcels = false;
uniform sampler2D stand_parcel_map : filter_nearest, repeat_disable;
uniform vec2 stand_parcel_origin_m = vec2(0.0);
uniform float stand_parcel_metres_per_pixel = 1.0;
uniform float stand_metres_per_unit = 1.0;
// Satellite colour layer (TASK-192b, satellite_colour.gdshaderinc): share of the layer's hue the
// crowns take, at their own luminance (the dome shading and brightness stay).
uniform float satellite_canopy_hue = 1.0;

// the battle look: size of the crowns against crown_cell.
const float SCENE_CROWN = 0.62;

varying vec2 world_xz;
varying vec3 world_position;
varying float cover;
varying vec3 surface_normal;
// How far below the canopy top this point of the shell lies (world units): a soft edge's slope.
varying float below_canopy;
// The main camera's position: the fade follows it in the shadow pass too (TASK-201a: the
// real-scale shell casts the forest's shadow where it stands in for the trees).
varying vec3 main_camera;

vec2 hash22(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.xx + q.yz) * q.zy);
}

const mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));

// Smooth value noise 0..1.
float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash22(i).x;
	float b = hash22(i + vec2(1.0, 0.0)).x;
	float c = hash22(i + vec2(0.0, 1.0)).x;
	float d = hash22(i + vec2(1.0, 1.0)).x;
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_xz = world_position.xz;
	cover = COLOR.r;
	below_canopy = shell_lift * (1.0 - COLOR.r);
	surface_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	main_camera = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	NORMAL = normalize(vec3(0.0, 1.0, 0.0) + NORMAL * 0.4);
}

void fragment() {
	// Satellite colour layer (TASK-192b): sampled before any discard (uniform control flow).
	vec4 satellite = vec4(0.0);
	if (satellite_on) {
		satellite = satellite_sample(world_xz);
	}
	// Where the trees still stand for it no crown is kept: no work for them.
	float fade = smoothstep(near_fade.x, near_fade.y, distance(world_position, main_camera));
	if (use_coverage > 0.5) {
		vec2 cell = (world_xz - coverage_origin) / coverage_extent;
		if (texture(coverage, cell).r < 0.5) {
			fade = 1.0;
		}
	}
	// The tilt of this face of the lifted shell against the ground under it (TASK-245).
	vec3 dx = dFdx(world_position);
	vec3 dy = dFdy(world_position);
	if (fade <= 0.0) {
		discard;
	}
	float crown = crown_cell;
	vec2 p = world_xz / crown;
	// the battle look (TASK-317c): crowns of uneven size and spacing in groups and gaps instead of
	// rows, and tones that wander over the wood.
#ifdef SCENE_LOOK
	const bool scene_on = true;
#else
	const bool scene_on = false;
#endif
	float group = 0.0;
	float wide = 0.0;
	vec2 down = vec2(0.0);
	vec3 ray = vec3(0.0, -1.0, 0.0);
	vec2 lean = vec2(0.0);
	vec2 leaves = vec2(0.0);
	float clear = 0.0;
	float blurred = 0.0;
	if (scene_on) {
		crown = crown_cell * SCENE_CROWN;
		p = world_xz / crown;
		group = scene_noise(rot * p / 3.7);
		wide = scene_soft(world_xz * 0.6, 0.0);
		p += vec2(scene_noise(p / 2.3), scene_noise(p / 2.3 + 19.7)) * 0.75;
		// The side of a stand shows the crowns the eye would meet there if their tops went on: the
		// point goes back along the view ray to the height of the tops. Leaves fray every outline.
		ray = normalize(world_position - main_camera);
		ray.y = min(ray.y, -0.36);
		lean = ray.xz / -ray.y;
		down = -lean * below_canopy / crown;
		p += down;
		vec2 m = (world_xz + down * crown) * scene_ground_earth.w;
		float px_m = max(length(dx), length(dy)) * scene_ground_earth.w;
		clear = 1.0 - smoothstep(0.7, 3.0, px_m);
		// Crowns smaller than a pixel melt into their mean: no shimmer.
		blurred = smoothstep(2.5, 10.0, px_m);
		if (clear > 0.0) {
			leaves = vec2(scene_noise(m / 1.7), scene_noise(m / 1.7 + 23.0)) * 0.6 + vec2(scene_noise(m / 0.8 + 5.0), scene_noise(m / 0.8 + 51.0)) * 0.4;
			p += leaves * 0.34 * clear;
		}
	}
	vec2 base = floor(p);
	float best = 8.0;
	vec2 best_id = base;
	vec2 best_centre = base + 0.5;
	if (!scene_on) {
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec2 id = base + vec2(float(i), float(j));
				vec2 centre = id + 0.15 + 0.7 * hash22(id);
				float d = distance(p, centre);
				if (d < best) {
					best = d;
					best_id = id;
					best_centre = centre;
				}
			}
		}
	}
	// the battle look (TASK-317g): the crowns stand. The view ray meets egg shapes whose tops lie
	// about in the shell, so from a low camera one crown hides the next as real trees do, instead
	// of flat scales.
	vec3 crown_n = vec3(0.0, 1.0, 0.0);
	float sunk = 1.0;
	if (scene_on && blurred < 1.0) {
		float first = 1e6;
		vec2 nearer = floor(p + lean * 0.2);
		for (int k = 0; k < 2; k++) {
			vec2 around = k == 0 ? nearer : floor(p + lean * 0.95);
			if (k == 1 && around == nearer) {
				break;
			}
			for (int j = -1; j <= 1; j++) {
				for (int i = -1; i <= 1; i++) {
					vec2 id = around + vec2(float(i), float(j));
					if (k == 1 && all(lessThan(abs(id - nearer), vec2(1.5)))) {
						continue; // met in the first round
					}
					vec2 roll = hash22(id + 5.0);
					vec2 centre = id + 0.15 + 0.7 * hash22(id);
					float r = mix(0.5, 0.82, roll.y);
					// In space squeezed to round crowns: 1.35 times as high as wide.
					vec3 from = vec3(p - centre, (0.7 * roll.x + 1.35 * r) / 1.35).xzy;
					vec3 along = vec3(ray.x, ray.y / 1.35, ray.z);
					float a = dot(along, along);
					float b = dot(from, along);
					float c = dot(from, from) - r * r;
					float root = b * b - a * c;
					if (root > 0.0) {
						float t = (-b - sqrt(root)) / a;
						if (t < first) {
							first = t;
							best_id = id;
							best_centre = centre;
							crown_n = (from + along * t) / r;
							sunk = -ray.y * t;
						}
					}
				}
			}
		}
	}
	vec2 h = hash22(best_id + 17.0);
	vec3 face_c = cross(dy, dx);
	vec3 face = face_c / max(length(face_c), 1e-8);
	float tilt = length(cross(face, surface_normal));
	// A crown stands while its hash is below the cover and the fade: `>=`, so a share of 0 drops
	// every crown. The hash is a float32 fract of a product in the thousands, so about one crown in
	// two thousand hashes to exactly 0; with `>` those crowns were never dropped – single crowns
	// stood near the camera and over open ground at the stand edges, where the lifted shell shows
	// as floating shards (TASK-245, test_forest_shell_footprint).
	bool side = shell_lift > 0.0 && tilt > edge_steep;
	bool in_area = use_stands && all(greaterThanEqual(world_xz, stand_area.xy))
		&& all(lessThan(world_xz, stand_area.zw));
	float share = smoothstep(0.05, 0.95, cover);
	if (in_area) {
		// The crown's own centre (a whole crown), the side's own point.
		vec2 at = side ? world_xz : best_centre * crown;
		if (scene_on && !side) {
			at -= down * crown;
			// The stand's outline frays over 8 to 25 m.
			vec2 m = world_xz * scene_ground_earth.w;
			at += (vec2(scene_noise(m / 19.0), scene_noise(m / 19.0 + 31.7)) * 9.0
				+ vec2(scene_noise(m / 6.0), scene_noise(m / 6.0 + 11.3)) * 4.0) / scene_ground_earth.w;
		}
		share = forest_stands_at(
				at, stand_mask, stand_area, stand_per_unit, stand_parcels, stand_parcel_map,
				stand_parcel_origin_m, stand_parcel_metres_per_pixel, stand_metres_per_unit)
			? 1.0
			: 0.0;
	} else if (side) {
		share = cover > edge_wall ? 1.0 : 0.0;
	}
	float keep = side ? share * step(0.5, fade) : min(share, fade);
	// Crowns under a pixel: their roll goes to its mean, so holes and tones do not flicker cell by
	// cell.
	if (scene_on) {
		h.x = mix(h.x, 0.5, blurred);
	}
	if (h.x >= keep) {
		discard;
	}
	vec3 color = alder_color;
	float t1 = shares.x;
	float t2 = t1 + shares.y;
	float t3 = t2 + shares.z;
	float t4 = t3 + shares.w;
	if (h.y < t1) {
		color = pine_color;
	} else if (h.y < t2) {
		color = spruce_color;
	} else if (h.y < t3) {
		color = birch_color;
	} else if (h.y < t4) {
		color = oak_color;
	}
	if (scene_on) {
		vec3 mixed = pine_color * shares.x + spruce_color * shares.y + birch_color * shares.z
			+ oak_color * shares.w + alder_color * max(1.0 - t4, 0.0);
		color = mix(color, mixed, blurred);
	}
	// Pulled towards the mean forest colour so the patchwork stays calm from afar.
	vec3 mean_color = (pine_color + spruce_color + birch_color + oak_color + alder_color) / 5.0;
	color = mix(mean_color, color, 0.45);
	if (lit_domes > 0.5) {
		// Stands of one dominant species a few crowns wide: smooth noise (two rotated octaves, no
		// square grid to show from afar) picks the species by the shares.
		vec2 sp = world_xz / (crown_cell * 7.0);
		float stand_n = 0.65 * value_noise(rot * sp) + 0.35 * value_noise(rot * sp * 2.3 + 11.0);
		float stand_roll = clamp((stand_n - 0.5) * 2.0 + 0.5, 0.0, 0.999);
		vec3 stand_color = alder_color;
		if (stand_roll < t1) {
			stand_color = pine_color;
		} else if (stand_roll < t2) {
			stand_color = spruce_color;
		} else if (stand_roll < t3) {
			stand_color = birch_color;
		} else if (stand_roll < t4) {
			stand_color = oak_color;
		}
		color = mix(mean_color, mix(stand_color, color, 0.35), 0.7);
		float slope = clamp(best / 0.8, 0.0, 1.0);
		vec2 outward = (p - best_centre) / max(best, 0.001);
		vec3 ground_n = normalize(mix(vec3(0.0, 1.0, 0.0), surface_normal, slope_share));
		vec3 to_camera = normalize(main_camera - world_position);
		ground_n = normalize(mix(ground_n, to_camera, view_share));
		if (scene_on) {
			slope = 0.0;
		}
		vec3 n_world = normalize(ground_n + vec3(outward.x, 0.0, outward.y) * slope * 1.3);
		if (scene_on) {
			// Clumps of leaves break the smooth crown: the light falls in specks.
			vec3 standing = normalize(crown_n + 0.7 * ground_n + vec3(leaves.x, 0.0, leaves.y) * 0.9 * clear);
			n_world = normalize(mix(standing, ground_n, blurred));
		}
		NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	}
	if (satellite_on) {
		float w = satellite_weight(distance(world_position, main_camera)) * satellite.a * satellite_canopy_hue;
		color = mix(color, satellite_hue(color, satellite.rgb), w);
	}
	// Dome shading: bright crown top, dark gaps between crowns.
	float dome = clamp(1.0 - best / 0.8, 0.0, 1.0);
	float shade = mix(0.4, 0.85, sqrt(dome)) * (0.92 + 0.16 * h.x);
	if (scene_on) {
		// Light reaches the tops; the flanks and what lies deep between the crowns stay dark.
		float open_sky = (0.62 + 0.38 * crown_n.y) * exp(-0.75 * max(sunk, 0.0));
		shade = mix(0.95 * open_sky, 0.6, blurred) * (0.92 + 0.16 * h.x);
		// Gaps between the groups go dark, single tall crowns catch the light.
		// From afar both shrink: seen flat they would draw long streaks over the wood.
		float calm = 1.0 - 0.7 * blurred;
		shade *= 1.0 + (0.3 * group + 0.16 * wide + 0.35 * (h.x - 0.5)) * calm;
		shade *= mix(1.0 - 0.45 * calm, 1.0, smoothstep(-0.7, -0.25, group));
		shade *= 1.0 + 0.4 * clear * (leaves.x + 0.5 * leaves.y);
	}
	vec3 albedo = color * shade * brightness * cloud_shadow_factor(world_xz);
	ALBEDO = albedo;
	ROUGHNESS = 0.9;
	SPECULAR = scene_leaf_specular;
	// Baked far sun shadow beyond the real cascades (TASK-234, far_shadow.gdshaderinc).
	vec3 far_receiver = world_position + vec3(0.0, far_shadow_canopy_rise + below_canopy, 0.0);
	float far_amount = far_shadow_amount(far_receiver, -VERTEX.z);
	EMISSION = far_shadow_emission(far_amount, albedo, NORMAL, VIEW, VIEW_MATRIX, 0.9, vec3(0.0));
}
