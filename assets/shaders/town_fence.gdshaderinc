// Fences and walls of the towns (TASK-274f): one panel mesh for every style (TownFenceMeshes.panel),
// sized and painted by the style of its stretch (TownFenceStyle, uniforms below). The including shader
// says how it is drawn: town_wall.gdshader solid, town_fence.gdshader blended.
//
// UV.x names the part of a vertex: 0 the panel, 1 / 2 the post at its beginning / end, 3 the cap.
// VERTEX: x and z -0.5..0.5 of the part's size, y 0 (foot) .. 1 (top).

#include "res://assets/shaders/town_line.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"

const int MAX_STYLES = 16;
// Walls and posts reach this far into the ground, metres; a cap this far over the wall on each side.
const float FOOT_M = 0.4;
const float CAP_OVER_M = 0.05;
// A post is left out where it is finer than a pixel (1080 lines): this many of its widths away.
const float POST_WIDTHS = 1200.0;

// Height, bottom, thickness, cap (metres).
uniform vec4 style_size[MAX_STYLES];
// Post side and height (metres), pattern (TownFenceStyle.Pattern).
uniform vec4 style_post[MAX_STYLES];
// Boards, wires or bars: from one to the next, their width (metres).
uniform vec4 style_bars[MAX_STYLES];
uniform vec4 style_colour[MAX_STYLES];
uniform vec4 style_second[MAX_STYLES];
uniform vec4 style_post_colour[MAX_STYLES];
uniform float range_m = 300.0;

varying flat int v_style;
varying flat int v_part;
varying vec2 v_at;
varying vec3 v_world;

// The share of a pixel `w` wide at `x` that stripes `width` wide every `pitch` cover: sharp near by,
// their even tint where they are finer than a pixel.
float stripes(float x, float pitch, float width, float w) {
	float d = width / pitch;
	float a = (x - 0.5 * w) / pitch;
	float b = (x + 0.5 * w) / pitch;
	float over = floor(b) * d + min(fract(b), d) - floor(a) * d - min(fract(a), d);
	return clamp(over * pitch / w, 0.0, 1.0);
}

float fence_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 h = fract(sin(vec4(dot(i, vec2(12.99, 78.23)), dot(i + vec2(1.0, 0.0), vec2(12.99, 78.23)),
			dot(i + vec2(0.0, 1.0), vec2(12.99, 78.23)), dot(i + vec2(1.0), vec2(12.99, 78.23)))) * 43758.5);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

// Places the vertex; false: nothing to draw. `far` 0..1: how near the vertex is to its range's end (it
// has faded or sunk there, so the panels that leave it are not torn); `part`, `look` (the style) and
// `at_m` are for the varyings of the same names. Two neighbours share a post: a panel draws the one at
// its beginning, the last one of a stretch both.
bool fence_vertex(int id, vec3 eye, inout vec3 vertex, inout vec3 normal, vec2 uv,
		out vec3 foot_at, out float far, out int part, out int look, out vec2 at_m) {
	vec4 head;
	vec4 steps;
	int style;
	bool stands = town_slice(id, head, steps, style);
	look = clamp(style, 0, MAX_STYLES - 1);
	part = int(uv.x + 0.5);
	at_m = vec2(0.0);
	far = 1.0;
	foot_at = vec3(0.0);
	vec4 size = style_size[look];
	vec4 post = style_post[look];
	int k = id - int(head.z);
	if (part == 3) {
		stands = stands && size.w > 0.0;
	} else if (part > 0) {
		stands = stands && post.x > 0.0 && (part == 1 || k == int(head.w) - 1);
	}
	if (!stands) {
		return false;
	}
	bool panel = part == 0 || part == 3;
	float s = steps.x + float(k) * steps.y;
	float x = panel ? vertex.x * steps.y : ((part == 1 ? -0.5 : 0.5) * steps.y + vertex.x * post.x);
	vec2 dir;
	foot_at = town_point(head, s + x, dir);
	float away = distance(foot_at, eye) / units_per_m;
	far = away / range_m;
	if (far >= 1.0 || (!panel && away > post.x * POST_WIDTHS)) {
		return false;
	}
	float foot = part == 0 && size.y > 0.0 ? size.y : -FOOT_M;
	float top = part == 0 ? size.x : (part == 3 ? size.x + size.w : post.y);
	if (part == 3) {
		foot = size.x;
	}
	float y = mix(foot, top, vertex.y);
	float z = vertex.z * (part == 0 ? size.z : (part == 3 ? size.z + 2.0 * CAP_OVER_M : post.x));
	vec3 right = vec3(-dir.y, 0.0, dir.x);
	vertex = foot_at + right * (z * units_per_m) + vec3(0.0, y * units_per_m, 0.0);
	normal = vec3(dir.x, 0.0, dir.y) * normal.x + vec3(0.0, normal.y, 0.0) + right * normal.z;
	at_m = vec2(s + x + (abs(normal.y) > 0.5 ? 0.0 : z), y);
	return true;
}

// Colour and cover (alpha) of the pixel.
vec4 fence_colour() {
	vec4 size = style_size[v_style];
	int pattern = int(style_post[v_style].z + 0.5);
	vec2 bars = style_bars[v_style].xy;
	vec3 a = style_colour[v_style].rgb;
	vec3 b = style_second[v_style].rgb;
	vec2 w = max(fwidth(v_at), vec2(0.001));
	float dirt = mix(0.72, 1.0, smoothstep(-0.05, 0.35, v_at.y));
	if (v_part == 1 || v_part == 2) {
		// (posts of brick show their courses)
		float course = pattern == 1 ? stripes(v_at.y, 0.075, 0.012, w.y) : 0.0;
		return vec4(mix(style_post_colour[v_style].rgb, b, course) * dirt, 1.0);
	}
	if (v_part == 3) {
		return vec4(b, 1.0);
	}
	float stain = 0.88 + 0.24 * fence_noise(v_at * vec2(0.55, 1.4));
	if (pattern == 0) {
		return vec4(a * stain * dirt, 1.0);
	}
	if (pattern == 1) {
		// Bricks 25 x 7.5 cm with their joints, every second course half a brick on.
		float course = floor(v_at.y / 0.075);
		float joint = max(stripes(v_at.y, 0.075, 0.012, w.y),
				stripes(v_at.x + mod(course, 2.0) * 0.125 * step(w.y, 0.04), 0.25, 0.012, w.x));
		return vec4(mix(a * stain, b, joint) * dirt, 1.0);
	}
	if (pattern == 2) {
		// Slabs half a metre high, their joints in shadow.
		float joint = stripes(v_at.y, 0.5, 0.025, w.y);
		return vec4(mix(a * stain, b * 0.55, joint) * dirt, 1.0);
	}
	if (pattern == 3) {
		// Boards with pointed tops on two rails.
		float board = stripes(v_at.x, bars.x, bars.y, w.x);
		float tip = abs(fract(v_at.x / bars.x) - 0.5 * bars.y / bars.x) * bars.x;
		float top = size.x - tip * step(w.x, 0.05) * 1.2;
		board *= clamp((top - v_at.y) / w.y + 0.5, 0.0, 1.0);
		float rail = max(clamp((0.04 - abs(v_at.y - 0.3)) / w.y + 0.5, 0.0, 1.0) * min(1.0, 0.08 / w.y),
				clamp((0.04 - abs(v_at.y - size.x + 0.25)) / w.y + 0.5, 0.0, 1.0) * min(1.0, 0.08 / w.y));
		return vec4(mix(b, a * stain, board), max(board, rail));
	}
	if (pattern == 4) {
		// A mesh of diagonal wires and a tension wire at the top.
		float m = max(stripes(v_at.x + v_at.y, bars.x, bars.y, w.x + w.y), stripes(v_at.x - v_at.y, bars.x, bars.y, w.x + w.y));
		float top = clamp((0.015 - abs(v_at.y - size.x + 0.02)) / w.y + 0.5, 0.0, 1.0) * min(1.0, 0.03 / w.y);
		return vec4(a, max(m, top));
	}
	if (pattern == 5) {
		// Upright bars between cross bars.
		float bar = max(stripes(v_at.x, bars.x, bars.y, w.x), stripes(v_at.y - size.x + 0.04, 0.38, 0.045, w.y));
		return vec4(a, bar);
	}
	// Leaves: clumps of two greens, darker inside.
	float clump = fence_noise(v_at * 5.0) * 0.6 + fence_noise(v_at * 17.0) * 0.4;
	clump = mix(clump, 0.5, smoothstep(0.05, 0.2, max(w.x, w.y)));
	return vec4(mix(a * 0.6, b, clump) * mix(0.7, 1.05, clamp(v_at.y / size.x, 0.0, 1.0)), 1.0);
}
