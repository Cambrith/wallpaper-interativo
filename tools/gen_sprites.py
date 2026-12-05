#!/usr/bin/env python3
"""Gera sprites pixel-art nítidos (PNG RGBA) para o estúdio dos agentes de IA."""
import struct
import zlib
from pathlib import Path

ASSETS_DIR = Path(__file__).resolve().parent.parent / "package" / "contents" / "assets" / "agents"


def _hex(s):
    s = s.lstrip("#")
    if len(s) == 6:
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), 255)
    if len(s) == 8:
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), int(s[6:8], 16))
    raise ValueError(f"Cor inválida: {s}")


def write_png(path, w, h, rows):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        row = rows[y]
        for x in range(w):
            raw.extend(row[x])

    def chunk(tag, data):
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), 9)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


def make_canvas(w, h, fill=(0, 0, 0, 0)):
    return [[fill for _ in range(w)] for _ in range(h)]


def fill_rect(canvas, x, y, w, h, color):
    ch, cw = len(canvas), len(canvas[0])
    for py in range(max(0, y), min(ch, y + h)):
        for px in range(max(0, x), min(cw, x + w)):
            canvas[py][px] = color


def set_px(canvas, x, y, color):
    if 0 <= y < len(canvas) and 0 <= x < len(canvas[0]):
        canvas[y][x] = color


def draw_grid(palette, lines):
    h = len(lines)
    w = len(lines[0])
    c = make_canvas(w, h)
    for y, line in enumerate(lines):
        for x, ch in enumerate(line):
            if ch != ".":
                c[y][x] = palette[ch]
    return w, h, c


def generate_studio_bg():
    w, h = 180, 68
    c = make_canvas(w, h, _hex("#0d1322"))

    # parede superior com leve gradiente e friso horizontal
    fill_rect(c, 0, 0, w, 46, _hex("#0e1526"))
    fill_rect(c, 0, 39, w, 1, _hex("#18233c"))
    fill_rect(c, 0, 40, w, 6, _hex("#121b30"))
    fill_rect(c, 0, 46, w, 1, _hex("#1d2b48"))

    # piso quadriculado noturno sutil
    floor_a = _hex("#090e18")
    floor_b = _hex("#0c1321")
    for y in range(47, h):
        for x in range(w):
            tile = ((x // 6) + ((y - 47) // 4)) % 2
            c[y][x] = floor_a if tile == 0 else floor_b

    # janela noturna à esquerda (céu estrelado + lua)
    fill_rect(c, 8, 5, 26, 21, _hex("#1f2e4d"))
    fill_rect(c, 9, 6, 24, 19, _hex("#070c17"))
    # cruz da janela
    fill_rect(c, 20, 6, 2, 19, _hex("#1a2640"))
    fill_rect(c, 9, 15, 24, 1, _hex("#1a2640"))
    # lua e estrelas
    fill_rect(c, 26, 8, 3, 3, _hex("#fef08a"))
    set_px(c, 28, 8, _hex("#070c17"))
    for sx, sy in ((12, 9), (16, 12), (13, 20), (24, 21), (30, 18)):
        set_px(c, sx, sy, _hex("#93c5fd"))

    # cantinho do café na esquerda (abaixo da janela)
    fill_rect(c, 7, 34, 20, 12, _hex("#1d2842"))
    fill_rect(c, 6, 34, 22, 2, _hex("#2c3c60"))
    # cafeteira pixel-art + xícara fumegante
    fill_rect(c, 9, 26, 7, 8, _hex("#334155"))
    fill_rect(c, 10, 27, 5, 3, _hex("#1e293b"))
    set_px(c, 12, 28, _hex("#fb7185"))  # luzinha ligada
    fill_rect(c, 11, 31, 3, 3, _hex("#e2e8f0"))  # bule
    fill_rect(c, 19, 31, 4, 3, _hex("#cbd5e1"))  # xícara
    set_px(c, 20, 29, _hex("#94a3b8"))  # vapor
    set_px(c, 21, 27, _hex("#64748b"))

    # estante pequena entre café e mesas
    fill_rect(c, 166, 10, 10, 20, _hex("#1c2740"))
    fill_rect(c, 167, 11, 8, 8, _hex("#0f172a"))
    fill_rect(c, 167, 20, 8, 8, _hex("#0f172a"))
    books_top = ("#d97757", "#60a5fa", "#fbbf24", "#a78bfa")
    for i, col in enumerate(books_top):
        fill_rect(c, 167 + i * 2, 13, 2, 6, _hex(col))
    books_bot = ("#4ade80", "#f472b6", "#38bdf8", "#cbd5e1")
    for i, col in enumerate(books_bot):
        fill_rect(c, 167 + i * 2, 22, 2, 6, _hex(col))

    # 4 estações de trabalho alinhadas (centros: 50, 82, 114, 146)
    desk_centers = (50, 82, 114, 146)
    for cx in desk_centers:
        # mesa
        fill_rect(c, cx - 10, 38, 20, 2, _hex("#334466"))
        fill_rect(c, cx - 10, 40, 20, 3, _hex("#23304c"))
        fill_rect(c, cx - 9, 43, 2, 7, _hex("#172035"))
        fill_rect(c, cx + 7, 43, 2, 7, _hex("#172035"))
        # cadeira atrás/abaixo sutil
        fill_rect(c, cx - 4, 44, 8, 2, _hex("#1c2742"))
        fill_rect(c, cx - 1, 46, 2, 4, _hex("#141d31"))
        # monitor pixel-art + suporte + teclado
        fill_rect(c, cx - 6, 27, 12, 8, _hex("#273552"))
        fill_rect(c, cx - 5, 28, 10, 6, _hex("#09101d"))
        fill_rect(c, cx - 1, 35, 2, 2, _hex("#475569"))
        fill_rect(c, cx - 3, 37, 6, 1, _hex("#64748b"))  # teclado

    # plantinha decorativa no canto direito
    fill_rect(c, 168, 41, 6, 6, _hex("#9a4d36"))
    fill_rect(c, 167, 40, 8, 2, _hex("#b45b3e"))
    for lx, ly in ((170, 34), (171, 35), (168, 36), (172, 36), (169, 37), (171, 37), (173, 37), (170, 38), (171, 38)):
        set_px(c, lx, ly, _hex("#34d399" if (lx + ly) % 2 == 0 else "#10b981"))

    write_png(ASSETS_DIR / "studio_bg.png", w, h, c)


def make_sprite_frames(palette, base_head, arms_idle, arms_w1, arms_w2, legs_idle, legs_w1, legs_w2):
    # cada sprite tem exatamente 16x16 usando top (8 linhas) + mid/arms (4 linhas) + legs (4 linhas)
    frames = {
        "idle": base_head + arms_idle + legs_idle,
        "work1": base_head + arms_w1 + legs_idle,
        "work2": base_head + arms_w2 + legs_idle,
        "walk1": base_head + arms_idle + legs_w1,
        "walk2": base_head + arms_idle + legs_w2,
    }
    out = {}
    for k, rows in frames.items():
        assert len(rows) == 16 and all(len(r) == 16 for r in rows), f"Frame {k} inválido"
        out[k] = draw_grid(palette, rows)
    return out


def generate_mascots():
    mascots = {}

    # 1) Claude Code — Clawd (terracota/laranja clássico quadrado)
    mascots["claude"] = make_sprite_frames(
        {"H": _hex("#ef9a7e"), "O": _hex("#d97757"), "S": _hex("#b45538"), "E": _hex("#111827")},
        [
            "................",
            "....HHHHHHHH....",
            "...OOOOOOOOOO...",
            "..OHOOOOOOOOH...",
            "..OOEEOOOOEEOO..",
            "..OOEEOOOOEEOO..",
            "..OOOOOOOOOOOO..",
            "..OOOOOOOOOOOO..",
        ],
        [
            ".OOOOOOOOOOOOOO.",
            ".SOOOOOOOOOOOOS.",
            "...SSSSSSSSSS...",
            "...OOOOOOOOOO...",
        ],
        [
            "..OOOOOOOOOOOO..",
            ".HOOOOOOOOOOOOH.",
            "HO.SSSSSSSSSS.OH",
            "...OOOOOOOOOO...",
        ],
        [
            ".HOOOOOOOOOOOOH.",
            "..OOOOOOOOOOOO..",
            "...SSSSSSSSSS...",
            "..HOOOOOOOOOOH..",
        ],
        [
            "...OO..OO..OO...",
            "...SS..SS..SS...",
            "...SS..SS..SS...",
            "................",
        ],
        [
            "..OO...OO...OO..",
            "..SS...SS...SS..",
            "...SS..SS.......",
            "................",
        ],
        [
            "...OO...OO...OO.",
            "...SS...SS...SS.",
            ".......SS..SS...",
            "................",
        ],
    )

    # 2) Antigravity — Astronauta ciano/gelo
    mascots["antigravity"] = make_sprite_frames(
        {
            "A": _hex("#a5f3fc"),
            "C": _hex("#5ce1e6"),
            "D": _hex("#0284c7"),
            "V": _hex("#0b1220"),
            "G": _hex("#38bdf8"),
            "W": _hex("#e0f2fe"),
        },
        [
            ".......AA.......",
            "......CCCC......",
            "....CCCCCCCC....",
            "...CCVVVVVVCC...",
            "...CVGVVVVGVC...",
            "...CCVVVVVVCC...",
            "....CCCCCCCC....",
            "...DDDDDDDDDD...",
        ],
        [
            "..ACCCCCCCCCCA..",
            "..DCCWWCCWWCCD..",
            "...DDCCCCCCDD...",
            "....DDDDDDDD....",
        ],
        [
            ".AACCCCCCCCCCA..",
            ".D.CCWWCCWWCCD..",
            "...DDCCCCCCDD...",
            "....DDDDDDDD....",
        ],
        [
            "..ACCCCCCCCCCA..",
            "..DCCWWCCWWCC.D.",
            "...DDCCCCCCDD...",
            "....DDDDDDDD....",
        ],
        [
            "....DD....DD....",
            "....CC....CC....",
            "....AA....AA....",
            "................",
        ],
        [
            "...DD......DD...",
            "...CC......CC...",
            "...AA...........",
            "................",
        ],
        [
            "....DD....DD....",
            ".....CC..CC.....",
            ".........AA.....",
            "................",
        ],
    )

    # 3) Nod (n8n) — Robozinho nó coral-rosa com antena luminosa
    mascots["nod"] = make_sprite_frames(
        {
            "Y": _hex("#fde047"),
            "L": _hex("#ffa396"),
            "R": _hex("#ff6d5a"),
            "D": _hex("#d9483b"),
            "V": _hex("#181825"),
            "W": _hex("#ffffff"),
        },
        [
            ".......YY.......",
            ".......RR.......",
            "....LLLLLLLL....",
            "...RRRRRRRRRR...",
            "...RRVVVVVVRR...",
            "...RRVWRRVWRR...",
            "...RRRRRRRRRR...",
            "....DDDDDDDD....",
        ],
        [
            "..LRRRRRRRRRRL..",
            "..DRRWWDDWWRRD..",
            "...DDRRRRRRDD...",
            "....DDDDDDDD....",
        ],
        [
            ".LLRRRRRRRRRR...",
            ".D.RRWWDDWWRRD..",
            "...DDRRRRRRDD...",
            "....DDDDDDDD....",
        ],
        [
            "...RRRRRRRRRRLL.",
            "..DRRWWDDWWRR.D.",
            "...DDRRRRRRDD...",
            "....DDDDDDDD....",
        ],
        [
            "....DD....DD....",
            "....RR....RR....",
            "...LL......LL...",
            "................",
        ],
        [
            "...DD......DD...",
            "...RR......RR...",
            "..LL............",
            "................",
        ],
        [
            "....DD....DD....",
            ".....RR..RR.....",
            "............LL..",
            "................",
        ],
    )

    # 4) Minerva Dev — Coruja roxa com óculos dev ciano e bico dourado
    mascots["minerva_dev"] = make_sprite_frames(
        {
            "L": _hex("#d8c2ff"),
            "P": _hex("#b589ff"),
            "D": _hex("#7c4dff"),
            "G": _hex("#ffd166"),
            "C": _hex("#38bdf8"),
            "E": _hex("#0f172a"),
        },
        [
            "...PP......PP...",
            "...PPPPPPPPPP...",
            "..PPLLLLLLLLPP..",
            "..PCCCEPPCECCP..",
            "..PCECPGGECECP..",
            "..PCCCPGGPCCCP..",
            "...PPPPPPPPPP...",
            "...PPLLLLLLPP...",
        ],
        [
            "..DPPLLLLLLPPD..",
            "..DPPLLLLLLPPD..",
            "...DDPPPPPPDD...",
            "....DDDDDDDD....",
        ],
        [
            ".DDPPLLLLLLPPD..",
            "..DPPLLLLLLPPD..",
            "...DDPPPPPPDD...",
            "....DDDDDDDD....",
        ],
        [
            "..DPPLLLLLLPPDD.",
            "..DPPLLLLLLPPD..",
            "...DDPPPPPPDD...",
            "....DDDDDDDD....",
        ],
        [
            "....GG....GG....",
            "....GG....GG....",
            "...GGG....GGG...",
            "................",
        ],
        [
            "...GG......GG...",
            "...GG......GG...",
            "..GGG...........",
            "................",
        ],
        [
            "....GG....GG....",
            ".....GG..GG.....",
            "..........GGG...",
            "................",
        ],
    )

    # 5) Minerva (comum) — Coruja roxa com olhos dourados
    mascots["minerva"] = make_sprite_frames(
        {
            "L": _hex("#d8c2ff"),
            "P": _hex("#b589ff"),
            "D": _hex("#7c4dff"),
            "G": _hex("#ffd166"),
            "E": _hex("#0f172a"),
        },
        [
            "...PP......PP...",
            "...PPPPPPPPPP...",
            "..PPLLLLLLLLPP..",
            "..PPGGPPPPGGPP..",
            "..PPGEPGGEGEPP..",
            "..PPGGPGGPGGPP..",
            "...PPPPPPPPPP...",
            "...PPLLLLLLPP...",
        ],
        [
            "..DPPLLLLLLPPD..",
            "..DPPLLLLLLPPD..",
            "...DDPPPPPPDD...",
            "....DDDDDDDD....",
        ],
        [
            ".DDPPLLLLLLPPD..",
            "..DPPLLLLLLPPD..",
            "...DDPPPPPPDD...",
            "....DDDDDDDD....",
        ],
        [
            "..DPPLLLLLLPPDD.",
            "..DPPLLLLLLPPD..",
            "...DDPPPPPPDD...",
            "....DDDDDDDD....",
        ],
        [
            "....GG....GG....",
            "....GG....GG....",
            "...GGG....GGG...",
            "................",
        ],
        [
            "...GG......GG...",
            "...GG......GG...",
            "..GGG...........",
            "................",
        ],
        [
            "....GG....GG....",
            ".....GG..GG.....",
            "..........GGG...",
            "................",
        ],
    )

    # 6) Codex — Terminal retrô verde-esmeralda
    mascots["codex"] = make_sprite_frames(
        {
            "L": _hex("#86efac"),
            "G": _hex("#4ade80"),
            "D": _hex("#16a34a"),
            "V": _hex("#052e16"),
            "W": _hex("#dcfce7"),
        },
        [
            "................",
            "....LLLLLLLL....",
            "...GGGGGGGGGG...",
            "...GVVVVVVVVG...",
            "...GVWVVVVWVG...",
            "...GVVWVVWWVG...",
            "...GVVVVVVVVG...",
            "...DDDDDDDDDD...",
        ],
        [
            "..LGGGGGGGGGGL..",
            "..DGGDDDDDDGGD..",
            "...DDGGGGGGDD...",
            "....DDDDDDDD....",
        ],
        [
            ".LLGGGGGGGGGG...",
            ".D.GGDDDDDDGGD..",
            "...DDGGGGGGDD...",
            "....DDDDDDDD....",
        ],
        [
            "...GGGGGGGGGGLL.",
            "..DGGDDDDDDGG.D.",
            "...DDGGGGGGDD...",
            "....DDDDDDDD....",
        ],
        [
            "....DD....DD....",
            "....GG....GG....",
            "...LL......LL...",
            "................",
        ],
        [
            "...DD......DD...",
            "...GG......GG...",
            "..LL............",
            "................",
        ],
        [
            "....DD....DD....",
            ".....GG..GG.....",
            "............LL..",
            "................",
        ],
    )

    # 7) Gemini — Espírito índigo com estrela brilhante
    mascots["gemini"] = make_sprite_frames(
        {
            "W": _hex("#eef2ff"),
            "L": _hex("#a5b4fc"),
            "I": _hex("#818cf8"),
            "D": _hex("#4f46e5"),
            "E": _hex("#1e1b4b"),
        },
        [
            ".......WW.......",
            "......WWWW......",
            ".....LIIIIL.....",
            "...IIIIIIIIII...",
            "...IIEEIIEEII...",
            "...IIEEIIEEII...",
            "...IIIIIIIIII...",
            "....DDDDDDDD....",
        ],
        [
            "..LIIIIWWIIIIL..",
            "..DIIIWWWWIIID..",
            "...DDIIWWMMDD...".replace("M", "I"),
            "....DDDDDDDD....",
        ],
        [
            ".LLIIIIWWIIIIL..",
            ".D.IIIWWWWIIID..",
            "...DDIIWWMMDD...".replace("M", "I"),
            "....DDDDDDDD....",
        ],
        [
            "..LIIIIWWIIIILL.",
            "..DIIIWWWWIII.D.",
            "...DDIIWWMMDD...".replace("M", "I"),
            "....DDDDDDDD....",
        ],
        [
            "....DD....DD....",
            "....II....II....",
            "...LL......LL...",
            "................",
        ],
        [
            "...DD......DD...",
            "...II......II...",
            "..LL............",
            "................",
        ],
        [
            "....DD....DD....",
            ".....II..II.....",
            "............LL..",
            "................",
        ],
    )

    # 8) Generic / outros CLIs (prata/azul)
    mascots["generic"] = make_sprite_frames(
        {
            "L": _hex("#cbd5e1"),
            "M": _hex("#94a3b8"),
            "D": _hex("#475569"),
            "V": _hex("#0f172a"),
            "C": _hex("#7fc4ff"),
        },
        [
            ".......CC.......",
            "....LLLLLLLL....",
            "...MMMMMMMMMM...",
            "...MVVVVVVVVM...",
            "...MVCVVVVCVM...",
            "...MVVVVVVVVM...",
            "...MMMMMMMMMM...",
            "....DDDDDDDD....",
        ],
        [
            "..LMMMMMMMMMML..",
            "..DMMCCCCCCMMD..",
            "...DDMMMMMMDD...",
            "....DDDDDDDD....",
        ],
        [
            ".LLMMMMMMMMMML..",
            ".D.MMCCCCCCMMD..",
            "...DDMMMMMMDD...",
            "....DDDDDDDD....",
        ],
        [
            "..LMMMMMMMMMMLL.",
            "..DMMCCCCCCMM.D.",
            "...DDMMMMMMDD...",
            "....DDDDDDDD....",
        ],
        [
            "....DD....DD....",
            "....MM....MM....",
            "...LL......LL...",
            "................",
        ],
        [
            "...DD......DD...",
            "...MM......MM...",
            "..LL............",
            "................",
        ],
        [
            "....DD....DD....",
            ".....MM..MM.....",
            "............LL..",
            "................",
        ],
    )

    for name, frames in mascots.items():
        for state, (w, h, canvas) in frames.items():
            write_png(ASSETS_DIR / f"{name}_{state}.png", w, h, canvas)


def generate_helper():
    pal = {
        "Y": _hex("#fde047"),
        "C": _hex("#7fc4ff"),
        "D": _hex("#3b82f6"),
        "E": _hex("#0f172a"),
    }
    w, h, c = draw_grid(
        pal,
        [
            "....YY....",
            "..CCCCCC..",
            ".CCCCCCCC.",
            ".CCECCECC.",
            ".CCCCCCCC.",
            "..DDDDDD..",
            ".CCDDDDCC.",
            "..DDDDDD..",
            "..DD..DD..",
            "..........",
        ],
    )
    write_png(ASSETS_DIR / "helper.png", w, h, c)


def main():
    ASSETS_DIR.mkdir(parents=True, exist_ok=True)
    generate_studio_bg()
    generate_mascots()
    generate_helper()
    print(f"Sprites gerados em {ASSETS_DIR}")


if __name__ == "__main__":
    main()
