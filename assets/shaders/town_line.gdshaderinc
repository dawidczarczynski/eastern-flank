// The stretches of RoadFurnitureTexture for things that run on along a line (TASK-274f): fences,
// walls and pipes. An instance reads its stretch from a table behind them and every
// vertex takes its own point of the line, so that a panel bends and climbs with
// the ground and meets the next one without a gap. TownFenceItems is the GDScript twin.

uniform sampler2D data : filter_nearest, repeat_disable;
uniform int slice_count = 0;
// The first texel of the table with the stretch of every instance (TownFenceItems.with_table).
uniform int table_at = 0;
uniform float units_per_m = 1.0;

const int TOWN_HEADER_TEXELS = 4;
const int TOWN_WIDTH = 256;

vec4 town_fetch(int i) {
	return texelFetch(data, ivec2(i % TOWN_WIDTH, i / TOWN_WIDTH), 0);
}

// Header texel 0 (first vertex, vertices, first instance, instances), 1 (first item's middle and step
// in metres) and the param of the stretch of instance `id`; false: nothing stands.
bool town_slice(int id, out vec4 head, out vec4 steps, out int param) {
	int lo = int(town_fetch(table_at + id / 4)[id % 4] + 0.5);
	head = town_fetch(TOWN_HEADER_TEXELS * lo);
	steps = town_fetch(TOWN_HEADER_TEXELS * lo + 1);
	param = int(town_fetch(TOWN_HEADER_TEXELS * lo + 2).x + 0.5);
	int k = id - int(head.z);
	return slice_count > 0 && k >= 0 && k < int(head.w);
}

// The point of the line `s` metres along (world units, on the ground) and its direction; beyond the
// line's ends it goes straight on.
vec3 town_point(vec4 head, float s, out vec2 dir) {
	int base = TOWN_HEADER_TEXELS * slice_count + int(head.x);
	int n = int(head.y);
	float d = clamp(s, town_fetch(base).z, town_fetch(base + n - 1).z);
	int lo = 0;
	int hi = max(n - 2, 0);
	while (lo < hi) {
		int mid = (lo + hi + 1) >> 1;
		if (town_fetch(base + mid).z <= d) {
			lo = mid;
		} else {
			hi = mid - 1;
		}
	}
	vec4 a = town_fetch(base + lo);
	vec4 b = town_fetch(base + min(lo + 1, n - 1));
	float t = clamp((d - a.z) / max(b.z - a.z, 1.0e-4), 0.0, 1.0);
	dir = b.xy - a.xy;
	dir = dir / max(length(dir), 1.0e-9);
	vec2 p = mix(a.xy, b.xy, t) + dir * (s - d) * units_per_m;
	return vec3(p.x, mix(a.w, b.w, t), p.y);
}
