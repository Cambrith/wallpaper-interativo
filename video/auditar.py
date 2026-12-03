#!/usr/bin/env python3
"""
Auditoria de tremedeira num vídeo em loop (erros típicos de vídeo gerado por IA).

Para cada bloco da imagem, mede o deslocamento quadro a quadro (correlação de fase),
separa o movimento suave (respiração, cabelo balançando) do tremor rápido (vai e volta
de 1-2 quadros) e mede também o "fervilhar" de textura (pixels que mudam e voltam).

Saídas (na pasta indicada):
  mapa_tremor.png     calor do tremor sobre um quadro do vídeo
  mapa_fervura.png    calor da textura que "ferve"
  linha_tempo.png     tremor ao longo do tempo nas regiões mais afetadas
  relatorio.txt       regiões e intervalos de quadros com problema

Uso: python3 -I auditar.py <video.mp4> <pasta_saida>
"""
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

W, H = 960, 540          # análise em meia resolução
B, STEP = 48, 24         # blocos de 48 px, passo 24 (sobrepostos)


def read_frames(path):
    cmd = ["ffmpeg", "-v", "error", "-i", str(path), "-vf", f"scale={W}:{H},format=gray",
           "-f", "rawvideo", "-"]
    raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, H, W).astype(np.float32)


def read_color_frame(path, idx, fps):
    cmd = ["ffmpeg", "-v", "error", "-ss", f"{idx / fps:.4f}", "-i", str(path), "-frames:v", "1",
           "-vf", f"scale={W}:{H}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    return Image.frombuffer("RGB", (W, H), raw)


HANN = np.outer(np.hanning(B), np.hanning(B)).astype(np.float32)


def phase_shift(a, b):
    """deslocamento (dx, dy) de a para b, com precisão subpixel."""
    fa = np.fft.fft2((a - a.mean()) * HANN)
    fb = np.fft.fft2((b - b.mean()) * HANN)
    r = fa * np.conj(fb)
    r /= np.abs(r) + 1e-6
    c = np.fft.ifft2(r).real
    iy, ix = np.unravel_index(np.argmax(c), c.shape)

    def sub(cm, c0, cp):
        d = cm - 2 * c0 + cp
        return 0.0 if abs(d) < 1e-9 else 0.5 * (cm - cp) / d

    dy = iy + sub(c[(iy - 1) % B, ix], c[iy, ix], c[(iy + 1) % B, ix])
    dx = ix + sub(c[iy, (ix - 1) % B], c[iy, ix], c[iy, (ix + 1) % B])
    if dy > B / 2: dy -= B
    if dx > B / 2: dx -= B
    return -dx, -dy, c.max()


def circ_smooth(x, k):
    """média móvel circular (o vídeo é um loop)."""
    pad = np.concatenate([x[-k:], x, x[:k]])
    ker = np.ones(2 * k + 1) / (2 * k + 1)
    return np.convolve(pad, ker, mode="same")[k:-k]


def heat_overlay(base, grid, ys, xs, title):
    img = base.convert("RGB").copy()
    ov = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    g = grid / (np.percentile(grid, 99.5) + 1e-9)
    for i, y in enumerate(ys):
        for j, x in enumerate(xs):
            v = float(min(1.0, g[i, j]))
            if v < 0.15:
                continue
            d.rectangle([x + 12, y + 12, x + B - 12, y + B - 12], fill=(255, int(220 * (1 - v)), 0, int(170 * v)))
    img = Image.alpha_composite(img.convert("RGBA"), ov)
    ImageDraw.Draw(img).text((10, 8), title, fill=(255, 255, 255, 255))
    return img.convert("RGB")


def main():
    src, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    fps = 24.0
    F = read_frames(src)
    n = len(F)
    ys = list(range(0, H - B + 1, STEP))
    xs = list(range(0, W - B + 1, STEP))
    print(f"{n} quadros, grade {len(ys)}x{len(xs)}")

    # deslocamento de cada bloco entre quadros vizinhos (inclui o fecho do loop: último -> primeiro)
    dxy = np.zeros((n, len(ys), len(xs), 2), np.float32)
    conf = np.zeros((n, len(ys), len(xs)), np.float32)
    for t in range(n):
        a, b = F[t - 1], F[t]
        for i, y in enumerate(ys):
            for j, x in enumerate(xs):
                pa, pb = a[y:y + B, x:x + B], b[y:y + B, x:x + B]
                if pa.std() < 3:      # bloco liso (sem textura): não dá para medir
                    continue
                dx, dy, c = phase_shift(pa, pb)
                dxy[t, i, j] = (dx, dy)
                conf[t, i, j] = c

    # trajetória e tremor (desvio da trajetória suavizada)
    traj = np.cumsum(dxy, axis=0)
    # remove a deriva do loop (um loop perfeito volta ao ponto inicial)
    drift = traj[-1:] * (np.arange(1, n + 1)[:, None, None, None] / n)
    traj = traj - drift
    smooth = np.zeros_like(traj)
    for i in range(len(ys)):
        for j in range(len(xs)):
            for k in range(2):
                smooth[:, i, j, k] = circ_smooth(traj[:, i, j, k], 3)
    jitter = np.linalg.norm(traj - smooth, axis=-1)          # px (em meia resolução)
    jitter[conf < 0.05] = 0

    # fervura: quanto cada quadro foge da média dos vizinhos (pixels que mudam e voltam)
    boil = np.zeros((n, len(ys), len(xs)), np.float32)
    for t in range(n):
        r = np.abs(F[t] - 0.5 * (F[t - 1] + F[(t + 1) % n]))
        for i, y in enumerate(ys):
            for j, x in enumerate(xs):
                boil[t, i, j] = r[y:y + B, x:x + B].mean()

    jit_max = np.percentile(jitter, 98, axis=0)
    boil_max = np.percentile(boil, 98, axis=0)

    base = read_color_frame(src, n // 2, fps)
    heat_overlay(base, jit_max, ys, xs, "tremor (deslocamento que vai e volta)").save(out / "mapa_tremor.png")
    heat_overlay(base, boil_max, ys, xs, "fervura de textura").save(out / "mapa_fervura.png")

    # regiões mais afetadas e quando
    thr_j = max(0.35, float(np.percentile(jitter, 99.5)) * 0.5)
    flat = [(float(jit_max[i, j]), i, j) for i in range(len(ys)) for j in range(len(xs))]
    flat.sort(reverse=True)
    report = {"quadros": n, "limiar_tremor_px": round(thr_j * 2, 2), "regioes": []}
    lines = []
    for v, i, j in flat[:12]:
        bad = np.where(jitter[:, i, j] > thr_j)[0].tolist()
        reg = {"x": xs[i] if False else xs[j] * 2, "y": ys[i] * 2, "tam": B * 2,
               "tremor_p98_px": round(v * 2, 2), "quadros_ruins": bad}
        report["regioes"].append(reg)
        lines.append(f"bloco x={xs[j]*2:4d} y={ys[i]*2:4d} (1080p) tremor p98={v*2:5.2f}px  quadros: {bad}")

    # linha do tempo: média das 12 regiões piores
    worst = [(i, j) for _, i, j in flat[:12]]
    series = np.mean([jitter[:, i, j] for i, j in worst], axis=0) * 2
    bseries = np.mean([boil[:, i, j] for i, j in worst], axis=0)
    tl = Image.new("RGB", (n * 4 + 60, 260), (16, 18, 24))
    d = ImageDraw.Draw(tl)
    m = max(series.max(), 1e-6)
    mb = max(bseries.max(), 1e-6)
    for t in range(n):
        h = int(200 * series[t] / m)
        d.rectangle([40 + t * 4, 230 - h, 40 + t * 4 + 2, 230], fill=(255, 160, 60))
        hb = int(200 * bseries[t] / mb)
        d.point((41 + t * 4, 230 - hb), fill=(120, 200, 255))
    for s in range(0, n, 24):
        d.text((40 + s * 4, 236), f"{s}", fill=(200, 200, 200))
    d.text((40, 8), "laranja: tremor nas regiões piores  ·  azul: fervura  ·  eixo: quadro (24 por segundo)", fill=(220, 220, 220))
    tl.save(out / "linha_tempo.png")

    with open(out / "relatorio.txt", "w") as f:
        f.write("\n".join(lines) + "\n")
    with open(out / "relatorio.json", "w") as f:
        json.dump(report, f, indent=1)
    np.save(out / "tremor.npy", jitter)
    np.save(out / "fervura.npy", boil)
    print("\n".join(lines))


if __name__ == "__main__":
    main()
