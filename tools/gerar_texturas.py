#!/usr/bin/env python3
"""Gera as texturas pequenas usadas pelos efeitos (vinheta, grão, gota de chuva)."""
import math, random, sys
from pathlib import Path
from PIL import Image

out = Path(sys.argv[1] if len(sys.argv) > 1 else "package/contents/images")
out.mkdir(parents=True, exist_ok=True)

# vinheta: preto com alfa crescendo do centro para as bordas (esticada na tela, é suave)
w, h = 480, 270
vig = Image.new("LA", (w, h))
px = vig.load()
for y in range(h):
    for x in range(w):
        dx, dy = (x - w / 2) / (w / 2), (y - h / 2) / (h / 2)
        d = math.sqrt(dx * dx * 0.85 + dy * dy)
        a = max(0.0, min(1.0, (d - 0.55) / 0.75))
        px[x, y] = (0, int(255 * a * a))
vig.save(out / "vinheta.png")

# grão: ruído cinza 256x256, repetido na tela
random.seed(7)
g = Image.new("L", (256, 256))
g.putdata([random.randint(0, 255) for _ in range(256 * 256)])
g.save(out / "grao.png")

# gota de chuva: traço vertical 3x40 com degradê
drop = Image.new("LA", (3, 40))
dp = drop.load()
for y in range(40):
    for x in range(3):
        a = (y / 39) ** 1.6 * (1.0 if x == 1 else 0.35)
        dp[x, y] = (225, int(255 * a))
drop.save(out / "gota.png")
print("texturas em", out)

# sombra suave para widgets levantados (usada como BorderImage, bordas de 32 px)
from PIL import ImageFilter, ImageDraw
sh = Image.new("LA", (128, 128), (0, 0))
d = ImageDraw.Draw(sh)
d.rounded_rectangle((32, 32, 96, 96), radius=18, fill=(0, 255))
sh = sh.filter(ImageFilter.GaussianBlur(12))
sh.save(out / "sombra.png")
print("sombra ok")
