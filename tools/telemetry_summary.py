#!/usr/bin/env python3
"""Summarize Cat Tower playtest telemetry (session-*.jsonl, or a zip of them) as Markdown.

    python3 tools/telemetry_summary.py PATH [PATH ...]

PATH is a .jsonl file, a .zip made by F4 in the game, or a folder of either. See docs/TELEMETRY.md.
"""

from __future__ import annotations

import json
import sys
import zipfile
from collections import Counter
from pathlib import Path


def load(path: Path) -> list[tuple[str, list[dict]]]:
    """Returns (name, records) for every log under path."""
    logs: list[tuple[str, list[dict]]] = []
    if path.is_dir():
        for child in sorted(path.iterdir()):
            logs.extend(load(child))
    elif path.suffix == ".zip":
        with zipfile.ZipFile(path) as archive:
            for name in sorted(archive.namelist()):
                if name.endswith(".jsonl"):
                    logs.append((name, parse(archive.read(name).decode("utf-8"))))
    elif path.suffix == ".jsonl":
        logs.append((path.name, parse(path.read_text(encoding="utf-8"))))
    return logs


def parse(text: str) -> list[dict]:
    records = []
    for line in text.splitlines():
        try:
            records.append(json.loads(line))
        except json.JSONDecodeError:
            continue  # a crash can cut the last line short
    return records


def summarize(name: str, records: list[dict]) -> str:
    start = next((r for r in records if r["kind"] == "session_start"), {})
    ended = any(r["kind"] == "session_end" for r in records)
    out = [f"## {name}", ""]
    out.append(
        f"seed {start.get('seed', '?')}, rules {start.get('rules', '?')}, "
        f"{start.get('os', '?')} {start.get('build', '')}, started {start.get('started_utc', '?')}"
    )
    last_t = records[-1]["t"] if records else 0
    closing = "closed cleanly" if ended else "NO session_end: the game crashed or was killed"
    out.append(f"Wall time {last_t / 60000:.1f} min, {len(records)} records, {closing}.")
    out.append("")

    commands = [r for r in records if r["kind"] == "command"]
    ops = Counter(r["command"].get("op", "?") for r in commands)
    errors = Counter((r["command"].get("op", "?"), r["error"]) for r in commands if r.get("error"))
    out.append(
        f"Commands: {len(commands)} ({', '.join(f'{o} {n}' for o, n in ops.most_common(8))})"
    )
    if errors:
        out.append("Refused commands (op, error: count):")
        out += [f"- {op}, {err}: {n}" for (op, err), n in errors.most_common(10)]
    out.append("")

    waves = [r for r in records if r["kind"] == "event" and r["code"] == "wave_ended"]
    snapshots = [r for r in records if r["kind"] == "snapshot" and r["after"] == "wave_ended"]
    if waves:
        out.append("| wave | kills | leaks | boss | comfort | fish | floors | wall min |")
        out.append("|---|---|---|---|---|---|---|---|")
        for wave, snap in zip(waves, snapshots + [{}] * len(waves)):
            f, st = wave["fields"], snap.get("state", {})
            out.append(
                f"| {f.get('wave')} | {f.get('kills')} | {f.get('leaks')} | {f.get('boss')} | "
                f"{st.get('comfort', '')} | {st.get('fish', '')} | {st.get('floors', '')} | "
                f"{wave['t'] / 60000:.1f} |"
            )
        out.append("")
    lost = [r for r in records if r["kind"] == "event" and r["code"] == "run_lost"]
    for r in lost:
        f = r["fields"]
        out.append(f"RUN LOST at wave {f.get('wave')}: {f.get('cause')} ({f.get('kind')}).")

    events = Counter(r["code"] for r in records if r["kind"] == "event")
    interesting = {
        k: v
        for k, v in events.items()
        if k
        in {
            "enemy_arrived",
            "fish_stolen",
            "kitten_injured",
            "element_destroyed",
            "comfort_restored",
        }
    }
    if interesting:
        out.append(
            "Notable events: " + ", ".join(f"{k} {v}" for k, v in sorted(interesting.items()))
        )

    ui = Counter(
        f"{r['action']} {r.get('detail', '')}".strip() for r in records if r["kind"] == "ui"
    )
    if ui:
        out.append("UI: " + ", ".join(f"{k} x{n}" for k, n in ui.most_common(12)))

    perf = [r for r in records if r["kind"] == "perf"]
    if perf:
        fps = sorted(r["fps"] for r in perf)
        worst = max(r["worst_frame_ms"] for r in perf)
        out.append(
            f"Performance: median {fps[len(fps) // 2]} fps, lowest sample {fps[0]} fps, "
            f"worst frame {worst} ms."
        )
    problems = [r for r in records if r["kind"] in ("engine_error", "engine_warning")]
    if problems:
        out.append("")
        out.append(f"Engine problems ({len(problems)}):")
        counted = Counter((r["kind"], r["text"]) for r in problems)
        out += [
            f"- {k.removeprefix('engine_')}: {t} (x{n})" for (k, t), n in counted.most_common(10)
        ]
    out.append("")
    return "\n".join(out)


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__, file=sys.stderr)
        return 2
    logs = [log for arg in argv for log in load(Path(arg))]
    if not logs:
        print("No telemetry logs found.", file=sys.stderr)
        return 1
    print("# Cat Tower telemetry\n")
    for name, records in logs:
        print(summarize(name, records))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
