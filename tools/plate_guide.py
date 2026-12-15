# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow"]
# ///
"""Draws the guide image of a layout in the plate projection (the deck_3 grid corners).

The guide is the input of the plate painting: flat colours per cell class on the plate canvas, so
the painting model keeps lanes, pads and lots where the rules put them. Run
`python3 tools/plate_guide.py LAYOUT_ID OUT.png` (or `--all DIR`).
"""

import ast
import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
CANVAS = (1792, 1152)
TOP = (800, 150)
STEP_X = (64, 32)  # one column right
STEP_Y = (-64, 32)  # one row down
COLORS = {
    ".": (232, 150, 170),  # pink felt
    "=": (250, 236, 200),  # cream lane
    "E": (240, 130, 40),  # orange entrance
    "N": (250, 210, 40),  # yellow Nap Spot
    "P": (80, 170, 90),  # green pad
    "L": (225, 215, 235),  # lilac lot
}
BACKGROUND = (176, 130, 92)


def layouts() -> dict[str, list[str]]:
    source = (ROOT / "definitions" / "layouts.gd").read_text()
    found: dict[str, list[str]] = {}
    for match in re.finditer(r'"(t\d_[a-z_]+)":\s*\{.*?"rows":\s*(\[.*?\])', source, re.S):
        found[match.group(1)] = ast.literal_eval(match.group(2))
    return found


def cell_center(x: int, y: int) -> tuple[float, float]:
    return (
        TOP[0] + (x + 0.5) * STEP_X[0] + (y + 0.5) * STEP_Y[0],
        TOP[1] + (x + 0.5) * STEP_X[1] + (y + 0.5) * STEP_Y[1],
    )


def draw(rows: list[str]) -> Image.Image:
    image = Image.new("RGB", CANVAS, BACKGROUND)
    canvas = ImageDraw.Draw(image)
    for y, row in enumerate(rows):
        for x, char in enumerate(row):
            cx, cy = cell_center(x, y)
            half_w, half_h = abs(STEP_X[0]), abs(STEP_X[1])
            canvas.polygon(
                [(cx, cy - half_h), (cx + half_w, cy), (cx, cy + half_h), (cx - half_w, cy)],
                fill=COLORS[char],
            )
    return image


def main() -> None:
    library = layouts()
    if sys.argv[1] == "--all":
        out = Path(sys.argv[2])
        out.mkdir(parents=True, exist_ok=True)
        for layout_id, rows in library.items():
            draw(rows).save(out / f"{layout_id}.png")
    else:
        draw(library[sys.argv[1]]).save(sys.argv[2])


if __name__ == "__main__":
    main()
