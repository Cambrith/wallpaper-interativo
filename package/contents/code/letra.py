#!/usr/bin/env python3
"""letra.py <arquivo de áudio>: imprime a letra sincronizada (LRC) da música em JSON, ou "".
Procura, nesta ordem: <pasta>/.letras/<nome>.lrc, <pasta>/<nome>.lrc e a letra embutida no arquivo
(só se tiver marcas de tempo [mm:ss])."""
import json
import re
import subprocess
import sys
from pathlib import Path

f = Path(sys.argv[1])
text = ""
for cand in (f.parent / ".letras" / (f.stem + ".lrc"), f.with_suffix(".lrc")):
    if cand.exists():
        text = cand.read_text(errors="replace")
        break
if not text:
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format_tags:stream_tags", "-of", "json", str(f)],
                         capture_output=True, text=True).stdout
    try:
        j = json.loads(out)
        tags = dict(j.get("format", {}).get("tags", {}))
        for st in j.get("streams", []):
            tags.update(st.get("tags", {}))
        for k, v in tags.items():
            if k.lower().startswith(("lyrics", "unsyncedlyrics", "syncedlyrics")) and re.search(r"\[\d+:\d+", v):
                text = v
                break
    except ValueError:
        pass
if not re.search(r"\[\d+:\d+(?:\.\d+)?\]", text):
    text = ""
else:
    text = text.replace("\r\n", "\n")
print(json.dumps(text[:60000], ensure_ascii=False))
