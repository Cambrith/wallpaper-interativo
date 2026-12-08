#!/usr/bin/env python3
"""capa_ajusta.py <entrada> <saida.jpg>: tira bordas brancas de scan da capa, deixa quadrada em 480 px
e grava ao lado (<saida>.cor) a cor de destaque tirada da capa, clara o bastante para botões."""
import colorsys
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


# ---- cor de destaque: o matiz mais presente entre os pixels vivos (saturados e não escuros) ----
small = np.asarray(im.resize((64, 64), Image.BILINEAR), np.float32) / 255
hsv = np.array([colorsys.rgb_to_hsv(*px) for px in small.reshape(-1, 3)])
alive = (hsv[:, 1] > 0.30) & (hsv[:, 2] > 0.28)
color = ""
if alive.sum() > 64 * 64 * 0.03:
    h, sat, val = hsv[alive].T
    w = sat * val
    bins = np.bincount((h * 24).astype(int) % 24, weights=w, minlength=24)
    best = int(np.argmax(bins + 0.5 * (np.roll(bins, 1) + np.roll(bins, -1))))
    sel = ((h * 24).astype(int) % 24) == best
    ang = np.angle(np.sum(w[sel] * np.exp(2j * np.pi * h[sel]))) / (2 * np.pi) % 1
    s_ = float(np.clip(np.average(sat[sel], weights=w[sel]), 0.72, 0.94))
    # Evita tom pastel/cor-de-pele em matizes quentes (vermelho/laranja/amarelo)
    l_target = 0.55 if (ang < 0.14 or ang > 0.88) else 0.62
    r, g_, b = colorsys.hls_to_rgb(ang, l_target, s_)
    color = "#%02x%02x%02x" % (round(r * 255), round(g_ * 255), round(b * 255))
open(sys.argv[2] + ".cor", "w").write(color)
