#!/usr/bin/env python3
"""capa_ajusta.py <entrada> <saida.jpg>: tira bordas brancas/pretas de scan da capa, deixa quadrada em 480 px."""
import sys

import numpy as np
from PIL import Image

im = Image.open(sys.argv[1]).convert("RGB")
a = np.asarray(im.convert("L"), np.float32)
h, w = a.shape


def trim(v):
    """quantas linhas/colunas seguidas, a partir da ponta, são quase só borda lisa (branca ou preta)."""
    n = 0
    for x in v:
        if x > 0.5:
            n += 1
        else:
            break
    return n


light, dark = a > 205, a < 22
def edges(m):
    r, c = m.mean(1), m.mean(0)
    return trim(r), trim(r[::-1]), trim(c), trim(c[::-1])
t, b, l, rr = edges(light)
# margem de segurança para a borda irregular (papel rasgado) e para não sobrar nenhum fio branco
pad = lambda n, size: 0 if n == 0 else n + max(4, round(size * 0.025))
t, b, l, rr = pad(t, h), pad(b, h), pad(l, w), pad(rr, w)
box = (l, t, w - rr, h - b)
if box[2] - box[0] > w * 0.6 and box[3] - box[1] > h * 0.6:
    im = im.crop(box)
w, h = im.size
s = min(w, h)
im = im.crop(((w - s) // 2, (h - s) // 2, (w - s) // 2 + s, (h - s) // 2 + s)).resize((480, 480), Image.LANCZOS)
im.save(sys.argv[2], quality=93)
