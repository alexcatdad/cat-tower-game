# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow", "numpy"]
# ///
"""Check art/ against docs/IMAGE_GEN_CHECKLIST.md: names, sizes, padding, anchors, keying, ticks.

Walks art/export/, art/masters/ and the iCloud masters folder ($ART_MASTERS, default below;
skipped with a warning when absent, as in CI). Prints every problem and exits 1 if there is one.
"""

import os
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / "art"
CHECKLIST = ROOT / "docs" / "IMAGE_GEN_CHECKLIST.md"
ICLOUD = "~/Library/Mobile Documents/com~apple~CloudDocs/CatTowerArt/masters"
SCALE = 4
PAD = 4
# Opaque magenta (255, 0, 255, 255) read as one little-endian word.
MAGENTA = 0xFFFF00FF
# class: (canvas w, canvas h, anchor x, anchor y) at 1x; None anchor = placed by layout.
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
    "tower": (1024, 2048, None, None),
    "icon": (64, 64, 32, 32),
    "card": (320, 200, None, None),
    "fx": (128, 128, 64, 64),
    "backdrop": (1800, 1200, None, None),
}
UI = {"icon", "card"}
SECTIONS = {
    "Tiles and boards": "tiles",
    "Kittens": "kittens",
    "Mobs": "mobs",
    "Bosses": "bosses",
    "Defenders": "defenders",
    "Weapons": "weapons",
    "Traps and structures": "traps",
    "Stations": "stations",
    "Conclave (shop and storage)": "conclave",
    "Rewards": "rewards",
    "Consumables and effects": "consumables",
    "Floor handoff and alerts": "alerts",
    "HUD and resources": "hud",
    "Household backdrop": "backdrop",
    "Shared effects": "effects",
    "App, screens and interface kit": "app",
}
DIRS = {"se", "sw", "ne", "nw", "e", "w", "s", "n", "front", "side", "iso", "aligned"}
NAME = re.compile(r"[a-z0-9_.]+(?:_[a-z]+(?:-[a-z]+)+)?(?:@[23]x)?\.png")
# An element line; the canvas class is the first backticked word after the id, when there is one.
ELEMENT = re.compile(
    r"^\s*- \[[ x]\] \*\*\[.*?\]\(.*?\)\*\* \(`([a-z0-9_.]+)`\)(?:: [^`]*`([a-z_]+)`)?"
)
ROW = re.compile(r"^\s*- \[([ x])\] .*?`([a-z0-9_<>@.-]+\.png)`(?:[^;]*; (\d+) frames?)?")
HEADING = re.compile(r"^### (.+)$")


@dataclass
class Row:
    section: str
    element: str
    cls: str
    frames: int
    ticked: bool
    files: list[Path] = field(default_factory=list)


def asset_rows() -> dict[str, Row]:
    """Map each master file name (or <state> pattern) in the asset list to its row."""
    rows: dict[str, Row] = {}
    section = element = cls = ""
    started = False
    for line in CHECKLIST.read_text().splitlines():
        if line.startswith("## Asset list"):
            started = True
        if not started:
            continue
        if m := HEADING.match(line):
            section = SECTIONS.get(m[1], "")
        elif m := ELEMENT.match(line):
            element, cls = m[1], m[2] or "ui"
        elif (m := ROW.match(line)) and element:
            rows[m[2]] = Row(section, element, cls, int(m[3] or 1), m[1] == "x")
    return rows


def dir_count(stem: str) -> int:
    tail = stem.rsplit("_", 1)[-1].split("-")
    return len(tail) if all(d in DIRS for d in tail) else 1


def find_row(rows: dict[str, Row], name: str) -> Row | None:
    if name in rows:
        return rows[name]
    for key, row in rows.items():
        if "<state>" in key:
            pre, post = key.split("<state>")
            if name.startswith(pre) and name.endswith(post):
                return row
    return None


def check_file(path: Path, rows: dict[str, Row], master: bool, errors: list[str]) -> None:
    rel = path.relative_to(path.parents[2])
    if not NAME.fullmatch(path.name):
        errors.append(f"{rel}: name does not match the file layout")
        return
    scale_m = re.search(r"@([23])x\.png$", path.name)
    if master == bool(scale_m):
        errors.append(
            f"{rel}: {'masters' if master else 'exports'} need {'no' if master else 'a'} @2x/@3x suffix"
        )
        return
    name = re.sub(r"@[23]x", "", path.name)
    row = find_row(rows, name)
    if row is None:
        errors.append(f"{rel}: no asset-list row for {name}")
        return
    if (path.parents[1].name, path.parent.name) != (row.section, row.element):
        errors.append(f"{rel}: belongs in {row.section}/{row.element}/")
    row.files.append(path)
    scale = SCALE if master else int(scale_m[1])
    hero = name.endswith("_hero.png")
    import numpy as np
    from PIL import Image

    im = Image.open(path)
    # Classes placed by layout (and `ui`, with no fixed canvas) keep their heroes at generated size.
    free = (
        row.cls not in CANVAS
        or row.cls in ("backdrop", "tower")
        or (hero and CANVAS[row.cls][2] is None)
    )
    cw, ch, ax, ay = (
        (im.width // scale, im.height // scale, None, None) if free else CANVAS[row.cls]
    )
    cols, nrows = (1, 1) if hero else (row.frames, dir_count(name[:-4]))
    want = (cw * scale * cols, ch * scale * nrows)
    if not free and im.size != want:
        errors.append(f"{rel}: size {im.size[0]}x{im.size[1]}, expected {want[0]}x{want[1]}")
        return
    if im.mode != "RGBA":
        errors.append(f"{rel}: mode {im.mode}, expected RGBA")
        return
    pixels = np.asarray(im)
    cell_w, cell_h, pad = cw * scale, ch * scale, PAD * scale
    packed = np.ascontiguousarray(pixels).view("<u4")[:, :, 0]
    is_magenta = packed == MAGENTA
    magenta = [(int(x), int(y)) for y, x in np.argwhere(is_magenta)]
    if not master and magenta:
        errors.append(f"{rel}: magenta anchor pixels left in an export")
    if master and ax is not None:
        near = [(x, y) for x, y in magenta if x < cell_w and y < cell_h]
        if not near:
            errors.append(f"{rel}: no magenta anchor dot in the first cell")
        elif min(abs(x - ax * scale) + abs(y - ay * scale) for x, y in near) > 2 * scale:
            errors.append(f"{rel}: anchor dot more than 2 px (1x) from ({ax}, {ay})")
    r, g, b, a = (pixels[:, :, i] for i in range(4))
    # Left over from a #00FF00 key: soft green edges.
    fringe = int(((a > 0) & (a < 255) & (g > 150) & (g > 1.6 * np.maximum(r, b))).sum())
    # Floor tiles must touch their neighbours, so tiles keep no padding (open question).
    if not free and row.cls not in ("tile", "tile_block"):
        xs = np.arange(im.width) % cell_w
        ys = np.arange(im.height) % cell_h
        edge_x = (xs < pad) | (xs >= cell_w - pad)
        edge_y = (ys < pad) | (ys >= cell_h - pad)
        outside = (edge_x[None, :] | edge_y[:, None]) & (a > 0) & ~is_magenta
        hits = np.argwhere(outside)
        if len(hits):
            y, x = (int(v) for v in hits[0])
            errors.append(f"{rel}: opaque pixel at ({x}, {y}) inside the {PAD} px padding")
            return
    if fringe > 20:
        errors.append(f"{rel}: {fringe} green-fringe pixels")


def main() -> int:
    rows = asset_rows()
    errors: list[str] = []
    roots = [(ART / "masters", True), (ART / "export", False)]
    icloud = Path(os.environ.get("ART_MASTERS", ICLOUD)).expanduser()
    if icloud.is_dir():
        roots.append((icloud, True))
    else:
        print(f"warning: {icloud} not found; skipping sheet and variant masters", file=sys.stderr)
    for root, master in roots:
        for path in sorted(root.glob("*/*/*.png")):
            check_file(path, rows, master, errors)
        for path in sorted(root.rglob("*.png")):
            if len(path.relative_to(root).parts) != 3:
                errors.append(f"{path}: expected <section>/<id>/<file>")
    for name, row in rows.items():
        masters = [p for p in row.files if not re.search(r"@[23]x", p.name)]
        exports = {re.search(r"@([23])x", p.name)[1] for p in row.files if p not in masters}
        if row.ticked and not row.files:
            errors.append(f"{name}: ticked in the checklist but no file")
        if exports and not masters and icloud.is_dir():
            errors.append(f"{name}: exported with no master")
        if row.cls in UI and exports and exports != {"2", "3"}:
            errors.append(f"{name}: UI asset needs both @2x and @3x")
    for e in errors:
        print(e)
    print(f"art-check: {len(errors)} problem(s)", file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
