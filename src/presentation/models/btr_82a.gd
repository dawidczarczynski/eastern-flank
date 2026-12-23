## BTR-82A: the Russian motor rifle troops' amphibious 8x8 with the 30 mm BPPU turret. Blueprint:
## docs/design/units/units/btr_82a/blueprint.md.
## Measurements are metres (vehicle_frame.gd): `x` from the nose tip (0) to the rear trim plates
## (HULL_LENGTH), `h` above the ground, `z` across (positive = vehicle's right). Turret at
## 12 o'clock, gun level.
##
## Built with MeshKit like the Rosomak, but the hull is a boat with open wheel arches: the upper
## hull (chine to roof) is one stack of cross-sections, below the chine there are a narrow tub
## between the wheels and separate full-width bow and stern wedges. The four axles per side come
## from the shared WheeledRunningGear. The geometry does not depend on the faction, so it is
## generated once (ModelParts.cached_meshes) and only the materials differ.

## Label anchor height above the unit's feet (world units, read by UnitModels.label_height).
const LABEL_HEIGHT := 0.62
## Catalog mechanisms of the unit; a test keeps them equal to its unit.json.
const MECHANISMS := {
	"wheels": {},
	"turret_traverse": {"traverse_deg": "full", "elevation_deg": [-7, 70]},
	"gun_recoil": {"recoil_m": 0.5},
}
const Frame := preload("res://src/presentation/models/parts/vehicle_frame.gd")
const Gear := preload("res://src/presentation/models/parts/wheeled_running_gear.gd")

const HULL_LENGTH := 7.58
## Model units per metre (1 unit = 10 m, the catalog scale).
const K := 0.1
## Axles (x from the nose) in two pairs, measured on side_1.jpg.
const AXLES: Array[float] = [1.52, 2.91, 4.72, 6.11]
const WHEEL_RADIUS := 0.59
const TYRE_WIDTH := 0.36
## Half the track (2.44 m on the manufacturer's board).
const WHEEL_Z := 1.22
## Chine: the widest line of the hull (real width 2.985 m) and the lower edge of the fender.
const CHINE_HW := 1.4925
const CHINE_H := 1.31
const FENDER_H := 1.25
## Roof: the edge where the leaning upper sides end, and the slightly higher flat middle.
const EDGE_H := 2.0
const EDGE_HW := 1.02
const ROOF_H := 2.1
const ROOF_HW := 0.8
## Engine deck behind DECK_X, a step lower than the roof.
const DECK_X := 5.3
const DECK_H := 1.98
## Belly (ground clearance 0.475 m) and rear plate (furthest aft at the chine).
const BELLY_H := 0.475
const REAR_X := 7.5
## Turret ring centre (x), ring radius; gun trunnions (x, h); muzzle (x, level gun).
const TURRET_X := 2.82
const TURRET_RING_R := 0.9
const CONE_TOP_H := 2.46
const TRUNNION := Vector2(3.3, 2.64)
const MUZZLE_X := 0.58
## Outer face of the turret's armoured cheeks (|z|).
const CHEEK_Z := 0.7


static func build(faction: FactionDefinition) -> Node3D:
	var g := Node3D.new()
	var frame := vehicle_frame()
	var m := Frame.kit_tank_materials(faction)
	Gear.add_pivots(g, frame, running_gear(), m)
	var hull := ModelParts.cached_meshes(
		"btr_82a:hull", func() -> Dictionary: return _hull_meshes(frame)
	)
	MeshKits.add_meshes(g, hull, m)
	_anchors(g, frame)
	var turret := frame.add_turret(g, TURRET_X, ROOF_H)
	var to_turret := Frame.to_local(turret)
	var shell := ModelParts.cached_meshes(
		"btr_82a:turret", func() -> Dictionary: return _turret_meshes(frame, to_turret)
	)
	MeshKits.add_meshes(turret, shell, m)
	var gun := frame.add_gun(turret, TRUNNION, MUZZLE_X - 0.05)
	var barrel := Node3D.new()
	barrel.name = "Barrel"
	gun.add_child(barrel)
	var to_gun := Frame.to_local(gun)
	var gun_meshes := ModelParts.cached_meshes(
		"btr_82a:gun", func() -> Dictionary: return _gun_meshes(frame, to_gun)
	)
	MeshKits.add_meshes(gun, gun_meshes, m)
	var barrel_meshes := ModelParts.cached_meshes(
		"btr_82a:barrel", func() -> Dictionary: return _barrel_meshes(frame, to_gun)
	)
	MeshKits.add_meshes(barrel, barrel_meshes, m)
	ModelParts.declare_mechanisms(g, MECHANISMS)
	return g


## Metres -> model space: K model units per metre, the hull's length centred on x = 0.
static func vehicle_frame() -> Frame:
	return Frame.new(K, HULL_LENGTH / 2.0)


## BTR-80 family wheels: coarse-lugged 1.18 m tyres, rims with the big central tyre-inflation hub.
static func running_gear() -> Gear.Spec:
	var spec := Gear.Spec.new()
	spec.key = "btr_82a"
	spec.axle_x = AXLES
	spec.wheel_radius = WHEEL_RADIUS
	spec.tyre_width = TYRE_WIDTH
	spec.track_z = WHEEL_Z
	spec.wheel_sides = 18
	spec.tread_lugs = 18
	spec.lug_depth = 0.04
	spec.hub_bolts = 8
	spec.inflation_hub = true
	spec.rim_share = 0.5
	return spec


## Effect anchors for MotionFx (TASK-064): the right exhaust's outlet, dust behind the rear tyres.
static func _anchors(g: Node3D, frame: Frame) -> void:
	var dust_x := AXLES[AXLES.size() - 1] + WHEEL_RADIUS * 0.9
	var at := {
		"Exhaust": frame.p(7.45, 1.88, 1.16),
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
	_upper_hull(h)
	_lower_hull(h)
	_between_wheels(h)
	_sides(h)
	_front(h)
	_roof(h)
	_engine_deck(h)
	_rear(h)
	return h.commit_all()


static func _turret_meshes(frame: Frame, to_turret: Transform3D) -> Dictionary:
	var t := MeshKits.new(frame, to_turret)
	_turret(t)
	_smoke_launchers(t)
	return t.commit_all()


# --- Hull ---------------------------------------------------------------------------------------


## Cross-section of the upper hull at x: fender edge, chine, roof edge and flat middle, each a
## Vector2(half width, h). `rake` moves the points above the chine forward per metre of height.
static func _ring(
	x: float, fender: Vector2, chine: Vector2, edge: Vector2, top: Vector2, rake := 0.0
) -> Array:
	var right: Array[Vector3] = []
	for q: Vector2 in [fender, chine, edge, top]:
		right.append(Vector3(x - maxf(q.y - chine.y, 0.0) * rake, q.y, q.x))
	var ring: Array = right.duplicate()
	for i in range(3, -1, -1):
		ring.append(right[i] * Vector3(1, 1, -1))
	return ring


## The hull above the chine: bow deck from the nose tip, sloped windscreen plate up to the roof,
## leaning sides, the lower engine deck and the rear plate leaning forward to its top.
static func _upper_hull(h: MeshKits) -> void:
	var fender := Vector2(CHINE_HW - 0.03, FENDER_H)
	var chine := Vector2(CHINE_HW, CHINE_H)
	var edge := Vector2(EDGE_HW, EDGE_H)
	var top := Vector2(ROOF_HW, ROOF_H)
	var deck_edge := Vector2(EDGE_HW, 1.93)
	var deck := Vector2(ROOF_HW, DECK_H)
	var rings := [
		_ring(0.0, Vector2(0.9, 1.47), Vector2(0.92, 1.5), Vector2(0.9, 1.53), Vector2(0.6, 1.535)),
		_ring(
			0.82, Vector2(1.32, 1.2), Vector2(1.37, 1.27), Vector2(0.95, 1.6), Vector2(0.7, 1.62)
		),
		_ring(
			1.12,
			Vector2(1.44, FENDER_H),
			Vector2(1.47, CHINE_H),
			Vector2(0.95, 1.76),
			Vector2(0.72, 1.8)
		),
		_ring(1.55, fender, chine, Vector2(0.97, 1.97), Vector2(0.76, 2.06)),
		_ring(1.95, fender, chine, edge, top),
		_ring(DECK_X - 0.1, fender, chine, edge, top),
		_ring(DECK_X + 0.1, fender, chine, deck_edge, deck),
		_ring(6.62, fender, chine, deck_edge, deck),
		_ring(REAR_X, Vector2(1.43, 1.3), Vector2(1.44, 1.34), Vector2(1.02, 1.9), deck, 0.2),
	]
	h.k(&"body").stack(rings, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])


## Below the chine: the bow wedge (wide flat front plate raking back to its lower edge), the
## narrow tub between the wheels and the stern wedge with the lower rear plate.
static func _lower_hull(h: MeshKits) -> void:
	var body := h.k(&"body")
	var bow_low := [
		Vector3(0.56, 0.66, -1.08),
		Vector3(0.56, 0.66, 1.08),
		Vector3(0.68, 0.66, 1.1),
		Vector3(0.68, 0.66, -1.1),
	]
	var bow_top := [
		Vector3(0.0, 1.5, -0.915),
		Vector3(0.0, 1.5, 0.915),
		Vector3(0.96, 1.27, 1.4),
		Vector3(0.96, 1.27, -1.4),
	]
	body.stack([bow_low, bow_top], [0.0])
	var stern_low := [
		Vector3(6.86, 0.58, -1.03),
		Vector3(6.86, 0.58, 1.03),
		Vector3(7.27, 0.58, 1.03),
		Vector3(7.27, 0.58, -1.03),
	]
	var stern_top := [
		Vector3(6.6, 1.27, -1.46),
		Vector3(6.6, 1.27, 1.46),
		Vector3(REAR_X, 1.33, 1.435),
		Vector3(REAR_X, 1.33, -1.435),
	]
	body.stack([stern_low, stern_top], [0.0])
	var tub := []
	for q: Vector2 in [
		Vector2(0.6, 0.66), Vector2(1.1, BELLY_H), Vector2(6.5, BELLY_H), Vector2(7.2, 0.59)
	]:
		(
			tub
			. append(
				[
					Vector3(q.x, q.y, -0.8),
					Vector3(q.x, q.y, 0.8),
					Vector3(q.x, 1.29, 0.96),
					Vector3(q.x, 1.29, -0.96),
				]
			)
		)
	body.stack(tub, [0.0, 0.0, 0.0])


## Between the wheels: the sponson under the side door (axles 2 and 3) widening up to the chine,
## smaller ones within the axle pairs, and the V-shaped boarding steps.
static func _between_wheels(h: MeshKits) -> void:
	var body := h.k(&"body")
	for s: float in [-1.0, 1.0]:
		for x: float in [2.215, 3.815, 5.415]:
			var door := is_equal_approx(x, 3.815)
			var low := 0.76 if door else 0.92
			var half := Vector2(0.24, 0.5) if door else Vector2(0.1, 0.24)
			var out := 1.42 if door else 1.2
			var bottom := []
			var top := []
			for q: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)]:
				bottom.append(Vector3(x + q.x * half.x, low, s * (0.75 + 0.27 * q.y)))
				top.append(Vector3(x + q.x * half.y, FENDER_H + 0.02, s * lerpf(0.75, out, q.y)))
			body.stack([bottom, top], [0.0])
			var w := 0.3 if door else 0.19
			var step_h := 0.72 if door else 0.78
			var zz := s * 1.36
			(
				body
				. tube(
					[
						(
							Vector3(x - w, FENDER_H + 0.02, zz)
							if not door
							else Vector3(x - w, 0.88, s * 1.08)
						),
						Vector3(x - w * 0.55, step_h, zz),
						Vector3(x + w * 0.55, step_h, zz),
						(
							Vector3(x + w, FENDER_H + 0.02, zz)
							if not door
							else Vector3(x + w, 0.88, s * 1.08)
						),
					],
					0.022,
					6
				)
			)


## |z| of the leaning upper side at height `hh`.
static func _side_z(hh: float) -> float:
	return lerpf(CHINE_HW, EDGE_HW, (hh - CHINE_H) / (EDGE_H - CHINE_H))


## Upper sides: the troop door between axles 2 and 3 with its hinges, wedge-shaped firing ports,
## engine access panels, long grab rails under the roof edge, the faction marking plate.
static func _sides(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	var lean := atan2(CHINE_HW - EDGE_HW, EDGE_H - CHINE_H)
	for s: float in [-1.0, 1.0]:
		var rot := Basis(Vector3.RIGHT, -s * lean)
		var on_side := func(x: float, hh: float, out: float) -> Vector3:
			return Vector3(x, hh + out * sin(lean), s * (_side_z(hh) + out * cos(lean)))
		# Door (x 3.47 - 4.18): dark joint line around a raised panel, hinges on its front edge.
		dark.openness = 0.4
		dark.cbox(on_side.call(3.83, 1.58, 0.004), Vector3(0.78, 0.63, 0.014), 0.0, rot)
		dark.openness = 1.0
		body.cbox(on_side.call(3.83, 1.58, 0.014), Vector3(0.72, 0.57, 0.034), 0.012, rot)
		for hh: float in [1.42, 1.74]:
			body.cbox(on_side.call(3.44, hh, 0.02), Vector3(0.11, 0.07, 0.05), 0.012, rot)
		body.slab(3.4, 4.24, FENDER_H - 0.02, CHINE_H, 0.05, s * (CHINE_HW - 0.05), 0.01)
		# Firing ports: two ahead of the door, one in it.
		for q: Vector2 in [Vector2(2.55, 1.68), Vector2(3.24, 1.7), Vector2(3.8, 1.64)]:
			body.cbox(on_side.call(q.x, q.y, 0.03), Vector3(0.21, 0.19, 0.08), 0.03, rot)
			dark.rod(on_side.call(q.x, q.y, 0.075), Vector3(-0.3, 0.3, s), 0.06, 0.05, 10, 0.01)
		# Engine access panels behind the door.
		body.cbox(on_side.call(5.42, 1.54, 0.008), Vector3(0.7, 0.42, 0.03), 0.01, rot)
		body.cbox(on_side.call(6.2, 1.56, 0.008), Vector3(0.44, 0.22, 0.03), 0.01, rot)
		for span: Vector3 in [
			Vector3(1.95, 3.15, 1.92),
			Vector3(3.6, 4.85, 1.92),
			Vector3(5.16, 5.66, 1.7),
			Vector3(6.05, 6.35, 1.58),
			Vector3(1.72, 1.98, 1.66)
		]:
			(
				body
				. tube(
					[
						on_side.call(span.x, span.z, 0.0),
						on_side.call(span.x + 0.04, span.z, 0.07),
						on_side.call(span.y - 0.04, span.z, 0.07),
						on_side.call(span.y, span.z, 0.0),
					],
					0.02,
					6
				)
			)
		h.k(&"accent").cbox(on_side.call(6.78, 1.6, 0.012), Vector3(0.38, 0.24, 0.024), 0.004, rot)
		# Vision blocks along the roof edge.
		for x: float in [1.62, 3.38, 4.3]:
			dark.cbox(
				Vector3(x, EDGE_H + 0.01, s * (EDGE_HW - 0.02)), Vector3(0.16, 0.08, 0.1), 0.01
			)
			h.k(&"glass").cbox(
				Vector3(x, EDGE_H + 0.015, s * (EDGE_HW + 0.032)), Vector3(0.11, 0.045, 0.008), 0.0
			)


## Bow: the folded trim vane on the deck, headlights with their guards at the corners, the closed
## windscreen covers, periscopes above them, rubber buffers and tow hooks on the front plate.
static func _front(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	var glass := h.k(&"glass")
	var deck_tilt := Basis(Vector3.BACK, atan2(0.085, 0.82))
	body.cbox(Vector3(0.38, 1.595, 0.0), Vector3(0.68, 0.035, 1.66), 0.01, deck_tilt)
	body.tube(
		[
			Vector3(0.08, 1.52, -0.86),
			Vector3(0.02, 1.58, -0.8),
			Vector3(0.02, 1.58, 0.8),
			Vector3(0.08, 1.52, 0.86)
		],
		0.025,
		6
	)
	# Windscreen plate between x 0.82 (h 1.62) and 1.55 (h 2.06).
	var slope := atan2(0.44, 0.73)
	var tilt := Basis(Vector3.BACK, slope)
	for s: float in [-1.0, 1.0]:
		dark.openness = 0.4
		dark.cbox(Vector3(1.17, 1.835, s * 0.34), Vector3(0.52, 0.03, 0.56), 0.0, tilt)
		dark.openness = 1.0
		body.cbox(Vector3(1.165, 1.845, s * 0.34), Vector3(0.46, 0.04, 0.5), 0.012, tilt)
		# Headlight, IR lamp and guard at the bow corners, standing on the deck edge.
		body.slab(0.6, 0.98, 1.44, 1.6, 0.1, s * 0.99, 0.02)
		body.slab(0.52, 0.62, 1.42, 1.74, 0.13, s * 0.99, 0.02)
		h.k(&"lens").rod(Vector3(0.515, 1.62, s * 0.99), Vector3.RIGHT, 0.06, 0.02, 12)
		dark.rod(Vector3(0.7, 1.66, s * 0.99), Vector3.RIGHT, 0.09, 0.2, 12, 0.02)
		dark.rod(Vector3(0.9, 1.76, s * 0.95), Vector3.RIGHT, 0.085, 0.16, 12, 0.02)
		dark.rod(Vector3(0.92, 1.66, s * 0.95), Vector3.UP, 0.03, 0.18, 6)
		for z: float in [0.42, 0.62]:
			dark.cbox(Vector3(0.035, 1.42, s * z), Vector3(0.08, 0.16, 0.1), 0.015)
		var hook := Vector3(0.3, 1.1, s * 0.72)
		h.k(&"steel").tube(
			MeshKit.arc(
				hook, 0.075, Vector3.UP, Vector3(-0.83, -0.55, 0.0), -PI * 0.6, PI * 0.6, 8
			),
			0.025,
			6
		)
	for i in 5:
		var z := (i - 2) * 0.3
		dark.cbox(Vector3(1.52, 2.06, z), Vector3(0.12, 0.09, 0.17), 0.01)
		glass.cbox(Vector3(1.457, 2.065, z), Vector3(0.008, 0.05, 0.12), 0.0)


## Roof: driver's and commander's hatches ahead of the turret, the commander's searchlight, the
## two troop hatches behind it.
static func _roof(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	for s: float in [-1.0, 1.0]:
		body.rod(Vector3(1.82, 2.1, s * 0.55), Vector3.UP, 0.25, 0.08, 16, 0.02)
		dark.openness = 0.4
		dark.slab(3.98, 4.72, ROOF_H - 0.01, ROOF_H + 0.008, 0.36, s * 0.42, 0.0)
		dark.openness = 1.0
		body.slab(4.01, 4.69, ROOF_H - 0.01, ROOF_H + 0.04, 0.33, s * 0.42, 0.015)
		(
			body
			. tube(
				[
					Vector3(4.2, ROOF_H + 0.03, s * 0.42),
					Vector3(4.24, ROOF_H + 0.08, s * 0.42),
					Vector3(4.46, ROOF_H + 0.08, s * 0.42),
					Vector3(4.5, ROOF_H + 0.03, s * 0.42),
				],
				0.018,
				6
			)
		)
		# Ventilation caps at the rear of the roof.
		body.rod(Vector3(5.02, ROOF_H + 0.03, s * 0.62), Vector3.UP, 0.12, 0.08, 14, 0.02)
	# OU-3 searchlight on the commander's (right) side.
	body.slab(1.5, 1.62, 2.05, 2.2, 0.07, 0.62, 0.015)
	body.rod(Vector3(1.56, 2.29, 0.62), Vector3.RIGHT, 0.13, 0.16, 14, 0.025)
	h.k(&"lens").rod(Vector3(1.478, 2.29, 0.62), Vector3.RIGHT, 0.1, 0.01, 14)


## Engine deck: long louvre covers, the two raised air-intake boxes at the rear, and the ribbed
## exhaust silencers lying along both upper edges with their angular front shields.
static func _engine_deck(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	dark.openness = 0.4
	dark.slab(5.5, 6.72, DECK_H - 0.01, DECK_H + 0.01, 0.7, 0.0, 0.0)
	dark.openness = 1.0
	for i in 5:
		body.slab(5.52, 6.7, DECK_H, DECK_H + 0.07, 0.1, (i - 2) * 0.27, 0.03)
	body.slab(6.85, 7.32, DECK_H - 0.05, 2.15, 0.36, -0.46, 0.02)
	body.slab(6.85, 7.28, DECK_H - 0.05, 2.1, 0.3, 0.56, 0.03)
	for s: float in [-1.0, 1.0]:
		var front := Vector3(5.72, 1.88, s * 1.1)
		var dir := Vector3(1.0, -0.005, s * 0.03)
		var prof := [
			Vector2(0.0, 1.66),
			Vector2(0.055, 1.66),
			Vector2(0.055, 1.74),
			Vector2(0.075, 1.74),
			Vector2(0.08, 1.5),
			Vector2(0.115, 1.1),
			Vector2(0.125, 1.1),
			Vector2(0.125, 1.06),
			Vector2(0.14, 0.85),
			Vector2(0.15, 0.85),
			Vector2(0.15, 0.8),
			Vector2(0.142, 0.8),
			Vector2(0.142, 0.5),
			Vector2(0.15, 0.5),
			Vector2(0.15, 0.45),
			Vector2(0.142, 0.45),
			Vector2(0.142, 0.0),
			Vector2(0.0, 0.0),
		]
		body.lathe(front, Frame.axis_basis(dir), prof, 14)
		dark.openness = 0.1
		dark.rod(front + dir * 1.67, dir, 0.053, 0.03, 10)
		dark.openness = 1.0
		# Front shield: a box tapering to an edge, and the saddle that carries the silencer.
		var shield := []
		for q: Vector3 in [
			Vector3(5.28, 0.03, 0.06), Vector3(5.5, 0.13, 0.12), Vector3(5.86, 0.17, 0.16)
		]:
			var c := 1.88 + (0.17 - q.y) * 0.5
			(
				shield
				. append(
					[
						Vector3(q.x, c - q.y, s * 1.1 - q.z),
						Vector3(q.x, c - q.y, s * 1.1 + q.z),
						Vector3(q.x, c + q.y, s * 1.1 + q.z),
						Vector3(q.x, c + q.y, s * 1.1 - q.z),
					]
				)
			)
		body.stack(shield, [0.0, 0.0])
		body.slab(6.0, 7.2, 1.74, 1.86, 0.08, s * 1.04, 0.01)


## Rear plates: the two hanging trim plates, tail lights, the water-jet's panel and teardrop
## cover on the raked lower plate, the pintle recess, tow hooks at the lower corners.
static func _rear(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	# Lower plate: from (REAR_X, 1.33) down to (7.27, 0.58); `up` runs along it, `out` is its normal.
	var up := Vector3(REAR_X - 7.27, 1.33 - 0.58, 0.0).normalized()
	var out := Vector3(up.y, -up.x, 0.0)
	var foot := Vector3(7.27, 0.58, 0.0)
	var panel := [
		Vector2(-0.52, 0.02), Vector2(0.52, 0.02), Vector2(0.52, 0.52), Vector2(-0.52, 0.52)
	]
	body.plate(panel, foot, Vector3.BACK, up, out, -0.01, 0.02, 0.008)
	# Teardrop: a big disc over the jet outlet, tapering to the hinge at the upper left.
	var drop: Array = []
	for i in 9:
		var a := deg_to_rad(-150.0 + i * 25.0)
		drop.append(Vector2(0.0, 0.24) + Vector2(cos(a), sin(a)) * 0.22)
	drop.append(Vector2(-0.26, 0.6))
	drop.append(Vector2(-0.38, 0.57))
	drop.append(Vector2(-0.38, 0.49))
	# A dark rim around it: the cover is camo on camo and would vanish at a distance.
	var rim: Array = []
	for q: Vector2 in drop:
		rim.append(Vector2(-0.08, 0.32) + (q - Vector2(-0.08, 0.32)) * 1.12)
	dark.plate(rim, foot, Vector3.BACK, up, out, 0.0, 0.03, 0.0)
	body.plate(drop, foot, Vector3.BACK, up, out, 0.0, 0.055, 0.012)
	dark.rod(foot + up * 0.24 + out * 0.056, out, 0.15, 0.012, 16)
	body.rod(foot + up * 0.24 + out * 0.06, out, 0.135, 0.016, 16, 0.004)
	dark.openness = 0.2
	dark.cbox(Vector3(REAR_X - 0.03, 1.24, 0.0), Vector3(0.05, 0.14, 0.32), 0.0)
	dark.openness = 1.0
	h.k(&"steel").rod(Vector3(REAR_X, 1.24, 0.0), Vector3.UP, 0.025, 0.14, 8)
	for s: float in [-1.0, 1.0]:
		# Trim plate: hangs from the upper plate and flares out below the chine.
		var section := [
			Vector2(7.43, 1.66),
			Vector2(7.47, 1.68),
			Vector2(7.57, 1.36),
			Vector2(7.58, 1.16),
			Vector2(7.55, 1.16),
			Vector2(7.5, 1.36)
		]
		body.profile(section, 0.42, s * 0.88, 0.0)
		var shadow := section.map(func(q: Vector2) -> Vector2: return q - Vector2(0.02, 0.025))
		dark.profile(shadow, 0.445, s * 0.88, 0.0)
		h.k(&"red_lens").cbox(Vector3(7.43, 1.79, s * 0.92), Vector3(0.05, 0.1, 0.13), 0.01)
		h.k(&"lens").cbox(Vector3(7.43, 1.79, s * 1.04), Vector3(0.05, 0.1, 0.1), 0.01)
		body.rod(Vector3(7.415, 1.8, s * 0.66), Vector3(1.0, 0.2, 0.0), 0.12, 0.03, 14, 0.008)
		h.k(&"steel").cbox(Vector3(7.22, 0.74, s * 1.13), Vector3(0.18, 0.06, 0.1), 0.02)


# --- Turret -------------------------------------------------------------------------------------


## BPPU: the low truncated cone, two armoured cheeks rising backwards on its rear half (the gun
## swings between them) and the gunner's sight on the cone's front.
static func _turret(t: MeshKits) -> void:
	var body := t.k(&"body")
	var dark := t.k(&"dark")
	var glass := t.k(&"glass")
	var bottom := []
	var top := []
	for i in 20:
		var a := TAU * i / 20.0
		var dir := Vector2(cos(a), sin(a))
		bottom.append(Vector2(TURRET_X, 0.0) + dir * TURRET_RING_R)
		# The rear of the cone is cut low: the receiver swings down there at high elevation.
		var rear := 0.45 if dir.x > 0.0 else 1.0
		top.append(Vector2(TURRET_X + dir.x * 0.68 * rear, dir.y * 0.68))
	body.loft(bottom, top, ROOF_H - 0.02, CONE_TOP_H, 0.02)
	var outline: Array[Vector2] = [
		Vector2(2.66, 2.4),
		Vector2(3.16, 2.86),
		Vector2(3.4, 2.76),
		Vector2(3.42, 2.5),
		Vector2(3.18, 2.08),
		Vector2(2.75, 2.08),
	]
	var mid := Vector2(3.08, 2.4)
	for s: float in [-1.0, 1.0]:
		var rings := []
		for q: Vector2 in [Vector2(0.3, 1.0), Vector2(0.58, 1.0), Vector2(CHEEK_Z, 0.88)]:
			var ring := []
			for p in outline:
				var at := mid + (p - mid) * q.y
				ring.append(Vector3(at.x, at.y, s * q.x))
			rings.append(ring)
		body.stack(rings, [0.0, 0.0])
		# Hinges of the cheek's service cover.
		for q: Vector2 in [Vector2(2.95, 2.52), Vector2(3.14, 2.38)]:
			body.cbox(Vector3(q.x, q.y, s * CHEEK_Z), Vector3(0.05, 0.07, 0.04), 0.01)
	# Gunner's day sight (left of the bore) and the small one on the right.
	body.slab(2.2, 2.55, CONE_TOP_H - 0.02, 2.6, 0.14, -0.2, 0.025)
	glass.slab(2.19, 2.205, 2.48, 2.58, 0.1, -0.2, 0.0)
	dark.slab(2.28, 2.42, CONE_TOP_H - 0.02, 2.54, 0.08, 0.22, 0.012)
	glass.slab(2.27, 2.285, 2.47, 2.52, 0.055, 0.22, 0.0)


## 2 x 3 81 mm smoke launchers on the front faces of the cheeks, aimed forward and up; the tubes
## start inside the cheek so none of them floats. Dark caps.
static func _smoke_launchers(t: MeshKits) -> void:
	var tube := [
		Vector2(0.0, 0.36),
		Vector2(0.05, 0.36),
		Vector2(0.05, 0.05),
		Vector2(0.06, 0.05),
		Vector2(0.06, 0.0),
		Vector2(0.0, 0.0)
	]
	for s: float in [-1.0, 1.0]:
		var dir := Vector3(-0.8, 0.6, s * 0.12).normalized()
		var aim := Frame.axis_basis(dir)
		for q: Vector3 in [
			Vector3(2.84, 2.5, 0.38), Vector3(2.84, 2.5, 0.56), Vector3(2.98, 2.63, 0.47)
		]:
			var c := Vector3(q.x, q.y, s * q.z)
			t.k(&"body").lathe(c, aim, tube, 10)
			t.k(&"dark").rod(c + dir * 0.365, dir, 0.057, 0.05, 10, 0.008)


# --- Gun ----------------------------------------------------------------------------------------


## On `Turret/Gun`: the cradle between the cheeks with the barrel sleeve, the 2A72's receiver
## sticking out behind, the night sight above the sleeve on its bracket, the PKTM in its armoured
## housing outside the right cheek, held by the trunnion.
static func _gun_meshes(frame: Frame, to_gun: Transform3D) -> Dictionary:
	var g := MeshKits.new(frame, to_gun)
	var body := g.k(&"body")
	var dark := g.k(&"dark")
	var axis := TRUNNION.y
	body.slab(2.95, 3.35, axis - 0.13, axis + 0.13, 0.27, 0.0, 0.03)
	body.rod(Vector3(TRUNNION.x, axis, 0.0), Vector3.BACK, 0.1, 1.0, 14)
	# Sleeve with its front collar.
	dark.rod(Vector3(2.7, axis, 0.0), Vector3.RIGHT, 0.056, 0.56, 14, 0.006)
	dark.rod(Vector3(2.44, axis, 0.0), Vector3.RIGHT, 0.068, 0.07, 14, 0.012)
	# Receiver box (chamfered underneath) with the side plates and the handle on top.
	body.profile(
		[
			Vector2(3.3, axis - 0.14),
			Vector2(3.3, 2.9),
			Vector2(3.72, 2.9),
			Vector2(3.74, 2.64),
			Vector2(3.6, 2.48)
		],
		0.24,
		0.0,
		0.02
	)
	for s: float in [-1.0, 1.0]:
		body.slab(3.44, 3.72, 2.7, 2.96, 0.05, s * 0.28, 0.02)
	body.tube(
		[
			Vector3(3.66, 2.88, -0.2),
			Vector3(3.66, 3.005, -0.17),
			Vector3(3.66, 3.005, 0.17),
			Vector3(3.66, 2.88, 0.2)
		],
		0.02,
		6
	)
	# Night sight / IR lamp box on a bracket from the cradle.
	body.slab(2.72, 3.1, 2.68, 2.79, 0.05, -0.08, 0.01)
	dark.slab(2.62, 2.88, 2.77, 2.94, 0.12, -0.08, 0.02)
	g.k(&"glass").slab(2.61, 2.625, 2.79, 2.92, 0.09, -0.08, 0.0)
	# PKTM: trunnion boss, armoured housing, thin barrel.
	var z := CHEEK_Z + 0.09
	body.rod(Vector3(TRUNNION.x - 0.05, axis, z - 0.12), Vector3.BACK, 0.09, 0.26, 12)
	body.slab(2.72, 3.36, axis - 0.075, axis + 0.075, 0.065, z, 0.025)
	dark.rod(Vector3(2.52, axis, z), Vector3.RIGHT, 0.018, 0.44, 8)
	dark.rod(Vector3(2.28, axis, z), Vector3.RIGHT, 0.025, 0.08, 8)
	return g.commit_all()


## On `Turret/Gun/Barrel` (identity at the gun pivot; slides back for the recoil): the long thin
## 2A72 barrel, stepped at its clamp band, with the muzzle device and the bore.
static func _barrel_meshes(frame: Frame, to_gun: Transform3D) -> Dictionary:
	var b := MeshKits.new(frame, to_gun)
	var length := TRUNNION.x - MUZZLE_X
	var clamp_at := TRUNNION.x - 1.12
	var prof := [
		Vector2(0.0, length),
		Vector2(0.038, length),
		Vector2(0.046, length - 0.015),
		Vector2(0.046, length - 0.12),
		Vector2(0.033, length - 0.14),
		Vector2(0.033, clamp_at + 0.05),
		Vector2(0.047, clamp_at + 0.04),
		Vector2(0.047, clamp_at - 0.04),
		Vector2(0.037, clamp_at - 0.05),
		Vector2(0.041, 0.4),
		Vector2(0.0, 0.4),
	]
	var root := Vector3(TRUNNION.x, TRUNNION.y, 0.0)
	var dark := b.k(&"dark")
	dark.lathe(root, Frame.axis_basis(Vector3.LEFT), prof, 14)
	dark.openness = 0.05
	dark.rod(Vector3(MUZZLE_X - 0.001, TRUNNION.y, 0.0), Vector3.RIGHT, 0.02, 0.006, 10)
	dark.openness = 1.0
	return b.commit_all()
