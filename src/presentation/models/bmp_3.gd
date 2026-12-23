## BMP-3: the Russian motor rifle troops' amphibious tracked IFV with the 100 mm 2A70 and the 30 mm
## 2A72 in one mount. Blueprint: docs/design/units/units/bmp_3/blueprint.md.
## Measurements are metres (vehicle_frame.gd): `x` from the nose (0) to the rear trim plates
## (HULL_LENGTH), `h` above the ground, `z` across (positive = vehicle's right). Turret at
## 12 o'clock, gun level.
##
## Built with MeshKit like the other IFVs; tracks and wheels come from the shared TrackedRunningGear
## without skirts, the curved ribbed fenders are built here. The geometry does not depend on the
## faction, so it is generated once (ModelParts.cached_meshes) and only the materials differ.

## Label anchor height above the unit's feet (world units, read by UnitModels.label_height).
const LABEL_HEIGHT := 0.62
## Catalog mechanisms of the unit; a test keeps them equal to its unit.json.
const MECHANISMS := {
	"wheels": {},
	"turret_traverse": {"traverse_deg": "full", "elevation_deg": [-5, 60]},
}
const Frame := preload("res://src/presentation/models/parts/vehicle_frame.gd")
const Gear := preload("res://src/presentation/models/parts/tracked_running_gear.gd")

const HULL_LENGTH := 7.14
## The level gun reaches this far beyond the nose (overall 7.20 m).
const GUN_OVERHANG := 0.06
## Model units per metre (1 unit = 10 m, the catalog scale).
const K := 0.1
## Upper hull: roof, half width behind the shoulder (x), nose top, underside over the tracks.
const ROOF_H := 1.8
const HULL_HW := 1.45
const SHOULDER_X := 2.47
const NOSE_X := 0.06
const NOSE_H := 1.5
const NOSE_HW := 1.17
const SPONSON_H := 1.12
const REAR_X := 7.08
## Lower hull between the tracks, ground clearance 0.45 m.
const LOWER_HW := 1.1
const BELLY_H := 0.45
## Fender: top edge, depth of its side panel, outer face |z| (real width 3.15 m), and the centres
## (x) of the quarter arcs at its ends (h FENDER_ARC_H).
const FENDER_H := 1.22
const FENDER_DEPTH := 0.19
const FENDER_Z := 1.575
const FENDER_X0 := 1.15
const FENDER_X1 := 6.6
const FENDER_ARC_H := 0.72
## Turret ring centre (x), wall radius at the bottom and at the roof, roof height.
const TURRET_X := 3.6
const TURRET_R0 := 1.1
const TURRET_R1 := 0.93
const TURRET_ROOF_H := 2.2
## The gun slot between the cheeks: rear wall (x) and half width.
const SLOT_X := 3.05
const SLOT_HW := 0.36
## Gun trunnions (x, h); 30 mm barrel beside the 100 mm one (h offset, z).
const TRUNNION := Vector2(2.98, 2.0)
const COAX := Vector2(0.03, 0.135)


static func build(faction: FactionDefinition) -> Node3D:
	var g := Node3D.new()
	var frame := vehicle_frame()
	var m := Frame.kit_tank_materials(faction)
	var spec := running_gear()
	Gear.add_pivots(g, frame, spec, m)
	var hull := ModelParts.cached_meshes(
		"bmp_3:hull", func() -> Dictionary: return _hull_meshes(frame, spec)
	)
	MeshKits.add_meshes(g, hull, m)
	_anchors(g, frame, spec)
	var turret := frame.add_turret(g, TURRET_X, ROOF_H)
	var to_turret := Frame.to_local(turret)
	var shell := ModelParts.cached_meshes(
		"bmp_3:turret", func() -> Dictionary: return _turret_meshes(frame, to_turret)
	)
	MeshKits.add_meshes(turret, shell, m)
	var gun := frame.add_gun(turret, TRUNNION, -GUN_OVERHANG - 0.05)
	var to_gun := Frame.to_local(gun)
	var gun_meshes := ModelParts.cached_meshes(
		"bmp_3:gun", func() -> Dictionary: return _gun_meshes(frame, to_gun)
	)
	MeshKits.add_meshes(gun, gun_meshes, m)
	ModelParts.declare_mechanisms(g, MECHANISMS)
	return g


## Metres -> model space: K model units per metre, muzzle to rear plate centred on x = 0.
static func vehicle_frame() -> Frame:
	return Frame.new(K, (HULL_LENGTH - GUN_OVERHANG) / 2.0)


## 6 dual rubber-tyred road wheels, unevenly spaced (side_1.jpg), 3 return rollers, front idler,
## rear sprocket, 0.38 m steel track.
static func running_gear() -> Gear.Spec:
	var spec := Gear.Spec.new()
	spec.key = "bmp_3"
	spec.road_wheel_x = [1.74, 2.53, 3.45, 4.24, 4.93, 5.8]
	spec.road_wheel_radius = 0.31
	spec.road_wheel_h = 0.395
	spec.wheel_width = 0.36
	spec.return_roller_x = [2.1, 3.95, 5.4]
	spec.return_roller_h = 0.88
	spec.return_roller_radius = 0.09
	spec.sprocket_x = 6.62
	spec.sprocket_h = 0.7
	spec.sprocket_radius = 0.31
	spec.sprocket_teeth = 13
	spec.idler_x = 1.12
	spec.idler_h = 0.71
	spec.idler_radius = 0.26
	spec.track_z = 1.34
	spec.track_width = 0.38
	spec.skirt_panels = 0
	spec.detailed_wheels = true
	spec.wheel_sides = 16
	spec.wheel_bolts = 6
	spec.sprocket_bolts = 6
	spec.road_arm_length = 0.36
	spec.road_arm_rise = 0.2
	spec.track_shoe_pitch = 0.17
	spec.track_pads = false
	return spec


## Effect anchors for MotionFx (TASK-064): the exhaust grille on the right side, dust under the
## sprockets.
static func _anchors(g: Node3D, frame: Frame, spec: Gear.Spec) -> void:
	var at := {
		"Exhaust": frame.p(6.6, 1.55, HULL_HW + 0.05),
		"Dust_L": frame.p(spec.sprocket_x, 0.02, -spec.track_z),
		"Dust_R": frame.p(spec.sprocket_x, 0.02, spec.track_z),
	}
	for name: String in at:
		var marker := Marker3D.new()
		marker.name = name
		marker.position = at[name]
		g.add_child(marker)


static func _hull_meshes(frame: Frame, spec: Gear.Spec) -> Dictionary:
	var h := MeshKits.new(frame)
	_hull(h)
	Gear.add_hull_parts(h, spec)
	_track_band(h, spec)
	_shock_absorbers(h, spec)
	_fenders(h)
	_bow(h)
	_glacis(h)
	_sides(h)
	_rear_deck(h)
	_rear(h)
	return h.commit_all()


static func _turret_meshes(frame: Frame, to_turret: Transform3D) -> Dictionary:
	var t := MeshKits.new(frame, to_turret)
	_turret(t)
	_smoke_launchers(t)
	_turret_roof(t)
	return t.commit_all()


# --- Hull ---------------------------------------------------------------------------------------


## Height of the glacis / roof surface at x.
static func _top_h(x: float) -> float:
	return lerpf(NOSE_H, ROOF_H, clampf((x - NOSE_X) / (SHOULDER_X - NOSE_X), 0.0, 1.0))


## |z| of the upper hull's side at x: it narrows towards the nose ahead of the shoulder.
static func _side_z(x: float) -> float:
	return lerpf(NOSE_HW, HULL_HW, clampf((x - NOSE_X) / (SHOULDER_X - NOSE_X), 0.0, 1.0))


## Rotation that lays a part on the glacis.
static func _glacis_tilt() -> Basis:
	return Basis(Vector3.BACK, atan2(ROOF_H - NOSE_H, SHOULDER_X - NOSE_X))


## Upper hull over the tracks (long shallow glacis, shoulder, flat roof, vertical rear plate) and
## the tub between them with the raked bow and lower rear plate.
static func _hull(h: MeshKits) -> void:
	var body := h.k(&"body")
	var rings := []
	for q: Vector2 in [
		Vector2(NOSE_X, 1.4),
		Vector2(0.32, SPONSON_H),
		Vector2(SHOULDER_X, SPONSON_H),
		Vector2(REAR_X, SPONSON_H)
	]:
		var z := _side_z(q.x)
		var top := _top_h(q.x)
		(
			rings
			. append(
				[
					Vector3(q.x, q.y, -z),
					Vector3(q.x, q.y, z),
					Vector3(q.x, top, z),
					Vector3(q.x, top, -z),
				]
			)
		)
	body.stack(rings, [0.0, 0.0, 0.0])
	var tub := [
		Vector2(0.3, 1.2),
		Vector2(0.48, 0.92),
		Vector2(1.1, 0.48),
		Vector2(1.3, BELLY_H),
		Vector2(6.7, BELLY_H),
		Vector2(6.88, 0.52),
		Vector2(REAR_X, 1.0),
		Vector2(REAR_X, 1.2),
	]
	body.profile(tub, LOWER_HW, 0.0, 0.0)


## Straight bands inside the track shoes along the four runs of each loop: hidden up close, but the
## coarse levels of detail (MeshLods) drop the small shoes and keep these as the track.
static func _track_band(h: MeshKits, spec: Gear.Spec) -> void:
	var idler := Vector3(spec.idler_x, spec.idler_h, spec.idler_radius)
	var first := Vector3(spec.road_wheel_x[0], spec.road_wheel_h, spec.road_wheel_radius)
	var last := Vector3(spec.road_wheel_x[-1], spec.road_wheel_h, spec.road_wheel_radius)
	var sprocket := Vector3(spec.sprocket_x, spec.sprocket_h, spec.sprocket_radius * 0.85)
	for run: Array in [
		[idler, first, -1.0], [first, last, -1.0], [last, sprocket, -1.0], [idler, sprocket, 1.0]
	]:
		var a: Vector3 = run[0]
		var b: Vector3 = run[1]
		# Outer common tangent of the two wheels (x, h, radius): `n` is its outward normal.
		var d := Vector2(b.x - a.x, b.y - a.y)
		var u := d.normalized()
		var along := (a.z - b.z) / d.length()
		var n := u * along + Vector2(-u.y, u.x) * float(run[2]) * sqrt(1.0 - along * along)
		var p := Vector2(a.x, a.y) + n * (a.z + 0.025)
		var q := Vector2(b.x, b.y) + n * (b.z + 0.025)
		var rot := Basis(Vector3.BACK, (q - p).angle())
		var mid := (p + q) / 2.0
		for s: float in [-1.0, 1.0]:
			h.k(&"track").cbox(
				Vector3(mid.x, mid.y, s * spec.track_z),
				Vector3(p.distance_to(q), 0.025, spec.track_width - 0.06),
				0.0,
				rot
			)


## External shock absorbers at stations 1, 2 and 6, leaning back from the road arm to the hull side.
static func _shock_absorbers(h: MeshKits, spec: Gear.Spec) -> void:
	var steel := h.k(&"steel")
	var dark := h.k(&"dark")
	for s: float in [-1.0, 1.0]:
		for i: int in [0, 1, 5]:
			var x := spec.road_wheel_x[i]
			var foot := Vector3(x - 0.08, 0.46, s * 1.16)
			var head := Vector3(x + 0.3, 1.02, s * 1.16)
			var dir := (head - foot).normalized()
			dark.rod(foot.lerp(head, 0.7), dir, 0.065, 0.42, 10, 0.01)
			steel.rod(foot.lerp(head, 0.25), dir, 0.035, 0.36, 8)


## Points (x, h) of the fender curve at `r` m from the arc centres, front end to rear end.
static func _fender_curve(r: float) -> Array:
	var pts := []
	for i in 7:
		var a := deg_to_rad(72.0) * (1.0 - i / 6.0)
		pts.append(Vector2(FENDER_X0 - r * sin(a), FENDER_ARC_H + r * cos(a)))
	for i in 7:
		var a := deg_to_rad(66.0) * i / 6.0
		pts.append(Vector2(FENDER_X1 + r * sin(a), FENDER_ARC_H + r * cos(a)))
	return pts


## The curved fender over each track: top band out to the ribbed side panel, front and rear flaps.
static func _fenders(h: MeshKits) -> void:
	var body := h.k(&"body")
	var r := FENDER_H - FENDER_ARC_H
	var under := _fender_curve(r - 0.035)
	under.reverse()
	var inner := _fender_curve(r - FENDER_DEPTH)
	inner.reverse()
	for s: float in [-1.0, 1.0]:
		var out := Vector3.BACK * s
		var top := _fender_curve(r)
		body.plate(
			top + under,
			Vector3.ZERO,
			Vector3.RIGHT,
			Vector3.UP,
			out,
			LOWER_HW - 0.02,
			FENDER_Z - 0.03,
			0.0
		)
		body.plate(
			top + inner,
			Vector3.ZERO,
			Vector3.RIGHT,
			Vector3.UP,
			out,
			FENDER_Z - 0.055,
			FENDER_Z - 0.015,
			0.012
		)
		for i in 18:
			var x := lerpf(FENDER_X0 + 0.1, FENDER_X1 - 0.1, i / 17.0)
			body.cbox(
				Vector3(x, FENDER_H - 0.1, s * (FENDER_Z - 0.0125)),
				Vector3(0.05, 0.13, 0.025),
				0.008
			)
		# Sloping flashing between the fender and the hull side behind the shoulder.
		var flash := []
		for x: float in [SHOULDER_X - 0.05, 6.9]:
			(
				flash
				. append(
					[
						Vector3(x, FENDER_H - 0.02, s * (HULL_HW - 0.05)),
						Vector3(x, FENDER_H - 0.02, s * (FENDER_Z - 0.03)),
						Vector3(x, FENDER_H + 0.07, s * (HULL_HW + 0.01)),
						Vector3(x, FENDER_H + 0.07, s * (HULL_HW - 0.05)),
					]
				)
			)
		body.stack(flash, [0.0])
		# Hinged flaps: front one below the fender's end, rear one from the rear plate.
		var tip: Vector2 = top[0]
		body.cbox(
			Vector3(tip.x - 0.035, tip.y - 0.1, s * 1.33),
			Vector3(0.025, 0.26, 0.42),
			0.006,
			Basis(Vector3.BACK, -0.28)
		)
		body.cbox(
			Vector3(REAR_X + 0.03, 1.08, s * 1.31),
			Vector3(0.03, 0.3, 0.42),
			0.008,
			Basis(Vector3.BACK, 0.06)
		)
		body.cbox(
			Vector3(REAR_X + 0.03, 0.82, s * 1.31),
			Vector3(0.025, 0.26, 0.42),
			0.006,
			Basis(Vector3.BACK, -0.08)
		)


## The bow plate: folded trim vane above the dozer blade across the whole bow, on a dark joint; the
## arms at its sides, tow hooks below.
static func _bow(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	# Front face line of the plate (x, h) and half width, top to bottom.
	var line := [Vector3(0.0, 1.5, 1.24), Vector3(0.29, 1.12, 1.19), Vector3(0.44, 0.9, 1.14)]
	var plate := func(
		kit: MeshKit, i: int, t0: float, t1: float, front: float, back: float, dz: float
	) -> void:
		var a: Vector3 = line[i]
		var b: Vector3 = line[i + 1]
		var rings := []
		for t: float in [t0, t1]:
			var q := a.lerp(b, t)
			(
				rings
				. append(
					[
						Vector3(q.x + front, q.y, -q.z - dz),
						Vector3(q.x + front, q.y, q.z + dz),
						Vector3(q.x + back, q.y, q.z + dz),
						Vector3(q.x + back, q.y, -q.z - dz),
					]
				)
			)
		kit.stack(rings, [0.0])
	plate.call(body, 0, 0.0, 0.98, 0.0, 0.06, 0.0)
	plate.call(body, 1, 0.06, 1.0, 0.0, 0.06, 0.0)
	dark.openness = 0.4
	plate.call(dark, 0, 0.03, 1.0, 0.05, 0.1, -0.02)
	plate.call(dark, 1, 0.0, 0.9, 0.03, 0.1, -0.02)
	dark.openness = 1.0
	for s: float in [-1.0, 1.0]:
		body.tube(
			[
				Vector3(0.62, 1.4, s * 1.24),
				Vector3(0.4, 1.22, s * 1.25),
				Vector3(0.42, 0.98, s * 1.15)
			],
			0.032,
			7
		)
		body.rod(Vector3(0.62, 1.4, s * 1.24), Vector3.BACK, 0.055, 0.1, 10, 0.01)
		# Buoyancy-shaped hinge fairing at the plate's top corner.
		body.slab(0.1, 0.42, 1.4, 1.52, 0.05, s * 1.19, 0.03)
		h.k(&"steel").cbox(Vector3(0.74, 0.74, s * 0.72), Vector3(0.16, 0.12, 0.08), 0.02)


## On the glacis: headlights with their guards, the driver's hatch in the middle with the bow
## gunners' hatches beside it, periscopes, and the two bow machine guns at the shoulders.
static func _glacis(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	var glass := h.k(&"glass")
	var tilt := _glacis_tilt()
	var up := tilt * Vector3.UP
	for z: float in [-0.74, 0.0, 0.74]:
		var x := 1.78 if z == 0.0 else 1.92
		var r := 0.29 if z == 0.0 else 0.24
		var c := Vector3(x, _top_h(x), z)
		dark.rod(c + up * 0.005, up, r + 0.03, 0.03, 18)
		body.rod(c + up * 0.025, up, r, 0.06, 18, 0.015)
		var count := 3 if z == 0.0 else 1
		for i in count:
			var pz := z + (i - (count - 1) / 2.0) * 0.26
			var px := x - r - 0.09
			body.cbox(Vector3(px, _top_h(px) + 0.03, pz), Vector3(0.12, 0.09, 0.2), 0.012, tilt)
			glass.cbox(
				Vector3(px - 0.062, _top_h(px) + 0.032, pz), Vector3(0.01, 0.045, 0.14), 0.0, tilt
			)
	for s: float in [-1.0, 1.0]:
		var lamp := Vector3(0.4, _top_h(0.4) + 0.1, s * 0.86)
		dark.rod(lamp, Vector3.RIGHT, 0.085, 0.14, 12, 0.015)
		dark.rod(lamp - Vector3(0.0, 0.07, 0.0), Vector3.UP, 0.03, 0.12, 6)
		h.k(&"lens").rod(lamp - Vector3(0.072, 0.0, 0.0), Vector3.RIGHT, 0.066, 0.01, 12)
		for dz: float in [-0.12, 0.12]:
			var z := lamp.z + dz
			(
				body
				. tube(
					[
						Vector3(0.26, _top_h(0.26), z),
						Vector3(0.27, 1.71, z),
						Vector3(0.34, 1.75, z),
						Vector3(0.56, _top_h(0.56), z),
					],
					0.016,
					6
				)
			)
		# Bow PKT: armoured ball housing half sunk in the slanting shoulder, barrel, guard bar.
		var z := _side_z(1.5) + 0.01
		body.rod(Vector3(1.5, 1.53, s * z), Vector3(-1.0, 0.0, 0.0), 0.085, 0.34, 12, 0.03)
		dark.rod(Vector3(1.3, 1.53, s * z), Vector3.RIGHT, 0.045, 0.14, 10, 0.01)
		dark.rod(Vector3(1.06, 1.53, s * z), Vector3.RIGHT, 0.022, 0.38, 8)
		(
			body
			. tube(
				[
					Vector3(1.75, 1.62, s * (_side_z(1.75) - 0.01)),
					Vector3(1.68, 1.64, s * (z + 0.09)),
					Vector3(1.15, 1.47, s * (z + 0.08)),
					Vector3(1.05, 1.38, s * (_side_z(1.05) - 0.01)),
				],
				0.018,
				6
			)
		)
		(
			body
			. tube(
				[
					Vector3(1.2, _top_h(1.2), s * 1.12),
					Vector3(1.22, _top_h(1.2) + 0.09, s * 1.12),
					Vector3(1.52, _top_h(1.52) + 0.09, s * 1.14),
					Vector3(1.55, _top_h(1.55), s * 1.14),
				],
				0.016,
				6
			)
		)


## Upper sides: exhaust grille at the right rear, self-recovery log along the left roof edge,
## lifting eyes, access plate, the faction marking plate.
static func _sides(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	dark.openness = 0.2
	dark.slab(6.12, 6.98, 1.44, 1.66, 0.01, HULL_HW + 0.002, 0.0)
	dark.openness = 1.0
	for hh: float in [1.43, 1.67]:
		body.slab(6.09, 7.01, hh - 0.02, hh + 0.02, 0.02, HULL_HW + 0.01, 0.006)
	for i in 5:
		var x := 6.11 + i * 0.22
		body.slab(x - 0.02, x + 0.02, 1.43, 1.67, 0.018, HULL_HW + 0.01, 0.005)
	# The log rests half on the roof edge, below the sweep of the level gun.
	var log_at := Vector3(4.2, 1.825, -(HULL_HW + 0.03))
	body.rod(log_at, Vector3.RIGHT, 0.085, 3.2, 14, 0.012)
	dark.rod(log_at, Vector3.RIGHT, 0.07, 3.21, 12)
	for x: float in [3.1, 5.2]:
		dark.rod(Vector3(x, log_at.y, log_at.z), Vector3.RIGHT, 0.09, 0.05, 14)
		body.slab(x - 0.03, x + 0.03, 1.66, 1.78, 0.03, -(HULL_HW + 0.02), 0.008)
	for s: float in [-1.0, 1.0]:
		var out := s * (HULL_HW + 0.005)
		for x: float in [2.68, 5.95]:
			body.slab(x - 0.07, x + 0.07, 1.6, 1.74, 0.018, out, 0.008)
		h.k(&"accent").slab(4.45, 4.85, 1.38, 1.6, 0.014, out, 0.004)
		body.slab(3.45, 3.7, 1.4, 1.58, 0.012, out, 0.006)


## Behind the turret: the raised engine deck with its louvres in the middle and the long roof
## hatches over the troop exits beside it.
static func _rear_deck(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	body.slab(4.8, 7.02, ROOF_H - 0.02, ROOF_H + 0.06, 0.42, 0.0, 0.02)
	dark.openness = 0.4
	for span: Vector2 in [Vector2(4.95, 5.7), Vector2(5.95, 6.85)]:
		dark.slab(span.x, span.y, ROOF_H, ROOF_H + 0.066, 0.34, 0.0, 0.0)
		var count := 6
		for i in count:
			var x := lerpf(span.x + 0.06, span.y - 0.06, i / float(count - 1))
			body.cbox(
				Vector3(x, ROOF_H + 0.07, 0.0),
				Vector3(0.07, 0.025, 0.66),
				0.0,
				Basis(Vector3.BACK, 0.35)
			)
	for s: float in [-1.0, 1.0]:
		dark.slab(5.18, 7.0, ROOF_H - 0.01, ROOF_H + 0.01, 0.34, s * 0.86, 0.0)
		body.slab(5.21, 6.97, ROOF_H - 0.01, ROOF_H + 0.045, 0.31, s * 0.86, 0.015)
		body.rod(Vector3(5.6, ROOF_H + 0.05, s * 0.86), Vector3.UP, 0.21, 0.04, 16, 0.01)
		for x: float in [5.5, 6.6]:
			body.slab(x - 0.07, x + 0.07, ROOF_H, ROOF_H + 0.07, 0.035, s * 1.2, 0.01)
		# Troop periscopes ahead of the hatches.
		body.slab(4.86, 5.02, ROOF_H - 0.01, ROOF_H + 0.07, 0.09, s * 0.95, 0.012)
	dark.openness = 1.0


## Rear plate: two troop doors on dark joints, hinges and handles, the left door's firing port,
## lights, and on the raked lower plate the intake grilles and round covers of the two water jets.
static func _rear(h: MeshKits) -> void:
	var body := h.k(&"body")
	var dark := h.k(&"dark")
	var steel := h.k(&"steel")
	var up := Vector3(REAR_X - 6.88, 1.0 - 0.52, 0.0).normalized()
	var out := Vector3(up.y, -up.x, 0.0)
	var foot := Vector3(6.88, 0.52, 0.0)
	for s: float in [-1.0, 1.0]:
		dark.openness = 0.3
		dark.slab(REAR_X - 0.01, REAR_X + 0.008, 1.02, 1.79, 0.35, s * 0.36, 0.0)
		dark.openness = 1.0
		body.slab(REAR_X - 0.01, REAR_X + 0.03, 1.045, 1.77, 0.325, s * 0.36, 0.01)
		for hh: float in [1.2, 1.6]:
			dark.slab(REAR_X, REAR_X + 0.05, hh - 0.04, hh + 0.04, 0.08, s * 0.7, 0.01)
		steel.rod(Vector3(REAR_X + 0.045, 1.6, s * 0.2), Vector3.BACK, 0.013, 0.16, 6)
		# Tail light, convoy lights on their plate.
		h.k(&"red_lens").rod(Vector3(REAR_X + 0.02, 1.66, s * 1.12), Vector3.RIGHT, 0.045, 0.06, 10)
		body.slab(REAR_X, REAR_X + 0.025, 1.3, 1.54, 0.07, s * 1.31, 0.008)
		for hh: float in [1.36, 1.48]:
			dark.rod(Vector3(REAR_X + 0.028, hh, s * 1.31), Vector3.RIGHT, 0.035, 0.02, 10)
		# Water jet: louvred intake inboard, round outlet cover outboard.
		var face := [
			Vector2(-0.27, 0.08), Vector2(0.27, 0.08), Vector2(0.27, 0.42), Vector2(-0.27, 0.42)
		]
		var at := foot + Vector3(0, 0, s * 0.4)
		dark.openness = 0.2
		dark.plate(face, at, Vector3.BACK, up, out, -0.02, 0.006, 0.0)
		dark.openness = 1.0
		var lean := Basis(Vector3.BACK, atan2(-up.x, up.y))
		for i in 5:
			body.cbox(
				at + up * (0.11 + i * 0.07) + out * 0.015, Vector3(0.03, 0.028, 0.54), 0.0, lean
			)
		for z: float in [-0.27, 0.27]:
			body.cbox(
				at + up * 0.25 + out * 0.015 + Vector3(0, 0, z),
				Vector3(0.04, 0.38, 0.03),
				0.0,
				lean
			)
		var jet := foot + up * 0.21 + Vector3(0, 0, s * 0.9)
		dark.rod(jet + out * 0.005, out, 0.18, 0.05, 18)
		body.rod(jet + out * 0.03, out, 0.15, 0.04, 18, 0.01)
		steel.rod(jet + out * 0.03 + up * 0.17, Vector3.BACK, 0.03, 0.14, 8)
	dark.rod(Vector3(REAR_X + 0.032, 1.46, -0.36), Vector3.RIGHT, 0.075, 0.014, 14)
	body.rod(Vector3(REAR_X + 0.038, 1.46, -0.36), Vector3.RIGHT, 0.055, 0.02, 14)


# --- Turret -------------------------------------------------------------------------------------


## Low round turret: the rear shell is a cone cut flat at the gun slot, two raked spaced-armour
## cheeks stand ahead of the cut, the gun mount fills the slot between them.
static func _turret(t: MeshKits) -> void:
	var body := t.k(&"body")
	var dark := t.k(&"dark")
	var rims := []
	for r: float in [TURRET_R0, TURRET_R1]:
		var limit := acos((SLOT_X - TURRET_X) / r)
		var rim := []
		for i in 21:
			var a := lerpf(-limit, limit, i / 20.0)
			rim.append(Vector2(TURRET_X + cos(a) * r, sin(a) * r))
		rims.append(rim)
	body.loft(rims[0], rims[1], ROOF_H - 0.01, TURRET_ROOF_H, 0.02)
	var z0: float = absf(rims[0][0].y)
	var z1: float = absf(rims[1][0].y)
	for s: float in [-1.0, 1.0]:
		var low := [
			Vector2(SLOT_X, s * SLOT_HW),
			Vector2(2.54, s * SLOT_HW),
			Vector2(2.68, s * 0.7),
			Vector2(SLOT_X, s * z0),
		]
		var high := [
			Vector2(SLOT_X, s * SLOT_HW),
			Vector2(2.82, s * SLOT_HW),
			Vector2(2.88, s * 0.58),
			Vector2(SLOT_X, s * z1),
		]
		body.loft(low, high, ROOF_H - 0.01, TURRET_ROOF_H, 0.015)
		# Stowage straps down the rear shell.
		for deg: float in [25.0, 60.0, 92.0]:
			var a := deg_to_rad(deg)
			var out := Vector3(cos(a), 0.0, s * sin(a))
			var centre := Vector3(TURRET_X, 0.0, 0.0)
			(
				dark
				. tube(
					[
						centre + out * (TURRET_R0 - 0.02) + Vector3.UP * 1.84,
						centre + out * (TURRET_R1 + 0.02) + Vector3.UP * 2.17,
					],
					0.018,
					5
				)
			)
		# Whip antenna bases on the rear quarters (the whips themselves are left off).
		var base := (
			Vector3(TURRET_X, 0.0, 0.0)
			+ Vector3(cos(0.75), 0.0, s * sin(0.75)) * (TURRET_R0 + 0.01)
		)
		body.cbox(base + Vector3.UP * 2.0, Vector3(0.16, 0.05, 0.16), 0.01)
		dark.rod(base + Vector3.UP * 2.09, Vector3.UP, 0.045, 0.16, 10, 0.015)
		dark.rod(base + Vector3.UP * 2.28, Vector3.UP, 0.016, 0.26, 6)
	dark.openness = 0.3
	dark.slab(2.6, SLOT_X, ROOF_H - 0.01, ROOF_H + 0.02, SLOT_HW, 0.0, 0.0)
	dark.openness = 1.0
	# Infrared illuminator on the right cheek beside the gun.
	body.slab(2.72, 3.0, 2.0, 2.1, 0.05, 0.52, 0.01)
	dark.rod(Vector3(2.69, 2.11, 0.52), Vector3.RIGHT, 0.105, 0.28, 14, 0.02)
	t.k(&"glass").rod(Vector3(2.545, 2.11, 0.52), Vector3.RIGHT, 0.08, 0.01, 14)


## 2 x 3 902V smoke launchers in a row on the cheeks' outer faces, aimed forward and up; their roots
## are inside the armour. Dark caps.
static func _smoke_launchers(t: MeshKits) -> void:
	var tube := [
		Vector2(0.0, 0.36),
		Vector2(0.052, 0.36),
		Vector2(0.052, 0.27),
		Vector2(0.045, 0.26),
		Vector2(0.045, 0.0),
		Vector2(0.0, 0.0)
	]
	for s: float in [-1.0, 1.0]:
		var dir := Vector3(-0.72, 0.52, s * 0.42).normalized()
		var aim := Frame.axis_basis(dir)
		for q: Vector2 in [Vector2(2.94, 0.62), Vector2(3.06, 0.74), Vector2(3.18, 0.85)]:
			var c := Vector3(q.x, 1.94, s * q.y)
			t.k(&"body").lathe(c, aim, tube, 10)
			t.k(&"dark").rod(c + dir * 0.365, dir, 0.047, 0.03, 10, 0.006)


## Roof: commander's cupola with the searchlight on the right, gunner's hatch and the tall sight box
## on the left.
static func _turret_roof(t: MeshKits) -> void:
	var body := t.k(&"body")
	var dark := t.k(&"dark")
	var glass := t.k(&"glass")
	var top := TURRET_ROOF_H
	for s: float in [-1.0, 1.0]:
		var c := Vector3(3.86, top, s * 0.44)
		body.rod(c + Vector3.UP * 0.02, Vector3.UP, 0.34, 0.08, 20, 0.015)
		dark.rod(c + Vector3.UP * 0.06, Vector3.UP, 0.29, 0.02, 20)
		body.rod(c + Vector3.UP * 0.08, Vector3.UP, 0.27, 0.04, 20, 0.015)
		for deg: float in [-50.0, 0.0, 50.0]:
			var a := deg_to_rad(deg)
			var at := c + Vector3(-cos(a), 0.0, sin(a)) * 0.33 + Vector3.UP * 0.06
			body.cbox(at, Vector3(0.09, 0.1, 0.16), 0.012, Basis(Vector3.UP, a))
			glass.cbox(
				at + Vector3(-cos(a), 0.0, sin(a)) * 0.046 + Vector3.UP * 0.01,
				Vector3(0.01, 0.045, 0.11),
				0.0,
				Basis(Vector3.UP, a)
			)
	# Gunner's combined sight (left) with its window, smaller day sight beside it.
	body.slab(3.2, 3.46, top - 0.02, 2.42, 0.14, -0.5, 0.025)
	glass.slab(3.19, 3.205, 2.27, 2.38, 0.1, -0.5, 0.0)
	body.slab(3.2, 3.42, top - 0.02, 2.33, 0.08, -0.14, 0.02)
	glass.slab(3.19, 3.205, 2.24, 2.31, 0.055, -0.14, 0.0)
	# OU-3 searchlight on its fork ahead of the cupola.
	body.slab(3.34, 3.48, top - 0.01, top + 0.05, 0.12, 0.5, 0.012)
	dark.rod(Vector3(3.41, 2.325, 0.5), Vector3.RIGHT, 0.125, 0.16, 16, 0.03)
	t.k(&"lens").rod(Vector3(3.328, 2.325, 0.5), Vector3.RIGHT, 0.1, 0.01, 16)
	for s: float in [-1.0, 1.0]:
		dark.slab(3.39, 3.43, top + 0.03, 2.35, 0.012, 0.5 + s * 0.13, 0.004)


# --- Gun ----------------------------------------------------------------------------------------


## On `Turret/Gun`: the round dark-covered mount in the slot, the thick 100 mm
## barrel and beside it on the right the 30 mm one, slim and dark behind, in a jacket near its
## muzzle where a clamp ties both barrels. Everything behind the trunnions stays inside the shell.
static func _gun_meshes(frame: Frame, to_gun: Transform3D) -> Dictionary:
	var g := MeshKits.new(frame, to_gun)
	var body := g.k(&"body")
	var dark := g.k(&"dark")
	var axis := TRUNNION.y
	var length := TRUNNION.x + GUN_OVERHANG
	var left := Frame.axis_basis(Vector3.LEFT)
	dark.rod(Vector3(TRUNNION.x, axis, 0.0), Vector3.BACK, 0.185, SLOT_HW * 2.0 - 0.02, 18)
	(
		body
		. lathe(
			Vector3(TRUNNION.x, axis, 0.0),
			left,
			[
				Vector2(0.0, length),
				Vector2(0.068, length),
				Vector2(0.075, length - 0.012),
				Vector2(0.075, length - 0.56),
				Vector2(0.088, length - 0.57),
				Vector2(0.088, length - 0.66),
				Vector2(0.07, length - 0.67),
				Vector2(0.07, length - 1.3),
				Vector2(0.082, length - 1.31),
				Vector2(0.082, length - 1.38),
				Vector2(0.066, length - 1.39),
				Vector2(0.066, 0.52),
				Vector2(0.1, 0.5),
				Vector2(0.115, 0.36),
				Vector2(0.115, 0.1),
				Vector2(0.0, 0.1),
			],
			18
		)
	)
	dark.openness = 0.05
	dark.rod(Vector3(-GUN_OVERHANG, axis, 0.0), Vector3.RIGHT, 0.054, 0.006, 16)
	dark.openness = 1.0
	var coax := Vector3(TRUNNION.x, axis + COAX.x, COAX.y)
	var coax_length := length - 0.57
	(
		body
		. lathe(
			coax,
			left,
			[
				Vector2(0.0, coax_length),
				Vector2(0.042, coax_length),
				Vector2(0.052, coax_length - 0.02),
				Vector2(0.052, coax_length - 0.78),
				Vector2(0.034, coax_length - 0.82),
				Vector2(0.0, coax_length - 0.82),
			],
			12
		)
	)
	dark.rod(coax + Vector3.LEFT * 0.9, Vector3.RIGHT, 0.03, 1.6, 10)
	dark.rod(coax + Vector3.LEFT * (coax_length + 0.03), Vector3.RIGHT, 0.026, 0.07, 10)
	body.rod(coax + Vector3.LEFT * 0.32, Vector3.RIGHT, 0.055, 0.4, 10, 0.012)
	# Clamps between the barrels at both ends of the jacket.
	for at: float in [length - 0.615, length - 1.345]:
		body.cbox(
			Vector3(TRUNNION.x - at, axis + COAX.x * 0.5, COAX.y * 0.5),
			Vector3(0.07, 0.07, 0.12),
			0.01
		)
	# Coaxial PKT on the left of the mount.
	dark.rod(Vector3(2.7, axis + 0.04, -0.2), Vector3.RIGHT, 0.022, 0.4, 8)
	return g.commit_all()
