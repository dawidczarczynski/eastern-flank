#!/usr/bin/env python3
"""Composes the leaf and needle cards of the battle look's trees (TASK-317c) from photographed leaves.

A card shows a leafy branch about 3 m long: single leaves (ambientCG LeafSet, CC0) or needle sprigs
(Poly Haven pine_tree_01 / fir_tree_01 twig maps, CC0) set along procedural twigs. The result is a
grey picture around 0.72 with a little of the leaves' own colour: the species colour comes from the
shader (foliage_body.gdshaderinc). Needs Pillow and numpy; run it by hand, the cards are committed.

Usage: python3 -I tools/make_leaf_cards.py <source dir> <out dir>
Source dir: LeafSet001/ 016/ 023/ 024 (1K-PNG) and <model>_twig_{diff,alpha}.png (2k).
"""
import math
import random
import sys

import numpy as np
from PIL import Image, ImageFilter

SIZE = 512
SCALE = 2  # drawn at twice the size
MEAN = 0.72
OWN_COLOUR = 0.35

# name: (source, leaves a card, leaf length share min, max, side twigs)
LEAVES = {
    "birch": ("LeafSet001", 1000, 0.026, 0.042, 13),
    "oak": ("LeafSet016", 800, 0.034, 0.055, 11),
    "alder": ("LeafSet023", 850, 0.032, 0.05, 11),
    "shrub": ("LeafSet024", 700, 0.036, 0.058, 11),
}
# Boxes (x0, y0, x1, y1 as shares; the stem's angle against straight up, degrees) on the twig maps.
SPRIGS = {
    "pine": (
        "pine_tree_01",
        110,
        (0.12, 0.17),
        [((0.03, 0.03, 0.225, 0.44), 0), ((0.655, 0.335, 0.945, 0.52), -75)],
    ),
    "spruce": (
        "fir_tree_01",
        95,
        (0.12, 0.19),
        [
            ((0.19, 0.03, 0.43, 0.32), 0),
            ((0.65, 0.03, 0.94, 0.38), 0),
            ((0.3, 0.4, 0.645, 0.78), 0),
            ((0.635, 0.45, 0.955, 0.84), 0),
        ],
    ),
}


def gray8(image):
    data = np.asarray(image)
    if data.ndim == 3:
        data = data[:, :, 0]
    if data.dtype != np.uint8:
        data = (data / 257).astype(np.uint8)
    return Image.fromarray(data)


def cut_leaves(folder, name):
    """The single leaves of a leaf set, stem down, each cropped to its own box."""
    base = f"{folder}/{name}/{name}_1K-PNG"
    colour = Image.open(base + "_Color.png").convert("RGB")
    alpha = gray8(Image.open(base + "_Opacity.png"))
    mask = np.asarray(alpha) > 100
    cells = []
    seen = np.zeros(mask.shape, bool)
    for y in range(0, mask.shape[0], 8):
        for x in range(0, mask.shape[1], 8):
            if not mask[y, x] or seen[y, x]:
                continue
            stack, box = [(y, x)], [y, x, y, x]
            seen[y, x] = True
            while stack:
                v, u = stack.pop()
                box = [min(box[0], v), min(box[1], u), max(box[2], v), max(box[3], u)]
                for b, a in ((v + 4, u), (v - 4, u), (v, u + 4), (v, u - 4)):
                    if 0 <= b < mask.shape[0] and 0 <= a < mask.shape[1] and mask[b, a] and not seen[b, a]:
                        seen[b, a] = True
                        stack.append((b, a))
            if (box[2] - box[0]) * (box[3] - box[1]) > 4000:
                cells.append((box[1] - 6, box[0] - 6, box[3] + 6, box[2] + 6))
    out = []
    for cell in cells:
        leaf = colour.crop(cell).convert("RGBA")
        leaf.putalpha(alpha.crop(cell))
        if name == "LeafSet023":  # these lie on their side, tip to the right
            leaf = leaf.rotate(90, expand=True)
        out.append(leaf)
    return out


def largest_piece(alpha):
    """`alpha` without the bits of its neighbours on the map."""
    small = np.asarray(alpha.filter(ImageFilter.MaxFilter(9)).resize([v // 4 for v in alpha.size])) > 90
    label = np.zeros(small.shape, int)
    best, count = 0, 0
    for start in np.argwhere(small):
        if label[tuple(start)]:
            continue
        count += 1
        stack, size = [tuple(start)], 0
        label[tuple(start)] = count
        while stack:
            y, x = stack.pop()
            size += 1
            for v, u in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                if 0 <= v < small.shape[0] and 0 <= u < small.shape[1] and small[v, u] and not label[v, u]:
                    label[v, u] = count
                    stack.append((v, u))
        if size > best:
            best, keep = size, count
    mask = Image.fromarray(((label == keep) * 255).astype(np.uint8)).resize(alpha.size)
    return Image.fromarray(np.minimum(np.asarray(alpha), np.asarray(mask)))


def cut_sprigs(folder, model, boxes):
    colour = Image.open(f"{folder}/{model}_twig_diff.png").convert("RGB")
    alpha = gray8(Image.open(f"{folder}/{model}_twig_alpha.png"))
    side = colour.size[0]
    out = []
    for box, angle in boxes:
        cell = tuple(int(v * side) for v in box)
        sprig = colour.crop(cell).convert("RGBA")
        sprig.putalpha(largest_piece(alpha.crop(cell)).filter(ImageFilter.MaxFilter(5)))
        out.append(sprig.rotate(-angle, expand=True))
    return out


def paste(card, piece, foot, heading, length, shade):
    """`piece` with its lower middle at `foot`, growing along `heading` (radians, 0 = up)."""
    k = length / piece.size[1]
    w, h = max(2, int(piece.size[0] * k)), max(2, int(length))
    small = piece.resize((w, h), Image.LANCZOS)
    square = Image.new("RGBA", (2 * h + w, 2 * h + w), (0, 0, 0, 0))
    centre = square.size[0] // 2
    square.paste(small, (centre - w // 2, centre - h))
    turned = square.rotate(-math.degrees(heading), Image.BICUBIC)
    data = np.asarray(turned).astype(np.float32)
    data[:, :, :3] *= shade
    turned = Image.fromarray(np.clip(data, 0, 255).astype(np.uint8), "RGBA")
    x, y = int(foot[0]) - centre, int(foot[1]) - centre
    sx, sy = max(0, -x), max(0, -y)
    part = turned.crop((sx, sy, min(turned.size[0], card.size[0] - x), min(turned.size[1], card.size[1] - y)))
    if part.size[0] > 0 and part.size[1] > 0:
        card.alpha_composite(part, (max(0, x), max(0, y)))


def twigs(rng, count, n):
    """Points with headings on a branch from the lower middle of the card with side twigs."""
    out = []
    bend = rng.uniform(-0.25, 0.25)
    main = []
    p = [n * 0.5, n * 0.97]
    for k in range(60):
        t = k / 59
        a = bend * (t - 0.4)
        main.append((p[0], p[1], a, t))
        p = [p[0] + math.sin(a) * n * 0.0135, p[1] - math.cos(a) * n * 0.0135]
    lines = [main]
    for k in range(count):
        t = 0.12 + 0.8 * (k + rng.random() * 0.6) / count
        x, y, a, _ = main[int(t * 59)]
        turn = (1 if k % 2 else -1) * rng.uniform(0.6, 1.1)
        length = n * 0.4 * min(1.0, 1.25 * (1.12 - t)) * min(1.0, 0.55 + 1.6 * t) * rng.uniform(0.75, 1.1)
        line = []
        for s in range(40):
            u = s / 39
            b = a + turn * (1.0 - 0.35 * u)
            line.append((x, y, b, u))
            x, y = x + math.sin(b) * length / 40, y - math.cos(b) * length / 40
        lines.append(line)
    return lines


def compose(rng, pieces, amount, sizes, side_twigs, needles):
    n = SIZE * SCALE
    card = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    lines = twigs(rng, side_twigs, n)
    pen = np.zeros((n, n), bool)
    for line in lines:
        for x, y, _, u in line:
            r = max(1, int(n * 0.0035 * (1.2 - u)))
            pen[max(0, int(y) - 8 * 1) : int(y) + 8, max(0, int(x) - r) : int(x) + r] = True
    wood = Image.new("RGBA", (n, n), (58, 48, 38, 255))
    card.paste(wood, mask=Image.fromarray((pen * 255).astype(np.uint8)))
    spots = []
    for _ in range(amount):
        line = rng.choice(lines[1:] * 2 + lines[:1] * 5)
        x, y, a, u = line[int(rng.uniform(0.18, 1.0) * (len(line) - 1))]
        spots.append((rng.random(), x, y, a, u))
    spots.sort()  # the deeper ones first and darker
    for depth, x, y, a, _ in spots:
        spread = 0.75 if needles else 1.25
        heading = a + rng.choice((-1, 1)) * rng.uniform(0.1, spread)
        shade = (0.42 + 0.58 * depth) * rng.uniform(0.85, 1.12)
        length = n * rng.uniform(*sizes)
        at = (x + rng.uniform(-0.02, 0.02) * n, y + rng.uniform(-0.02, 0.02) * n)
        paste(card, rng.choice(pieces), at, heading, length, shade)
    # The branch fills the card: less empty, but still drawn, surface.
    box = card.getchannel("A").getbbox()
    half = max(n // 2 - box[0], box[2] - n // 2) + n // 100
    foot = int(n * 0.93)
    card = card.crop((n // 2 - half, max(0, box[1] - n // 100), n // 2 + half, foot))
    return card.resize((SIZE, SIZE), Image.LANCZOS)


def neutral(card):
    data = np.asarray(card).astype(np.float32) / 255.0
    rgb, a = data[:, :, :3], data[:, :, 3]
    inside = a > 0.5
    mean = rgb[inside].mean(axis=0)
    luma = np.array([0.2126, 0.7152, 0.0722], np.float32)
    # Softer than the photographs: the crown is lit by the scene.
    grey = ((rgb @ luma) / float(mean @ luma)) ** 0.7
    own = (rgb / mean) ** 0.7
    out = (grey[:, :, None] * (1.0 - OWN_COLOUR) + own * OWN_COLOUR) * MEAN
    out[~inside] = MEAN * 0.9
    result = np.dstack([np.clip(out, 0, 1), np.clip(a, 0, 1)])
    return Image.fromarray((result * 255 + 0.5).astype(np.uint8), "RGBA"), float(inside.mean())


def main():
    source, out = sys.argv[1], sys.argv[2]
    for name, (folder, amount, low, high, side) in LEAVES.items():
        rng = random.Random(317 + len(name))
        card = compose(rng, cut_leaves(source, folder), amount, (low, high), side, False)
        image, covered = neutral(card)
        image.save(f"{out}/{name}.png", optimize=True)
        print(name, f"opaque {covered:.2f}")
    for name, (model, amount, sizes, boxes) in SPRIGS.items():
        rng = random.Random(317)
        card = compose(rng, cut_sprigs(source, model, boxes), amount, sizes, 8, True)
        image, covered = neutral(card)
        image.save(f"{out}/{name}.png", optimize=True)
        print(name, f"opaque {covered:.2f}")


if __name__ == "__main__":
    main()
