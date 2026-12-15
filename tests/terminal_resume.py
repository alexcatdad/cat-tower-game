"""Verify terminal states and interrupted or damaged checkpoints across CLI processes."""

import json
import os
from pathlib import Path
import signal
import subprocess
import sys
from tempfile import TemporaryDirectory

from live import CLI, ROOT, TIMEOUT, LiveSession, run, scrub


WINNING_RECORD_SCRIPT = """\
extends SceneTree

const Run = preload("res://sim/run.gd")
const Strategy = preload("res://tools/strategy.gd")
const Records = preload("res://tools/records.gd")

func _initialize() -> void:
	var game := Run.new(42, Run.V1_RULES)
	for _index in range(2000):
		var error := game.apply(Strategy.next(game.inspect()))
		if not error.is_empty() or game.s.phase == "FAILURE":
			quit(1)
			return
		if game.s.phase == "VICTORY":
			var path := OS.get_cmdline_user_args()[0]
			quit(0 if Records.write(path, game.record()).is_empty() else 1)
			return
	quit(1)
"""


def verify_terminal_resume(directory):
    slot = directory / "checkpoint.json"
    env = {
        **os.environ,
        "CAT_TOWER_MODE": "v1",
        "CAT_TOWER_LOCALE": "en",
        "CAT_TOWER_CHECKPOINT": str(slot),
    }
    for _ in range(10):
        state = run(
            env,
            ["play", "42"],
            [
                {"op": "start_wave"},
                {"op": "step_ticks", "count": 10000},
                {"op": "inspect"},
            ],
        )[-1]["result"]
        if state["phase"] == "FAILURE":
            break
    assert state["phase"] == "FAILURE" and state["comfort"] == 0, state
    original = slot.read_bytes()
    # A leftover partial temp file from a different process must have no effect.
    Path(str(slot) + ".42.tmp").write_bytes(b'{"unfinished":')
    reopened = run(env, ["play", "99"], [{"op": "inspect"}, {"op": "actions"}])
    assert reopened[0]["result"] == state
    assert not any(a["op"] in ("human_prestige", "start_wave") for a in reopened[1]["result"])
    assert slot.read_bytes() == original
    bad_hash = {**json.loads(original), "hash": "0" * 64}
    for damaged in (original[: len(original) // 2], json.dumps(bad_hash).encode()):
        slot.write_bytes(damaged)
        result = subprocess.run(
            CLI + ["play", "99"],
            cwd=ROOT,
            env=env,
            input="",
            capture_output=True,
            text=True,
            timeout=TIMEOUT,
        )
        assert result.returncode != 0 and "invalid_checkpoint" in result.stderr, result
        assert slot.read_bytes() == damaged, "Startup overwrote a damaged checkpoint"


def verify_content_mismatch(directory):
    """A save from other definitions loads under the current numbers and says so."""
    slot = directory / "tuned.json"
    env = {**os.environ, "CAT_TOWER_LOCALE": "en", "CAT_TOWER_CHECKPOINT": str(slot)}
    run(env, ["play", "42"], [{"op": "start_wave"}, {"op": "step_ticks", "count": 30}])
    record = json.loads(slot.read_text())
    expected = run(env, ["play", "42"], [{"op": "inspect"}])[0]["result"]
    tuned = {**record, "content_hash": "f" * 64}
    slot.write_text(json.dumps(tuned))
    result = subprocess.run(
        CLI + ["play", "99"],
        cwd=ROOT,
        env=env,
        text=True,
        capture_output=True,
        input='{"op":"inspect"}\n{"op":"inspect"}\n{"op":"load"}\n',
        timeout=TIMEOUT,
    )
    assert result.returncode == 0 and "can no longer be verified" in result.stderr, result
    first, second, loaded = (scrub(json.loads(line)) for line in result.stdout.splitlines())
    assert first["ok"] and first["warning"]["code"] == "checkpoint_content_mismatch", first
    assert first["warning"]["replay_verified"] is False
    assert first["result"] == {**expected, "replay_verified": False}
    assert "warning" not in second and second["result"]["replay_verified"] is False
    assert loaded["ok"] and loaded["warning"]["code"] == "checkpoint_content_mismatch", loaded
    replayed = subprocess.run(
        CLI + ["replay", str(slot)],
        cwd=ROOT,
        text=True,
        capture_output=True,
        timeout=TIMEOUT,
        check=True,
    )
    summary = json.loads(replayed.stdout)
    assert summary["warning"]["code"] == "checkpoint_content_mismatch"
    assert summary["replay"]["replay_verified"] is False
    # The same content with a wrong digest is still a corrupt checkpoint.
    slot.write_text(json.dumps({**record, "hash": "0" * 64}))
    result = subprocess.run(
        CLI + ["play", "99"],
        cwd=ROOT,
        env=env,
        input="",
        capture_output=True,
        text=True,
        timeout=TIMEOUT,
    )
    assert result.returncode != 0 and "invalid_checkpoint" in result.stderr, result


def verify_prestige_after_kill(directory):
    script = directory / "winning_record.gd"
    script.write_text(WINNING_RECORD_SCRIPT)
    victory = directory / "victory.json"
    subprocess.run(
        CLI[:3] + ["--script", str(script), "--", str(victory)],
        cwd=ROOT,
        timeout=TIMEOUT,
        check=True,
    )
    winning_bytes = victory.read_bytes()
    winning_record = json.loads(winning_bytes)
    expected = None
    # Play and live must persist the same checkpoint from the same victory.
    for mode in ("play", "live"):
        slot = directory / "prestige.json"
        slot.write_bytes(winning_bytes)
        env = {
            **os.environ,
            "CAT_TOWER_MODE": "v1",
            "CAT_TOWER_LOCALE": "ro",
            "CAT_TOWER_CHECKPOINT": str(slot),
        }
        with subprocess.Popen(
            CLI + [mode, "99"],
            cwd=ROOT,
            env=env,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
        ) as process:
            try:
                ack = LiveSession(process).command("human_prestige")
            finally:
                # Do not send quit or give the game another command after acknowledging prestige.
                process.kill()
                process.wait(timeout=TIMEOUT)
        assert process.returncode == -signal.SIGKILL
        assert ack["phase"] == "CONCLAVE" and ack["tick"] == 0
        assert ack["result"] == {"prestige_generation": 1}
        assert any(e["code"] == "human_prestiged" and e["args"][0] == 1 for e in ack["events"])
        persisted = slot.read_bytes()
        record = json.loads(persisted)
        assert record["seed"] == winning_record["seed"]
        assert record["rules"] == winning_record["rules"]
        assert (
            record["schema_version"] == 2
            and record["content_hash"] == winning_record["content_hash"]
        )
        # Prestige starts a fresh snapshot, so the journal restarts empty.
        assert record["commands"] == [], record["commands"]
        snapshot = record["snapshot"]["state"]
        assert (snapshot["prestige_generation"], snapshot["tick"], snapshot["phase"]) == (
            1,
            0,
            "CONCLAVE",
        )
        if expected is None:
            expected = persisted
        assert persisted == expected, "Prestige from the same victory saved a different checkpoint"

        relaunched = subprocess.run(
            CLI + [mode, "99"],
            cwd=ROOT,
            env=env,
            text=True,
            input='{"op":"inspect"}\n{"op":"actions"}\n{"op":"human_prestige"}\n',
            capture_output=True,
            timeout=TIMEOUT,
            check=True,
        )
        reopened = [scrub(json.loads(line)) for line in relaunched.stdout.splitlines()]
        state = reopened[0]["result"]
        assert (state["prestige_generation"], state["wave"], state["tick"]) == (1, 1, 0), state
        assert state["history"] == [] and state["settled_wave"] == 0 and len(state["floors"]) == 1
        assert not any(action["op"] == "human_prestige" for action in reopened[1]["result"])
        assert reopened[2]["error"]["code"] == "wrong_phase"
        assert slot.read_bytes() == persisted


PARTS = {
    "defeat": (verify_terminal_resume, "Terminal defeat and damaged checkpoints passed."),
    "prestige": (verify_prestige_after_kill, "Acknowledged prestige recovery passed."),
    "content": (verify_content_mismatch, "Content-mismatch checkpoint warnings passed."),
}


if __name__ == "__main__":
    # Each part is independent, so CI may run them as separate concurrent processes.
    for name in sys.argv[1:] or list(PARTS):
        check, message = PARTS[name]
        with TemporaryDirectory() as temporary:
            check(Path(temporary))
        print(message)
