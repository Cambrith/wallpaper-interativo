"""Mascotes pixel-art 16x16 adicionais do estúdio de agentes (Codex oficial, DeepSeek, Copilot, Cursor, ChatGPT
e robôs com a cor de marca de cada agente CLI). Importado por gen_sprites.py."""


def _hex(s):
    s = s.lstrip("#")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), 255)


def _mix(c, other, t):
    return tuple(round(c[i] * (1 - t) + other[i] * t) for i in range(3)) + (255,)


def _frames(head, bodies):
    return {k: head.get(k, head["idle"]) + rows for k, rows in bodies.items()}


# ---------- Codex (pet oficial do app Codex: nuvem azul com tela ">_") ----------
CODEX_PAL = {
    "K": _hex("#111939"),  # contorno
    "H": _hex("#7dabf9"),  # brilho
    "B": _hex("#5884f5"),  # azul principal
    "M": _hex("#4e76ec"),  # meio-tom
    "S": _hex("#3957c3"),  # sombra
    "N": _hex("#222d66"),  # tela
    "C": _hex("#86efff"),  # texto ciano do terminal
}
_CODEX_HEAD_ON = [
    "....KKK..KKK....",
    "..KKHHHKKHBBKK..",
    ".KHHBBBBBBBBBMK.",
    "KHBBBBBBBBBBBBMK",
    "KBBKKKKKKKKKKBMK",
    "KBKNCNNNNNNNNKMK",
    "KBKNNCNNNNNNNKMK",
    "KBKNCNNNNCCCNKMK",
    "KMBKKKKKKKKKKMSK",
    ".KMMBBBBBBBBMSK.",
    "..KKSMMMMMMSKK..",
]
_CODEX_HEAD_BLINK = _CODEX_HEAD_ON[:7] + ["KBKNCNNNNNNNNKMK"] + _CODEX_HEAD_ON[8:]
CODEX_ROWS = {
    "idle": _CODEX_HEAD_ON
    + [
        "....KBBCCBBK....",
        "...KBBBBBBBBK...",
        "...KSMBBBBMSK...",
        "....KMMKKMMK....",
        "....KKK..KKK....",
    ],
    "walk1": _CODEX_HEAD_ON
    + [
        "....KBBCCBBK....",
        "...KBBBBBBBBK...",
        "...KSMBBBBMSK...",
        "...KMMK..KMMK...",
        "...KKK....KKK...",
    ],
    "walk2": _CODEX_HEAD_ON
    + [
        "....KBBCCBBK....",
        "...KBBBBBBBBK...",
        "...KSMBBBBMSK...",
        ".....KMMKMMK....",
        ".....KKKKKK.....",
    ],
    "work1": _CODEX_HEAD_ON
    + [
        "..KBKBBCCBBK....",
        "...KKBBBBBBBK...",
        "....KMBBBBMSK...",
        "....KMMKKMMK....",
        "....KKK..KKK....",
    ],
    "work2": _CODEX_HEAD_BLINK
    + [
        "....KBBCCBBKBK..",
        "...KBBBBBBBKK...",
        "...KSMBBBBMK....",
        "....KMMKKMMK....",
        "....KKK..KKK....",
    ],
}

# ---------- DeepSeek (baleia azul #4D6BFE) ----------
DEEPSEEK_PAL = {
    "K": _hex("#0b1a5c"),
    "B": _hex("#4d6bfe"),
    "H": _hex("#8ea2ff"),
    "S": _hex("#2f47c9"),
    "W": _hex("#e8edff"),
    "E": _hex("#0f172a"),
}
_DS_TOP = [
    "................",
    "..............KK",
    ".............KHK",
    "....KKKKKK..KBK.",
    "..KKHHHHHHKKKBK.",
    ".KHHBBBBBBBBBSK.",
    "KHBBBBBBBBBBBBK.",
    "KBBEBBBBBBBBBSK.",
    "KBBBBBBBBBBBBSK.",
    "KWWWBBBBBBBBSK..",
    ".KWWWWWWSSSSK...",
]
DEEPSEEK_ROWS = {
    "idle": _DS_TOP + ["..KKKKKKKKK.....", "..KSK...KSK.....", "..KK.....KK.....", "................", "................"],
    "walk1": _DS_TOP + ["..KKKKKKKKK.....", ".KSK.....KSK....", ".KK.......KK....", "................", "................"],
    "walk2": _DS_TOP + ["..KKKKKKKKK.....", "...KSK.KSK......", "...KK...KK......", "................", "................"],
    "work1": [r for r in _DS_TOP[:1]] + ["..............KK", ".............KHK", "....KKKKKK..KBK.", "..KKHHHHHHKKKBK.", ".KHHBBBBBBBBBSK.", "KHBBBBBBBBBBBBK.", "KBBEBBBBBBBBBSK.", "KBBBBBBBBBBBBSKW", "KWWWBBBBBBBBSKW.", ".KWWWWWWSSSSK..."]
    + ["..KKKKKKKKK.....", "..KSK...KSK.....", "..KK.....KK.....", "................", "................"],
    "work2": ["..............KK", ".............KHK", "............KBK.", "....KKKKKK..KBK.", "..KKHHHHHHKKKBK.", ".KHHBBBBBBBBBSK.", "KHBBBBBBBBBBBBK.", "KBBEBBBBBBBBBSK.", "KBBBBBBBBBBBBSK.", "KWWWBBBBBBBBSK..", ".KWWWWWWSSSSK..."]
    + ["..KKKKKKKKK.....", "..KSK...KSK.....", "..KK.....KK.....", "................", "................"],
}

# ---------- GitHub Copilot (capacete com óculos, roxo #8534F3) ----------
COPILOT_PAL = {
    "K": _hex("#1b0b3a"),
    "P": _hex("#8534f3"),
    "L": _hex("#b07bff"),
    "D": _hex("#5b1fb0"),
    "G": _hex("#f4f0ff"),
    "E": _hex("#0f172a"),
}
_CP_HEAD = [
    "................",
    "....KKKKKKKK....",
    "..KKLLLLLLLLKK..",
    ".KLPPPPPPPPPPDK.",
    "KLPKKKKPPKKKKPDK",
    "KPKGGGGKKGGGGKDK",
    "KPKGEEGKKGEEGKDK",
    "KPKGGGGKKGGGGKDK",
    "KDPKKKKPPKKKKPDK",
    ".KDPPPPPPPPPPDK.",
    "..KKDDDDDDDDKK..",
]
_CP_HEAD_BLINK = _CP_HEAD[:6] + ["KPKGGGGKKGGGGKDK"] + _CP_HEAD[7:]
COPILOT_ROWS = {
    "idle": _CP_HEAD + ["....KPPPPPPK....", "...KPPLLLLPPK...", "...KDPPPPPPDK...", "....KDDKKDDK....", "....KKK..KKK...."],
    "walk1": _CP_HEAD + ["....KPPPPPPK....", "...KPPLLLLPPK...", "...KDPPPPPPDK...", "...KDDK..KDDK...", "...KKK....KKK..."],
    "walk2": _CP_HEAD + ["....KPPPPPPK....", "...KPPLLLLPPK...", "...KDPPPPPPDK...", ".....KDDKDDK....", ".....KKKKKK....."],
    "work1": _CP_HEAD + ["..KPKPPPPPPK....", "...KKPLLLLPPK...", "....KPPPPPPDK...", "....KDDKKDDK....", "....KKK..KKK...."],
    "work2": _CP_HEAD_BLINK + ["....KPPPPPPKPK..", "...KPPLLLLPKK...", "...KDPPPPPPK....", "....KDDKKDDK....", "....KKK..KKK...."],
}

# ---------- Cursor (cubo isométrico grafite) ----------
CURSOR_PAL = {
    "K": _hex("#0a0a0a"),
    "T": _hex("#f2f2f2"),
    "L": _hex("#9ca3af"),
    "D": _hex("#3f3f46"),
    "C": _hex("#ffffff"),
    "E": _hex("#0f172a"),
}
_CU_HEAD = [
    "................",
    ".......KK.......",
    ".....KKTTKK.....",
    "...KKTTTTTTKK...",
    ".KKTTTTTTTTTTKK.",
    "KLLKKTTTTTTKKDDK",
    "KLLLLKKTTKKDDDDK",
    "KLLELLLKKDDEDDDK",
    "KLLLLLLKKDDDDDDK",
    ".KKLLLLKKDDDDKK.",
    "...KKLLKKDDKK...",
]
CURSOR_ROWS = {
    "idle": _CU_HEAD + [".....KKKKKK.....", "....KDDDDDDK....", "....KDDDDDDK....", "....KDDKKDDK....", "....KKK..KKK...."],
    "walk1": _CU_HEAD + [".....KKKKKK.....", "....KDDDDDDK....", "....KDDDDDDK....", "...KDDK..KDDK...", "...KKK....KKK..."],
    "walk2": _CU_HEAD + [".....KKKKKK.....", "....KDDDDDDK....", "....KDDDDDDK....", ".....KDDKDDK....", ".....KKKKKK....."],
    "work1": _CU_HEAD + ["..KTKKKKKKK.....", "...KKDDDDDDK....", "....KDDDDDDK....", "....KDDKKDDK....", "....KKK..KKK...."],
    "work2": _CU_HEAD + [".....KKKKKKKTK..", "....KDDDDDDKK...", "....KDDDDDDK....", "....KDDKKDDK....", "....KKK..KKK...."],
}

# ---------- ChatGPT (flor/nó verde-azulado #10A37F) ----------
CHATGPT_PAL = {
    "K": _hex("#06261d"),
    "G": _hex("#10a37f"),
    "L": _hex("#5fd3b0"),
    "D": _hex("#0b7a5e"),
    "W": _hex("#ecfdf5"),
    "E": _hex("#0f172a"),
}
_GP_HEAD = [
    "................",
    ".....KKKKKK.....",
    "...KKLLLLLLKK...",
    "..KLLGWWWWGLDK..",
    ".KLGWWGGGGWWGDK.",
    ".KLWWGEGGEGWWDK.",
    ".KGWGGGGGGGGWDK.",
    ".KGWWGGEEGGWWDK.",
    ".KDGWWGGGGWWGDK.",
    "..KDDGWWWWGDDK..",
    "...KKDDDDDDKK...",
]
CHATGPT_ROWS = {
    "idle": _GP_HEAD + [".....KGGGGK.....", "....KGLLLLGK....", "....KDGGGGDK....", "....KDDKKDDK....", "....KKK..KKK...."],
    "walk1": _GP_HEAD + [".....KGGGGK.....", "....KGLLLLGK....", "....KDGGGGDK....", "...KDDK..KDDK...", "...KKK....KKK..."],
    "walk2": _GP_HEAD + [".....KGGGGK.....", "....KGLLLLGK....", "....KDGGGGDK....", ".....KDDKDDK....", ".....KKKKKK....."],
    "work1": _GP_HEAD + ["...KGKGGGGK.....", "....KKLLLLGK....", ".....KGGGGDK....", "....KDDKKDDK....", "....KKK..KKK...."],
    "work2": _GP_HEAD + [".....KGGGGKGK...", "....KGLLLLKK....", "....KDGGGGK.....", "....KDDKKDDK....", "....KKK..KKK...."],
}

# ---------- robôs com a cor de marca (agentes CLI sem mascote próprio) ----------
BRAND_ROBOTS = {
    "opencode": "#8bd47e",
    "hermes": "#f2c14e",
    "goose": "#f59e0b",
    "windsurf": "#14b8a6",
    "kiro": "#9046ff",
    "warp": "#01a4ff",
    "perplexity": "#20b8cd",
    "mistral": "#fa520f",
    "qwen": "#615ced",
    "pi": "#c08af0",
    "aider": "#14c08a",
    "grok": "#d4d4d8",
    "cline": "#e879f9",
    "amp": "#f43f5e",
}
_ROBOT_HEAD = [
    ".......AA.......",
    "....LLLLLLLL....",
    "...MMMMMMMMMM...",
    "...MMVVVVVVMM...",
    "...MMVAVVAVMM...",
    "...MMVVVVVVMM...",
    "...MMMMMMMMMM...",
    "....DDDDDDDD....",
]
ROBOT_ROWS = {
    "idle": _ROBOT_HEAD + ["..LMMMMMMMMMML..", "..DMMAAAAAAMMD..", "...DDMMMMMMDD...", "....DDDDDDDD....", "....DD....DD....", "....MM....MM....", "...LL......LL...", "................"],
    "work1": _ROBOT_HEAD + [".LLMMMMMMMMMML..", ".D.MMAAAAAAMMD..", "...DDMMMMMMDD...", "....DDDDDDDD....", "....DD....DD....", "....MM....MM....", "...LL......LL...", "................"],
    "work2": _ROBOT_HEAD + ["..LMMMMMMMMMMLL.", "..DMMAAAAAAMM.D.", "...DDMMMMMMDD...", "....DDDDDDDD....", "....DD....DD....", "....MM....MM....", "...LL......LL...", "................"],
    "walk1": _ROBOT_HEAD + ["..LMMMMMMMMMML..", "..DMMAAAAAAMMD..", "...DDMMMMMMDD...", "....DDDDDDDD....", "...DD......DD...", "...MM......MM...", "..LL............", "................"],
    "walk2": _ROBOT_HEAD + ["..LMMMMMMMMMML..", "..DMMAAAAAAMMD..", "...DDMMMMMMDD...", "....DDDDDDDD....", "....DD....DD....", ".....MM..MM.....", "............LL..", "................"],
}


def robot_palette(brand_hex):
    b = _hex(brand_hex)
    white = (255, 255, 255)
    black = (10, 14, 26)
    return {
        "L": _mix(b, white, 0.55),
        "M": _mix(b, black, 0.18),
        "D": _mix(b, black, 0.55),
        "A": _mix(b, white, 0.35),
        "V": _hex("#0f172a"),
    }


def extra_mascots():
    """Devolve {nome: (paleta, {pose: linhas})}."""
    out = {
        "codex": (CODEX_PAL, CODEX_ROWS),
        "deepseek": (DEEPSEEK_PAL, DEEPSEEK_ROWS),
        "copilot": (COPILOT_PAL, COPILOT_ROWS),
        "cursor": (CURSOR_PAL, CURSOR_ROWS),
        "chatgpt": (CHATGPT_PAL, CHATGPT_ROWS),
    }
    for name, color in BRAND_ROBOTS.items():
        out[name] = (robot_palette(color), ROBOT_ROWS)
    return out
