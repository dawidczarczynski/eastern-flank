// The fade-in of a chunk built after the first frame (TASK-275n, ChunkFade -
// src/presentation/chunk_fade.gd is the GDScript twin; its SHADER_FUNCTIONS is the text below and a
// test compares them). Done in the vertex shader, never by a fragment discard: a `discard` in the
// opaque terrain and building shaders cost every view 0.5-1.1 ms of GPU (the early depth test is
// lost for every pixel, not only the fading ones). A terrain chunk morphs from the coarser surface
// it replaces (its UV: that surface's height and packed normal) to its own; a building no coarser
// LOD drew rises from its base. `f` 0..1 (1: done); the ease keeps the start and the end soft.
#ifndef CHUNK_FADE_INCLUDED
#define CHUNK_FADE_INCLUDED
float chunk_fade_ease(float f) {
	float t = clamp(f, 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

vec3 chunk_fade_normal(float packed) {
	float qx = floor(packed / 2048.0);
	float qz = packed - qx * 2048.0;
	vec2 xz = vec2(qx, qz) / 2047.0 * 2.0 - 1.0;
	return vec3(xz.x, sqrt(max(1.0 - dot(xz, xz), 0.0)), xz.y);
}
#endif
