import json
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from queue import Queue
import subprocess
from tempfile import TemporaryDirectory
from threading import Thread
import time


ROOT = Path(__file__).resolve().parents[1]
CLI = ["godot", "--headless", "--no-header", "--script", "res://tools/play.gd", "--"]
# A hang guard, not a speed requirement. Every godot process starts and simulates on whatever CPU
# is left, and `just verify` runs a dozen checks (and this file four scenarios) side by side, so
# one 2,000 tick step that takes about a second alone takes ten or more when the machine is
# saturated. The slowest wait is a few seconds when the machine is quiet; a process that has
# really stopped answering still fails here, well inside run_checks.py's 240 s limit.
TIMEOUT = 90


def scrub(reply):
    """Drops the inspect reply's recent_events: a copy of the session's own history, so a
    reopened session legitimately differs there. Its shape is checked once, here."""
    result = reply.get("result")
    if isinstance(result, dict) and "recent_events" in result:
        events = result.pop("recent_events")
        assert isinstance(events, list) and len(events) <= 12, events
        assert isinstance(result.pop("recent_events_note"), str)
    return reply


def run(env, args, commands=()):
    result = subprocess.run(
        CLI + args,
        cwd=ROOT,
        env=env,
        input="".join(json.dumps(command) + "\n" for command in commands),
        text=True,
        capture_output=True,
        check=True,
        timeout=TIMEOUT,
    )
    replies = [scrub(json.loads(line)) for line in result.stdout.splitlines()]
    assert replies and all(reply["ok"] for reply in replies), replies
    return replies


def v1_cells(seed=42):
    """The pad and lane cells of the first floor a V1 run on this seed draws, which the layout
    library decides: tests place weapons on pads and traps on lanes without hard-coding cells."""
    with TemporaryDirectory() as directory:
        env = {
            **os.environ,
            "CAT_TOWER_MODE": "v1",
            "CAT_TOWER_LOCALE": "en",
            "CAT_TOWER_CHECKPOINT": str(Path(directory) / "cells-slot.json"),
        }
        commands = [{"op": "inspect"}, {"op": "quit"}]
        result = subprocess.run(
            CLI + ["play", str(seed)],
            env=env,
            input="".join(json.dumps(command) + "\n" for command in commands),
            text=True,
            capture_output=True,
            timeout=TIMEOUT,
        )
    assert result.stdout.strip(), result.stderr[-500:]
    floor = json.loads(result.stdout.splitlines()[0])["result"]["floors"][0]
    return floor["pads"], floor["lanes"]


class LiveSession:
    def __init__(self, process):
        self.process = process
        self.replies = Queue()
        self.request_id = 0
        self.reader = Thread(target=self.read_replies, daemon=True)
        self.reader.start()

    def read_replies(self):
        for line in self.process.stdout:
            self.replies.put(line)
        self.replies.put(None)

    def command(self, op, valid=True, **args):
        self.request_id += 1
        request = {"op": op, "request_id": self.request_id, **args}
        self.process.stdin.write(json.dumps(request) + "\n")
        self.process.stdin.flush()
        while True:
            line = self.replies.get(timeout=TIMEOUT)
            assert line is not None, f"Live session exited before replying to {request}"
            reply = scrub(json.loads(line))
            if reply.get("notification") == "combat":
                assert reply["request_id"] is None and reply["ok"], reply
                continue
            assert reply["request_id"] == self.request_id and reply["ok"] == valid, reply
            return reply

    def wait_for_tick(self, previous_tick):
        deadline = time.monotonic() + TIMEOUT
        while time.monotonic() < deadline:
            reply = self.command("inspect")
            if reply["tick"] > previous_tick:
                return reply
            time.sleep(0.005)
        raise AssertionError(f"Live combat did not advance beyond tick {previous_tick}")


def verify_live(directory):
    checkpoint = directory / "checkpoint.json"
    replay_path = directory / "replay.json"
    env = {
        **os.environ,
        "CAT_TOWER_CHECKPOINT": str(checkpoint),
        "CAT_TOWER_REPLAYS": str(directory),
        "CAT_TOWER_LOCALE": "en",
        "CAT_TOWER_MEASURE": "1",
    }
    # Clear the first wave with production running so wave two starts with power.
    prepared = run(
        env,
        ["play", "42"],
        [
            {"op": "place", "kind": "cannon", "cell": 57},
            {"op": "place", "kind": "cannon", "cell": 45},
            {"op": "buy", "index": 0},
            {"op": "place", "kind": "cannon", "cell": 56},
            {"op": "place", "kind": "academy", "cell": -3},
            {"op": "place", "kind": "toy", "cell": -4},
            {"op": "place", "kind": "mine", "cell": 53},
            {"op": "start_wave"},
            {"op": "step_ticks", "count": 2000},
            {"op": "inspect"},
        ],
    )[-1]
    assert prepared["phase"] == "CONCLAVE" and prepared["result"]["consumables"]["power"] > 0

    with subprocess.Popen(
        CLI + ["live", "42"],
        cwd=ROOT,
        env=env,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    ) as process:
        try:
            session = LiveSession(process)
            session.command("set_speed", speed=4)
            started = session.command("start_wave")
            assert started["phase"] == "COMBAT" and started["tick"] == prepared["tick"], started
            prepared_checkpoint = checkpoint.read_bytes()
            running = session.wait_for_tick(started["tick"])
            actions = session.command("actions")["result"]
            assert {"op": "use", "kind": "power"} in actions, actions
            assert all(action["op"] != "step_ticks" for action in actions), actions
            rejected = session.command("step_ticks", valid=False, count=1)
            assert rejected["error"]["code"] == "manual_ticks_unavailable", rejected
            used = session.command("use", kind="power")
            assert used["phase"] == "COMBAT" and used["tick"] >= running["tick"], used
            paused = session.command("pause")
            assert paused["phase"] == "PAUSED", paused
            time.sleep(0.2)
            idle = session.command("inspect")
            assert idle["tick"] == paused["tick"] and idle["result"]["consumables"]["power"] == 0, (
                idle
            )
            session.command("resume")
            session.wait_for_tick(paused["tick"])
            final = session.command("pause")
            session.command("export_replay", path=replay_path.name)
            session.command("quit")
            # Keep stdin open until the process exits to catch a blocked reader.
            assert process.wait(timeout=TIMEOUT) == 0
        finally:
            if process.poll() is None:
                process.kill()

    assert checkpoint.read_bytes() == prepared_checkpoint
    replay = run(env, ["replay", str(replay_path)])[0]["replay"]
    # Pause is a session state, so the exported journal has no pause rows and replays to combat.
    assert replay["outcome"] == "COMBAT" and replay["ticks"] == final["tick"], replay
    restored = run(env, ["play", "42"], [{"op": "inspect"}])[0]
    assert restored["tick"] == started["tick"] and restored["phase"] == "COMBAT", restored
    assert restored["result"]["consumables"] == prepared["result"]["consumables"]

    # EOF also stops live while combat is active, after handling a partial final line.
    result = subprocess.run(
        CLI + ["live", "42"],
        cwd=ROOT,
        env=env,
        input='{"op":"inspect","request_id":7}',
        text=True,
        capture_output=True,
        check=True,
        timeout=TIMEOUT,
    )
    reply = json.loads(result.stdout)
    assert reply["request_id"] == 7 and reply["ok"] and reply["phase"] == "COMBAT", reply


def verify_checkpoint_resume(directory):
    checkpoint = directory / "resume-slot.json"
    env = {
        **os.environ,
        "CAT_TOWER_CHECKPOINT": str(checkpoint),
        "CAT_TOWER_MODE": "v1",
        "CAT_TOWER_LOCALE": "en",
    }

    def inspect():
        # A supplied seed is only for a fresh slot.
        return run(env, ["play", "99"], [{"op": "inspect"}, {"op": "quit"}])[0]["result"]

    def restored_then(*commands):
        # Inspect what a fresh process restores, then continue in that process.
        # A supplied seed is only for a fresh slot.
        replies = run(env, ["play", "99"], [{"op": "inspect"}, *commands])
        return replies[0]["result"], replies[1:]

    pads, _lanes = v1_cells()
    first = {"op": "place", "kind": "cannon", "cell": pads[0]}
    second = {"op": "place", "kind": "cannon", "cell": pads[1]}
    replies = run(
        env, ["play", "42"], [{"op": "inspect"}, first, {"op": "inspect"}, {"op": "quit"}]
    )
    initial = replies[0]["result"]
    saved = replies[2]["result"]
    assert saved != initial

    restored, replies = restored_then(second, {"op": "inspect"})
    assert restored == saved, "Quit must keep accepted Conclave edits"
    saved = replies[1]["result"]
    restored, _ = restored_then({"op": "save"}, {"op": "load"})
    assert restored == saved, "EOF must retain accepted Conclave edits without an explicit save"

    with subprocess.Popen(
        CLI + ["play", "42"],
        cwd=ROOT,
        env=env,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    ) as process:
        try:
            session = LiveSession(process)
            restored = session.command("inspect")["result"]
            assert restored == saved, "Explicit save and load must remain available in Conclave"
            session.command("upgrade", id=2)
            latest = session.command("inspect")["result"]
            assert latest != saved
        finally:
            process.kill()
            process.wait(timeout=TIMEOUT)

    with subprocess.Popen(
        CLI + ["play", "42"],
        cwd=ROOT,
        env=env,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    ) as process:
        try:
            session = LiveSession(process)
            restored = session.command("inspect")["result"]
            assert restored == latest, "Abrupt exit must retain the last acknowledged Conclave edit"
            session.command("place", kind="lure", cell=39)
            session.command("start_wave")
            prepared = session.command("inspect")["result"]
            committed = checkpoint.read_bytes()
            assert prepared["phase"] == "COMBAT" and prepared["combat"]["elapsed"] == 0
            assert (
                len(prepared["floors"][0]["elements"]) == len(latest["floors"][0]["elements"]) + 1
            )
            progressed = session.command("step_ticks", count=1100)
            assert progressed["tick"] == prepared["tick"] + 1100
            assert session.command("inspect")["result"]["pending"]
            assert session.command("save", valid=False)["error"]["code"] == "wrong_phase"
            session.command("pause")
            assert session.command("save", valid=False)["error"]["code"] == "wrong_phase"
        finally:
            process.kill()
            process.wait(timeout=TIMEOUT)

    assert checkpoint.read_bytes() == committed
    restored, replies = restored_then(
        {"op": "step_ticks", "count": 10_000},
        {"op": "inspect"},
        {"op": "quit"},
    )
    assert restored == prepared, "Abrupt exit must restore prepared combat at elapsed zero"
    settled = replies[1]["result"]
    assert settled["phase"] == "CONCLAVE" and settled["wave"] == 2
    assert len(settled["history"]) == 1
    assert inspect() == settled, "Settlement must be restored without repeating rewards"


def verify_settlement_boundary(directory):
    checkpoint = directory / "boundary-slot.json"
    baseline_path = directory / "boundary-baseline.json"
    env = {
        **os.environ,
        "CAT_TOWER_CHECKPOINT": str(checkpoint),
        "CAT_TOWER_MODE": "v1",
        "CAT_TOWER_LOCALE": "en",
    }

    def inspect():
        return run(env, ["play", "42"], [{"op": "inspect"}])[0]["result"]

    prepared = run(
        env,
        ["play", "42"],
        [
            {"op": "place", "kind": "cannon", "cell": v1_cells()[0][0]},
            {"op": "place", "kind": "cannon", "cell": v1_cells()[0][1]},
            {"op": "place", "kind": "toy", "cell": -3},
            {"op": "place", "kind": "ranger", "cell": -4},
            {"op": "start_wave"},
            {"op": "inspect"},
        ],
    )[-1]["result"]
    committed = checkpoint.read_bytes()
    baseline_path.write_bytes(committed)
    uninterrupted = run(
        {**env, "CAT_TOWER_CHECKPOINT": str(baseline_path)},
        ["play", "42"],
        [{"op": "step_ticks", "count": 10_000}, {"op": "inspect"}],
    )[-1]["result"]
    assert uninterrupted["phase"] == "CONCLAVE" and uninterrupted["wave"] == 2
    assert uninterrupted["fish"] > prepared["fish"]
    assert uninterrupted["inventory"].get("mine", 0) > prepared["inventory"].get("mine", 0)
    assert uninterrupted["shop_wave"] != prepared["shop_wave"]
    assert len(uninterrupted["history"]) == len(prepared["history"]) + 1
    duration = uninterrupted["tick"] - prepared["tick"]

    for final_tick in (False, True):
        with subprocess.Popen(
            CLI + ["play", "42"],
            cwd=ROOT,
            env=env,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
        ) as process:
            try:
                session = LiveSession(process)
                if final_tick:
                    # The previous abrupt exit, one tick short of settlement, kept the prepared wave.
                    restored = session.command("inspect")["result"]
                    assert restored == prepared
                before = session.command("step_ticks", count=duration - 1)
                assert before["phase"] == "COMBAT" and before["tick"] == uninterrupted["tick"] - 1
                assert not any(event["code"] == "wave_earned" for event in before["events"])
                if final_tick:
                    settled = session.command("step_ticks", count=1)
                    assert (
                        settled["phase"] == "CONCLAVE" and settled["tick"] == uninterrupted["tick"]
                    )
                    assert sum(event["code"] == "wave_earned" for event in settled["events"]) == 1
            finally:
                process.kill()
                process.wait(timeout=TIMEOUT)

        if not final_tick:
            assert checkpoint.read_bytes() == committed
        else:
            assert inspect() == uninterrupted, (
                "Settlement must preserve shop, fish, inventory, and history"
            )
            assert (
                json.loads(checkpoint.read_bytes())["hash"]
                == json.loads(baseline_path.read_bytes())["hash"]
            )


def verify_log_levels(directory):
    def observe(level):
        log_path = directory / f"observer-{level}.log"
        env = {
            **os.environ,
            "CAT_TOWER_CHECKPOINT": str(directory / f"log-{level}.json"),
            "CAT_TOWER_LOCALE": "en",
            "CAT_TOWER_LOG": level,
        }
        with (
            open(log_path, "w") as log,
            subprocess.Popen(
                CLI + ["live", "42"],
                cwd=ROOT,
                env=env,
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=log,
                text=True,
            ) as process,
        ):
            try:
                session = LiveSession(process)
                session.command("place", kind="cannon", cell=57)
                session.command("set_speed", speed=4)
                started = session.command("start_wave")
                tick = started["tick"]
                while tick < 130:
                    tick = session.wait_for_tick(tick)["tick"]
                session.command("quit")
                assert process.wait(timeout=TIMEOUT) == 0
            finally:
                if process.poll() is None:
                    process.kill()
        lines = log_path.read_text().splitlines()
        return {
            "summary": sum("Summary: run 42, wave 1" in line for line in lines),
            "enemy": sum("] Enemy " in line for line in lines),
            "weapon": sum("] Weapon " in line and "(cannon) at cell 57" in line for line in lines),
        }

    # Each level has its own checkpoint and log, so the real-time sessions overlap.
    levels = ("events", "summary", "verbose")
    with ThreadPoolExecutor(max_workers=len(levels)) as pool:
        counts = dict(zip(levels, pool.map(observe, levels)))
    assert counts["events"] == {"summary": 0, "enemy": 0, "weapon": 0}, counts
    assert counts["summary"]["summary"] >= 1 and counts["summary"]["enemy"] == 0, counts
    assert (
        counts["verbose"]["summary"] >= 1
        and counts["verbose"]["enemy"] >= 1
        and counts["verbose"]["weapon"] >= 1
    ), counts
    rejected = subprocess.run(
        CLI + ["observe", "42"],
        cwd=ROOT,
        env={**os.environ, "CAT_TOWER_LOG": "chatty"},
        text=True,
        capture_output=True,
        timeout=TIMEOUT,
    )
    assert rejected.returncode != 0 and "invalid_log_level" in rejected.stderr, rejected


def verify_odd_requests(directory):
    """Requests with arguments of the wrong type (a `detail` that is an object, a float that
    overflows) get an ordinary reply and raise no script error."""
    env = {
        **os.environ,
        "CAT_TOWER_CHECKPOINT": str(directory / "odd-slot.json"),
        "CAT_TOWER_MODE": "v1",
        "CAT_TOWER_LOCALE": "en",
    }
    lines = [
        '{"op":"actions","detail":{"a":1}}',
        '{"op":"actions","detail":[1]}',
        '{"op":"inspect","detail":7}',
        '{"op":"help","detail":{}}',
        '{"op":"place","kind":"wall","cell":1e400}',
        '{"op":"inspect"}',
    ]
    result = subprocess.run(
        CLI + ["play", "7"],
        cwd=ROOT,
        env=env,
        input="\n".join(lines) + "\n",
        text=True,
        capture_output=True,
        timeout=TIMEOUT * 4,
    )
    assert "SCRIPT ERROR" not in result.stderr, result.stderr
    replies = [json.loads(line) for line in result.stdout.splitlines()]
    assert len(replies) == len(lines), replies
    assert all(reply["ok"] for reply in replies[:4] + replies[5:]), replies


if __name__ == "__main__":
    # The scenarios use separate checkpoint slots and log files, so they run concurrently.
    with TemporaryDirectory() as temporary, ThreadPoolExecutor(max_workers=4) as pool:
        scenarios = (
            verify_live,
            verify_checkpoint_resume,
            verify_settlement_boundary,
            verify_log_levels,
            verify_odd_requests,
        )
        for future in [pool.submit(scenario, Path(temporary)) for scenario in scenarios]:
            future.result()
    print(
        "Live combat, pause, replay, checkpoint boundaries, process shutdown and observer log levels passed."
    )
