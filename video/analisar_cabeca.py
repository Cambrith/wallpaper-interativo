#!/usr/bin/env python3
"""
Escolhe o quadro-base mais limpo da cabeça e encontra os quadros de piscada.

- quadro-base: o mais próximo da mediana temporal da cabeça (o "típico", sem deformação),
  entre os quadros de olho aberto;
- piscada: quadros em que o miolo do olho foge muito da mediana.

Uso: python3 -I analisar_cabeca.py <video.mp4>   (imprime JSON)
"""
import json
import subprocess
import sys

import numpy as np

W, H = 1920, 1080
HEAD = (480, 40, 600, 600)        # x, y, w, h — cabelo, rosto, óculos e gola
EYE_CORE = (612, 258, 64, 34)     # miolo do olho da frente (pálpebra)


def gray_roi(path, roi):
    x, y, w, h = roi
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-vf", f"crop={w}:{h}:{x}:{y},format=gray",
                          "-f", "rawvideo", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, h, w).astype(np.float32)


v = sys.argv[1]
head = gray_roi(v, HEAD)
n = len(head)
med = np.median(head, axis=0)
dist = np.abs(head - med).mean(axis=(1, 2))

ex, ey, ew, eh = EYE_CORE
hx, hy = HEAD[0], HEAD[1]
eye = head[:, ey - hy:ey - hy + eh, ex - hx:ex - hx + ew]
eye_med = np.median(eye, axis=0)
eye_dev = np.abs(eye - eye_med).mean(axis=(1, 2))
thr = float(np.median(eye_dev) * 3 + 2)
blink = [int(t) for t in np.where(eye_dev > thr)[0]]

# agrupa piscadas em intervalos
groups = []
for t in blink:
    if groups and t - groups[-1][-1] <= 2:
        groups[-1].append(t)
    else:
        groups.append([t])

open_frames = [t for t in range(n) if eye_dev[t] <= thr]
base = int(min(open_frames, key=lambda t: dist[t]))
print(json.dumps({
    "quadros": n,
    "quadro_base": base,
    "desvio_base": round(float(dist[base]), 2),
    "desvio_mediano": round(float(np.median(dist)), 2),
    "desvio_max": round(float(dist.max()), 2),
    "limiar_piscada": round(thr, 2),
    "piscadas": [[g[0], g[-1]] for g in groups],
    "desvio_olho": [round(float(x), 1) for x in eye_dev],
}, ensure_ascii=False))
