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
  notificar --titulo T --corpo C [--acao id:Texto]... [--sem-acoes] [--timeout-ms N] [--espera S]
"""
import argparse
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
    sessions = 0
    for rec in load_history(directory):
        if rec["kind"] == "parcial" and not include_partial:
            continue
        d = _day_of(rec["start"])
        per_day[d] = per_day.get(d, 0) + rec["minutes"]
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
    }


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
