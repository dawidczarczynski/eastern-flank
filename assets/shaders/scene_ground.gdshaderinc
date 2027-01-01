// The ground's colours with the battle look (TASK-317c, SceneLook, data/visuals/scene_look.tres):
// one function over the finished albedo of everything that is ground – terrain, land to the
// horizon, roads, grass, crops, herbs – so near and far, baked and live ground stay one picture.
// Bright ground is darkened most (the walls stay the brightest thing), yellow is pulled towards
// dark green or brown earth, and soft tones wander over 20 to 170 m. The globals are registered in
// project.godot with scene_ground_tone.w = 0 (LOW: the colour comes back as it is); SceneLook sets
// them. SceneLook.ground_tone is the GDScript twin without the noise.

#ifndef SCENE_GROUND_INC
#define SCENE_GROUND_INC
// x gain, y luminance at which the gain has halved, z share of the ground's own hue kept,
// w on (0 or 1).
global uniform vec4 scene_ground_tone;
// rgb: the green the ground is pulled to (linear, any brightness), w: swing of the soft tones.
global uniform vec4 scene_ground_green;
// rgb: the brown earth, w: metres per world unit.
global uniform vec4 scene_ground_earth;

// Field parcels (TASK-350): x gain, y luminance at which it has halved, z share of the crop's own
// hue, so that one field differs from the next.
global uniform vec4 scene_crop_tone;

// Streets: x factor of asphalt, y of paving, z strength of the wear (0: off), w width of the dirt
// along the kerbs (metres).
global uniform vec4 scene_street;

const vec3 SCENE_LUMA = vec3(0.2126, 0.7152, 0.0722);

float scene_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Value noise in -1 .. 1.
float scene_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(scene_hash(i), scene_hash(i + vec2(1.0, 0.0)), f.x),
			mix(scene_hash(i + vec2(0.0, 1.0)), scene_hash(i + vec2(1.0, 1.0)), f.x), f.y) * 2.0 - 1.0;
}

// `soft` -1 .. 1: the soft tone at the point (scene_soft; 0 for the mean colour).
// `crop` 0 .. 1: how much of the ground is a field parcel (scene_crop_tone).
vec3 scene_ground_colour(vec3 albedo, float soft, float crop) {
	vec3 tone = mix(scene_ground_tone.xyz, scene_crop_tone.xyz, crop);
	float lum = max(dot(albedo, SCENE_LUMA), 1e-4);
	vec3 hue = albedo / lum;
	// Grey (paving, asphalt) stays grey; yellow and orange ground is pulled.
	float chroma = max(albedo.r, max(albedo.g, albedo.b)) - min(albedo.r, min(albedo.g, albedo.b));
	float pull = smoothstep(0.15, 0.6, chroma / lum) * (1.0 - tone.z);
	float green = clamp(0.5 + (albedo.g - albedo.r) / lum * 1.6 + 0.35 * soft, 0.0, 1.0);
	vec3 target = mix(scene_ground_earth.rgb, scene_ground_green.rgb, green);
	target /= max(dot(target, SCENE_LUMA), 1e-4);
	hue = mix(hue, target, pull);
	float gain = tone.x / (1.0 + lum / tone.y);
	return hue * lum * gain * (1.0 + scene_ground_green.w * soft);
}

// The soft tone at `xz` (world units) for a pixel `foot_m` metres wide: three octaves whose
// periods share no common multiple, each turned by its own angle, read at a point another noise
// moves (ground variant B of TASK-317a): no lattice, no tile.
float scene_soft(vec2 xz, float foot_m) {
	vec2 p = xz * scene_ground_earth.w;
	vec2 q = p + vec2(scene_noise(p / 113.0), scene_noise(p / 113.0 + 41.3)) * 60.0;
	float wide = scene_noise(mat2(vec2(0.891, 0.454), vec2(-0.454, 0.891)) * q / 173.0);
	float mid = scene_noise(mat2(vec2(0.407, 0.914), vec2(-0.914, 0.407)) * q / 67.0);
	float fine = 0.0;
	if (foot_m < 12.0) {
		fine = scene_noise(mat2(vec2(-0.669, 0.743), vec2(-0.743, -0.669)) * q / 23.0) * (1.0 - smoothstep(6.0, 12.0, foot_m));
	}
	return clamp(0.5 * wide + 0.35 * mid + 0.3 * fine, -1.0, 1.0);
}

vec3 scene_field_ground(vec3 albedo, vec2 xz, float foot_m, float crop) {
	if (scene_ground_tone.w < 0.5) {
		return albedo;
	}
	return scene_ground_colour(albedo, scene_soft(xz, foot_m), crop);
}

vec3 scene_ground(vec3 albedo, vec2 xz, float foot_m) {
	return scene_field_ground(albedo, xz, foot_m, 0.0);
}
#endif
