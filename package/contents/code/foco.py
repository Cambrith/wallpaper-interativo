#!/usr/bin/env python3
"""
Automação do Modo Foco / Não Perturbe via D-Bus (org.freedesktop.Notifications) no KDE Plasma 6.

Modos (todos imprimem JSON de uma linha):
  --enable   garante uma inibição ativa de notificações para o Modo Foco
  --disable  encerra a inibição ativa e restaura as notificações
  --status   consulta o estado atual da inibição e da propriedade D-Bus Inhibited
  --daemon   mantém a inibição ativa em segundo plano com proteções contra processos órfãos
"""
import argparse
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

from gi.repository import Gio, GLib

DESKTOP_ENTRY = "cambrith.wallpaper.interativo"
NOTIF_BUS = "org.freedesktop.Notifications"
NOTIF_PATH = "/org/freedesktop/Notifications"
NOTIF_IFACE = "org.freedesktop.Notifications"
DEFAULT_STATE_FILE = Path.home() / ".cache" / "cambrith-wallpaper" / "foco.json"


def _is_foco_pid(pid):
    try:
        pid_int = int(pid)
    except (TypeError, ValueError):
        return False
    if pid_int <= 0:
        return False
    cmdline_path = Path(f"/proc/{pid_int}/cmdline")
    if not cmdline_path.exists():
        return False
    try:
        raw = cmdline_path.read_bytes().decode("utf-8", errors="ignore")
    except OSError:
        return False
    return "foco.py" in raw and "--daemon" in raw


def _read_state(state_file):
    try:
        data = json.loads(Path(state_file).read_text(encoding="utf-8"))
        if isinstance(data, dict):
            return data
    except (OSError, ValueError):
        pass
    return None


def _write_state_atomic(state_file, payload):
    path = Path(state_file)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False)
    os.replace(tmp, path)
    os.chmod(path, 0o600)


def _remove_state_if_mine(state_file, pid=None):
    path = Path(state_file)
    try:
        if not path.exists():
            return
        if pid is not None:
            info = _read_state(path)
            if info and info.get("pid") != pid:
                return
        path.unlink(missing_ok=True)
    except OSError:
        pass


def _query_dbus_inhibited():
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        res = bus.call_sync(
            NOTIF_BUS,
            NOTIF_PATH,
            "org.freedesktop.DBus.Properties",
            "Get",
            GLib.Variant("(ss)", (NOTIF_IFACE, "Inhibited")),
            GLib.VariantType("(v)"),
            Gio.DBusCallFlags.NONE,
            1500,
            None,
        )
        return bool(res.unpack()[0])
    except GLib.Error:
        return False


def _query_plasma_pid(bus):
    try:
        res = bus.call_sync(
            "org.freedesktop.DBus",
            "/org/freedesktop/DBus",
            "org.freedesktop.DBus",
            "GetConnectionUnixProcessID",
            GLib.Variant("(s)", ("org.kde.plasmashell",)),
            GLib.VariantType("(u)"),
            Gio.DBusCallFlags.NONE,
            1500,
            None,
        )
        pid = int(res.unpack()[0])
        return pid if pid > 0 else None
    except GLib.Error:
        return None


class FocusDaemon:
    def __init__(self, state_file, reason, watch_plasma=False, watch_pid=0, max_seconds=14400):
        self.state_file = Path(state_file)
        self.reason = str(reason or "Modo foco Pomodoro")
        self.watch_plasma = bool(watch_plasma)
        self.watch_pid = int(watch_pid or 0)
        self.max_seconds = max(1, int(max_seconds or 14400))
        self.loop = GLib.MainLoop()
        self.bus = None
        self.cookie = None
        self.plasma_pid = None
        self.cleaned = False

    def _uninhibit_and_cleanup(self):
        if self.cleaned:
            return
        self.cleaned = True
        if self.bus is not None and self.cookie is not None:
            try:
                self.bus.call_sync(
                    NOTIF_BUS,
                    NOTIF_PATH,
                    NOTIF_IFACE,
                    "UnInhibit",
                    GLib.Variant("(u)", (int(self.cookie),)),
                    None,
                    Gio.DBusCallFlags.NONE,
                    1500,
                    None,
                )
            except GLib.Error:
                pass
        _remove_state_if_mine(self.state_file, pid=os.getpid())

    def _request_quit(self, *_args):
        self._uninhibit_and_cleanup()
        if self.loop.is_running():
            self.loop.quit()
        return False

    def _check_watch_pid(self):
        if self.watch_pid > 0 and not Path(f"/proc/{self.watch_pid}").exists():
            self._request_quit()
            return False
        return True

    def _check_watch_plasma(self):
        if self.plasma_pid is not None and not Path(f"/proc/{self.plasma_pid}").exists():
            self._request_quit()
            return False
        return True

    def run(self):
        try:
            self.bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
            res = self.bus.call_sync(
                NOTIF_BUS,
                NOTIF_PATH,
                NOTIF_IFACE,
                "Inhibit",
                GLib.Variant("(ssa{sv})", (DESKTOP_ENTRY, self.reason, {})),
                GLib.VariantType("(u)"),
                Gio.DBusCallFlags.NONE,
                2000,
                None,
            )
            self.cookie = int(res.unpack()[0])
        except GLib.Error as err:
            _write_state_atomic(
                self.state_file,
                {"ok": False, "inhibited": False, "pid": os.getpid(), "erro": str(err)[:160]},
            )
            return 1

        if self.watch_plasma:
            self.plasma_pid = _query_plasma_pid(self.bus)

        _write_state_atomic(
            self.state_file,
            {
                "ok": True,
                "inhibited": True,
                "pid": os.getpid(),
                "cookie": self.cookie,
                "reason": self.reason,
                "started_at": time.time(),
            },
        )

        GLib.unix_signal_add(GLib.PRIORITY_HIGH, signal.SIGTERM, self._request_quit)
        GLib.unix_signal_add(GLib.PRIORITY_HIGH, signal.SIGINT, self._request_quit)
        GLib.timeout_add_seconds(self.max_seconds, self._request_quit)
        if self.watch_pid > 0:
            GLib.timeout_add_seconds(2, self._check_watch_pid)
        if self.watch_plasma and self.plasma_pid is not None:
            GLib.timeout_add_seconds(3, self._check_watch_plasma)

        try:
            self.loop.run()
        finally:
            self._uninhibit_and_cleanup()
        return 0


def cmd_enable(state_file, reason, watch_plasma=False, watch_pid=0, max_seconds=14400):
    state_path = Path(state_file)
    existing = _read_state(state_path)
    if existing and existing.get("inhibited") and _is_foco_pid(existing.get("pid")):
        return {
            "ok": True,
            "inhibited": True,
            "already_active": True,
            "pid": int(existing["pid"]),
            "cookie": existing.get("cookie"),
        }
    if state_path.exists():
        _remove_state_if_mine(state_path)

    cmd = [
        sys.executable,
        "-I",
        str(Path(__file__).resolve()),
        "--daemon",
        "--state-file",
        str(state_path),
        "--reason",
        str(reason or "Modo foco Pomodoro"),
        "--max-seconds",
        str(max(1, int(max_seconds or 14400))),
    ]
    if watch_plasma:
        cmd.append("--watch-plasma")
    if watch_pid and int(watch_pid) > 0:
        cmd.extend(["--watch-pid", str(int(watch_pid))])

    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )

    deadline = time.monotonic() + 2.0
    while time.monotonic() < deadline:
        info = _read_state(state_path)
        if info and info.get("pid") == proc.pid:
            if info.get("inhibited"):
                return {
                    "ok": True,
                    "inhibited": True,
                    "already_active": False,
                    "pid": proc.pid,
                    "cookie": info.get("cookie"),
                }
            _remove_state_if_mine(state_path, pid=proc.pid)
            return {
                "ok": False,
                "inhibited": False,
                "erro": info.get("erro") or "Não foi possível inibir notificações",
            }
        if proc.poll() is not None:
            break
        time.sleep(0.05)

    if proc.poll() is None:
        try:
            proc.terminate()
        except OSError:
            pass
    return {"ok": False, "inhibited": False, "erro": "Tempo esgotado ao ativar Não Perturbe"}


def cmd_disable(state_file):
    state_path = Path(state_file)
    info = _read_state(state_path)
    was_active = False
    if info and _is_foco_pid(info.get("pid")):
        pid = int(info["pid"])
        was_active = True
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass
        deadline = time.monotonic() + 1.5
        while time.monotonic() < deadline:
            if not _is_foco_pid(pid):
                break
            time.sleep(0.05)
        if _is_foco_pid(pid):
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass
    _remove_state_if_mine(state_path)
    return {"ok": True, "inhibited": False, "was_active": was_active}


def cmd_status(state_file):
    info = _read_state(state_file)
    active = bool(info and info.get("inhibited") and _is_foco_pid(info.get("pid")))
    pid = int(info["pid"]) if active else None
    return {
        "ok": True,
        "active": active,
        "pid": pid,
        "dbus_inhibited": _query_dbus_inhibited(),
    }


def main():
    ap = argparse.ArgumentParser()
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--enable", action="store_true")
    mode.add_argument("--disable", action="store_true")
    mode.add_argument("--status", action="store_true")
    mode.add_argument("--daemon", action="store_true")
    ap.add_argument("--reason", default="Modo foco Pomodoro")
    ap.add_argument("--state-file", default=str(DEFAULT_STATE_FILE))
    ap.add_argument("--watch-plasma", action="store_true")
    ap.add_argument("--watch-pid", type=int, default=0)
    ap.add_argument("--max-seconds", type=int, default=14400)
    a = ap.parse_args()

    if a.daemon:
        sys.exit(
            FocusDaemon(
                a.state_file,
                a.reason,
                watch_plasma=a.watch_plasma,
                watch_pid=a.watch_pid,
                max_seconds=a.max_seconds,
            ).run()
        )
    elif a.enable:
        print(
            json.dumps(
                cmd_enable(
                    a.state_file,
                    a.reason,
                    watch_plasma=a.watch_plasma,
                    watch_pid=a.watch_pid,
                    max_seconds=a.max_seconds,
                ),
                ensure_ascii=False,
            )
        )
    elif a.disable:
        print(json.dumps(cmd_disable(a.state_file), ensure_ascii=False))
    else:
        print(json.dumps(cmd_status(a.state_file), ensure_ascii=False))


if __name__ == "__main__":
    main()
