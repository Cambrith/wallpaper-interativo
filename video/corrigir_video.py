#!/usr/bin/env python3
"""
Corrige os defeitos do vídeo gerado por IA mantendo o que é movimento de verdade.

No original (wallpaper_final_1080p.mp4):
  - cabeça e mão ficam paradas, mas o desenho delas "ferve" (cabelo, óculos, dedos e juntas
    se redesenham) e dá surtos de tremor;
  - gola, peito, jaqueta e pernas respiram de verdade (ciclo de ~3 s), com um leve tremor
    de detalhe por cima;
  - a luz do monitor pisca em tudo; o teclado tem brilho RGB animado; há 3 piscadas reais.

Correção:
  1. cabeça e mão: quadro-base mais nítido, fixo, recebendo a luz de cada quadro
     (ganho suave de baixa frequência, com mediana de 5 quadros);
  2. piscadas: só o miolo das lentes vem do quadro original, alinhado com precisão subpixel;
  3. corpo (gola, peito, jaqueta, pernas): mediana temporal de 5 quadros só no DETALHE
     (com a luz separada antes e devolvida depois). A mediana tira o tremor de 1-2 quadros
     e preserva o movimento contínuo da respiração; a luz continua mudando quadro a quadro;
  4. teclado, monitor e o resto ficam idênticos ao original;
  5. emenda do loop: transição cruzada de alguns quadros.

Use sempre o vídeo ORIGINAL como entrada.
Uso: python3 -I corrigir_video.py <entrada.mp4> <saida.mp4> [--base 12] [--piscadas 99-108,189-197,216-223]
     [--emenda 12] [--mascaras pasta]
"""
import argparse
import subprocess

import numpy as np
from PIL import Image

W, H = 1920, 1080


def blur(m, r):
    """desfoque gaussiano aproximado (3 passadas de média em caixa), só numpy."""
    for _ in range(3):
        for ax in (0, 1):
            c = np.cumsum(np.pad(m, [(r + 1, r) if a == ax else (0, 0) for a in (0, 1)], mode="edge"), axis=ax)
            if ax == 0:
                m = (c[2 * r + 1:] - c[:-2 * r - 1]) / (2 * r + 1)
            else:
                m = (c[:, 2 * r + 1:] - c[:, :-2 * r - 1]) / (2 * r + 1)
    return m


def phase_shift(a, b):
    """deslocamento (dx, dy) de a para b, com precisão subpixel (correlação de fase)."""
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


def ellipse(cx, cy, rx, ry):
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    return (((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2 <= 1).astype(np.float32)


def rect(x, y, w, h):
    m = np.zeros((H, W), np.float32)
    m[y:y + h, x:x + w] = 1
    return m


def bbox(m, thr=1e-3):
    ys, xs = np.where(m > thr)
    return ys.min(), ys.max() + 1, xs.min(), xs.max() + 1


gray = lambda im: im[..., 0] * 0.299 + im[..., 1] * 0.587 + im[..., 2] * 0.114


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("entrada")
    ap.add_argument("saida")
    ap.add_argument("--base", type=int, default=12, help="quadro mais nítido e calmo (cabeça e mão)")
    ap.add_argument("--piscadas", default="99-108,189-197,216-223")
    ap.add_argument("--transicao", type=int, default=2, help="quadros de transição antes/depois de cada piscada")
    ap.add_argument("--emenda", type=int, default=12, help="quadros de transição cruzada na emenda do loop (0 = sem)")
    ap.add_argument("--mascaras", default="", help="salva as máscaras como PNG nesta pasta")
    a = ap.parse_args()

    # ---- máscaras ----
    # fixas (quadro-base): cabelo/rosto/óculos (para acima da gola) e a mão sobre o braço da poltrona
    static = np.maximum(blur(ellipse(595, 238, 182, 150), 12), blur(ellipse(962, 842, 118, 104), 10))
    # corpo que respira: mediana temporal só no detalhe (fora das partes fixas, longe do teclado)
    body = blur(np.maximum(ellipse(800, 640, 470, 300), ellipse(1290, 650, 230, 160)), 20)
    body *= 1 - np.clip(static * 1.5, 0, 1)
    # olhos: só o miolo das lentes (a armação fica do quadro-base)
    eyes = blur(np.maximum(rect(617, 263, 54, 28), rect(687, 257, 24, 23)), 2)
    AX, AY, AW, AH = 585, 235, 140, 75      # área para alinhar o olho da piscada ao quadro-base

    if a.mascaras:
        for nome, m in (("fixa", static), ("corpo", body), ("olhos", eyes)):
            Image.fromarray((m * 255).astype(np.uint8)).save(f"{a.mascaras}/mascara_{nome}.png")

    # ---- todos os quadros na memória (uint8, ~1,5 GB para 240 quadros 1080p) ----
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", a.entrada, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                         capture_output=True, check=True).stdout
    V = np.frombuffer(raw, np.uint8).reshape(-1, H, W, 3)
    del raw
    n = len(V)

    wblink = np.zeros(n, np.float32)
    for g in a.piscadas.split(","):
        s, e = map(int, g.split("-"))
        for t in range(s - a.transicao, e + a.transicao + 1):
            d = max(s - t, t - e, 0)
            wblink[t % n] = max(wblink[t % n], 1 - d / (a.transicao + 1))

    base = V[a.base].astype(np.float32)
    base_a = gray(base[AY:AY + AH, AX:AX + AW])

    # ---- luz de cada quadro em 1/8 da resolução (ganho em relação ao quadro-base) ----
    lw, lh = W // 8, H // 8
    low = np.array([blur(gray(f.astype(np.float32)).reshape(lh, 8, lw, 8).mean((1, 3)), 4) for f in V])
    gains = np.clip((low + 4) / (low[a.base] + 4), 0.6, 1.6)
    gains = np.median(np.stack([np.roll(gains, k, axis=0) for k in range(-2, 3)]), axis=0)

    sy0, sy1, sx0, sx1 = bbox(static)
    by0, by1, bx0, bx1 = bbox(body)
    ms = static[sy0:sy1, sx0:sx1, None]
    mb = body[by0:by1, bx0:bx1, None]

    def up(g, y0, y1, x0, x1):
        return np.asarray(Image.fromarray(g.astype(np.float32)).resize((W, H), Image.BILINEAR), np.float32)[y0:y1, x0:x1, None]

    def light(t, y0, y1, x0, x1):
        """luz local (baixa frequência) do quadro t na caixa, em escala de cinza."""
        return up(low[t], y0, y1, x0, x1) + 4

    def body_detail_median(t):
        """mediana temporal de 5 quadros do detalhe (cor / luz), devolvendo a luz do quadro t."""
        det = []
        for k in range(-2, 3):
            u = (t + k) % n
            det.append(V[u, by0:by1, bx0:bx1].astype(np.float32) / light(u, by0, by1, bx0, bx1))
        return np.median(np.stack(det), axis=0) * light(t, by0, by1, bx0, bx1)

    def aligned_eye_area(f):
        dx, dy = phase_shift(base_a, gray(f[AY:AY + AH, AX:AX + AW]))
        dx, dy = float(np.clip(dx, -4, 4)), float(np.clip(dy, -4, 4))
        p = f[AY - 8:AY + AH + 8, AX - 8:AX + AW + 8]
        yy, xx = np.mgrid[0:AH, 0:AW].astype(np.float32)
        sx, sy = xx + 8 + dx, yy + 8 + dy
        x0, y0 = np.floor(sx).astype(int), np.floor(sy).astype(int)
        fx, fy = (sx - x0)[..., None], (sy - y0)[..., None]
        return (p[y0, x0] * (1 - fx) * (1 - fy) + p[y0, x0 + 1] * fx * (1 - fy)
                + p[y0 + 1, x0] * (1 - fx) * fy + p[y0 + 1, x0 + 1] * fx * fy)

    def composite(t):
        f = V[t].astype(np.float32)
        out = f.copy()
        # corpo: detalhe estabilizado, luz do próprio quadro
        region = out[by0:by1, bx0:bx1]
        out[by0:by1, bx0:bx1] = region + (body_detail_median(t) - region) * mb
        # cabeça e mão: quadro-base com a luz do quadro
        lit = base[sy0:sy1, sx0:sx1] * up(gains[t], sy0, sy1, sx0, sx1)
        region = out[sy0:sy1, sx0:sx1]
        out[sy0:sy1, sx0:sx1] = region + (lit - region) * ms
        # piscadas
        if wblink[t] > 0:
            eye = aligned_eye_area(f)
            m = (wblink[t] * eyes[AY:AY + AH, AX:AX + AW])[..., None]
            region = out[AY:AY + AH, AX:AX + AW]
            out[AY:AY + AH, AX:AX + AW] = region + (eye - region) * m
        return out

    K = a.emenda
    tail = [composite(n - K + i) for i in range(K)]
    enc = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}",
                            "-r", "24", "-i", "-", "-an", "-c:v", "libx264", "-preset", "slow", "-crf", "15",
                            "-pix_fmt", "yuv420p", "-movflags", "+faststart", a.saida], stdin=subprocess.PIPE)
    for t in range(n - K):
        out = composite(t)
        if t < K:
            # o começo nasce do fim: o último quadro emenda direto no primeiro
            alpha = (t + 1) / (K + 1)
            out = tail[t] + (out - tail[t]) * alpha
        enc.stdin.write(np.clip(out + 0.5, 0, 255).astype(np.uint8).tobytes())
    enc.stdin.close()
    enc.wait()
    print(f"{n - K} quadros escritos em {a.saida}")


if __name__ == "__main__":
    main()
