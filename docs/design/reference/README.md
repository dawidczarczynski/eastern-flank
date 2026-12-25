# Regional reference photos (TASK-250a)

Photos of fields in NE Poland (Podlaskie, Suwalszczyzna; rapeseed and one ripe wheat from the south) that the crop palette is measured against. Picked by the agent on Wikimedia Commons and approved by the human on 2026-12-05. Used only as a colour reference in the docs; they are not game assets (ADR 0039 covers assets).

- `regions.json`: the measured rectangle (fractions of the photo: x0, y0, x1, y1) and crop kind of each region.
- `measured.json`: HSV percentiles per region and the per-kind ranges, written by `tools/reference_colours.sh` and read by `tests/unit/test_crop_palette.gd`.
- Re-measure: `tools/reference_colours.sh <dir>` where `<dir>` holds the linked-only photos below under their `cache` names (without it their old values are kept); overlays with the rectangles go to `.screenshots/reference/`.
- `look_regions.json`, `look_measured.json` (TASK-317a): hand-marked ground, wall (`wall_town`: fronts of seven ordinary town houses), vegetation, road and far-distance rectangles on the cinematic stills (`docs/design/look_references.md`, never committed) and on our renders, and the mean colour of each per look (`present`, `storm`, `haze`, `clear`, `rain`, `dusk`). Written by `tools/look_colours_main.gd`; no game code or test reads them.

## Committed photos (CC0 / CC BY; Commons thumbnails, 1920 px wide)

| File | Shows | Author | Licence | Source |
|---|---|---|---|---|
| `suwalszczyzna_aerial.jpg` | Drone view of Suwalszczyzna: meadows, pastures, fields, tree lines, village | Jon Worth | CC BY 2.0 | [20220623 Podlaskie Voivodeship Suwalszczyzna 001.jpg](https://commons.wikimedia.org/wiki/File:20220623_Podlaskie_Voivodeship_Suwalszczyzna_001.jpg) |
| `stubble_bales.jpg` | Stubble after baling, maize behind | Rakoon | CC0 | [20230808 123941 August 2023 in Podlaskie Voivodeship.jpg](https://commons.wikimedia.org/wiki/File:20230808_123941_August_2023_in_Podlaskie_Voivodeship.jpg) |
| `ripe_cereal_rajsk.jpg` | Ripe cereal, overcast, through a train window (orange cast) | Rakoon | CC0 | [20200804 144703 Rajsk.jpg](https://commons.wikimedia.org/wiki/File:20200804_144703_Rajsk.jpg) |
| `green_wheat_tykocin.jpg` | Green winter wheat, a lighter cereal field behind | Krzysztof Popławski | CC BY 4.0 | [Łan pszenicy ozimej i las we wsi Siekierki w gminie Tykocin.jpg](https://commons.wikimedia.org/wiki/File:%C5%81an_pszenicy_ozimej_i_las_we_wsi_Siekierki_w_gminie_Tykocin.jpg) |
| `maize.jpg` | Maize close up | Rakoon | CC0 | [20230803 105931 August 2023 in Podlaskie Voivodeship.jpg](https://commons.wikimedia.org/wiki/File:20230803_105931_August_2023_in_Podlaskie_Voivodeship.jpg) |
| `meadow_tracks.jpg` | Meadow with wheel tracks, bales, forest | Rakoon | CC0 | [6544 Field in Podlaskie Voivodeship, September 2019.jpg](https://commons.wikimedia.org/wiki/File:6544_Field_in_Podlaskie_Voivodeship,_September_2019.jpg) |
| `meadow_mown.jpg` | Meadow mown in strips, shrub clumps, bales | Rakoon | CC0 | [6546 September 2019 in Podlaskie Voivodeship.jpg](https://commons.wikimedia.org/wiki/File:6546_September_2019_in_Podlaskie_Voivodeship.jpg) |
| `rapeseed.jpg` | Flowering rapeseed (Opole region) | Ralf Lotys (Sicherlich) | CC BY 3.0 | [2012-04 Gmina Głubczyce 13.jpg](https://commons.wikimedia.org/wiki/File:2012-04_Gmina_G%C5%82ubczyce_13.jpg) |
| `ripe_wheat_sun.jpg` | Ripe wheat in sun before a combine (Opole region) | Ralf Lotys (Sicherlich) | CC BY 4.0 | [2013 Gmina Paczków 02 Kombajn zbożowy Bizon Z056.jpg](https://commons.wikimedia.org/wiki/File:2013_Gmina_Paczk%C3%B3w_02_Kombajn_zbo%C5%BCowy_Bizon_Z056.jpg) |

## Linked only (CC BY-SA: measured, not committed)

| Region | Shows | Licence | Source |
|---|---|---|---|
| `plough_dry_biechowo` | Dry ploughed field, grey-beige with wheel marks (Kujawy) | CC BY-SA 3.0 | [Biechowo - zaorane pole po rzepaku](https://commons.wikimedia.org/wiki/File:Biechowo_-_zaorane_pole_po_rzepaku._-_panoramio.jpg) |
| `plough_low_sun` | Ploughed field in low sun, warm brown | CC BY-SA 4.0 | [Ploughed field ~120818-U](https://commons.wikimedia.org/wiki/File:Ploughed_field_~120818-U.jpg) |
| `masuria_meadows_aerial` | Drone view of meadows, fields and forest by a lake (Masuria) | CC BY-SA 4.0 | [Dąbrówek 2025 aerial](https://commons.wikimedia.org/wiki/File:D%C4%85br%C3%B3wek_2025_aerial.jpg) |

## Measured ranges per kind (p10 of the lowest to p90 of the highest region)

| Kind | Regions | Hue | Saturation | Value |
|---|---|---|---|---|
| green | 2 | 0.152–0.228 | 0.34–1.00 | 0.26–0.88 |
| wheat | 2 | 0.069–0.131 | 0.34–0.80 | 0.48–1.00 |
| maize | 1 | 0.209–0.294 | 0.30–1.00 | 0.10–0.67 |
| stubble | 1 | 0.097–0.124 | 0.29–0.43 | 0.70–1.00 |
| rape | 1 | 0.140–0.208 | 0.78–1.00 | 0.25–0.76 |
| meadow | 5 | 0.124–0.220 | 0.37–0.79 | 0.32–0.61 |
| ploughed | 2 | 0.071–0.098 | 0.31–0.58 | 0.56–0.92 |

Value is the photo's exposure and light, not albedo: the palette test checks hue and saturation only (± 0.02 hue, ± 0.08 saturation).
