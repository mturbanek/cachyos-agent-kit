#!/usr/bin/env python3
"""Synthesize the launcher's sounds (no samples, so no licensing to track).

    python3 make-sounds.py [outdir]     # default: next to this script

open.wav       a soft glassy two-note bloom, rising
close.wav      the same falling, shorter and quieter
whoosh-l.wav   swept air for a mode/folder change, travelling right to left
whoosh-r.wav   ... left to right (the way the sliding door moves)

48 kHz, 16-bit stereo; peaks kept low, the QML side sets the final volume.
"""
import os
import sys
import wave

import numpy as np

RATE = 48000


def write(path, left, right):
    st = np.stack([left, right], axis=1)
    st = np.clip(st, -1, 1)
    pcm = (st * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(pcm.tobytes())


def tone(freqs, dur, glide=1.0, decay=9.0, attack=0.004, amp=0.5):
    """Sine partials with a fast attack and exponential decay; glide multiplies
    the pitch from start to end (1.06 = up a semitone)."""
    n = int(dur * RATE)
    t = np.arange(n) / RATE
    bend = glide ** (t / dur)                      # pitch multiplier over time
    env = np.minimum(1, t / attack) * np.exp(-decay * t / dur * 4)
    out = np.zeros(n)
    for f, a in freqs:
        phase = 2 * np.pi * np.cumsum(f * bend) / RATE
        out += a * np.sin(phase)
    out *= env
    fade = int(0.006 * RATE)                       # no click at the end
    out[-fade:] *= np.linspace(1, 0, fade)
    return amp * out / max(1e-9, np.abs(out).max())


def bloom(notes, dur, glide, amp):
    """Two notes a hair apart, the second a little later: a soft 'bloom'."""
    a = tone([(notes[0], 1.0), (notes[0] * 2, 0.18), (notes[0] * 3.01, 0.05)], dur, glide, amp=1)
    b = tone([(notes[1], 1.0), (notes[1] * 2, 0.15)], dur * 0.85, glide, amp=1)
    lag = int(0.045 * RATE)
    out = np.zeros(len(a) + lag)
    out[:len(a)] += a
    out[lag:lag + len(b)] += 0.8 * b
    out = amp * out / np.abs(out).max()
    return out, out.copy()


def whoosh(direction, dur=0.32, amp=0.55, seed=7):
    """Bandpassed noise whose centre sweeps up then down, swelling and fading,
    panned across the stereo field in `direction` (+1 left->right)."""
    n = int(dur * RATE)
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal(n)
    t = np.arange(n) / n
    # centre frequency: 450 Hz -> 2.2 kHz at ~40% -> 900 Hz
    fc = 450 + 1750 * np.sin(np.pi * np.minimum(1, t / 0.8)) ** 1.5
    q = 1.4
    out = np.zeros(n)
    x1 = x2 = y1 = y2 = 0.0
    for i in range(n):                              # time-varying biquad bandpass
        w0 = 2 * np.pi * fc[i] / RATE
        alpha = np.sin(w0) / (2 * q)
        b0, b2 = alpha, -alpha
        a0, a1, a2 = 1 + alpha, -2 * np.cos(w0), 1 - alpha
        x0 = noise[i]
        y0 = (b0 * x0 + b2 * x2 - a1 * y1 - a2 * y2) / a0
        out[i] = y0
        x2, x1, y2, y1 = x1, x0, y1, y0
    env = np.sin(np.pi * np.minimum(1, t / 0.9)) ** 2 * (1 - 0.3 * t)   # swell, then away
    out *= env
    out = amp * out / np.abs(out).max()
    pan = np.clip(0.5 + direction * (t - 0.5) * 1.4, 0, 1)             # 0 left .. 1 right
    return out * np.cos(pan * np.pi / 2), out * np.sin(pan * np.pi / 2)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
    os.makedirs(out, exist_ok=True)
    write(os.path.join(out, "open.wav"), *bloom((880.0, 1318.5), 0.30, 1.03, 0.55))     # A5 + E6, rising
    write(os.path.join(out, "close.wav"), *bloom((1318.5, 987.8), 0.20, 0.96, 0.40))    # E6 + B5, falling
    write(os.path.join(out, "whoosh-r.wav"), *whoosh(+1))
    write(os.path.join(out, "whoosh-l.wav"), *whoosh(-1))


if __name__ == "__main__":
    main()
