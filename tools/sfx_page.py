#!/usr/bin/env python3
"""Build the listening page for the synthesized sound effects (stdlib only).

    python3 tools/sfx_page.py [SFX_DIR] [OUT_HTML] [BEFORE_DIR]

Reads audio/sfx/*.wav and manifest.json, draws a waveform and a log-frequency
spectrogram for every sound as a PNG, and writes one self-contained HTML page with a play
button per sound. `just sfx-page` runs it.
"""

import base64
import cmath
import html
import itertools
import json
import math
import struct
import sys
import wave
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WIDTH = 560
WAVE_H = 56
SPEC_H = 112
FFT_N = 512
FRAMES = 112
F_LO, F_HI = 80.0, 16000.0

# Spectrogram ramp: dark felt to warm mustard.
RAMP = [(0.0, (26, 36, 44)), (0.35, (47, 98, 128)), (0.7, (219, 168, 63)), (1.0, (255, 241, 200))]


def ramp(v: float) -> tuple[int, int, int]:
    v = max(0.0, min(1.0, v))
    for (a, ca), (b, cb) in itertools.pairwise(RAMP):
        if v <= b:
            t = (v - a) / (b - a)
            return tuple(int(ca[i] + (cb[i] - ca[i]) * t) for i in range(3))
    return RAMP[-1][1]


def png(width: int, height: int, rgb: bytearray) -> bytes:
    raw = b"".join(b"\x00" + bytes(rgb[y * width * 3 : (y + 1) * width * 3]) for y in range(height))

    def chunk(kind: bytes, data: bytes) -> bytes:
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    head = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", head)
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


def read_wav(path: Path) -> tuple[list[float], int]:
    with wave.open(str(path), "rb") as w:
        ch, rate, n = w.getnchannels(), w.getframerate(), w.getnframes()
        data = struct.unpack("<" + "h" * (n * ch), w.readframes(n))
    mono = [sum(data[i * ch : (i + 1) * ch]) / ch / 32768 for i in range(n)]
    return mono, rate


def fft(x: list[complex]) -> list[complex]:
    n = len(x)
    if n == 1:
        return x
    even, odd = fft(x[0::2]), fft(x[1::2])
    out = [0j] * n
    for k in range(n // 2):
        t = cmath.exp(-2j * math.pi * k / n) * odd[k]
        out[k], out[k + n // 2] = even[k] + t, even[k] - t
    return out


def picture(sig: list[float], rate: int) -> bytes:
    n = len(sig)
    height = WAVE_H + SPEC_H
    buf = bytearray(b"\x1a\x24\x2c" * (WIDTH * height))
    mid = WAVE_H // 2
    # Waveform: one min/max line per column, scaled to full height of the strip.
    for x in range(WIDTH):
        a, b = x * n // WIDTH, max(x * n // WIDTH + 1, (x + 1) * n // WIDTH)
        seg = sig[a:b] or [0.0]
        lo, hi = min(seg), max(seg)
        for y in range(int(mid - hi * (mid - 2)), int(mid - lo * (mid - 2)) + 1):
            if 0 <= y < WAVE_H:
                i = (y * WIDTH + x) * 3
                buf[i : i + 3] = bytes((255, 241, 200))
    for x in range(WIDTH):  # centre line
        i = (mid * WIDTH + x) * 3
        if buf[i] == 0x1A:
            buf[i : i + 3] = bytes((58, 74, 84))
    # Spectrogram: Hann-windowed FFT frames, log frequency on the vertical axis.
    win = [0.5 - 0.5 * math.cos(2 * math.pi * i / FFT_N) for i in range(FFT_N)]
    cols = []
    for f in range(FRAMES):
        centre = int((f + 0.5) * n / FRAMES)
        start = centre - FFT_N // 2
        frame = [(sig[start + i] if 0 <= start + i < n else 0.0) * win[i] for i in range(FFT_N)]
        spec = fft([complex(v) for v in frame])
        cols.append([abs(c) for c in spec[: FFT_N // 2]])
    peak = max(max(c) for c in cols) or 1.0
    for row in range(SPEC_H):
        freq = F_LO * (F_HI / F_LO) ** (1 - row / (SPEC_H - 1))
        bin_ = min(FFT_N // 2 - 1, int(freq / rate * FFT_N))
        for x in range(WIDTH):
            mag = cols[min(FRAMES - 1, x * FRAMES // WIDTH)][bin_]
            db = 20 * math.log10(max(mag / peak, 1e-6))
            r, g, b = ramp((db + 60) / 60)
            i = ((WAVE_H + row) * WIDTH + x) * 3
            buf[i : i + 3] = bytes((r, g, b))
    return png(WIDTH, height, buf)


def b64(data: bytes) -> str:
    return base64.b64encode(data).decode()


CSS = """
:root{--bg:#eef1f2;--panel:#ffffff;--ink:#222e35;--soft:#5a6a74;--line:#d3dbdf;--accent:#2f6280;--accent-ink:#ffffff;--warm:#b4781a;--ok:#2e7d4f;--warn:#b3401f;--chip:#e2e9ec}
@media (prefers-color-scheme:dark){:root:not([data-theme="light"]){--bg:#161d22;--panel:#1f2930;--ink:#e6edf0;--soft:#97a8b2;--line:#324048;--accent:#7cb4d6;--accent-ink:#10181d;--warm:#e0a94a;--ok:#6fcb93;--warn:#f08a68;--chip:#2a363e;color-scheme:dark}}
:root[data-theme="dark"]{--bg:#161d22;--panel:#1f2930;--ink:#e6edf0;--soft:#97a8b2;--line:#324048;--accent:#7cb4d6;--accent-ink:#10181d;--warm:#e0a94a;--ok:#6fcb93;--warn:#f08a68;--chip:#2a363e;color-scheme:dark}
*{box-sizing:border-box}
body{background:var(--bg);color:var(--ink);font:15px/1.5 Inter,system-ui,sans-serif;margin:0;padding-block:28px 56px;padding-left:max(16px,env(safe-area-inset-left,0px));padding-right:max(16px,env(safe-area-inset-right,0px))}
main{max-width:1040px;margin:0 auto;display:grid;gap:28px}
h1,h2,h3,.name{font-family:Fredoka,Inter,system-ui,sans-serif;text-wrap:balance}
h1{font-size:2rem;line-height:1.15;margin:0 0 6px}
h2{font-size:1.25rem;margin:0 0 12px}
p{margin:0;max-width:68ch}
.lede{color:var(--soft)}
.summary{display:flex;flex-wrap:wrap;gap:10px}
.stat{background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:10px 14px;min-width:0}
.stat b{display:block;font-family:Fredoka,Inter,sans-serif;font-size:1.25rem;font-variant-numeric:tabular-nums}
.stat span{color:var(--soft);font-size:.82rem}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(min(100%,470px),1fr));gap:14px}
.card{background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:14px;display:grid;gap:10px;min-width:0}
.card.flagged{border-color:var(--warn)}
.top{display:flex;gap:12px;align-items:center;min-width:0}
.play{flex:none;width:44px;height:44px;border-radius:50%;border:0;background:var(--accent);color:var(--accent-ink);font-size:16px;cursor:pointer}
.play:focus-visible,.redo input:focus-visible{outline:3px solid var(--warm);outline-offset:2px}
.name{font-size:1.05rem;font-weight:600;overflow-wrap:anywhere}
.note{color:var(--soft);font-size:.9rem}
.pic{width:100%;height:auto;border-radius:6px;display:block;image-rendering:auto}
.chips{display:flex;flex-wrap:wrap;gap:6px}
.chip{background:var(--chip);border-radius:999px;padding:2px 10px;font-size:.78rem;font-variant-numeric:tabular-nums}
.chip.ev{font-family:ui-monospace,Menlo,monospace;font-size:.74rem}
.chip.ok{color:var(--ok)}.chip.bad{color:var(--warn)}
.tag{background:var(--warm);color:var(--bg);border-radius:999px;padding:1px 8px;font:600 .72rem Inter,sans-serif;vertical-align:middle}
.pair{display:grid;gap:14px}
.pairrow{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,300px),1fr));gap:14px}
.redo{display:flex;align-items:center;gap:8px;font-size:.85rem;color:var(--soft);cursor:pointer}
.bar{position:sticky;top:env(safe-area-inset-top,0px);background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:10px 14px;display:flex;flex-wrap:wrap;gap:10px;align-items:center;z-index:5}
.bar button{border:1px solid var(--line);background:var(--chip);color:var(--ink);border-radius:8px;padding:6px 12px;font:inherit;cursor:pointer}
.bar output{color:var(--soft);font-size:.88rem;overflow-wrap:anywhere;min-width:0}
ul.left{margin:0;padding-left:1.1rem;display:grid;gap:8px}
.legend{color:var(--soft);font-size:.85rem}
@media (prefers-reduced-motion:reduce){*{transition:none!important}}
"""

JS = """
const player = {cur: null, btn: null};
const data = JSON.parse(document.getElementById('audio').textContent);
const flagged = new Set();
try { (JSON.parse(localStorage.getItem('sfx-flagged') || '[]')).forEach(n => flagged.add(n)); } catch (e) {}
function save(){ try { localStorage.setItem('sfx-flagged', JSON.stringify([...flagged])); } catch (e) {} }
function summary(){
  const out = document.getElementById('flagout');
  out.textContent = flagged.size ? 'Redo: ' + [...flagged].join(', ') : 'Nothing flagged yet.';
}
document.querySelectorAll('.card').forEach(card => {
  const name = card.dataset.name, btn = card.querySelector('.play'), box = card.querySelector('.redo input');
  if (box) {
    box.checked = flagged.has(name); card.classList.toggle('flagged', box.checked);
    box.addEventListener('change', () => {
      box.checked ? flagged.add(name) : flagged.delete(name);
      card.classList.toggle('flagged', box.checked); save(); summary();
    });
  }
  btn.addEventListener('click', () => {
    if (player.cur) { player.cur.pause(); player.btn.textContent = '\\u25B6'; }
    const a = new Audio('data:audio/wav;base64,' + data[name]);
    player.cur = a; player.btn = btn; btn.textContent = '\\u275A\\u275A';
    a.addEventListener('ended', () => { btn.textContent = '\\u25B6'; });
    a.play().catch(() => { btn.textContent = '\\u25B6'; });
  });
});
document.getElementById('copy').addEventListener('click', async () => {
  const text = [...flagged].join(', ');
  try { await navigator.clipboard.writeText(text); document.getElementById('flagout').textContent = 'Copied: ' + text; }
  catch (e) { const r = document.createRange(); r.selectNodeContents(document.getElementById('flagout')); getSelection().removeAllRanges(); getSelection().addRange(r); }
});
document.getElementById('clear').addEventListener('click', () => {
  flagged.clear(); save(); document.querySelectorAll('.card').forEach(c => { c.classList.remove('flagged'); const b = c.querySelector('.redo input'); if (b) b.checked = false; }); summary();
});
summary();
"""


def card(s: dict, sig_png: bytes, key: str | None = None, tag: str = "") -> str:
    chips = []
    if s["ui_action"]:
        chips.append(f'<span class="chip ev">ui: {html.escape(s["ui_action"])}</span>')
    for e in s["events"]:
        label = e["code"] + (f" ({e['detail']})" if e.get("detail") else "")
        chips.append(f'<span class="chip ev">{html.escape(label)}</span>')
    ok = s["clipped_samples"] == 0 and s["start_click_ok"] and s["end_click_ok"]
    chips.append(f'<span class="chip">{s["duration_s"]:.2f} s</span>')
    chips.append(f'<span class="chip">peak {s["peak_dbfs"]} dB</span>')
    chips.append(f'<span class="chip">loudness {s["active_rms_dbfs"]} dB</span>')
    chips.append(f'<span class="chip">centre ~{s["spectral_centroid_hz"]} Hz</span>')
    chips.append(f'<span class="chip">{"stereo" if s["channels"] == 2 else "mono"}</span>')
    chips.append(
        f'<span class="chip {"ok" if ok else "bad"}">{"no clipping, no clicks" if ok else "CHECK: clip or click"}</span>'
    )
    n = html.escape(s["name"])
    key = html.escape(key or s["name"])
    redo = (
        ""
        if tag
        else f'<label class="redo"><input type="checkbox" id="redo-{n}"> Needs a redo</label>'
    )
    tag_html = f'<span class="tag">{tag}</span>' if tag else ""
    return f"""<article class="card" data-name="{key}">
<div class="top"><button class="play" type="button" aria-label="Play {n}">&#9654;</button>
<div><div class="name">{n} {tag_html}</div><div class="note">{html.escape(s["note"])}</div></div></div>
<img class="pic" alt="Waveform above, spectrogram below, for {n}" src="data:image/png;base64,{b64(sig_png)}" width="{WIDTH}" height="{WAVE_H + SPEC_H}">
<div class="chips">{"".join(chips)}</div>
{redo}
</article>"""


PAIRS = ["cannon_fire", "mine_blast", "wave_start", "demolish", "boss_bump", "ui_error"]


def build(sfx_dir: Path, out: Path, before: Path | None = None) -> None:
    manifest = json.loads((sfx_dir / "manifest.json").read_text())
    sounds = manifest["sounds"]
    audio, cards, groups = {}, {}, []
    for s in sounds:
        path = sfx_dir / s["file"]
        audio[s["name"]] = b64(path.read_bytes())
        sig, rate = read_wav(path)
        cards.setdefault(s["group"], []).append(card(s, picture(sig, rate)))
        if s["group"] not in groups:
            groups.append(s["group"])
    pairs = ""
    if before:
        old = {s["name"]: s for s in json.loads((before / "manifest.json").read_text())["sounds"]}
        new = {s["name"]: s for s in sounds}
        rows = []
        for name in PAIRS:
            p = before / old[name]["file"]
            audio["v1:" + name] = b64(p.read_bytes())
            o_sig, o_rate = read_wav(p)
            n_sig, n_rate = read_wav(sfx_dir / new[name]["file"])
            rows.append(
                '<div class="pairrow">'
                + card(old[name], picture(o_sig, o_rate), "v1:" + name, "before")
                + card(new[name], picture(n_sig, n_rate), name, "after")
                + "</div>"
            )
        pairs = (
            "<section><h2>Before and after</h2><p class='legend'>The first version (before) against "
            "the soft, toy-like rework (after), for six sounds that changed the most.</p>"
            f'<div class="pair" style="margin-top:12px">{"".join(rows)}</div></section>'
        )
    peaks = [s["peak_dbfs"] for s in sounds]
    loud = [s["active_rms_dbfs"] for s in sounds]
    clean = sum(
        1 for s in sounds if s["clipped_samples"] == 0 and s["start_click_ok"] and s["end_click_ok"]
    )
    total = sum(s["duration_s"] for s in sounds)
    stats = [
        (str(len(sounds)), "sounds"),
        (f"{total:.0f} s", "total length"),
        (f"{clean} of {len(sounds)}", "free of clipping and start/end clicks"),
        (f"{max(peaks)} dB", "loudest peak"),
        (f"{min(loud)} to {max(loud)} dB", "loudness range (audible part)"),
        (
            f"{sum((sfx_dir / s['file']).stat().st_size for s in sounds) / 1024:.0f} KiB",
            "all WAV files",
        ),
    ]
    sections = "".join(
        f'<section><h2>{html.escape(g)}</h2><div class="grid">{"".join(cards[g])}</div></section>'
        for g in groups
    )
    left = "".join(
        f"<li><b>{html.escape(x['sound'])}.</b> {html.escape(x['why'])}</li>"
        for x in manifest["left_out"]
    )
    page = f"""<title>Cat Tower Sound Set</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Fredoka:wght@500;600&family=Inter:wght@400;600&display=swap">
<style>{CSS}</style>
<main>
<header><h1>Cat Tower sound set</h1>
<p class="lede">Every sound here is synthesized in plain Python from waveforms, noise, filters and envelopes. No recordings, no model, no API calls. This is version 2, reworked to feel soft and toy-like: kalimba and music-box notes, cushion thumps, bubble pops and rubber squeaks, all gently low-passed. Press play to listen. Under each button you see the waveform (top) and a spectrogram (bottom, low pitch at the bottom, bright means loud) plus measured loudness and click checks.</p></header>
{pairs}
<div class="summary">{"".join(f'<div class="stat"><b>{html.escape(v)}</b><span>{html.escape(k)}</span></div>' for v, k in stats)}</div>
<p class="legend">The measurements show a sound is clean and evenly loud. They cannot say whether it is pleasant or fits the game, so that call is yours. Tick "Needs a redo" on anything that sounds wrong, then copy the list.</p>
<div class="bar"><button id="copy" type="button">Copy redo list</button><button id="clear" type="button">Clear</button><output id="flagout" aria-live="polite"></output></div>
{sections}
<section><h2>Left out on purpose</h2><ul class="left">{left}</ul></section>
</main>
<script type="application/json" id="audio">{json.dumps(audio)}</script>
<script>{JS}</script>
"""
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(page)
    print(f"wrote {out} ({out.stat().st_size / 1024 / 1024:.1f} MiB)")


if __name__ == "__main__":
    sfx = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "audio" / "sfx"
    dest = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "build" / "sfx-listen.html"
    old = Path(sys.argv[3]) if len(sys.argv) > 3 else None
    build(sfx, dest, old)
