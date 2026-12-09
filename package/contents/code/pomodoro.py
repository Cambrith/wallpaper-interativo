#!/usr/bin/env python3
"""
Dados locais do Pomodoro: estado do timer, histórico de focos e resumo estatístico.

Tudo em ~/.local/share/cambrith-wallpaper/pomodoro/ (ou POMODORO_DIR, usado nos testes):
  estado.json      timer em andamento (fase, fim, restante, ciclo, dia)
  historico.jsonl  uma linha por foco concluído/parcial/manual/importado

Comandos (cada um imprime JSON de uma linha):
  estado --ler | --gravar <json>
  registrar <json>                     {start, end, minutes, kind, planned?, preset?}
  resumo [--semana-inicia seg|dom] [--sem-parciais]
  tarefas --ler | --acao <json>        lista de tarefas, modelos e tarefa atual (ver tarefas_acao)
  listar [--pagina N] [--por N] [--gap-min N]   focos agrupados em blocos, do mais novo ao mais antigo
  editar <json> | apagar <id>          corrige ou remove um registro (reescreve com .bak)
  exportar [--saida arquivo.csv]       histórico em CSV
  importar-pomofocus <arquivo.json>    importa o histórico exportado do Pomofocus (idempotente)
  notificar --titulo T --corpo C [--acao id:Texto]... [--sem-acoes] [--timeout-ms N] [--espera S]
"""
import argparse
import csv
import fcntl
import json
import os
import sys
import uuid
from datetime import date, datetime, timedelta
from pathlib import Path

DESKTOP_ENTRY = "cambrith.wallpaper.interativo"
NOTIF_BUS = "org.freedesktop.Notifications"
NOTIF_PATH = "/org/freedesktop/Notifications"
NOTIF_IFACE = "org.freedesktop.Notifications"
PHASES = ("focus", "short", "long")
KINDS = ("completo", "parcial", "manual", "importado")


def data_dir():
    env = os.environ.get("POMODORO_DIR")
    if env:
        return Path(env)
    return Path.home() / ".local" / "share" / "cambrith-wallpaper" / "pomodoro"


def _atomic_write(path, text):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
            fh.flush()
            os.fsync(fh.fileno())
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    os.replace(tmp, path)


def _num(value, default=0.0):
    try:
        n = float(value)
    except (TypeError, ValueError):
        return default
    return n if n == n and abs(n) != float("inf") else default


# ---------- estado do timer ----------

def sanitize_estado(raw):
    if not isinstance(raw, dict):
        return None
    phase = raw.get("phase")
    if phase not in PHASES:
        return None
    day = str(raw.get("day") or "")
    try:
        date.fromisoformat(day)
    except ValueError:
        return None
    return {
        "phase": phase,
        "running": bool(raw.get("running")),
        "endTimeMs": max(0, int(_num(raw.get("endTimeMs")))),
        "remainingMs": max(0, int(_num(raw.get("remainingMs")))),
        "totalSeconds": max(1, int(_num(raw.get("totalSeconds"), 1500))),
        "completedToday": max(0, int(_num(raw.get("completedToday")))),
        "cycleIndex": max(0, int(_num(raw.get("cycleIndex")))),
        "day": day,
        "focusMode": bool(raw.get("focusMode")),
        "focusStartMs": max(0, int(_num(raw.get("focusStartMs")))),
        "updatedAt": max(0, int(_num(raw.get("updatedAt")))),
    }


def read_estado(directory=None):
    path = Path(directory or data_dir()) / "estado.json"
    try:
        return sanitize_estado(json.loads(path.read_text(encoding="utf-8")))
    except (OSError, ValueError):
        return None


def write_estado(raw, directory=None):
    estado = sanitize_estado(raw)
    if estado is None:
        return None
    _atomic_write(Path(directory or data_dir()) / "estado.json", json.dumps(estado, ensure_ascii=False))
    return estado


# ---------- histórico ----------

def _history_path(directory=None):
    return Path(directory or data_dir()) / "historico.jsonl"


def sanitize_record(raw):
    if not isinstance(raw, dict):
        return None
    start = int(_num(raw.get("start")))
    end = int(_num(raw.get("end")))
    minutes = int(round(_num(raw.get("minutes"))))
    kind = raw.get("kind", "completo")
    if kind not in KINDS or start <= 0 or end < start or minutes < 1:
        return None
    rec = {
        "id": str(raw.get("id") or uuid.uuid4().hex[:12]),
        "start": start,
        "end": end,
        "minutes": minutes,
        "kind": kind,
    }
    for key, limit in (("tarefa", 80), ("projeto", 40)):
        text = raw.get(key)
        if isinstance(text, str) and text.strip():
            rec[key] = text.strip()[:limit]
    planned = int(_num(raw.get("planned")))
    if planned > 0:
        rec["planned"] = planned
    preset = raw.get("preset")
    if isinstance(preset, str) and preset:
        rec["preset"] = preset[:24]
    return rec


def load_history(directory=None):
    """Lê o jsonl ignorando linhas inválidas e ids repetidos (a primeira vence)."""
    seen, out = set(), []
    try:
        lines = _history_path(directory).read_text(encoding="utf-8").splitlines()
    except OSError:
        return out
    for line in lines:
        try:
            rec = sanitize_record(json.loads(line))
        except ValueError:
            continue
        if rec and rec["id"] not in seen:
            seen.add(rec["id"])
            out.append(rec)
    return out


def append_record(raw, directory=None):
    rec = sanitize_record(raw)
    if rec is None:
        return None
    path = _history_path(directory)
    path.parent.mkdir(parents=True, exist_ok=True)
    if any(r["id"] == rec["id"] for r in load_history(directory)):
        return rec
    fd = os.open(str(path), os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    with os.fdopen(fd, "a", encoding="utf-8") as fh:
        fcntl.flock(fh, fcntl.LOCK_EX)
        fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
        fh.flush()
        os.fsync(fh.fileno())
    return rec


# ---------- resumo ----------

def _day_of(ms):
    return datetime.fromtimestamp(ms / 1000).date()


def resumo(directory=None, week_start="seg", include_partial=True, now=None):
    today = (now or datetime.now()).date()
    per_day = {}
    per_project = {}
    sessions = 0
    for rec in load_history(directory):
        if rec["kind"] == "parcial" and not include_partial:
            continue
        d = _day_of(rec["start"])
        per_day[d] = per_day.get(d, 0) + rec["minutes"]
        proj = rec.get("projeto") or ""
        if proj:
            per_project[proj] = per_project.get(proj, 0) + rec["minutes"]
        sessions += 1

    offset = today.weekday() if week_start != "dom" else (today.weekday() + 1) % 7
    week_first = today - timedelta(days=offset)
    week_days = [{"date": (week_first + timedelta(days=i)).isoformat(),
                  "minutes": per_day.get(week_first + timedelta(days=i), 0)} for i in range(7)]

    month_first = today.replace(day=1)
    month_minutes = sum(m for d, m in per_day.items() if d >= month_first and d <= today)

    cursor = today if per_day.get(today, 0) > 0 else today - timedelta(days=1)
    streak = 0
    while per_day.get(cursor, 0) > 0:
        streak += 1
        cursor -= timedelta(days=1)

    total = sum(per_day.values())
    days_used = sum(1 for m in per_day.values() if m > 0)
    return {
        "today": {"minutes": per_day.get(today, 0)},
        "week": {"start": week_first.isoformat(), "days": week_days,
                 "minutes": sum(d["minutes"] for d in week_days)},
        "month": {"minutes": month_minutes},
        "total_minutes": total,
        "days_used": days_used,
        "streak": streak,
        "avg_minutes_per_day": round(total / days_used) if days_used else 0,
        "sessions": sessions,
        "last30": [{"date": (today - timedelta(days=29 - i)).isoformat(),
                    "minutes": per_day.get(today - timedelta(days=29 - i), 0)} for i in range(30)],
        "projects": [{"name": n, "minutes": m} for n, m in sorted(per_project.items(), key=lambda kv: -kv[1])[:8]],
    }


# ---------- tarefas ----------

def _tasks_path(directory=None):
    return (Path(directory) if directory else data_dir()) / "tarefas.json"


def _clean_text(value, limit):
    return value.strip()[:limit] if isinstance(value, str) else ""


def sanitize_task(raw):
    if not isinstance(raw, dict):
        return None
    name = _clean_text(raw.get("name"), 80)
    if not name:
        return None
    return {
        "id": str(raw.get("id") or uuid.uuid4().hex[:10]),
        "name": name,
        "est": max(1, min(99, int(_num(raw.get("est"), 1)))),
        "done_count": max(0, min(999, int(_num(raw.get("done_count"))))),
        "note": _clean_text(raw.get("note"), 300),
        "project": _clean_text(raw.get("project"), 40),
        "finished": bool(raw.get("finished")),
    }


def sanitize_tasks(raw):
    raw = raw if isinstance(raw, dict) else {}
    tasks, seen = [], set()
    for item in raw.get("tasks", []) if isinstance(raw.get("tasks"), list) else []:
        t = sanitize_task(item)
        if t and t["id"] not in seen:
            seen.add(t["id"])
            tasks.append(t)
    templates = []
    for tpl in raw.get("templates", []) if isinstance(raw.get("templates"), list) else []:
        if not isinstance(tpl, dict):
            continue
        name = _clean_text(tpl.get("name"), 40)
        items = [sanitize_task({**t, "id": "x"}) for t in tpl.get("tasks", []) if isinstance(t, dict)]
        items = [{k: t[k] for k in ("name", "est", "note", "project")} for t in items if t]
        if name and items:
            templates.append({"name": name, "tasks": items})
    state = {"tasks": tasks, "templates": templates[:50], "current": raw.get("current")}
    return _fix_current(state)


def _fix_current(state):
    ids = [t["id"] for t in state["tasks"] if not t["finished"]]
    if state.get("current") not in ids:
        state["current"] = ids[0] if ids else None
    return state


def read_tasks(directory=None):
    path = _tasks_path(directory)
    try:
        return sanitize_tasks(json.loads(path.read_text(encoding="utf-8")))
    except (OSError, ValueError):
        return sanitize_tasks({})


def write_tasks(state, directory=None):
    path = _tasks_path(directory)
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        try:
            path.with_suffix(".json.bak").write_bytes(path.read_bytes())
        except OSError:
            pass
    _atomic_write(path, json.dumps(state, ensure_ascii=False, separators=(",", ":")))
    return state


def tarefas_acao(act, directory=None):
    """Aplica uma ação à lista de tarefas e devolve o estado completo.

    Ações: add, edit, delete, toggle, move, select, count, clear_done, clear_all, zero_counts,
    save_template, load_template, delete_template.
    """
    state = read_tasks(directory)
    tasks = state["tasks"]
    kind = act.get("action")
    find = lambda tid: next((t for t in tasks if t["id"] == tid), None)  # noqa: E731
    if kind == "add":
        t = sanitize_task({**act, "id": None, "done_count": 0, "finished": False})
        if t:
            tasks.append(t)
            if state["current"] is None:
                state["current"] = t["id"]
    elif kind == "edit":
        t = find(act.get("id"))
        if t:
            merged = sanitize_task({**t, **{k: act[k] for k in ("name", "est", "note", "project", "done_count") if k in act}})
            if merged:
                t.update(merged)
    elif kind == "delete":
        state["tasks"] = tasks = [t for t in tasks if t["id"] != act.get("id")]
    elif kind == "toggle":
        t = find(act.get("id"))
        if t:
            t["finished"] = not t["finished"]
            if t["finished"] and act.get("bottom"):
                tasks.remove(t)
                tasks.append(t)
    elif kind == "move":
        t = find(act.get("id"))
        if t:
            tasks.remove(t)
            tasks.insert(max(0, min(len(tasks), int(_num(act.get("to"))))), t)
    elif kind == "select":
        t = find(act.get("id"))
        if t and not t["finished"]:
            state["current"] = t["id"]
    elif kind == "count":
        t = find(state["current"])
        if t:
            t["done_count"] = min(999, t["done_count"] + 1)
            if act.get("auto_check") and t["done_count"] >= t["est"]:
                t["finished"] = True
                if act.get("bottom"):
                    tasks.remove(t)
                    tasks.append(t)
                if not act.get("auto_next", True):
                    state["current"] = t["id"]
                    state["current_keep"] = True
    elif kind == "clear_done":
        state["tasks"] = [t for t in tasks if not t["finished"]]
    elif kind == "clear_all":
        state["tasks"] = []
    elif kind == "zero_counts":
        for t in tasks:
            t["done_count"] = 0
    elif kind == "save_template":
        name = _clean_text(act.get("name"), 40)
        items = [{k: t[k] for k in ("name", "est", "note", "project")} for t in tasks]
        if name and items:
            state["templates"] = [x for x in state["templates"] if x["name"] != name] + [{"name": name, "tasks": items}]
    elif kind == "load_template":
        tpl = next((x for x in state["templates"] if x["name"] == act.get("name")), None)
        if tpl:
            if act.get("replace"):
                state["tasks"] = tasks = []
            for item in tpl["tasks"]:
                t = sanitize_task({**item, "id": None})
                if t:
                    tasks.append(t)
    elif kind == "delete_template":
        state["templates"] = [x for x in state["templates"] if x["name"] != act.get("name")]
    else:
        raise ValueError(f"ação de tarefas desconhecida: {kind}")
    keep = state.pop("current_keep", False)
    if not keep:
        _fix_current(state)
    else:
        state["current"] = state["current"] if state["current"] in [t["id"] for t in state["tasks"]] else None
    write_tasks(state, directory)
    return state


# ---------- histórico: listar, editar, apagar, exportar, importar ----------

def _rewrite_history(records, directory=None):
    path = _history_path(directory)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path.with_suffix(".lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if path.exists():
            path.with_suffix(".jsonl.bak").write_bytes(path.read_bytes())
        _atomic_write(path, "".join(json.dumps(r, ensure_ascii=False, separators=(",", ":")) + "\n" for r in records))


def listar(directory=None, pagina=1, por=20, gap_min=20):
    """Blocos de focos seguidos (intervalo entre um foco e o seguinte <= gap_min), do mais novo ao mais antigo."""
    recs = sorted(load_history(directory), key=lambda r: r["start"])
    blocks, cur = [], None
    for rec in recs:
        if cur and rec["start"] - cur["end"] <= gap_min * 60000:
            cur["sessions"].append(rec)
            cur["end"] = max(cur["end"], rec["end"])
            cur["minutes"] += rec["minutes"]
        else:
            cur = {"start": rec["start"], "end": rec["end"], "minutes": rec["minutes"], "sessions": [rec]}
            blocks.append(cur)
    blocks.reverse()
    for b in blocks:
        b["sessions"].reverse()
        b["count"] = len(b["sessions"])
    por = max(1, min(100, int(por)))
    pagina = max(1, int(pagina))
    page = blocks[(pagina - 1) * por: pagina * por]
    return {"blocos": page, "pagina": pagina, "paginas": max(1, -(-len(blocks) // por)), "total_blocos": len(blocks)}


def editar(raw, directory=None):
    """Altera start/minutes/tarefa/projeto de um registro; end acompanha a duração."""
    recs = load_history(directory)
    target = next((r for r in recs if r["id"] == raw.get("id")), None)
    if not target:
        raise ValueError("registro não encontrado")
    merged = {**target}
    for key in ("start", "minutes", "tarefa", "projeto"):
        if key in raw:
            merged[key] = raw[key]
    if "minutes" in raw or "start" in raw:
        merged["end"] = int(_num(merged["start"])) + int(_num(merged["minutes"])) * 60000
    fixed = sanitize_record(merged)
    if not fixed:
        raise ValueError("dados inválidos")
    if "tarefa" in raw and not str(raw["tarefa"]).strip():
        fixed.pop("tarefa", None)
    if "projeto" in raw and not str(raw["projeto"]).strip():
        fixed.pop("projeto", None)
    recs[recs.index(target)] = fixed
    _rewrite_history(recs, directory)
    return fixed


def apagar(rec_id, directory=None):
    recs = load_history(directory)
    kept = [r for r in recs if r["id"] != rec_id]
    if len(kept) == len(recs):
        raise ValueError("registro não encontrado")
    _rewrite_history(kept, directory)
    return len(kept)


def exportar(saida=None, directory=None):
    path = Path(saida) if saida else Path.home() / "Documentos" / f"pomodoro-{date.today().isoformat()}.csv"
    path.parent.mkdir(parents=True, exist_ok=True)
    recs = sorted(load_history(directory), key=lambda r: r["start"])
    with open(path, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["data", "inicio", "fim", "minutos", "tipo", "tarefa", "projeto"])
        for r in recs:
            s, e = datetime.fromtimestamp(r["start"] / 1000), datetime.fromtimestamp(r["end"] / 1000)
            w.writerow([s.date().isoformat(), s.strftime("%H:%M"), e.strftime("%H:%M"), r["minutes"], r["kind"],
                        r.get("tarefa", ""), r.get("projeto", "")])
    return {"arquivo": str(path), "registros": len(recs)}


def _read_import_items(arquivo):
    """JSON ({items:[...]} ou lista) ou CSV com cabeçalhos tolerantes (date/data, start/inicio, minutes/minutos/duration, task/tarefa, project/projeto)."""
    path = Path(arquivo)
    text = path.read_text(encoding="utf-8-sig")
    if path.suffix.lower() != ".csv":
        data = json.loads(text)
        return data.get("items", data) if isinstance(data, dict) else data
    aliases = {"date": ("date", "data", "day", "dia"), "start": ("start", "inicio", "início", "start time", "time", "hora"),
               "minutes": ("minutes", "minutos", "duration", "duracao", "duração", "min"), "task": ("task", "tarefa", "title", "titulo", "título"),
               "project": ("project", "projeto")}
    rows = list(csv.DictReader(text.splitlines()))
    items = []
    for row in rows:
        low = {str(k).strip().lower(): v for k, v in row.items() if k}
        item = {}
        for key, names in aliases.items():
            for n in names:
                if n in low and str(low[n]).strip() != "":
                    item[key] = str(low[n]).strip()
                    break
        if "date" in item:
            item["date"] = item["date"][:10]
            if "T" in row.get("date", "") and "start" not in item:
                item["start"] = row["date"][11:16]
        items.append(item)
    return items


def importar_pomofocus(arquivo, directory=None):
    """Importa itens {date: 'AAAA-MM-DD', start: 'HH:MM', minutes, task?, project?}; reexecutar não duplica."""
    items = _read_import_items(arquivo)
    existing = {r["id"] for r in load_history(directory)}
    added = skipped = invalid = 0
    fresh = []
    for item in items:
        try:
            day = datetime.strptime(str(item["date"]), "%Y-%m-%d")
            hh, mm = str(item.get("start") or "12:00").split(":")[:2]
            start_dt = day.replace(hour=int(hh), minute=int(mm))
            minutes = int(round(float(item["minutes"])))
        except (KeyError, ValueError, TypeError, AttributeError):
            invalid += 1
            continue
        start = int(start_dt.timestamp() * 1000)
        rec = sanitize_record({"id": f"pf-{start_dt:%Y%m%d%H%M}-{minutes}", "start": start, "end": start + minutes * 60000,
                               "minutes": minutes, "kind": "importado", "tarefa": item.get("task", ""),
                               "projeto": item.get("project", "")})
        if rec is None:
            invalid += 1
        elif rec["id"] in existing:
            skipped += 1
        else:
            existing.add(rec["id"])
            fresh.append(rec)
            added += 1
    if fresh:
        path = _history_path(directory)
        path.parent.mkdir(parents=True, exist_ok=True)
        fd = os.open(str(path), os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
        with os.fdopen(fd, "a", encoding="utf-8") as fh:
            fcntl.flock(fh, fcntl.LOCK_EX)
            fh.write("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in fresh))
            fh.flush()
            os.fsync(fh.fileno())
    return {"adicionados": added, "ignorados": skipped, "invalidos": invalid}


# ---------- notificações do Plasma (D-Bus) ----------

def parse_actions(items):
    """['iniciar:Iniciar pausa', 'pular:Pular'] -> ['iniciar', 'Iniciar pausa', 'pular', 'Pular']"""
    flat = []
    for item in items or []:
        key, sep, label = str(item).partition(":")
        if key and sep and label:
            flat += [key, label]
    return flat


def notificar(titulo, corpo, acoes=None, timeout_ms=-1, espera=300):
    """Envia a notificação e, se houver botões, espera o clique (ou o fechamento) por até `espera` s.

    Devolve {"ok", "id", "acao"}; acao é o id do botão, "fechada", "timeout" ou "sem_acoes".
    Os sinais são assinados antes do Notify para nunca perder um clique imediato.
    """
    from gi.repository import Gio, GLib

    flat = parse_actions(acoes)
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    result = {"acao": None}
    loop = GLib.MainLoop()
    state = {"id": None}

    def on_signal(_conn, _sender, _path, _iface, signal, params, *_rest):
        nid, value = params.unpack()
        if nid != state["id"]:
            return
        if signal == "ActionInvoked":
            result["acao"] = value
            loop.quit()
        elif signal == "NotificationClosed" and result["acao"] is None:
            result["acao"] = "fechada"
            loop.quit()

    sub = None
    if flat:
        sub = bus.signal_subscribe(None, NOTIF_IFACE, None, NOTIF_PATH, None, Gio.DBusSignalFlags.NONE, on_signal)
    hints = {"urgency": GLib.Variant("y", 1), "desktop-entry": GLib.Variant("s", DESKTOP_ENTRY)}
    params = GLib.Variant("(susssasa{sv}i)", ("Pomodoro", 0, "appointment-soon", titulo, corpo, flat, hints,
                                               0 if flat else int(timeout_ms)))
    reply = bus.call_sync(NOTIF_BUS, NOTIF_PATH, NOTIF_IFACE, "Notify", params, GLib.VariantType("(u)"),
                          Gio.DBusCallFlags.NONE, 5000, None)
    state["id"] = reply.unpack()[0]
    if not flat:
        return {"ok": True, "id": state["id"], "acao": "sem_acoes"}

    def on_timeout():
        result["acao"] = result["acao"] or "timeout"
        loop.quit()
        return False

    GLib.timeout_add_seconds(max(1, int(espera)), on_timeout)
    loop.run()
    if result["acao"] == "timeout":
        try:
            bus.call_sync(NOTIF_BUS, NOTIF_PATH, NOTIF_IFACE, "CloseNotification", GLib.Variant("(u)", (state["id"],)),
                          None, Gio.DBusCallFlags.NONE, 2000, None)
        except GLib.Error:
            pass
    if sub is not None:
        bus.signal_unsubscribe(sub)
    return {"ok": True, "id": state["id"], "acao": result["acao"]}


# ---------- CLI ----------

def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p_estado = sub.add_parser("estado")
    group = p_estado.add_mutually_exclusive_group(required=True)
    group.add_argument("--ler", action="store_true")
    group.add_argument("--gravar", metavar="JSON")
    p_reg = sub.add_parser("registrar")
    p_reg.add_argument("json")
    p_res = sub.add_parser("resumo")
    p_res.add_argument("--semana-inicia", choices=("seg", "dom"), default="seg")
    p_res.add_argument("--sem-parciais", action="store_true")
    p_tar = sub.add_parser("tarefas")
    p_tar.add_argument("--ler", action="store_true")
    p_tar.add_argument("--acao")
    p_lis = sub.add_parser("listar")
    p_lis.add_argument("--pagina", type=int, default=1)
    p_lis.add_argument("--por", type=int, default=20)
    p_lis.add_argument("--gap-min", type=int, default=20)
    p_edi = sub.add_parser("editar")
    p_edi.add_argument("json")
    p_apa = sub.add_parser("apagar")
    p_apa.add_argument("id")
    p_exp = sub.add_parser("exportar")
    p_exp.add_argument("--saida")
    p_imp = sub.add_parser("importar-pomofocus")
    p_imp.add_argument("arquivo")
    p_not = sub.add_parser("notificar")
    p_not.add_argument("--titulo", required=True)
    p_not.add_argument("--corpo", default="")
    p_not.add_argument("--acao", action="append", default=[])
    p_not.add_argument("--sem-acoes", action="store_true")
    p_not.add_argument("--timeout-ms", type=int, default=6000)
    p_not.add_argument("--espera", type=int, default=300)
    args = parser.parse_args(argv)

    try:
        if args.cmd == "estado":
            if args.ler:
                out = {"ok": True, "estado": read_estado()}
            else:
                est = write_estado(json.loads(args.gravar))
                out = {"ok": est is not None, "estado": est}
        elif args.cmd == "registrar":
            rec = append_record(json.loads(args.json))
            out = {"ok": rec is not None, "registro": rec}
        elif args.cmd == "tarefas":
            out = {"ok": True, **(tarefas_acao(json.loads(args.acao)) if args.acao else read_tasks())}
        elif args.cmd == "listar":
            out = {"ok": True, **listar(pagina=args.pagina, por=args.por, gap_min=args.gap_min)}
        elif args.cmd == "editar":
            out = {"ok": True, "registro": editar(json.loads(args.json))}
        elif args.cmd == "apagar":
            out = {"ok": True, "restantes": apagar(args.id)}
        elif args.cmd == "exportar":
            out = {"ok": True, **exportar(args.saida)}
        elif args.cmd == "importar-pomofocus":
            out = {"ok": True, **importar_pomofocus(args.arquivo)}
        elif args.cmd == "notificar":
            out = notificar(args.titulo, args.corpo, None if args.sem_acoes else args.acao, args.timeout_ms, args.espera)
        else:
            out = {"ok": True, **resumo(week_start=args.semana_inicia, include_partial=not args.sem_parciais)}
    except Exception as exc:  # noqa: BLE001 - o QML só precisa de um JSON de erro, nunca de um traceback
        out = {"ok": False, "error": str(exc)}
    print(json.dumps(out, ensure_ascii=False))
    return 0 if out.get("ok") else 1


if __name__ == "__main__":
    sys.exit(main())
