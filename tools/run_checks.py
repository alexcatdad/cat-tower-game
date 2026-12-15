"""Run independent Just recipes concurrently and report each one's output as a block.

Every check writes only to its own temporary directory, so they can share a machine.
Output is buffered per check so logs never interleave. The exit code is non-zero
when any check fails, and every check runs to completion either way.
"""

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import os
import shlex
import signal
import subprocess
import sys
import time


# A check that runs longer than this is stuck (the slowest takes about 50s on CI). It is killed
# with its whole process group, and the output it wrote so far is reported, so a hang names
# the suite it stopped in instead of running the job into its timeout with no log.
CHECK_TIMEOUT_SECONDS = 240


def run(recipe):
    started = time.monotonic()
    process = subprocess.Popen(
        ["just", *shlex.split(recipe)],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        start_new_session=True,
    )
    try:
        output, _ = process.communicate(timeout=CHECK_TIMEOUT_SECONDS)
        code = process.returncode
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        output, _ = process.communicate()
        output += f"\nKilled after {CHECK_TIMEOUT_SECONDS}s: the check stopped making progress."
        code = 124
    return recipe, code, output, time.monotonic() - started


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    parser.add_argument(
        "recipes", nargs="+", help="Just recipes, each with any arguments; list the slowest first"
    )
    args = parser.parse_args()
    grouped = os.environ.get("GITHUB_ACTIONS") == "true"
    started = time.monotonic()
    failed = []
    with ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        for future in as_completed([pool.submit(run, recipe) for recipe in args.recipes]):
            recipe, code, output, seconds = future.result()
            status = "ok" if code == 0 else f"FAILED (exit {code})"
            title = f"{recipe}: {status} in {seconds:.1f}s"
            # Keep passing checks collapsed in GitHub's log viewer; show failures in full.
            if grouped and code == 0:
                print(f"::group::{title}\n{output.rstrip()}\n::endgroup::", flush=True)
            else:
                print(f"== {title}\n{output.rstrip()}", flush=True)
            if code != 0:
                failed.append(recipe)
                if grouped:
                    print(f"::error title=just {recipe} failed::exit {code}", flush=True)
    print(
        f"{len(args.recipes) - len(failed)}/{len(args.recipes)} checks passed "
        f"in {time.monotonic() - started:.1f}s with {args.jobs} jobs.",
        flush=True,
    )
    if failed:
        print("Failed: " + ", ".join(failed), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
