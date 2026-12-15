#!/usr/bin/env -S uv run --quiet
"""Draws the floor layouts of definitions/layouts.gd from lane polylines.

Each layout is lanes (axis-aligned polylines of (row, col) points), entrances, a Nap Spot, 2x2
lots by top-left (row, col) and a pad count. Pads are picked greedily to cover the most lane
cells within reach. Run `python3 tools/gen_layouts.py` to print the GDScript table, or
`--write` to replace the table in definitions/layouts.gd. The layouts are the source of truth
once written; edit the table there by hand or re-run this tool.
"""

from __future__ import annotations

import sys
from pathlib import Path

W, H = 12, 10
REACH = 3

# id: (tier, entrances, goal, polylines, lots, pads)
SPECS: dict[str, tuple] = {
    "t1_diamond": (
        1,
        [(4, 0)],
        (4, 11),
        [
            [(4, 0), (4, 3)],
            [(4, 3), (2, 3), (2, 8), (4, 8)],
            [(4, 3), (6, 3), (6, 8), (4, 8)],
            [(4, 8), (4, 11)],
        ],
        [(0, 0), (0, 10), (8, 0), (8, 10)],
        11,
    ),
    "t1_serpent": (
        1,
        [(1, 0)],
        (5, 11),
        [[(1, 0), (1, 10), (5, 10)], [(1, 5), (7, 5), (7, 10), (5, 10)], [(5, 10), (5, 11)]],
        [(3, 0), (6, 0), (3, 7), (8, 8)],
        11,
    ),
    "t1_trident": (
        1,
        [(5, 0)],
        (4, 11),
        [
            [(5, 0), (5, 4)],
            [(5, 4), (5, 10), (4, 10), (4, 11)],
            [(5, 4), (1, 4), (1, 10), (4, 10)],
            [(5, 4), (8, 4), (8, 10), (5, 10)],
        ],
        [(2, 0), (7, 0), (2, 6), (6, 6)],
        11,
    ),
    "t2_crossbar": (
        2,
        [(2, 0), (7, 0)],
        (4, 11),
        [[(2, 0), (2, 10), (7, 10)], [(7, 0), (7, 10)], [(2, 5), (7, 5)], [(4, 5), (4, 11)]],
        [(0, 0), (0, 10), (8, 0), (8, 10), (5, 7)],
        10,
    ),
    "t2_pincer": (
        2,
        [(1, 0), (8, 0)],
        (5, 11),
        [
            [(1, 0), (1, 6), (8, 6), (8, 0)],
            [(1, 6), (1, 10), (5, 10)],
            [(8, 6), (8, 10), (5, 10)],
            [(5, 6), (5, 11)],
        ],
        [(3, 0), (6, 0), (3, 8), (6, 8), (3, 3)],
        10,
    ),
    "t2_funnel": (
        2,
        [(3, 0), (6, 0)],
        (4, 11),
        [
            [(3, 0), (3, 4)],
            [(6, 0), (6, 4)],
            [(3, 4), (6, 4)],
            [(4, 4), (4, 11)],
            [(3, 4), (1, 4), (1, 8), (4, 8)],
            [(6, 4), (8, 4), (8, 8), (4, 8)],
        ],
        [(0, 10), (6, 10), (2, 5), (5, 5), (8, 0)],
        10,
    ),
    "t3_trunk": (
        3,
        [(1, 0), (4, 0), (8, 0)],
        (5, 11),
        [
            [(1, 0), (1, 4)],
            [(4, 0), (4, 4)],
            [(8, 0), (8, 4)],
            [(1, 4), (8, 4)],
            [(5, 4), (5, 11)],
            [(1, 4), (1, 9), (5, 9)],
            [(8, 4), (8, 9), (5, 9)],
        ],
        [(2, 6), (6, 6), (2, 10), (6, 10), (2, 0)],
        9,
    ),
    "t3_crossroads": (
        3,
        [(0, 3), (9, 3), (4, 0)],
        (4, 11),
        [
            [(0, 3), (9, 3)],
            [(4, 0), (4, 3)],
            [(4, 3), (4, 11)],
            [(2, 3), (2, 8), (4, 8)],
            [(7, 3), (7, 8), (4, 8)],
        ],
        [(0, 5), (5, 5), (0, 9), (8, 6), (5, 9)],
        9,
    ),
    "t3_lattice": (
        3,
        [(0, 0), (4, 0), (9, 0)],
        (5, 11),
        [
            [(0, 0), (0, 8)],
            [(4, 0), (4, 8)],
            [(9, 0), (9, 8)],
            [(0, 3), (9, 3)],
            [(0, 8), (9, 8)],
            [(5, 8), (5, 11)],
        ],
        [(1, 5), (5, 5), (6, 0), (1, 9), (7, 9)],
        9,
    ),
    "t4_twin_arch": (
        4,
        [(1, 0), (5, 0), (8, 0)],
        (3, 11),
        [
            [(1, 0), (1, 9)],
            [(5, 0), (5, 5)],
            [(8, 0), (8, 9)],
            [(1, 5), (8, 5)],
            [(3, 5), (3, 11)],
            [(1, 9), (3, 9)],
            [(3, 9), (8, 9)],
        ],
        [(6, 1), (2, 1), (5, 6), (5, 10), (0, 10), (8, 10)],
        8,
    ),
    "t4_hourglass": (
        4,
        [(0, 2), (9, 2), (5, 0)],
        (5, 11),
        [
            [(0, 2), (9, 2)],
            [(5, 0), (5, 2)],
            [(2, 2), (2, 8), (5, 8)],
            [(8, 2), (8, 8), (5, 8)],
            [(5, 8), (5, 11)],
        ],
        [(3, 4), (6, 4), (0, 5), (0, 9), (3, 9), (6, 9)],
        8,
    ),
    "t4_double_arch": (
        4,
        [(2, 0), (5, 0), (8, 0)],
        (5, 11),
        [
            [(2, 0), (2, 9), (5, 9)],
            [(5, 0), (5, 3)],
            [(8, 0), (8, 3)],
            [(2, 3), (8, 3)],
            [(8, 3), (8, 9), (5, 9)],
            [(5, 9), (5, 11)],
        ],
        [(3, 0), (6, 0), (3, 5), (6, 5), (0, 5), (0, 9)],
        8,
    ),
    "t5_ring": (
        5,
        [(1, 0), (4, 0), (8, 0)],
        (4, 5),
        [
            [(1, 0), (1, 10), (8, 10), (8, 1), (1, 1)],
            [(8, 0), (8, 1)],
            [(4, 1), (4, 4)],
            [(4, 0), (4, 1)],
            [(1, 5), (4, 5)],
            [(4, 5), (8, 5)],
            [(4, 5), (4, 10)],
        ],
        [(2, 2), (2, 7), (5, 2), (5, 7)],
        7,
    ),
    "t5_lattice_ii": (
        5,
        [(0, 0), (4, 0), (9, 0)],
        (5, 11),
        [
            [(0, 0), (0, 8)],
            [(4, 0), (4, 8)],
            [(9, 0), (9, 8)],
            [(0, 3), (9, 3)],
            [(0, 6), (9, 6)],
            [(0, 8), (9, 8)],
            [(5, 8), (5, 11)],
        ],
        [(1, 9), (7, 9), (6, 0), (1, 0)],
        7,
    ),
    "t5_maze": (
        5,
        [(1, 0), (5, 0), (8, 0)],
        (3, 11),
        [
            [(1, 0), (1, 3)],
            [(5, 0), (5, 3)],
            [(8, 0), (8, 3)],
            [(1, 3), (8, 3)],
            [(1, 3), (1, 7), (3, 7)],
            [(8, 3), (8, 7), (5, 7)],
            [(3, 7), (3, 11)],
            [(3, 7), (5, 7)],
            [(5, 7), (5, 10), (3, 10)],
        ],
        [(2, 4), (6, 4), (6, 8), (0, 8), (6, 0)],
        7,
    ),
}


def cells_of(poly):
    out = []
    for (r0, c0), (r1, c1) in zip(poly, poly[1:]):
        assert r0 == r1 or c0 == c1, poly
        dr = (r1 > r0) - (r1 < r0)
        dc = (c1 > c0) - (c1 < c0)
        r, c = r0, c0
        out.append((r, c))
        while (r, c) != (r1, c1):
            r += dr
            c += dc
            out.append((r, c))
    return out


def build(name, spec):
    tier, entrances, goal, polys, lots, pad_count = spec
    grid = [["."] * W for _ in range(H)]
    lanes = set()
    for poly in polys:
        lanes.update(cells_of(poly))
    lot_cells = set()
    for r, c in lots:
        for dr in (0, 1):
            for dc in (0, 1):
                cell = (r + dr, c + dc)
                assert cell not in lanes, (name, "lot on lane", cell)
                assert cell not in lot_cells, (name, "lot overlap", cell)
                assert r + dr < H and c + dc < W, (name, "lot off grid", cell)
                lot_cells.add(cell)
    for r, c in lanes:
        grid[r][c] = "="
    for r, c in entrances:
        assert (r, c) in lanes, (name, "entrance off lane", (r, c))
        grid[r][c] = "E"
    assert goal in lanes, (name, "goal off lane")
    grid[goal[0]][goal[1]] = "N"
    for r, c in lot_cells:
        grid[r][c] = "L"
    candidates = set()
    for r, c in lanes:
        for dr, dc in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            cell = (r + dr, c + dc)
            if (
                0 <= cell[0] < H
                and 0 <= cell[1] < W
                and cell not in lanes
                and cell not in lot_cells
            ):
                candidates.add(cell)
    # Pad cells must not fill the doorway just inside the entrance or the Nap Spot's lane.
    walk = lanes - set(entrances) - {goal}
    covered = set()
    pads = []
    for _ in range(pad_count):
        best = None
        for cell in sorted(candidates):
            gain = sum(
                1
                for lane in walk - covered
                if abs(lane[0] - cell[0]) + abs(lane[1] - cell[1]) <= REACH
            )
            spread = min([abs(q[0] - cell[0]) + abs(q[1] - cell[1]) for q in pads], default=99)
            key = (gain, min(spread, 6), -cell[0], -cell[1])
            if best is None or key > best[0]:
                best = (key, cell)
        if best is None:
            break
        cell = best[1]
        pads.append(cell)
        candidates.discard(cell)
        for lane in walk:
            if abs(lane[0] - cell[0]) + abs(lane[1] - cell[1]) <= REACH:
                covered.add(lane)
    for r, c in pads:
        grid[r][c] = "P"
    return ["".join(row) for row in grid]


def table() -> str:
    lines = ["const LAYOUTS := {"]
    import gen_floors

    entries = [(name, spec[0], build(name, spec)) for name, spec in SPECS.items()]
    entries += [(name, tier, rows) for name, (tier, rows) in gen_floors.library().items()]
    for name, tier, rows in entries:
        lines.append(f'\t"{name}":')
        lines.append("\t{")
        lines.append(f'\t\t"tier": {tier},')
        lines.append('\t\t"rows":')
        lines.append("\t\t[")
        for row in rows:
            lines.append(f'\t\t\t"{row}",')
        lines.append("\t\t],")
        lines.append("\t},")
    lines.append("}")
    return "\n".join(lines)


if __name__ == "__main__":
    text = table()
    if "--write" in sys.argv:
        path = Path(__file__).resolve().parent.parent / "definitions" / "layouts.gd"
        source = path.read_text()
        start = source.index("const LAYOUTS := {")
        end = source.index("\n}\n", start) + 3
        path.write_text(source[:start] + text + source[end:])
    else:
        print(text)
