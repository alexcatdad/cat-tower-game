# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow"]
# ///
"""Place a raw generation on its 4x master canvas (docs/IMAGE_GEN_CHECKLIST.md).

Crops the subject to its alpha box, scales it with premultiplied alpha so its 1x height is
--height, puts its base on the class anchor (or fills the canvas for `tile` and `tile_block`, or centers it for
`icon`, `fx` and `card`), clears colour under full transparency and marks the anchor with a
magenta pixel.

    uv run tools/art_master.py RAW OUT CLASS --height PX
"""

import argparse

from PIL import Image, ImageChops, ImageDraw

SCALE = 4
PAD = 4
# class: (canvas w, canvas h, anchor x, anchor y) at 1x, from the checklist's canvas table.
CANVAS = {
    "tile": (128, 64, 64, 32),
    "tile_block": (128, 80, 64, 32),
    "tile_tall": (128, 128, 64, 96),
    "small": (96, 96, 48, 80),
    "unit": (128, 128, 64, 112),
    "weapon": (128, 160, 64, 128),
    "large": (192, 192, 96, 176),
    "boss": (384, 384, 192, 352),
    "station": (256, 256, 128, 240),
    "icon": (64, 64, 32, 32),
    "card": (320, 200, 160, 100),
    "fx": (128, 128, 64, 64),
}
# Classes whose drawn base stands on the anchor; the rest sit on the padding or are centered.
FEET = {"small", "unit", "large", "boss", "station"}
CENTERED = {"icon", "card", "fx"}
MAGENTA = (255, 0, 255, 255)


def resize(im: Image.Image, size: tuple[int, int]) -> Image.Image:
    """Resize with premultiplied alpha so transparent colour does not bleed into edges."""
    return im.convert("RGBa").resize(size, Image.Resampling.LANCZOS).convert("RGBA")


def clear_hidden(im: Image.Image) -> Image.Image:
    """Clear near-invisible pixels (alpha under 8), which can carry a stray green matte."""
    a = im.getchannel("A")
    out = Image.new("RGBA", im.size, (0, 0, 0, 0))
    out.paste(im, mask=a.point(lambda v: 255 if v >= 8 else 0))
    return out


def subject(raw: Image.Image) -> Image.Image:
    """Crop to the solid subject, ignoring the faint haze generators leave around it."""
    return raw.crop(raw.getchannel("A").point(lambda v: 255 if v >= 32 else 0).getbbox())


def diamond(raw: Image.Image, w: int, h: int) -> Image.Image:
    """Stretch the subject's box onto the canvas and mask it to an exact 2:1 diamond."""
    sub = resize(subject(raw), (w, h))
    big = Image.new("L", (w * 4, h * 4), 0)
    ImageDraw.Draw(big).polygon([(w * 2, 0), (w * 4, h * 2), (w * 2, h * 4), (0, h * 2)], 255)
    mask = big.resize((w, h), Image.Resampling.LANCZOS)
    sub.putalpha(ImageChops.multiply(sub.getchannel("A"), mask))
    return sub


def tint(im: Image.Image, hex_colour: str) -> Image.Image:
    """Recolour a neutral texture: its mean brightness becomes the colour, shading is kept."""
    lum = im.convert("L")
    hist = lum.histogram(im.getchannel("A"))
    mean = max(1.0, sum(i * n for i, n in enumerate(hist)) / max(1, sum(hist)))
    rgb = [int(hex_colour.lstrip("#")[i : i + 2], 16) for i in (0, 2, 4)]
    bands = [lum.point(lambda v, c=c: min(255, round(v * c / mean))) for c in rgb]
    return Image.merge("RGBA", (*bands, im.getchannel("A")))


def master(raw: Image.Image, cls: str, height: int) -> Image.Image:
    cw, ch, ax, ay = (v * SCALE for v in CANVAS[cls])
    if cls == "tile":
        out = diamond(raw, cw, ch)
    elif cls == "tile_block":
        out = resize(subject(raw), (cw, ch))
    else:
        sub = subject(raw)
        h = height * SCALE
        w = round(sub.width * h / sub.height)
        if w > cw - 2 * PAD * SCALE:
            raise SystemExit(f"{w // SCALE} px wide does not fit {cls}; lower --height")
        sub = resize(sub, (w, h))
        bottom = ay if cls in FEET else ch - PAD * SCALE
        y = (ch - h) // 2 if cls in CENTERED else bottom - h
        if y < PAD * SCALE:
            raise SystemExit(f"{height} px tall does not fit {cls} above its base; lower --height")
        out = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
        out.alpha_composite(sub, ((cw - w) // 2, y))
    out = clear_hidden(out)
    out.putpixel((ax, ay), MAGENTA)
    return out


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("raw")
    p.add_argument("out")
    p.add_argument("cls", choices=sorted(CANVAS))
    p.add_argument("--height", type=int, default=0, help="1x height of the subject (not tile)")
    p.add_argument("--tint", help="recolour a neutral texture to this hex colour, e.g. B79AC8")
    a = p.parse_args()
    raw = Image.open(a.raw).convert("RGBA")
    master(tint(raw, a.tint) if a.tint else raw, a.cls, a.height).save(a.out, optimize=True)


if __name__ == "__main__":
    main()
