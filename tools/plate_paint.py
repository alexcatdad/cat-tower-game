# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow", "requests"]
# ///
"""Paints the plate of one layout from its guide image with the image API (needs OPENAI_API_KEY).

`python3 tools/plate_paint.py LAYOUT_ID OUTDIR` writes OUTDIR/LAYOUT_ID.png from the guide drawn by
tools/plate_guide.py, using art/plates/deck_3.webp as the style reference.
"""

import base64
import io
import os
import sys
from pathlib import Path

import requests
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import plate_guide

MODEL = "gpt-image-2.6-sunburst"
PROMPT = (
    "Image 1 is a flat colour guide of a 12 by 10 grid seen from a fixed 2:1 dimetric isometric "
    "camera. Repaint it as a finished miniature scene in exactly the style of image 2, keeping "
    "every diamond cell exactly where the guide has it: a thin rectangular cat-tree deck of soft "
    "pink felt on short sisal-rope legs with a rope fence on wooden posts and small lanterns "
    "around its rim. Cream guide cells become a cream felt path, the orange cell an orange "
    "entrance patch, the yellow cell a yellow paw-print Nap Spot patch, green cells round green "
    "cushion pads, lilac squares (two cells wide) cream stitched squares for buildings, pink "
    "cells stay pink felt. Do not move, add, remove or reshape any path, pad or square. Around "
    "the deck: a warm wooden floor, a sunny window with paw-print curtains on the left, a small "
    "cat tree and a bookshelf behind, a yarn basket in front right, golden late-afternoon light "
    "from the upper left, soft clay-toy rendering. No characters, no buildings, no text."
)


def png_bytes(image: Image.Image) -> bytes:
    buffer = io.BytesIO()
    image.save(buffer, "PNG")
    return buffer.getvalue()


def main() -> None:
    layout_id, out = sys.argv[1], Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    guide = plate_guide.draw(plate_guide.layouts()[layout_id])
    style = Image.open(plate_guide.ROOT / "art" / "plates" / "deck_3.webp").convert("RGB")
    response = requests.post(
        "https://api.openai.com/v1/images/edits",
        headers={"Authorization": "Bearer " + os.environ["OPENAI_API_KEY"]},
        files=[
            ("image[]", ("guide.png", png_bytes(guide), "image/png")),
            ("image[]", ("style.png", png_bytes(style), "image/png")),
        ],
        data={
            "model": MODEL,
            "prompt": PROMPT,
            "size": "1792x1152",
            "quality": "high",
            "n": "1",
        },
        timeout=900,
    )
    response.raise_for_status()
    data = base64.b64decode(response.json()["data"][0]["b64_json"])
    (out / f"{layout_id}.png").write_bytes(data)
    print(f"{layout_id}: wrote {len(data)} bytes")


if __name__ == "__main__":
    main()
