#!/usr/bin/env python3
"""Draws the theatre map of the main menu as a web page (tools/menu_backdrop.sh takes its picture).

Reads the operational map (data/maps/suwalki_theatre.tres) and writes map.html with its images into
the folder given as the only argument. Colours: HUD v4 (docs/design/hud_v4/). The frame FRAME (world
units of the operational map, west north east south) and WIDTH are repeated in
data/visuals/menu_map.tres (`origin`, `pixels_per_unit`): change them together.
"""
import base64
import math
import re
import struct
import sys
import zlib
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[2] / "data/maps/suwalki_theatre.tres"
FRAME = (34, 26, 117, 84)
WIDTH = 2400
UNIT_M = 5000 / math.sqrt(3)  # metres in one world unit: hexes are 5 km wide
CELL_M = 250  # one pixel of the map's own layers
SCALE = WIDTH / (FRAME[2] - FRAME[0])
HEIGHT = int((FRAME[3] - FRAME[1]) * SCALE)
LAND_STEP = 2  # the land colours are drawn at half size
# A place inside each country and its colour; the fill stops at the borders.
LANDS = (
    ((48, 60), (26, 66, 104)),  # Poland
    ((80, 40), (21, 56, 90)),  # Lithuania
    ((95, 70), (58, 44, 62)),  # Belarus
    ((42, 32), (64, 44, 60)),  # Kaliningrad oblast
)
SEA = (20, 48, 76)
# Land cover classes that are painted: class -> colour with alpha.
COVER = {4: (5, 23, 33, 255), 3: (184, 219, 255, 128), 5: (26, 89, 102, 128)}


class Source:
    """The arrays of a Godot text resource."""

    def __init__(self, path):
        self.text = path.read_text(encoding="utf-8")

    def raw(self, key):
        return re.search(r"^" + key + r" = (.*)$", self.text, re.M).group(1)

    def numbers(self, key):
        return numbers(self.raw(key).split("(", 1)[1])

    def strings(self, key):
        return re.findall(r'"((?:[^"\\]|\\.)*)"', self.raw(key))

    def lines(self, key):
        found = re.findall(r"PackedVector2Array\(([^)]*)\)", self.raw(key))
        return [pairs(numbers(line)) for line in found]


def numbers(text):
    return [float(x) for x in re.findall(r"-?\d+\.?\d*(?:e-?\d+)?", text)]


def pairs(values):
    return list(zip(*[iter(values)] * 2))


def place(point):
    return ((point[0] - FRAME[0]) * SCALE, (point[1] - FRAME[1]) * SCALE)


def path(points, close=False):
    spots = "L".join("%g %g" % tuple(round(v, 1) for v in place(p)) for p in points)
    return "M" + spots + ("z" if close else "")


def seen(points):
    west, north, east, south = FRAME
    return any(west - 4 < x < east + 4 and north - 4 < y < south + 4 for x, y in points)


def png(width, height, channels, data):
    def chunk(kind, body):
        crc = struct.pack(">I", zlib.crc32(kind + body))
        return struct.pack(">I", len(body)) + kind + body + crc

    row = width * channels
    rows = b"".join(b"\0" + data[y * row : (y + 1) * row] for y in range(height))
    head = struct.pack(">IIBBBBB", width, height, 8, {3: 2, 4: 6}[channels], 0, 0, 0)
    body = chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(rows, 6)) + chunk(b"IEND", b"")
    return b"\x89PNG\r\n\x1a\n" + body


def grey_pixels(data):
    """Width, height and pixels of an 8 bit greyscale PNG without interlace."""
    at, body = 8, b""
    width = height = 0
    while at < len(data):
        size, kind = struct.unpack(">I4s", data[at : at + 8])
        part = data[at + 8 : at + 8 + size]
        if kind == b"IHDR":
            width, height, depth, colour, _, _, interlace = struct.unpack(">IIBBBBB", part)
            if (depth, colour, interlace) != (8, 0, 0):
                sys.exit("menu_map: the cover layer is not an 8 bit greyscale PNG")
        elif kind == b"IDAT":
            body += part
        at += size + 12
    raw = zlib.decompress(body)
    out, above = bytearray(), bytearray(width)
    for y in range(height):
        start = y * (width + 1)
        kind, row = raw[start], bytearray(raw[start + 1 : start + 1 + width])
        for x in range(width):
            left = row[x - 1] if x else 0
            corner = above[x - 1] if x else 0
            if kind == 1:
                row[x] = (row[x] + left) & 255
            elif kind == 2:
                row[x] = (row[x] + above[x]) & 255
            elif kind == 3:
                row[x] = (row[x] + (left + above[x]) // 2) & 255
            elif kind == 4:
                guess = left + above[x] - corner
                far = (abs(guess - left), abs(guess - above[x]), abs(guess - corner))
                best = (left, above[x], corner)[far.index(min(far))]
                row[x] = (row[x] + best) & 255
        out += row
        above = row
    return width, height, bytes(out)


def cover_picture(data):
    width, height, classes = grey_pixels(data)
    colours = [bytes(COVER.get(value, (0, 0, 0, 0))) for value in range(256)]
    return png(width, height, 4, b"".join(colours[value] for value in classes))


def land_picture(borders):
    """The countries' colours, flood-filled between the border lines."""
    width, height = WIDTH // LAND_STEP, HEIGHT // LAND_STEP
    edge = 255
    cells = bytearray(width * height)
    small = lambda p: tuple(v / LAND_STEP for v in place(p))
    for line in borders:
        for start, end in zip(line, line[1:]):
            (ax, ay), (bx, by) = small(start), small(end)
            steps = int(max(abs(ax - bx), abs(ay - by)) * 2) + 1
            for step in range(steps + 1):
                x = int(ax + (bx - ax) * step / steps)
                y = int(ay + (by - ay) * step / steps)
                for cx, cy in ((x, y), (x + 1, y), (x, y + 1), (x + 1, y + 1)):
                    if 0 <= cx < width and 0 <= cy < height:
                        cells[cy * width + cx] = edge
    for index, (inside, _) in enumerate(LANDS, 1):
        x, y = small(inside)
        todo = [int(y) * width + int(x)]
        while todo:
            at = todo.pop()
            if cells[at]:
                continue
            cells[at] = index
            if at % width:
                todo.append(at - 1)
            if at % width < width - 1:
                todo.append(at + 1)
            if at >= width:
                todo.append(at - width)
            if at < width * (height - 1):
                todo.append(at + width)
    colours = [bytes(SEA)] + [bytes(colour) for _, colour in LANDS]
    out = bytearray()
    for y in range(height):
        last = 1
        for x in range(width):
            value = cells[y * width + x]
            if value == edge:
                value = last  # the border line itself is drawn later
            elif value:
                last = value
            out += colours[value]
    return png(width, height, 3, bytes(out))


def lakes(source):
    points = pairs(source.numbers("ring_points"))
    sizes = [int(v) for v in source.numbers("ring_sizes")]
    found, at, ring = [], 0, 0
    for count in source.numbers("polygon_ring_counts"):
        shape, visible = "", False
        for _ in range(int(count)):
            line = [(x / UNIT_M, y / UNIT_M) for x, y in points[at : at + sizes[ring]]]
            at += sizes[ring]
            ring += 1
            visible = visible or seen(line)
            shape += path(line, True)
        if visible:
            found.append(shape)
    return "".join(found)


def strokes(lines, classes, wanted, colour, width, opacity):
    shape = "".join(path(p) for p, c in zip(lines, classes) if c == wanted and seen(p))
    return (
        f'<path d="{shape}" fill="none" stroke="{colour}" stroke-width="{width}"'
        f' opacity="{opacity}" stroke-linejoin="round"/>'
    )


def main():
    out = Path(sys.argv[1])
    source = Source(SOURCE)
    layer = lambda name: base64.b64decode(source.strings(f"layer_{name}_png")[0])
    (out / "relief.png").write_bytes(layer("relief"))
    cover = layer("cover")
    (out / "cover.png").write_bytes(cover_picture(cover))
    borders = source.lines("border_lines")
    (out / "land.png").write_bytes(land_picture(borders))
    columns, rows = struct.unpack(">II", cover[16:24])
    number = lambda key: float(source.raw(key))
    left, top = place(
        (
            (number("layer_origin_easting") - number("origin_easting")) / UNIT_M,
            (number("origin_northing") - number("layer_origin_northing")) / UNIT_M,
        )
    )
    box = (
        f'x="{left:.1f}" y="{top:.1f}" width="{columns * CELL_M / UNIT_M * SCALE}"'
        f' height="{rows * CELL_M / UNIT_M * SCALE}" preserveAspectRatio="none"'
    )
    rivers = (source.lines("river_lines"), source.numbers("river_line_classes"))
    roads = (source.lines("road_lines"), source.numbers("road_line_classes"))
    border = "".join(path(line) for line in borders)
    parts = [
        '<!doctype html><body style="margin:0;background:#071a2c">',
        f'<svg width="{WIDTH}" height="{HEIGHT}" style="display:block;isolation:isolate">',
        '<image href="land.png" width="100%" height="100%"/>',
        f'<image href="cover.png" {box} opacity=".5"/>',
        f'<image href="relief.png" {box} style="filter:brightness(.71) contrast(2.6);'
        'mix-blend-mode:overlay;opacity:.75"/>',
        f'<path d="{lakes(source)}" fill="#071b30" stroke="#5fb0f2" stroke-width="1.3"'
        ' fill-rule="evenodd"/>',
        strokes(*rivers, 0, "#4f9ee0", 1, 0.35),
        strokes(*rivers, 1, "#4f9ee0", 1.7, 0.55),
        strokes(*rivers, 2, "#4f9ee0", 3, 0.8),
        strokes(*roads, 3, "#a9c8e6", 1.2, 0.22),
        strokes(*roads, 2, "#bcd6ee", 1.8, 0.4),
        strokes(*roads, 1, "#e6f3ff", 3.2, 0.6),
        f'<path d="{border}" fill="none" stroke="#061320" stroke-width="7" opacity=".5"/>',
        f'<path d="{border}" fill="none" stroke="#deF1ff" stroke-width="2.4"'
        ' stroke-dasharray="14 6 3 6" opacity=".85"/></svg>',
    ]
    (out / "map.html").write_text("\n".join(parts), encoding="utf-8")
    print(f"{WIDTH},{HEIGHT}")


if __name__ == "__main__":
    main()
