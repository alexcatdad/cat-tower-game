"""Malformed input to the JSONL front end (tools/play.gd): non-JSON, truncated and huge lines,
deeply nested JSON, NaN and Infinity, unicode, invalid UTF-8, hostile argument types and request
ids. Every non-empty line must get exactly one JSON reply, the session must still answer a
normal command afterwards, nothing may reach stderr as an engine error, and the whole run must
finish quickly."""

import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import time

ROOT = Path(__file__).resolve().parents[1]
CLI = ["godot", "--headless", "--no-header", "--script", "res://tools/play.gd", "--"]
TIMEOUT = 60
LINE_LIMIT = 65_536


def lines(directory):
    """(label, bytes) pairs, without the newline."""
    cases = [
        (f"replay path {label}", json.dumps({"op": "export_replay", "path": path}).encode())
        for label, path in [
            ("list", ["a"]),
            ("number", 5),
            ("null", None),
            ("empty", ""),
            ("good name", "good/replay.json"),
            ("root", "/"),
            ("dotdot", ".."),
            ("res", "res://"),
            ("user", "user://"),
            ("a directory", directory),
            ("the checkpoint", str(Path(directory) / "slot.json")),
            ("nul", directory + "/a\u0000b"),
            ("very long", "x" * 5000),
        ]
    ] + [
        ("whitespace", b"   \t "),
        ("plain text", b"hello"),
        ("open brace", b"{"),
        ("truncated object", b'{"op":"inspect"'),
        ("truncated string", b'{"op":"insp'),
        ("array", b"[]"),
        ("null", b"null"),
        ("number", b"123"),
        ("string", b'"inspect"'),
        ("trailing garbage", b'{"op":"inspect"} extra'),
        ("two objects", b'{"op":"inspect"}{"op":"inspect"}'),
        ("single quotes", b"{'op':'inspect'}"),
        ("trailing comma", b'{"op":"inspect",}'),
        ("comment", b'{"op":"inspect"} // x'),
        ("NaN count", b'{"op":"step_ticks","count":NaN}'),
        ("Infinity count", b'{"op":"step_ticks","count":Infinity}'),
        ("-Infinity cell", b'{"op":"place","kind":"cannon","cell":-Infinity}'),
        ("huge exponent", b'{"op":"step_ticks","count":1e999}'),
        ("huge integer", b'{"op":"place","kind":"cannon","cell":99999999999999999999999999}'),
        ("negative zero", b'{"op":"buy","index":-0}'),
        ("float index", b'{"op":"buy","index":0.5}'),
        ("null op", b'{"op":null}'),
        ("number op", b'{"op":7}'),
        ("array op", b'{"op":["inspect"]}'),
        ("object op", b'{"op":{"inspect":1}}'),
        ("empty op", b'{"op":""}'),
        ("unknown op", b'{"op":"teleport"}'),
        ("op case", b'{"op":"INSPECT"}'),
        ("op spaces", b'{"op":" inspect "}'),
        ("empty object", b"{}"),
        ("null kind", b'{"op":"place","kind":null,"cell":0}'),
        ("array kind", b'{"op":"place","kind":["cannon"],"cell":0}'),
        ("object cell", b'{"op":"place","kind":"cannon","cell":{"a":1}}'),
        ("string cell", b'{"op":"place","kind":"cannon","cell":"3"}'),
        ("bool count", b'{"op":"step_ticks","count":true}'),
        ("ids not a list", b'{"op":"demolish","ids":"all"}'),
        ("ids nested", b'{"op":"demolish","ids":[[1],[2]]}'),
        ("help topic object", b'{"op":"help","topic":{"a":1}}'),
        ("help topic array", b'{"op":"help","topic":[1,2]}'),
        ("detail object", b'{"op":"actions","detail":{"a":1}}'),
        ("request_id object", b'{"op":"inspect","request_id":{"a":[1,2,{"b":null}]}}'),
        ("request_id huge", b'{"op":"actions","request_id":"' + b"x" * 30_000 + b'"}'),
        ("request_id NaN", b'{"op":"actions","request_id":NaN}'),
        ("unicode op", '{"op":"☃\U0001f431"}'.encode()),
        ("unicode key", '{"op":"inspect","‮":1}'.encode()),
        ("escaped nul", b'{"op":"inspect\\u0000"}'),
        ("bad escape", b'{"op":"insp\\xect"}'),
        ("lone surrogate", b'{"op":"\\ud800"}'),
        ("BOM", b"\xef\xbb\xbf" + b'{"op":"inspect"}'),
        ("invalid utf-8", b"\xff\xfe\xfd{}"),
        ("invalid utf-8 in string", b'{"op":"\xc3\x28"}'),
        ("carriage return", b'{"op":"inspect"}\r'),
        ("tab inside", b'{"op":\t"inspect"}'),
        ("control bytes", bytes(range(1, 9)) + bytes(range(11, 31))),
        ("only brackets", b"]]]]"),
        ("deep arrays", b"[" * 100_000),
        ("deep closed arrays", b"[" * 50_000 + b"]" * 50_000),
        ("deep objects", b'{"a":' * 20_000 + b"1" + b"}" * 20_000),
        ("deep inside a command", b'{"op":"place","kind":' + b"[" * 3000 + b"]" * 3000 + b"}"),
        ("wide object", b"{" + b",".join(b'"k%d":%d' % (i, i) for i in range(4000)) + b"}"),
        (
            "wide array",
            b'{"op":"demolish","ids":[' + b",".join(b"%d" % i for i in range(9000)) + b"]}",
        ),
        ("long string", b'{"op":"x' + b"a" * 60_000 + b'"}'),
        ("exactly the limit", b'{"op":"x' + b"a" * (LINE_LIMIT - 10) + b'"}'),
        ("over the limit", b"x" * (LINE_LIMIT + 1)),
        ("far over the limit", b'{"op":"inspect","pad":"' + b"a" * 2_000_000 + b'"}'),
        ("typed argument", b'{"op":"reroll","flor":1}'),
        ("typed argument on a query", b'{"op":"inspect","flor":1,"detail":"full"}'),
        ("overflow float", b'{"op":"reroll","floor":1e400}'),
        ("negative overflow float", b'{"op":"reroll","floor":-1e400}'),
        ("overflow in a list", b'{"op":"demolish","ids":[1,1e400]}'),
        ("huge exponent argument", b'{"op":"buy","index":1e300}'),
        ("huge whole argument", b'{"op":"buy","index":9007199254740993}'),
    ]
    return cases


def main():
    with TemporaryDirectory() as directory:
        env = {
            **os.environ,
            "CAT_TOWER_CHECKPOINT": str(Path(directory) / "slot.json"),
            "CAT_TOWER_REPLAYS": str(Path(directory) / "replays"),
        }
        cases = lines(directory)
        probe = b'{"op":"inspect","request_id":"after"}'
        payload = b"\n".join(line for _, line in cases) + b"\n" + probe + b'\n{"op":"quit"}\n'
        started = time.monotonic()
        try:
            done = subprocess.run(
                CLI + ["play", "1"],
                cwd=ROOT,
                env=env,
                input=payload,
                capture_output=True,
                timeout=TIMEOUT,
            )
        except subprocess.TimeoutExpired:
            print(f"protocol fuzz: play.gd hung for {TIMEOUT}s on malformed input", file=sys.stderr)
            return 1
        elapsed = time.monotonic() - started
        wrote = (Path(directory) / "replays" / "good" / "replay.json").exists()
    problems = []
    stderr = done.stderr.decode("utf-8", "replace")
    for marker in ("SCRIPT ERROR", "ERROR:", "Parse Error"):
        if marker in stderr:
            problems.append(f"stderr has {marker!r}: " + stderr[stderr.index(marker) :][:300])
    if done.returncode != 0:
        problems.append(f"exit code {done.returncode}")
    replies = []
    for raw in done.stdout.decode("utf-8", "replace").splitlines():
        try:
            replies.append(json.loads(raw))
        except ValueError:
            problems.append("a reply is not JSON: " + raw[:120])
    # A reply per input line, whitespace-only lines included; the last two are the probe and quit.
    expected = len(cases) + 2
    if len(replies) != expected:
        problems.append(f"{len(replies)} replies for {expected} lines")
    else:
        for (label, _), reply in zip(cases, replies):
            if not isinstance(reply.get("ok"), bool):
                problems.append(f"{label}: reply without ok")
            if reply.get("ok") is False and not isinstance(reply.get("error", {}).get("code"), str):
                problems.append(f"{label}: refusal without a code")
        after = replies[-2]
        if after.get("request_id") != "after" or not after.get("ok"):
            problems.append("the session did not answer a normal command afterwards")
        by_label = {label: reply for (label, _), reply in zip(cases, replies)}
        for label in by_label:
            if label.startswith("replay path ") and label not in (
                "replay path list",
                "replay path number",
                "replay path null",
                "replay path empty",
                "replay path good name",
                "replay path very long",
            ):
                code = by_label[label].get("error", {}).get("code")
                if code != "replay_path_unsafe":
                    problems.append(f"{label}: {code}")
        if not by_label["replay path good name"].get("ok"):
            problems.append("a plain relative replay name was refused")
        elif not wrote:
            problems.append("the replay was not written under the replay folder")
        for label in ("over the limit", "far over the limit"):
            code = by_label[label].get("error", {}).get("code")
            if code != "request_too_large":
                problems.append(f"{label}: {code}")
        for label in ("open brace", "plain text", "array", "null", "number", "string"):
            code = by_label[label].get("error", {}).get("code")
            if code != "invalid_json_request":
                problems.append(f"{label}: {code}")
        for label in ("typed argument", "typed argument on a query"):
            warning = by_label[label].get("warning", {})
            if warning.get("code") != "unknown_arguments" or warning.get("ignored_arguments") != [
                "flor"
            ]:
                problems.append(f"{label}: warning {warning}")
        if by_label["typed argument on a query"].get("ok") is not True:
            problems.append("a typed argument refused a query")
        for label in (
            "overflow float",
            "negative overflow float",
            "overflow in a list",
            "huge exponent argument",
            "huge whole argument",
        ):
            code = by_label[label].get("error", {}).get("code")
            if code != "invalid_argument":
                problems.append(f"{label}: {code}")
    if problems:
        print("protocol fuzz failed:\n  " + "\n  ".join(problems), file=sys.stderr)
        return 1
    print(f"protocol fuzz: {len(cases)} malformed lines answered in {elapsed:.1f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
