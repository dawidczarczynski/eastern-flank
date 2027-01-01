"""Packs the wear masks of the battle look's walls (TASK-317d) from photographed leaks and smears (CC0).

Channels of the 1024 px picture, tileable across: R streaks running down from an edge (its top row),
G dirt splashed up from the ground (its bottom row), B smears over the whole surface (tileable both
ways). 0 clean, 1 dirty. Needs Pillow and numpy; run it by hand, the result is committed.

Usage: python3 -I tools/make_wall_wear.py <source dir> <out.png>
Source dir: the 1K-PNG sets of ambientCG Leaking001, Leaking003, Leaking008, SurfaceImperfections003.
"""
import os
import sys

import numpy as np
from PIL import Image

SIZE = 1024
SEAM = 96  # pixels two halves melt into each other


def load(folder: str, name: str) -> np.ndarray:
    path = os.path.join(folder, f"{name}_1K-PNG_Opacity.png")
    picture = Image.open(path).convert("L").resize((SIZE, SIZE), Image.LANCZOS)
    return np.asarray(picture, dtype=np.float32) / 255.0


def inner(mask: np.ndarray, width: int) -> np.ndarray:
    """The middle of a decal, without its faded sides, from its first dirty row down."""
    rows = np.nonzero(mask.mean(axis=1) > 0.3 * mask.mean(axis=1).max())[0]
    cut = mask[rows[0] + 6 :, 70:-70]
    picture = Image.fromarray((cut * 255).astype(np.uint8)).resize((width, SIZE), Image.LANCZOS)
    return np.asarray(picture, dtype=np.float32) / 255.0


def across(left: np.ndarray, right: np.ndarray) -> np.ndarray:
    """Two pictures of SIZE / 2 + SEAM side by side, melting at both seams (so it tiles)."""
    half = SIZE // 2
    ramp = np.linspace(0.0, 1.0, SEAM, dtype=np.float32)[None, :]
    out = np.zeros((SIZE, SIZE), dtype=np.float32)
    out[:, :half] = left[:, :half]
    out[:, half:] = right[:, :half]
    out[:, half : half + SEAM] = left[:, half:] * (1 - ramp) + right[:, :SEAM] * ramp
    out[:, :SEAM] = right[:, half:] * (1 - ramp) + left[:, :SEAM] * ramp
    return out


def main() -> None:
    source, target = sys.argv[1], sys.argv[2]
    width = SIZE // 2 + SEAM
    streaks = across(
        inner(load(source, "Leaking001"), width), inner(load(source, "Leaking003"), width)
    )
    splash = load(source, "Leaking008")
    smears = load(source, "SurfaceImperfections003")
    channels = [np.clip(c / max(np.percentile(c, 99.5), 1e-3), 0, 1) for c in (streaks, splash, smears)]
    picture = (np.stack(channels, axis=-1) * 255 + 0.5).astype(np.uint8)
    Image.fromarray(picture, "RGB").save(target, optimize=True)
    print(target, [round(float(c.mean()), 3) for c in channels])


main()
