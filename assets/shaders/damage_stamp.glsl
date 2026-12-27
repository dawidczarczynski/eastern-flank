#[compute]
#version 450

// The stamp pass of the damage field (TASK-238, ADR 0036 decision 7; DamageField): one dispatch
// per stamp over the texels it can reach, each thread reads its texel, applies the stamp and
// writes it back. Runs once per event (and on a rebuild), never per frame. The GDScript reference
// is DamageStamp.apply; tests/unit/test_damage_field.gd checks that the constants below equal it.

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0, rgba8) uniform restrict image2D field;

layout(push_constant, std430) uniform Stamp {
	// x, z of the first texel's corner, world units per texel.
	vec4 frame;
	// Centre x, z, radius, strength.
	vec4 shape;
	// Edge phases a, b; half of a lane (x, z).
	vec4 edge;
	// First texel x, y of the dispatch; kind; texels in x.
	ivec4 rect;
} S;

const float EDGE_A = 0.12;
const float EDGE_B = 0.07;
const float CRATER_SCORCH = 0.7;
const float CRATER_SCORCH_IN = 0.6;
const float CRATER_SCORCH_OUT = 1.6;
const float CRATER_VEG_IN = 0.5;
const float CRATER_VEG_OUT = 1.5;
const float SCORCH_IN = 0.3;
const float SCORCH_VEG = 0.55;
const float SCORCH_VEG_IN = 0.2;
const float BURNT_IN = 0.45;
const float BURNT_VEG = 0.85;
const float BURNT_VEG_IN = 0.3;
const int KIND_CRATER = 0;
const int KIND_SCORCH = 1;
const float LANE_IN = 0.45;
const int KIND_LANE = 3;
const int KIND_BLANK = 4;

// DamageStamp.apply
vec4 stamp_texel(vec2 q, vec4 old) {
	vec2 offset = q - S.shape.xy;
	if (S.rect.z == KIND_BLANK) {
		return vec4(0.0);
	}
	if (S.rect.z == KIND_LANE) {
		vec2 along = S.edge.zw;
		float t = clamp(dot(offset, along) / max(dot(along, along), 1e-12), -1.0, 1.0);
		float beside = length(offset - along * t) / S.shape.z;
		return vec4(old.rgb, max(old.a, S.shape.w * (1.0 - smoothstep(LANE_IN, 1.0, beside))));
	}
	float angle = atan(offset.y, offset.x);
	float edge = 1.0 + EDGE_A * sin(3.0 * angle + S.edge.x) + EDGE_B * sin(5.0 * angle + S.edge.y);
	float d = length(offset) / (S.shape.z * edge);
	float s = S.shape.w;
	vec4 o = old;
	if (S.rect.z == KIND_CRATER) {
		float bowl = d < 1.0 ? (1.0 - d * d) * (1.0 - d * d) : 0.0;
		o.g = old.g + s * bowl;
		o.r = max(old.r, CRATER_SCORCH * (1.0 - smoothstep(CRATER_SCORCH_IN, CRATER_SCORCH_OUT, d)));
		o.b = max(old.b, 1.0 - smoothstep(CRATER_VEG_IN, CRATER_VEG_OUT, d));
	} else if (S.rect.z == KIND_SCORCH) {
		o.r = max(old.r, s * (1.0 - smoothstep(SCORCH_IN, 1.0, d)));
		o.b = max(old.b, SCORCH_VEG * (1.0 - smoothstep(SCORCH_VEG_IN, 1.0, d)));
	} else {
		o.r = max(old.r, s * (1.0 - smoothstep(BURNT_IN, 1.0, d)));
		o.b = max(old.b, BURNT_VEG * (1.0 - smoothstep(BURNT_VEG_IN, 1.0, d)));
	}
	return clamp(o, 0.0, 1.0);
}

void main() {
	ivec2 t = S.rect.xy + ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(field);
	if (int(gl_GlobalInvocationID.x) >= S.rect.w || t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y) {
		return;
	}
	vec2 q = S.frame.xy + (vec2(t) + 0.5) * S.frame.z;
	imageStore(field, t, stamp_texel(q, imageLoad(field, t)));
}
