# KTO Rosomak (Hitfist-30P) – model blueprint

Model: `src/presentation/models/rosomak.gd`, built with `MeshKit` / `MeshKits` (chamfered
primitives, RGB vertex masks for the weathering paint) like the tanks; shared wheels
`src/presentation/models/parts/wheeled_running_gear.gd` (`WheeledRunningGear.add_pivots`, no new
options needed); metre -> model conversion `src/presentation/models/parts/vehicle_frame.gd`
(`add_turret` / `add_gun` for the `turret_traverse` pivots). Materials: `Frame.kit_tank_materials`
(faction camo `body`, faction `accent`, weathered `dark`, PBR `steel` / `rubber` / `glass`, `lens`,
`red_lens`).

Reference: `side_1.jpg` (clean left side, Warsaw 2013), measured at ~203 px/m (nose x 165 px, rear
plate x 1745 px = 7.77 m; ground at y 1140). `three_quarter_1.jpg` / `three_quarter_2.jpg` for the
nose, headlights, deck and mirrors, `rear_1.jpg` for the rear plate, ramp, water jets and turret
rear.

## Scale

Real 7.77 × 2.83 × 2.99 m (hull length, width over the chine, height to the turret sights). `K =
0.1` model units per metre (1 unit = 10 m, the catalog scale); the hull is centred on x = 0
(`vehicle_frame()` origin at x = 3.885 m). The gun does not reach past the nose (level muzzle at
x 1.45 m). Render: 7.87 × 2.86 × 3.0 m (+1.3 % / +1.0 % / +0.3 %: nose lights, rear ramp hinges
and the marker lights stand proud of the nominal hull).

Parts are in vehicle metres: `x` from the nose backwards, `h` above the ground, `z` positive =
right.

## Pivots and anchors

| Node | Where | Notes |
|---|---|---|
| `Wheel0..3` / `Wheel4..7` | left / right; axles x 1.91, 3.37, 5.06, 6.44; h 0.63; z ±1.2 | `wheels`; one mesh set per side shared by its 4 pivots |
| `Turret` | ring centre x 4.9 on the roof h 2.36; ring radius 0.9 | `turret_traverse`, full traverse |
| `Turret/Gun` | trunnions x 4.05, h 2.66 (level) | elevation −10..+60°; mantlet, sleeve, barrel, coax port |
| `Turret/Gun/Muzzle` | x 1.40, h 2.66 | 0.05 m in front of the muzzle brake |
| `Exhaust` (Marker3D) | x 2.3, h 2.0, z +1.37 | power pack exhaust grille, front right of the hull side |
| `Dust_L` / `Dust_R` | x 7.01, h 0.02, z ∓1.2 | behind the rear tyres |

## Parts (metres)

| Part | x (from nose) | h | z / half width | Material | Built with |
|---|---|---|---|---|---|
| Hull | 0 – 7.77 | belly 0.55, chine 1.5–1.62, roof 2.36 | chine ±1.415, roof ±1.2, belly ±0.58 | body | `stack` of 7 convex octagonal cross-sections (`_ring`) |
| Nose face | 0 | 1.5 – 1.86 | ±0.85 – 1.1 | body | first ring; headlight recesses (dark) with 3 lenses per side, number plate (accent) |
| Lower glacis | 0 – 0.85 – 1.45 | 1.5 → 0.74 → 0.58 | | body | rings 0–2 |
| Upper glacis / front deck | 0 – 1.45 – 2.75 | 1.86 → 2.1 → 2.34 | ±0.95 → ±1.2 | body | `_top_h(x)` |
| Wheels | axles above, r 0.63, tyre 0.38 wide | | track ±1.2 | rubber / body / dark | `WheeledRunningGear` (18 sides, 16 lugs, 10 bolts, hub cap) |
| Fairings between wheels | 2.31–2.97, 5.42–6.08 | 1.08 – 1.5 | ±1.30 | dark | inverted triangle `plate`s |
| Add-on armour panels | 2.9 – 7.72 in 5 panels | 1.69 – 2.29 | on the leaning upper side | body | `cbox` leaning 16° |
| Marking plate | 6.6 | 2.1 | upper side | accent | one per side |
| Chine strip, marker lights | 1.8 – 7.4 | 1.54 – 1.6 | ±1.415 | body / lens / red_lens | |
| Driver's hatch + 3 periscopes | 1.6 – 2.25 | front deck | −0.62 | body / dark / glass | `lathe` tilted with the deck |
| Power pack grilles, air intake box | 1.56 – 3.15 | deck – 2.48 | +0.2 … +1.04 | dark / body | |
| Mirrors | 0.55 | 2.27 – 2.58 | ±1.26 | steel arm / dark head | |
| Roof hatches, stowage boxes | 6.15 – 7.25 / 3.3 – 3.9 | 2.36 – 2.46 | ±0.5 / ±0.95 | body / steel | |
| Rear ramp, door, hinges | 7.77 – 7.84 | 1.0 – 2.18 | ±0.68 | body / dark | slabs + rods |
| Tail lights, water-jet tunnels, pintle | 7.57 – 7.83 | 0.72 – 2.08 | ±0.95 / ±1.0 | lens / red_lens / dark / steel | |
| Turret shell | 3.95 – 6.0 base, 4.25 – 5.92 roof | 2.34 – 2.84 | ±1.0 base, ±0.8 roof | body | `loft` of chamfered octagons |
| Gun slot | 3.96 – 4.3 | 2.48 – 2.8 | ±0.2 | dark | |
| Roof hatches (2) | 5.3 | 2.84 – 2.89 | ±0.42 | body / steel | |
| Gunner's sight head | 4.5 – 4.85 | to 2.99 | −0.5 | body / glass | sets the catalog height |
| Commander's periscopes, sensor/antenna bases | 4.75 / 5.8 | to 2.92 | +0.3 … +0.62 / ±0.6 | dark / glass | antenna whip itself not modelled (thinner than 1 cm) |
| Turret rear stowage box | 5.95 – 6.2 | 2.45 – 2.75 | ±0.6 | body | |
| Smoke launchers 6 × 81 mm | 4.2 – 4.28 | 2.56 – 2.76 | ±0.66 … ±0.9 | dark | 3 tube `lathe`s per side on a bracket, aimed forward/up/out |
| Mantlet (on Gun) | 3.82 – 4.2 | 2.52 – 2.8 | ±0.16 | body | |
| Mk 44 barrel (on Gun) | 4.05 → 1.45 | 2.66 | r 0.07 sleeve to x 3.15, r 0.034 barrel, r 0.05 muzzle brake | dark | one `lathe` |

## Silhouette features

1. **Long flat-sided 8×8 hull, four large evenly sized wheels per side** – the stacked hull with the
   chine at 1.5–1.62 m and the four 1.26 m tyres at the photo's axle positions (spacing 1.46 / 1.69 /
   1.38 m).
2. **Sloped boat-like nose; driver hatch front left, power pack front right** – rings 0–2 (narrow
   nose face, long lower glacis to the belly, upper glacis up to the deck); driver's hatch with
   periscopes at z −0.62, grilles and the raised air intake box on the right.
3. **Compact two-man Hitfist-30P turret centred on the roof with a long thin 30 mm barrel** – the
   lofted octagonal turret (2.05 × 2.0 m) at x 3.95–6.0, the thin Mk 44 barrel reaching x 1.45.
4. **Six 81 mm smoke grenade launchers on the turret** – three dark tubes per front cheek.
5. **High flat roof over the troop compartment with roof hatches; powered rear ramp with a small
   door** – roof flat at 2.36 m from x 3.25 to the rear, two roof hatches, the ramp panel with its
   offset door and hinges on the rear plate.

## Deliberate deviations

- The antenna whips and wire guards are not modelled (thinner than 1 cm: render rules).
- Turret traversed to the rear with full depression (−10°) lets the barrel dip slightly into the
  rear roof (the real vehicle's depression is limited over the rear deck; the game's turret pose
  has no traverse-dependent limit).
- The ramp's hinges, nose lenses and number plate add ~0.1 m to the length (7.87 m vs 7.77 m).
