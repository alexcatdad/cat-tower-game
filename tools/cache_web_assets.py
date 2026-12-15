#!/usr/bin/env python3
"""Enable versioned browser caching for a Godot web export."""

import hashlib
import json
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
        if (!cache) return fetchNetwork(url);

        let cached;
        try {
            cached = await cache.match(url);
        } catch {
            return fetchNetwork(url);
        }
        if (cached) {
            ready.set(url, 'cached');
        } else {
            const response = await fetchNetwork(url);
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


def enable_cache(html_path: Path) -> None:
    html = html_path.read_text(encoding="utf-8")
    if html.count("</head>") != 1 or 'id="cat-tower-asset-cache"' in html:
        raise ValueError(f"{html_path}: expected a fresh Godot export")
    versions = {}
    for suffix in (".wasm", ".pck"):
        asset = html_path.with_suffix(suffix)
        digest = hashlib.sha256()
        with asset.open("rb") as source:
            for chunk in iter(lambda: source.read(1024 * 1024), b""):
                digest.update(chunk)
        versions[asset.name] = digest.hexdigest()
    script = SCRIPT.replace("ASSET_VERSIONS", json.dumps(versions))
    html_path.write_text(html.replace("</head>", script + "</head>"), encoding="utf-8")


if __name__ == "__main__":
    enable_cache(Path(sys.argv[1]))
