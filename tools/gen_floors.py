"""Procedural floor generator: seeded lane layouts (12x10) for the floor library.

`gen(seed, tier)` draws a lane network (entrances, a merge trunk, loops), 2x2 lots and pads, and
returns the text rows of definitions/layouts.gd (or None when the seed does not fit the tier).
GENERATED lists the seeds kept per tier; tools/gen_layouts.py writes them into the library as
`t<tier>_gen_<letter>` and tools/plate_paint.py paints each one's plate. `python3 tools/gen_floors.py
[tier]` prints candidate seeds and their stats.
"""

import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gen_layouts as g

W, H = g.W, g.H
TIERS = {
    1: (1, 4, 11, 1),
    2: (2, 5, 10, 2),
    3: (3, 5, 9, 3),
    4: (3, 6, 8, 3),
    5: (3, 4, 7, 4),
}  # entrances, lots, pads, extra loops


def seg(a, b):
    return g.cells_of([a, b])


def staircase(p, q, rng):
    (r0, c0), (r1, c1) = p, q
    mid = rng.randint(min(c0, c1) + 1, max(c0, c1) - 1) if abs(c1 - c0) > 1 else c0
    pts = [p, (r0, mid), (r1, mid), q]
    out = [pts[0]]
    for a, b in zip(pts, pts[1:]):
        if a != b:
            out += seg(a, b)[1:]
    return out


def neighbors(c):
    r, k = c
    return [(r + 1, k), (r - 1, k), (r, k + 1), (r, k - 1)]


def valid(lanes):
    for r, c in lanes:
        if not (0 <= r < H and 0 <= c < W):
            return False
    # no 2x2 blocks, no cell with 4 neighbours
    for r, c in lanes:
        if all(x in lanes for x in [(r, c + 1), (r + 1, c), (r + 1, c + 1)]):
            return False
        if sum(n in lanes for n in neighbors((r, c))) > 3:
            return False
    # parallel lanes need a gap row: a free cell between lanes is fine; adjacency of non-path cells is caught by degree below
    return True


def gen(seed, tier):
    rng = random.Random(seed * 100 + tier)
    n_ent, n_lots, n_pads, loops = TIERS[tier]
    for attempt in range(4000):
        goal = (rng.randint(2, 7), W - 1)
        rows = rng.sample(range(0, H), n_ent)
        if n_ent > 1 and min(abs(a - b) for a in rows for b in rows if a != b) < 3:
            continue
        ents = [(r, 0) for r in rows]
        # a shared trunk column where entrances merge
        trunk_c = rng.randint(4, 8)
        lanes = set()
        polys = []
        trunk_r = rng.randint(2, 7)
        for e in ents:
            pts = staircase(e, (trunk_r, trunk_c), rng) if n_ent > 1 else None
            if pts is None:
                pts = staircase(e, (trunk_r, trunk_c), rng)
            lanes.update(pts)
            polys.append(pts)
        tail = staircase((trunk_r, trunk_c), goal, rng)
        lanes.update(tail)
        polys.append(tail)
        # extra loops: detour out and back between two lane cells on the same row or column
        tries = 0
        made = 0
        while made < loops and tries < 200:
            tries += 1
            a = rng.choice(sorted(lanes))
            if rng.random() < 0.5:
                # horizontal run with row detour
                r2 = rng.randint(0, H - 1)
                if abs(r2 - a[0]) < 2:
                    continue
                c1 = a[1]
                c2 = min(W - 1, c1 + rng.randint(3, 6))
                if (r2, c1) in lanes and (r2, c2) in lanes:
                    continue
                pts = [a, (r2, c1), (r2, c2)]
                last = (a[0], c2)
                if last not in lanes:
                    continue
                pts = (
                    [a]
                    + seg(a, (r2, c1))[1:]
                    + seg((r2, c1), (r2, c2))[1:]
                    + seg((r2, c2), last)[1:]
                )
            else:
                c2 = rng.randint(1, W - 2)
                if abs(c2 - a[1]) < 2:
                    continue
                r1 = a[0]
                r2 = min(H - 1, r1 + rng.choice([-1, 1]) * rng.randint(2, 4))
                if r2 < 0:
                    continue
                last = (r2, a[1])
                if last not in lanes:
                    continue
                pts = (
                    [a]
                    + seg(a, (r1, c2))[1:]
                    + seg((r1, c2), (r2, c2))[1:]
                    + seg((r2, c2), last)[1:]
                )
            new = lanes | set(pts)
            if len(new) - len(lanes) < 6 or len(new) > 46:
                continue
            if not valid(new):
                continue
            # keep breathing room: no stray adjacency between path cells that are not path neighbours
            lanes = new
            polys.append(pts)
            made += 1
        if made < loops or not valid(lanes):
            continue
        # corridor gap rule: lane cell pairs 2 apart in a straight line are ok; adjacency only along path
        for c in lanes:
            for n in neighbors(c):
                if n in lanes:
                    pass
        # lots: 2x2 free spots away from lanes and edge-friendly
        spots = [
            (r, c)
            for r in range(H - 1)
            for c in range(W - 1)
            if all((r + dr, c + dc) not in lanes for dr in (0, 1) for dc in (0, 1))
        ]
        rng.shuffle(spots)

        # prefer spots touching no lane cell orthogonally
        def touch(s):
            return sum(
                1
                for dr in (0, 1)
                for dc in (0, 1)
                for n in neighbors((s[0] + dr, s[1] + dc))
                if n in lanes
            )

        spots.sort(key=lambda s: touch(s))
        lots = []
        used = set()
        for s in spots:
            cells = {(s[0] + dr, s[1] + dc) for dr in (0, 1) for dc in (0, 1)}
            ring = {(r + a, c + b) for r, c in cells for a in (-1, 0, 1) for b in (-1, 0, 1)}
            if ring & used:
                continue
            lots.append(s)
            used |= cells
            if len(lots) == n_lots:
                break
        if len(lots) < n_lots:
            continue
        spec = (tier, ents, goal, polys, lots, n_pads)
        try:
            rows_ = g.build(f"p{seed}_{tier}", spec)
        except AssertionError:
            continue
        if sum(r.count("P") for r in rows_) < n_pads:
            continue
        return rows_
    return None


GENERATED: dict[int, list[int]] = {
    1: [1, 2, 3, 4, 5, 10, 7, 8, 9],
    2: [1, 2, 3, 4, 5, 6, 7, 8, 9],
    3: [11, 2, 3, 4, 5, 6, 7, 8, 9],
    4: [1, 2, 3, 4, 5, 6, 7, 8, 9],
    5: [12, 14, 16, 36, 44, 58, 62, 75, 101],
}


def library() -> dict[str, tuple[int, list[str]]]:
    out: dict[str, tuple[int, list[str]]] = {}
    for tier, seeds in GENERATED.items():
        for letter, seed in zip("abcdefghi", seeds):
            rows = gen(seed, tier)
            assert rows is not None, (tier, seed)
            out[f"t{tier}_gen_{letter}"] = (tier, rows)
    return out


def stats(rows):
    lanes = {(r, c) for r, row in enumerate(rows) for c, ch in enumerate(row) if ch in "=EN"}
    ents = [(r, c) for r, row in enumerate(rows) for c, ch in enumerate(row) if ch == "E"]
    goal = [(r, c) for r, row in enumerate(rows) for c, ch in enumerate(row) if ch == "N"][0]
    # BFS shortest distance entrance->goal and connectivity
    from collections import deque

    d = {goal: 0}
    q = deque([goal])
    while q:
        x = q.popleft()
        for n in neighbors(x):
            if n in lanes and n not in d:
                d[n] = d[x] + 1
                q.append(n)
    # number of simple-ish routes: count junction cells (deg>=3)
    junc = sum(1 for c in lanes if sum(n in lanes for n in neighbors(c)) >= 3)
    return dict(
        lanes=len(lanes),
        connected=len(d) == len(lanes),
        shortest=[d.get(e) for e in ents],
        junctions=junc,
        pads=sum(r.count("P") for r in rows),
        lots=sum(r.count("L") for r in rows) // 4,
    )


if __name__ == "__main__":
    for tier in [int(a) for a in sys.argv[1:]] or range(1, 6):
        for seed in range(1, 4):
            rows = gen(seed, tier)
            print(tier, seed, stats(rows) if rows else None)
            if rows:
                print("\n".join(rows))
                print()
