#!/usr/bin/env python3
"""A blind player's controller for the graphical client: clicks in, screenshots out.

It starts the real scene (on a virtual display and a software GPU in the cloud, in a window on a
Mac), sends real input events at screen coordinates and answers every command with a picture.
The tester sees only pictures, never state, so it plays the way a person does.

  python3 tools/ui_session.py start SESSION [--checkpoint FILE] [--seed N] [--size 1280x720]
  python3 tools/ui_session.py do SESSION click X Y
  python3 tools/ui_session.py do SESSION rclick X Y | tap X Y | hold X Y [SECONDS]
  python3 tools/ui_session.py do SESSION drag X Y X2 Y2 [left|right] | swipe X Y X2 Y2 | wheel X Y up|down
  python3 tools/ui_session.py do SESSION key NAME | wait SECONDS | look | film COUNT INTERVAL
  python3 tools/ui_session.py stop SESSION

Every `do` prints one line of JSON with the path of the screenshot (a JPEG with a faint 100 px
coordinate grid, the size of the window). `film` keeps the raw PNG frames for motion review.
Engine errors the game logged go to SESSION/engine_errors.log, not to the tester.
"""

import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
LAVAPIPE = Path("/opt/lavapipe/lvp_icd.json")


def paths(session: Path) -> dict[str, Path]:
    return {
        "ctl": session / "ctl",
        "pid": session / "game.pid",
        "next": session / "ctl" / "next",
        "log": session / "game.log",
        "errors": session / "engine_errors.log",
        "commands": session / "commands.jsonl",
    }


def start(args: argparse.Namespace) -> int:
    session = Path(args.session).resolve()
    p = paths(session)
    if p["pid"].exists():
        try:
            os.kill(int(p["pid"].read_text()), 0)
        except (ProcessLookupError, ValueError):
            pass
        else:
            print(
                json.dumps(
                    {"ok": False, "error": "this session is already running; use do, not start"}
                )
            )
            return 1
    (p["ctl"] / "in").mkdir(parents=True, exist_ok=True)
    (p["ctl"] / "out").mkdir(parents=True, exist_ok=True)
    slot = session / "slot.json"
    slot.unlink(missing_ok=True)
    if args.checkpoint:
        shutil.copy(args.checkpoint, slot)
    env = dict(
        os.environ,
        CAT_TOWER_UI=f"remote:{p['ctl']}",
        CAT_TOWER_UI_SIZE=args.size,
        CAT_TOWER_SAVE=str(slot),
        CAT_TOWER_SEED=str(args.seed),
    )
    width, height = args.size.split("x")
    cmd = ["godot", "--path", str(ROOT), "--resolution", args.size, "--audio-driver", "Dummy"]
    if shutil.which("xvfb-run"):
        if LAVAPIPE.exists():
            env["VK_ICD_FILENAMES"] = str(LAVAPIPE)
            env.pop("VK_DRIVER_FILES", None)
        cmd = ["xvfb-run", "-a", "-s", f"-screen 0 {width}x{height}x24"] + cmd
        cmd += ["--rendering-driver", "vulkan"]
    log = p["log"].open("w")
    proc = subprocess.Popen(
        cmd, env=env, stdout=log, stderr=subprocess.STDOUT, start_new_session=True
    )
    p["pid"].write_text(str(proc.pid))
    p["next"].write_text("1")
    reply = send(session, {"op": "look"}, timeout=120)
    print(json.dumps(reply))
    return 0 if reply.get("ok") else 1


def send(session: Path, command: dict, timeout: float = 90.0) -> dict:
    p = paths(session)
    number = int(p["next"].read_text())
    p["next"].write_text(str(number + 1))
    command = dict(command, shot=str(p["ctl"] / f"shot_{number}.png"))
    tmp = p["ctl"] / "in" / f"{number}.tmp"
    tmp.write_text(json.dumps(command))
    tmp.rename(p["ctl"] / "in" / f"{number}.json")
    out = p["ctl"] / "out" / f"{number}.json"
    deadline = time.time() + timeout
    while not out.exists():
        if time.time() > deadline:
            return {"ok": False, "error": "the game did not answer in time"}
        time.sleep(0.05)
    time.sleep(0.05)
    reply = json.loads(out.read_text())
    errors = reply.pop("engine_errors", [])
    if errors:
        with p["errors"].open("a") as handle:
            for line in errors:
                handle.write(f"cmd {number} {command['op']}: {line}\n")
    with p["commands"].open("a") as handle:
        handle.write(
            json.dumps({"n": number, **{k: v for k, v in command.items() if k != "shot"}}) + "\n"
        )
    shot = reply.get("screenshot")
    if shot and Path(shot).exists():
        reply["screenshot"] = grid_jpeg(Path(shot), session / f"screen_{number:04d}.jpg")
    return reply


def grid_jpeg(png: Path, jpg: Path) -> str:
    image = Image.open(png).convert("RGB")
    draw = ImageDraw.Draw(image, "RGBA")
    for x in range(0, image.width, 100):
        draw.line([(x, 0), (x, image.height)], fill=(255, 255, 255, 40), width=1)
        draw.text((x + 2, 2), str(x), fill=(255, 255, 255, 200))
    for y in range(0, image.height, 100):
        draw.line([(0, y), (image.width, y)], fill=(255, 255, 255, 40), width=1)
        draw.text((2, y + 2), str(y), fill=(255, 255, 255, 200))
    image.save(jpg, quality=82)
    png.unlink(missing_ok=True)
    return str(jpg)


def do(args: argparse.Namespace) -> int:
    session = Path(args.session).resolve()
    a = args.rest
    name = args.action

    def number(i: int, default: float = 0.0) -> float:
        return float(a[i]) if len(a) > i else default

    commands = {
        "click": lambda: {"op": "click", "x": number(0), "y": number(1)},
        "rclick": lambda: {"op": "right_click", "x": number(0), "y": number(1)},
        "tap": lambda: {"op": "tap", "x": number(0), "y": number(1)},
        "hold": lambda: {"op": "hold", "x": number(0), "y": number(1), "seconds": number(2, 0.6)},
        "swipe": lambda: {
            "op": "swipe",
            "x": number(0),
            "y": number(1),
            "x2": number(2),
            "y2": number(3),
        },
        "drag": lambda: {
            "op": "drag",
            "x": number(0),
            "y": number(1),
            "x2": number(2),
            "y2": number(3),
            "button": a[4] if len(a) > 4 else "right",
        },
        "wheel": lambda: {
            "op": "wheel",
            "x": number(0),
            "y": number(1),
            "direction": a[2] if len(a) > 2 else "up",
        },
        "key": lambda: {"op": "key", "key": a[0]},
        "wait": lambda: {"op": "wait", "seconds": number(0, 1.0)},
        "look": lambda: {"op": "look"},
        "film": lambda: {"op": "film", "count": int(number(0, 8)), "interval": number(1, 0.25)},
    }
    if name not in commands:
        print(
            json.dumps(
                {"ok": False, "error": f"unknown action {name}", "actions": sorted(commands)}
            )
        )
        return 2
    reply = send(session, commands[name](), timeout=180)
    print(json.dumps(reply))
    return 0 if reply.get("ok") else 1


def stop(args: argparse.Namespace) -> int:
    session = Path(args.session).resolve()
    p = paths(session)
    if p["pid"].exists():
        send(session, {"op": "quit"}, timeout=15)
    if p["pid"].exists():
        try:
            os.killpg(int(p["pid"].read_text()), signal.SIGTERM)
        except (ProcessLookupError, PermissionError):
            pass
    print(
        json.dumps(
            {
                "ok": True,
                "errors": p["errors"].read_text().count("\n") if p["errors"].exists() else 0,
            }
        )
    )
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="mode", required=True)
    s = sub.add_parser("start")
    s.add_argument("session")
    s.add_argument("--checkpoint", default="")
    s.add_argument("--seed", type=int, default=1)
    s.add_argument("--size", default="1280x720")
    d = sub.add_parser("do")
    d.add_argument("session")
    d.add_argument("action")
    d.add_argument("rest", nargs="*")
    t = sub.add_parser("stop")
    t.add_argument("session")
    args = parser.parse_args()
    return {"start": start, "do": do, "stop": stop}[args.mode](args)


if __name__ == "__main__":
    sys.exit(main())
