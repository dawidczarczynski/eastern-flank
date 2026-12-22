class_name RailStyle
extends RefCounted
## Rail style byte of one tile (TASK-219a, `HexGrid.rail_style`): low 4 bits = class, high 4 bits =
## flags. Flag bit 0 electrified, bit 1 double track, bits 2-3 the structure of the track (none,
## bridge, tunnel, or embankment / cutting). Written by tools/import_map_rail.py.

enum Kind { NONE = 0, MAIN = 1, SECONDARY = 2, SIDING = 3, LIGHT = 4, NARROW = 5, DISMANTLED = 7 }
enum Structure { NONE = 0, BRIDGE = 1, TUNNEL = 2, EARTHWORK = 3 }

const FLAG_ELECTRIFIED := 1
const FLAG_DOUBLE := 2
const STRUCTURE_SHIFT := 2

## Class names for the terrain viewer's hex inspector (untranslated).
const KIND_NAMES := {
	Kind.MAIN: &"main line",
	Kind.SECONDARY: &"secondary line",
	Kind.SIDING: &"siding / yard",
	Kind.LIGHT: &"light rail / tram",
	Kind.NARROW: &"narrow gauge",
	Kind.DISMANTLED: &"dismantled",
}
const STRUCTURE_NAMES := {
	Structure.BRIDGE: &"bridge",
	Structure.TUNNEL: &"tunnel",
	Structure.EARTHWORK: &"embankment / cutting",
}


static func make(kind: int, flags: int) -> int:
	return (kind & 0x0F) | ((flags & 0x0F) << 4)


static func kind_of(style: int) -> int:
	return style & 0x0F


static func flags_of(style: int) -> int:
	return (style >> 4) & 0x0F


static func is_electrified(style: int) -> bool:
	return (flags_of(style) & FLAG_ELECTRIFIED) != 0


static func is_double(style: int) -> bool:
	return (flags_of(style) & FLAG_DOUBLE) != 0


static func structure_of(style: int) -> int:
	return flags_of(style) >> STRUCTURE_SHIFT


## English words of a style for the hex inspector, e.g. "main line, electrified, double track,
## bridge"; "" for a style without a class.
static func describe(style: int) -> String:
	var kind := kind_of(style)
	if not KIND_NAMES.has(kind):
		return ""
	var parts: Array[String] = [String(KIND_NAMES[kind])]
	if is_electrified(style):
		parts.append("electrified")
	if is_double(style):
		parts.append("double track")
	var structure := structure_of(style)
	if STRUCTURE_NAMES.has(structure):
		parts.append(String(STRUCTURE_NAMES[structure]))
	return ", ".join(parts)
