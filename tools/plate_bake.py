# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow", "numpy"]
# ///
"""Bakes the plates the game draws (art/plates/) from the painted masters (art/plate_masters/).

Each level has its own carpet and room: the pink felt of a master is recoloured to its tier's
felt colour, keeping its pile, light and shade, while lanes, pads, lots and anchors keep their
colours, so the grid never moves. The deck is then graded to the level's light and set into the
level's room (art/plate_masters/rooms/room_L<tier>.webp, painted around the deck_3 deck on the
same grid). `python3 tools/plate_bake.py` bakes every master.
"""

import shutil
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
MASTERS = ROOT / "art" / "plate_masters"
OUT = ROOT / "art" / "plates"
ROOMS = MASTERS / "rooms"

# Tuning defaults: each tier's felt colour where the plate's felt has its median colour (the
# painted pink is about (236, 137, 132) in the light); None keeps the pink.
FELT: dict[int, tuple[int, int, int] | None] = {
    1: (188, 152, 200),  # lilac
    2: None,  # dusty rose, the painted pink
    3: (150, 152, 104),  # sage
    4: (198, 104, 88),  # deep dusty rose
    5: (140, 76, 96),  # plum shadow
}
# Tuning defaults: the deck takes its level's light, full sun at the top to lamp-lit shade at the
# bottom, per RGB channel.
LIGHT: dict[int, tuple[float, float, float]] = {
    1: (1.0, 1.0, 1.0),
    2: (0.98, 0.96, 0.95),
    3: (0.95, 0.92, 0.89),
    4: (0.92, 0.87, 0.83),
    5: (0.88, 0.81, 0.76),
}
# The deck_3 grid corners in plate pixels (FloorPlate.GRIDS): top, right, left.
TOP, RIGHT, LEFT = (800, 150), (1568, 534), (160, 470)


def tier(plate_id: str) -> int:
    """A layout id starts with its tier, t<N>_; the fallback deck has none."""
    return int(plate_id[1]) if plate_id[0] == "t" and plate_id[1].isdigit() else 0


def deck_mask(size: tuple[int, int], grow_x: float = 1.16, drop: int = 50) -> np.ndarray:
    """The grid diamond grown outward, plus the deck's front faces below it, as 0..1."""
    bottom = (RIGHT[0] + LEFT[0] - TOP[0], RIGHT[1] + LEFT[1] - TOP[1])
    cx, cy = (TOP[0] + bottom[0]) / 2, (TOP[1] + bottom[1]) / 2
    corners = [
        (cx + (x - cx) * grow_x, cy + (y - cy) * 1.10) for x, y in (TOP, RIGHT, bottom, LEFT)
    ]
    mask = Image.new("L", size, 0)
    draw = ImageDraw.Draw(mask)
    draw.polygon(corners, fill=255)
    draw.polygon([(x, y + drop) for x, y in corners], fill=255)
    return np.asarray(mask, dtype=np.float32) / 255


def recolour(image: Image.Image, felt: tuple[int, int, int]) -> Image.Image:
    """Scales each channel of the felt by the level colour over the plate's own median felt, so
    the pile, seams and the warm light across the deck keep their relative strength."""
    a = np.asarray(image.convert("RGB"), dtype=np.float32)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    pink = np.clip((r - g - 52) / 22, 0, 1) * np.clip((b - 55) / 30, 0, 1)
    pink *= deck_mask(image.size)
    weight = Image.fromarray((pink * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))
    w = np.asarray(weight, dtype=np.float32)[..., None] / 255
    reference = np.median(a[pink > 0.9], axis=0)
    new = a * (np.array(felt, dtype=np.float32) / reference)
    out = a * (1 - w) + np.clip(new, 0, 255) * w
    return Image.fromarray(out.astype(np.uint8))


def in_room(deck: Image.Image, level: int) -> Image.Image:
    """The deck graded to the level's light, set into the level's room with a feathered seam."""
    graded = np.asarray(deck, dtype=np.float32) * np.array(LIGHT[level], dtype=np.float32)
    deck = Image.fromarray(np.clip(graded, 0, 255).astype(np.uint8))
    room = Image.open(ROOMS / f"room_L{level}.webp").convert("RGB")
    room = room.resize(deck.size, Image.Resampling.LANCZOS)
    mask = Image.fromarray((deck_mask(deck.size, 1.08) * 255).astype(np.uint8))
    return Image.composite(deck, room, mask.filter(ImageFilter.GaussianBlur(6)))


def main() -> None:
    OUT.mkdir(exist_ok=True)
    for master in sorted(MASTERS.glob("*.webp")):
        level = tier(master.stem)
        if level not in LIGHT:  # the fallback deck keeps its own room
            shutil.copyfile(master, OUT / master.name)
            continue
        plate = Image.open(master).convert("RGB")
        if FELT.get(level) is not None:
            plate = recolour(plate, FELT[level])
        plate = in_room(plate, level)
        plate.save(OUT / master.name, "WEBP", quality=90, method=6)
        print(master.stem)


if __name__ == "__main__":
    main()
