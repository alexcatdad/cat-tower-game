#!/usr/bin/env python3
"""Serve the web build and take its playtest logs on one address. See docs/TELEMETRY.md.

    python3 tools/playtest_host.py [--port 8060] [--web build/web] [--logs DIR]

GET serves the files of the web export. POST /logs stores one session log the way the game
sends it: raw JSONL, the file name in X-Log-Name. Logs older than 90 days are deleted at start
and daily. Set CAT_TOWER_HOST_PASS to ask every visitor for that passphrase (HTTP Basic, any
user name). It listens on 127.0.0.1 only; a Tailscale Funnel or Serve publishes it.
"""

from __future__ import annotations

import argparse
import base64
import gzip
import hmac
import json
import os
import re
import threading
import time
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

MAX_BYTES = 4 * 1024 * 1024
NAME = re.compile(r"^session-[0-9T-]+-[0-9]+\.jsonl$")
KEEP_SECONDS = 90 * 24 * 3600
# Files worth gzipping; the .pck is WebP and WAV, which do not shrink. The engine .wasm drops from
# about 40 MB to about 10 MB.
GZIP_SUFFIXES = {".wasm", ".js", ".html"}
_GZIP_CACHE: dict[tuple[str, int, int], bytes] = {}
DEFAULT_LOGS = Path.home() / "CatTowerPlaytest" / "logs"


def prune(folder: Path, now: float) -> int:
    """Deletes logs older than KEEP_SECONDS and returns how many."""
    removed = 0
    for log in folder.glob("session-*.jsonl"):
        if now - log.stat().st_mtime > KEEP_SECONDS:
            log.unlink(missing_ok=True)
            removed += 1
    return removed


class Handler(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map, ".wasm": "application/wasm"}

    def __init__(self, *args, logs: Path, passphrase: str, **kwargs) -> None:
        self.logs = logs
        self.passphrase = passphrase
        super().__init__(*args, **kwargs)

    def _allowed(self) -> bool:
        if not self.passphrase:
            return True
        header = self.headers.get("Authorization", "")
        if header.startswith("Basic "):
            try:
                given = base64.b64decode(header[6:]).decode("utf-8").partition(":")[2]
            except ValueError:
                given = ""
            if hmac.compare_digest(given.encode(), self.passphrase.encode()):
                return True
        self.send_response(401)
        self.send_header("WWW-Authenticate", 'Basic realm="Cat Tower", charset="UTF-8"')
        self.send_header("Content-Length", "0")
        self.end_headers()
        return False

    def end_headers(self) -> None:
        # Revalidate every file, so a rebuilt export reaches testers without a hard reload.
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def list_directory(self, path):  # noqa: ANN001, ANN201
        self.send_error(404)
        return None

    def do_GET(self) -> None:
        if self._allowed() and not self._send_gzip():
            super().do_GET()

    def _send_gzip(self) -> bool:
        """Answer with the gzipped file when the client accepts it; False leaves it to the base class."""
        if "gzip" not in self.headers.get("Accept-Encoding", ""):
            return False
        path = Path(self.translate_path(self.path))
        if path.suffix not in GZIP_SUFFIXES or not path.is_file():
            return False
        stat = path.stat()
        key = (str(path), stat.st_mtime_ns, stat.st_size)
        body = _GZIP_CACHE.get(key)
        if body is None:
            _GZIP_CACHE.clear()
            body = gzip.compress(path.read_bytes(), compresslevel=9)
            _GZIP_CACHE[key] = body
        etag = f'"{stat.st_mtime_ns:x}-{stat.st_size:x}-gz"'
        if self.headers.get("If-None-Match") == etag:
            self.send_response(304)
            self.send_header("ETag", etag)
            self.send_header("Vary", "Accept-Encoding")
            self.end_headers()
            return True
        self.send_response(200)
        self.send_header("Content-Type", self.guess_type(str(path)))
        self.send_header("Content-Encoding", "gzip")
        self.send_header("Vary", "Accept-Encoding")
        self.send_header("ETag", etag)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        return True

    def do_HEAD(self) -> None:
        if self._allowed():
            super().do_HEAD()

    def _reply(self, code: int, text: str = "") -> None:
        body = text.encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self) -> None:
        if not self._allowed():
            return
        if self.path != "/logs":
            self._reply(404, "not found")
            return
        name = self.headers.get("X-Log-Name", "")
        if not NAME.match(name):
            self._reply(400, "bad log name")
            return
        length = int(self.headers.get("Content-Length") or MAX_BYTES + 1)
        if length > MAX_BYTES:
            self._reply(413, "log too large")
            return
        text = self.rfile.read(length).decode("utf-8", errors="replace")
        try:
            header = json.loads(text.split("\n", 1)[0])
        except ValueError:
            header = None
        if not isinstance(header, dict) or header.get("kind") != "session_start":
            self._reply(400, "not a session log")
            return
        target = self.logs / name
        if not target.exists():
            partial_file = target.with_suffix(".part")
            partial_file.write_text(text, encoding="utf-8")
            partial_file.replace(target)
        self._reply(204)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--port", type=int, default=8060)
    parser.add_argument("--web", type=Path, default=Path("build/web"))
    parser.add_argument("--logs", type=Path, default=DEFAULT_LOGS)
    args = parser.parse_args()
    if not (args.web / "index.html").is_file():
        raise SystemExit(f"No web export in {args.web}; run `just package-web` first.")
    args.logs.mkdir(parents=True, exist_ok=True)

    def prune_daily() -> None:
        while True:
            prune(args.logs, time.time())
            time.sleep(24 * 3600)

    threading.Thread(target=prune_daily, daemon=True).start()
    passphrase = os.environ.get("CAT_TOWER_HOST_PASS", "")
    handler = partial(
        Handler, directory=str(args.web.resolve()), logs=args.logs, passphrase=passphrase
    )
    server = ThreadingHTTPServer(("127.0.0.1", args.port), handler)
    lock = "on" if passphrase else "off"
    print(
        f"Serving {args.web} on http://127.0.0.1:{args.port}, logs to {args.logs}, passphrase {lock}",
        flush=True,
    )
    server.serve_forever()


if __name__ == "__main__":
    main()
