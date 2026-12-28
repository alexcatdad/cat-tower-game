#!/usr/bin/env python3
"""Enable versioned browser caching for a Godot web export."""

import hashlib
import json
import shutil
import sys
from pathlib import Path

SCRIPT = """
<script id="cat-tower-asset-cache">
(() => {
    const base = new URL('.', document.baseURI);
    const assets = new Map(Object.entries(ASSET_VERSIONS).map(([name, hash]) => [
        new URL(name, base).href,
        new URL(name + '?v=' + hash, base).href,
    ]));
    const fetchNetwork = window.fetch.bind(window);
    const parts = ASSET_PARTS;

    // Stream each versioned part in order, preserving Godot's progress reporting.
    async function download(url) {
        const name = new URL(url).pathname.split('/').pop();
        if (!parts[name]) return fetchNetwork(url);
        const type = name.endsWith('.wasm') ? 'application/wasm' : 'application/octet-stream';
        let index = 0;
        const body = new ReadableStream({
            async pull(controller) {
                const part = new URL(url);
                part.pathname += '.' + index;
                const response = await fetchNetwork(part.href);
                if (!response.ok) throw new Error('Failed to load ' + part.pathname);
                controller.enqueue(new Uint8Array(await response.arrayBuffer()));
                if (++index === parts[name]) controller.close();
            },
        });
        return new Response(body, {headers: {'Content-Type': type}});
    }

    const storage = Promise.resolve()
        .then(() => window.caches.open('cat-tower-assets:' + base.pathname))
        .catch(() => undefined);
    const ready = new Map();
    let pruning = false;

    async function prune(cache) {
        if (pruning || ready.size !== assets.size) return;
        pruning = true;
        const results = await Promise.all(ready.values());
        if (results.includes('failed') || !results.includes('stored')) return;
        const current = new Set(assets.values());
        for (const request of await cache.keys()) {
            if (!current.has(request.url)) await cache.delete(request);
        }
    }

    window.fetch = async (input, init) => {
        if (typeof input !== 'string' || init !== undefined) return fetchNetwork(input, init);
        const url = assets.get(new URL(input, document.baseURI).href);
        if (!url) return fetchNetwork(input);
        const cache = await storage;
        if (!cache) return download(url);

        let cached;
        try {
            cached = await cache.match(url);
        } catch {
            return download(url);
        }
        if (cached) {
            ready.set(url, 'cached');
        } else {
            const response = await download(url);
            if (response.status !== 200) return response;
            ready.set(url, cache.put(url, response.clone()).then(
                () => 'stored',
                () => 'failed',
            ));
            void prune(cache).catch(() => {});
            return response;
        }
        void prune(cache).catch(() => {});
        return cached;
    };
})();
</script>
"""


def enable_cache(html_path: Path, static_dir: Path | None = None) -> None:
    html = html_path.read_text(encoding="utf-8")
    if html.count("</head>") != 1 or 'id="cat-tower-asset-cache"' in html:
        raise ValueError(f"{html_path}: expected a fresh Godot export")
    versions = {}
    parts = {}
    if static_dir:
        static_dir.mkdir()
        for file in html_path.parent.iterdir():
            if file.suffix not in (".wasm", ".pck", ".html"):
                shutil.copyfile(file, static_dir / file.name)
    for suffix in (".wasm", ".pck"):
        asset = html_path.with_suffix(suffix)
        digest = hashlib.sha256()
        with asset.open("rb") as source:
            # Workers Static Assets allows 25 MiB per file.
            for index, chunk in enumerate(iter(lambda: source.read(24 * 1024 * 1024), b"")):
                digest.update(chunk)
                if static_dir:
                    (static_dir / f"{asset.name}.{index}").write_bytes(chunk)
                    parts[asset.name] = index + 1
        versions[asset.name] = digest.hexdigest()
    script = SCRIPT.replace("ASSET_VERSIONS", json.dumps(versions))

    def write_page(path: Path, manifest: dict[str, int]) -> None:
        loader = script.replace("ASSET_PARTS", json.dumps(manifest))
        path.write_text(html.replace("</head>", loader + "</head>"), encoding="utf-8")

    write_page(html_path, {})
    if static_dir:
        write_page(static_dir / html_path.name, parts)


if __name__ == "__main__":
    enable_cache(
        Path(sys.argv[1]), Path(sys.argv[2]) if len(sys.argv) > 2 and sys.argv[2] else None
    )
