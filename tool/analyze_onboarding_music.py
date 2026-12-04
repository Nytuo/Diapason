#!/usr/bin/env python3
"""Precomputes the waveform and spectrum of the setup assistant's music.

Writes assets/audio/onboarding.viz: a header (frame count u32, fps u8, bands u8, peak count u16, little endian),
the waveform peaks (one byte each), then one byte per band per frame. Bands are logarithmic from MIN_HZ to MAX_HZ;
a byte is the band's loudness between DB_FLOOR and DB_CEIL. Needs ffmpeg and numpy.
"""
import pathlib
import struct
import subprocess

import numpy as np

RATE, FPS, BANDS, PEAKS, WINDOW = 44100, 30, 64, 480, 2048
MIN_HZ, MAX_HZ, DB_FLOOR, DB_CEIL = 30.0, 16000.0, -66.0, -14.0

audio = pathlib.Path(__file__).resolve().parent.parent / "assets" / "audio"
raw = subprocess.run(
    ["ffmpeg", "-v", "error", "-i", str(audio / "onboarding.m4a"), "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"],
    check=True,
    capture_output=True,
).stdout
samples = np.frombuffer(raw, dtype="<f4")

peaks = np.array([np.sqrt(np.mean(chunk**2)) for chunk in np.array_split(samples, PEAKS)])
peaks = np.clip(peaks / peaks.max(), 0, 1) ** 1.4

window = np.hanning(WINDOW)
edges = np.geomspace(MIN_HZ, MAX_HZ, BANDS + 1) * WINDOW / RATE
frames = int(len(samples) / RATE * FPS)
padded = np.pad(samples, (WINDOW // 2, WINDOW))
levels = np.zeros((frames, BANDS))
for i in range(frames):
    start = int(i * RATE / FPS)
    magnitudes = np.abs(np.fft.rfft(padded[start : start + WINDOW] * window)) / (WINDOW / 4)
    for band in range(BANDS):
        low = int(edges[band])
        high = max(low + 1, int(edges[band + 1]))
        db = 20 * np.log10(max(magnitudes[low:high].max(), 1e-6))
        levels[i, band] = np.clip((db - DB_FLOOR) / (DB_CEIL - DB_FLOOR), 0, 1)

out = struct.pack("<IBBH", frames, FPS, BANDS, PEAKS)
out += (peaks * 255).astype(np.uint8).tobytes() + (levels * 255).astype(np.uint8).tobytes()
(audio / "onboarding.viz").write_bytes(out)
print(f"{frames} frames, mean level {levels.mean():.2f}, share at ceiling {(levels >= 1).mean():.3f}")
