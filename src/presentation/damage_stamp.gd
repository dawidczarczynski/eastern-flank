class_name DamageStamp
extends RefCounted
## One stamp of the damage field (TASK-238, ADR 0036 decision 7) and the pure texel function the
## GPU stamp pass (assets/shaders/damage_stamp.glsl) runs: the GDScript reference, tested on a
## fixture; the GLSL twin carries the same constants (tests/unit/test_damage_field.gd checks them).
##
## A stamp is a Dictionary {kind, center: Vector2 (world x, z), radius, strength, seed}. The field
## texel holds four bytes: R scorch (0..1), G crater depth (share of DamageField.DEPTH_MAX, adds
## up), B vegetation destroyed / burnt (per-item thresholds read it), A ground run over by vehicles
## (grass and crops lie flat there; battle look only, read where damage_on is 2). The edge of a
## stamp is not a circle: its radius wobbles with the angle by
## two harmonics whose phases come from the seed.
## Vegetation reads B per item (item_state): an item burns where B is above its own threshold and
## is gone where B is above a higher one, so a burnt patch has no hard circular edge.

## LANE: ground a vehicle drove over (TASK-317f, battle look): only channel A, a strip instead of a
## disc (`along` = half the strip as a vector). BLANK clears the whole field once
## (DamageField.lanes).
enum Kind { CRATER, SCORCH, BURNT, LANE, BLANK }

## Edge wobble: radius x (1 + EDGE_A sin(3 angle + a) + EDGE_B sin(5 angle + b)).
const EDGE_A := 0.12
const EDGE_B := 0.07
## Crater: bowl depth = CRATER_DEPTH_SHARE x radius (world units); a scorched ring out to
## CRATER_SCORCH_OUT radii, vegetation gone to CRATER_VEG_OUT radii (soft from CRATER_VEG_IN).
const CRATER_DEPTH_SHARE := 0.12
const CRATER_SCORCH := 0.7
const CRATER_SCORCH_IN := 0.6
const CRATER_SCORCH_OUT := 1.6
const CRATER_VEG_IN := 0.5
const CRATER_VEG_OUT := 1.5
## Scorch: black from SCORCH_IN radii fading out at the radius; vegetation burnt up to SCORCH_VEG.
const SCORCH_IN := 0.3
const SCORCH_VEG := 0.55
const SCORCH_VEG_IN := 0.2
## Burnt ground around a wreck: black to BURNT_IN radii; vegetation strength BURNT_VEG from
## BURNT_VEG_IN radii.
const BURNT_IN := 0.45
const BURNT_VEG := 0.85
const BURNT_VEG_IN := 0.3
## A lane: flat to LANE_IN of its half width; the half width reaches LANE_MARGIN_M beyond the
## tracks, or a lane across the 4 m texels would have gaps.
const LANE_IN := 0.45
const LANE_MARGIN_M := 2.0
## Stamp strengths by mark (R for scorch and burnt; G share for a crater comes from its depth).
const IMPACT_SCORCH_STRENGTH := 0.75
const DEATH_SCORCH_STRENGTH := 0.85
const BURNT_STRENGTH := 1.0
## Per-item thresholds of B: burnt from mix(BURN_LO, BURN_HI, h), gone from mix(REMOVE_LO,
## REMOVE_HI, h), h the item's own hash (item_threshold).
const BURN_LO := 0.06
const BURN_HI := 0.45
const REMOVE_LO := 0.5
const REMOVE_HI := 0.98
## Salt of the per-item hash (forest_tile_seed(ITEM_SEED, cell, ITEM_SALT)).
const ITEM_SEED := 23801
const ITEM_SALT := 0x5A3D
## Value factor of a burnt plant (multiplies the value / brightness of its colour).
const BURNT_VALUE := 0.12
## Item states.
const INTACT := 0
const BURNT := 1
const REMOVED := 2


## A stamp of `kind` at world `center` (x, z).
static func make(
	kind: Kind, center: Vector2, radius: float, strength: float, seed: int
) -> Dictionary:
	return {
		"kind": kind,
		"center": center,
		"radius": radius,
		"strength": strength,
		"seed": seed & 0xFFFFFF,
	}


## The stamp of the lane a vehicle `width` wide flattened between two world points (x, z).
static func lane(from: Vector2, to: Vector2, width: float) -> Dictionary:
	var radius := width * 0.5 + MapScale.to_units(LANE_MARGIN_M)
	var stamp := make(Kind.LANE, (from + to) * 0.5, radius, 1.0, 0)
	stamp["along"] = (to - from) * 0.5
	return stamp


## The stamp of a GroundMarks round mark (crater, scorch, burnt); {} for other kinds (tracks).
## `depth_max` is the field's DEPTH_MAX (world units) the crater's depth is a share of.
static func from_mark(mark: Dictionary, depth_max: float) -> Dictionary:
	var center3: Vector3 = mark["center"]
	var center := Vector2(center3.x, center3.z)
	var radius: float = float(mark["width"]) * 0.5
	var seed := hash([center.x, center.y, radius, String(mark["kind"])])
	match mark["kind"]:
		GroundMarks.KIND_CRATER:
			var depth := CRATER_DEPTH_SHARE * radius
			return make(Kind.CRATER, center, radius, depth / depth_max, seed)
		GroundMarks.KIND_SCORCH:
			var strong := radius >= GroundMarks.death_scorch_radius() * 0.99
			var strength := DEATH_SCORCH_STRENGTH if strong else IMPACT_SCORCH_STRENGTH
			return make(Kind.SCORCH, center, radius, strength, seed)
		GroundMarks.KIND_BURNT:
			return make(Kind.BURNT, center, radius, BURNT_STRENGTH, seed)
	return {}


## Whether a GroundMarks kind goes into the damage field (the rest stay decals).
static func is_field_kind(kind: StringName) -> bool:
	return kind in [GroundMarks.KIND_CRATER, GroundMarks.KIND_SCORCH, GroundMarks.KIND_BURNT]


## The two edge phases (radians) of a seed.
static func edge_phases(seed: int) -> Vector2:
	return Vector2(float(seed & 1023) / 1024.0 * TAU, float((seed >> 10) & 1023) / 1024.0 * TAU)


## How far the stamp reaches, in radii (before the edge wobble).
static func reach_share(kind: int) -> float:
	return CRATER_SCORCH_OUT if kind == Kind.CRATER else 1.0


## World radius beyond which the stamp changes nothing.
static func bound_radius(stamp: Dictionary) -> float:
	if stamp["kind"] == Kind.LANE:
		return float(stamp["radius"]) + (stamp["along"] as Vector2).length()
	return float(stamp["radius"]) * reach_share(stamp["kind"]) * (1.0 + EDGE_A + EDGE_B)


## The texel value after the stamp at world point `q` (the texel centre); `old` and the result
## are RGBA floats 0..1 (before quantisation to bytes). The GLSL twin is stamp_texel in
## damage_stamp.glsl.
static func apply(stamp: Dictionary, q: Vector2, old: Vector4) -> Vector4:
	var center: Vector2 = stamp["center"]
	var offset := q - center
	if stamp["kind"] == Kind.BLANK:
		return Vector4.ZERO
	if stamp["kind"] == Kind.LANE:
		var along: Vector2 = stamp["along"]
		var t := clampf(offset.dot(along) / maxf(along.length_squared(), 1e-12), -1.0, 1.0)
		var beside := (offset - along * t).length() / float(stamp["radius"])
		var flat := float(stamp["strength"]) * (1.0 - smoothstep(LANE_IN, 1.0, beside))
		return Vector4(old.x, old.y, old.z, maxf(old.w, flat))
	var phases := edge_phases(stamp["seed"])
	var angle := atan2(offset.y, offset.x)
	var edge := 1.0 + EDGE_A * sin(3.0 * angle + phases.x) + EDGE_B * sin(5.0 * angle + phases.y)
	var d := offset.length() / (float(stamp["radius"]) * edge)
	var s: float = stamp["strength"]
	var out := old
	match int(stamp["kind"]):
		Kind.CRATER:
			var bowl := 0.0
			if d < 1.0:
				bowl = (1.0 - d * d) * (1.0 - d * d)
			out.y = old.y + s * bowl
			out.x = maxf(
				old.x, CRATER_SCORCH * (1.0 - smoothstep(CRATER_SCORCH_IN, CRATER_SCORCH_OUT, d))
			)
			out.z = maxf(old.z, 1.0 - smoothstep(CRATER_VEG_IN, CRATER_VEG_OUT, d))
		Kind.SCORCH:
			out.x = maxf(old.x, s * (1.0 - smoothstep(SCORCH_IN, 1.0, d)))
			out.z = maxf(old.z, SCORCH_VEG * (1.0 - smoothstep(SCORCH_VEG_IN, 1.0, d)))
		_:
			out.x = maxf(old.x, s * (1.0 - smoothstep(BURNT_IN, 1.0, d)))
			out.z = maxf(old.z, BURNT_VEG * (1.0 - smoothstep(BURNT_VEG_IN, 1.0, d)))
	return out


## A texel's bytes from floats (unorm8 rounding, as imageStore does).
static func quantize(v: Vector4) -> Vector4i:
	return Vector4i(
		roundi(clampf(v.x, 0.0, 1.0) * 255.0),
		roundi(clampf(v.y, 0.0, 1.0) * 255.0),
		roundi(clampf(v.z, 0.0, 1.0) * 255.0),
		roundi(clampf(v.w, 0.0, 1.0) * 255.0)
	)


## The per-item hash h (0..1) of an item in `cell` of its layer's grid (damage_item_threshold).
static func item_threshold(cell: Vector2i) -> float:
	return VegetationHash.unit(VegetationHash.cell_hash(ITEM_SEED, cell, ITEM_SALT), 0)


## An item's state for vegetation damage `b` (channel B, 0..1) and its hash `h`:
## INTACT, BURNT or REMOVED (damage_item_state).
static func item_state(b: float, h: float) -> int:
	if b >= lerpf(REMOVE_LO, REMOVE_HI, h):
		return REMOVED
	if b >= lerpf(BURN_LO, BURN_HI, h):
		return BURNT
	return INTACT
