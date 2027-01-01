class_name HudColors
extends RefCounted
## Colours of the HUD v4 look (docs/design/hud_v4/README.md "Key values", ADR 0057). NATO is always
## blue and Russia always red, whoever the player leads; own and enemy are told apart by shape
## (HudUnitSymbol).

const ICE := Color("#deF1ff")  # text, selected
const NATO := Color("#8fc8ff")
const BLUE := Color("#6fb6ff")  # bars
const SOFT := Color("#b4d0ea")  # labels
const LINE := Color(160 / 255.0, 210 / 255.0, 1.0, 0.34)
const RUSSIA := Color("#ff8070")
const WARN := Color("#ffc65c")  # warning and time
const WARN_TEXT := Color("#ffe0a3")  # the same as text on the map
const INK := Color("#06213a")
const TEXT_OUTLINE := Color(4 / 255.0, 24 / 255.0, 44 / 255.0, 0.75)
const CHOSEN := Color(111 / 255.0, 182 / 255.0, 1.0, 0.3)
const RIBBON_TOP := Color(14 / 255.0, 58 / 255.0, 106 / 255.0, 0.42)
const RIBBON_BOTTOM := Color(8 / 255.0, 36 / 255.0, 70 / 255.0, 0.72)
const PANEL := Color(10 / 255.0, 48 / 255.0, 90 / 255.0, 0.86)  # windows, cards, messages
const DIM := Color(4 / 255.0, 14 / 255.0, 26 / 255.0, 0.45)  # the map behind a question
const REACH := Color(70 / 255.0, 158 / 255.0, 1.0, 0.17)
const BACKGROUND := Color("#061320")

## The plate of a call to action (HudCallBox): gradient, edge and glow.
const CALL_TOP := Color("#4aa3ff")
const CALL_BOTTOM := Color("#1c66c4")
const CALL_LINE := Color(190 / 255.0, 225 / 255.0, 1.0, 0.55)
const CALL_GLOW := Color(70 / 255.0, 158 / 255.0, 1.0, 0.4)

## Not in the README list, taken from the mock-up (hud_and_map.html, common.js).
const TRACK := Color("#4a7ba8")  # the empty part of a value bar
const RUSSIA_TEXT := Color("#ffd2cb")
const RUSSIA_DOT := Color("#ffb0a5")
const RUSSIA_INK := Color("#2b0703")
const NATO_FILL := Color(12 / 255.0, 60 / 255.0, 112 / 255.0, 0.74)
const RUSSIA_FILL := Color(96 / 255.0, 22 / 255.0, 20 / 255.0, 0.74)


## The colour of a side: symbols, stems, goals.
static func side(nato: bool) -> Color:
	return NATO if nato else RUSSIA
