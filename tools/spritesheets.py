#!/usr/bin/env python3
"""Spritesheets dos mascotes do palco de agentes.

Todos os quadros nascem de uma única base 16x16 por mascote (o quadro "idle"), então o corpo nunca muda de
posição ou de tamanho entre poses: só pernas, mãos, olhos e o "respiro" do corpo se mexem. Cada mascote vira
um único PNG <nome>_sheet.png (uma textura por agente no QML) com células 16x18 (2 px de folga para o pulo):

    linha 0  parado    8 quadros  respira e pisca de vez em quando
    linha 1  andando   4 quadros  pernas alternadas (pares diagonais nos de 4 patas) + corpo assentando no passo
    linha 2  digitando 4 quadros  mãozinhas alternando no teclado, corpo inclinado, uma piscada
    linha 3  dormindo  4 quadros  olhos fechados, respiração lenta
    linha 4  pulando   4 quadros  agacha, sobe 1, sobe 2, desce

Os PNGs avulsos (<nome>_idle/walk1/walk2/work1/work2.png, usados nos cartões e no histórico) são reescritos a
partir da spritesheet, para ficarem coerentes com o palco.

Uso: python3 tools/spritesheets.py   (também é chamado ao final de tools/gen_sprites.py)
"""
import struct
import zlib
from pathlib import Path

ASSETS_DIR = Path(__file__).resolve().parent.parent / "package" / "contents" / "assets" / "agents"
CELL_W, CELL_H, TOP = 16, 18, 2
COLS = 8
ROWS = ("idle", "walk", "work", "sleep", "jump")

# Claude: base redesenhada (o "Clawd" oficial: bloco terracota, olhos verticais, bracinhos e 4 patas).
# O sprite antigo trocava de posição e de largura entre quadros, o que deixava a animação estranha.
CLAUDE_BASE = (
    "................",
    "..aaaaaaaaaaaa..",
    "..abbbbbbbbbbc..",
    "..bbddbbbbddbc..",
    "..bbddbbbbddbc..",
    "..bbbbbbbbbbbc..",
    "aabbbbbbbbbbbbcc",
    "eebbbbbbbbbbbbee",
    "..bbbbbbbbbbbc..",
    "..cccccccccccc..",
    "..bb.bb..bb.bb..",
    "..bb.bb..bb.bb..",
    "..ee.ee..ee.ee..",
    "..ff.ff..ff.ff..",
    "................",
    "................",
)
CLAUDE_PAL = {"a": "#f3a688", "b": "#d97757", "c": "#c46345", "d": "#0f172a", "e": "#9e472d", "f": "#5c2617"}

# legs: primeira linha das pernas; eyes: pixels dos olhos (piscar/dormir); diagonal: alterna pares de patas
GENERIC_CFG = {"legs": 12, "eyes": [(6, 4), (9, 4)]}
CFG = {
    "claude": {"legs": 10, "eyes": [(4, 3), (5, 3), (4, 4), (5, 4), (10, 3), (11, 3), (10, 4), (11, 4)], "diagonal": True},
    "antigravity": {"legs": 10, "eyes": [(5, 5), (6, 5), (9, 5), (10, 5), (5, 6), (6, 6), (9, 6), (10, 6)]},
    "chatgpt": {"legs": 14, "eyes": [(6, 5), (9, 5)]},
    "codex": {"legs": 14, "eyes": [(9, 7), (10, 7), (11, 7)]},  # o cursor "_" da telinha apaga ao piscar
    "deepseek": {"legs": 12, "eyes": [(3, 7)]},
    "copilot": {"legs": 14, "eyes": [(5, 6), (6, 6), (10, 6), (11, 6)]},
    "gemini": {"legs": 11, "eyes": [(6, 4), (6, 5), (10, 4), (10, 5)]},
    "nod": {"legs": 11, "eyes": [(6, 5), (7, 5), (6, 6), (7, 6)]},
    "minerva": {"legs": 11, "eyes": [(4, 3), (5, 3), (10, 3), (11, 3), (4, 4), (5, 4), (10, 4), (11, 4)]},
    "minerva_dev": {"legs": 11, "eyes": [(3, 4), (4, 4), (11, 4), (12, 4)]},
    "cursor": {"legs": 12, "eyes": [(3, 7), (11, 7)]},
    "generic": GENERIC_CFG,
}
BRAND_ROBOTS = (
    "aider", "amp", "cline", "goose", "grok", "hermes", "kiro", "mistral", "opencode", "perplexity", "pi", "qwen",
    "warp", "windsurf",
)


def _hex(c):
    c = c.lstrip("#")
    return (int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16), 255)


def read_png(path):
    """Leitor mínimo de PNG RGBA/RGB 8 bits sem entrelaçamento (formato gerado por gen_sprites)."""
    data = path.read_bytes()
    pos, chunks = 8, []
    w = h = ctype = 0
    while pos < len(data):
        ln = struct.unpack(">I", data[pos:pos + 4])[0]
        tag = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + ln]
        if tag == b"IHDR":
            w, h, _, ctype = struct.unpack(">IIBB", body[:10])
        elif tag == b"IDAT":
            chunks.append(body)
        pos += 12 + ln
    bpp = 4 if ctype == 6 else 3
    raw = zlib.decompress(b"".join(chunks))
    stride = w * bpp
    rows, prev, i = [], bytearray(stride), 0
    for _ in range(h):
        f = raw[i]
        line = bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1:
                line[x] = (line[x] + a) & 255
            elif f == 2:
                line[x] = (line[x] + b) & 255
            elif f == 3:
                line[x] = (line[x] + ((a + b) >> 1)) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else (b if pb <= pc else c))) & 255
        prev = line
        px = []
        for x in range(w):
            q = line[x * bpp:(x + 1) * bpp]
            px.append((q[0], q[1], q[2], q[3] if bpp == 4 else 255))
        rows.append(px)
    return rows


def write_png(path, rows):
    h, w = len(rows), len(rows[0])
    raw = b"".join(b"\x00" + bytes(v for p in r for v in p) for r in rows)

    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


CLEAR = (0, 0, 0, 0)


def _opaque(p):
    return p[3] > 127


def _blank(w=CELL_W, h=CELL_H):
    return [[CLEAR] * w for _ in range(h)]


def _leg_groups(base, legs):
    """Separa as pernas em dois grupos que alternam no passo (esquerda/direita ou pares diagonais)."""
    segs, x = [], 0
    row = base[legs]
    while x < 16:
        if _opaque(row[x]):
            s = x
            while x < 16 and _opaque(row[x]):
                x += 1
            segs.append((s, x - 1))
        x += 1
    if not segs:
        return {}
    group = {}
    for xx in range(16):
        best = min(range(len(segs)), key=lambda i: 0 if segs[i][0] <= xx <= segs[i][1] else min(abs(xx - segs[i][0]), abs(xx - segs[i][1])))
        if len(segs) <= 2:
            group[xx] = 0 if (segs[best][0] + segs[best][1]) / 2 < 8 else 1
        else:
            group[xx] = best % 2  # 4 patas: 1ª+3ª alternam com 2ª+4ª
    return group


def _closed_eyes(base, eyes):
    """Olhos fechados: a linha de baixo vira um tracinho escuro, o resto ganha a cor da pálpebra (pixel acima)."""
    out = [r[:] for r in base]
    if not eyes:
        return out
    by_col = {}
    for x, y in eyes:
        by_col.setdefault(x, []).append(y)
    bottom = max(y for _, y in eyes)
    for x, ys in by_col.items():
        top = min(ys)
        lid = base[top - 1][x] if top > 0 and _opaque(base[top - 1][x]) else base[top][x]
        for y in ys:
            if len(set(yy for _, yy in eyes)) > 1 and y == bottom:
                continue  # olho de 2+ linhas: mantém a linha de baixo como pálpebra fechada
            out[y][x] = lid
    return out


def _compose(base, legs, body_dy=0, all_dy=0, lift=None, groups=None, hands=None):
    """Monta um quadro: pernas primeiro, corpo por cima (assim o corpo 'assenta' sobre as pernas sem buracos)."""
    cell = _blank()
    for y in range(legs, 16):
        for x in range(16):
            p = base[y][x]
            if not _opaque(p):
                continue
            # pé levantado: a perna sobe 1 px e o topo dela some atrás do corpo (perna dobrada)
            dy = -1 if (lift is not None and groups and groups.get(x) == lift) else 0
            yy = y + TOP + dy + all_dy
            if 0 <= yy < CELL_H:
                cell[yy][x] = p
    for y in range(0, legs):
        for x in range(16):
            p = base[y][x]
            if _opaque(p):
                yy = y + TOP + body_dy + all_dy
                if 0 <= yy < CELL_H:
                    cell[yy][x] = p
    for hx, hy, col in hands or ():
        yy = hy + TOP + all_dy
        if 0 <= yy < CELL_H:
            cell[yy][hx] = col
    return cell


def _hands(base, legs, up_left):
    """Mãozinhas no teclado logo abaixo do corpo, alternando (uma sobe enquanto a outra bate)."""
    row = base[legs - 1]
    xs = [x for x in range(16) if _opaque(row[x])]
    if not xs:
        return []
    xl, xr = xs[0] + 1, xs[-1] - 1
    dark = min((base[y][x] for y in range(16) for x in range(16) if _opaque(base[y][x])), key=lambda p: p[0] + p[1] + p[2])
    light = max((base[y][x] for y in range(legs) for x in range(16) if _opaque(base[y][x])), key=lambda p: p[0] + p[1] + p[2])
    yl = legs - (1 if up_left else 0)
    yr = legs - (0 if up_left else 1)
    return [(xl, yl, light), (xl, yl + 1, dark), (xr, yr, light), (xr, yr + 1, dark)]


def build_sheet(base, cfg):
    legs, eyes = cfg["legs"], cfg.get("eyes", [])
    groups = _leg_groups(base, legs)
    closed = _closed_eyes(base, eyes)
    f = _compose
    idle = [f(base, legs), f(base, legs), f(base, legs), f(base, legs, body_dy=1), f(base, legs, body_dy=1),
            f(base, legs), f(closed, legs), f(base, legs)]
    walk = [f(base, legs, lift=0, groups=groups), f(base, legs, body_dy=1),
            f(base, legs, lift=1, groups=groups), f(base, legs, body_dy=1)]
    work = [f(base, legs, body_dy=1, hands=_hands(base, legs, True)), f(base, legs, body_dy=1, hands=_hands(base, legs, False)),
            f(base, legs, body_dy=1, hands=_hands(base, legs, True)), f(closed, legs, body_dy=1, hands=_hands(base, legs, False))]
    sleep = [f(closed, legs, body_dy=1), f(closed, legs, body_dy=1), f(closed, legs), f(closed, legs)]
    jump = [f(base, legs, body_dy=1), f(base, legs, all_dy=-1), f(base, legs, all_dy=-2), f(base, legs, all_dy=-1)]
    sheet = [[CLEAR] * (CELL_W * COLS) for _ in range(CELL_H * len(ROWS))]
    for r, frames in enumerate((idle, walk, work, sleep, jump)):
        for c, cell in enumerate(frames):
            for y in range(CELL_H):
                sheet[r * CELL_H + y][c * CELL_W:(c + 1) * CELL_W] = cell[y]
    return sheet, {"idle": idle[0], "walk1": walk[0], "walk2": walk[2], "work1": work[0], "work2": work[1]}


def _crop16(cell):
    return [row[:] for row in cell[TOP:TOP + 16]]


def build_all(assets=ASSETS_DIR):
    names = list(CFG) + list(BRAND_ROBOTS)
    done = []
    for name in names:
        if name == "claude":
            pal = {k: _hex(v) for k, v in CLAUDE_PAL.items()}
            base = [[pal[ch] if ch in pal else CLEAR for ch in row] for row in CLAUDE_BASE]
        else:
            src = assets / f"{name}_idle.png"
            if not src.exists():
                continue
            base = read_png(src)
        sheet, singles = build_sheet(base, CFG.get(name, GENERIC_CFG))
        write_png(assets / f"{name}_sheet.png", sheet)
        for pose, cell in singles.items():
            write_png(assets / f"{name}_{pose}.png", _crop16(cell))
        done.append(name)
    return done


if __name__ == "__main__":
    print("spritesheets:", ", ".join(build_all()))
