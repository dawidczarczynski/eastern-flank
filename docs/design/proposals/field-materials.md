# Field materials – look study (TASK-250a → pick for TASK-250c)

Status: **accepted 2026-12-05** – the human took the agent's recommendation (section 3) as is; TASK-250c implements it. Target look: [look_references.md](../look_references.md); regional photos and the measured palette: [reference/](../reference/README.md).

## 1. Palette pass (done in TASK-250a)

The same camera (`SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true`, focus 20,22, yaw 30) before and after the measured palette (`data/fields/crops.tres`, shader saturation boost 1.2 → 1.0):

| Camera distance | Before | After |
|---|---|---|
| ~600 m | ![](field-materials/before_600m.jpg) | ![](field-materials/after_600m.jpg) |
| ~150 m | ![](field-materials/before_150m.jpg) | ![](field-materials/after_150m.jpg) |
| ~45 m | ![](field-materials/before_45m.jpg) | ![](field-materials/after_45m.jpg) |

- **Green cereal:** lime (h 0.255, s 0.72) became a yellowish grey-green (h 0.18, s 0.46).
- **Plough:** red-brown (h 0.024) became brown (h 0.08, s 0.38).
- **Maize and meadow:** both less saturated.
- **Still flat:** each parcel stays one colour plate. That is TASK-250b (variation) and 250c (materials), not the palette.

## 2. Material candidates (CC0, Poly Haven)

ambientCG has no ploughed-field or stubble scans; Poly Haven has these. Swatches are the albedo tiled over a square patch seen from above, colour-matched to the new palette (no anti-tiling, no lighting).

| Texture | Real size | Sphere | Patch 5 m wide | Use |
|---|---|---|---|---|
| `farm_furrows` (Amal Kumar) | 2.1 m | ![](field-materials/polyhaven_farm_furrows.jpg) | ![](field-materials/swatch_furrows_5m.jpg) | plough: furrows with clods and a light / shade side (normal map) |
| `farm_soil` (Amal Kumar) | 2.0 m | ![](field-materials/polyhaven_farm_soil.jpg) | ![](field-materials/swatch_soil_5m.jpg) | harrowed soil; soil between rows of maize / rape / cereals |
| `dry_mud_field_001` (Rob Tuytel, Rico Cilliers) | 3.0 m | ![](field-materials/polyhaven_dry_mud_field_001.jpg) | ![](field-materials/swatch_drymud_5m.jpg) | dry ground under stubble, dry plough crust |
| `grass_ground` (Charlotte Baglioni) | 2.5 m | ![](field-materials/polyhaven_grass_ground.jpg) | ![](field-materials/swatch_grassground_5m.jpg) | short dry grass: mown meadow, stubble regrowth |
| `sparse_grass` (Amal Kumar) | 2.0 m | ![](field-materials/polyhaven_sparse_grass.jpg) | ![](field-materials/swatch_sparsegrass_5m.jpg) | thin grass on poor ground, field margins |

**Finding:** a 2 m scan looks right up close, but over a 25 m patch it repeats as a grid:

![farm_furrows tiled over 25 m](field-materials/swatch_furrows_25m.jpg)

So scans fix the 0–20 m look only. They need anti-tiling (two rotated samples, as the ground layers already have) and fade into the palette plus the 5–50 m variation of TASK-250b. They do not replace it.

## 3. Variants (pick one per crop kind, or one overall)

- **A – Procedural.** Rows, furrows and straw lines are drawn by the shader from `CropCatalog` data, as now, over the generic ground layers. TASK-250c only adds irregularity (clod noise, jittered straw lines) and a procedural normal for the light / shade side.
  - (+) No new assets, cheapest, every parameter in data.
  - (−) Up close it stays close to "corduroy"; ADR 0039 asks for a reason not to use a scan.
- **B1 – Photoscan furrows.** The plough uses `farm_furrows` (albedo + normal + roughness), its UVs turned to the parcel's row direction, with anti-tiling, fading to the palette from ~60 m.
  - (+) Real clods and furrow relief up close.
  - (−) Furrow spacing is fixed by the scan (~0.3 m), not by data.
- **B2 – Photoscan soil + procedural rows.** Soil, clods and straw come from scans (`farm_soil`, `dry_mud_field_001`, `grass_ground`). Rows, furrow spacing, tramlines and straw lines stay procedural from data on top. The light / shade side comes from a procedural furrow normal mixed with the scan normal.
  - (+) Real surface detail, with spacing and direction still data-driven.
  - (−) Two layers to tune; costs one more texture array sample.

**Agent's recommendation:**

| Kind | Variant | Material |
|---|---|---|
| Ploughed | **B1** | `farm_furrows`; the furrow look is what the plough is about |
| Stubble | **B2** | `dry_mud_field_001` with procedural straw lines |
| Maize, rapeseed, green / ripe cereal | **B2** | `farm_soil` between procedural rows (the soil shows only between rows up close; the plants of TASK-217d cover the rest) |
| Meadow | **A** | Keeps the existing grass ground layers (already CC0 scans); 250c adds 2–3 variants per layer, and mown stripes come from 250b |

Cost estimate: one more `Texture2DArray` sample in the crop branch of the terrain shader (B1 / B2 share it), plus ~10 MB of 1k textures in `assets/third_party/textures/` (CC0, credited).
