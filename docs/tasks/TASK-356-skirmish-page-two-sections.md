# TASK-356: Skirmish page in two sections, readable choice of both brigades

- **Status**: to playtest
- **Layers**: presentation (main menu)
- **Depends on**: TASK-345d
- **Sections**: GDD "Skirmish", docs/design/hud_v4/skirmish-setup.html (variant A)
- **Model**: opus
- **Topic**: Menus
- **Tags**: skirmish, menu, brigades

## Goal

Human, 2027-01-01: the Skirmish page is hard to read. Two sections (places, settings of the battle), a Fight button that stands out, and brigades of both sides that can be found among many saved ones.

## Acceptance criteria

- [x] The places are a list on the left, the settings of the chosen place are on the right.
- [x] Fight is 56 px high; when dimmed, the reason stands beside it.
- [x] Both brigades are cards with name, points, units and drawings; "Change" opens one list for either side with search, filter and order.
- [x] A saved brigade of the other side can be the enemy; over the limit it blocks Fight; deleted, or after a change of side, the enemy is Any again. "Any" draws only ready-made ones.
- [x] Edit and New work for both sides; the brigade saved in the builder is chosen on the way back.
- [x] Nothing overlaps at HUD size 100, 125 and 150 %.

## Playtest (for the human)

1. Main menu -> Skirmish: click the places, the mission and the points; the map, the sentence and the brigades follow.
2. "Change" on your card: search, filter, sort; double-click a brigade. Esc leaves without a change.
3. "Change" on the enemy's card -> New brigade: build one, save it, Back. It is now the enemy; Fight, and check that the enemy brings it.
4. Choose 250 points with a 350-point brigade: Fight is dimmed and says why.

## Player manual

Section 12e.

## Out of scope

- Drawing saved brigades by "Any"; more places.

## Implementation notes

- New: `SkirmishBrigadePicker`, `SkirmishBrigadeList` (pure), `SkirmishBrigadeRow`, `SkirmishBrigadeCard`, `SkirmishPlaceCard`, `SkirmishUnitStrip`; `HudButton.large` and `.choice`. `SkirmishModel` keeps the enemy as it does the own brigade (id, or file and name).
- `SkirmishMapData.cached` no longer fails while another place is read: three place cards read beside the large map.
- Different from the mock-up: "Last used" is "Newest" (the time the file was saved; nothing records when a brigade last fought); Edit and New also for the enemy, since saved enemy brigades were added after the mock-up; narrow pages (HUD 150 %) leave out the pictures of the places and scroll.
- No frame suite: the battle scene is unchanged.
