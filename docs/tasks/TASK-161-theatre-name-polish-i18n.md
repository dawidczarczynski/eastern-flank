# TASK-161: Missing Polish translation of the theatre name at operation start

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: –
- **Sections**: to be filled when specified
- **Model**: sonnet
- **Topic**: Two-layer game
- **Tags**: playtest-fix

## Goal

The theatre name (and any other operation-start strings) is translated when the language is Polish.

## Notes for the later specification

Source: the human's notes after a full operation playthrough (2026-11-16). Theatre name shown at operation start is not translated to Polish (assets/i18n/strings.csv).

- Audit all strings shown on the operation start flow (side selection, briefing, theatre name) for missing `pl` entries.
- Add a test or check that every key has a `pl` value if none exists yet.

## Acceptance criteria (testable)

- [x] The loading screen of the operational map shows the operation's name, translated ("Przesmyk suwalski"), not the name of the map file.
- [x] Every `display_name` in `data/operations/` has a row in `strings.csv` (test).

## Playtest (for the human)

1. In Polish start a campaign: the loading screen reads "Przesmyk suwalski"; airfields, depots and allied battalions on the map have Polish names.

## Player manual

To be decided when specified.

## Out of scope

- To be decided when specified.

## Implementation notes

- The loading screen took the name of `data/maps/suwalki_theatre.tres` ("Suwalki Gap theatre"), which has no row; it now takes the operation's `display_name`.
- 23 names of allied and support battalions and of installations had no Polish text; added, with `test_localization: test_all_names_of_the_operations_are_keys`.
- The refusal "%s IS ORDERED HERE" showed the English battalion name; translated.
