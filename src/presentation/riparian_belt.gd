class_name RiparianBelt
extends RefCounted
## The rules of the riparian belt (TASK-223g, ADR 0034 decision 4): the strip of willows, alders,
## hazel scrub and reeds along the water of a WaterNetwork. VegetationMasks paints it into the
## habitat texture (RIPARIAN_* codes) with these numbers, the shrub and grass rules read the codes;
## this class holds only what is decided here: how wide the belt is and which zone a point of it is
## in. Pure and static (worker-safe); metres throughout.
##
## Width (metres beyond the water's edge, `width_m`): a stream 5-10 m, a river 15-40 m (by the water
## width, +-15 % by a slow noise), a lake or pond 10-25 m; a ditch has none; a canal is a stream.
## A belt runs half as wide where the land cover is FIELD (`FIELD_FACTOR`) and not at all over
## built-up land (the texel is keep-off there). Zones by the share of the belt's width from the
## water: NEAR (willows, reeds), MID (alders, willows), OUTER (hazel scrub, alder).
## The belt's outer edge is also a margin field (VegetationMasks) that ends the fields smoothly.

enum Kind { NONE, STREAM, RIVER, LAKE }
enum Zone { NONE, OUTER, MID, NEAR }

const STREAM_M := Vector2(5.0, 10.0)
const RIVER_M := Vector2(15.0, 40.0)
const LAKE_M := Vector2(14.0, 30.0)
## Water width (m) up to which a river has the narrowest belt and from which the widest.
const RIVER_WIDTH_FROM_M := 5.0
const RIVER_WIDTH_TO_M := 40.0
## +- share of a river's width-driven belt the noise moves it.
const RIVER_NOISE_SPAN := 0.15
const FIELD_FACTOR := 0.5
## Lake shores keep most of their belt where the land is field (the gallery of alder and willow).
const FIELD_FACTOR_LAKE := 0.8
## A field ends on a noise-jittered line 0 .. FIELD_JITTER_M beyond the belt's outer edge (the
## terrain shader's `belt_jitter_m`), the noise's wavelength in metres.
const FIELD_JITTER_M := 5.0
const FIELD_JITTER_WAVELENGTH_M := 28.0
## The zones' outer limits as a share of the belt's width.
const NEAR_TO := 0.3
const MID_TO := 0.7
## The water-side zone is at least this wide (a habitat texel, VegetationMasks.TEXEL_M): the first
## texel beyond a narrow stream is always NEAR, so its willows and reeds line the bank.
const NEAR_MIN_M := 4.0
const NOISE_WAVELENGTH_M := 150.0
const NOISE_SEED := 0x5B1D
const NOISE_SALT := 0x5B10
## Water of a river area (a wide river drawn as a polygon) counts as a river this wide.
const AREA_WIDTH_M := 25.0


## The belt kind of a WaterNetwork reach class (WaterGeometry.ReachClass).
static func kind_of_reach(reach_class: int) -> Kind:
	match reach_class:
		WaterGeometry.ReachClass.DITCH:
			return Kind.NONE
		WaterGeometry.ReachClass.RIVER:
			return Kind.RIVER
	return Kind.STREAM


## The slow noise (0..1) that varies a belt's width along the water at metres (x, z).
static func noise(x_m: float, z_m: float) -> float:
	return VegetationHash.value_noise(NOISE_SEED, x_m, z_m, NOISE_WAVELENGTH_M, NOISE_SALT)


## The belt's width in metres beyond the water edge of a `kind` of water `water_width_m` wide, for
## a noise value 0..1 (`noise`); `on_field` halves it. 0 for Kind.NONE.
static func width_m(
	kind: Kind, water_width_m: float, noise_value: float, on_field := false
) -> float:
	var w := 0.0
	match kind:
		Kind.STREAM:
			w = lerpf(STREAM_M.x, STREAM_M.y, noise_value)
		Kind.LAKE:
			w = lerpf(LAKE_M.x, LAKE_M.y, noise_value)
		Kind.RIVER:
			var by_width := smoothstep(RIVER_WIDTH_FROM_M, RIVER_WIDTH_TO_M, water_width_m)
			var base := lerpf(RIVER_M.x, RIVER_M.y, by_width)
			w = clampf(
				base * (1.0 + (noise_value * 2.0 - 1.0) * RIVER_NOISE_SPAN), RIVER_M.x, RIVER_M.y
			)
	if not on_field:
		return w
	return w * (FIELD_FACTOR_LAKE if kind == Kind.LAKE else FIELD_FACTOR)


## The zone of a point `edge_m` metres from the water's edge in a belt `belt_m` wide.
static func zone_of(edge_m: float, belt_m: float) -> Zone:
	if edge_m < 0.0 or belt_m <= 0.0 or edge_m >= belt_m:
		return Zone.NONE
	var share := edge_m / belt_m
	if share < NEAR_TO or edge_m < NEAR_MIN_M:
		return Zone.NEAR
	if share < MID_TO:
		return Zone.MID
	return Zone.OUTER


## Whether the field ends at a point `margin_m` metres beyond the belt's outer edge (negative:
## inside it) where the jitter noise (0..1) is `noise_value`: the terrain shader's cut.
static func cuts_field(margin_m: float, noise_value: float) -> bool:
	return margin_m < noise_value * FIELD_JITTER_M
