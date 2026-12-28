set positional-arguments

godot := "godot --headless --no-header"

default:
    @just --list

alias agent := play

setup:
    @{{godot}} --version | grep '^4\.7\.2\.stable\.'

# Use the committed git hooks (.githooks/pre-commit) and install the formatters they run.
setup-hooks:
    git config core.hooksPath .githooks
    uv tool install gdtoolkit==4.5.0
    uv tool install ruff==0.14.0

# Format every GDScript and Python file, then report what the formatters cannot fix.
fmt:
    gdformat definitions game sim tests tools && gdlint definitions game sim tests tools
    ruff format . && ruff check .

# Regenerate audio/sfx/ (WAVs and manifest.json) from tools/sfx.py. See docs/AUDIO.md.
sfx:
    python3 tools/sfx.py build

# Fail when audio/sfx/ differs from a fresh build. Local only: float maths can differ between platforms.
sfx-check:
    python3 tools/sfx.py check

# Build the listening page (waveforms, spectrograms, play buttons) at build/sfx-listen.html.
sfx-page:
    python3 tools/sfx_page.py

# Check art/ (and the iCloud masters in $ART_MASTERS) against docs/IMAGE_GEN_CHECKLIST.md.
art-check:
    uv run --quiet tools/art_check.py

lint:
    #!/usr/bin/env bash
    set -eu
    cat_tower_log=$(mktemp)
    trap 'rm -f "$cat_tower_log"' EXIT
    # One engine process compiles every script under definitions/, game/, sim/
    # (including sim/state/), tests/ and tools/, recursively, instead of one
    # --check-only start-up per file.
    if ! {{godot}} --script res://tools/lint.gd >"$cat_tower_log" 2>&1 ||
        grep -Eq 'SCRIPT ERROR:|Failed to load script' "$cat_tower_log"; then
        cat "$cat_tower_log" >&2
        exit 1
    fi

# Check art/plates/ against the layout library and the grid fit; every layout needs its plate.
plate-check:
    @{{godot}} --script res://tools/plate_check.gd -- --strict

# Bake art/plates/ from the painted masters in art/plate_masters/, with each level's felt colour.
plate-bake:
    uv run --quiet tools/plate_bake.py

# Check that every painted plate keeps its layout's lanes, pads, lots and anchors in place.
plate-verify:
    uv run --quiet tools/plate_verify.py --all

# Open the graphical client (a window; the text modes stay headless). CAT_TOWER_SEED picks the seed.
game:
    godot --path .

# Export the macOS build to build/CatTower.zip (needs Godot's export templates installed once:
# Editor > Manage Export Templates). Unsigned; release-mac makes the signed, notarized build.
package-mac:
    mkdir -p build
    godot --headless --path . --export-release "macOS" build/CatTower.zip

# Export the single-threaded web build to build/web/ (needs the web_nothreads export templates).
# Serve the folder as static files; it needs no special headers.
# Pass a new directory to also stage a copy with 24 MiB asset parts.
package-web static_dir="":
    mkdir -p build/web
    touch build/.gdignore
    godot --headless --path . --export-release "Web" build/web/index.html
    python3 tools/cache_web_assets.py build/web/index.html "$1"

# Export, sign with the hardened runtime, notarize and staple the macOS build into
# build/release/CatTower-<version>.zip. The identity and notary profile come from the environment
# (CAT_TOWER_SIGN_ID: a "Developer ID Application" identity or its SHA-1; CAT_TOWER_NOTARY_PROFILE:
# a profile saved with `xcrun notarytool store-credentials`), never from the repository.
release-mac:
    #!/usr/bin/env bash
    set -euo pipefail
    : "${CAT_TOWER_SIGN_ID:?set CAT_TOWER_SIGN_ID to a Developer ID Application identity}"
    : "${CAT_TOWER_NOTARY_PROFILE:?set CAT_TOWER_NOTARY_PROFILE to a notarytool keychain profile}"
    version=$(sed -n 's/^application\/short_version="\(.*\)"/\1/p' export_presets.cfg)
    out=build/release
    rm -rf "$out"
    mkdir -p "$out"
    godot --headless --path . --export-release "macOS" "$out/export.zip"
    ditto -x -k "$out/export.zip" "$out"
    rm "$out/export.zip"
    app=$(find "$out" -maxdepth 1 -name '*.app' -print -quit)
    find "$app/Contents" -type f \( -name '*.dylib' -o -name '*.so' \) -exec \
        codesign --force --options runtime --timestamp --sign "$CAT_TOWER_SIGN_ID" {} +
    codesign --force --options runtime --timestamp --sign "$CAT_TOWER_SIGN_ID" "$app"
    codesign --verify --strict --deep --verbose=2 "$app"
    ditto -c -k --keepParent "$app" "$out/notarize.zip"
    xcrun notarytool submit "$out/notarize.zip" --keychain-profile "$CAT_TOWER_NOTARY_PROFILE" --wait
    rm "$out/notarize.zip"
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose=2 "$app"
    ditto -c -k --keepParent "$app" "$out/CatTower-$version.zip"
    echo "Built $out/CatTower-$version.zip"

# Publish the release-mac zip as a GitHub release of CAT_TOWER_RELEASE_REPO (owner/name), with
# docs/TESTERS.md as its notes, and print the download link.
publish-mac:
    #!/usr/bin/env bash
    set -euo pipefail
    : "${CAT_TOWER_RELEASE_REPO:?set CAT_TOWER_RELEASE_REPO to the owner/name that hosts tester builds}"
    version=$(sed -n 's/^application\/short_version="\(.*\)"/\1/p' export_presets.cfg)
    zip="build/release/CatTower-$version.zip"
    gh release create "v$version" "$zip" --repo "$CAT_TOWER_RELEASE_REPO" \
        --title "Cat Tower $version (test build)" --notes-file docs/TESTERS.md
    echo "https://github.com/$CAT_TOWER_RELEASE_REPO/releases/download/v$version/CatTower-$version.zip"

play seed="1":
    @{{godot}} --script res://tools/play.gd -- play "$@"

live seed="1":
    @{{godot}} --script res://tools/play.gd -- live "$@"

observe seed="1" speed="1":
    @{{godot}} --script res://tools/play.gd -- observe "$@"

simulate seed="1" runs="20" strategy="baseline":
    @{{godot}} --script res://tools/play.gd -- simulate "$@"

benchmark seed="1" runs="1":
    @{{godot}} --script res://tools/play.gd -- benchmark "$@"

# Seeds seed..seed+seeds-1 with the baseline and idle players, each run twice and compared.
scale-test seeds="32" mode="standard" seed="1":
    @just _sweep --seeds "$3-$(($3 + $1 - 1))" --modes "$2" --strategies baseline,idle --repeat

# Sweep scripted campaigns, optionally under a profile of definition overrides (see tools/sweep.gd).
sweep *args:
    @just _sweep "$@"

# Non-gating: how the scripted players fare against tools/profiles/balance.json's expectations.
balance-report *args:
    @just _sweep tools/profiles/balance.json --report "$@"

# Non-gating detail report over a seed range: win percent, survival by floor, overflow, layouts, XP, boss stamina left and spending (JSON on stdout, table on stderr). Minutes, not in verify.
balance-report-wide seeds="1-8" modes="v1,endurance" strategies="baseline,balanced,defense,economy":
    @just _sweep tools/profiles/balance.json --report --seeds "{{seeds}}" --modes "{{modes}}" --strategies "{{strategies}}"

# Adversarial lane hunt (tools/lane_hunt.gd): hostile commands against the lane rules, invariants checked after each.
lane-hunt seeds="10" commands="300" *save:
    @just _no-script-errors-script res://tools/lane_hunt.gd "$@"

# Per-wave economy and difficulty across seeds (tools/economy_probe.gd): stocks held and comfort lost.
economy-probe *args:
    @just _no-script-errors-script res://tools/economy_probe.gd "$@"

test-board-sizes:
    @{{godot}} --script res://tools/scaled_boards.gd

# Out-of-range definition profiles, the extreme economy and tower fixtures and the spec-scale benchmark.
extreme-test:
    #!/usr/bin/env bash
    set -eu
    reports=${CAT_TOWER_REPORTS:-session-progress}
    mkdir -p "$reports"
    report_dir=$(mktemp -d "$reports/extreme-XXXXXX")
    echo "Writing extreme test results to $report_dir"
    status=0
    for profile in low high accelerated source-low source-high; do
        just _sweep "tools/profiles/$profile.json" >"$report_dir/$profile.json" || status=1
    done
    for fixture in tower economy; do
        just _no-script-errors-script "res://tools/extreme_$fixture.gd" >"$report_dir/$fixture.json" || status=1
    done
    just _no-script-errors-script res://tools/play.gd benchmark 42 1 >"$report_dir/benchmark.json" || status=1
    if [[ $status != 0 ]]; then
        grep -L '"ok":true' "$report_dir"/*.json | sed 's/^/Failed extreme check in /' >&2
    fi
    exit $status

# The slow soak of the adversarial suites (tests/fuzz_lanes.gd, tests/fuzz_saves.gd): every op,
# argument key and hostile value, every item on every cell of every layout, every mutation of
# every field of several saves. About a minute. Pass sections (hostile slots matrix repeats saves)
# to run only those. Not part of verify.
fuzz-soak *sections:
    @just _no-script-errors-script res://tools/fuzz_soak.gd "$@"

replay file:
    @{{godot}} --script res://tools/play.gd -- replay "$@"

# Copy a finished playtest run (a session directory or a folder of them) into playtests/NAME for
# the audit trail. Skips engine runtime data, endpoint files and caches; xz-compresses files over
# 256 KB (and recompresses .gz). Read one back with: xz -dc FILE.xz | less
archive-playtest src name="":
    #!/usr/bin/env bash
    set -euo pipefail
    src=${1%/}
    name=${2:-$(basename "$src")}
    dest="playtests/$name"
    [ -d "$src" ] || { echo "No such run directory: $src" >&2; exit 1; }
    mkdir -p "$dest"
    tar -C "$src" --exclude=.runtime --exclude=endpoint --exclude=__pycache__ --exclude='*.pyc' \
        --exclude=.DS_Store -cf - . | tar -C "$dest" -xf -
    find "$dest" -type f -name '*.gz' | while IFS= read -r f; do
        gzip -dc "$f" | xz -q -9 -T0 >"${f%.gz}.xz" && rm "$f"
    done
    find "$dest" -type f -size +256k ! -name '*.xz' -exec xz -q -9 -T0 -f {} +
    du -sh "$dest"
    echo "Archived $src to $dest. Add a line for it to playtests/README.md, then commit."

# Summarize playtest telemetry (a .jsonl, a zip exported with F4, or a folder). See docs/TELEMETRY.md.
telemetry-summary *paths:
    @python3 tools/telemetry_summary.py "$@"

# Run the playtest log server (server/, Convex) locally without an account. See docs/TELEMETRY.md.
playtest-server:
    cd server && { [ -d node_modules ] || npm ci; } && CONVEX_AGENT_MODE=anonymous npx convex dev

# Start the web playtest host in the background: build/web plus log uploads on 127.0.0.1:PORT.
# CAT_TOWER_HOST_PASS set asks visitors for that passphrase. See docs/TELEMETRY.md.
playtest-host port="8060":
    #!/usr/bin/env bash
    set -eu
    dir="$HOME/CatTowerPlaytest"
    mkdir -p "$dir/logs"
    if [ -f "$dir/host.pid" ] && kill -0 "$(cat "$dir/host.pid")" 2>/dev/null; then
        echo "Already running (pid $(cat "$dir/host.pid")); just playtest-host-stop first." >&2
        exit 1
    fi
    nohup python3 tools/playtest_host.py --port {{port}} --logs "$dir/logs" >"$dir/host.log" 2>&1 &
    echo $! >"$dir/host.pid"
    sleep 1
    cat "$dir/host.log"

# Stop the web playtest host.
playtest-host-stop:
    #!/usr/bin/env bash
    set -eu
    pid_file="$HOME/CatTowerPlaytest/host.pid"
    [ -f "$pid_file" ] || { echo "Not running." >&2; exit 0; }
    kill "$(cat "$pid_file")" 2>/dev/null || true
    rm -f "$pid_file"
    echo "Stopped."

# List the newest playtest logs the web playtest host received.
playtest-logs limit="20":
    @ls -lt "$HOME/CatTowerPlaytest/logs" | head -n $(({{limit}} + 1))

# List the newest playtest logs the Mac build uploaded to Convex, with a download link each.
playtest-logs-convex limit="20":
    cd server && npx convex run --prod logs:recent '{"limit": {{limit}}}'

# Deploy server/ to the production Convex deployment that release builds send logs to.
playtest-server-deploy:
    cd server && npx convex deploy -y --typecheck enable

# Pass suite names to run only those, or --except then names to skip them.
test *suites:
    #!/usr/bin/env bash
    set -eu
    cat_tower_log=$(mktemp)
    trap 'rm -f "$cat_tower_log"' EXIT
    if ! {{godot}} --script res://tests/run.gd -- "$@" >"$cat_tower_log" 2>&1 ||
        grep -Eq 'SCRIPT ERROR:|Failed to load script' "$cat_tower_log"; then
        cat "$cat_tower_log" >&2
        exit 1
    fi
    cat "$cat_tower_log"

# Every long suite in full, none sliced: lanes_stress, fuzz, fuzz_lanes and fuzz_saves through the
# headless runner, then the full soak (fuzz-soak) and the out-of-range suite (extreme-test). Runs
# every part even when one fails. CI runs it as the `slow-suites` job, on pull requests and nightly.
# Reports go to $CAT_TOWER_REPORTS (default session-progress/). Not part of verify.
test-slow:
    #!/usr/bin/env bash
    set -u
    unset CAT_TOWER_SMOKE
    status=0
    just test lanes_stress fuzz fuzz_lanes fuzz_saves || status=1
    just fuzz-soak || status=1
    just extreme-test || status=1
    exit $status

# Every check below is independent, so they run concurrently (slowest first).
# The headless suite is split in four processes so it is not the long pole: persistence, two groups
# of the heaviest suites, and everything else (so a new suite lands in the last group on its own).
# Pass jobs=1 to run them one at a time. CAT_TOWER_SMOKE=1 keeps a fast slice of each stress and
# fuzz suite (tests/slice.gd) so the gate stays under a minute; `just test-slow` runs them in full.
verify jobs="0": setup
    @CAT_TOWER_SMOKE=1 python3 tools/run_checks.py {{ if jobs == "0" { "" } else { "--jobs " + jobs } }} \
        "test persistence" "test fast_forward webp_pack lanes_stress graphical lanes" \
        "test session strategies fuzz_lanes balance_report fuzz_saves fuzz" \
        "test --except persistence fast_forward webp_pack lanes_stress graphical lanes session strategies fuzz_lanes balance_report fuzz_saves fuzz" \
        _live _localized-session _protocol-fuzz lint _terminal-prestige _smoke \
        _simulate-smoke _terminal-defeat _benchmark-smoke _terminal-content _startup _ui-smoke plate-check

# Opens the graphical scene headless for a few frames, on a fresh save, and fails on any engine
# error (a script error, a bad parse, a failed load) the way a real first launch would show it.
_startup:
    #!/usr/bin/env bash
    set -u
    log=$(mktemp)
    slot=$(mktemp -u).json
    trap 'rm -f "$log" "$slot"' EXIT
    # A fresh save, then a run that starts every wave at once so combat screens draw too.
    CAT_TOWER_SAVE="$slot" timeout 60 {{godot}} --path . --quit-after 90 >"$log" 2>&1
    CAT_TOWER_SAVE="$slot" CAT_TOWER_AUTOPLAY=1 timeout 120 {{godot}} --path . --quit-after 900 >>"$log" 2>&1
    if grep -Eq 'SCRIPT ERROR|^ERROR:' "$log"; then
        cat "$log" >&2
        exit 1
    fi

# A short click-driven run of the graphical scene (real mouse, wheel and key events): every HUD
# button, a placement, a selection, a wave. See docs/TESTING.md "UI playtests".
_ui-smoke:
    @python3 tools/ui_playtest.py smoke
    @python3 tools/ui_playtest.py touch

# The long click-driven run: several seeds side by side, each playing WAVES waves through the real
# scene. Reports and logs land in session-progress/ui-playtest-*/.
ui-playtest waves="12" seeds="1,2,3,4":
    @mkdir -p session-progress
    @python3 tools/ui_playtest.py full --waves {{waves}} --seeds {{seeds}} --out "session-progress/ui-playtest-$(date +%Y%m%d-%H%M%S)"

_live:
    @python3 tests/live.py

# Malformed lines to tools/play.gd: every one answered, no engine error, the session still works.
_protocol-fuzz:
    @python3 tests/protocol_fuzz.py

_terminal-defeat:
    @python3 tests/terminal_resume.py defeat

_terminal-prestige:
    @python3 tests/terminal_resume.py prestige

_terminal-content:
    @python3 tests/terminal_resume.py content

_localized-session:
    @python3 tests/localized_session.py

_simulate-smoke:
    @just _no-script-errors simulate 1 1

_benchmark-smoke:
    @just _no-script-errors benchmark 42 1

# Run play.gd and fail on any script error, even when the run itself reports ok.
_no-script-errors *args:
    #!/usr/bin/env bash
    set -eu
    cat_tower_log=$(mktemp)
    trap 'rm -f "$cat_tower_log"' EXIT
    if ! {{godot}} --script res://tools/play.gd -- "$@" >"$cat_tower_log" 2>&1 ||
        grep -Eq 'SCRIPT ERROR:|Failed to load script' "$cat_tower_log"; then
        cat "$cat_tower_log" >&2
        exit 1
    fi
    cat "$cat_tower_log"

_sweep *args:
    @just _no-script-errors-script res://tools/sweep.gd "$@"

# Run a script, keeping its JSON on stdout and its log on stderr, and fail on any script
# error even when the script itself reports ok.
_no-script-errors-script script *args:
    #!/usr/bin/env bash
    set -eu
    cat_tower_log=$(mktemp)
    trap 'rm -f "$cat_tower_log"' EXIT
    script="$1"
    shift
    if ! {{godot}} --script "$script" -- "$@" >"$cat_tower_log" 2>"$cat_tower_log.err" ||
        grep -Eq 'SCRIPT ERROR:|Failed to load script' "$cat_tower_log.err"; then
        cat "$cat_tower_log.err" >&2
        cat "$cat_tower_log"
        rm -f "$cat_tower_log.err"
        exit 1
    fi
    cat "$cat_tower_log.err" >&2
    rm -f "$cat_tower_log.err"
    cat "$cat_tower_log"

_smoke:
    #!/usr/bin/env bash
    set -eu
    cat_tower_dir=$(mktemp -d)
    trap 'rm -r "$cat_tower_dir"' EXIT

    smoke() {
        cat >"$cat_tower_dir/commands.jsonl" <<'JSONL'
    {"op":"inspect","request_id":"ci-inspect"}
    {"op":"actions","request_id":"ci-actions"}
    {"op":"start_wave","request_id":"ci-start"}
    {"op":"step_ticks","count":1,"request_id":"ci-step"}
    {"op":"quit","request_id":"ci-quit"}
    JSONL
        CAT_TOWER_CHECKPOINT="$cat_tower_dir/checkpoint.json" {{godot}} --script res://tools/play.gd -- play 1 \
            <"$cat_tower_dir/commands.jsonl" >"$cat_tower_dir/replies.jsonl" || return 1
        if grep -Eq '"ok"[[:space:]]*:[[:space:]]*false' "$cat_tower_dir/replies.jsonl"; then
            cat "$cat_tower_dir/replies.jsonl" >&2
            return 1
        fi
        for request in ci-inspect ci-actions ci-start ci-step ci-quit; do
            if ! grep -Eq '"request_id"[[:space:]]*:[[:space:]]*"'"$request"'"' "$cat_tower_dir/replies.jsonl"; then
                cat "$cat_tower_dir/replies.jsonl" >&2
                return 1
            fi
        done
    }

    # Reconstruct each public CLI recording, then compare the authoritative state
    # after identical logical inputs under immediate, 1×, 2× and 4× pacing.
    pace() {
        local speed=$1
        {
            echo '{"op":"start_wave"}'
            if [[ "$speed" == 0 ]]; then
                echo '{"op":"step_ticks","count":20}'
            else
                echo '{"op":"set_speed","speed":'"$speed"'}'
                echo '{"op":"play_ticks","count":20}'
            fi
            echo '{"op":"export_replay","path":"record-'"$speed"'.json"}'
            echo '{"op":"quit"}'
        } >"$cat_tower_dir/pace-$speed.jsonl"
        CAT_TOWER_REPLAYS="$cat_tower_dir" CAT_TOWER_CHECKPOINT="$cat_tower_dir/slot-$speed.json" {{godot}} --script res://tools/play.gd -- play 42 \
            <"$cat_tower_dir/pace-$speed.jsonl" >"$cat_tower_dir/output-$speed.jsonl" || return 1
        if grep -Eq '"ok"[[:space:]]*:[[:space:]]*false' "$cat_tower_dir/output-$speed.jsonl"; then
            cat "$cat_tower_dir/output-$speed.jsonl" >&2
            return 1
        fi
        {{godot}} --script res://tools/play.gd -- replay "$cat_tower_dir/record-$speed.json" \
            >"$cat_tower_dir/state-$speed.json" || return 1
        grep -Eq '"ticks"[[:space:]]*:[[:space:]]*20[,}]' "$cat_tower_dir/state-$speed.json" || return 1
    }

    # Every session owns its checkpoint and files, so they run concurrently; the
    # real-time 1×, 2× and 4× pacing overlaps instead of adding up.
    pids=()
    smoke & pids+=($!)
    for speed in 0 1 2 4; do
        pace "$speed" & pids+=($!)
    done
    failed=0
    for pid in "${pids[@]}"; do
        wait "$pid" || failed=1
    done
    if [[ "$failed" != 0 ]]; then
        exit 1
    fi
    for speed in 1 2 4; do
        cmp "$cat_tower_dir/state-0.json" "$cat_tower_dir/state-$speed.json"
    done
