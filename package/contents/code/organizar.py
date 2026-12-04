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
AUDIO = {".mp3", ".ogg", ".opus", ".flac", ".m4a", ".aac", ".wav", ".webm"}
EMBUTE = {".flac", ".mp3", ".m4a"}
_last = [0.0]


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


# ---------- listar ----------
CACHE = Path.home() / ".cache" / "cambrith-wallpaper" / "tags.json"


def probe(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries",
                          "format_tags:stream=codec_type:stream_tags:stream_disposition=attached_pic",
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
    return {"tags": tags, "pic": pic}


def cmd_listar(folder):
    try:
        cache = json.loads(CACHE.read_text())
    except (OSError, ValueError):
        cache = {}
    fresh, out = {}, []
    for p in audio_files(folder):
        st = p.stat()
        key = str(p)
        c = cache.get(key)
        if not (c and c.get("v") == 2 and c.get("mt") == st.st_mtime_ns and c.get("sz") == st.st_size):
            old = c or {}
            c = {"v": 2, "mt": st.st_mtime_ns, "sz": st.st_size, **probe(p)}
            if old.get("sz") == st.st_size and "lufs" in old:   # só as tags mudaram: o áudio é o mesmo
                c["lufs"] = old["lufs"]
        fresh[key] = c
        t = c["tags"]
        rel = p.relative_to(folder).parts
        sidecar = (p.parent / ".capas" / (p.stem + ".jpg")).exists()
        title, artist, album = t.get("title", ""), t.get("artist", ""), t.get("album", "")
        out.append({
            "lufs": c.get("lufs"),
            "path": key, "list": rel[0] if len(rel) > 1 else "", "name": p.stem,
            "title": title, "artist": artist, "album": album, "year": str(t.get("date", ""))[:4],
            "cover": bool(c["pic"] or sidecar),
            "complete": bool(title and artist and album and (c["pic"] or sidecar)),
            "manual": bool(t.get("wp_manual")),
        })
    CACHE.parent.mkdir(parents=True, exist_ok=True)
    CACHE.write_text(json.dumps(fresh))
    pastas = sorted(d.name for d in folder.iterdir() if d.is_dir() and not d.name.startswith("."))
    print(json.dumps({"faixas": out, "playlists": pastas}, ensure_ascii=False))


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


# ---------- letras sincronizadas (LRCLIB, opcional) ----------
def cmd_letras(folder):
    try:
        cache = json.loads(CACHE.read_text())
    except (OSError, ValueError):
        cache = {}
    found = 0
    for p in audio_files(folder):
        lrc_dir = p.parent / ".letras"
        target = lrc_dir / (p.stem + ".lrc")
        if target.exists() or p.with_suffix(".lrc").exists():
            continue
        c = cache.get(str(p)) or {"tags": probe(p)["tags"]}
        t = c.get("tags", {})
        artist, title = t.get("artist", ""), t.get("title", "")
        if not (artist and title):
            continue
        q = {"artist_name": artist, "track_name": title}
        if t.get("album"):
            q["album_name"] = t["album"]
        try:
            r = get("https://lrclib.net/api/search?" + urllib.parse.urlencode(q))
        except (urllib.error.URLError, OSError):
            continue
        synced = [x for x in (r or []) if x.get("syncedLyrics")]
        if synced:
            lrc_dir.mkdir(exist_ok=True)
            target.write_text(synced[0]["syncedLyrics"])
            found += 1
    print(json.dumps({"ok": True, "letras": found}, ensure_ascii=False))


# ---------- criar playlist ----------
def cmd_criar(folder, name):
    name = re.sub(r"[\\/:*?\"<>|]", " ", name).strip().strip(".")
    name = re.sub(r"\s{2,}", " ", name)[:60]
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
            novo = dest / path.name
            if novo.exists():
                raise RuntimeError("Já existe um arquivo com esse nome na playlist")
            shutil.move(str(path), str(novo))
            side = folder / ".capas" / (path.stem + ".jpg")
            if side.exists():
                (dest / ".capas").mkdir(exist_ok=True)
                shutil.move(str(side), str(dest / ".capas" / side.name))
            lrc_hidden = folder / ".letras" / (path.stem + ".lrc")
            if lrc_hidden.exists():
                (dest / ".letras").mkdir(exist_ok=True)
                shutil.move(str(lrc_hidden), str(dest / ".letras" / lrc_hidden.name))
            lrc_side = folder / (path.stem + ".lrc")
            if lrc_side.exists():
                shutil.move(str(lrc_side), str(dest / lrc_side.name))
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


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    for n in ("listar", "organizar"):
        sp = sub.add_parser(n)
        sp.add_argument("pasta")
        if n == "organizar":
            sp.add_argument("--forcar", action="store_true")
    for n in ("medir", "letras"):
        sub.add_parser(n).add_argument("pasta")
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
    a = ap.parse_args()
    try:
        if a.cmd == "listar":
            cmd_listar(Path(a.pasta).expanduser())
        elif a.cmd == "organizar":
            cmd_organizar(Path(a.pasta).expanduser(), a.forcar)
        elif a.cmd == "medir":
            cmd_medir(Path(a.pasta).expanduser())
        elif a.cmd == "letras":
            cmd_letras(Path(a.pasta).expanduser())
        elif a.cmd == "criar":
            cmd_criar(Path(a.pasta).expanduser(), a.nome)
        else:
            cmd_editar(a)
    except Exception as e:  # noqa: BLE001
        print(json.dumps({"ok": False, "erro": str(e)[:200]}, ensure_ascii=False))


if __name__ == "__main__":
    main()
