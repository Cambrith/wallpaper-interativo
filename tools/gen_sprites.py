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


def make_full_frames(palette, frames_dict):
    out = {}
    for k, rows in frames_dict.items():
        assert len(rows) == 16 and all(len(r) == 16 for r in rows), f"Frame {k} inválido"
        out[k] = draw_grid(palette, rows)
    return out


def generate_mascots():
    mascots = {}

    # 1) Claude Code — Claw'd oficial (terracota #d97757, corpo retangular, bracinhos laterais e 4 patas)
    claude_pal = {
        "L": _hex("#f3a688"),
        "O": _hex("#d97757"),
        "M": _hex("#c46345"),
        "S": _hex("#9e472d"),
        "D": _hex("#5c2617"),
        "E": _hex("#0f172a"),
        "W": _hex("#fef3c7"),
    }
    mascots["claude"] = make_full_frames(
        claude_pal,
        {
            "idle": [
                "................",
                "..LLLLLLLLLLLL..",
                "..LOOOOOOOOOOM..",
                "..OOEEOOOOEEOM..",
                "..OOEEOOOOEEOM..",
                "LLOOOOOOOOOOOOMM",
                "OOOOOOOOOOOOOOMM",
                "SSOOOOOOOOOOOOSS",
                "..OOOOOOOOOOOO..",
                "..SSDSSDDSSDSS..",
                "..OO.OO..OO.OO..",
                "..OO.OO..OO.OO..",
                "..SS.SS..SS.SS..",
                "..DD.DD..DD.DD..",
                "................",
                "................",
            ],
            "work1": [
                "................",
                "..LLLLLLLLLLLL..",
                "..LOOOOOOOOOOM..",
                "WLOOEEOOOOEEOM..",
                "OOOOEEOOOOEEOM..",
                "..OOOOOOOOOOOO..",
                "..OOOOOOOOOOOOMM",
                "..OOOOOOOOOOOOSS",
                "..OOOOOOOOOOOO..",
                "..SSDSSDDSSDSS..",
                "..OO.OO..OO.OO..",
                "..OO.OO..OO.OO..",
                "..SS.SS..SS.SS..",
                "..DD.DD..DD.DD..",
                "................",
                "................",
            ],
            "work2": [
                "..LLLLLLLLLLLL..",
                "..LOOOOOOOOOOM..",
                "..OOEEOOOOEEOMLW",
                "..OOEEOOOOEEOMOO",
                "..OOOOOOOOOOOO..",
                "MMOOOOOOOOOOOO..",
                "SSOOOOOOOOOOOO..",
                "..OOOOOOOOOOOO..",
                "..SSDSSDDSSDSS..",
                "..OO.OO..OO.OO..",
                "..OO.OO..OO.OO..",
                "..SS.SS..SS.SS..",
                "..DD.DD..DD.DD..",
                "................",
                "................",
                "................",
            ],
            "walk1": [
                "................",
                "..LLLLLLLLLLLL..",
                "..LOOOOOOOOOOM..",
                "..OOEEOOOOEEOM..",
                "..OOEEOOOOEEOM..",
                "LLOOOOOOOOOOOO..",
                "OOOOOOOOOOOOOOMM",
                "SSOOOOOOOOOOOOMM",
                "..OOOOOOOOOOOO..",
                "..SSDSSDDSSDSS..",
                "..OO.SS..SS.OO..",
                "..OO.DD..DD.OO..",
                "..SS........SS..",
                "..DD........DD..",
                "................",
                "................",
            ],
            "walk2": [
                "................",
                "................",
                "..LLLLLLLLLLLL..",
                "..LOOOOOOOOOOM..",
                "..OOEEOOOOEEOM..",
                "..OOEEOOOOEEOM..",
                "..OOOOOOOOOOOOMM",
                "LLOOOOOOOOOOOOSS",
                "SSOOOOOOOOOOOO..",
                "..OOOOOOOOOOOO..",
                "..SSDSSDDSSDSS..",
                "..SS.OO..OO.SS..",
                "..DD.OO..OO.DD..",
                ".....SS..SS.....",
                ".....DD..DD.....",
                "................",
            ],
        },
    )

    # 2) Antigravity — Arco "A" arco-íris oficial (vermelho/laranja no topo -> verde/ciano -> pernas azuis)
    ag_pal = {
        "R": _hex("#ef4444"),
        "A": _hex("#f59e0b"),
        "G": _hex("#22c55e"),
        "C": _hex("#06b6d4"),
        "B": _hex("#3b82f6"),
        "D": _hex("#1d4ed8"),
        "E": _hex("#0b1220"),
        "W": _hex("#f8fafc"),
    }
    ag_head = [
        "......RRRR......",
        ".....RRRRRR.....",
        "....RAAAAAAR....",
        "....AAAGGGAA....",
        "...GGGCCCCGGG...",
        "...CCEECCEECC...",
        "...CCEWCCEWCC...",
        "...CCCCCCCCCC...",
    ]
    mascots["antigravity"] = make_full_frames(
        ag_pal,
        {
            "idle": ag_head + [
                "..BBBBBBBBBBBB..",
                "..BBBB....BBBB..",
                "..DDD......DDD..",
                "..DDD......DDD..",
                "..BBB......BBB..",
                "..DDD......DDD..",
                "................",
                "................",
            ],
            "work1": [
                "......RRRR......",
                ".....RRRRRR.....",
                "....RAAAAAAR....",
                "...AAAAGGGAAA...",
                "...GGGCCCCGGG...",
                "..CCCEECCEECCC..",
                "..CCCEWCCEWCCC..",
                "...CCCCCCCCCC...",
                ".WBBBBBBBBBBBB..",
                "..BBBB....BBBB..",
                "..DDD......DDD..",
                "..DDD......DDD..",
                "..BBB......BBB..",
                "................",
                "................",
                "................",
            ],
            "work2": [
                "......RRRR......",
                ".....RRRRRR.....",
                "....RAAAAAAR....",
                "....AAAGGGAA....",
                "...GGGCCCCGGG...",
                "...CCEECCEECC...",
                "...CCEWCCEWCC...",
                "...CCCCCCCCCC...",
                "..BBBBBBBBBBBBW.",
                "..BBBB....BBBB..",
                "..DDD......DDD..",
                "..DDD......DDD..",
                "..BBB......BBB..",
                "................",
                "................",
                "................",
            ],
            "walk1": ag_head + [
                "..BBBBBBBBBBBB..",
                "..BBBB....BBBB..",
                ".DDD........DDD.",
                ".BBB........DDD.",
                ".DDD............",
                "................",
                "................",
                "................",
            ],
            "walk2": ag_head + [
                "..BBBBBBBBBBBB..",
                "..BBBB....BBBB..",
                "..DDD......DDD..",
                "...DDD....BBB...",
                "..........DDD...",
                "................",
                "................",
                "................",
            ],
        },
    )

    # 3) Nod (io.n8n.Nod) — Anel rosa-coral sobre fundo escuro + bolinha branca no canto superior direito
    nod_pal = {
        "K": _hex("#1e1e26"),
        "S": _hex("#121218"),
        "P": _hex("#ff7096"),
        "L": _hex("#ff9ebb"),
        "D": _hex("#e11d48"),
        "W": _hex("#ffffff"),
        "E": _hex("#f8fafc"),
    }
    nod_top = [
        "...........WWW..",
        "..KKKKKKKKWWWW..",
        ".KKKKLLLLKKWWKK.",
        ".KKKPPPPPPKKKKK.",
        ".KKPPKKKKPPKKKK.",
        ".KKPKKEEKPPKKKK.",
        ".KKPKKEEKPPKKKK.",
        ".KKPPKKKKPPKKKK.",
    ]
    mascots["nod"] = make_full_frames(
        nod_pal,
        {
            "idle": nod_top + [
                ".KKKPPPPPPKKKKK.",
                ".KKKKDDDDKKKKKK.",
                "..KKKKKKKKKKKK..",
                "....SS....SS....",
                "....PP....PP....",
                "....DD....DD....",
                "................",
                "................",
            ],
            "work1": nod_top + [
                ".KKKPPPPPPKKKKK.",
                "PKKKKDDDDKKKKKK.",
                "L.KKKKKKKKKKKK..",
                "....SS....SS....",
                "....PP....PP....",
                "....DD....DD....",
                "................",
                "................",
            ],
            "work2": nod_top + [
                ".KKKPPPPPPKKKKK.",
                ".KKKKDDDDKKKKKP.",
                "..KKKKKKKKKKKK.L",
                "....SS....SS....",
                "....PP....PP....",
                "....DD....DD....",
                "................",
                "................",
            ],
            "walk1": nod_top + [
                ".KKKPPPPPPKKKKK.",
                ".KKKKDDDDKKKKKK.",
                "..KKKKKKKKKKKK..",
                "...SS......SS...",
                "...PP......PP...",
                "..DD............",
                "................",
                "................",
            ],
            "walk2": nod_top + [
                ".KKKPPPPPPKKKKK.",
                ".KKKKDDDDKKKKKK.",
                "..KKKKKKKKKKKK..",
                "....SS....SS....",
                ".....PP..PP.....",
                "..........DD....",
                "................",
                "................",
            ],
        },
    )

    # 4) Minerva (comum) — Coruja oficial de minerva_dev/mascot.py (#38bdf8, #0284c7, #7dd3fc, bico #fbbf24)
    min_pal = {
        "L": _hex("#7dd3fc"),
        "M": _hex("#38bdf8"),
        "S": _hex("#0284c7"),
        "G": _hex("#e0f2fe"),
        "E": _hex("#0f172a"),
        "B": _hex("#fbbf24"),
        "T": _hex("#d97706"),
    }
    mascots["minerva"] = make_full_frames(
        min_pal,
        {
            "idle": [
                "..LL........LL..",
                "...MMM....MMM...",
                "..MMMMMMMMMMMM..",
                "..MMGGMMMMGGMM..",
                "..MMGEMMMMGEMM..",
                ".SMMMMBBBMMMMMS.",
                ".SMMMMMTTMMMMMS.",
                ".SSMMMMGGMMMMSS.",
                "..SSMMMMMMMMSS..",
                "...SSMMMMMMSS...",
                "....SSSSSSSS....",
                ".....BB..BB.....",
                "....TT....TT....",
                "................",
                "................",
                "................",
            ],
            "work1": [
                "LL............LL",
                ".MMMM......MMMM.",
                "LMMMMMMMMMMMMMML",
                "SMMGGMMMMMMGGMMS",
                ".MMGEMMMMMMGEMM.",
                ".SMMMMBBBMMMMMS.",
                "..SSMMMTTMMMSS..",
                "...SSMMGGMMSS...",
                "....SSSSSSSS....",
                ".....BB..BB.....",
                "....TT....TT....",
                "................",
                "................",
                "................",
                "................",
                "................",
            ],
            "work2": [
                "..LL........LL..",
                "...MMM....MMM...",
                "..MMMMMMMMMMMM..",
                "..MMGGMMMMGGMM..",
                "..MMGEMMMMGEMM..",
                "SSMMMMBBBMMMMMSS",
                "LMMMMMMTTMMMMMML",
                ".SSMMMMGGMMMMSS.",
                "..SSMMMMMMMMSS..",
                "...SSMMMMMMSS...",
                "....SSSSSSSS....",
                ".....BB..BB.....",
                "....TT....TT....",
                "................",
                "................",
                "................",
            ],
            "walk1": [
                "..LL........LL..",
                "...MMM....MMM...",
                "..MMMMMMMMMMMM..",
                "..MMGGMMMMGGMM..",
                "..MMGEMMMMGEMM..",
                ".SMMMMBBBMMMMMS.",
                ".SMMMMMTTMMMMMS.",
                ".SSMMMMGGMMMMSS.",
                "..SSMMMMMMMMSS..",
                "...SSMMMMMMSS...",
                "....SSSSSSSS....",
                "....BB....BB....",
                "...TT...........",
                "................",
                "................",
                "................",
            ],
            "walk2": [
                "..LL........LL..",
                "...MMM....MMM...",
                "..MMMMMMMMMMMM..",
                "..MMGGMMMMGGMM..",
                "..MMGEMMMMGEMM..",
                ".SMMMMBBBMMMMMS.",
                ".SMMMMMTTMMMMMS.",
                ".SSMMMMGGMMMMSS.",
                "..SSMMMMMMMMSS..",
                "...SSMMMMMMSS...",
                "....SSSSSSSS....",
                ".....BB..BB.....",
                "..........TT....",
                "................",
                "................",
                "................",
            ],
        },
    )

    # 5) Minerva Dev — Mesma coruja oficial (#38bdf8) com visor dev escuro/menta
    mdev_pal = dict(min_pal)
    mdev_pal["V"] = _hex("#34d399")
    mascots["minerva_dev"] = make_full_frames(
        mdev_pal,
        {
            "idle": [
                "..LL........LL..",
                "...MMM....MMM...",
                "..MMMMMMMMMMMM..",
                ".MEEEEMMMMEEEEM.",
                ".MEVVEEMMEEVVEM.",
                ".SEEEEMBBMEEEES.",
                ".SMMMMMTTMMMMMS.",
                ".SSMMMMGGMMMMSS.",
                "..SSMMMMMMMMSS..",
                "...SSMMMMMMSS...",
                "....SSSSSSSS....",
                ".....BB..BB.....",
                "....TT....TT....",
                "................",
                "................",
                "................",
            ],
            "work1": [
                "LL............LL",
                ".MMMM......MMMM.",
                "LMMMMMMMMMMMMMML",
                "SEEEEMMMMMMEEEES",
                ".MEVVEEMMEEVVEM.",
                ".SEEEEMBBMEEEES.",
                "..SSMMMTTMMMSS..",
                "...SSMMGGMMSS...",
                "....SSSSSSSS....",
                ".....BB..BB.....",
                "....TT....TT....",
                "................",
                "................",
                "................",
                "................",
                "................",
            ],
            "work2": [
                "..LL........LL..",
                "...MMM....MMM...",
                "..MMMMMMMMMMMM..",
                ".MEEEEMMMMEEEEM.",
                ".MEVVEEMMEEVVEM.",
                "SSEEEEMBBMEEEESS",
                "LMMMMMMTTMMMMMML",
                ".SSMMMMGGMMMMSS.",
                "..SSMMMMMMMMSS..",
                "...SSMMMMMMSS...",
                "....SSSSSSSS....",
                ".....BB..BB.....",
                "....TT....TT....",
                "................",
                "................",
                "................",
            ],
            "walk1": [
                "..LL........LL..",
                "...MMM....MMM...",
                "..MMMMMMMMMMMM..",
                ".MEEEEMMMMEEEEM.",
                ".MEVVEEMMEEVVEM.",
                ".SEEEEMBBMEEEES.",
                ".SMMMMMTTMMMMMS.",
                ".SSMMMMGGMMMMSS.",
                "..SSMMMMMMMMSS..",
                "...SSMMMMMMSS...",
                "....SSSSSSSS....",
                "....BB....BB....",
                "...TT...........",
                "................",
                "................",
                "................",
            ],
            "walk2": [
                "..LL........LL..",
                "...MMM....MMM...",
                "..MMMMMMMMMMMM..",
                ".MEEEEMMMMEEEEM.",
                ".MEVVEEMMEEVVEM.",
                ".SEEEEMBBMEEEES.",
                ".SMMMMMTTMMMMMS.",
                ".SSMMMMGGMMMMSS.",
                "..SSMMMMMMMMSS..",
                "...SSMMMMMMSS...",
                "....SSSSSSSS....",
                ".....BB..BB.....",
                "..........TT....",
                "................",
                "................",
                "................",
            ],
        },
    )

    # 6) Codex CLI (OpenAI) — Cubo terminal esmeralda/menta com >_
    mascots["codex"] = make_sprite_frames(
        {
            "L": _hex("#6ee7b7"),
            "G": _hex("#10a37f"),
            "D": _hex("#065f46"),
            "V": _hex("#0a1612"),
            "W": _hex("#a7f3d0"),
        },
        [
            "................",
            "...LLLLLLLLLL...",
            "..GGGGGGGGGGGG..",
            "..GGVVVVVVVVGG..",
            "..GGVWVVVVVVGG..",
            "..GGVVWVVWWVGG..",
            "..GGVVVVVVVVGG..",
            "..DDDDDDDDDDDD..",
        ],
        [
            "..LGGGGGGGGGGL..",
            "..DGGWWDDWWGGD..",
            "...DDGGGGGGDD...",
            "....DDDDDDDD....",
        ],
        [
            ".LLGGGGGGGGGG...",
            ".D.GGWWDDWWGGD..",
            "...DDGGGGGGDD...",
            "....DDDDDDDD....",
        ],
        [
            "...GGGGGGGGGGLL.",
            "..DGGWWDDWWGG.D.",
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

    # 7) Gemini CLI — Estrela 4 pontas com gradiente azul -> violeta -> ciano
    gem_pal = {
        "W": _hex("#e0e7ff"),
        "C": _hex("#38bdf8"),
        "B": _hex("#4285f4"),
        "P": _hex("#8b5cf6"),
        "D": _hex("#4338ca"),
        "E": _hex("#0f172a"),
    }
    gem_head = [
        ".......WW.......",
        "......CCCC......",
        ".....CCBBCC.....",
        "....BBBBBBBB....",
        "..WBBBEBBBEBPP..",
        ".CCBBBEBBBEBPPP.",
        "..BBBBBBBBPPPP..",
        "....PPPPPPPP....",
    ]
    mascots["gemini"] = make_full_frames(
        gem_pal,
        {
            "idle": gem_head + [
                ".....PPPPPP.....",
                "......DDDD......",
                ".......DD.......",
                "....DD....DD....",
                "....BB....BB....",
                "...CC......CC...",
                "................",
                "................",
            ],
            "work1": gem_head + [
                ".W...PPPPPP.....",
                ".....DDDDDD.....",
                "......DDDD......",
                "....DD....DD....",
                "....BB....BB....",
                "...CC......CC...",
                "................",
                "................",
            ],
            "work2": gem_head + [
                ".....PPPPPP...W.",
                ".....DDDDDD.....",
                "......DDDD......",
                "....DD....DD....",
                "....BB....BB....",
                "...CC......CC...",
                "................",
                "................",
            ],
            "walk1": gem_head + [
                ".....PPPPPP.....",
                "......DDDD......",
                ".......DD.......",
                "...DD......DD...",
                "...BB......BB...",
                "..CC............",
                "................",
                "................",
            ],
            "walk2": gem_head + [
                ".....PPPPPP.....",
                "......DDDD......",
                ".......DD.......",
                "....DD....DD....",
                ".....BB..BB.....",
                "..........CC....",
                "................",
                "................",
            ],
        },
    )

    # 8) Genérico (Copilot / Cursor / DeepSeek) — Robo azul-aço elegante
    mascots["generic"] = make_sprite_frames(
        {
            "L": _hex("#cbd5e1"),
            "M": _hex("#64748b"),
            "D": _hex("#334155"),
            "C": _hex("#7fc4ff"),
            "V": _hex("#0f172a"),
        },
        [
            ".......CC.......",
            "....LLLLLLLL....",
            "...MMMMMMMMMM...",
            "...MMVVVVVVMM...",
            "...MMVCVVCVMM...",
            "...MMVVVVVVMM...",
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
