// The foreground trees in front of a unit in a forest (TASK-365, TreeCutaway -
// src/presentation/tree_cutaway.gd is the GDScript reference and sets the globals): with the camera
// close, a plant that stands between the camera and such a unit and rises over the line of sight to
// its feet is not drawn. Judged once per plant (its foot and height), so no crown is cut in half; on
// its way out it dissolves. Of a full tree a low stump stays: it marks the
// trees that are only out of the view. In the sun's shadow passes the same gap is opened from the
// unit towards the sun, for a share of the trees: patches of light on the unit.
// The globals are registered in project.godot, so they exist before any shader is compiled.
#ifndef TREE_CUTAWAY_INCLUDED
#define TREE_CUTAWAY_INCLUDED

// One per opened unit: its ground point (world) and the strength 0..1 (0: no such unit; the used
// ones come first).
global uniform vec4 tree_cutaway_0;
global uniform vec4 tree_cutaway_1;
global uniform vec4 tree_cutaway_2;
global uniform vec4 tree_cutaway_3;
// World units: half width of the gap at the camera and at the unit, how far behind the unit it
// reaches (crowns that hang over it), the soft edge.
global uniform vec4 tree_cutaway_shape;
// Shift of the dissolve noise (pixels), a new one every frame while a unit is open. Not TIME: with it
// in the fragment shader Godot draws every plant material more often, gap or no gap (TASK-365).
global uniform float tree_cutaway_grain;

// Share of the trees between a unit and the sun that cast no shadow, and how far towards the sun
// (in gap half widths) they are looked for.
const float TREE_CUTAWAY_LIGHT = 0.9;
const float TREE_CUTAWAY_SUN_REACH = 12.0;
// Height of the stump of a hidden tree (gap half widths, 15 m: 0.8 m) and its cut wood.
const float TREE_CUTAWAY_STUMP = 0.053;
const vec3 TREE_CUTAWAY_WOOD = vec3(0.62, 0.45, 0.26);

// `narrow`: half width of the gap at `cam`.
float tree_cutaway_one(vec4 unit, vec3 foot, float height, vec3 cam, float narrow) {
	vec2 way = unit.xz - cam.xz;
	float reach = max(length(way), 1.0e-5);
	vec2 direction = way / reach;
	vec2 offset = foot.xz - cam.xz;
	float along = dot(offset, direction);
	float side = abs(offset.x * direction.y - offset.y * direction.x);
	float t = clamp(along / reach, 0.0, 1.0);
	float soft = tree_cutaway_shape.w;
	float wide = mix(narrow, tree_cutaway_shape.y, t);
	float over = foot.y + height - mix(cam.y, unit.y, t);
	float end = reach + tree_cutaway_shape.z;
	return unit.w
		* (1.0 - smoothstep(wide, wide + soft, side))
		* (1.0 - smoothstep(end, end + soft, along))
		* smoothstep(-soft, 0.0, over);
}

// How much of the plant standing at `foot`, `height` tall, is gone: 0 (drawn) .. 1 (not drawn).
float tree_cutaway(vec3 foot, float height, mat4 main_inv_view, mat4 inv_view, mat4 projection) {
	if (tree_cutaway_0.w <= 0.0) {
		return 0.0;
	}
	if (projection[3][3] > 0.5) {
		// The sun's shadow pass (orthographic): whole trees, each by its own hash (no dissolving).
		float pick = fract(sin(dot(foot.xz, vec2(127.1, 311.7))) * 43758.5453);
		if (pick >= TREE_CUTAWAY_LIGHT) {
			return 0.0;
		}
		vec3 sun = normalize(inv_view[2].xyz) * (tree_cutaway_shape.y * TREE_CUTAWAY_SUN_REACH);
		float lit = tree_cutaway_one(tree_cutaway_0, foot, height, tree_cutaway_0.xyz + sun, tree_cutaway_shape.y);
		if (tree_cutaway_1.w > 0.0) {
			lit = max(lit, tree_cutaway_one(tree_cutaway_1, foot, height, tree_cutaway_1.xyz + sun, tree_cutaway_shape.y));
		}
		if (tree_cutaway_2.w > 0.0) {
			lit = max(lit, tree_cutaway_one(tree_cutaway_2, foot, height, tree_cutaway_2.xyz + sun, tree_cutaway_shape.y));
		}
		if (tree_cutaway_3.w > 0.0) {
			lit = max(lit, tree_cutaway_one(tree_cutaway_3, foot, height, tree_cutaway_3.xyz + sun, tree_cutaway_shape.y));
		}
		return lit > pick / TREE_CUTAWAY_LIGHT ? 1.0 : 0.0;
	}
	vec3 cam = main_inv_view[3].xyz;
	float gone = tree_cutaway_one(tree_cutaway_0, foot, height, cam, tree_cutaway_shape.x);
	if (tree_cutaway_1.w > 0.0) {
		gone = max(gone, tree_cutaway_one(tree_cutaway_1, foot, height, cam, tree_cutaway_shape.x));
	}
	if (tree_cutaway_2.w > 0.0) {
		gone = max(gone, tree_cutaway_one(tree_cutaway_2, foot, height, cam, tree_cutaway_shape.x));
	}
	if (tree_cutaway_3.w > 0.0) {
		gone = max(gone, tree_cutaway_one(tree_cutaway_3, foot, height, cam, tree_cutaway_shape.x));
	}
	return gone;
}

// Whether this pixel of a plant that is `gone` is left out (interleaved gradient noise
// that moves every frame, so the temporal antialiasing turns it into transparency).
bool tree_cutaway_hides(float gone, vec2 pixel) {
	if (gone <= 0.0) {
		return false;
	}
	vec2 p = floor(pixel) + tree_cutaway_grain;
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715)))) < gone;
}
#endif
