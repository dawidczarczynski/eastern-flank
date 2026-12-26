shader_type spatial;
render_mode cull_back, shadows_disabled;
// Railway track (TASK-219b, RailwayMesh / Railways): one ribbon per chunk with the ballast bed,
// sleepers and rails painted in metres, the slopes of cuttings, and the dark and (in a cutting) the wall of
// tunnel portals.
// Per vertex UV = (metres along, metres across), CUSTOM0 = (unit vector across x, z, depth under
// the terrain in metres, distance of each track from the centre line), CUSTOM1 = (left and right
// edge of the cutting, half bed width, code = class + 8 * part), COLOR = earth colour of a slope, alpha =
// the ground's rise along the track (0.5 + rise).
//
// A cutting is not carved into the terrain: the part of the ribbon that lies `below` the ground is
// drawn at the depth where the view ray enters the ground (`vertex`), so it covers the terrain and
// still hides behind whatever stands on it; a fragment whose ray enters beyond the cutting's edge
// is behind that edge and not drawn (`fragment`).

#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/scene_ground.gdshaderinc"
#include "res://assets/shaders/building_flatten.gdshaderinc"
#include "res://assets/shaders/macro_ground.gdshaderinc"

uniform sampler2DArray albedo_height : source_color, filter_linear_mipmap, repeat_enable;
uniform float layer_repeat[6];
// The embankments' grass (RoadStructures.bank_material) and its tile, metres.
uniform sampler2D earth_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform float earth_tile_m = 6.0;
uniform vec3 earth_mean = vec3(0.22);
// The rim of a cutting runs out into the ground over this width.
uniform float rim_fade_m = 1.8;
uniform float units_per_m = 0.0069;
// Per class (RailStyles, RailStyle.Kind): gauge, sleeper length, ballast width; surface 0 ballast,
// 1 paved, 2 grass.
uniform float gauge_m[8];
uniform float sleeper_m[8];
uniform float ballast_m[8];
uniform int surface[8];
uniform float sleeper_pitch_m = 0.6;
uniform float sleeper_width_m = 0.26;
uniform float rail_head_m = 0.07;
uniform vec3 ballast_colour : source_color = vec3(0.5);
uniform vec3 sleeper_colour : source_color = vec3(0.6);
uniform vec3 rail_side_colour : source_color = vec3(0.3);
uniform vec3 rail_head_colour : source_color = vec3(0.75);
uniform vec3 paved_colour : source_color = vec3(0.4);
uniform vec3 grass_colour : source_color = vec3(0.4);
uniform vec3 concrete_colour : source_color = vec3(0.6);
uniform float min_px = 1.5;
// Depth pull towards the camera as road.gdshader, a little less: a road lies over the rails.
uniform float pull_base = 0.0025;
uniform float pull_per_distance = 0.0036;

varying vec3 world_pos;
varying vec2 track_m;
varying float below_m;
varying float offset_m;
varying vec2 cut_m;
varying float half_m;
varying flat int code;
varying vec2 side_xz;
varying float ground_rise;

const int GRAVEL = 4;

// How fast a ray towards the camera (unit vector) climbs out of the ground, which itself rises or
// falls along the track: behind a crest it takes longer than over level ground.
float climb(vec3 to_camera, vec2 side, float rise) {
	return max(to_camera.y - dot(to_camera.xz, vec2(side.y, -side.x)) * rise, 0.06);
}

void vertex() {
	VERTEX.y += building_flatten_delta((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz);
	code = int(CUSTOM1.w + 0.5);
	track_m = UV;
	below_m = CUSTOM0.z;
	offset_m = CUSTOM0.w;
	cut_m = CUSTOM1.xy;
	half_m = CUSTOM1.z;
	side_xz = CUSTOM0.xy;
	ground_rise = COLOR.a - 0.5;
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float pixels_per_unit = PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y * 0.5 / max(-view.z, 0.01);
	if (code < 8) {
		// Never narrower than min_px on screen (a 6 m bed is below a pixel zoomed out).
		float widen = max(1.0, 0.5 * min_px / pixels_per_unit / max(half_m * units_per_m, 0.00001));
		VERTEX.xz += CUSTOM0.xy * UV.y * units_per_m * (widen - 1.0);
	}
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Up the view ray to the ground over a cutting, then the pull: the same place on screen.
	vec3 to_camera = CAMERA_POSITION_WORLD - world_pos;
	float dist = max(length(to_camera), 0.001);
	float ahead = below_m * units_per_m / climb(to_camera / dist, side_xz, ground_rise) + pull_base + pull_per_distance * dist;
	vec4 pulled = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	pulled.xyz *= 1.0 - min(ahead / dist, 0.8);
	POSITION = PROJECTION_MATRIX * pulled;
}

float hash21(vec2 p) {
	// Wrapped: kilometres from the origin the products below would run out of float precision.
	p = mod(p, 251.0);
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
			mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Uneven edge of a slope, -0.5..0.5: two octaves turned off the axes, so no comb shows along a line.
float ragged_rim(vec2 m_xz) {
	vec2 turned = vec2(0.8 * m_xz.x - 0.6 * m_xz.y, 0.6 * m_xz.x + 0.8 * m_xz.y);
	return 0.6 * vnoise(turned * 0.35) + 0.4 * vnoise(turned.yx * 1.1) - 0.5;
}

// Share of a pixel `aa` metres wide covered by the band |d| < w (also when it is thinner than one).
float band(float d, float w, float aa) {
	return clamp((w - abs(d)) / aa + 0.5, 0.0, 1.0) * min(1.0, 2.0 * w / aa);
}

void fragment() {
	int kind = code % 8;
	int part = code / 8;
	vec2 xz = world_pos.xz;
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - world_pos);
	float lip_alpha = 1.0;
	if (below_m > 0.02) {
		// Where the ray enters the ground, metres across: outside the cutting = behind its edge.
		float entry = track_m.y + dot(view_dir.xz, side_xz) / climb(view_dir, side_xz, ground_rise) * below_m;
		float lip = min(entry - cut_m.x, cut_m.y - entry);
		if (lip < -0.05) {
			discard;
		}
		// The near rim is no knife edge either (a shallow cutting has less room for it).
		lip_alpha = smoothstep(0.0, clamp(below_m * 0.6, 0.05, 0.9), lip + ragged_rim(xz / units_per_m) * 0.3);
	}
	float alpha = 1.0;
	vec3 colour;
	float rough = 1.0;
	float shine = 0.0;
	if (part == 2) {
		colour = vec3(0.012);
	} else if (part == 3) {
		// The front of a tunnel in a cutting.
		colour = concrete_colour * (0.85 + 0.3 * vnoise(vec2(track_m.y, world_pos.y / units_per_m) * 1.4));
	} else if (part == 1) {
		colour = texture(earth_albedo, xz / units_per_m / earth_tile_m).rgb * COLOR.rgb;
		// Less sky reaches the foot of a slope.
		colour *= mix(1.0, 0.62, clamp(below_m / 4.0, 0.0, 1.0));
		// Patches of dry and lush grass; the terrain's own texture has them too.
		colour *= 0.72 + 0.56 * vnoise(xz / units_per_m * 0.22) * (0.7 + 0.6 * vnoise(xz / units_per_m * 1.3));
		float a = abs(track_m.y);
		float edge = track_m.y < 0.0 ? -cut_m.x : cut_m.y;
		// From the rim down: the colour of the ground beside it, then the grass of the slope.
		float rim = edge - a;
		vec3 ground = macro_ground(
				xz, dFdx(xz), dFdy(xz), length(CAMERA_POSITION_WORLD - world_pos), COLOR.rgb * earth_mean);
		float ragged = ragged_rim(xz / units_per_m);
		colour = mix(ground, colour, smoothstep(0.3, 4.0, rim + ragged * 1.5));
		float fade = clamp(0.6 * (edge - half_m), 0.05, rim_fade_m);
		alpha = smoothstep(0.0, fade, rim + ragged * 0.5 * fade);
	} else {
		vec2 m_xz = xz / units_per_m;
		float across = track_m.y;
		float along = track_m.x;
		// Distance from the nearer track's centre line.
		float d = offset_m > 0.0 ? across - sign(across) * offset_m : across;
		float aa = max(fwidth(across), 0.002);
		float ab = max(fwidth(along), 0.002);
		float grain = dot(texture(albedo_height, vec3(xz / layer_repeat[GRAVEL] * 2.3, float(GRAVEL))).rgb, vec3(0.3333));
		float a = abs(across);
		float ragged = (vnoise(m_xz * 1.7) - 0.5) * 0.5 + (vnoise(m_xz * 6.0) - 0.5) * 0.25;
		float crown = ballast_m[kind] * 0.5 + offset_m;
		if (surface[kind] == 2) {
			// Dismantled: the old bed under grass, a paler strip.
			colour = grass_colour * clamp(grain / 0.35, 0.6, 1.4) * (0.85 + 0.3 * vnoise(m_xz * 0.8));
			alpha = 0.75 * (1.0 - smoothstep(crown - 1.4, crown, a + ragged * 1.5));
		} else {
			bool paved = surface[kind] == 1;
			vec3 bed = paved ? paved_colour * (0.9 + 0.2 * vnoise(m_xz * 2.0))
					: ballast_colour * clamp(grain / 0.33, 0.45, 1.7);
			if (!paved) {
				// Oil and brake dust between the rails, the ballast's shoulder falling away.
				bed *= mix(1.0, 0.78, band(d, gauge_m[kind] * 0.5, 0.5));
				bed *= 1.0 - 0.22 * smoothstep(crown - 0.7, crown, a);
				float n = along / sleeper_pitch_m;
				float cell = floor(n);
				float f = (n - cell - 0.5) * sleeper_pitch_m;
				float shade = 0.85 + 0.3 * hash21(vec2(cell, 7.0));
				float s = band(f, sleeper_width_m * 0.5, ab);
				// Far away the sleepers are their share of the pitch.
				s = mix(s, sleeper_width_m / sleeper_pitch_m, smoothstep(0.35, 0.8, ab / sleeper_pitch_m));
				s *= band(d, sleeper_m[kind] * 0.5, aa);
				bed = mix(bed, sleeper_colour * shade, s * 0.85);
			}
			float r = abs(d) - (gauge_m[kind] + rail_head_m) * 0.5;
			// The foot and web show rusty beside the head.
			bed = mix(bed, rail_side_colour, band(r, rail_head_m * 1.1, aa) * (paved ? 0.4 : 0.6));
			// At least a third of a pixel, or the rails vanish between the sleepers.
			float head = band(r, max(rail_head_m * 0.5, min(0.17 * aa, 0.12)), aa);
			bed = mix(bed, rail_head_colour, head);
			shine = head;
			rough = mix(1.0, 0.32, head);
			colour = bed;
			// The ballast ends ragged; a main line's shoulder is thinner gravel going over to earth.
			float edge = max(half_m, crown);
			float outer = smoothstep(crown - 0.15, crown + 0.25, a + ragged);
			vec3 path = mix(ballast_colour * 0.8, grass_colour, 0.45) * clamp(grain / 0.35, 0.6, 1.4);
			colour = mix(colour, path, paved ? 0.0 : outer * step(crown + 0.1, half_m));
			alpha = 1.0 - smoothstep(edge - (paved ? 0.1 : 0.55), edge, a + ragged * (paved ? 0.0 : 0.7));
		}
	}
	ALBEDO = scene_ground(colour, xz, 10.0) * cloud_shadow_factor(xz);
	ROUGHNESS = rough;
	SPECULAR = 0.5 * shine;
	ALPHA = alpha * lip_alpha;
}
