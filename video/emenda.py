#!/usr/bin/env python3
"""Compara a diferença na emenda do loop (último -> primeiro quadro) com a diferença típica entre quadros,
por região. Uso: python3 -I emenda.py <video.mp4>"""
import subprocess, sys
import numpy as np
W, H = 1920, 1080
raw = subprocess.run(["ffmpeg", "-v", "error", "-i", sys.argv[1], "-vf", "format=gray", "-f", "rawvideo", "-"],
                     capture_output=True, check=True).stdout
F = np.frombuffer(raw, np.uint8).reshape(-1, H, W).astype(np.float32)
n = len(F)
regs = {"teclado": (1480, 560, 440, 260), "mouse": (1500, 720, 300, 140), "cabeça": (480, 40, 600, 600), "tela inteira": (0, 0, W, H)}
for name, (x, y, w, h) in regs.items():
    d = np.array([np.abs(F[t][y:y+h, x:x+w] - F[t-1][y:y+h, x:x+w]).mean() for t in range(n)])
    print(f"{name:12s} emenda({n-1}→0): {d[0]:5.2f}   típico: mediana {np.median(d[1:]):5.2f}  p95 {np.percentile(d[1:],95):5.2f}  máx {d[1:].max():5.2f} (q{int(np.argmax(d[1:]))+1})")
