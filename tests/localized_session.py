"""Check the language boundary through the public JSONL and replay commands."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading


CLI = ["godot", "--headless", "--no-header", "--script", "res://tools/play.gd", "--"]
TIMEOUT = 30


def session_env(locale, checkpoint, mode):
    return {
        **os.environ,
        "CAT_TOWER_LOCALE": locale,
        "CAT_TOWER_MODE": mode,
        "CAT_TOWER_CHECKPOINT": str(checkpoint),
        "CAT_TOWER_REPLAYS": str(Path(checkpoint).parent),
    }


def play(locale, checkpoint, *commands, mode="standard"):
    process = subprocess.run(
        [*CLI, "play", "42"],
        env=session_env(locale, checkpoint, mode),
        input="".join(json.dumps(command) + "\n" for command in commands),
        text=True,
        capture_output=True,
        check=True,
        timeout=TIMEOUT,
    )
    replies = [json.loads(line) for line in process.stdout.splitlines()]
    assert len(replies) == len(commands), process.stdout
    return replies, process.stderr


def v1_cells(seed=42):
    """The pad and lane cells of the first floor a V1 run on this seed draws, which the layout
    library decides: tests place weapons on pads and traps on lanes without hard-coding cells."""
    with tempfile.TemporaryDirectory() as directory:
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


def concurrently(*calls):
    """Run independent checks, each on its own checkpoint slot, on threads."""
    with ThreadPoolExecutor(max_workers=len(calls)) as pool:
        futures = [pool.submit(*call) for call in calls]
    return [future.result() for future in futures]


def each_locale(check, *args):
    return dict(
        zip(("en", "ro"), concurrently(*((check, locale, *args) for locale in ("en", "ro"))))
    )


class Session:
    """One play process fed in rounds, when later commands are built from earlier replies."""

    def __init__(self, locale, checkpoint, mode="standard"):
        self.process = subprocess.Popen(
            [*CLI, "play", "42"],
            env=session_env(locale, checkpoint, mode),
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
        )
        # A hung process is killed, which ends the pending read with an empty line.
        self.watchdog = threading.Timer(TIMEOUT, self.process.kill)
        self.watchdog.start()

    def send(self, *commands):
        self.process.stdin.write("".join(json.dumps(command) + "\n" for command in commands))
        self.process.stdin.flush()
        return [json.loads(self.process.stdout.readline()) for _ in commands]

    def __enter__(self):
        return self

    def __exit__(self, failure, *_):
        try:
            if failure is None:
                # EOF ends the session; it must exit cleanly without unanswered output.
                self.process.stdin.close()
                rest = self.process.stdout.read()
                assert self.process.wait(timeout=TIMEOUT) == 0 and not rest, rest
        finally:
            self.watchdog.cancel()
            if self.process.poll() is None:
                self.process.kill()
            self.process.wait()
            self.process.stdout.close()
            if not self.process.stdin.closed:
                self.process.stdin.close()


def check_element_feedback(locale, checkpoint):
    with Session(locale, checkpoint) as session:
        initial = session.send({"op": "actions"}, {"op": "actions", "detail": "full"})
        placements = [
            action
            for action in initial[1]["result"]
            if action["op"] == "place" and action["kind"] == "cannon"
        ]
        first, second = placements[:2]
        # The default list folds those placements into one entry with cell ranges.
        (template,) = [
            a for a in initial[0]["result"] if a["op"] == "place" and a["kind"] == "cannon"
        ]
        cells = [cell for low, high in template["cells"] for cell in range(low, high + 1)]
        assert template["count"] == len(cells) == len(placements)
        assert [{**template, "cell": cell} for cell in cells[:2]] == [
            {**first, "cells": template["cells"], "count": template["count"]},
            {**second, "cells": template["cells"], "count": template["count"]},
        ]
        placed_replies = session.send(first, second, {"op": "save"})
    placed, other = (reply["result"] for reply in placed_replies[:2])
    for command, reply in zip((first, second), placed_replies):
        element = reply["result"]
        assert element["level"] == 1 and element["kitten"] >= 0
        assert {k: element[k] for k in ("kind", "cell", "floor")} == {
            k: command[k] for k in ("kind", "cell", "floor")
        }
        event = reply["events"][0]
        assert event["code"] == "placed"
        assert event["args"] == ["cannon", 1, command["cell"], element["id"], 1]
        assert f"ID {element['id']}" in event["message"]
        assert ("nivelul 1" if locale == "ro" else "level 1") in event["message"]

    before = checkpoint.with_suffix(".before.json")
    after = checkpoint.with_suffix(".after.json")
    # A fresh process restores the placements before quoting and upgrading them.
    with Session(locale, checkpoint) as session:
        quotes = session.send(
            {"op": "export_replay", "path": Path(before).name},
            {"op": "inspect", "detail": "full"},
            {"op": "actions", "detail": "full"},
            {"op": "export_replay", "path": Path(after).name},
            {"op": "inspect"},
            {"op": "actions"},
        )
        assert all(reply["ok"] for reply in quotes)
        inspected_quotes, actions = (reply["result"] for reply in quotes[1:3])
        short_quotes, short_actions = (reply["result"] for reply in quotes[4:6])
        assert short_quotes["upgrade_quotes"][0] == {
            "floor": 0,
            "id": placed["id"],
            "kind": "cannon",
            "to_level": 2,
            "fish": 8,
            "scrap": 0,
            "affordable": True,
        }
        (short_upgrade,) = [
            a for a in short_actions if a["op"] == "upgrade" and a["id"] == placed["id"]
        ]
        assert short_upgrade["quote"] == {"to_level": 2, "fish": 8, "scrap": 0}
        assert json.loads(before.read_text()) == json.loads(after.read_text())
        assert {q["id"] for q in inspected_quotes["upgrade_quotes"]} == {placed["id"], other["id"]}
        upgrades = {a["id"]: a for a in actions if a["op"] == "upgrade"}
        upgrade = upgrades[placed["id"]]
        quote = upgrade["quote"]
        assert quote in inspected_quotes["upgrade_quotes"]
        assert quote["affordable"] and quote["level"] == 1 and quote["next_level"] == 2
        assert quote["cost"] == {
            "fish": {"required": 8, "available": 22, "missing": 0},
            "scrap": {"required": 0, "available": 0, "missing": 0},
        }
        if locale == "ro":
            assert "Pești: 8 necesari, 22 disponibili" in quote["message"]
            assert "Materiale: 0 necesare, 0 disponibile" in quote["message"]
        else:
            assert "Fish: 8 required, 22 available" in quote["message"]
            assert "Scrap: 0 required, 0 available" in quote["message"]
        upgrade_other = {"op": "upgrade", "id": other["id"]}
        replies = session.send(
            upgrade,
            upgrade,
            *([{"op": "reroll"}] * 4),
            upgrade,
            upgrade_other,
            {"op": "inspect", "detail": "full"},
            {"op": "actions"},
            {"op": "export_replay", "path": Path(after).name},
        )
    success, scrap_only, *_, both, fish_only, inspected, blocked_actions, recorded = replies
    assert recorded["ok"]
    commands = [entry["command"] for entry in json.loads(after.read_text())["commands"]]
    assert [command for command in commands if command["op"] == "upgrade"] == [
        {"op": "upgrade", "id": placed["id"], "floor": placed["floor"]},
    ]
    # The upgrade also says what it cost and what is left.
    expected = {**placed, "level": 2}
    assert {key: success["result"][key] for key in expected} == expected
    assert {"fish_spent", "scrap_spent", "fish", "scrap"} <= set(success["result"])
    event = success["events"][0]
    assert event["code"] == "upgrade" and event["args"] == ["cannon", 1, placed["id"], 2]
    assert f"ID {placed['id']}" in event["message"]
    assert ("nivelul 2" if locale == "ro" else "level 2") in event["message"]
    fish_label, scrap_label = (
        ("Pești lipsă", "Materiale lipsă") if locale == "ro" else ("Fish missing", "Scrap missing")
    )
    for reply, required_fish, available_fish, required_scrap in (
        (scrap_only, 9, 14, 1),
        (both, 9, 2, 1),
        (fish_only, 8, 2, 0),
    ):
        assert not reply["ok"] and not reply["events"]
        error = reply["error"]
        assert error["code"] == "insufficient_resources"
        missing_fish = max(0, required_fish - available_fish)
        assert error["details"] == {
            "fish": {
                "required": required_fish,
                "available": available_fish,
                "missing": missing_fish,
            },
            "scrap": {"required": required_scrap, "available": 0, "missing": required_scrap},
        }
        assert (f"{fish_label}: {missing_fish}" in error["message"]) == (missing_fish > 0)
        assert (f"{scrap_label}: {required_scrap}" in error["message"]) == (required_scrap > 0)
    state = inspected["result"]
    by_id = {element["id"]: element for element in state["floors"][0]["elements"]}
    assert state["fish"] == 2 and state["stock"]["scrap"] == 0
    assert by_id[placed["id"]]["level"] == 2 and by_id[other["id"]]["level"] == 1
    assert not any(action["op"] == "upgrade" for action in blocked_actions["result"])
    blocked_quotes = {quote["id"]: quote for quote in state["upgrade_quotes"]}
    for element, rejected in ((placed, both), (other, fish_only)):
        quote = blocked_quotes[element["id"]]
        assert not quote["affordable"] and quote["cost"] == rejected["error"]["details"]


def check_storage_feedback(locale, root):
    before_path = root / f"{locale}-storage-before.json"
    after_path = root / f"{locale}-storage-after.json"
    replies, _ = play(
        locale,
        root / f"{locale}-storage-slot.json",
        {"op": "buy", "index": 3},
        {"op": "reserve", "index": 0},
        {"op": "buy", "index": 1},
        {"op": "inspect"},
        {"op": "actions"},
        {"op": "export_replay", "path": Path(before_path).name},
        {"op": "buy", "index": 2},
        {"op": "claim", "index": 0},
        {"op": "inspect"},
        {"op": "export_replay", "path": Path(after_path).name},
        {"op": "place", "kind": "cannon", "cell": 57},
        {"op": "inspect"},
        {"op": "claim", "index": 0},
        {"op": "inspect"},
    )
    _, _, _, before, actions, _, buy, claim, after, _, placed, freed, claimed, recovered = replies
    state = before["result"]
    assert state == after["result"]
    assert json.loads(before_path.read_text()) == json.loads(after_path.read_text())
    inventory = {kind: count for kind, count in state["inventory"].items() if count > 0}
    assert sum(inventory.values()) == state["capacity"] == 8
    full_message = state["storage"]["message"]
    hint = "un loc liber" if locale == "ro" else "needs a free slot"
    occupancy = "8/8 locuri ocupate" if locale == "ro" else "8/8 slots used"
    upgrade = state["storage"].pop("upgrade")
    assert upgrade["slots"] == 2 and upgrade["remaining"] == 3 and upgrade["scrap"]["required"] == 3
    assert state["storage"].pop("holds") and state["storage"].pop("holds_description")
    assert state["storage"].pop("note")
    for source in ["expansion_slots", "milestone_slots", "milestone_at_crafted"]:
        assert isinstance(state["storage"].pop(source), int)
    assert state["storage"] == {"used": 8, "capacity": 8, "full": True, "message": full_message}
    assert occupancy in full_message and hint in full_message
    assert state["shop"][2] and state["reserved"]
    assert not any(action["op"] in ("buy", "claim") for action in actions["result"])
    for reply in (buy, claim):
        assert not reply["ok"] and not reply["events"]
        error = reply["error"]
        assert error["code"] == "storage_full"
        assert error["details"] == {"used": 8, "capacity": 8, "inventory": inventory}
        assert error["message"] == full_message
    assert placed["ok"] and claimed["ok"]
    freed_storage = freed["result"]["storage"]
    assert (
        freed_storage["used"] == 7 and freed_storage["capacity"] == 8 and not freed_storage["full"]
    )
    assert "7/8" in freed_storage["message"] and hint not in freed_storage["message"]
    assert recovered["result"]["reserved"] == []
    assert sum(recovered["result"]["inventory"].values()) == state["capacity"]


def check_delivery_fills_storage(locale, checkpoint):
    replies, _ = play(
        locale,
        checkpoint,
        {"op": "place", "kind": "cannon", "cell": 57},
        {"op": "place", "kind": "toy", "cell": -3},
        {"op": "buy", "index": 3},
        {"op": "buy", "index": 1},
        {"op": "buy", "index": 2},
        {"op": "inspect"},
        {"op": "start_wave"},
        {"op": "step_ticks", "count": 2000},
        {"op": "inspect"},
        {"op": "start_wave"},
        {"op": "step_ticks", "count": 2000},
    )
    assert all(reply["ok"] for reply in replies)
    before, first, after, overflow = (replies[index] for index in (5, 7, 8, 10))
    assert before["result"]["storage"]["used"] == 7
    notices = [event for event in first["events"] if event["code"] == "delivery_filled_storage"]
    assert len(notices) == 1 and notices[0]["args"] == [8, 8]
    assert ("ultimul loc din depozit" if locale == "ro" else "last storage slot") in notices[0][
        "message"
    ]
    assert ("loc liber" if locale == "ro" else "free slot") in notices[0]["message"]
    assert after["result"]["storage"]["full"] and after["result"]["storage"]["used"] == 8
    assert any(event["code"] == "surplus_sold" for event in overflow["events"])
    assert not any(event["code"] == "delivery_filled_storage" for event in overflow["events"])


def discover_v1(locale, root):
    replies, _ = play(
        locale,
        root / f"{locale}-v1.json",
        {"op": "inspect"},
        {"op": "actions"},
        {"op": "challenge_dustball"},
        {"op": "human_prestige"},
        {"op": "quit"},
        mode="v1",
    )
    inspected, actions, challenge, prestige, _ = replies
    state = inspected["result"]
    assert inspected["phase"] == state["phase"] == "CONCLAVE"
    assert inspected["phase_label"] == state["phase_label"]
    assert state["dustball"]["status"] == "unattempted" and not state["dustball"]["available"]
    assert str(state["dustball"]["treats_required"]) in state["dustball"]["unlock_description"]
    assert "human" not in state and "optional_boss" not in state["preview"]
    assert {"op": "challenge_dustball"} not in actions["result"]
    assert {"op": "human_prestige"} not in actions["result"]
    assert challenge["error"]["code"] == "dustball_unavailable"
    assert prestige["error"]["code"] == "wrong_phase"
    assert state["prices"]["lure"] == 5 and state["inventory"] == {"cannon": 1}
    assert (
        "20" in state["item_info"]["lure"]["description"]
        and "80" in state["item_info"]["lure"]["description"]
    )
    return (
        state["phase_label"],
        state["dustball"]["label"],
        state["dustball"]["unlock_description"],
        state["item_info"]["lure"]["label"],
        challenge["error"]["message"],
    )


def check_v1_discovery(root):
    discovery = each_locale(discover_v1, root)
    assert all(english != romanian for english, romanian in zip(discovery["en"], discovery["ro"]))


def trigger_lure(locale, root):
    record = root / f"{locale}-lure-replay.json"
    replies, _ = play(
        locale,
        root / f"{locale}-lure-slot.json",
        {"op": "buy", "index": 3},
        {"op": "place", "kind": "lure", "cell": v1_cells()[1][6]},
        {"op": "start_wave"},
        {"op": "step_ticks", "count": 1000},
        {"op": "export_replay", "path": Path(record).name},
        mode="v1",
    )
    assert all(reply["ok"] for reply in replies)
    activations = [event for event in replies[3]["events"] if event["code"] == "lure_triggered"]
    trap = replies[1]["result"]
    assert activations and activations[0]["args"] == [trap["id"], trap["cell"], "bunny", 0, 20]
    # Captured for this exact command sequence; events must not change it.
    # Recaptured whenever current-rules state gains keys (injury, storage, milestones, sushi stock, laser pointer stock)
    # and when the RNG revision changes (revision 2), and for platform and catnip scent stock, and for trap scare state, and for kitten breeds, and when the lure moved off the guarded entrance tiles, and when V1 regular waves went to 135 percent budget. and when V1 became the lane rules, and when the library grew to 60 layouts.
    previous_hash = "d454a6adcf507c4439a1a7618b593d9ef80f6be7404dcfd480796a9b3152267d"
    actual = json.loads(record.read_text())["hash"]
    assert actual == previous_hash, actual
    replayed = subprocess.run(
        [*CLI, "replay", str(record)],
        text=True,
        capture_output=True,
        check=True,
        timeout=TIMEOUT,
    )
    assert json.loads(replayed.stdout)["replay"]["hash"] == previous_hash
    return [(event["tick"], event["args"]) for event in activations], activations[0]["message"]


def check_lure_feedback(root):
    triggered = each_locale(trigger_lure, root)
    events = {locale: events for locale, (events, _) in triggered.items()}
    messages = {locale: message for locale, (_, message) in triggered.items()}
    assert events["en"] == events["ro"]
    assert "Dust bunny" in messages["en"] and "Iepurașul de praf" in messages["ro"]


def record_transcript(locale, root):
    record = root / f"{locale}-replay.json"
    replies, log = play(
        locale,
        root / f"{locale}-slot.json",
        {"op": "actions"},
        {"op": "set_speed", "speed": 3},
        {"op": "start_wave"},
        {"op": "step_ticks", "count": 20},
        {"op": "export_replay", "path": Path(record).name},
        {"op": "quit"},
    )
    assert [r["ok"] for r in replies] == [True, False, True, True, True, True]
    assert replies[1]["error"]["code"] == "invalid_speed"
    assert replies[3]["tick"] == 20
    return replies, log, json.loads(record.read_text())


def check_locale(locale, root):
    return concurrently(
        (check_element_feedback, locale, root / f"{locale}-elements.json"),
        (check_storage_feedback, locale, root),
        (check_delivery_fills_storage, locale, root / f"{locale}-delivery.json"),
        (record_transcript, locale, root),
    )[-1]


def main():
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        # Every check below owns its checkpoint slot and replay files.
        _, _, transcripts = concurrently(
            (check_v1_discovery, root),
            (check_lure_feedback, root),
            (each_locale, check_locale, root),
        )

        en, en_log, en_record = transcripts["en"]
        ro, ro_log, ro_record = transcripts["ro"]
        assert en[0]["result"] == ro[0]["result"]
        assert en[1]["error"]["message"] != ro[1]["error"]["message"]
        assert en[2]["events"][0]["message"] != ro[2]["events"][0]["message"]
        for left, right in zip(en, ro):
            en_events = [(e["tick"], e["phase"], e["code"], e["args"]) for e in left["events"]]
            ro_events = [(e["tick"], e["phase"], e["code"], e["args"]) for e in right["events"]]
            assert en_events == ro_events
        assert en_log != ro_log
        assert en_record == ro_record

        def resume_english_slot():
            # A Romanian session can resume the English session's committed wave.
            resumed, _ = play("ro", root / "en-slot.json", {"op": "inspect"}, {"op": "quit"})
            assert resumed[0]["ok"] and resumed[0]["phase"] == "COMBAT" and resumed[0]["tick"] == 0

        def replay_romanian_record():
            result = subprocess.run(
                [*CLI, "replay", str(root / "ro-replay.json")],
                text=True,
                capture_output=True,
                check=True,
                timeout=TIMEOUT,
            )
            assert json.loads(result.stdout)["replay"]["hash"] == en_record["hash"]

        concurrently((resume_english_slot,), (replay_romanian_record,))
    print("English and Romanian sessions matched across commands, checkpoint and replay.")


if __name__ == "__main__":
    main()
