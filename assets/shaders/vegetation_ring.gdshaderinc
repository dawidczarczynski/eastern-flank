// The edge of a near vegetation ring (TASK-249): the GLSL twin of VegetationRing
// (src/presentation/vegetation_ring.gd; tests/unit/test_vegetation_ring.gd checks the constant and
// fixed values of the reference). A plant sinks into the ground over a band around the camera and
// its colour blends into the terrain's; a low-frequency value noise moves the band per point.
// `ring` = (from, to, noise, wavelength), metres (VegetationRing.uniform). The caller includes
// vegetation_hash.gdshaderinc first (directly, or through shrub_rules.gdshaderinc). Change both
// together.

const uint RING_NOISE_SALT = 31305u; // 0x7A49

// VegetationRing.shift_m
float veg_ring_shift(uint seed_value, vec2 p_m, vec4 ring) {
	if (ring.z <= 0.0) {
		return 0.0;
	}
	return (veg_value_noise(seed_value, p_m, ring.w, RING_NOISE_SALT) - 0.5) * 2.0 * ring.z;
}

// VegetationRing.height_factor
float veg_ring_height(uint seed_value, float distance_m, vec2 p_m, vec4 ring) {
	if (distance_m <= ring.x - ring.z) {
		return 1.0;
	}
	float s = veg_ring_shift(seed_value, p_m, ring);
	return 1.0 - smoothstep(ring.x + s, ring.y + s, distance_m);
}
