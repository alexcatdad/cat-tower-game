#!/usr/bin/env python3
"""Synthesize Cat Tower's sound effects with the Python standard library only.

Every sound is built from waveforms, seeded noise, filters and envelopes, layered on a
small mixer and written as a 16-bit WAV. Nothing is recorded and nothing is downloaded,
and the output is byte-identical on every run (each sound seeds its own random generator
from its name).

    python3 tools/sfx.py build [OUT_DIR]     write the WAVs and manifest.json (default audio/sfx)
    python3 tools/sfx.py check [OUT_DIR]     fail when the files differ from a fresh build

The recipes are `just sfx` and `just sfx-check`. docs/AUDIO.md explains the sounds, the
manifest and what synthesis cannot do well.
"""

import argparse
import json
import math
import random
import re
import struct
import sys
import wave
import zlib
from pathlib import Path

SR = 44100
TAU = 2 * math.pi
LEVEL_DEFAULT = 0.7
TARGET_RMS = 0.16  # about -16 dBFS over the audible part, for a sound at LEVEL_DEFAULT
MASTER_LP = 7500  # Hz
PEAK_CAP = 0.89  # about -1 dBFS
ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT / "audio" / "sfx"


def hz(midi: float) -> float:
    return 440.0 * 2 ** ((midi - 69) / 12)


# --- signal building blocks -------------------------------------------------------------


def shape(sig, attack=0.003, decay=None, release=0.008):
    """Linear attack, exponential decay (time constant `decay`), short linear release."""
    n = len(sig)
    a = max(1, int(attack * SR))
    r = max(1, int(release * SR))
    out = []
    for i, x in enumerate(sig):
        v = math.exp(-i / SR / decay) if decay else 1.0
        if i < a:
            v *= i / a
        if i >= n - r:
            v *= (n - i) / r
        out.append(x * v)
    return out


def _sine(p):
    return math.sin(p)


def _tri(p):
    return (2 / math.pi) * math.asin(math.sin(p))


def _square(p):
    # Three partials: a rounded, toy-horn square instead of a harsh digital one.
    return (4 / math.pi) * (math.sin(p) + math.sin(3 * p) / 3 + math.sin(5 * p) / 5) * 0.7


def _saw(p):
    return (2 / math.pi) * sum(math.sin(k * p) / k for k in range(1, 7))


WAVES = {"sine": _sine, "tri": _tri, "square": _square, "saw": _saw}


def tone(freq, dur, wave="sine", end=None, vib=None, attack=0.003, decay=None, release=0.01):
    """One oscillator. `end` glides the pitch exponentially, `vib` is (rate Hz, depth)."""
    n = int(dur * SR)
    fn = WAVES[wave]
    ph = 0.0
    out = []
    for i in range(n):
        f = freq if end is None else freq * (end / freq) ** (i / n)
        if vib:
            f *= 1 + vib[1] * math.sin(TAU * vib[0] * i / SR)
        ph += TAU * f / SR
        out.append(fn(ph))
    return shape(out, attack, decay if decay else dur / 3, release)


def noise(rng, dur):
    return [rng.uniform(-1, 1) for _ in range(int(dur * SR))]


def svf(sig, cutoff, q=0.7, mode="lp", end=None):
    """State-variable filter; `end` sweeps the cutoff exponentially across the signal."""
    low = band = 0.0
    damp = 1 / q
    n = len(sig)
    out = []
    for i, x in enumerate(sig):
        fc = cutoff if end is None else cutoff * (end / cutoff) ** (i / n)
        f = 2 * math.sin(math.pi * min(fc, SR / 6) / SR)
        low += f * band
        high = x - low - damp * band
        band += f * high
        out.append(low if mode == "lp" else band if mode == "bp" else high)
    return out


def pluck(rng, freq, dur, damp=0.996, bright=0.5):
    """Karplus-Strong plucked string: the twang of a slingshot or a rubber band."""
    period = max(2, int(SR / freq))
    buf = [rng.uniform(-1, 1) for _ in range(period)]
    # Pre-smooth the burst so a lower `bright` gives a duller, woollier pluck.
    for _ in range(int((1 - bright) * 6)):
        buf = [0.5 * (buf[i] + buf[i - 1]) for i in range(period)]
    out = []
    for i in range(int(dur * SR)):
        j = i % period
        nxt = buf[(j + 1) % period]
        buf[j] = damp * 0.5 * (buf[j] + nxt)
        out.append(buf[j])
    return shape(out, 0.001, None, 0.02)


def chime(freq, dur, bright=1.0):
    """Music-box bell: a few inharmonic partials, the upper ones dying faster."""
    parts = ((1.0, 1.0, 1.0), (2.76, 0.35 * bright, 0.55), (5.4, 0.15 * bright, 0.3))
    n = int(dur * SR)
    out = [0.0] * n
    for ratio, amp, life in parts:
        f = freq * ratio
        if f > 14000:
            continue
        d = tone(f, dur, "sine", attack=0.001, decay=dur * 0.3 * life)
        for i in range(n):
            out[i] += amp * d[i]
    return out


def thump(freq, end, dur, decay=0.06):
    """A felt-covered drum hit: a sine that falls fast in pitch."""
    return tone(freq, dur, "sine", end=end, attack=0.001, decay=decay)


def room(sig, wet=0.2, tail=0.5):
    """Cheap comb-filter reverb for chimes and fanfares."""
    n = len(sig) + int(tail * SR)
    dry = list(sig) + [0.0] * (n - len(sig))
    acc = [0.0] * n
    for delay, fb in ((1116, 0.76), (1188, 0.74), (1277, 0.72), (1356, 0.70)):
        y = [0.0] * n
        for i in range(n):
            y[i] = dry[i] + (fb * y[i - delay] if i >= delay else 0.0)
        for i in range(n):
            acc[i] += y[i] * 0.25
    return [d + wet * a * 0.25 for d, a in zip(dry, acc)]


# Soft, toy-like voices: kalimba and pizzicato plinks, cushion thumps, bloops and rubber squeaks.


def kalimba(freq, dur=0.5):
    """Plucked tine: a round fundamental, a quiet bright partial and a faint felt tap."""
    body = tone(freq, dur, "sine", attack=0.004, decay=dur * 0.3)
    tine = tone(freq * 5.9, dur * 0.4, "sine", attack=0.002, decay=dur * 0.06)
    out = list(body)
    for i, x in enumerate(tine):
        out[i] += 0.16 * x
    return out


def pizz(freq, dur=0.3):
    """Pizzicato: a warm sine with a quiet octave that fades quickly."""
    a = tone(freq, dur, "sine", attack=0.004, decay=dur * 0.25)
    b = tone(freq * 2, dur, "sine", attack=0.003, decay=dur * 0.08)
    return [x + 0.3 * y for x, y in zip(a, b)]


def bloop(f0, f1, dur, vib=None):
    """A round bubbly pop: sine gliding from f0 to f1 with a soft attack."""
    return tone(f0, dur, "sine", end=f1, vib=vib, attack=0.006, decay=dur * 0.4)


def squeak(f0, f1, dur):
    """Rubber-toy squeak: gliding sine, a little vibrato and a hint of octave."""
    a = tone(f0, dur, "sine", end=f1, vib=(24, 0.035), attack=0.006, decay=dur * 0.5)
    b = tone(f0 * 2, dur, "sine", end=f1 * 2, vib=(24, 0.035), attack=0.006, decay=dur * 0.4)
    return [x + 0.18 * y for x, y in zip(a, b)]


def cushion(f0, f1, dur, decay=0.08):
    """A cushion thump: slow-ish attack, deep sine, no click."""
    return tone(f0, dur, "sine", end=f1, attack=0.011, decay=decay)


def puff(rng, dur, cutoff=700, end=None):
    """A soft breath of air: low-passed noise swelling in and fading out."""
    return svf(shape(noise(rng, dur), dur * 0.25, dur * 0.35), cutoff, 0.6, "lp", end=end)


def smooth(sig, cutoff):
    """Two cascaded one-pole low-passes: a gentle, always-stable roll-off."""
    a = 1 - math.exp(-TAU * cutoff / SR)
    for _ in range(2):
        y = 0.0
        out = []
        for x in sig:
            y += a * (x - y)
            out.append(y)
        sig = out
    return sig


def mellow(sig, cutoff=3500):
    return svf(sig, cutoff, 0.6, "lp")


class Mix:
    """Sums mono signals at time offsets, with equal-power panning. Mono unless panned."""

    def __init__(self):
        self.left: list[float] = []
        self.right: list[float] = []
        self.panned = False

    def add(self, sig, at=0.0, gain=1.0, pan=0.0):
        start = int(at * SR)
        need = start + len(sig)
        if need > len(self.left):
            self.left += [0.0] * (need - len(self.left))
            self.right += [0.0] * (need - len(self.right))
        if pan:
            self.panned = True
        ang = (pan + 1) * math.pi / 4
        gl, gr = math.cos(ang) * gain * math.sqrt(2), math.sin(ang) * gain * math.sqrt(2)
        for i, x in enumerate(sig):
            self.left[start + i] += x * gl
            self.right[start + i] += x * gr
        return self


# --- the sounds -------------------------------------------------------------------------

SOUNDS: dict[str, dict] = {}


def sound(name, event, note, level=LEVEL_DEFAULT, group="game"):
    def register(fn):
        SOUNDS[name] = {
            "fn": fn,
            "event": event,
            "note": note,
            "level": level,
            "group": group,
        }
        return fn

    return register


# UI -----------------------------------------------------------------------------------


@sound("ui_click", "ui:click", "A tiny bubble pop when a button is pressed.", 0.45, "UI")
def ui_click(rng):
    return Mix().add(bloop(820, 560, 0.08))


@sound(
    "ui_hover", "ui:hover", "A faint kalimba plink as the cursor moves onto a control.", 0.25, "UI"
)
def ui_hover(rng):
    return Mix().add(kalimba(hz(96), 0.14))


@sound("ui_confirm", "ui:confirm", "Two kalimba notes going up: yes, done.", 0.55, "UI")
def ui_confirm(rng):
    m = Mix()
    m.add(kalimba(hz(76), 0.4))
    m.add(kalimba(hz(83), 0.55), at=0.1)
    return Mix().add(room(m.left, 0.15, 0.3))


@sound("ui_back", "ui:back", "A small falling bloop for cancel and back.", 0.4, "UI")
def ui_back(rng):
    return Mix().add(bloop(640, 400, 0.11))


@sound("ui_error", "ui:error", "A gentle two-step 'uh-oh' of soft falling bloops.", 0.5, "UI")
def ui_error(rng):
    m = Mix()
    m.add(bloop(440, 330, 0.12))
    m.add(bloop(370, 260, 0.16), at=0.13)
    return m


# Economy ------------------------------------------------------------------------------


@sound(
    "fish_gained",
    "wave_earned,dustball_reward,surplus_sold",
    "Two kalimba plinks and a happy pop: fish in the tin.",
    0.6,
    "Economy",
)
def fish_gained(rng):
    m = Mix()
    m.add(kalimba(hz(84), 0.3))
    m.add(kalimba(hz(91), 0.4), at=0.07)
    m.add(bloop(500, 1100, 0.08), at=0.07, gain=0.3)
    return m


@sound(
    "fish_spent",
    "buy,placed,upgrade,production_upgraded",
    "Two soft pizzicato plucks stepping down.",
    0.5,
    "Economy",
)
def fish_spent(rng):
    m = Mix()
    m.add(pizz(hz(79), 0.2))
    m.add(pizz(hz(72), 0.28), at=0.08)
    return m


@sound(
    "fish_stolen",
    "fish_stolen",
    "A rubber-toy 'eek' sliding down: the squirrel got the fish.",
    0.6,
    "Economy",
)
def fish_stolen(rng):
    m = Mix()
    m.add(squeak(1000, 420, 0.34))
    m.add(bloop(300, 180, 0.12), at=0.3, gain=0.4)
    return m


# Build and move -----------------------------------------------------------------------


@sound(
    "place",
    "placed,platform_built,crew_assigned",
    "A cushion plop and a tiny kalimba note: something set down.",
    0.8,
    "Build",
)
def place(rng):
    m = Mix()
    m.add(cushion(150, 78, 0.24, 0.07))
    m.add(kalimba(hz(67), 0.25), at=0.01, gain=0.35)
    m.add(puff(rng, 0.1, 500), gain=0.3)
    return m


@sound(
    "upgrade",
    "upgrade,production_upgraded,storage_upgraded,storage_expanded",
    "Four rising kalimba notes with a music-box sparkle on top.",
    0.65,
    "Build",
)
def upgrade(rng):
    m = Mix()
    for i, midi in enumerate((72, 76, 79, 84)):
        m.add(kalimba(hz(midi), 0.5), at=i * 0.075)
    m.add(chime(hz(96), 0.7, 0.6), at=0.26, gain=0.35)
    return Mix().add(room(m.left, 0.2, 0.45))


@sound(
    "demolish",
    "demolish",
    "A cardboard flop, soft paper crinkles and a puff of dust.",
    0.8,
    "Build",
)
def demolish(rng):
    m = Mix()
    m.add(cushion(120, 55, 0.3, 0.1))
    for _ in range(7):
        crinkle = svf(shape(noise(rng, 0.03), 0.004, 0.01), rng.uniform(1100, 2000), 1.2, "bp")
        m.add(
            crinkle,
            at=rng.uniform(0.03, 0.25),
            gain=rng.uniform(0.2, 0.5),
            pan=rng.uniform(-0.4, 0.4),
        )
    m.add(puff(rng, 0.4, 900, 250), gain=0.6)
    return m


@sound(
    "pack_up",
    "packed_up,relocate",
    "A soft fabric swish and two small plinks: folded up to move.",
    0.65,
    "Build",
)
def pack_up(rng):
    m = Mix()
    m.add(puff(rng, 0.24, 1400, 500), gain=0.6)
    m.add(kalimba(hz(64), 0.2), at=0.2)
    m.add(kalimba(hz(60), 0.25), at=0.27)
    return m


@sound(
    "kitten_steps",
    "crew_moved,crew_released",
    "Tiny pitter-patter of paws, alternating left and right.",
    0.5,
    "Crew",
)
def kitten_steps(rng):
    m = Mix()
    for i in range(6):
        pan = -0.5 if i % 2 == 0 else 0.5
        m.add(cushion(300 + rng.uniform(-30, 30), 200, 0.06, 0.02), at=i * 0.085, pan=pan)
    return m


# Waves --------------------------------------------------------------------------------


@sound(
    "wave_start",
    "phase:COMBAT",
    "A toy ocarina call over kalimba notes: two short, one held.",
    0.65,
    "Waves",
)
def wave_start(rng):
    m = Mix()
    for at, midi, dur in ((0.0, 67, 0.15), (0.18, 67, 0.15), (0.36, 72, 0.6)):
        m.add(kalimba(hz(midi), dur + 0.3), at=at)
        flute = tone(
            hz(midi + 12), dur, "sine", vib=(5, 0.012), attack=0.03, decay=dur * 0.8, release=0.08
        )
        m.add(flute, at=at, gain=0.35)
    return Mix().add(room(m.left, 0.2, 0.4))


@sound("wave_end", "wave_ended", "A rising music-box arpeggio: the wave is cleared.", 0.65, "Waves")
def wave_end(rng):
    m = Mix()
    for i, midi in enumerate((72, 76, 79, 84, 88)):
        m.add(chime(hz(midi), 0.8, 0.6), at=i * 0.1)
        m.add(kalimba(hz(midi - 12), 0.5), at=i * 0.1, gain=0.3)
    return Mix().add(room(m.left, 0.25, 0.6))


@sound(
    "boss_wave",
    "boss_takes_part",
    "A slow cushiony bump-bump and a low tummy-rumble wobble: something big is coming.",
    0.8,
    "Waves",
)
def boss_wave(rng):
    m = Mix()
    m.add(cushion(100, 48, 0.6, 0.16))
    m.add(cushion(90, 42, 0.8, 0.2), at=0.4)
    rumble = tone(52, 1.1, "sine", vib=(5, 0.09), attack=0.4, decay=None, release=0.4)
    m.add(rumble, gain=0.5)
    m.add(kalimba(hz(51), 1.0), at=0.8, gain=0.4)
    return m


@sound("victory", "boss_destroyed", "A music-box and kalimba fanfare for winning.", 0.7, "Waves")
def victory(rng):
    m = Mix()
    tune = ((72, 0.0), (72, 0.14), (72, 0.28), (76, 0.42), (79, 0.62), (84, 0.86))
    for midi, at in tune:
        m.add(chime(hz(midi), 0.7 if at < 0.8 else 1.6, 0.6), at=at)
        m.add(kalimba(hz(midi - 12), 0.5), at=at, gain=0.35)
    for midi in (72, 76, 79):
        m.add(chime(hz(midi - 12), 1.5, 0.5), at=0.86, gain=0.5)
    return Mix().add(room(m.left, 0.28, 0.8))


@sound(
    "defeat", "run_lost", "Four slow falling notes like a sleepy toy winding down.", 0.55, "Waves"
)
def defeat(rng):
    m = Mix()
    for i, midi in enumerate((76, 74, 71, 67)):
        m.add(
            tone(
                hz(midi), 0.7, "sine", end=hz(midi) * 0.97, vib=(4, 0.015), attack=0.03, decay=0.35
            ),
            at=i * 0.32,
        )
        m.add(kalimba(hz(midi + 12), 0.5), at=i * 0.32, gain=0.3)
    return Mix().add(room(m.left, 0.25, 0.7))


# Combat -------------------------------------------------------------------------------


@sound("cannon_fire", "shot:cannon", "A cork-pop 'fwup' and a puff of yarn fluff.", 0.8, "Combat")
def cannon_fire(rng):
    m = Mix()
    m.add(tone(240, 0.16, "sine", end=620, attack=0.008, decay=0.04))
    m.add(puff(rng, 0.18, 1100, 400), at=0.01, gain=0.5)
    m.add(kalimba(hz(60), 0.2), at=0.02, gain=0.3)
    return m


@sound(
    "sling_fire",
    "shot:sling",
    "A springy boing with a pizzicato twang: the slingshot lets go.",
    0.7,
    "Combat",
)
def sling_fire(rng):
    m = Mix()
    m.add(tone(620, 0.3, "sine", end=300, vib=(15, 0.12), attack=0.006, decay=0.12))
    m.add(pizz(hz(72), 0.3), gain=0.6)
    return m


@sound(
    "ballista_fire",
    "shot:ballista",
    "A deep rubber-band 'twoing' and a soft thump for the big yarn bolt.",
    0.8,
    "Combat",
)
def ballista_fire(rng):
    m = Mix()
    m.add(pizz(hz(43), 0.6))
    m.add(tone(210, 0.35, "sine", end=130, vib=(11, 0.18), attack=0.008, decay=0.14), gain=0.6)
    m.add(cushion(120, 65, 0.2, 0.06), at=0.02, gain=0.6)
    return m


def _hit(rng, base):
    m = Mix()
    f = base * rng.uniform(0.95, 1.05)
    m.add(cushion(f, f * 0.6, 0.16, 0.04))
    m.add(bloop(f * 3, f * 2, 0.06), gain=0.2)
    return m


@sound(
    "hit_a",
    "shot,pierce_damage",
    "A soft cushion bonk when a shot lands. Three variants so hits do not repeat.",
    0.65,
    "Combat",
)
def hit_a(rng):
    return _hit(rng, 240)


@sound("hit_b", "shot,pierce_damage", "Hit variant two, a little lower.", 0.65, "Combat")
def hit_b(rng):
    return _hit(rng, 200)


@sound("hit_c", "shot,pierce_damage", "Hit variant three, a little higher.", 0.65, "Combat")
def hit_c(rng):
    return _hit(rng, 285)


@sound(
    "enemy_down",
    "enemy_removed",
    "A bubble pop and a little twinkle: the mob is beaten and poofs away.",
    0.7,
    "Combat",
)
def enemy_down(rng):
    m = Mix()
    m.add(bloop(420, 1200, 0.09))
    m.add(puff(rng, 0.2, 1500, 500), at=0.04, gain=0.4)
    m.add(kalimba(hz(91), 0.3), at=0.07, gain=0.35)
    return m


@sound(
    "splash_burst",
    "splash_damage,area_damage",
    "A fluffy burst with three little bubble pops.",
    0.7,
    "Combat",
)
def splash_burst(rng):
    m = Mix()
    m.add(cushion(150, 70, 0.22, 0.06), gain=0.7)
    m.add(puff(rng, 0.3, 1200, 400), gain=0.6)
    for i in range(3):
        f = rng.uniform(500, 900)
        m.add(bloop(f, f * 1.7, 0.06), at=0.06 + i * 0.05, gain=0.25, pan=rng.uniform(-0.5, 0.5))
    return m


@sound(
    "mine_blast",
    "area_damage:mine",
    "A big pillowy 'whump' and a falling sprinkle of kalimba notes.",
    0.85,
    "Combat",
)
def mine_blast(rng):
    m = Mix()
    m.add(cushion(100, 40, 0.6, 0.17))
    m.add(puff(rng, 0.5, 700, 200), gain=0.8)
    for i, midi in enumerate((88, 84, 79, 76)):
        m.add(kalimba(hz(midi), 0.4), at=0.08 + i * 0.07, gain=0.25, pan=rng.uniform(-0.5, 0.5))
    return m


@sound(
    "bouncer_swipe",
    "bouncer_swipe",
    "A soft pillow whoosh and a pat for the cushion bouncer.",
    0.65,
    "Combat",
)
def bouncer_swipe(rng):
    m = Mix()
    m.add(puff(rng, 0.22, 1000, 1800), gain=0.7)
    m.add(cushion(190, 105, 0.14, 0.04), at=0.12, gain=0.8)
    return m


@sound(
    "enemy_arrived",
    "enemy_arrived",
    "Two quick rubber squeaks: something reached the Nap Spot.",
    0.6,
    "Combat",
)
def enemy_arrived(rng):
    m = Mix()
    m.add(squeak(1100, 1600, 0.1))
    m.add(squeak(1300, 1900, 0.12), at=0.13)
    return m


@sound(
    "mouse_wind_up",
    "enemy_spawned:mouse",
    "A soft clockwork ratchet that speeds up: a wind-up mouse starts rolling.",
    0.5,
    "Combat",
)
def mouse_wind_up(rng):
    m = Mix()
    t, gap = 0.0, 0.07
    while t < 0.55:
        tick = svf(shape(noise(rng, 0.014), 0.001, 0.004), 1700, 1.5, "bp")
        m.add(mellow(tick, 2600), at=t, gain=0.8)
        t += gap
        gap = max(0.024, gap * 0.9)
    m.add(tone(700, 0.55, "sine", end=1200, attack=0.1, decay=0.4), gain=0.1)
    return m


@sound(
    "lure_triggered",
    "lure_triggered",
    "A burst of tiny bells for the feather lure.",
    0.55,
    "Combat",
)
def lure_triggered(rng):
    m = Mix()
    for i in range(5):
        midi = rng.choice((84, 88, 91, 93, 96))
        m.add(
            chime(hz(midi), 0.4, 0.5),
            at=i * 0.05 + rng.uniform(0, 0.02),
            pan=rng.uniform(-0.5, 0.5),
            gain=0.6,
        )
    return Mix().add(room(m.left, 0.15, 0.3))


@sound(
    "spring_paw",
    "enemy_flung,enemy_scared",
    "A big springy boing from the spring paw.",
    0.75,
    "Combat",
)
def spring_paw(rng):
    m = Mix()
    m.add(tone(190, 0.6, "sine", end=250, vib=(11, 0.35), attack=0.006, decay=0.28))
    m.add(tone(380, 0.6, "sine", end=500, vib=(11, 0.35), attack=0.006, decay=0.2), gain=0.25)
    m.add(cushion(180, 90, 0.12, 0.04), gain=0.4)
    return m


@sound(
    "shelf_dropped",
    "shelf_dropped",
    "A heavy cushion thud, then loose toys tinkling down.",
    0.8,
    "Combat",
)
def shelf_dropped(rng):
    m = Mix()
    m.add(cushion(110, 48, 0.4, 0.11))
    for i in range(6):
        midi = rng.choice((72, 76, 79, 81, 84))
        m.add(
            kalimba(hz(midi), 0.25),
            at=0.12 + i * 0.05 + rng.uniform(0, 0.02),
            gain=rng.uniform(0.25, 0.5),
            pan=rng.uniform(-0.6, 0.6),
        )
    return m


@sound(
    "boss_bump",
    "boss_contact",
    "A slow heavy cushion bump with a low 'mrrf' wobble.",
    0.85,
    "Combat",
)
def boss_bump(rng):
    m = Mix()
    m.add(cushion(85, 34, 0.75, 0.22))
    m.add(puff(rng, 0.5, 350), gain=0.5)
    m.add(tone(46, 0.5, "sine", vib=(20, 0.2), attack=0.06, decay=0.2), at=0.05, gain=0.4)
    return m


@sound(
    "laser_chase",
    "laser_chase_started",
    "Two playful bleeps: the laser pointer dot appears.",
    0.5,
    "Combat",
)
def laser_chase(rng):
    m = Mix()
    m.add(bloop(1900, 2300, 0.07))
    m.add(bloop(2300, 2900, 0.09), at=0.1)
    return m


# Crew and buffs -----------------------------------------------------------------------


@sound(
    "kitten_recruited",
    "kitten_recruited,specialist_trained",
    "A happy two-note chirp for a new kitten.",
    0.6,
    "Crew",
)
def kitten_recruited(rng):
    m = Mix()
    m.add(bloop(900, 1500, 0.12, vib=(14, 0.025)))
    m.add(bloop(1100, 1800, 0.16, vib=(14, 0.025)), at=0.14)
    m.add(kalimba(hz(91), 0.4), at=0.14, gain=0.25)
    return m


@sound(
    "level_up",
    "kitten_promoted",
    "A quick kalimba sparkle run that lands on a small chord.",
    0.7,
    "Crew",
)
def level_up(rng):
    m = Mix()
    for i, midi in enumerate((72, 74, 76, 79, 81, 84)):
        m.add(kalimba(hz(midi), 0.45), at=i * 0.06)
    for midi in (72, 79, 84):
        m.add(chime(hz(midi), 0.9, 0.6), at=0.38, gain=0.5)
    return Mix().add(room(m.left, 0.22, 0.5))


@sound(
    "specialist_joined",
    "specialist_joined,final_specialist",
    "A short music-box rise for a new specialist.",
    0.7,
    "Crew",
)
def specialist_joined(rng):
    m = Mix()
    for i, midi in enumerate((67, 72, 76, 79)):
        m.add(chime(hz(midi), 0.9, 0.6), at=i * 0.11)
        m.add(kalimba(hz(midi - 12), 0.5), at=i * 0.11, gain=0.3)
    for midi in (72, 76, 79, 84):
        m.add(chime(hz(midi), 1.3, 0.6), at=0.5, gain=0.45)
    return Mix().add(room(m.left, 0.25, 0.7))


@sound("kitten_injured", "kitten_injured", "A short startled rubber squeak.", 0.55, "Crew")
def kitten_injured(rng):
    return Mix().add(squeak(1500, 800, 0.16))


@sound(
    "comfort_low",
    "comfort_low",
    "Two gentle alternating kalimba notes: a soft nudge, not an alarm.",
    0.5,
    "Crew",
)
def comfort_low(rng):
    m = Mix()
    for at, midi in ((0.0, 76), (0.24, 72), (0.48, 76)):
        m.add(kalimba(hz(midi), 0.3), at=at)
    return m


@sound(
    "comfort_restored",
    "comfort_restored,comfort_milestone",
    "A warm rising music-box pair.",
    0.55,
    "Crew",
)
def comfort_restored(rng):
    m = Mix()
    m.add(chime(hz(72), 0.9, 0.6))
    m.add(chime(hz(79), 1.1, 0.6), at=0.16)
    m.add(kalimba(hz(60), 0.8), gain=0.3)
    return Mix().add(room(m.left, 0.25, 0.5))


@sound(
    "buff_started",
    "buff_started,buff_stacked",
    "A sushi sparkle: quick high plinks over a warm low tone.",
    0.6,
    "Crew",
)
def buff_started(rng):
    m = Mix()
    m.add(tone(hz(60), 0.45, "sine", attack=0.05, decay=0.2), gain=0.4)
    for i in range(6):
        midi = rng.choice((84, 86, 88, 91, 93))
        m.add(kalimba(hz(midi), 0.35), at=0.03 + i * 0.045, pan=rng.uniform(-0.5, 0.5), gain=0.5)
    return m


@sound(
    "buff_ended",
    "buff_ended",
    "Two soft falling pizzicato plucks as a buff wears off.",
    0.4,
    "Crew",
)
def buff_ended(rng):
    m = Mix()
    m.add(pizz(hz(79), 0.18))
    m.add(pizz(hz(72), 0.22), at=0.09)
    return m


@sound(
    "shop_refresh",
    "shop_refreshed,shop_stocked",
    "Little cards flicking over and a few plinks, like a shelf being restocked.",
    0.5,
    "Economy",
)
def shop_refresh(rng):
    m = Mix()
    for i in range(7):
        flick = svf(shape(noise(rng, 0.02), 0.002, 0.005), 2200 + rng.uniform(-300, 400), 1.2, "bp")
        m.add(flick, at=i * 0.045, gain=rng.uniform(0.4, 0.8), pan=rng.uniform(-0.4, 0.4))
    m.add(kalimba(hz(88), 0.3), at=0.3, gain=0.3)
    return m


@sound(
    "delivery",
    "delivered,delivery_filled_storage",
    "Two soft knocks and a little shop-door bell: a delivery has arrived.",
    0.6,
    "Economy",
)
def delivery(rng):
    m = Mix()
    for t in (0.0, 0.15):
        m.add(cushion(300, 200, 0.1, 0.03), at=t)
    m.add(chime(hz(88), 0.8, 0.6), at=0.38)
    m.add(chime(hz(93), 0.8, 0.6), at=0.44, gain=0.7)
    return m


# Things synthesis does badly, kept out on purpose.
LEFT_OUT = [
    (
        "Vacuum roar and engine",
        "Needs dense, evolving broadband texture with real machine character. Noise plus filters sounds like a hair dryer in a bad way. Better from a recording or a purpose-built model.",
    ),
    (
        "Meows, chirps with words, purrs",
        "Animal vocals depend on formant movement that is very hard to fake. The kitten chirp here is a toy blip on purpose, not a meow.",
    ),
    (
        "Music and ambience",
        "Melodies, harmony and a lived-in room tone are composition problems. Synthesis can play notes but cannot write a tune that sounds good.",
    ),
    ("Speech and narration", "Out of reach without a model."),
]


# --- rendering and analysis -------------------------------------------------------------


def render(name):
    spec = SOUNDS[name]
    rng = random.Random(zlib.crc32(name.encode()))
    out = spec["fn"](rng)
    if not isinstance(out, Mix):
        raise TypeError(name)
    # A gentle master low-pass keeps everything round and toy-like.
    left = smooth(out.left, MASTER_LP)
    right = smooth(out.right, MASTER_LP) if out.panned else list(left)
    n = len(left)
    # Fade the last few milliseconds and trim DC so no sound ends or starts on a click.
    for sig in (left, right):
        dc = sum(sig) / n
        for i in range(n):
            sig[i] -= dc
        fade = min(n, int(0.008 * SR))
        for i in range(fade):
            sig[n - 1 - i] *= i / fade
        for i in range(min(n, int(0.003 * SR))):
            sig[i] *= i / (0.003 * SR)
    peak = max(max(abs(x) for x in left), max(abs(x) for x in right)) or 1.0
    mono = [(a + b) / 2 for a, b in zip(left, right)]
    loud = [x for x in mono if abs(x) > 0.02 * peak] or mono
    rms = math.sqrt(sum(x * x for x in loud) / len(loud)) or 1.0
    # Match loudness across the set: aim for an RMS that follows `level` (a UI tick is
    # quieter than a mine blast), but never let the peak pass PEAK_CAP.
    scale = min(PEAK_CAP / peak, TARGET_RMS * spec["level"] / LEVEL_DEFAULT / rms)
    left = [x * scale for x in left]
    right = [x * scale for x in right]
    return left, right, out.panned


def to_wav(left, right, panned) -> bytes:
    import io

    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(2 if panned else 1)
        w.setsampwidth(2)
        w.setframerate(SR)
        frames = bytearray()
        for i, x in enumerate(left):
            frames += struct.pack("<h", int(max(-1.0, min(1.0, x)) * 32767))
            if panned:
                frames += struct.pack("<h", int(max(-1.0, min(1.0, right[i])) * 32767))
        w.writeframes(bytes(frames))
    return buf.getvalue()


def _db(x: float) -> float:
    return round(20 * math.log10(max(x, 1e-9)), 1)


def _goertzel_power(sig, freq):
    w = TAU * freq / SR
    coeff = 2 * math.cos(w)
    s1 = s2 = 0.0
    for x in sig:
        s1, s2 = x + coeff * s1 - s2, s1
    return max(s2 * s2 + s1 * s1 - coeff * s1 * s2, 0.0)


def analyze(left, right, panned) -> dict:
    mono = [(a + b) / 2 for a, b in zip(left, right)] if panned else list(left)
    n = len(mono)
    peak = max(max(abs(x) for x in left), max(abs(x) for x in right))
    rms = math.sqrt(sum(x * x for x in mono) / n)
    # Loudness over the part that actually carries sound, so a long quiet tail does not hide a loud hit.
    active = [x for x in mono if abs(x) > 0.02 * peak] or mono
    active_rms = math.sqrt(sum(x * x for x in active) / len(active))
    ends = 0.002
    centroid_num = centroid_den = 0.0
    freqs = [125 * 2 ** (k / 2) for k in range(13)]  # 125 Hz .. 8 kHz in half-octave steps
    win = int(0.2 * SR)
    starts = sorted({0, max(0, n // 2 - win // 2), max(0, n - win)})
    bands = []
    for f in freqs:
        p = sum(_goertzel_power(mono[s : s + win], f) for s in starts)
        bands.append(p)
        centroid_num += p * f
        centroid_den += p
    top = max(bands) or 1.0
    return {
        "duration_s": round(n / SR, 3),
        "peak_dbfs": _db(peak),
        "rms_dbfs": _db(rms),
        "active_rms_dbfs": _db(active_rms),
        "dc_offset": round(sum(mono) / n, 6),
        "clipped_samples": sum(1 for x in left if abs(x) >= 0.999),
        "start_abs": round(abs(mono[0]), 5),
        "end_abs": round(abs(mono[-1]), 5),
        "start_click_ok": abs(mono[0]) < ends,
        "end_click_ok": abs(mono[-1]) < ends,
        "spectral_centroid_hz": round(centroid_num / centroid_den) if centroid_den else 0,
        "band_hz": [round(f) for f in freqs],
        "band_db": [_db(math.sqrt(p / top)) for p in bands],
        "channels": 2 if panned else 1,
    }


def _binding(spec: str) -> dict:
    """`ui:click` is a UI action; `code` or `code:detail` are sim event codes from docs/EVENTS.md."""
    if spec.startswith("ui:"):
        return {"ui_action": spec[3:], "events": []}
    events = []
    for part in spec.split(","):
        code, _, detail = part.partition(":")
        events.append({"code": code, **({"detail": detail} if detail else {})})
    return {"ui_action": None, "events": events}


def event_codes() -> set[str]:
    text = (ROOT / "docs" / "EVENTS.md").read_text()
    return set(re.findall(r"^\| `([a-z_]+)`", text, flags=re.MULTILINE))


def build_all():
    files, manifest = {}, []
    known = event_codes()
    for name, spec in SOUNDS.items():
        unknown = [e["code"] for e in _binding(spec["event"])["events"] if e["code"] not in known]
        if unknown:
            raise SystemExit(f"{name}: event codes not in docs/EVENTS.md: {', '.join(unknown)}")
        left, right, panned = render(name)
        files[f"{name}.wav"] = to_wav(left, right, panned)
        manifest.append(
            {
                "name": name,
                "file": f"{name}.wav",
                "group": spec["group"],
                **_binding(spec["event"]),
                "note": spec["note"],
                **analyze(left, right, panned),
            }
        )
    doc = {
        "sample_rate": SR,
        "bit_depth": 16,
        "sounds": manifest,
        "left_out": [{"sound": s, "why": w} for s, w in LEFT_OUT],
    }
    files["manifest.json"] = (json.dumps(doc, indent=1) + "\n").encode()
    return files


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("command", choices=("build", "check"))
    ap.add_argument("out", nargs="?", default=str(DEFAULT_OUT))
    args = ap.parse_args(argv)
    out = Path(args.out)
    files = build_all()
    if args.command == "build":
        out.mkdir(parents=True, exist_ok=True)
        for old in out.glob("*.wav"):
            if old.name not in files:
                old.unlink()
        for name, data in files.items():
            (out / name).write_bytes(data)
        total = sum(len(d) for n, d in files.items() if n.endswith(".wav"))
        print(f"wrote {len(SOUNDS)} sounds ({total / 1024:.0f} KiB) to {out}")
        return 0
    stale = [n for n, d in files.items() if not (out / n).is_file() or (out / n).read_bytes() != d]
    stale += [p.name for p in out.glob("*.wav") if p.name not in files]
    if stale:
        print("out of date, run `just sfx`:", ", ".join(sorted(stale)), file=sys.stderr)
        return 1
    print(f"{len(SOUNDS)} sounds up to date")
    return 0


if __name__ == "__main__":
    sys.exit(main())
