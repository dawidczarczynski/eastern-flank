# BTR-82A – model blueprint

Model: `src/presentation/models/btr_82a.gd`, built with `MeshKit` / `MeshKits` like the Rosomak;
shared wheels `parts/wheeled_running_gear.gd` (`WheeledRunningGear.add_pivots`, with
`inflation_hub`), metre -> model conversion and turret pivots `parts/vehicle_frame.gd`. Materials:
`Frame.kit_tank_materials`. No shared part was changed.

## Scale and how the photo was measured

Real 7.58 × 2.985 × 3.025 m, track 2.44 m, clearance 0.475 m (manufacturer's board, `detail_1.jpg`).
`K = 0.1` model units per metre, hull centred on x = 0 (origin x = 3.79 m).

`side_1.jpg` is a close-up photo, so the scale depends on the depth of the part. Nose x 38 px,
rear x 1870 px = 7.58 m gives ~242 px/m at the nose corner. The camera distance is an estimate
(~6.7 m from the wheel faces, ~1.3 m high), chosen so the turret top comes out at the real height:
~253 px/m at the wheels, ~236 at the roof edge, ~209 at the centre line (barrel). Lengths off the
hull's own plane therefore carry an error of a few percent.

Barrel (centre line, ~209 px/m): muzzle at 287 px → x 0.58 m, i.e. **2.72 m ahead of the
trunnions**; thickness 12 px in front of the clamp band (Ø 0.057 m), 14.5 px behind it (Ø 0.069),
17.5 px at the sleeve (Ø 0.084; Ø ~0.11 from `three_quarter_1.jpg`); clamp band 0.53 m behind the
muzzle. The model uses Ø 0.066 / 0.074–0.082 / 0.112, rounded up so the barrel never reads thinner
than in the photo.

Final render: 7.6 × 3.0 × 3.0 m, +0.1 % / +0.1 % / −0.2 % against the catalog; 25 304 triangles.

Parts are in vehicle metres: `x` from the nose backwards, `h` above the ground, `z` + = right.

## Pivots and anchors

| Node | Where | Notes |
|---|---|---|
| `Wheel0..3` / `Wheel4..7` | left / right; axles x 1.52, 2.91, 4.72, 6.11; h 0.59; z ±1.22 | gaps 1.39 / **1.81** / 1.39 |
| `Turret` | ring centre x 2.82, h 2.1, ring r 0.9 | `turret_traverse`, full traverse |
| `Turret/Gun` | trunnions x 3.3, h 2.64 (level) | −7..+70° |
| `Turret/Gun/Barrel` | identity at the gun pivot | `gun_recoil` 0.5 m, slides into the sleeve |
| `Turret/Gun/Muzzle` | x 0.53, h 2.64 | 0.05 m in front of the muzzle |
| `Exhaust` (Marker3D) | x 7.45, h 1.88, z +1.16 | right silencer's outlet |
| `Dust_L` / `Dust_R` | x 6.64, h 0.02, z ∓1.22 | behind the rear tyres |

## Parts (metres)

| Part | x | h | z / half width | Material | Built with |
|---|---|---|---|---|---|
| Upper hull | 0 – 7.5 | fender 1.25, chine 1.31, roof edge 2.0, roof 2.1, engine deck 1.98 | chine ±1.4925, edge ±1.02, roof ±0.8 | body | `stack` of 9 rings |
| Bow wedge (flat front plate) | 0 – 0.96 | 1.5 → 0.66 | ±0.915 → ±1.4 | body | `stack` |
| Tub between the wheels | 0.6 – 7.2 | 0.475 – 1.29 | ±0.8 / ±0.96 | body | `stack` (open wheel arches) |
| Stern wedge (rear plate) | 6.6 – 7.5 | 0.58 – 1.33 | ±1.03 → ±1.46 | body | `stack` |
| Sponson under the door, small ones in the axle pairs, V steps | 3.32 – 4.32; 2.2, 5.4 | 0.72 – 1.27 | to ±1.42 / ±1.2 | body | `stack`, `tube` |
| Side door | 3.47 – 4.19 | 1.31 – 1.86 (leaning 35°) | upper side | body on a dark joint | `cbox` |
| Firing ports, access panels, grab rails, vision blocks | | 1.5 – 2.05 | upper side | body / dark / glass | |
| Marking plate | 6.78 | 1.6 | upper side | accent | one per side |
| Trim vane, windscreen covers, periscopes, headlights, buffers, hooks | 0 – 1.58 | 1.1 – 2.1 | | body / dark / glass / lens / steel | |
| Hatches, searchlight, vent caps | 1.5 – 5.1 | 2.1 – 2.42 | | body / dark / lens | |
| Engine deck louvres, intake boxes | 5.5 – 7.32 | 1.98 – 2.15 | ±0.64 / ±0.86 | body / dark | |
| Exhaust silencers with front shields | 5.28 – 7.46 | 1.88, r 0.15 → 0.075 | ±1.1 – 1.15 | body / dark | `lathe`, `stack` |
| Rear trim plates, lights, jet panel and teardrop cover | 7.27 – 7.58 | 0.58 – 1.86 | ±0.88 | body / dark / lenses | `profile`, `plate` |
| Turret cone | 1.92 – 3.72 | 2.08 – 2.46 | r 0.9 → 0.68, rear cut low | body | `loft` |
| Cheeks | 2.66 – 3.42 | 2.08 – 2.86 | ±0.3 – 0.7 | body | `stack` |
| Smoke launchers 2 × 3 | 2.55 – 2.98 | 2.5 – 2.88 | ±0.38 – 0.6 | body, dark caps | `lathe`, roots inside the cheeks |
| Cradle, sleeve, receiver, night sight (on Gun) | 2.4 – 3.74 | 2.48 – 3.025 | ±0.33 | body / dark / glass | |
| PKTM (on Gun) | 2.24 – 3.36 | 2.64 | +0.79 | body / dark | on a trunnion boss from the right cheek |
| 2A72 barrel (on Barrel) | 0.58 – 2.9 | 2.64 | see above | dark | one `lathe` |

## Silhouette features

1. **8×8 boat hull** – sides slope in above and below the chine; axles in two pairs.
2. **Side door between axles 2 and 3** – framed door with its sponson and step below.
3. **Small turret far forward, long thin 2A72 barrel, PKTM** – see the table; the receiver sticks
   out behind the cheeks.
4. **Three smoke launchers per side** – on the front faces of the cheeks.
5. **Water jet** – teardrop cover on the raked lower rear plate, below the hanging trim plates; all have dark
   rims so they do not vanish in the camouflage.

## Deliberate deviations

- No snorkels, mirrors, antenna whip, tow ropes or side stowage boxes (`three_quarter_1/2.jpg` have
  them, `side_1.jpg` does not); all hatches closed.
- The 2A72 is modelled level; in `side_1.jpg` it is depressed by about 6°.
