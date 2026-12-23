## KTO Rosomak with the Hitfist-30P turret: the Polish Army's 8x8 infantry fighting vehicle
## (licence-built Patria AMV). Blueprint: docs/design/units/units/rosomak/blueprint.md.
## Measurements are metres (vehicle_frame.gd): `x` from the nose (0) to the rear plate
## (HULL_LENGTH), `h` above the ground, `z` across (positive = vehicle's right). Turret at
## 12 o'clock, gun level.
##
## Built with MeshKit like the tanks: the amphibious hull is one stack of convex cross-sections
## (boat nose, vertical-ish upper sides, lower sides sloping in to the belly), the four axles per
## side come from the shared WheeledRunningGear. The geometry does not depend on the faction, so
## it is generated once (ModelParts.cached_meshes) and only the materials differ.

## Label anchor height above the unit's feet (world units, read by UnitModels.label_height).
const LABEL_HEIGHT := 0.62
## Catalog mechanisms of the unit; a test keeps them equal to its unit.json.
const MECHANISMS := {
	"wheels": {},
	"turret_traverse": {"traverse_deg": "full", "elevation_deg": [-10, 60]},
}
const Frame := preload("res://src/presentation/models/parts/vehicle_frame.gd")
const Gear := preload("res://src/presentation/models/parts/wheeled_running_gear.gd")

const HULL_LENGTH := 7.77
## Model units per metre (1 unit = 10 m, the catalog scale).
const K := 0.1
## Axles (x from the nose), measured on side_1.jpg (~203 px/m).
const AXLES: Array[float] = [1.91, 3.37, 5.06, 6.44]
const WHEEL_RADIUS := 0.63
const TYRE_WIDTH := 0.38
const WHEEL_Z := 1.2
## Hull cross-section: the chine (widest line, real width 2.83 m) and the flat roof.
const CHINE_HW := 1.415
const CHINE_H0 := 1.5
const CHINE_H1 := 1.62
const ROOF_H := 2.36
const ROOF_HW := 1.2
const BELLY_H := 0.55
const BELLY_HW := 0.58
## Front deck: from the top of the upper glacis (x 1.45, h 2.1) up to the roof at x 2.75.
const GLACIS_X := 1.45
const GLACIS_TOP_H := 2.1
const DECK_X1 := 2.75
## Turret ring centre (x) on the roof, ring radius; gun trunnions (x, h); muzzle (x, level gun).
const TURRET_X := 4.9
const TURRET_RING_R := 0.9
const TRUNNION := Vector2(4.05, 2.66)
const MUZZLE_X := 1.45
## Turret roof (the sights reach 2.99 m, the catalog height).
const TURRET_ROOF_H := 2.84


static func build(faction: FactionDefinition) -> Node3D:
	var g := Node3D.new()
	var frame := vehicle_frame()
	var m := Frame.kit_tank_materials(faction)
	var spec := running_gear()
	Gear.add_pivots(g, frame, spec, m)
	var hull := ModelParts.cached_meshes(
		"rosomak:hull", func() -> Dictionary: return _hull_meshes(frame)
	)
	MeshKits.add_meshes(g, hull, m)
	_anchors(g, frame)
	var turret := frame.add_turret(g, TURRET_X, ROOF_H)
	var to_turret := Frame.to_local(turret)
	var shell := ModelParts.cached_meshes(
		"rosomak:turret", func() -> Dictionary: return _turret_meshes(frame, to_turret)
	)
	MeshKits.add_meshes(turret, shell, m)
	var gun := frame.add_gun(turret, TRUNNION, MUZZLE_X - 0.05)
	var to_gun := Frame.to_local(gun)
	var gun_meshes := ModelParts.cached_meshes(
		"rosomak:gun", func() -> Dictionary: return _gun_meshes(frame, to_gun)
	)
	MeshKits.add_meshes(gun, gun_meshes, m)
	ModelParts.declare_mechanisms(g, MECHANISMS)
	return g


## Metres -> model space: K model units per metre, the hull's length centred on x = 0.
static func vehicle_frame() -> Frame:
	return Frame.new(K, HULL_LENGTH / 2.0)


## Patria AMV wheels: 14.00R20 run-flat off-road tyres (1.26 m), camo steel discs with a bolt
## ring and a hub cap.
static func running_gear() -> Gear.Spec:
	var spec := Gear.Spec.new()
	spec.key = "rosomak"
	spec.axle_x = AXLES
	spec.wheel_radius = WHEEL_RADIUS
	spec.tyre_width = TYRE_WIDTH
	spec.track_z = WHEEL_Z
	spec.wheel_sides = 18
	spec.tread_lugs = 16
	spec.lug_depth = 0.035
	spec.hub_bolts = 10
	spec.rim_share = 0.5
	return spec


## Effect anchors for MotionFx (TASK-064): the power pack's exhaust grille on the front right
## of the hull side, dust behind the rear tyres.
static func _anchors(g: Node3D, frame: Frame) -> void:
	var dust_x := AXLES[AXLES.size() - 1] + WHEEL_RADIUS * 0.9
	var at := {
		"Exhaust": frame.p(2.3, 2.0, CHINE_HW - 0.05),
		"Dust_L": frame.p(dust_x, 0.02, -WHEEL_Z),
		"Dust_R": frame.p(dust_x, 0.02, WHEEL_Z),
	}
	for name: String in at:
		var marker := Marker3D.new()
		marker.name = name
		marker.position = at[name]
		g.add_child(marker)


static func _hull_meshes(frame: Frame) -> Dictionary:
	var h := MeshKits.new(frame)
	_hull(h)
	_side_panels(h)
	_front(h)
	_deck(h)
	_rear(h)
	return h.commit_all()


static func _turret_meshes(frame: Frame, to_turret: Transform3D) -> Dictionary:
	var t := MeshKits.new(frame, to_turret)
	_turret(t)
	_smoke_launchers(t)
	return t.commit_all()


# --- Hull ---------------------------------------------------------------------------------------


## Height of the hull top at x: upper glacis from the nose to GLACIS_X, the front deck rising to
## the roof at DECK_X1, the flat roof behind.
static func _top_h(x: float) -> float:
	if x <= GLACIS_X:
		return lerpf(1.86, GLACIS_TOP_H, x / GLACIS_X)
	if x <= DECK_X1:
		return lerpf(GLACIS_TOP_H, ROOF_H - 0.02, (x - GLACIS_X) / (DECK_X1 - GLACIS_X))
	return minf(ROOF_H, ROOF_H - 0.02 + (x - DECK_X1) * 0.04)


## Convex cross-section of the hull at x (8 points around): belly, lower side sloping out to the
## chine, upper side leaning in to the roof edge.
static func _ring(
	x: float,
	belly_h: float,
	belly_hw: float,
	chine_h0: float,
	chine_h1: float,
	chine_hw: float,
	top_h: float,
	top_hw: float
) -> Array:
	return [
		Vector3(x, belly_h, -belly_hw),
		Vector3(x, belly_h, belly_hw),
		Vector3(x, chine_h0, chine_hw),
		Vector3(x, chine_h1, chine_hw),
		Vector3(x, top_h, top_hw),
		Vector3(x, top_h, -top_hw),
		Vector3(x, chine_h1, -chine_hw),
		Vector3(x, chine_h0, -chine_hw),
	]


## The welded hull as one stack of cross-sections: the boat nose (narrow front face with the
## headlights, lower glacis down to the belly, upper glacis up to the deck), the long flat-sided
## body and the rear plate with its lower edge raised over the water jets.
static func _hull(h: MeshKits) -> void:
	var rings := [
		_ring(0.0, 1.5, 0.85, 1.55, 1.7, 1.1, _top_h(0.0), 0.95),
		_ring(0.85, 0.74, 0.6, 1.5, 1.62, 1.38, _top_h(0.85), 1.16),
		_ring(
			GLACIS_X, BELLY_H + 0.03, BELLY_HW, CHINE_H0, CHINE_H1, CHINE_HW, GLACIS_TOP_H, ROOF_HW
		),
		_ring(DECK_X1, BELLY_H, BELLY_HW, CHINE_H0, CHINE_H1, CHINE_HW, _top_h(DECK_X1), ROOF_HW),
		_ring(3.25, BELLY_H, BELLY_HW, CHINE_H0, CHINE_H1, CHINE_HW, ROOF_H, ROOF_HW),
		_ring(7.25, BELLY_H, BELLY_HW, CHINE_H0, CHINE_H1, CHINE_HW, ROOF_H, ROOF_HW),
		_ring(HULL_LENGTH, 0.95, 0.75, CHINE_H0, CHINE_H1, CHINE_HW - 0.02, ROOF_H, ROOF_HW),
	]
	h.k(&"body").stack(rings, [1.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	# Triangular fairings between the wheels on the lower sides (the brown wedges in the photos).
	var dark := h.k(&"dark")
	for s: float in [-1.0, 1.0]:
		for x: float in [2.64, 5.75]:
			var tri := [Vector2(x - 0.33, CHINE_H0), Vector2(x + 0.33, CHINE_H0), Vector2(x, 1.08)]
			dark.plate(
				tri,
				Vector3(0, 0, s * (CHINE_HW - 0.12)),
				Vector3.RIGHT,
				Vector3.UP,
				Vector3.BACK * s,
				0.0,
				0.05,
				0.01
			)


## Upper side of the hull at height `hh` (|z| of the surface between chine and roof edge).
static func _side_z(hh: float) -> float:
	return CHINE_HW - (hh - CHINE_H1) * (CHINE_HW - ROOF_HW) / (ROOF_H - CHINE_H1)


## Bolted add-on armour panels on the upper sides (the vertical seams of the photos), the faction
## marking plate on the rear panel, the light strip along the chine.
static func _side_panels(h: MeshKits) -> void:
	var body := h.k(&"body")
	var lean := atan2(CHINE_HW - ROOF_HW, ROOF_H - CHINE_H1)
	var spans: Array[Vector2] = [
		Vector2(2.9, 3.9),
		Vector2(3.95, 4.95),
		Vector2(5.0, 6.0),
		Vector2(6.05, 7.05),
		Vector2(7.1, 7.72)
	]
	var hc := 1.99
	for s: float in [-1.0, 1.0]:
		var rot := Basis(Vector3.RIGHT, -s * lean)
		var z := s * (_side_z(hc) + 0.012)
		for span in spans:
			body.cbox(
				Vector3((span.x + span.y) / 2.0, hc, z),
				Vector3(span.y - span.x, 0.6, 0.024),
				0.008,
				rot
			)
		var mark_z := s * (_side_z(2.1) + 0.03)
		h.k(&"accent").cbox(Vector3(6.6, 2.1, mark_z), Vector3(0.4, 0.22, 0.012), 0.004, rot)
		# Chine rubbing strip and small marker lights.
		body.cbox(Vector3(4.6, CHINE_H1 - 0.02, s * CHINE_HW), Vector3(5.6, 0.05, 0.02), 0.01)
		for x: float in [1.7, 4.55, 7.5]:
			h.k(&"red_lens" if x > 7.0 else &"lens").cbox(
				Vector3(x, CHINE_H1 - 0.08, s * (CHINE_HW + 0.004)), Vector3(0.07, 0.04, 0.02), 0.0
			)


## Nose: headlight clusters in dark recesses, number plate (faction accent) and tow shackles;
## the big rear-view mirrors on arms at the front corners.
static func _front(h: MeshKits) -> void:
	var dark := h.k(&"dark")
	var steel := h.k(&"steel")
	var lens := h.k(&"lens")
	for s: float in [-1.0, 1.0]:
		dark.openness = 0.3
		dark.slab(-0.02, 0.01, 1.58, 1.72, 0.24, s * 0.62, 0.01)
		dark.openness = 1.0
		for i in 3:
			lens.rod(Vector3(-0.025, 1.65, s * (0.46 + i * 0.15)), Vector3.RIGHT, 0.035, 0.01, 10)
		# Tow shackle on the lower glacis.
		var c := Vector3(0.3, 1.18, s * 0.45)
		steel.tube(
			MeshKit.arc(c, 0.07, Vector3.UP, Vector3(-0.67, -0.74, 0.0), -PI * 0.6, PI * 0.6, 8),
			0.022,
			6
		)
		# Mirror: arm from the glacis corner, dark mirror head.
		var root := Vector3(0.7, 2.0, s * 1.12)
		var head := Vector3(0.55, 2.42, s * 1.26)
		steel.tube([root, root + Vector3(0, 0.2, s * 0.08), head], 0.018, 6)
		dark.cbox(head + Vector3(0, 0.0, s * 0.02), Vector3(0.05, 0.32, 0.22), 0.01)
	h.k(&"accent").slab(-0.03, 0.0, 1.76, 1.83, 0.28, 0.0, 0.006)


## Front deck and roof: driver's hatch with periscopes (front left), the power pack's grilles and
## air intake (front right), grab rails, the troop compartment's roof hatches behind the turret.
static func _deck(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	var steel := h.k(&"steel")
	var slope := atan2(ROOF_H - 0.02 - GLACIS_TOP_H, DECK_X1 - GLACIS_X)
	var tilt := Basis(Vector3.BACK, slope)
	var on_deck := func(x: float, z: float, up: float) -> Vector3:
		return Vector3(x, _top_h(x) + up, z)
	# Driver's hatch and three periscopes in front of it.
	body.lathe(
		on_deck.call(1.95, -0.62, 0.0),
		tilt,
		[
			Vector2(0.0, 0.06),
			Vector2(0.27, 0.06),
			Vector2(0.3, 0.03),
			Vector2(0.3, -0.02),
			Vector2(0.0, -0.02)
		],
		16
	)
	for i in 3:
		var z := -0.62 + (i - 1) * 0.17
		dark.cbox(on_deck.call(1.6, z, 0.04), Vector3(0.1, 0.1, 0.13), 0.01, tilt)
		h.k(&"glass").cbox(on_deck.call(1.545, z, 0.05), Vector3(0.012, 0.05, 0.1), 0.0, tilt)
	# Power pack: grilles on the deck, raised air intake box behind them.
	dark.openness = 0.3
	for x: float in [1.75, 2.2]:
		dark.cbox(on_deck.call(x, 0.55, 0.005), Vector3(0.38, 0.02, 0.85), 0.0, tilt)
	dark.openness = 1.0
	body.slab(2.55, 3.15, ROOF_H - 0.05, ROOF_H + 0.12, 0.42, 0.62, 0.03)
	dark.openness = 0.3
	dark.slab(2.53, 2.56, ROOF_H, ROOF_H + 0.09, 0.36, 0.62, 0.0)
	dark.openness = 1.0
	# Grab rails at the deck corners.
	for s: float in [-1.0, 1.0]:
		var a: Vector3 = on_deck.call(1.6, s * 0.98, 0.0)
		var b: Vector3 = on_deck.call(2.4, s * 0.98, 0.0)
		steel.tube([a, a + Vector3(0.05, 0.1, 0), b + Vector3(-0.05, 0.1, 0), b], 0.015, 6)
	# Troop compartment roof hatches (two pairs) and stowage boxes along the roof edges.
	for s: float in [-1.0, 1.0]:
		body.slab(6.15, 7.25, ROOF_H, ROOF_H + 0.04, 0.42, s * 0.5, 0.012)
		steel.rod(Vector3(6.7, ROOF_H + 0.05, s * 0.1), Vector3.BACK, 0.02, 0.5, 6)
		body.slab(3.3, 3.9, ROOF_H, ROOF_H + 0.1, 0.18, s * 0.95, 0.02)


## Rear plate: the powered ramp (raised panel) with its small door and hinges, tail lights,
## water-jet tunnels at the lower corners, towing pintle.
static func _rear(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	var x := HULL_LENGTH
	body.slab(x - 0.01, x + 0.035, 1.0, 2.18, 0.68, 0.0, 0.015)
	body.slab(x + 0.03, x + 0.05, 1.15, 2.05, 0.28, -0.25, 0.008)
	dark.slab(x + 0.045, x + 0.06, 1.55, 1.6, 0.06, -0.05, 0.004)
	for hh: float in [1.1, 2.05]:
		dark.rod(Vector3(x + 0.04, hh, 0.0), Vector3.BACK, 0.03, 1.2, 8)
	for s: float in [-1.0, 1.0]:
		h.k(&"red_lens").slab(x - 0.01, x + 0.02, 2.0, 2.08, 0.06, s * 1.0, 0.0)
		h.k(&"lens").slab(x - 0.01, x + 0.02, 1.9, 1.96, 0.06, s * 1.0, 0.0)
		dark.openness = 0.2
		dark.rod(Vector3(x - 0.2, 0.92, s * 0.95), Vector3.RIGHT, 0.2, 0.35, 14, 0.02)
		dark.openness = 1.0
	h.k(&"accent").slab(x - 0.01, x + 0.03, 1.55, 1.68, 0.26, 0.85, 0.005)
	h.k(&"steel").slab(x - 0.05, x + 0.06, 0.98, 1.06, 0.08, 0.0, 0.01)


# --- Turret -------------------------------------------------------------------------------------


## Hitfist-30P: a low faceted two-man turret (chamfered octagon lofted to a smaller roof), the gun
## slot in its front, two roof hatches, the gunner's sight head and the commander's periscope.
static func _turret(t: MeshKits) -> void:
	var body := t.k(&"body")
	var dark := t.k(&"dark")
	var glass := t.k(&"glass")
	var bottom := [
		Vector2(3.95, -0.55),
		Vector2(4.25, -1.0),
		Vector2(5.85, -1.0),
		Vector2(6.0, -0.8),
		Vector2(6.0, 0.8),
		Vector2(5.85, 1.0),
		Vector2(4.25, 1.0),
		Vector2(3.95, 0.55),
	]
	var top := [
		Vector2(4.25, -0.4),
		Vector2(4.5, -0.8),
		Vector2(5.8, -0.8),
		Vector2(5.92, -0.66),
		Vector2(5.92, 0.66),
		Vector2(5.8, 0.8),
		Vector2(4.5, 0.8),
		Vector2(4.25, 0.4),
	]
	body.loft(bottom, top, ROOF_H - 0.02, TURRET_ROOF_H, 0.03)
	# Dark gun slot behind the mantlet.
	dark.openness = 0.2
	dark.slab(3.96, 4.3, 2.48, 2.8, 0.2, 0.0, 0.0)
	dark.openness = 1.0
	# Roof hatches: gunner left, commander right, with hinges.
	for s: float in [-1.0, 1.0]:
		body.rod(Vector3(5.3, TURRET_ROOF_H + 0.025, s * 0.42), Vector3.UP, 0.29, 0.05, 16, 0.012)
		t.k(&"steel").rod(Vector3(5.6, TURRET_ROOF_H + 0.04, s * 0.42), Vector3.BACK, 0.025, 0.3, 6)
	# Gunner's sight head (front left): armoured box with a glass window facing forward.
	body.slab(4.5, 4.85, TURRET_ROOF_H - 0.01, 2.99, 0.14, -0.5, 0.02)
	glass.slab(4.49, 4.5, 2.86, 2.96, 0.1, -0.5, 0.0)
	# Commander's periscopes (front right) and the wind sensor / antenna base at the rear.
	for i in 3:
		var z := 0.3 + i * 0.16
		dark.cbox(Vector3(4.75, TURRET_ROOF_H + 0.06, z), Vector3(0.12, 0.12, 0.12), 0.01)
		glass.cbox(Vector3(4.688, TURRET_ROOF_H + 0.07, z), Vector3(0.006, 0.05, 0.09), 0.0)
	dark.rod(Vector3(5.8, TURRET_ROOF_H + 0.05, 0.6), Vector3.UP, 0.05, 0.1, 8, 0.01)
	dark.rod(Vector3(5.8, TURRET_ROOF_H + 0.08, -0.6), Vector3.UP, 0.025, 0.16, 6)
	# Stowage box on the turret rear.
	body.slab(5.95, 6.2, 2.45, 2.75, 0.6, 0.0, 0.02)


## Six 81 mm smoke grenade launchers: three per side on the turret's front cheeks, aimed forward,
## up and out; dark tubes with recessed muzzles on a bracket.
static func _smoke_launchers(t: MeshKits) -> void:
	var dark := t.k(&"dark")
	var tube := [
		Vector2(0.0, 0.34),
		Vector2(0.035, 0.34),
		Vector2(0.035, 0.36),
		Vector2(0.055, 0.36),
		Vector2(0.055, 0.0),
		Vector2(0.0, 0.0)
	]
	for s: float in [-1.0, 1.0]:
		dark.slab(4.1, 4.45, 2.5, 2.56, 0.2, s * 0.8, 0.01)
		var aim := Frame.axis_basis(Vector3(-0.75, 0.5, s * 0.25))
		for i in 3:
			var c := Vector3(4.2 + i * 0.04, 2.56 + i * 0.1, s * (0.66 + i * 0.12))
			dark.lathe(c, aim, tube, 8)


# --- Gun ----------------------------------------------------------------------------------------


## On `Turret/Gun`: the mantlet block, the Mk 44's receiver sleeve and the long thin barrel with
## its muzzle brake, the coaxial UKM-2000C port.
static func _gun_meshes(frame: Frame, to_gun: Transform3D) -> Dictionary:
	var g := MeshKits.new(frame, to_gun)
	var root := Vector3(TRUNNION.x, TRUNNION.y, 0.0)
	var length := TRUNNION.x - MUZZLE_X
	var prof := [
		Vector2(0.0, length),
		Vector2(0.04, length),
		Vector2(0.05, length - 0.02),
		Vector2(0.05, length - 0.15),
		Vector2(0.034, length - 0.17),
		Vector2(0.034, 1.0),
		Vector2(0.055, 0.95),
		Vector2(0.07, 0.9),
		Vector2(0.07, 0.1),
		Vector2(0.0, 0.1),
	]
	g.k(&"dark").lathe(root, Frame.axis_basis(Vector3.LEFT), prof, 12)
	var body := g.k(&"body")
	body.slab(3.82, 4.2, 2.52, 2.8, 0.16, 0.0, 0.02)
	g.k(&"steel").rod(Vector3(3.15, TRUNNION.y, 0.0), Vector3.RIGHT, 0.075, 0.06, 12, 0.008)
	var dark := g.k(&"dark")
	dark.openness = 0.05
	dark.rod(Vector3(MUZZLE_X + 0.004, TRUNNION.y, 0.0), Vector3.RIGHT, 0.028, 0.01, 10, 0.0)
	dark.rod(Vector3(3.81, 2.6, 0.11), Vector3.RIGHT, 0.025, 0.02, 8, 0.0)
	dark.openness = 1.0
	return g.commit_all()
