#!/usr/bin/env python3
"""Gera um recorte com grade de coordenadas (1080p) para localizar regiões.
Uso: python3 -I ver_regiao.py <video> <quadro> <x> <y> <w> <h> <saida.png>"""
import subprocess, sys
from PIL import Image, ImageDraw
v, q, x, y, w, h, out = sys.argv[1], int(sys.argv[2]), *map(int, sys.argv[3:7]), sys.argv[7]
raw = subprocess.run(["ffmpeg", "-v", "error", "-i", v, "-vf", f"select=eq(n\\,{q}),crop={w}:{h}:{x}:{y}", "-frames:v", "1",
                      "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
im = Image.frombuffer("RGB", (w, h), raw).resize((w * 2, h * 2), Image.LANCZOS)
d = ImageDraw.Draw(im)
for gx in range(x - x % 20, x + w, 20):
    X = (gx - x) * 2
    d.line([(X, 0), (X, h * 2)], fill=(255, 80, 80) if gx % 100 == 0 else (90, 90, 90), width=1)
    if gx % 100 == 0: d.text((X + 2, 2), str(gx), fill=(255, 120, 120))
for gy in range(y - y % 20, y + h, 20):
    Y = (gy - y) * 2
    d.line([(0, Y), (w * 2, Y)], fill=(255, 80, 80) if gy % 100 == 0 else (90, 90, 90), width=1)
    if gy % 100 == 0: d.text((2, Y + 2), str(gy), fill=(255, 120, 120))
im.save(out)
