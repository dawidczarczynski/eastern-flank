# TASK-223j: River shape: width growing downstream, natural width variation, bends, confluence and lake mouths

- **Status**: blocked
- **Layers**: core (`WaterNetwork` widths) + presentation (reach mesh)
- **Depends on**: TASK-223e, TASK-223h
- **Sections**: ADR 0034 decisions 1-2, 4
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Rivers stop looking like a ribbon of constant width: small at the source, wider after every tributary, wider in bends and flared where they meet another river or a lake.

## Acceptance criteria (testable)

- [ ] Width where OSM has no measured width: from the upstream length of the network (Hack's-law style, data table in `WaterNetworkSettings`), never narrower downstream, clamped by class; a measured / tagged width always wins (tests).
- [ ] Natural variation ±15 % along the reach from a deterministic noise, never moving the centre line; outer bank of a bend up to +20 % (point bar side) (tests).
- [ ] Confluence: the tributary flares over its last 2 widths and ends at the main river's bank, not its centre line; no double-alpha overlap (test: one water layer over every point of the junction).
- [ ] Lake mouth (INFLOW / OUTFLOW from 223h): the reach flares over its last 3 widths into the lake.
- [ ] Validator rules (`width_jump` etc.) still 0 on Suwałki.

## Playtest (for the human)

1. Battle on Suwałki: the Szeszupa is visibly narrower near its source than downstream; a tributary joins with a widened mouth.

## Player manual

"Roads and rivers": river width follows the real river (small streams narrow, big rivers wide).

## Out of scope

- Crossing rules by width (223f).

## Implementation notes

_Filled in by the agent when done._
