#!/usr/bin/env python3
"""
Biblioteca de músicas do papel de parede: lista as faixas com seus dados, organiza (capa oficial,
álbum e ano), edita uma faixa à mão e gerencia playlists (subpastas).

Subcomandos (cada um imprime JSON):
  listar    <pasta>                    todas as faixas com título, artista, álbum, ano, capa e playlist
  organizar <pasta> [--forcar]         busca a capa oficial e grava capa, álbum e ano em cada arquivo
  editar    <arquivo> --artista A --titulo T [--album B] [--playlist NOME] [--raiz PASTA] [--sem-busca]
                                       grava os dados que você digitou, busca a capa e move de playlist
  criar     <pasta> <nome>             cria uma playlist (subpasta)
  medir     <pasta>                    mede o volume (EBU R128 / LUFS) das faixas novas, para a normalização
  letras    <pasta>                    busca letras sincronizadas no LRCLIB (só se você ligar a opção)
  favoritar <arquivo> --valor 0|1      marca ou desmarca a faixa como favorita (tag WP_FAVORITE)
  atraso-letra <arquivo> --segundos S  ajusta o deslocamento da letra sincronizada (-15 a +15 s)
  agrupar   <pasta> --por artista|album organiza faixas soltas em subpastas por artista ou álbum
  otimizar  <pasta> [--bitrate 160] [--remover-originais]
                                       converte arquivos pesados (FLAC/WAV) para Opus mantendo alta qualidade
  limpar-originais <pasta>             remove backups de .originais/ para liberar espaço em disco

Fonte das capas: MusicBrainz (busca) + Cover Art Archive. Letras (opcional): LRCLIB. Serviços abertos,
sem conta e sem chave. Só são enviados o artista, o título, o álbum e a duração. Nada mais sai do computador.

- Antes de alterar um arquivo, guarda uma cópia em <pasta>/.originais/.
- FLAC, MP3 e M4A recebem a capa embutida. OGG, OPUS, WEBM e WAV não aceitam capa embutida
  pelo ffmpeg: a capa vai para <pasta>/.capas/<nome>.jpg (o papel de parede lê de lá).
- Dados que você digitou ficam marcados (WP_MANUAL) e o "organizar" automático nunca os sobrescreve.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

UA = "CambrithWallpaper/1.0 (papel de parede local)"
AUDIO = {".mp3", ".ogg", ".opus", ".flac", ".m4a", ".aac", ".wav", ".webm", ".aiff"}
EMBUTE = {".flac", ".mp3", ".m4a"}
HEAVY_EXT = {".flac", ".wav", ".aiff"}
_last = [0.0]
CACHE = Path.home() / ".cache" / "cambrith-wallpaper" / "tags.json"
OFFSETS_FILE = Path.home() / ".cache" / "cambrith-wallpaper" / "lyric_offsets.json"
FAVORITES_FILE = Path.home() / ".config" / "cambrith-wallpaper" / "favorites.json"


def _load_json_dict(path):
    try:
        data = json.loads(Path(path).read_text())
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def _save_json_dict(path, data):
    p = Path(path)
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False))
    os.replace(tmp, p)


def _load_offsets(offsets_file=OFFSETS_FILE):
    return _load_json_dict(offsets_file)


def _save_offsets(data, offsets_file=OFFSETS_FILE):
    _save_json_dict(offsets_file, data)


def _load_favorites(favorites_file=FAVORITES_FILE):
    return _load_json_dict(favorites_file)


def _save_favorites(data, favorites_file=FAVORITES_FILE):
    _save_json_dict(favorites_file, data)


def _sanitize_name(name):
    s = re.sub(r"[\\/:*?\"<>|]", " ", str(name or "")).strip().strip(".")
    return re.sub(r"\s{2,}", " ", s)[:60]


def _is_heavy(path, size_bytes):
    ext = path.suffix.lower()
    return ext in HEAVY_EXT or (ext != ".opus" and size_bytes > 10_000_000)


def _originals_dirs(folder):
    dirs = [folder / ".originais"]
    if folder.exists():
        for d in sorted(folder.iterdir()):
            if d.is_dir() and not d.name.startswith("."):
                dirs.append(d / ".originais")
    return [d for d in dirs if d.is_dir()]


def _originals_bytes(folder):
    total = 0
    for od in _originals_dirs(folder):
        for f in od.iterdir():
            if f.is_file():
                try:
                    total += f.stat().st_size
                except OSError:
                    pass
    return total


def _move_track_and_sidecars(src, dest_dir, offsets_file=OFFSETS_FILE, favorites_file=FAVORITES_FILE):
    dest_dir.mkdir(parents=True, exist_ok=True)
    novo = dest_dir / src.name
    if novo.exists():
        raise RuntimeError("Já existe um arquivo com esse nome no destino")
    folder = src.parent
    shutil.move(str(src), str(novo))
    side = folder / ".capas" / (src.stem + ".jpg")
    if side.exists():
        (dest_dir / ".capas").mkdir(exist_ok=True)
        shutil.move(str(side), str(dest_dir / ".capas" / side.name))
    lrc_hidden = folder / ".letras" / (src.stem + ".lrc")
    if lrc_hidden.exists():
        (dest_dir / ".letras").mkdir(exist_ok=True)
        shutil.move(str(lrc_hidden), str(dest_dir / ".letras" / lrc_hidden.name))
    lrc_side = folder / (src.stem + ".lrc")
    if lrc_side.exists():
        shutil.move(str(lrc_side), str(dest_dir / lrc_side.name))
    offsets = _load_offsets(offsets_file)
    if str(src) in offsets:
        offsets[str(novo)] = offsets.pop(str(src))
        _save_offsets(offsets, offsets_file)
    favorites = _load_favorites(favorites_file)
    if str(src) in favorites:
        favorites[str(novo)] = favorites.pop(str(src))
        _save_favorites(favorites, favorites_file)
    return novo


def get(url, binary=False, timeout=20):
    # MusicBrainz pede no máximo 1 requisição por segundo; 503 = devagar, tenta de novo
    for attempt in range(6):
        wait = 1.1 - (time.time() - _last[0])
        if wait > 0:
            time.sleep(wait)
        _last[0] = time.time()
        req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                data = r.read()
            return data if binary else json.loads(data)
        except urllib.error.HTTPError as e:
            if e.code != 503 or attempt == 5:
                raise
            time.sleep(4 * (attempt + 1))


def tags_of(path):
    return probe(path)["tags"]


JUNK = re.compile(r"[\[(][^\])]*(official|video|audio|lyric|clipe|clip|hd|hq|4k|visuali[sz]er|remaster|ao vivo)[^\])]*[\])]",
                  re.I)


def clean(s):
    s = JUNK.sub("", s)
    s = re.sub(r"\s+-\s+Topic$", "", s, flags=re.I)
    return re.sub(r"\s{2,}", " ", s).strip(" -–—_")


def candidates(path, tags):
    """pares (artista, título) possíveis. Nomes baixados vêm como "Artista - Música" ou "Música - Artista";
    na dúvida tenta as duas ordens na busca."""
    artist, title = clean(tags.get("artist", "")), clean(tags.get("title", ""))
    if artist and title and " - " not in title:
        return [(artist, title)]
    text = title if " - " in title else clean(path.stem)
    if " - " in text:
        a, b = (x.strip() for x in text.split(" - ", 1))
        pairs = [(a, b), (b, a)]
        if artist:                      # artista da tag decide a ordem
            pairs = [p for p in pairs if norm(p[0]) == norm(artist)] or pairs
        return pairs
    return [(artist, text)] if artist else []


def lucene(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def norm(s):
    return "".join(ch for ch in s.casefold() if ch.isalnum())


def pick_release(artist, title):
    """lançamentos candidatos, do mais "original" para o menos: primeiro álbum de estúdio
    oficial em que a música saiu; depois single/EP; coletâneas e ao vivo ficam por último."""
    q = f"recording:{lucene(title)} AND artist:{lucene(artist)}"
    url = "https://musicbrainz.org/ws/2/recording?" + urllib.parse.urlencode({"query": q, "fmt": "json", "limit": 100})
    recs = [r for r in get(url).get("recordings", []) if r.get("score", 0) >= 90 and norm(r.get("title", "")) == norm(title)]
    # gravação de estúdio primeiro (sem "live", "demo", "remix"... na descrição), depois as mais lançadas
    def studio(r):
        d = (r.get("disambiguation") or "").casefold()
        return 0 if not d else (2 if any(w in d for w in ("live", "ao vivo", "demo", "remix", "acoustic", "instrumental", "cover")) else 1)
    recs.sort(key=lambda r: (studio(r), -len(r.get("releases", []))))
    cands = []
    releases = []
    for rec in recs[:3]:
        offset = 0
        while offset < 400:
            burl = "https://musicbrainz.org/ws/2/release?" + urllib.parse.urlencode(
                {"recording": rec["id"], "status": "official", "type": "album|single|ep", "inc": "release-groups",
                 "fmt": "json", "limit": 100, "offset": offset})
            page = get(burl)
            releases += page.get("releases", [])
            offset += 100
            if offset >= page.get("release-count", 0):
                break
    if True:
        for rel in releases:
            rg = rel.get("release-group", {})
            prim = rg.get("primary-type") or ""
            sec = rg.get("secondary-types") or []
            date = rg.get("first-release-date") or rel.get("date") or "9999"
            kind = 0 if prim == "Album" and not sec else (1 if prim in ("Single", "EP") and not sec else 2)
            cands.append(((kind, date), rel, rg))
    cands.sort(key=lambda c: c[0])
    seen, out = set(), []
    for _, rel, rg in cands:
        if rg.get("id") not in seen:
            seen.add(rg.get("id"))
            out.append((rel, rg))
    return out


def fetch_cover(rel, rg):
    for url in (f"https://coverartarchive.org/release-group/{rg['id']}/front-1200",
                f"https://coverartarchive.org/release/{rel['id']}/front-1200",
                f"https://coverartarchive.org/release-group/{rg['id']}/front"):
        try:
            data = get(url, binary=True, timeout=40)
            if len(data) > 5000:
                return data
        except urllib.error.HTTPError as e:
            if e.code != 404:
                raise
    return None


def write_file(path, cover_jpg, meta, folder):
    """grava tags (e a capa, se houver). Sem capa nova, a capa embutida atual é mantida."""
    backup_dir = folder / ".originais"
    backup_dir.mkdir(exist_ok=True)
    backup = backup_dir / path.name
    if not backup.exists():
        shutil.copy2(path, backup)

    ext = path.suffix.lower()
    md = []
    for k, v in meta.items():
        md += ["-metadata", f"{k}={v}"]
    tmp = path.with_name(".tmp-organizar" + ext)
    if ext in EMBUTE:
        cmd = ["ffmpeg", "-v", "error", "-nostdin", "-y", "-i", str(path)]
        if cover_jpg:
            cmd += ["-i", str(cover_jpg), "-map", "0:a", "-map", "1:v", "-c", "copy", "-disposition:v:0", "attached_pic"]
        else:
            cmd += ["-map", "0", "-c", "copy"]
        if ext == ".mp3":
            cmd += ["-id3v2_version", "3"]
            if cover_jpg:
                cmd += ["-metadata:s:v", "title=Album cover", "-metadata:s:v", "comment=Cover (front)"]
        cmd += md + [str(tmp)]
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode != 0 or not tmp.exists() or tmp.stat().st_size < 1000:
            tmp.unlink(missing_ok=True)
            raise RuntimeError(r.stderr.strip()[-300:] or "ffmpeg falhou")
        tmp.replace(path)
    else:
        if cover_jpg:
            caps = folder / ".capas"
            caps.mkdir(exist_ok=True)
            shutil.copyfile(cover_jpg, caps / (path.stem + ".jpg"))
        r = subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-y", "-i", str(path), "-map", "0:a", "-c", "copy"]
                           + md + [str(tmp)], capture_output=True, text=True)
        if r.returncode == 0 and tmp.exists() and tmp.stat().st_size > 1000:
            tmp.replace(path)
        else:
            tmp.unlink(missing_ok=True)


def normalize_cover(data):
    """JPEG de até 1200 px, alta qualidade; devolve o caminho de um arquivo temporário."""
    src = tempfile.NamedTemporaryFile(suffix=".src", delete=False)
    src.write(data)
    src.close()
    out = tempfile.NamedTemporaryFile(suffix=".jpg", delete=False)
    out.close()
    try:
        subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-y", "-i", src.name, "-frames:v", "1",
                        "-vf", "scale='min(1200,iw)':-2", "-q:v", "2", out.name], check=True)
    finally:
        os.unlink(src.name)
    return out.name


def audio_files(folder):
    """arquivos soltos e os das subpastas (playlists); pastas e arquivos ocultos ficam de fora."""
    return sorted(p for p in folder.rglob("*")
                  if p.is_file() and p.suffix.lower() in AUDIO
                  and not any(part.startswith(".") for part in p.relative_to(folder).parts)
                  and len(p.relative_to(folder).parts) <= 2)


def cmd_listar(folder, offsets_file=OFFSETS_FILE, favorites_file=FAVORITES_FILE):
    try:
        cache = json.loads(CACHE.read_text())
    except (OSError, ValueError):
        cache = {}
    offsets = _load_offsets(offsets_file)
    favorites = _load_favorites(favorites_file)
    fresh, out = {}, []
    total_bytes, heavy_count = 0, 0
    for p in audio_files(folder):
        st = p.stat()
        key = str(p)
        c = cache.get(key)
        if not (c and c.get("v") == 2 and c.get("mt") == st.st_mtime_ns and c.get("sz") == st.st_size):
            old = c or {}
            c = {"v": 2, "mt": st.st_mtime_ns, "sz": st.st_size, **probe(p)}
            old_sz = int(old.get("sz") or 0)
            same_audio = (old_sz == st.st_size) or (
                old_sz > 0 and abs(st.st_size - old_sz) < 65536
                and abs(float(c.get("duration") or 0.0) - float(old.get("duration") or 0.0)) < 0.05
            )
            if same_audio and "lufs" in old:   # só as tags mudaram: o áudio é o mesmo
                c["lufs"] = old["lufs"]
        fresh[key] = c
        t = c["tags"]
        rel = p.relative_to(folder).parts
        sidecar = (p.parent / ".capas" / (p.stem + ".jpg")).exists()
        title, artist, album = t.get("title", ""), t.get("artist", ""), t.get("album", "")
        total_bytes += st.st_size
        if _is_heavy(p, st.st_size):
            heavy_count += 1
        fav_entry = favorites.get(key)
        is_fav = bool(fav_entry) if fav_entry is not None else (t.get("wp_favorite") == "1")
        out.append({
            "lufs": c.get("lufs"),
            "path": key, "list": rel[0] if len(rel) > 1 else "", "name": p.stem,
            "title": title, "artist": artist, "album": album, "year": str(t.get("date", ""))[:4],
            "cover": bool(c["pic"] or sidecar),
            "complete": bool(title and artist and album and (c["pic"] or sidecar)),
            "manual": bool(t.get("wp_manual")),
            "favorite": is_fav,
            "lyric_offset": float(offsets.get(key, 0.0)),
            "size_bytes": st.st_size,
        })
    CACHE.parent.mkdir(parents=True, exist_ok=True)
    CACHE.write_text(json.dumps(fresh))
    pastas = sorted(d.name for d in folder.iterdir() if d.is_dir() and not d.name.startswith("."))
    print(json.dumps({
        "faixas": out,
        "playlists": pastas,
        "total_bytes": total_bytes,
        "heavy_count": heavy_count,
        "originals_bytes": _originals_bytes(folder),
    }, ensure_ascii=False))


# ---------- medir volume (normalização) ----------
def loudness(path, tags):
    """volume integrado em LUFS. Usa ReplayGain se o arquivo já tiver (referência -18 LUFS)."""
    rg = tags.get("replaygain_track_gain")
    if rg:
        m = re.match(r"\s*([-+]?\d+(?:\.\d+)?)", rg)
        if m:
            return round(-18.0 - float(m.group(1)), 2)
    r = subprocess.run(["ffmpeg", "-nostdin", "-hide_banner", "-nostats", "-vn", "-sn", "-i", str(path),
                        "-af", "ebur128=framelog=quiet", "-f", "null", "-"], capture_output=True, text=True)
    m = re.findall(r"I:\s+(-?\d+(?:\.\d+)?) LUFS", r.stderr)
    return float(m[-1]) if m else None


def cmd_medir(folder):
    try:
        cache = json.loads(CACHE.read_text())
    except (OSError, ValueError):
        cache = {}
    done = 0
    for p in audio_files(folder):
        c = cache.get(str(p))
        if not c or "lufs" in c:
            continue
        c["lufs"] = loudness(p, c.get("tags", {}))
        done += 1
        CACHE.write_text(json.dumps(cache))    # grava a cada faixa: dá para interromper sem perder
    print(json.dumps({"ok": True, "medidas": done}, ensure_ascii=False))


# ---------- letras sincronizadas oficiais (LRCLIB, word-sync e auto-offset de silêncio) ----------
_LRC_LINE_RE = re.compile(r"\[(\d+):(\d+(?:\.\d+)?)\]\s*(.*)")
_LRC_WORD_RE = re.compile(r"<(\d+):(\d+(?:\.\d+)?)>")
_FEAT_RE = re.compile(r"\s*[\(\[]\s*(?:feat\.?|ft\.?|with)\s+[^\)\]]+[\)\]]", re.I)


def _norm_lyric_meta(s):
    s = re.sub(r"[^\w\s]", " ", str(s or "").casefold())
    return " ".join(s.split())


def _fmt_lrc_ms(ms):
    ms = max(0, int(round(float(ms))))
    mm = ms // 60000
    ss = (ms % 60000) / 1000.0
    return f"{mm:02d}:{ss:06.3f}"


def _unquote_yaml_str(s):
    s = str(s or "").strip()
    if len(s) >= 2 and s[0] == "'" and s[-1] == "'":
        return s[1:-1].replace("''", "'")
    if len(s) >= 2 and s[0] == '"' and s[-1] == '"':
        return s[1:-1].replace('\\"', '"').replace("\\\\", "\\")
    return s


def _parse_lrclib_lyricsfile(text):
    if not text or not isinstance(text, str):
        return []
    lines = []
    cur_line = None
    cur_word = None
    in_lines = False
    in_words = False
    line_indent = None

    for raw in text.splitlines():
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        indent = len(raw) - len(raw.lstrip(" "))
        stripped = raw.strip()

        if not in_lines:
            if stripped == "lines:":
                in_lines = True
            elif stripped == "lines: []":
                return []
            continue

        # Novo bloco de topo encerraria "lines:" se houvesse
        if indent == 0 and not stripped.startswith("- ") and stripped.endswith(":"):
            break

        if stripped.startswith("- ") and (line_indent is None or indent <= line_indent):
            if cur_word and cur_line:
                cur_line["words"].append(cur_word)
                cur_word = None
            if cur_line:
                lines.append(cur_line)
            line_indent = indent
            in_words = False
            cur_line = {"text": "", "start_ms": -1, "end_ms": -1, "words": []}
            rest = stripped[2:].strip()
            if rest.startswith("text:"):
                cur_line["text"] = _unquote_yaml_str(rest[5:]).strip()
            continue

        if cur_line is None:
            continue

        if stripped == "words:":
            in_words = True
            continue
        if stripped == "words: []":
            in_words = False
            continue

        if in_words and stripped.startswith("- ") and indent > (line_indent or 0):
            if cur_word:
                cur_line["words"].append(cur_word)
            cur_word = {"text": "", "start_ms": -1}
            rest = stripped[2:].strip()
            if rest.startswith("text:"):
                cur_word["text"] = _unquote_yaml_str(rest[5:]).strip()
            continue

        if in_words and cur_word is not None:
            if stripped.startswith("text:"):
                cur_word["text"] = _unquote_yaml_str(stripped[5:]).strip()
                continue
            if stripped.startswith("start_ms:"):
                try:
                    cur_word["start_ms"] = int(round(float(stripped[9:].strip())))
                except ValueError:
                    pass
                continue
            # Saiu de words se indent voltou ao nível dos campos da linha
            if indent <= (line_indent or 0) + 2:
                if cur_word:
                    cur_line["words"].append(cur_word)
                    cur_word = None
                in_words = False

        if stripped.startswith("text:"):
            cur_line["text"] = _unquote_yaml_str(stripped[5:]).strip()
        elif stripped.startswith("start_ms:"):
            try:
                cur_line["start_ms"] = int(round(float(stripped[9:].strip())))
            except ValueError:
                pass
        elif stripped.startswith("end_ms:"):
            try:
                cur_line["end_ms"] = int(round(float(stripped[7:].strip())))
            except ValueError:
                pass

    if cur_word and cur_line:
        cur_line["words"].append(cur_word)
    if cur_line:
        lines.append(cur_line)
    return lines


def _words_are_sane(words, start_ms, end_ms):
    clean_words = [w for w in (words or []) if w.get("text") and int(w.get("start_ms", -1)) >= 0]
    if not clean_words:
        return False
    if len(clean_words) == 1:
        return end_ms > clean_words[0]["start_ms"] + 150
    for i in range(1, len(clean_words)):
        if clean_words[i]["start_ms"] < clean_words[i - 1]["start_ms"]:
            return False
    last_s = clean_words[-1]["start_ms"]
    eff_end = end_ms if end_ms > last_s else (last_s + 250)
    span = eff_end - clean_words[0]["start_ms"]
    if span < max(450, len(clean_words) * 120):
        return False
    gaps = [clean_words[i]["start_ms"] - clean_words[i - 1]["start_ms"] for i in range(1, len(clean_words))]
    collapsed = sum(1 for g in gaps if g < 55)
    return collapsed <= 0.45 * len(gaps)


def _lyricsfile_to_elrc(lines_or_text):
    lines = _parse_lrclib_lyricsfile(lines_or_text) if isinstance(lines_or_text, str) else list(lines_or_text or [])
    out = []
    valid_count = 0
    for ln in lines:
        txt = " ".join(str(ln.get("text") or "").split())
        start_ms = int(ln.get("start_ms", -1))
        end_ms = int(ln.get("end_ms", -1))
        if start_ms < 0 or not txt:
            continue
        low = txt.casefold()
        if low in ("instrumental", "♪", "...") or low.startswith(("letra:", "lyrics:", "composed by")):
            continue
        valid_count += 1
        words = [
            {"text": " ".join(str(w.get("text") or "").split()), "start_ms": int(w.get("start_ms", -1))}
            for w in (ln.get("words") or [])
        ]
        words = [w for w in words if w["text"] and w["start_ms"] >= 0]
        if _words_are_sane(words, start_ms, end_ms):
            line_start = min(start_ms, words[0]["start_ms"]) if start_ms >= 0 else words[0]["start_ms"]
            last_s = words[-1]["start_ms"]
            line_end = end_ms if end_ms > last_s + 80 else (last_s + 300)
            parts = [f"<{_fmt_lrc_ms(w['start_ms'])}>{w['text']}" for w in words]
            out.append(f"[{_fmt_lrc_ms(line_start)}]{' '.join(parts)}<{_fmt_lrc_ms(line_end)}>")
        else:
            out.append(f"[{_fmt_lrc_ms(start_ms)}] {txt}")
    return "\n".join(out) if valid_count >= 3 else ""


def _is_valid_synced_lrc(lrc_text):
    if not lrc_text:
        return False
    valid_lines = 0
    for line in str(lrc_text).splitlines():
        m = _LRC_LINE_RE.search(line)
        if not m:
            continue
        body = _LRC_WORD_RE.sub("", m.group(3)).strip()
        if not body:
            continue
        low = body.casefold()
        if low in ("instrumental", "♪", "...") or low.startswith(("letra:", "lyrics:", "composed by")):
            continue
        valid_lines += 1
    return valid_lines >= 3


def _has_word_sync_lrc(lrc_text):
    if not lrc_text:
        return False
    ws_lines = 0
    for line in str(lrc_text).splitlines():
        if _LRC_LINE_RE.search(line) and _LRC_WORD_RE.search(line):
            ws_lines += 1
    return ws_lines >= 3


def _candidate_to_lrc(cand):
    if not isinstance(cand, dict):
        return "", False
    lf = cand.get("lyricsfile") or ""
    if lf:
        elrc = _lyricsfile_to_elrc(lf)
        if _is_valid_synced_lrc(elrc) and _has_word_sync_lrc(elrc):
            return elrc, True
    synced = (cand.get("syncedLyrics") or "").strip()
    if _is_valid_synced_lrc(synced):
        return synced, _has_word_sync_lrc(synced)
    if lf:
        elrc = _lyricsfile_to_elrc(lf)
        if _is_valid_synced_lrc(elrc):
            return elrc, _has_word_sync_lrc(elrc)
    return "", False


def _score_lrclib_candidate(cand, artist, title, album, duration):
    if not isinstance(cand, dict) or cand.get("instrumental"):
        return -1.0
    lrc, has_ws = _candidate_to_lrc(cand)
    if not lrc:
        return -1.0
    cand_dur = float(cand.get("duration") or 0.0)
    if duration > 0 and cand_dur > 0 and abs(cand_dur - duration) > 8.0:
        return -1.0

    score = 10.0
    na, nt, nal = _norm_lyric_meta(artist), _norm_lyric_meta(title), _norm_lyric_meta(album)
    ca = _norm_lyric_meta(cand.get("artistName"))
    ct = _norm_lyric_meta(cand.get("trackName"))
    cal = _norm_lyric_meta(cand.get("albumName"))

    if nt and ct == nt:
        score += 35.0
    elif nt and (nt in ct or ct in nt):
        score += 18.0
    else:
        return -1.0

    if na and ca == na:
        score += 30.0
    elif na and (na in ca or ca in na):
        score += 14.0
    else:
        return -1.0

    if nal and cal:
        if cal == nal:
            score += 15.0
        elif nal in cal or cal in nal:
            score += 7.0

    if duration > 0 and cand_dur > 0:
        score += max(0.0, (8.0 - abs(cand_dur - duration)) * 3.0)

    if has_ws:
        score += 18.0
    return score


def _detect_leading_silence(audio_path):
    try:
        r = subprocess.run(
            ["ffmpeg", "-nostdin", "-hide_banner", "-nostats", "-i", str(audio_path),
             "-t", "10", "-af", "silencedetect=noise=-42dB:d=0.25", "-f", "null", "-"],
            capture_output=True, text=True, timeout=8,
        )
    except (OSError, subprocess.SubprocessError):
        return 0.0
    start = None
    for line in r.stderr.splitlines():
        ms = re.search(r"silence_start:\s*([0-9.]+)", line)
        if ms:
            val = float(ms.group(1))
            start = val if val <= 0.05 else None
            continue
        me = re.search(r"silence_end:\s*([0-9.]+)", line)
        if me and start is not None:
            end_s = float(me.group(1))
            if 0.30 <= end_s <= 6.0:
                return end_s
            return 0.0
    return 0.0


def _apply_leading_silence_offset(lrc_text, leading_silence, local_dur=0.0, cand_dur=0.0):
    if not lrc_text or leading_silence < 0.30:
        return lrc_text
    if re.search(r"^\s*\[offset\s*:", lrc_text, re.I | re.M):
        return lrc_text
    stamps = [int(m[0]) * 60 + float(m[1]) for m in _LRC_LINE_RE.findall(lrc_text)]
    if not stamps:
        return lrc_text
    first_t = min(stamps)
    should_shift = (first_t < leading_silence + 0.15) or (
        cand_dur > 0 and local_dur > 0 and (local_dur - cand_dur) >= (leading_silence - 0.35)
    )
    if not should_shift:
        return lrc_text
    off_ms = int(round(leading_silence * 1000))
    return f"[offset:-{off_ms}]\n{lrc_text}"


def fetch_official_lyrics(artist, title, album="", duration=0.0, get_fn=get, return_meta=False):
    c_artist = clean(str(artist or "").strip())
    c_title = clean(str(title or "").strip())
    c_album = clean(str(album or "").strip())
    if not (c_artist and c_title):
        return ("", 0.0, False) if return_meta else ""

    best_score = -1.0
    best_lrc = ""
    best_dur = 0.0
    best_ws = False

    # 1) Tentativa exata via /api/get (inclui duração para evitar versões erradas)
    q_get = {"artist_name": c_artist, "track_name": c_title}
    if c_album:
        q_get["album_name"] = c_album
    if duration and duration > 0:
        q_get["duration"] = int(round(duration))
    try:
        exact = get_fn("https://lrclib.net/api/get?" + urllib.parse.urlencode(q_get))
        sc = _score_lrclib_candidate(exact, c_artist, c_title, c_album, duration)
        if sc >= 40.0:
            lrc, has_ws = _candidate_to_lrc(exact)
            best_score = sc
            best_lrc = lrc
            best_dur = float(exact.get("duration") or 0.0)
            best_ws = has_ws
            if has_ws:
                return (best_lrc, best_dur, True) if return_meta else best_lrc
    except (urllib.error.URLError, OSError, ValueError):
        pass

    # 2) Busca ranqueada via /api/search (priorizando hasWordSync real e duração exata)
    queries = [{"artist_name": c_artist, "track_name": c_title}]
    if c_album:
        queries[0]["album_name"] = c_album
        queries.append({"artist_name": c_artist, "track_name": c_title})
    no_feat = _FEAT_RE.sub("", c_title).strip()
    if no_feat and no_feat != c_title:
        queries.append({"artist_name": c_artist, "track_name": no_feat})

    for q in queries:
        try:
            results = get_fn("https://lrclib.net/api/search?" + urllib.parse.urlencode(q))
        except (urllib.error.URLError, OSError, ValueError):
            continue
        for cand in (results or []):
            sc = _score_lrclib_candidate(cand, c_artist, q["track_name"], c_album, duration)
            if sc > best_score:
                lrc, has_ws = _candidate_to_lrc(cand)
                if lrc:
                    best_score = sc
                    best_lrc = lrc
                    best_dur = float(cand.get("duration") or 0.0)
                    best_ws = has_ws
        if best_score >= 75.0 and best_ws:
            break
    if best_score < 25.0:
        return ("", 0.0, False) if return_meta else ""
    return (best_lrc, best_dur, best_ws) if return_meta else best_lrc


def _resolve_track_meta(p, cache):
    c = cache.get(str(p)) or {}
    t = dict(c.get("tags") or {})
    dur = float(c.get("duration") or 0.0)
    if not t or dur <= 0:
        info = probe(p)
        t = info["tags"]
        dur = info.get("duration", 0.0)
    artist = t.get("artist", "")
    title = t.get("title", "")
    if not (artist and title):
        pairs = candidates(p, t)
        if pairs:
            artist = artist or pairs[0][0]
            title = title or pairs[0][1]
    return artist, title, t.get("album", ""), dur


def cmd_letras(folder, force=False):
    try:
        cache = json.loads(CACHE.read_text())
    except (OSError, ValueError):
        cache = {}
    found = 0
    checked = 0
    for p in audio_files(folder):
        lrc_dir = p.parent / ".letras"
        target = lrc_dir / (p.stem + ".lrc")
        side = p.with_suffix(".lrc")
        if not force and (target.exists() or side.exists()):
            continue
        checked += 1
        artist, title, album, dur = _resolve_track_meta(p, cache)
        lrc, cand_dur, _has_ws = fetch_official_lyrics(artist, title, album=album, duration=dur, return_meta=True)
        if lrc:
            leading = _detect_leading_silence(p)
            lrc = _apply_leading_silence_offset(lrc, leading, local_dur=dur, cand_dur=cand_dur)
            lrc_dir.mkdir(exist_ok=True)
            target.write_text(lrc + "\n", encoding="utf-8")
            found += 1
    print(json.dumps({"ok": True, "letras": found, "verificadas": checked}, ensure_ascii=False))


def cmd_buscar_letra(arquivo, force=True):
    p = Path(arquivo).expanduser()
    if not p.exists():
        print(json.dumps({"ok": False, "erro": "Arquivo não encontrado"}, ensure_ascii=False))
        return
    try:
        cache = json.loads(CACHE.read_text())
    except (OSError, ValueError):
        cache = {}
    lrc_dir = p.parent / ".letras"
    target = lrc_dir / (p.stem + ".lrc")
    if not force and (target.exists() or p.with_suffix(".lrc").exists()):
        print(json.dumps({"ok": True, "encontrada": True, "ja_existia": True}, ensure_ascii=False))
        return
    artist, title, album, dur = _resolve_track_meta(p, cache)
    lrc, cand_dur, has_ws = fetch_official_lyrics(artist, title, album=album, duration=dur, return_meta=True)
    if not lrc:
        print(json.dumps({"ok": True, "encontrada": False}, ensure_ascii=False))
        return
    leading = _detect_leading_silence(p)
    lrc = _apply_leading_silence_offset(lrc, leading, local_dur=dur, cand_dur=cand_dur)
    lrc_dir.mkdir(exist_ok=True)
    target.write_text(lrc + "\n", encoding="utf-8")
    print(json.dumps({"ok": True, "encontrada": True, "origem": "LRCLIB", "palavra_a_palavra": bool(has_ws)}, ensure_ascii=False))


def probe(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries",
                          "format=duration:format_tags:stream=codec_type:stream_tags:stream_disposition=attached_pic",
                          "-of", "json", str(path)], capture_output=True, text=True).stdout
    try:
        j = json.loads(out)
    except ValueError:
        j = {}
    tags = {}
    for s_ in j.get("streams", []):                       # OPUS/OGG guardam os dados no fluxo de áudio
        if s_.get("codec_type", "audio") == "audio" or not tags:
            tags.update({k.lower(): v for k, v in s_.get("tags", {}).items()})
    tags.update({k.lower(): v for k, v in j.get("format", {}).get("tags", {}).items()})
    pic = any(s.get("codec_type") == "video" and s.get("disposition", {}).get("attached_pic") for s in j.get("streams", []))
    try:
        duration = float(j.get("format", {}).get("duration") or 0.0)
    except (TypeError, ValueError):
        duration = 0.0
    return {"tags": tags, "pic": pic, "duration": duration}


# ---------- criar playlist ----------
def cmd_criar(folder, name):
    name = _sanitize_name(name)
    if not name:
        print(json.dumps({"ok": False, "erro": "Nome inválido"}, ensure_ascii=False))
        return
    d = folder / name
    if d.exists():
        print(json.dumps({"ok": False, "erro": "Já existe uma playlist com esse nome"}, ensure_ascii=False))
        return
    d.mkdir(parents=True)
    print(json.dumps({"ok": True, "nome": name}, ensure_ascii=False))


# ---------- editar uma faixa ----------
def find_cover(artist, title, album=""):
    """(capa, release, release-group) da melhor correspondência; se o álbum foi informado, prefere o dele."""
    cands = pick_release(artist, title)
    if album:
        exact = [c for c in cands if norm(c[1].get("title", "")) == norm(album) or norm(c[0].get("title", "")) == norm(album)]
        cands = exact + [c for c in cands if c not in exact] if exact else cands
    for rel, rg in cands[:6]:
        cover = fetch_cover(rel, rg)
        if cover:
            return cover, rel, rg
    return None, None, None


def cmd_editar(args):
    path = Path(args.arquivo)
    folder = path.parent
    meta = {"artist": args.artista.strip(), "title": args.titulo.strip(), "album": (args.album or "").strip(),
            "WP_MANUAL": "1"}
    msg = "Dados salvos"
    cover_path = None
    if not args.sem_busca and meta["artist"] and meta["title"]:
        try:
            cover, rel, rg = find_cover(meta["artist"], meta["title"], meta["album"])
        except (urllib.error.URLError, TimeoutError, OSError):
            cover, rel, rg = None, None, None
            msg = "Dados salvos (sem internet para buscar a capa)"
        if cover:
            cover_path = normalize_cover(cover)
            meta["MUSICBRAINZ_RELEASEGROUPID"] = rg["id"]
            meta["MUSICBRAINZ_ALBUMID"] = rel["id"]
            if not meta["album"]:
                meta["album"] = rg.get("title") or rel.get("title", "")
            date = (rg.get("first-release-date") or rel.get("date") or "")[:4]
            if date:
                meta["date"] = date
            msg = "Dados e capa oficial salvos"
        elif msg == "Dados salvos":
            msg = "Dados salvos (capa oficial não encontrada)"
    write_file(path, cover_path, meta, folder)
    if cover_path:
        os.unlink(cover_path)
    # mover de playlist
    if args.playlist is not None and args.raiz:
        if "/" in args.playlist or args.playlist.startswith("."):
            raise RuntimeError("Nome de playlist inválido")
        raiz = Path(args.raiz)
        dest = raiz / args.playlist if args.playlist else raiz
        dest.mkdir(parents=True, exist_ok=True)
        if dest.resolve() != folder.resolve():
            _move_track_and_sidecars(path, dest)
            msg += " · movida"
    print(json.dumps({"ok": True, "mensagem": msg, "capa": bool(cover_path)}, ensure_ascii=False))


def cmd_organizar(folder, force):
    files = audio_files(folder)
    res = {"organizadas": 0, "ja_estavam": 0, "nao_encontradas": 0, "erros": 0}
    for i, path in enumerate(files):
        line = {"i": i + 1, "total": len(files), "arquivo": path.name}
        try:
            tags = tags_of(path)
            if (tags.get("musicbrainz_releasegroupid") or tags.get("wp_manual")) and not force:
                res["ja_estavam"] += 1
                line["estado"] = "ja_estava"
                print(json.dumps(line, ensure_ascii=False), flush=True)
                continue
            cover, chosen, artist, title = None, None, "", ""
            for artist, title in candidates(path, tags):
                for rel, rg in pick_release(artist, title)[:6]:
                    cover = fetch_cover(rel, rg)
                    if cover:
                        chosen = (rel, rg)
                        break
                if cover:
                    break
            line.update(artista=artist, titulo=title)
            if not cover:
                res["nao_encontradas"] += 1
                line["estado"] = "nao_encontrada"
            else:
                rel, rg = chosen
                cp = normalize_cover(cover)
                meta = {"artist": artist, "title": title, "album": rg.get("title") or rel.get("title", ""),
                        "MUSICBRAINZ_RELEASEGROUPID": rg["id"], "MUSICBRAINZ_ALBUMID": rel["id"]}
                date = (rg.get("first-release-date") or rel.get("date") or "")[:4]
                if date:
                    meta["date"] = date
                write_file(path, cp, meta, path.parent)
                os.unlink(cp)
                res["organizadas"] += 1
                line.update(estado="organizada", album=meta["album"], ano=meta.get("date", ""))
        except Exception as e:  # noqa: BLE001 — uma música com problema não para as outras
            res["erros"] += 1
            line.update(estado="erro", erro=str(e)[:200])
        print(json.dumps(line, ensure_ascii=False), flush=True)
    print(json.dumps({"fim": res}, ensure_ascii=False), flush=True)


# ---------- favoritar ----------
def cmd_favoritar(arquivo, valor, favorites_file=FAVORITES_FILE):
    path = Path(arquivo)
    if not path.is_file():
        raise RuntimeError("Arquivo não encontrado")
    fav = str(valor).strip() in ("1", "true", "True", "sim")
    favorites = _load_favorites(favorites_file)
    favorites[str(path)] = fav
    _save_favorites(favorites, favorites_file)
    print(json.dumps({"ok": True, "favorite": fav}, ensure_ascii=False))


# ---------- atraso da letra sincronizada ----------
def cmd_atraso_letra(arquivo, segundos, offsets_file=OFFSETS_FILE):
    key = str(Path(arquivo))
    val = max(-15.0, min(15.0, round(float(segundos), 1)))
    offsets = _load_offsets(offsets_file)
    if abs(val) < 0.05:
        offsets.pop(key, None)
        val = 0.0
    else:
        offsets[key] = val
    _save_offsets(offsets, offsets_file)
    print(json.dumps({"ok": True, "offset": val}, ensure_ascii=False))


# ---------- organizar faixas soltas em pastas por artista ou álbum ----------
def cmd_agrupar(folder, por, offsets_file=OFFSETS_FILE, favorites_file=FAVORITES_FILE):
    loose = sorted(
        p for p in folder.iterdir()
        if p.is_file() and p.suffix.lower() in AUDIO and not p.name.startswith(".")
    )
    movidas, ignoradas = 0, 0
    pastas_criadas = set()
    for p in loose:
        tags = tags_of(p)
        if por == "album":
            alvo = clean(tags.get("album", ""))
        else:
            alvo = clean(tags.get("artist", ""))
            if not alvo:
                cands = candidates(p, tags)
                alvo = cands[0][0] if cands and cands[0][0] else ""
        nome_pasta = _sanitize_name(alvo)
        if not nome_pasta:
            ignoradas += 1
            continue
        dest = folder / nome_pasta
        if (dest / p.name).exists():
            ignoradas += 1
            continue
        _move_track_and_sidecars(p, dest, offsets_file=offsets_file, favorites_file=favorites_file)
        movidas += 1
        pastas_criadas.add(nome_pasta)
    print(json.dumps({"ok": True, "movidas": movidas, "pastas": len(pastas_criadas), "ignoradas": ignoradas}, ensure_ascii=False))


# ---------- otimizar espaço convertendo para Opus ----------
def cmd_otimizar(folder, bitrate=160, remover_originais=False, offsets_file=OFFSETS_FILE, favorites_file=FAVORITES_FILE):
    bitrate = 128 if int(bitrate) <= 128 else 160
    offsets = _load_offsets(offsets_file)
    offsets_dirty = False
    favorites = _load_favorites(favorites_file)
    favorites_dirty = False
    convertidas, erros, economizados = 0, 0, 0

    for p in audio_files(folder):
        try:
            old_size = p.stat().st_size
        except OSError:
            continue
        if not _is_heavy(p, old_size):
            continue
        target = p.with_suffix(".opus")
        if target.exists() and target != p:
            continue

        caps_dir = p.parent / ".capas"
        cover_file = caps_dir / (p.stem + ".jpg")
        if not cover_file.exists():
            caps_dir.mkdir(exist_ok=True)
            subprocess.run(
                ["ffmpeg", "-v", "error", "-nostdin", "-y", "-i", str(p), "-an", "-map", "0:v:0", "-frames:v", "1", str(cover_file)],
                capture_output=True,
                text=True,
            )
            if cover_file.exists() and cover_file.stat().st_size < 1000:
                cover_file.unlink(missing_ok=True)

        tmp = p.with_name(".tmp-opt.opus")
        cmd = [
            "ffmpeg", "-v", "error", "-nostdin", "-y", "-i", str(p),
            "-vn", "-c:a", "libopus", "-b:a", f"{bitrate}k", "-vbr", "on", "-compression_level", "10",
            "-map_metadata", "0", str(tmp),
        ]
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode != 0 or not tmp.exists() or tmp.stat().st_size < 4096:
            tmp.unlink(missing_ok=True)
            erros += 1
            continue

        new_size = tmp.stat().st_size
        tmp.replace(target)
        if str(p) in offsets:
            offsets[str(target)] = offsets.pop(str(p))
            offsets_dirty = True
        if str(p) in favorites:
            favorites[str(target)] = favorites.pop(str(p))
            favorites_dirty = True

        if remover_originais:
            p.unlink(missing_ok=True)
            economizados += max(0, old_size - new_size)
        else:
            orig_dir = p.parent / ".originais"
            orig_dir.mkdir(exist_ok=True)
            backup = orig_dir / p.name
            if backup.exists():
                p.unlink(missing_ok=True)
            else:
                shutil.move(str(p), str(backup))
            economizados += max(0, old_size - new_size)
        convertidas += 1

    if offsets_dirty:
        _save_offsets(offsets, offsets_file)
    if favorites_dirty:
        _save_favorites(favorites, favorites_file)

    print(json.dumps({
        "ok": True,
        "convertidas": convertidas,
        "economizados_mb": round(economizados / 1_048_576, 1),
        "erros": erros,
    }, ensure_ascii=False))


# ---------- limpar backups .originais/ ----------
def cmd_limpar_originais(folder):
    freed = 0
    for od in _originals_dirs(folder):
        for f in od.iterdir():
            if f.is_file():
                try:
                    freed += f.stat().st_size
                    f.unlink()
                except OSError:
                    pass
        try:
            od.rmdir()
        except OSError:
            pass
    print(json.dumps({"ok": True, "liberados_mb": round(freed / 1_048_576, 1)}, ensure_ascii=False))


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    for n in ("listar", "organizar"):
        sp = sub.add_parser(n)
        sp.add_argument("pasta")
        if n == "organizar":
            sp.add_argument("--forcar", action="store_true")
    for n in ("medir", "letras", "limpar-originais"):
        sp_n = sub.add_parser(n)
        sp_n.add_argument("pasta")
        if n == "letras":
            sp_n.add_argument("--forcar", action="store_true")
    sp = sub.add_parser("buscar-letra")
    sp.add_argument("arquivo")
    sp.add_argument("--forcar", action="store_true")
    sp = sub.add_parser("criar")
    sp.add_argument("pasta")
    sp.add_argument("nome")
    sp = sub.add_parser("editar")
    sp.add_argument("arquivo")
    sp.add_argument("--artista", default="")
    sp.add_argument("--titulo", default="")
    sp.add_argument("--album", default="")
    sp.add_argument("--playlist", default=None)
    sp.add_argument("--raiz", default="")
    sp.add_argument("--sem-busca", action="store_true")
    sp = sub.add_parser("favoritar")
    sp.add_argument("arquivo")
    sp.add_argument("--valor", required=True)
    sp = sub.add_parser("atraso-letra")
    sp.add_argument("arquivo")
    sp.add_argument("--segundos", type=float, required=True)
    sp = sub.add_parser("agrupar")
    sp.add_argument("pasta")
    sp.add_argument("--por", choices=("artista", "album"), required=True)
    sp = sub.add_parser("otimizar")
    sp.add_argument("pasta")
    sp.add_argument("--bitrate", type=int, default=160)
    sp.add_argument("--remover-originais", action="store_true")
    a = ap.parse_args()
    try:
        if a.cmd == "listar":
            cmd_listar(Path(a.pasta).expanduser())
        elif a.cmd == "organizar":
            cmd_organizar(Path(a.pasta).expanduser(), a.forcar)
        elif a.cmd == "medir":
            cmd_medir(Path(a.pasta).expanduser())
        elif a.cmd == "letras":
            cmd_letras(Path(a.pasta).expanduser(), a.forcar)
        elif a.cmd == "buscar-letra":
            cmd_buscar_letra(a.arquivo, a.forcar)
        elif a.cmd == "criar":
            cmd_criar(Path(a.pasta).expanduser(), a.nome)
        elif a.cmd == "favoritar":
            cmd_favoritar(a.arquivo, a.valor)
        elif a.cmd == "atraso-letra":
            cmd_atraso_letra(a.arquivo, a.segundos)
        elif a.cmd == "agrupar":
            cmd_agrupar(Path(a.pasta).expanduser(), a.por)
        elif a.cmd == "otimizar":
            cmd_otimizar(Path(a.pasta).expanduser(), a.bitrate, a.remover_originais)
        elif a.cmd == "limpar-originais":
            cmd_limpar_originais(Path(a.pasta).expanduser())
        else:
            cmd_editar(a)
    except Exception as e:  # noqa: BLE001
        print(json.dumps({"ok": False, "erro": str(e)[:200]}, ensure_ascii=False))


if __name__ == "__main__":
    main()
