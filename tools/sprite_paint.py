# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow", "requests"]
# ///
"""Paints a four-direction sprite sheet of one element in the deck 3 style (needs OPENAI_API_KEY).

`python3 tools/sprite_paint.py ELEMENT_HERO.png "what it is" OUT.png [--front]` sends the element's existing hero as the
design reference and a crop of art/plates/deck_3.webp as the style reference, and asks for the element four
times on a transparent background, one per isometric diagonal (SE, NE, SW, NW), in a 2 by 2 sheet. With --front it paints one front-facing copy instead (an icon or a trap seen straight on).
"""

import base64
import io
import os
import sys
from pathlib import Path

import requests
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
MODEL = "gpt-image-2.6-sunburst"
PROMPT = (
    "Image 1 is the existing design of {what}. Image 2 shows the art style of the finished game: soft "
    "clay-toy miniature, warm golden light from the upper left, felt and rope textures. Redraw the design "
    "of image 1 in exactly the style of image 2, as four separate copies on a transparent background in a "
    "2 by 2 sheet, each centred in its own quarter with empty space around it and nothing touching the "
    "quarter edges. All four use the same fixed 2:1 dimetric isometric camera, about 30 degrees above the "
    "floor, with the feet on the floor plane. Top left: facing south-east (front toward the lower right "
    "of the image, seen from the front). Top right: facing north-east (front toward the upper right, "
    "seen from behind). Bottom left: facing south-west (front toward the lower left). Bottom right: facing "
    "north-west (front toward the upper left, seen from behind). Identical design, colours and size in "
    "all four. No shadows, no text, no ground."
)
FRONT_PROMPT = (
    "Image 1 is the existing design of {what}. Image 2 shows the art style of the finished game: soft "
    "clay-toy miniature, warm golden light from the upper left, felt and rope textures. Redraw the design "
    "of image 1 in exactly the style of image 2, as one single copy centred on a transparent background "
    "with empty space around it, seen straight from the front with only a little height from above. Keep "
    "the same shapes and colours. No shadow, no text, no ground."
)


def png_bytes(image: Image.Image) -> bytes:
    buffer = io.BytesIO()
    image.save(buffer, "PNG")
    return buffer.getvalue()


def main() -> None:
    hero, what, out = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3])
    front = "--front" in sys.argv[4:]
    plate = Image.open(ROOT / "art" / "plates" / "deck_3.webp").convert("RGB")
    style = plate.crop((560, 330, 1160, 730)).resize((900, 600))
    design = Image.open(hero).convert("RGBA")
    response = requests.post(
        "https://api.openai.com/v1/images/edits",
        headers={"Authorization": "Bearer " + os.environ["OPENAI_API_KEY"]},
        files=[
            ("image[]", ("design.png", png_bytes(design), "image/png")),
            ("image[]", ("style.png", png_bytes(style), "image/png")),
        ],
        data={
            "model": MODEL,
            "prompt": (FRONT_PROMPT if front else PROMPT).format(what=what),
            "size": "1024x1024" if front else "1536x1024",
            "quality": "high",
            "background": "transparent",
            "n": "1",
        },
        timeout=900,
    )
    response.raise_for_status()
    data = base64.b64decode(response.json()["data"][0]["b64_json"])
    out.write_bytes(data)
    print(f"{out}: wrote {len(data)} bytes")


if __name__ == "__main__":
    main()
