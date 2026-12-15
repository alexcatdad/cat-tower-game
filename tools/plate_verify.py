# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow"]
# ///
"""Checks that a painted plate keeps its layout's cells where the guide put them.

Samples a small patch at every cell centre of the plate projection and sorts its colour into pink
felt, cream (lane or lot), green (pad), orange (entrance) or yellow (Nap Spot). A plate passes
when at least 95 percent of cells land in their class and the entrance and the Nap Spot are right.
`python3 tools/plate_verify.py LAYOUT_ID PLATE.png` or `--all` (every painted master in art/plate_masters, before `tools/plate_bake.py` recolours it);\nexits 1 on a failed plate.
"""

import sys
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import plate_guide

EXPECTED = {".": "pink", "=": "cream", "L": "cream", "P": "pad", "E": "anchor", "N": "anchor"}
THRESHOLD = 0.95


def classify(color: tuple[float, float, float]) -> str:
    """Warm light shifts every colour, so classes use ratios: dark or saturated orange patches are
    anchors (entrance, Nap Spot), olive cushions are pads, pale low-saturation felt is cream."""
    red, green, blue = color
    if blue < 85:
        return "pad" if green / max(red, 1) > 0.8 else "anchor"
    return "cream" if red - green < 65 else "pink"


def sample(image: Image.Image, x: float, y: float) -> tuple[float, float, float]:
    box = image.crop((int(x) - 6, int(y) - 3, int(x) + 7, int(y) + 4)).convert("RGB")
    pixels = list(box.get_flattened_data())
    return tuple(sum(p[i] for p in pixels) / len(pixels) for i in range(3))  # type: ignore[return-value]


def verify(layout_id: str, path: Path) -> tuple[float, list[str]]:
    rows = plate_guide.layouts()[layout_id]
    image = Image.open(path)
    right = 0
    wrong: list[str] = []
    for y, row in enumerate(rows):
        for x, char in enumerate(row):
            cx, cy = plate_guide.cell_center(x, y)
            found = classify(sample(image, cx, cy))
            if EXPECTED[char] == "anchor":
                # The model's deck sits a few pixels off the guide, most at its edges.
                near = {
                    classify(sample(image, cx + dx, cy + dy))
                    for dx in (-30, 0, 30)
                    for dy in (-15, 0, 15)
                }
                found = "anchor" if "anchor" in near else found
            if found == EXPECTED[char]:
                right += 1
            else:
                wrong.append(f"({x},{y}) {char} read {found}")
    total = sum(len(row) for row in rows)
    return right / total, wrong


def main() -> None:
    if sys.argv[1] == "--all":
        failed = 0
        for layout_id in plate_guide.layouts():
            path = plate_guide.ROOT / "art" / "plate_masters" / f"{layout_id}.webp"
            if not path.exists():
                continue
            share, wrong = verify(layout_id, path)
            anchors = [line for line in wrong if " E " in line or " N " in line]
            bad = share < THRESHOLD or bool(anchors)
            failed += bad
            print(f"{layout_id}: {share:.1%}{' FAIL' if bad else ''}")
        sys.exit(1 if failed else 0)
    share, wrong = verify(sys.argv[1], Path(sys.argv[2]))
    anchors = [line for line in wrong if " E " in line or " N " in line]
    print(f"{sys.argv[1]}: {share:.1%} of cells in class; off: {', '.join(wrong[:12])}")
    sys.exit(0 if share >= THRESHOLD and not anchors else 1)


if __name__ == "__main__":
    main()
