#!/usr/bin/env python3
"""Builds the HUD v4 font (TASK-346a, ADR 0057): B612 plus the letters and symbols it lacks.

B612 1.008 covers Western Latin only. The Polish and Lithuanian letters are put together from
B612's own base letters and accents, the HUD's symbols are drawn as plain shapes. Cyrillic is not
added: whole words come from the fallback font (HudFonts, Fira Sans).

Usage: tools/build_hud_font.py   (needs python3 fontTools; reads docs/design/hud_v4/assets/,
writes assets/fonts/b612/; the same input always gives the same bytes)
"""
import pathlib

from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "docs/design/hud_v4/assets"
TARGET = ROOT / "assets/fonts/b612"
STYLES = ("Regular", "Bold")
FAMILY = "B612 Eastern Flank"

# letter: (base letter, accent)
LETTERS = {
    "ą": ("a", "ogonek"), "Ą": ("A", "ogonek"), "ę": ("e", "ogonek"), "Ę": ("E", "ogonek"),
    "į": ("i", "ogonek"), "Į": ("I", "ogonek"), "ų": ("u", "ogonek"), "Ų": ("U", "ogonek"),
    "ć": ("c", "acute"), "Ć": ("C", "acute"), "ń": ("n", "acute"), "Ń": ("N", "acute"),
    "ś": ("s", "acute"), "Ś": ("S", "acute"), "ź": ("z", "acute"), "Ź": ("Z", "acute"),
    "ż": ("z", "dotaccent"), "Ż": ("Z", "dotaccent"),
    "ė": ("e", "dotaccent"), "Ė": ("E", "dotaccent"),
    "č": ("c", "caron"), "Č": ("C", "caron"), "ž": ("z", "caron"), "Ž": ("Z", "caron"),
    "ū": ("u", "macron"), "Ū": ("U", "macron"), "ŭ": ("u", "breve"), "Ŭ": ("U", "breve"),
    "ł": ("l", "bar"), "Ł": ("L", "bar"),
}
CAPITAL_LIFT = 400  # as in B612's own E acute
# Where the right end of the ogonek's top meets the base, as a share of the base's width.
OGONEK_AT = {"a": 0.97, "A": 0.98, "e": 0.80, "E": 0.92, "i": 0.9, "I": 0.9, "u": 0.99, "U": 0.72}
SAME_AS = {"\u02bc": "\u2019"}  # modifier apostrophe (Belarusian names)


def _square(size, middle=560):
    h = size / 2
    return [[(500 - h, middle - h), (500 - h, middle + h), (500 + h, middle + h), (500 + h, middle - h)]]


def _triangle(size, turn, middle=560):
    h = size / 2
    points = [(-h, -h), (0, h), (h, -h)]  # up, clockwise
    if turn == "left":
        points = [(-y, x) for x, y in points]
    elif turn == "right":
        points = [(y, -x) for x, y in points]
    return [[(500 + x, middle + y) for x, y in points]]


def _cross(size, stroke, middle=560):
    h, s = size / 2, stroke / 2 ** 0.5
    p = [(-h, h - s), (-h + s, h), (0, s), (h - s, h), (h, h - s), (s, 0),
         (h, -h + s), (h - s, -h), (0, -s), (-h + s, -h), (-h, -h + s), (-s, 0)]
    return [[(500 + x, middle + y) for x, y in p]]


SYMBOLS = {
    "■": _square(760), "▪": _square(420),
    "▲": _triangle(820, "up"), "▴": _triangle(520, "up"),
    "◂": _triangle(520, "left"), "▸": _triangle(520, "right"),
    "◆": [[(80, 560), (500, 980), (920, 560), (500, 140)]],
    "✕": _cross(760, 150),
}


def _bounds(font, char):
    glyph = font["glyf"][font.getBestCmap()[ord(char)]]
    return glyph.xMin, glyph.yMin, glyph.xMax, glyph.yMax


def _draw(font, glyph_set, name, pen, dx=0, dy=0):
    recording = DecomposingRecordingPen(glyph_set)
    glyph_set[name].draw(recording)
    recording.replay(TransformPen(pen, (1, 0, 0, 1, dx, dy)))


def _polygons(pen, polygons):
    for points in polygons:
        pen.moveTo(tuple(round(v) for v in points[0]))
        for point in points[1:]:
            pen.lineTo(tuple(round(v) for v in point))
        pen.closePath()


def _letter(font, glyph_set, base, accent, bold):
    cmap = font.getBestCmap()
    pen = TTGlyphPen(None)
    _draw(font, glyph_set, cmap[ord(base)], pen)
    left, _, right, top = _bounds(font, base)
    if accent == "bar":
        stem = _stem(font, bold)
        low, high, half = (top * 0.40, top * 0.62, 150 if bold else 120)
        a, b = left - 150, left + stem + (190 if base == "l" else 260)
        _polygons(pen, [[(a, low), (a, low + half), (b, high + half), (b, high)]])
        return pen.glyph(dropImpliedOnCurves=False)
    mark = font["glyf"][accent]
    if accent == "ogonek":
        dx, dy = left + (right - left) * OGONEK_AT[base] - mark.xMax, 0
    else:
        dx = (left + right) / 2 - (mark.xMin + mark.xMax) / 2
        dx += 50 if accent == "acute" else 0
        dy = CAPITAL_LIFT if base.isupper() else 0
    _draw(font, glyph_set, accent, pen, round(dx), dy)
    return pen.glyph(dropImpliedOnCurves=False)


def _stem(font, bold):
    left, _, right, _ = _bounds(font, "I")
    return right - left


def _add(font, char, name, glyph, width):
    font["glyf"][name] = glyph
    glyph.recalcBounds(font["glyf"])
    font["hmtx"][name] = (width, glyph.xMin)
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap[ord(char)] = name


def _copy_kerning(font, pairs):
    """The new letters kern like their base letters."""
    for lookup in font["GPOS"].table.LookupList.Lookup:
        for sub in lookup.SubTable:
            coverage = sub.Coverage.glyphs
            if sub.Format == 1:
                for record_set in sub.PairSet:
                    by_glyph = {r.SecondGlyph: r for r in record_set.PairValueRecord}
                    for new, base in pairs:
                        if base in by_glyph:
                            record = type(by_glyph[base])()
                            record.__dict__.update(by_glyph[base].__dict__)
                            record.SecondGlyph = new
                            record_set.PairValueRecord.append(record)
                    record_set.PairValueRecord.sort(key=lambda r: font.getGlyphID(r.SecondGlyph))
                    record_set.PairValueCount = len(record_set.PairValueRecord)
                sets = dict(zip(coverage, sub.PairSet))
                sets.update({new: sets[base] for new, base in pairs if base in sets})
                sub.Coverage.glyphs = sorted(sets, key=font.getGlyphID)
                sub.PairSet = [sets[g] for g in sub.Coverage.glyphs]
                sub.PairSetCount = len(sub.PairSet)
            else:
                for new, base in pairs:
                    if base in coverage:
                        coverage.append(new)
                    for classes in (sub.ClassDef1.classDefs, sub.ClassDef2.classDefs):
                        if base in classes:
                            classes[new] = classes[base]
                coverage.sort(key=font.getGlyphID)


def build(style):
    font = TTFont(SOURCE / f"B612-{style}.ttf", recalcTimestamp=False)
    glyph_set = font.getGlyphSet()
    cmap = dict(font.getBestCmap())
    order = list(font.getGlyphOrder())
    new, pairs = [], []
    for char, (base, accent) in LETTERS.items():
        if ord(char) in cmap:
            continue
        glyph = _letter(font, glyph_set, base, accent, style == "Bold")
        name = "uni%04X" % ord(char)
        new.append((char, name, glyph, font["hmtx"][cmap[ord(base)]][0]))
        pairs.append((name, cmap[ord(base)]))
    for char, polygons in SYMBOLS.items():
        if ord(char) not in cmap:
            pen = TTGlyphPen(None)
            _polygons(pen, polygons)
            new.append((char, "uni%04X" % ord(char), pen.glyph(), 1000))
    font.setGlyphOrder(order + [n[1] for n in new])
    for entry in new:
        _add(font, *entry)
    for char, same in SAME_AS.items():
        for table in font["cmap"].tables:
            if table.isUnicode():
                table.cmap[ord(char)] = cmap[ord(same)]
    _copy_kerning(font, pairs)
    # Device metrics and the signature describe the original glyph set.
    for tag in ("hdmx", "LTSH", "VDMX", "DSIG", "kern"):
        if tag in font:
            del font[tag]
    for record in font["name"].names:
        if record.nameID in (1, 4, 16):
            record.string = FAMILY if record.nameID != 4 else f"{FAMILY} {style}"
        elif record.nameID == 6:
            record.string = f"{FAMILY.replace(' ', '')}-{style}"
    TARGET.mkdir(parents=True, exist_ok=True)
    font.save(TARGET / f"B612-{style}.ttf")
    print(f"B612-{style}: {len(new)} glyphs added")


if __name__ == "__main__":
    for one in STYLES:
        build(one)
    (TARGET / "OFL.txt").write_bytes((SOURCE / "OFL.txt").read_bytes())
