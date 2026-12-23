# BMP-3 – model blueprint

Model: `src/presentation/models/bmp_3.gd`, built with `MeshKit` / `MeshKits`; tracks and wheels from
`parts/tracked_running_gear.gd` (kit wheels and shoes, `skirt_panels = 0`), metre -> model conversion
and turret pivots from `parts/vehicle_frame.gd`. Materials: `Frame.kit_tank_materials`. No shared part
was changed.

## Scale and how the photos were measured

Real hull 7.14 m, 7.20 m with the gun, 3.15 m wide, 2.45 m high. `K = 0.1` model units per metre, the
muzzle-to-rear length centred on x = 0 (origin x = 3.54 m).

`side_1.jpg` is a telephoto shot from the left front: the first and last road wheels are the same height
(~136 px), so distances along the hull are nearly linear. Near bow corner at 590 px, rear corner at
1780 px = 7.14 m gives 167 px/m along the hull and ~210 px/m vertically (roof 1.8 m). Positions off the
hull side's plane carry an error of about 0.1 m; heights and widths inside the outline are estimates
cross-checked on the three-quarter photos.

- Road wheels at 880, 1012, 1165, 1297, 1412, 1557 px -> x 1.74, 2.53, 3.45, 4.24, 4.93, 5.80 (uneven).
- Barrel: the muzzle is ~30 px across at ~200 px/m -> diameter 0.15 m; ~0.13-0.14 m behind the clamp.
  The exposed length is ~2.75 m.

Parts are in vehicle metres: `x` from the nose backwards, `h` above the ground, `z` + = right.

## Pivots and anchors

| Node | Where | Notes |
|---|---|---|
| `Wheel0..5` / `Wheel6..11` | right / left road wheels, h 0.395, z ±1.34, r 0.31 | |
| `Wheel12..13` / `Wheel14..15` | idlers x 1.12, h 0.71 / sprockets x 6.62, h 0.70 | |
| `Turret` | ring centre x 3.6, h 1.8, wall r 1.1 -> 0.93 | full traverse |
| `Turret/Gun` | trunnions x 2.98, h 2.0 | -5..+60° |
| `Turret/Gun/Muzzle` | x -0.11, h 2.0 | 0.05 m in front of the 100 mm muzzle |
| `Exhaust` (Marker3D) | x 6.6, h 1.55, z +1.5 | grille on the right side |
| `Dust_L` / `Dust_R` | x 6.62, h 0.02, z ∓1.34 | under the sprockets |

## Parts (metres)

| Part | x | h | z / half width | Material | Built with |
|---|---|---|---|---|---|
| Upper hull | 0.06 – 7.08 | 1.12 – 1.8, nose 1.5 | ±1.17 at the nose, ±1.45 from x 2.47 | body | `stack` |
| Tub between the tracks | 0.3 – 7.08 | 0.45 – 1.2 | ±1.1 | body | `profile` |
| Bow plate: trim vane over blade | 0 – 0.5 | 1.5 -> 0.9 | ±1.24 -> ±1.14 | body on a dark joint | `stack` |
| Fenders with ribs and flaps | 0.65 – 7.14 | 1.22, panel 0.19 deep | 1.08 – 1.575 | body | `plate`, `cbox` |
| Track | loop round all wheels | 0 – 1.04 | 1.15 – 1.53 | track | shared gear, 0.17 m shoes, plus straight inner bands (`_track_band`) |
| Shock absorbers, stations 1, 2, 6 | | 0.46 – 1.1 | ±1.16 | dark / steel | `rod` |
| Bow PKTs, guard bars | 0.87 – 1.75 | 1.53 | on the shoulder | body / dark | `rod`, `tube` |
| Headlights, hatches, periscopes | 0.26 – 2.2 | on the glacis | | body / dark / lens / glass | |
| Exhaust grille (right), log (left) | 6.1 – 7.0; 2.6 – 5.8 | 1.43 – 1.67; 1.825 | side | dark, body | |
| Marking plate | 4.45 – 4.85 | 1.38 – 1.6 | both sides | accent | |
| Raised engine deck, roof hatches | 4.8 – 7.02 | 1.8 – 1.88 | ±0.42; ±0.55 – 1.17 | body / dark | |
| Doors, port, lights, water jets | 6.88 – 7.14 | 0.52 – 1.79 | | body / dark / steel / red_lens | |
| Turret shell | 3.05 – 4.7 | 1.8 – 2.2 | | body | `loft`, cut flat at the gun slot |
| Cheeks (spaced armour) | 2.54 – 3.05 | 1.8 – 2.2 | ±0.36 – 0.95 | body | `loft` |
| Smoke launchers 2 × 3 | from 2.94 / 3.06 / 3.18 | 1.94 up | | body, dark caps | roots inside the cheeks |
| Cupola, hatch, sights, searchlight | 3.2 – 4.2 | 2.2 – 2.45 | ±0.44 | body / dark / glass / lens | |
| Mount (on Gun) | 2.98 | 2.0, r 0.185 | ±0.35 | dark | fills the slot at every elevation |
| 100 mm barrel (on Gun) | -0.06 – 2.88 | r 0.066 – 0.088 | 0 | body | one `lathe` |
| 30 mm barrel (on Gun) | 0.5 – 2.88 | 2.03, r 0.03, jacket 0.052 | +0.135 | dark, jacket body | two clamps to the 100 mm |

The inner track bands are hidden up close. The track mesh held nothing but tiny thin shoes, which
`MeshLods` can only keep whole or drop altogether; with a long part in the mesh the coarse levels drop
the shoes and keep the bands (battle-view mesh 11 160 -> 3 870 triangles).

Final render: 7.2 × 3.15 × 2.45 m, +0.0 % on all three; 31 750 triangles, `far_triangles` 12 830 in
`render_unit.sh` (model scale), 2 draws at rest.

## Silhouette features

1. **Low flat hull, small central turret, thick short barrel with the slim 30 mm beside it** – see the
   table; the gun slot between the cheeks is open upwards, so +60° cuts into nothing.
2. **6 road wheels, front idler, rear sprocket, 3 return rollers, shock absorbers at 1, 2 and 6**.
3. **Glacis, trim vane and blade across the bow, bow MGs** – two plates split by a dark line.
4. **Spaced armour and 3 smoke launchers per side**.
5. **Flat rear with two doors, engine deck, two water jets** – louvred intakes and round covers.

## Deliberate deviations

- The whip antennas are bases with a short stub: full whips would break the 2.45 m height.
- The searchlight sits lower than in the photos, so that the model's top stays at the catalog's 2.45 m.
- All hatches closed, no straps on the log, no shovel or tow ropes.
- No `Barrel` pivot: the catalog entry declares no `gun_recoil`.
