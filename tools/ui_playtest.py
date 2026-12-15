#!/usr/bin/env python3
"""Run click-driven UI scenarios (tests/ui_scenarios.gd) against the real graphical scene.

Each run is one headless engine process that sends real input events to the scene, with its own
save slot and report, so seeds run side by side. Exit status is non-zero on any finding.

  python3 tools/ui_playtest.py smoke
  python3 tools/ui_playtest.py full --seeds 1,2,3,4 --waves 12 --out session-progress/ui-run
"""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENGINE_ERROR = re.compile(r"SCRIPT ERROR|^ERROR:|Parse Error")


def run_one(
    scenario: str, seed: int, waves: int, out: Path, timeout: int, keep_save: bool = False
) -> dict:
    out.mkdir(parents=True, exist_ok=True)
    report = out / f"{scenario}-seed{seed}.json"
    log = out / f"{scenario}-seed{seed}.log"
    save = out / f"{scenario}-seed{seed}-save.json"
    for stale in (report, save):
        stale.unlink(missing_ok=True)
    env = dict(
        os.environ,
        CAT_TOWER_UI=f"scenario:{scenario}",
        CAT_TOWER_UI_REPORT=str(report),
        CAT_TOWER_SAVE=str(save),
        CAT_TOWER_SEED=str(seed),
        CAT_TOWER_UI_SEED=str(seed),
        CAT_TOWER_UI_WAVES=str(waves),
        # The MacBook Air's window by default; every second seed squeezes into 1280x720.
        CAT_TOWER_UI_SIZE="1280x720" if seed % 2 == 0 and scenario == "full" else "1470x956",
    )
    if scenario == "touch":
        env.update(CAT_TOWER_UI_SIZE="393x852", CAT_TOWER_MOBILE="1")
    cmd = ["godot", "--headless", "--no-header", "--path", str(ROOT), "--fixed-fps", "60"]
    try:
        with log.open("w") as handle:
            status = subprocess.run(
                cmd, env=env, stdout=handle, stderr=subprocess.STDOUT, timeout=timeout, check=False
            ).returncode
    except subprocess.TimeoutExpired:
        return {
            "seed": seed,
            "ok": False,
            "findings": [{"kind": "timeout", "detail": f"no result in {timeout}s"}],
        }
    if not keep_save:
        save.unlink(missing_ok=True)
    if not report.exists():
        tail = "\n".join(log.read_text(errors="replace").splitlines()[-15:])
        return {"seed": seed, "ok": False, "findings": [{"kind": "no_report", "detail": tail}]}
    data = json.loads(report.read_text())
    stray = [
        line for line in log.read_text(errors="replace").splitlines() if ENGINE_ERROR.search(line)
    ]
    findings = list(data["findings"])
    seen = {f["detail"] for f in findings}
    for line in stray:
        if line not in seen and "UI FINDING" not in line:
            findings.append({"kind": "engine_log", "detail": line})
    outcome = f"wave {data['wave']} {data['phase']}, comfort {data['comfort']}"
    return {
        "seed": seed,
        "ok": not findings and status == 0,
        "findings": findings,
        "outcome": outcome,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("scenario", choices=["smoke", "full", "touch"])
    parser.add_argument("--seeds", default="1")
    parser.add_argument("--waves", type=int, default=12)
    parser.add_argument("--out", default="")
    parser.add_argument("--timeout", type=int, default=600)
    parser.add_argument("--jobs", type=int, default=0)
    parser.add_argument(
        "--keep-save", action="store_true", help="keep each run's final save as a checkpoint"
    )
    args = parser.parse_args()
    seeds = [int(part) for part in args.seeds.split(",") if part]
    out = Path(args.out) if args.out else Path(tempfile.mkdtemp(prefix="ui-playtest-"))
    jobs = args.jobs or len(seeds)
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        results = list(
            pool.map(
                lambda s: run_one(args.scenario, s, args.waves, out, args.timeout, args.keep_save),
                seeds,
            )
        )
    failed = False
    for result in results:
        mark = "UI OK" if result["ok"] else "UI FAIL"
        failed |= not result["ok"]
        outcome = result.get("outcome", "no result")
        print(
            f"{mark} {args.scenario} seed {result['seed']}: {outcome}, {len(result['findings'])} findings"
        )
        for finding in result["findings"]:
            print(f"     [{finding['kind']}] {finding['detail']}")
    print(f"reports in {out}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
