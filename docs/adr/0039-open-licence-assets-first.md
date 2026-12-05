# ADR 0039: Open-licence assets first for realism – CC-BY allowed, 300 MB budget

- **Status**: accepted
- **Date**: 2026-12-05
- **Amends**: ADR 0011 (licence, budget); its layout, manifest and download rules stay

## Context

The human compared the battle with reference shots of modern military games (2026-12-05, TASK-249..253): our textures look poor and repetitive. Most ground, crop, grass and leaf textures are generated in GDScript (`CropTexture`, `GrassTexture`, `LeafTexture`, `DetailTexture`), and the terrain has only 7 downloaded ground layers. The reference look comes from photoscanned materials and artist-made plants. ADR 0011 allows CC0 only and caps `assets/third_party/` at 80 MB (39 MB used). Both limits would block TASK-250 / 252 / 253.

## Decision

The human's decision, 2026-12-05:

1. **Open assets first.** In every visual realism task (terrain, field and ground materials, grass, crops, shrubs, trees, rocks, props, buildings, sky, sound), the default is a downloaded open-licence asset: a photoscan texture or a vegetation / prop model.
   - Procedural generation stays for what data drives (rows from `CropLook`, parcel masks, hash placement, tints) and for what no suitable asset exists.
   - A new procedural texture needs a line in the task file saying which sources were searched and why none fit.
2. **Licences: CC0-1.0, CC-BY-3.0 and CC-BY-4.0.**
   - **Excluded:** share-alike (CC-BY-SA), non-commercial (NC), no-derivatives (ND), GPL and editorial / "free for personal use" licences.
   - **Excluded:** assets bound to one engine's store licence, e.g. assets licensed for Unreal Engine only.
   - **Sources:** Poly Haven, ambientCG, Quaternius, Kenney, OpenGameArt (licence checked per file). Sketchfab is allowed when the file's own licence is CC0 or CC-BY.
3. **CC-BY attribution.**
   - The manifest entry carries the author and source URL as before. If the files were changed (renamed maps, resized, repacked), `notes` says so; CC-BY asks for changes to be indicated.
   - The game must show the credits to the player. The task that adds the **first** CC-BY asset also adds the credits list to the shipped game, e.g. a Credits page in the main menu generated from `credits.json`. Until then only CC0 assets ship.
4. **Unit models stay procedural** (unchanged from ADR 0011). Open textures (camouflage paint, metal, rubber, canvas) may be used on them.
5. **Budget: 300 MB** under `assets/third_party/`, no Git LFS. Images ≤ 2048 px on the longer side and HDRI ≤ 4096 px as before. Revisit LFS when the budget is reached.
6. `tests/unit/test_third_party_assets.gd` enforces the licence list and budget.

## Consequences

- (+) Photographic ground, crop and grass materials and real plant models become the normal path to the reference look.
- (+) The CC-BY pool (e.g. many scanned plants and materials) is several times larger than CC0 alone.
- (−) Shipping needs an in-game credits list as soon as a CC-BY asset is used.
- (−) The repository grows faster: first clone and the Windows mirror sync get slower, and `.import` files multiply.
- (−) Style consistency between downloaded and procedural parts is a review point, as in ADR 0011.
