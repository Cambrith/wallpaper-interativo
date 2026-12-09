#!/usr/bin/env python3
"""Gera o ruído de foco do Pomodoro (package/contents/assets/sons/ruido-branco.opus).

Por que sintetizar em vez de usar uma gravação:
- o espectro fica exatamente onde queremos (sem chiado agudo cansativo, sem ronco de subgrave);
- é gerado no domínio da frequência com IFFT circular, então o fim emenda no começo
  sem crossfade e sem nenhum salto: o loop é matematicamente perfeito;
- estacionário (sem ondas de volume que chamam atenção) e estéreo descorrelacionado (espaçoso).

Forma do espectro (nível por banda de oitava, como nos sistemas de mascaramento de escritório):
- 200 Hz–10 kHz: cai 6 dB por oitava, entre a curva clássica de mascaramento de fala (-5 dB/oit)
  e a preferida pelos ouvintes em laboratório (-7 dB/oit): mascara conversas sem soar áspero;
- abaixo de 200 Hz: nível plano por oitava (corpo grave sem ronco) e passa-altas suave em 35 Hz;
- acima de 10 kHz: queda extra, para não haver chiado.

Perfil "grave" (ruido-grave.opus): mesma síntese, mas cai 12 dB por oitava acima de 150 Hz (tipo ruído marrom),
mais escuro e encorpado, bom para quem acha o ruído padrão claro demais.

Uso: python3 tools/gerar_ruido.py [saida.opus] [--perfil padrao|grave]   (precisa de numpy e ffmpeg; não roda no pacote)
"""
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np

SR = 48000
SECONDS = 240           # 4 min: repetição imperceptível, arquivo leve
TARGET_LUFS = -20.0
SEED = 20261208


PROFILES = {"padrao": (200.0, 6.0), "grave": (150.0, 12.0)}   # (joelho Hz, queda dB/oitava)
PROFILE = "padrao"


def band_db(f):
    """Nível por oitava (dB) relativo a 1 kHz."""
    knee, slope = PROFILES[PROFILE]
    f = np.maximum(f, 1.0)
    oct_from_knee = np.log2(f / knee)
    db = np.where(f >= knee, -slope * oct_from_knee, 0.0)
    db += np.where(f > 10000.0, -6.0 * np.log2(f / 10000.0), 0.0)
    hp = (f / 35.0) ** 4 / (1.0 + (f / 35.0) ** 4)  # passa-altas de 2ª ordem (potência)
    return db + 10.0 * np.log10(np.maximum(hp, 1e-12))


def synth_channel(rng, n):
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    # densidade por Hz = nível por banda - 10·log10(f) (bandas de oitava são proporcionais a f)
    dens_db = band_db(freqs) - 10.0 * np.log10(np.maximum(freqs, 1.0))
    amp = 10.0 ** (dens_db / 20.0)
    amp[0] = 0.0
    spec = amp * (rng.standard_normal(len(freqs)) + 1j * rng.standard_normal(len(freqs)))
    x = np.fft.irfft(spec, n)
    return x / np.sqrt(np.mean(x ** 2))


def lufs(path):
    out = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-af", "ebur128", "-f", "null", "-"],
                         capture_output=True, text=True).stderr
    line = [l for l in out.splitlines() if l.strip().startswith("I:")][-1]
    return float(line.split()[1])


def main():
    global PROFILE
    argv = sys.argv[1:]
    if "--perfil" in argv:
        i = argv.index("--perfil")
        PROFILE = argv[i + 1]
        del argv[i:i + 2]
    default = "ruido-grave.opus" if PROFILE == "grave" else "ruido-branco.opus"
    out = Path(argv[0]) if argv else Path(__file__).resolve().parent.parent / "package/contents/assets/sons" / default
    rng = np.random.default_rng(SEED)
    n = SR * SECONDS
    stereo = np.stack([synth_channel(rng, n), synth_channel(rng, n)], axis=1) * 0.1
    with tempfile.TemporaryDirectory() as td:
        wav = Path(td) / "r.f32"
        stereo.astype("<f4").tofile(wav)
        raw_args = ["-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", str(wav)]
        probe = Path(td) / "p.wav"
        subprocess.run(["ffmpeg", "-v", "error", "-y", *raw_args, str(probe)], check=True)
        gain = TARGET_LUFS - lufs(probe)
        subprocess.run(["ffmpeg", "-v", "error", "-y", *raw_args, "-af", f"volume={gain:.2f}dB",
                        "-c:a", "libopus", "-b:a", "112k", "-vbr", "on", "-application", "audio",
                        "-map_metadata", "-1", "-metadata", "title=Ruído de foco (loop contínuo)", str(out)], check=True)
    print(f"{out}  ({out.stat().st_size / 1e6:.1f} MB, {lufs(out):.1f} LUFS)")


if __name__ == "__main__":
    main()
