#!/usr/bin/env python3
"""Mede o deslocamento da cabeça (e de regiões de controle) em relação ao quadro 0.
Uso: python3 -I movimento_cabeca.py <video.mp4>"""
import subprocess
import sys

import numpy as np

W, H = 1920, 1080


def frames(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-vf", "format=gray", "-f", "rawvideo", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, H, W).astype(np.float32)


def shift(a, b):
    h, w = a.shape
    win = np.outer(np.hanning(h), np.hanning(w))
    r = np.fft.fft2((a - a.mean()) * win) * np.conj(np.fft.fft2((b - b.mean()) * win))
    r /= np.abs(r) + 1e-6
    c = np.fft.ifft2(r).real
    iy, ix = np.unravel_index(np.argmax(c), c.shape)

    def sub(cm, c0, cp):
        d = cm - 2 * c0 + cp
        return 0.0 if abs(d) < 1e-9 else 0.5 * (cm - cp) / d
    dy = iy + sub(c[(iy - 1) % h, ix], c[iy, ix], c[(iy + 1) % h, ix])
    dx = ix + sub(c[iy, (ix - 1) % w], c[iy, ix], c[iy, (ix + 1) % w])
    if dy > h / 2: dy -= h
    if dx > w / 2: dx -= w
    return -dx, -dy


REGIONS = {
    "cabeça": (560, 100, 448, 448),      # x, y, w, h (1080p)
    "ombro": (520, 560, 256, 192),
    "mão": (880, 800, 192, 128),
    "poltrona": (260, 380, 192, 256),
}

F = frames(sys.argv[1])
for name, (x, y, w, h) in REGIONS.items():
    ref = F[0][y:y + h, x:x + w]
    s = np.array([shift(ref, f[y:y + h, x:x + w]) for f in F])
    print(f"{name:9s} dx: min {s[:,0].min():6.2f} max {s[:,0].max():6.2f} | dy: min {s[:,1].min():6.2f} max {s[:,1].max():6.2f}")
    if name == "cabeça":
        np.save("cabeca_shift.npy", s)
        print("  por quadro (dx,dy):", " ".join(f"{t}:{a:+.1f},{b:+.1f}" for t, (a, b) in enumerate(s) if t % 6 == 0))
